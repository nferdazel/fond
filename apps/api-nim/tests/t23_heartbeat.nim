## Test N23: endpoint heartbeat push (publik, dilindungi token) terhadap Postgres
## lokal.
##
## Cara jalan (cwd `apps/api-nim`):
##   nim c -r --hints:off tests/t23_heartbeat.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_monitor
## user=fond_app password=fond_app. Skema direset lalu dibangun dari migrasi
## **asli** repo Java (pola t09/t12).
##
## Bukti kunci: endpoint ini **tanpa sesi** (di-whitelist AuthFilter) dan
## dilindungi token acak per monitor (`push_heartbeat.token`, V5/V11).

import std/[asyncdispatch, httpclient, httpcore, options, os, strutils,
  unittest]

import ../src/auth/filter
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/monitor/repository as mrepo
import ../src/monitor/service as msvc
import ../src/routes/heartbeat as heartbeatRoutes

const TestPort = 18772

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_monitor", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false, monitorFailThreshold: 2)

proc findMigrationsDir(): string =
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "apps" / "api" / "src" / "main" / "resources" / "db" / "migration"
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
  doAssert res.applied.len >= 11, "migrasi tidak lengkap: " & $res.applied.len

proc makePush(name = "Push"): int64 =
  ## `monitor` + `push_heartbeat` — dua langkah seperti `MonitorService.create`.
  let id = mrepo.create(db, name, "push-label", "push", 300)
  discard mrepo.createPushToken(db, id)
  id

proc lastSeen(token: string): string =
  let row = db.queryOne(
    "SELECT coalesce(last_seen_at::text, '') AS ls FROM push_heartbeat WHERE token = ?",
    arg(token))
  if row.isSome: row.get.str("ls") else: ""

proc ctOf(r: AsyncResponse): string =
  if r.headers.hasKey("content-type"):
    result = r.headers["content-type"]
  else:
    result = ""

type ReqResult = tuple[code: HttpCode, ct: string, body: string]

proc oneRequest(meth: HttpMethod, url, body: string,
    headers: HttpHeaders): Future[ReqResult] {.async.} =
  ## Satu request = satu koneksi (server memakai `Connection: close`).
  let client = newAsyncHttpClient()
  client.timeout = 3000
  try:
    let r = await client.request(url, meth, body = body, headers = headers)
    result.code = r.code
    result.ct = ctOf(r)
    result.body = await r.body
  finally:
    client.close()

suite "heartbeat repository":
  test "token 32 heksadesimal unik per monitor":
    resetSchema()
    let a = makePush("Push A")
    let b = makePush("Push B")
    let ta = mrepo.findPushToken(db, a).get
    let tb = mrepo.findPushToken(db, b).get
    check ta.len == 32
    check tb.len == 32
    check ta != tb
    check ta.toLowerAscii() == ta  # heksadesimal huruf kecil

  test "monitorIdByToken: token sah vs asing":
    resetSchema()
    let id = makePush()
    let tok = mrepo.findPushToken(db, id).get
    check mrepo.monitorIdByToken(db, tok).get == id
    check mrepo.monitorIdByToken(db, "token-tidak-dikenal-xyz").isNone

  test "touchHeartbeat mengisi last_seen_at":
    resetSchema()
    let id = makePush()
    let tok = mrepo.findPushToken(db, id).get
    check lastSeen(tok) == ""
    mrepo.touchHeartbeat(db, tok)
    check lastSeen(tok) != ""

suite "heartbeat service":
  test "token tak dikenal -> 404, tidak menyentuh baris":
    resetSchema()
    let id = makePush()
    let tok = mrepo.findPushToken(db, id).get
    try:
      msvc.heartbeat(db, "token-tidak-dikenal-xyz")
      check false
    except msvc.ApiError as e:
      check e.status == 404
      check e.msg == "token tidak dikenal"
    check lastSeen(tok) == ""

  test "token sah memperbarui last_seen_at":
    resetSchema()
    let id = makePush()
    let tok = mrepo.findPushToken(db, id).get
    msvc.heartbeat(db, tok)
    check lastSeen(tok) != ""

# ── irisan HTTP ─────────────────────────────────────────────────────────────

var serverStarted = false

proc ensureServer() =
  if serverStarted:
    return
  serverStarted = true
  heartbeatRoutes.registerRoutes(db)
  registerAuthFilter(db)
  asyncCheck start(TestPort)

suite "irisan HTTP heartbeat":
  test "publik (tanpa sesi) 200, token asing 404, last_seen terisi":
    resetSchema()
    let id = makePush("Push HTTP")
    let tok = mrepo.findPushToken(db, id).get
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    var okCode = 0
    var okCt = ""
    var okBody = ""
    var badCode = 0
    var badCt = ""
    var badBody = ""

    proc skenario() {.async.} =
      var got = false
      for _ in 0 ..< 40:
        if got:
          break
        try:
          let r = await oneRequest(HttpPost,
            base & "/api/monitor-heartbeat/" & tok, "", newHttpHeaders())
          okCode = ord(r.code)
          okCt = r.ct
          okBody = r.body
          got = true
        except CatchableError:
          await sleepAsync(50)

      # POST tanpa cookie sesi sama sekali -> tetap 200 (whitelist AuthFilter).
      let bad = await oneRequest(HttpPost,
        base & "/api/monitor-heartbeat/token-tidak-dikenal-xyz", "",
        newHttpHeaders())
      badCode = ord(bad.code)
      badCt = bad.ct
      badBody = bad.body

    waitFor skenario()

    check okCode == 200
    check okCt == "application/json;charset=UTF-8"
    check okBody == """{"ok":true}"""
    check lastSeen(tok) != ""           # heartbeat tercatat
    check badCode == 404
    check badCt == "application/json"
    check badBody == """{"error":"token tidak dikenal"}"""
