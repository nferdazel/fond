## Worker latar belakang app: pengecek health berkala (porting
## `MonitorScheduler.java` + `MonitorCheckService.java` + `Watchdog.java`) dan
## purge sesi auth (padanan `SessionScheduler.java`).
##
## Prinsip ketahanan yang dipertahankan dari Java (dulu pernah jadi bug
## "scheduler mati sendiri"):
##  - TIDAK ada transaksi yang membungkus seluruh putaran. Tiap monitor dicatat
##    di transaksi pendek sendiri (`withTx`), dan probe jaringan dijalankan di
##    LUAR transaksi supaya koneksi DB tidak tertahan selama timeout jaringan.
##  - Satu monitor gagal (error apa pun) tidak menghentikan putaran.
##  - Watchdog internal: bila tidak ada hasil cek baru melewati ambang, itu
##    tanda scheduler macet → dicatat + dinotifikasi.
##
## Perbandingan waktu dilakukan di SQL (`now() - ...`) supaya tidak bergantung
## selisih jam proses vs jam DB.
##
## Dijalankan sebagai beberapa loop async (padanan `@Scheduled` di Java) dan
## dimatikan oleh `FOND_SCHEDULER_ENABLED=false` (padanan
## `QUARKUS_SCHEDULER_ENABLED=false`, yang dipakai saat capture golden).

import std/[asyncdispatch, asyncnet, json, net, options, os, parseutils,
  strutils, times]

from ../auth/repository import deleteExpiredSessions
import ../config
import ../db
import ../log
import ../ops/writer
import httpx
import notifier
import guard
import repository
from ../ops/repository import OpsEventRow, fillOpsHourly, openIncident,
  purgeOpsEvents, purgeOpsHourly, resolveIncidents
from ../ops/service import eventRetentionDays, hourlyRetentionDays,
  maxAttrStringLen, truncateUtf8

const
  roundSeconds* = 60
  selfCheckSeconds* = 5 * 60
  connectTimeoutMs* = 5000   ## parity HttpClient.connectTimeout(5s)
  requestTimeoutMs* = 15000  ## timeout dinaikkan ke 15s agar tidak false-alarm saat routing CDN internasional berfluktuasi

var lastRunEpoch*: int64 = 0
  ## Kapan putaran terakhir selesai (in-instance), untuk watchdog internal.

type
  Verdict* = enum
    vNone = "NONE"
    vDown = "DOWN"
    vUp = "UP"

  HasilProbe* = object
    up*: bool
    statusCode*: Option[int]
    latencyMs*: Option[int]   ## NULL untuk monitor push (parity Java)
    error*: Option[string]

  Outcome* = object
    verdict*: Verdict
    cause*: Option[string]

proc probeHttp*(url: string): Future[HasilProbe] {.async.} =
  ## GET tanpa mengikuti redirect; `up` = 2xx/3xx; non-2xx/3xx -> error
  ## "HTTP <kode>" (persis seperti Java).
  let mulai = epochTime()
  result = HasilProbe(up: false)
  let hasil = await mintaAsync("GET", url, connectMs = connectTimeoutMs,
    requestMs = requestTimeoutMs)
  result.latencyMs = some(int((epochTime() - mulai) * 1000))
  if hasil.code == 0:
    result.error = some(hasil.error)
    return
  result.statusCode = some(hasil.code)
  result.up = hasil.code >= 200 and hasil.code < 400
  if not result.up:
    result.error = some("HTTP " & $hasil.code)

proc probeTcp*(target: string): Future[HasilProbe] {.async.} =
  ## `url` kind tcp berisi "host:port" (port wajib, seperti Java).
  let mulai = epochTime()
  result = HasilProbe(up: false)
  let titikDua = target.rfind(':')
  if titikDua <= 0:
    result.error = some("tcp format must be host:port")
    result.latencyMs = some(int((epochTime() - mulai) * 1000))
    return
  let host = target[0 ..< titikDua]
  var port = 0
  if parseInt(target[titikDua + 1 .. ^1], port) != (target.len - titikDua - 1):
    result.error = some("invalid port")
    result.latencyMs = some(int((epochTime() - mulai) * 1000))
    return
  if port < 1 or port > 65535:
    # `Port(x)` memotong modulo 65536 (99999 -> 34463); tolak, jangan periksa
    # port yang salah (AUDIT_API.local.md A-23).
    result.error = some("port out of range: " & $port)
    result.latencyMs = some(int((epochTime() - mulai) * 1000))
    return
  var sock: AsyncSocket = nil
  try:
    # `dial` mencoba SEMUA hasil resolusi (AF_UNSPEC) sehingga host IPv6-only
    # tidak selalu DOWN; `newAsyncSocket()` bawaan hanya AF_INET
    # (AUDIT_API.local.md A-25).
    let fut = asyncnet.dial(host, Port(port), buffered = false)
    if not (await withTimeout(fut, connectTimeoutMs)):
      # `dial` tidak bisa dibatalkan, dan soketnya baru ada saat future selesai:
      # tutup lewat callback supaya fd tidak bocor. Probe tcp berjalan tiap putaran
      # (bandingkan jalur gagal yang ditutup di `finally`, A-02).
      fut.addCallback(proc (f: Future[AsyncSocket]) =
        if not f.failed:
          let selesai = f.read()
          if not selesai.isClosed:
            selesai.close())
      raise newException(TimeoutError, "connect melewati " & $connectTimeoutMs & " ms")
    sock = fut.read()
    result.up = true
  except CatchableError as e:
    result.error = some(e.msg)
  finally:
    # Lihat `server/probe.nim`: klien tanpa finalizer, jalur gagal wajib menutup
    # fd (AUDIT_API.local.md A-02). Probe jenis tcp dijalankan tiap putaran.
    if not sock.isNil and not sock.isClosed:
      sock.close()
  result.latencyMs = some(int((epochTime() - mulai) * 1000))

