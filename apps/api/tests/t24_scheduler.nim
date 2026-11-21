## Test N24: scheduler monitor (probe + histeresis + insiden), notifier Telegram,
## dan watchdog — terhadap Postgres lokal + server stub lokal.
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t24_scheduler.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_monitor24
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## ASLI repo Java, jadi SQL-nya diuji terhadap skema sebenarnya. DB ini KHUSUS
## berkas ini (fond_monitor22/23 milik t22/t23) supaya suite bisa paralel (A-49).
##
## Jalur jaringan diuji terhadap server stub lokal (server kita sendiri di port
## 18770): probe HTTP (2xx vs 5xx), TCP (port hidup vs mati), dan POST Telegram
## (badan JSON yang benar-benar diterima). Path `/botTEST/sendMessage` sengaja
## literal, karena router kita mencocokkan path per segmen (param = satu segmen
## penuh) — jadi token uji bernilai "TEST".
##
## Stub dinyalakan sendiri oleh berkas ini lewat `ensureStub()` (sekali), jadi
## tidak ada ketergantungan urutan test (A-49). Port "mati" memakai `portMati`
## yang tidak dipakai berkas test lain (dulu `stubPort + 1` = 18771 = port t22).

import std/[asyncdispatch, asyncnet, json, nativesockets, options, os, strutils,
  times, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/monitor/[httpx, notifier, repository, scheduler]
import ../src/ops/[writer]
import ./helpers

const
  stubPort = 18770
  stubDuaPort = 18781   ## server kedua untuk uji httpx (bukan 18773 = port t25)
  portMati = 18799      ## sengaja tidak ada yang mendengarkan
                        ## (dulu `stubPort + 1` = 18771 = port server t22)

proc testCfg(telegram = false): Config =
  var host, port, user, password: string
  testDbEnv(host, port, user, password)
  Config(profile: "dev", port: 0, dbHost: host, dbPort: parseInt(port),
    dbName: "fond_monitor24", dbUser: user, dbPassword: password,
    cookieSecure: false, monitorFailThreshold: 1, schedulerEnabled: true,
    telegramBotToken: (if telegram: "TEST" else: ""),
    telegramChatId: (if telegram: "12345" else: ""))

let db = openDb(testCfg())

# ── server stub ─────────────────────────────────────────────────────────────

var badanTerakhir = ""
var kodeStub = 200
var telegramDiterima = 0   ## cacah POST Telegram yang sampai ke stub
var watchdogDiterima = 0   ## cacah ping watchdog yang sampai ke stub
var telegramPutus = 0      ## cacah koneksi yang ditutup tanpa balasan (code 0)
var putusMode = false      ## bila true, POST Telegram dijawab dengan EOF (code 0)

proc daftarkanStub() =
  get("/ok", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http200, "ok", newHttpHeaders({"Content-Type": "text/plain"})))
  get("/gagal", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http500, "gagal", newHttpHeaders({"Content-Type": "text/plain"})))
  get("/watchdog", proc (ctx: Ctx) {.async, gcsafe.} =
    {.cast(gcsafe).}:
      inc watchdogDiterima
    await ctx.req.respond(Http200, "ok", newHttpHeaders({"Content-Type": "text/plain"})))
  get("/watchdog-gagal", proc (ctx: Ctx) {.async, gcsafe.} =
    {.cast(gcsafe).}:
      inc watchdogDiterima
    await ctx.req.respond(Http500, "gagal", newHttpHeaders({"Content-Type": "text/plain"})))

  get("/drip", proc (ctx: Ctx) {.async, gcsafe.} =
    # Kepala langsung, lalu 1 byte tiap 200 ms: meniru target yang mengalirkan
    # data pelan (regresi A-03 di `httpx`).
    await ctx.req.client.send(
      "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\n")
    for _ in 0 ..< 20:
      await ctx.req.client.send("x")
      await sleepAsync(200))
  get("/besar", proc (ctx: Ctx) {.async, gcsafe.} =
    # 2 MB dalam 4 potongan: klien harus berhenti di `maxBadanRespons`.
    await ctx.req.client.send(
      "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n\r\n")
    let potongan = repeat('a', 512 * 1024)
    for _ in 0 ..< 4:
      await ctx.req.client.send(potongan))
  post("/botTEST/sendMessage", proc (ctx: Ctx) {.async, gcsafe.} =
    # Global test (hanya diubah test ini, di proses single-thread): klaim eksplisit.
    var kode = Http200
    var putus = false
    {.cast(gcsafe).}:
      badanTerakhir = ctx.body
      inc telegramDiterima
      putus = putusMode
      kode = HttpCode(kodeStub)
    if putus:
      # Tanpa respons: koneksi ditutup → klien melihat EOF (code 0). Meniru
      # kegagalan transport pada jalur notifier.
      {.cast(gcsafe).}:
        inc telegramPutus
      return
    await ctx.req.respond(kode, "{}",
      newHttpHeaders({"Content-Type": "application/json"})))

