## Test N24: scheduler monitor (probe + histeresis + insiden), notifier Telegram,
## dan watchdog — terhadap Postgres lokal + server stub lokal.
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t24_scheduler.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_monitor
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## ASLI repo Java, jadi SQL-nya diuji terhadap skema sebenarnya.
##
## Jalur jaringan diuji terhadap server stub lokal (server kita sendiri di port
## 18770): probe HTTP (2xx vs 5xx), TCP (port hidup vs mati), dan POST Telegram
## (badan JSON yang benar-benar diterima). Path `/botTEST/sendMessage` sengaja
## literal, karena router kita mencocokkan path per segmen (param = satu segmen
## penuh) — jadi token uji bernilai "TEST".

import std/[asyncdispatch, asyncnet, json, nativesockets, options, os, strutils,
  times, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/monitor/[httpx, notifier, repository, scheduler]

const stubPort = 18770

proc testCfg(telegram = false): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_monitor", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false, monitorFailThreshold: 1, schedulerEnabled: true,
    telegramBotToken: (if telegram: "TEST" else: ""),
    telegramChatId: (if telegram: "12345" else: ""))

proc findMigrationsDir(): string =
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "apps" / "api" / "db" / "migration"
    if dirExists(cand):
      return cand
    let parent = parentDir(d)
    if parent == d:
      break
    d = parent
  raise newException(ValueError,
    "direktori migrasi tidak ditemukan dari " & getCurrentDir())

let db = openDb(testCfg())

proc resetSchema() =
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")
  let res = runMigrations(db, findMigrationsDir())
  doAssert res.applied.len == 11, "migrasi tidak lengkap: " & $res.applied.len

# ── server stub ─────────────────────────────────────────────────────────────

var badanTerakhir = ""
var kodeStub = 200

proc daftarkanStub() =
  get("/ok", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http200, "ok", newHttpHeaders({"Content-Type": "text/plain"})))
  get("/gagal", proc (ctx: Ctx) {.async, gcsafe.} =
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
    {.cast(gcsafe).}:
      badanTerakhir = ctx.body
      kode = HttpCode(kodeStub)
    await ctx.req.respond(kode, "{}",
      newHttpHeaders({"Content-Type": "application/json"})))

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
  doAssert m.isSome, "monitor tidak ditemukan"
  m.get

proc hasilUp(): HasilProbe =
  HasilProbe(up: true, statusCode: some(200), latencyMs: some(3), error: none(string))

proc hasilDown(kode = 500): HasilProbe =
  HasilProbe(up: false, statusCode: some(kode), latencyMs: some(4),
    error: some("HTTP " & $kode))

suite "scheduler monitor (N24)":
  setup:
    resetSchema()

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
    check pertama.cause.get == "belum ada heartbeat"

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
    daftarkanStub()
    asyncCheck start(stubPort)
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
    let jauh = waitFor probeHttp("http://127.0.0.1:" & $(stubPort + 1) & "/ok")
    check not jauh.up
    check jauh.statusCode.isNone
    check jauh.error.get.len > 0

  test "probe TCP: port hidup vs mati vs format salah":
    let hidup = waitFor probeTcp("127.0.0.1:" & $stubPort)
    check hidup.up

    let mati = waitFor probeTcp("127.0.0.1:" & $(stubPort + 1))
    check not mati.up
    check mati.error.get.len > 0

    let salah = waitFor probeTcp("tanpa-port")
    check not salah.up
    check salah.error.get == "format tcp harus host:port"

  test "putaran: probe + catat + transisi insiden bekerja bersama":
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
      "⚠️ fond monitor: scheduler tampak MACET (tidak ada cek baru 301 dtk)."

  test "notifier: tanpa Telegram = no-op (tidak melempar)":
    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimDown(testCfg(), m, some("HTTP 503"))
    waitFor kirimMacet(testCfg(), 300)
    check true      # sampai sini tanpa exception = lulus

  test "notifier: POST Telegram mengirim chat_id + text ke path yang benar":
    daftarkanStub()
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    badanTerakhir = ""
    kodeStub = 200

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimDown(testCfg(telegram = true), m, some("HTTP 503"))

    check badanTerakhir.len > 0
    let badan = parseJson(badanTerakhir)
    check badan["chat_id"].getStr == "12345"
    check badan["text"].getStr == "🔴 DOWN: sds (HTTP 503)\nhttps://sds.qouver.com"

  test "notifier: kegagalan Telegram tidak melempar":
    daftarkanStub()
    telegramApiBase = "http://127.0.0.1:" & $stubPort
    kodeStub = 500
    # Port mati: kegagalan transport juga harus ditelan.
    telegramApiBase = "http://127.0.0.1:" & $(stubPort + 1)

    let m = Monitor(id: 7, name: "sds", url: "https://sds.qouver.com",
      kind: "http", intervalSec: 60, active: true)
    waitFor kirimUp(testCfg(telegram = true), m)
    check true      # sampai sini tanpa exception = lulus

  test "scheduler mati bila FOND_SCHEDULER_ENABLED=false (parity capture golden)":
    let cfg = Config(profile: "prod", port: 0, dbHost: "/tmp", dbPort: 15433,
      dbName: "fond_monitor", dbUser: "fond_app", dbPassword: "fond_app",
      cookieSecure: true, schedulerEnabled: false)
    # Saat dimatikan, tidak ada putaran yang boleh berjalan (putaran terakhir
    # tidak bergeser) — inilah yang membuat capture golden tetap deterministik.
    let sebelum = lastRunEpoch
    startMonitorScheduler(db, cfg)
    check lastRunEpoch == sebelum

# Server stub tersendiri (port berbeda dari `stubPort`) supaya test ini tidak
# bergantung pada urutan test sebelumnya — kebiasaan yang sengaja dihindari.
const stubDuaPort = 18773

suite "klien HTTP (httpx) — ketahanan baca badan":
  test "badan mengalir pelan / raksasa tidak menahan loop (regresi A-03)":
    daftarkanStub()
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
    check tcp.error.get.contains("tidak sah")

    let http = waitFor probeHttp("http://127.0.0.1:" & $palsu & "/ok")
    check not http.up
    check http.error.get.contains("tidak sah")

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