proc catatHasil*(db: Db, m: Monitor, r: HasilProbe,
    failThreshold: int): Outcome =
  ## Transaksi pendek: tulis hasil cek + transisi insiden (parity
  ## `MonitorCheckService.record`). Notifikasi dikirim PEMANGGIL, di luar
  ## transaksi.
  result = Outcome(verdict: vNone)
  withTx db:
    db.recordCheck(m.id, r.up, r.statusCode, r.latencyMs, r.error)
    let insiden = db.openIncidentId(m.id)
    if not r.up and insiden.isNone:
      # Histeresis: jangan buka insiden sebelum N hasil cek terbaru semuanya
      # gagal (anti-flapping).
      if not db.recentAllDown(m.id, failThreshold):
        return
      db.insertIncident(m.id, r.error)
      result = Outcome(verdict: vDown, cause: r.error)
    elif r.up and insiden.isSome:
      db.resolveIncident(insiden.get)
      result = Outcome(verdict: vUp)
  # AC-2.8: one row per transition, never per tick. The hysteresis above already
  # decides what counts as a transition, so this only has to publish it.
  case result.verdict
  of vDown:
    var attrs = newJObject()
    attrs["monitor"] = %truncateUtf8(m.name, maxAttrStringLen)
    if result.cause.isSome:
      attrs["cause"] = %truncateUtf8(result.cause.get, maxAttrStringLen)
    discard submit(OpsEventRow(kind: "probe.down", severity: "error",
      ts: eventTsNow(), attrsJson: $attrs))
  of vUp:
    var attrs = newJObject()
    attrs["monitor"] = %truncateUtf8(m.name, maxAttrStringLen)
    if r.latencyMs.isSome:
      attrs["latency_ms"] = %r.latencyMs.get
    discard submit(OpsEventRow(kind: "probe.up", severity: "info",
      ts: eventTsNow(), attrsJson: $attrs))
  of vNone:
    discard

proc cekPush*(db: Db, m: Monitor, failThreshold: int): Outcome =
  ## Monitor push: status dari heartbeat terakhir (tanpa I/O jaringan).
  let usia = db.lastHeartbeatSeconds(m.id)
  var r = HasilProbe(up: false)
  if usia.isNone:
    r.error = some("no heartbeat yet")
  else:
    r.up = usia.get <= m.intervalSec * 2
    if not r.up:
      r.error = some("heartbeat kedaluwarsa")
  catatHasil(db, m, r, failThreshold)