var stubStarted = false

proc ensureStub() =
  ## Nyalakan stub sekali saja. Test yang butuh stub memanggil ini sendiri,
  ## jadi tidak ada test yang bergantung pada test sebelumnya (A-49). `start`
  ## menjalankan bind/listen secara sinkron sampai `await accept` pertama, jadi
  ## setelah ini soket sudah siap menerima.
  if stubStarted:
    return
  stubStarted = true
  daftarkanStub()
  asyncCheck start(stubPort)

# ── responder mentah (AF_INET/AF_INET6) untuk uji A-23/A-24/A-25 ─────────────

var hostTercatat = ""
var tersambung = 0

proc layaniStub(srv: AsyncSocket) {.async.} =
  ## Balas HTTP 200 minimal sambil mencatat kepala Host dan mencacah koneksi.
  ## `accept` yang gagal ditelan supaya soket yang ditutup tidak mematikan proses.
  while true:
    var c: AsyncSocket
    try:
      c = await srv.accept()
    except CatchableError:
      return
    {.cast(gcsafe).}:
      inc tersambung
    var buf = ""
    while not buf.contains("\r\n\r\n"):
      let potongan = await c.recv(1024)
      if potongan.len == 0:
        break
      buf.add potongan
    for baris in buf.split("\r\n"):
      if baris.toLowerAscii.startsWith("host:"):
        {.cast(gcsafe).}:
          hostTercatat = baris["host:".len .. ^1].strip()
    await c.send(
      "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
    if not c.isClosed:
      c.close()

proc bukaStub(host: string, port: int): AsyncSocket =
  result = newAsyncSocket(if host.contains(':'): AF_INET6 else: AF_INET,
    buffered = false)
  result.setSockOpt(OptReuseAddr, true)
  result.bindAddr(Port(port), host)
  result.listen()
  asyncCheck layaniStub(result)

proc monitorContoh(nama, url: string, kind = "http"): int64 =
  let id = db.create(nama, url, kind, 60)
  doAssert id > 0
  id

proc toMonitorAktif(id: int64): Monitor =
  let m = db.findById(id)
  doAssert m.isSome, "monitor not found"
  m.get

proc hasilUp(): HasilProbe =
  HasilProbe(up: true, statusCode: some(200), latencyMs: some(3), error: none(string))

proc hasilDown(kode = 500): HasilProbe =
  HasilProbe(up: false, statusCode: some(kode), latencyMs: some(4),
    error: some("HTTP " & $kode))

suite "scheduler monitor (N24)":
  setup:
    resetSchema(db)

  test "histeresis: insiden baru dibuka setelah N kegagalan beruntun":
    let id = monitorContoh("mon-1", "https://contoh.test")
    let m = toMonitorAktif(id)

    # Ambang 2: gagal pertama belum cukup bukti (anti-flapping).
    check catatHasil(db, m, hasilDown(), 2).verdict == vNone
    check db.openIncidentId(id).isNone

    let kedua = catatHasil(db, m, hasilDown(503), 2)
    check kedua.verdict == vDown
    check kedua.cause.get == "HTTP 503"
    check db.openIncidentId(id).isSome

    # Gagal ketiga: insiden sudah terbuka, tidak dibuka lagi.
    check catatHasil(db, m, hasilDown(), 2).verdict == vNone
    let row = db.queryOne(
      "SELECT count(*) AS n FROM incident WHERE monitor_id = ? AND resolved_at IS NULL",
      arg(int(id)))
    check row.get.intv("n") == 1

    # Pulih: insiden ditutup.
    check catatHasil(db, m, hasilUp(), 2).verdict == vUp
    check db.openIncidentId(id).isNone

  test "monitor push: heartbeat segar = up, kedaluwarsa = down":
    let id = monitorContoh("mon-push", "http://127.0.0.1/heartbeat", "push")
    let m = toMonitorAktif(id)

    # Belum ada heartbeat sama sekali.
    let pertama = cekPush(db, m, 1)
    check pertama.verdict == vDown
    check pertama.cause.get == "no heartbeat yet"

    # Heartbeat baru -> pulih (insiden ditutup). Token push dibuat seperti
    # service (kind push -> satu token unik).
    let token = db.createPushToken(id)
    db.touchHeartbeat(token)
    check cekPush(db, m, 1).verdict == vUp

    # Heartbeat tua (interval 60 dtk -> kedaluwarsa di atas 120 dtk).
    discard db.exec(
      "UPDATE push_heartbeat SET last_seen_at = now() - interval '1 hour' " &
      "WHERE monitor_id = ?", arg(int(id)))
    let ketiga = cekPush(db, m, 1)
    check ketiga.verdict == vDown
    check ketiga.cause.get == "heartbeat kedaluwarsa"

  test "probe HTTP: 2xx hidup, 5xx mati dengan sebab 'HTTP <kode>'":
    ensureStub()
    waitFor sleepAsync(200)

    let hidup = waitFor probeHttp("http://127.0.0.1:" & $stubPort & "/ok")
    check hidup.up
    check hidup.statusCode.get == 200
    check hidup.latencyMs.isSome

    let mati = waitFor probeHttp("http://127.0.0.1:" & $stubPort & "/gagal")
    check not mati.up
    check mati.statusCode.get == 500
    check mati.error.get == "HTTP 500"

    # Port yang tidak ada -> tidak sampai balasan, ada pesan error transport.
    let jauh = waitFor probeHttp("http://127.0.0.1:" & $portMati & "/ok")
    check not jauh.up
    check jauh.statusCode.isNone
    check jauh.error.get.len > 0

  test "probe TCP: port hidup vs mati vs format salah":
    ensureStub()
    waitFor sleepAsync(200)

    let hidup = waitFor probeTcp("127.0.0.1:" & $stubPort)
    check hidup.up

    let mati = waitFor probeTcp("127.0.0.1:" & $portMati)
    check not mati.up
    check mati.error.get.len > 0

    let salah = waitFor probeTcp("tanpa-port")
    check not salah.up
    check salah.error.get == "tcp format must be host:port"

  test "putaran: probe + catat + transisi insiden bekerja bersama":
    ensureStub()
    waitFor sleepAsync(200)
    # Monitor seed (URL publik) dimatikan supaya putaran hanya menyentuh stub
    # lokal: deterministik, tanpa jaringan luar.
    discard db.exec("UPDATE monitor SET active = false")
    let id = monitorContoh("mon-stub", "http://127.0.0.1:" & $stubPort & "/gagal")
    let cfg = testCfg()
    waitFor putaran(db, cfg)

    let row = db.queryOne(
      "SELECT count(*) AS n FROM check_result WHERE monitor_id = ? AND up = false",
      arg(int(id)))
    check row.get.intv("n") == 1
    check db.openIncidentId(id).isSome      # ambang 1 di cfg
    check lastRunEpoch > 0

  test "retensi: hanya riwayat tua yang dihapus":
    let id = monitorContoh("mon-purge", "https://contoh.test")
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up, checked_at) " &
      "VALUES (?, true, now() - interval '30 days')", arg(int(id)))
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up) VALUES (?, true)", arg(int(id)))

    check db.purgeOldChecks(14) == 1
    let sisa = db.queryOne(
      "SELECT count(*) AS n FROM check_result WHERE monitor_id = ?", arg(int(id)))
    check sisa.get.intv("n") == 1

  test "retensi sesi: hanya sesi kedaluwarsa yang dihapus":
    let u = db.queryOne(
      "INSERT INTO app_user (username, display_name, password_hash) " &
      "VALUES ('purge-user', 'Purge', 'x') RETURNING id")
    let uid = int64(u.get.intv("id"))
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, 'basi', now() - interval '1 hour')", arg($uid))
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, 'hidup', now() + interval '1 day')", arg($uid))

    purgeSesi(db)

    let basi = db.queryOne(
      "SELECT count(*) AS n FROM user_session WHERE token_hash = 'basi'")
    let hidup = db.queryOne(
      "SELECT count(*) AS n FROM user_session WHERE token_hash = 'hidup'")
    check basi.get.intv("n") == 0
    check hidup.get.intv("n") == 1

  test "watchdog internal: usia cek terbaru dihitung dari DB":
    let id = monitorContoh("mon-usia", "https://contoh.test")
    check db.secondsSinceLastCheck().isNone     # belum ada hasil cek

    let m = toMonitorAktif(id)
    check catatHasil(db, m, hasilUp(), 1).verdict == vNone
    let usia = db.secondsSinceLastCheck()
    check usia.isSome
    check usia.get < 60

  test "notifier: teks pesan sama seperti Java":
    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    check pesanDown(m, some("HTTP 503")) ==
      "🔴 DOWN: sds (HTTP 503)\nhttps://sds.qouver.com"
    check pesanDown(m, none(string)) == "🔴 DOWN: sds\nhttps://sds.qouver.com"
    check pesanUp(m) == "🟢 UP: sds\nhttps://sds.qouver.com"
    check pesanMacet(301) ==
      "⚠️ fond monitor: scheduler looks STUCK (no new check for 301s)."

  test "notifier: tanpa Telegram = no-op (tidak menyentuh jaringan)":
    ensureStub()
    # Arahkan ke stub yang MENCACAH hit: no-op tidak boleh mengirim apa pun.
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    telegramDiterima = 0
    badanTerakhir = ""

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimDown(testCfg(), m, some("HTTP 503"))
    waitFor kirimMacet(testCfg(), 300)

    check telegramDiterima == 0     # tidak ada POST sama sekali
    check badanTerakhir.len == 0

  test "notifier: POST Telegram mengirim chat_id + text ke path yang benar":
    ensureStub()
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    telegramDiterima = 0
    badanTerakhir = ""
    kodeStub = 200

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimDown(testCfg(telegram = true), m, some("HTTP 503"))

    check telegramDiterima == 1     # benar-benar sampai ke endpoint
    check badanTerakhir.len > 0
    let badan = parseJson(badanTerakhir)
    check badan["chat_id"].getStr == "12345"
    check badan["text"].getStr == "🔴 DOWN: sds (HTTP 503)\nhttps://sds.qouver.com"

  test "notifier: Telegram non-2xx tidak melempar (cabang else dieksekusi)":
    ensureStub()
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    telegramDiterima = 0
    # Stub balas 500: notifier mengambil cabang "gagal (HTTP 500)", bukan
    # cabang sukses. Dulu test ini men-set kodeStub=500 lalu langsung pindah ke
    # port mati, sehingga cabang ini tak pernah jalan (A-48).
    kodeStub = 500

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimUp(testCfg(telegram = true), m)

    check kodeStub == 500           # respons yang diterima memang non-2xx
    check telegramDiterima == 1     # request mencapai stub (cabang dieksekusi)

  test "notifier: kegagalan transport (code 0) tidak melempar":
    ensureStub()
    # Server menerima lalu menutup tanpa balasan -> klien melihat EOF (code 0);
    # notifier mengambil cabang `code == 0` dan tidak boleh melempar.
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    telegramPutus = 0
    putusMode = true

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimDown(testCfg(telegram = true), m, some("HTTP 503"))

    check telegramPutus == 1        # koneksi benar-benar dibuat lalu diputus
    putusMode = false

    # Koneksi ditolak (port mati) juga harus ditelan — tanpa exception.
    telegramApiBase = "http://127.0.0.1:" & $portMati
    waitFor kirimUp(testCfg(telegram = true), m)

  test "scheduler mati bila FOND_SCHEDULER_ENABLED=false (parity capture golden)":
    var host, port, user, password: string
    testDbEnv(host, port, user, password)
    let cfg = Config(profile: "prod", port: 0, dbHost: host, dbPort: parseInt(port),
      dbName: "fond_monitor24", dbUser: user, dbPassword: password,
      cookieSecure: true, schedulerEnabled: false)
    # Saat dimatikan, tidak ada putaran yang boleh berjalan (putaran terakhir
    # tidak bergeser) — inilah yang membuat capture golden tetap deterministik.
    let sebelum = lastRunEpoch
    startMonitorScheduler(db, cfg)
    check lastRunEpoch == sebelum

