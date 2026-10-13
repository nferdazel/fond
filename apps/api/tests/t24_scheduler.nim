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

import std/[asyncdispatch, json, options, os, strutils, unittest]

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
  post("/botTEST/sendMessage", proc (ctx: Ctx) {.async, gcsafe.} =
    # Global test (hanya diubah test ini, di proses single-thread): klaim eksplisit.
    var kode = Http200
    {.cast(gcsafe).}:
      badanTerakhir = ctx.body
      kode = HttpCode(kodeStub)
    await ctx.req.respond(kode, "{}",
      newHttpHeaders({"Content-Type": "application/json"})))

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