proc putaran*(db: Db, cfg: Config) {.async, gcsafe.} =
  ## Satu putaran: cek semua monitor aktif.
  var monitors: seq[Monitor]
  try:
    monitors = db.findActive()
  except CatchableError as e:
    log.error("monitor: gagal memuat daftar monitor: " & e.msg)
    return

  # Probe jaringan dijalankan BERSAMAAN, pencatatan tetap berurutan: `withTx`
  # memakai satu koneksi transaksi milik seluruh proses (lihat AGENTS §8 #7),
  # jadi dua penulisan serentak akan menulis ke koneksi yang sama. Dengan 12
  # monitor dan timeout 15 dtk, putaran serial bisa mencapai menit dan
  # deteksi DOWN tertunda jauh melewati interval 60 dtk.
  #
  # F-11: target terlarang tidak pernah didial. Pemeriksaannya di sini, bukan di
  # dalam `probeHttp`/`probeTcp`, supaya dua fungsi itu tetap murni dialer dan
  # test-nya (t24) bisa memakai server stub loopback — jalur produksi tetap
  # melewati penjaga ini untuk setiap monitor yang tersimpan, termasuk baris
  # lama yang dibuat sebelum penjaga ada.
  var probe: seq[Future[HasilProbe]]
  var diblokir = newSeq[bool](monitors.len)
  for i, m in monitors:
    if m.kind != "push":
      if forbiddenHost(hostFromTarget(m.kind, m.url)):
        diblokir[i] = true
      else:
        probe.add (if m.kind == "tcp": probeTcp(m.url) else: probeHttp(m.url))

  var idx = 0
  for i, m in monitors:
    try:
      let outcome =
        if m.kind == "push":
          cekPush(db, m, cfg.monitorFailThreshold)
        elif diblokir[i]:
          catatHasil(db, m,
            HasilProbe(up: false, error: some("target not allowed")),
            cfg.monitorFailThreshold)
        else:
          let fut = probe[idx]
          inc idx # sebelum `await`: kalau probe ini melempar, monitor berikutnya
                   # tetap mengambil future-nya sendiri
          let hasil = await fut
          catatHasil(db, m, hasil, cfg.monitorFailThreshold)
      case outcome.verdict
      of vDown: await notifier.kirimDown(cfg, m, outcome.cause)
      of vUp: await notifier.kirimUp(cfg, m)
      of vNone: discard
    except CatchableError as e:
      # Satu monitor gagal TIDAK menghentikan putaran.
      log.warn("monitor: cek '" & m.name & "' gagal: " & e.msg)
  lastRunEpoch = int64(epochTime())

proc collectorWatch(db: Db, cfg: Config) {.async, gcsafe.} =
  ## AC-2.11: a collector that stopped is visible through the same notifier
  ## path. The cursor mtime is "last successful run"; the incident is opened
  ## once per open window, the event once per stale window, and a fresh mtime
  ## closes the incident. An empty cursor path disables all of it, so a local
  ## run stays quiet.
  try:
    if cfg.collectorCursor.len == 0:
      return
    let stale =
      if cfg.collectorStaleSeconds > 0: cfg.collectorStaleSeconds else: 600
    let nowSec = int(epochTime())
    var umur = stale + 1
    if fileExists(cfg.collectorCursor):
      umur = nowSec - int(getLastModificationTime(cfg.collectorCursor).toUnix)
    if umur > stale:
      var attrs = newJObject()
      attrs["cause"] = %("no collector run in " & $umur & "s")
      discard submit(OpsEventRow(kind: "collector.miss", severity: "warn",
        ts: eventTsNow(), attrsJson: $attrs,
        dedupeKey: "collector.miss:" & $(int64(nowSec) div int64(stale))))
      if db.openIncident("collector", "collector.miss", eventTsNow()):
        log.warn("monitor: collector tampak mati (cursor " & $umur & " dtk)")
        await notifier.kirim(cfg, "fond collector: no successful run for " &
          $umur & "s (threshold " & $stale & "s).")
    elif db.resolveIncidents("collector", "collector.miss", eventTsNow()) > 0:
      log.info("monitor: collector pulih, insiden collector.miss ditutup")
  except CatchableError as e:
    log.warn("monitor: watchdog collector gagal: " & e.msg)

proc selfCheck*(db: Db, cfg: Config) {.async, gcsafe.} =
  ## Watchdog internal: hasil cek terakhir DAN putaran saat ini sama-sama tua
  ## → scheduler dianggap macet.
  try:
    let usia = db.secondsSinceLastCheck()
    let ageSec = if usia.isSome: usia.get else: high(int)
    let sejakPutaran = int64(epochTime()) - lastRunEpoch
    if ageSec > cfg.monitorStaleSeconds and
        sejakPutaran > int64(cfg.monitorStaleSeconds):
      log.error("monitor: PERINGATAN scheduler macet (cek terakhir " &
        $ageSec & " dtk lalu)")
      # AC-2.9: the fact that telemetry stopped is itself an event, once per
      # stale window (`missDedupeKey`), not once per tick.
      var attrs = newJObject()
      attrs["cause"] = %("no check in " & $ageSec & "s")
      discard submit(OpsEventRow(kind: "probe.miss", severity: "warn",
        ts: eventTsNow(), attrsJson: $attrs,
        dedupeKey: missDedupeKey(cfg.monitorStaleSeconds, epochTime())))
      await notifier.kirimMacet(cfg, ageSec)
  except CatchableError as e:
    log.warn("monitor: self-check gagal: " & e.msg)
  # Separate try inside collectorWatch: a monitor-check failure above must not
  # swallow the collector's own verdict.
  await collectorWatch(db, cfg)

proc purge*(db: Db, cfg: Config) =
  try:
    let n = db.purgeOldChecks(cfg.monitorRetentionDays)
    log.info("monitor: purge retensi " & $cfg.monitorRetentionDays &
      " hari selesai, " & $n & " baris dihapus")
  except CatchableError as e:
    log.warn("monitor: purge gagal: " & e.msg)