# ── inti scheduler yang dulu tak diuji (A-47) ────────────────────────────────

suite "scheduler: inti (A-47)":
  setup:
    resetSchema(db)

  test "jedaKeJam: target beberapa jam, dan yang sudah lewat -> besok":
    # Target 2 jam dari sekarang (dibulatkan ke menit) -> jarak ~2 jam. Konstruksi
    # `dateTime(...)` memakai jam:menit dari waktu lokal, jadi lintas tengah malam
    # pun tetap ~2 jam.
    let dua = now() + initDuration(hours = 2)
    let j = jedaKeJam(dua.hour, dua.minute)
    check j >= 2 * 3600 * 1000 - 61_000
    check j <= 2 * 3600 * 1000

    # Jam:menit saat ini sudah lewat detik ini -> target berikutnya besok.
    let sekarang = now()
    let besok = jedaKeJam(sekarang.hour, sekarang.minute)
    check besok > 23 * 3600 * 1000
    check besok <= 24 * 3600 * 1000

  test "purge: hanya riwayat lebih tua dari retensi yang dihapus":
    let id = monitorContoh("mon-purge-a47", "https://contoh.test")
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up, checked_at) " &
      "VALUES (?, true, now() - interval '30 days')", arg(int(id)))
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up) VALUES (?, true)", arg(int(id)))

    var cfg = testCfg()
    cfg.monitorRetentionDays = 14
    purge(db, cfg)           # jalur `purge` membaca cfg.monitorRetentionDays

    let sisa = db.queryOne(
      "SELECT count(*) AS n FROM check_result WHERE monitor_id = ?", arg(int(id)))
    check sisa.get.intv("n") == 1

  test "selfCheck: cek terakhir tua -> notifikasi STUCK, cek segar -> diam":
    ensureStub()
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    kodeStub = 200
    badanTerakhir = ""

    let id = monitorContoh("mon-macet", "https://contoh.test")
    # Hasil cek terakhir tua (1 jam) DAN putaran terakhir tua -> macet.
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up, checked_at) " &
      "VALUES (?, true, now() - interval '1 hour')", arg(int(id)))
    lastRunEpoch = 1
    var cfg = testCfg(telegram = true)
    cfg.monitorStaleSeconds = 60
    waitFor selfCheck(db, cfg)
    check badanTerakhir.len > 0
    check badanTerakhir.contains("STUCK")

    # Hasil cek segar + putaran baru -> tidak macet, tidak ada notifikasi.
    badanTerakhir = ""
    let m = toMonitorAktif(id)
    discard catatHasil(db, m, hasilUp(), 1)
    lastRunEpoch = int64(epochTime())
    waitFor selfCheck(db, cfg)
    check badanTerakhir.len == 0

  test "pingWatchdog: ping ke URL terkonfigurasi; 2xx & non-2xx ditelan":
    ensureStub()
    var cfg = testCfg()
    cfg.watchdogUrl = "http://127.0.0.1:" & $stubPort & "/watchdog"
    watchdogDiterima = 0
    waitFor pingWatchdog(cfg)
    check watchdogDiterima == 1

    # Respons non-2xx hanya dicatat, tidak melempar.
    cfg.watchdogUrl = "http://127.0.0.1:" & $stubPort & "/watchdog-gagal"
    watchdogDiterima = 0
    waitFor pingWatchdog(cfg)
    check watchdogDiterima == 1

suite "klien HTTP (httpx) — ketahanan baca badan":
  test "badan mengalir pelan / raksasa tidak menahan loop (regresi A-03)":
    ensureStub()
    asyncCheck start(stubDuaPort)
    let base = "http://127.0.0.1:" & $stubDuaPort

    # Kesiapan: bind selesai begitu ada balasan pertama.
    var siap = false
    for _ in 0 ..< 40:
      let hangat = waitFor mintaAsync("GET", base & "/ok", connectMs = 500,
        requestMs = 500)
      if hangat.code != 0:
        siap = true
        break
      waitFor sleepAsync(50)
    check siap

    # (a) 1 byte tiap 200 ms selama 4 detik: deadline TOTAL harus memutus di
    # sekitar `requestMs`, bukan menunggu seluruh aliran selesai.
    let mulai = epochTime()
    let pelan = waitFor mintaAsync("GET", base & "/drip", connectMs = 2000,
      requestMs = 1000)
    let durasi = epochTime() - mulai
    check pelan.code == 0            # deadline total dilewati = gagal (parity Java)
    check pelan.error.len > 0
    check durasi < 3.0               # 20 × 200 ms = 4 dtk bila loop tak dibatasi

    # (b) 2 MB: status tetap terpakai (Java membuang badan, bukan menolak),
    # tapi badan berhenti di batas — bukan diserap semuanya.
    let besar = waitFor mintaAsync("GET", base & "/besar", connectMs = 2000,
      requestMs = 5000)
    check besar.code == 200
    check besar.body.len > 0
    check besar.body.len <= maxBadanRespons + 8192