proc purgeSesi*(db: Db) =
  ## Retensi `user_session` (padanan `SessionScheduler.java`). Selalu menulis
  ## log, termasuk saat 0 baris, supaya "log kosong" tidak ambigu.
  try:
    let n = db.deleteExpiredSessions()
    log.info("auth: purge sesi kedaluwarsa selesai, " & $n & " baris dihapus")
  except CatchableError as e:
    log.warn("auth: purge sesi gagal: " & e.msg)

proc purgeOps*(db: Db) =
  ## Retensi platform ops (AC-1.11): satu baris log per tabel, termasuk saat 0.
  try:
    let n = db.purgeOpsEvents(eventRetentionDays)
    log.info("ops: purge retensi event " & $eventRetentionDays &
      " hari selesai, " & $n & " baris dihapus")
  except CatchableError as e:
    log.warn("ops: purge event gagal: " & e.msg)
  try:
    let n = db.purgeOpsHourly(hourlyRetentionDays)
    log.info("ops: purge retensi rollup " & $hourlyRetentionDays &
      " hari selesai, " & $n & " baris dihapus")
  except CatchableError as e:
    log.warn("ops: purge rollup gagal: " & e.msg)

proc rollupOps*(db: Db) =
  ## Rollup per jam (AC-1.12). Idempoten: hanya jam yang sudah lewat, dan
  ## upsert menimpa hasil sebelumnya.
  try:
    let n = db.fillOpsHourly()
    log.info("ops: rollup per jam selesai, " & $n & " baris ditulis")
  except CatchableError as e:
    log.warn("ops: rollup per jam gagal: " & e.msg)

proc pingWatchdog*(cfg: Config) {.async, gcsafe.} =
  ## Dead man's switch: lapor "hidup" ke layanan luar. No-op bila belum diisi.
  try:
    let hasil = await mintaAsync("GET", cfg.watchdogUrl,
      connectMs = connectTimeoutMs, requestMs = requestTimeoutMs)
    if hasil.code == 0:
      log.warn("watchdog: gagal ping: " & hasil.error)
    elif hasil.code >= 300:
      log.warn("watchdog: respons tak terduga HTTP " & $hasil.code)
  except CatchableError as e:
    log.warn("watchdog: gagal ping: " & e.msg)

proc jedaKeJam*(jam, menit: int): int =
  ## Milidetik sampai pukul `jam:menit` berikutnya (waktu lokal, seperti cron
  ## `0 30 3 * * ?` di Java). Diekspor agar bisa diuji langsung (A-47).
  let sekarang = now()
  let target = dateTime(sekarang.year, sekarang.month, sekarang.monthday,
    jam, menit, 0, zone = local())
  let berikut = if target <= sekarang: target + initDuration(days = 1) else: target
  max(1000, int((berikut - sekarang).inMilliseconds))

proc startMonitorScheduler*(db: Db, cfg: Config) =
  ## Padanan `@Scheduled` Java + watchdog eksternal.
  ##
  ## Putaran pertama dijalankan segera setelah start (bukan menunggu satu
  ## interval) supaya status langsung terisi setelah restart; selanjutnya setiap
  ## `roundSeconds`.
  if not cfg.schedulerEnabled:
    log.info("monitor: scheduler dimatikan (FOND_SCHEDULER_ENABLED=false)")
    return

  proc loopPutaran() {.async, gcsafe.} =
    while true:
      await putaran(db, cfg)
      await sleepAsync(roundSeconds * 1000)

  proc loopSelfCheck() {.async, gcsafe.} =
    while true:
      await sleepAsync(selfCheckSeconds * 1000)
      await selfCheck(db, cfg)

  proc loopPurge() {.async, gcsafe.} =
    while true:
      await sleepAsync(jedaKeJam(3, 30))
      purge(db, cfg)
      purgeOps(db)

  proc loopRollupOps() {.async, gcsafe.} =
    ## Hourly rollup: one pass at start (catch up after a restart), then hourly.
    while true:
      rollupOps(db)
      await sleepAsync(60 * 60 * 1000)

  proc loopPurgeSesi() {.async, gcsafe.} =
    while true:
      await sleepAsync(jedaKeJam(3, 15))
      purgeSesi(db)

  proc loopWatchdog() {.async, gcsafe.} =
    while true:
      if cfg.watchdogUrl.len > 0:
        await pingWatchdog(cfg)
      await sleepAsync(selfCheckSeconds * 1000)

  asyncCheck loopPutaran()
  asyncCheck loopSelfCheck()
  asyncCheck loopPurge()
  asyncCheck loopPurgeSesi()
  asyncCheck loopRollupOps()
  asyncCheck loopWatchdog()
  log.info("monitor: scheduler aktif (putaran " & $roundSeconds &
    " dtk, ambang kegagalan " & $cfg.monitorFailThreshold & ")")