suite "probe: port, Host, IPv6 (A-23/A-24/A-25)":
  test "port di luar 1..65535 ditolak, tidak dipotong (regresi A-23)":
    # Listener di port acak Q; port palsu = 65536 + Q. Bila `Port()` memotong
    # modulo 65536 (bug lama), probe akan menghubungi Q dan `tersambung` > 0.
    tersambung = 0
    let srv = bukaStub("127.0.0.1", 0)
    let (_, p) = srv.getLocalAddr()
    let palsu = 65536 + int(p)

    let tcp = waitFor probeTcp("127.0.0.1:" & $palsu)
    check not tcp.up
    check tcp.error.get.contains("out of range")

    let http = waitFor probeHttp("http://127.0.0.1:" & $palsu & "/ok")
    check not http.up
    check http.error.get.contains("out of range")

    waitFor sleepAsync(100)
    check tersambung == 0        # tidak pernah menghubungi port hasil potongan

  test "Host memuat port non-standar (regresi A-24)":
    let srv = bukaStub("127.0.0.1", 0)
    let (_, p) = srv.getLocalAddr()
    let h = waitFor mintaAsync("GET", "http://127.0.0.1:" & $int(p) & "/catat")
    check h.code == 200
    check hostTercatat == "127.0.0.1:" & $int(p)

  test "mintaAsync menjangkau loopback IPv6 ::1 (regresi A-25)":
    let srv = bukaStub("::1", 0)
    let (_, p) = srv.getLocalAddr()
    let h = waitFor mintaAsync("GET", "http://[::1]:" & $int(p) & "/ok",
      connectMs = 2000, requestMs = 2000)
    check h.code == 200

# Suite ini SENGAJA ditaruh paling akhir: `startMonitorScheduler` menjadwalkan
# lima loop tak berujung (`asyncCheck`, pola sama seperti `start(...)` server di
# t22/t23). Test ini hanya membutuhkan putaran PERTAMA yang dijalankan langsung
# setelah start; setelah itu loop tertidur (`roundSeconds` = 60 dtk dst) dan
# tidak pernah dijalankan lagi karena suite berakhir. Tidak ada `runForever`,
# jadi proses keluar normal — tidak ada test yang menggantung.
suite "scheduler aktif (A-47)":
  test "startMonitorScheduler aktif: putaran pertama langsung, efek terlihat":
    resetSchema(db)
    ensureStub()
    # Monitor seed ber-URL publik dimatikan supaya putaran hanya menyentuh stub
    # lokal — deterministik dan tanpa jaringan luar.
    discard db.exec("UPDATE monitor SET active = false")
    let id = monitorContoh("mon-aktif", "http://127.0.0.1:" & $stubPort & "/ok")

    let cfg = testCfg()      # schedulerEnabled=true, ambang kegagalan 1
    startMonitorScheduler(db, cfg)

    # Putaran pertama dijalankan sebelum jeda `roundSeconds`; beri kesempatan
    # coroutine berjalan lalu buktikan baris hasil cek benar-benar tercatat.
    waitFor sleepAsync(500)
    let row = db.queryOne(
      "SELECT count(*) AS n FROM check_result WHERE monitor_id = ?", arg(int(id)))
    check row.get.intv("n") >= 1
    check lastRunEpoch > 0

var probeSuiteReady = false

suite "ops probe events (slice 2, AC-2.8/AC-2.9)":
  setup:
    # One reset for the whole suite: the two tests touch different kinds, so the
    # rows from the transition case stay readable as evidence afterwards.
    if not probeSuiteReady:
      resetSchema(db)
      probeSuiteReady = true
    # The writer has no draining loop here: `flushPending` is called by the test,
    # so "one row per transition" is measured on a deterministic queue.
    check writer.configure(db, "fond-monitor24")
    writer.resetWriterStats()

  test "probe.down once per transition, probe.up once on recovery":
    let id = monitorContoh("mon-ops", "https://contoh.test")
    let m = toMonitorAktif(id)

    # Threshold 2: the first failure is not a transition, the second is.
    check catatHasil(db, m, hasilDown(), 2).verdict == vNone
    check catatHasil(db, m, hasilDown(503), 2).verdict == vDown
    check catatHasil(db, m, hasilDown(), 2).verdict == vNone
    check catatHasil(db, m, hasilUp(), 2).verdict == vUp
    discard flushPending(db)

    check writer.pendingCount() == 0
    let down = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE kind = 'probe.down'")
    require down.isSome
    check down.get.intv("n") == 1
    let downRow = db.queryOne(
      "SELECT attrs::text AS attrs FROM ops_event WHERE kind = 'probe.down'")
    require downRow.isSome
    check parseJson(downRow.get.str("attrs"))["cause"].getStr == "HTTP 503"
    check parseJson(downRow.get.str("attrs"))["monitor"].getStr == "mon-ops"

    let up = db.queryOne(
      "SELECT attrs::text AS attrs FROM ops_event WHERE kind = 'probe.up'")
    require up.isSome
    check parseJson(up.get.str("attrs"))["latency_ms"].getInt == 3

  test "probe.miss once per stale window, not once per tick":
    discard monitorContoh("mon-miss", "https://contoh.test")
    # Every recorded check must look old: the recovery in the previous test left
    # a fresh row, and the watchdog reads the newest one.
    discard db.exec(
      "UPDATE check_result SET checked_at = now() - interval '1 hour'")
    lastRunEpoch = 1
    var cfg = testCfg()
    cfg.monitorStaleSeconds = 60   # also the dedupe window
    # Stay away from a window edge so the two ticks provably share one window.
    while (int64(epochTime()) mod 60) > 57:
      waitFor sleepAsync(200)

    waitFor selfCheck(db, cfg)
    waitFor selfCheck(db, cfg)
    discard flushPending(db)

    let row = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE kind = 'probe.miss'")
    require row.isSome
    check row.get.intv("n") == 1

  test "collector watchdog: stale cursor opens one incident, fresh closes it":
    # A fresh check keeps the monitor watchdog quiet, so every Telegram message
    # counted here belongs to the collector branch.
    let id = monitorContoh("mon-collector", "https://contoh.test")
    discard db.exec(
      "INSERT INTO check_result (monitor_id, up, checked_at) " &
        "VALUES (?, true, now())", arg(int(id)))
    lastRunEpoch = int64(epochTime())
    discard writer.configure(db, "fond-monitor24")

    var cfg = testCfg(telegram = true)
    cfg.monitorStaleSeconds = 300
    cfg.collectorCursor = getTempDir() / "fond_collector_cursor_t24.json"
    cfg.collectorStaleSeconds = 60
    writeFile(cfg.collectorCursor, """{"cursor":"x","ts":"x"}""")
    setLastModificationTime(cfg.collectorCursor,
      getTime() - initDuration(hours = 1))
    telegramApiBase = "http://127.0.0.1:" & $stubPort

    # Stay away from a window edge: both ticks must share one stale window.
    while (int64(epochTime()) mod 60) > 57:
      waitFor sleepAsync(200)

    let sebelumPesan = telegramDiterima
    waitFor selfCheck(db, cfg)
    waitFor selfCheck(db, cfg)
    discard flushPending(db)

    let kebuka = db.queryOne(
      "SELECT count(*) AS n FROM ops_incident " &
        "WHERE rule_name = 'collector.miss' AND resolved_at IS NULL")
    require kebuka.isSome
    check kebuka.get.intv("n") == 1
    check telegramDiterima == sebelumPesan + 1

    let event = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE kind = 'collector.miss'")
    require event.isSome
    check event.get.intv("n") == 1

    # A run lands: the incident closes and no second message goes out.
    setLastModificationTime(cfg.collectorCursor, getTime())
    waitFor selfCheck(db, cfg)
    let tertutup = db.queryOne(
      "SELECT count(*) AS n FROM ops_incident " &
        "WHERE rule_name = 'collector.miss' AND resolved_at IS NOT NULL")
    require tertutup.isSome
    check tertutup.get.intv("n") == 1
    let masihBuka = db.queryOne(
      "SELECT count(*) AS n FROM ops_incident " &
        "WHERE rule_name = 'collector.miss' AND resolved_at IS NULL")
    require masihBuka.isSome
    check masihBuka.get.intv("n") == 0
    check telegramDiterima == sebelumPesan + 1
