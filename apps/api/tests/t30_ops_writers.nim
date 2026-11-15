## Test N30: in-process event writers (spec slice 2, AC-2.1 .. AC-2.4).
##
## Every request goes through the real route table and the real access line in
## `http.respond`; the rows are drained by the real writer tick, so "the write
## never slows the response" is measured on the path production uses, not on a
## shortcut. stdout is captured for the whole run: the proof for AC-2.1 is the
## DB row compared field by field against the access line it came from.
##
## Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/t30_ops_writers.nim`
## DB: `fond_ops30`. Port uji 18775.

import std/[asyncdispatch, httpclient, httpcore, json, options, os, posix,
  strutils, times, unittest]

import ../src/auth/service
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/ops/[writer]
import ../src/routes/auth as authRoutes
import ./helpers

const
  TestPort = 18775
  DbName = "fond_ops30"
  AppName = "fond30"

let db = openDb(testCfg(DbName))

let cfg = block:
  var c = testCfg(DbName)
  c.opsIpSalt = "t30-salt-0123456789abcdef"
  c.opsAppName = AppName
  c

var serverStarted = false

proc ensureServer() =
  if serverStarted:
    return
  serverStarted = true
  get("/api/t30/ok", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.json(Http200, %*{"ok": true}))
  get("/api/t30/boom", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http500, """{"error":"boom"}""", jsonHeaders()))
  authRoutes.registerRoutes(db, cfg)
  asyncCheck start(TestPort)

proc call(meth: HttpMethod, path, body: string,
    requestId = ""): Future[ReqResult] {.async.} =
  let client = newAsyncHttpClient()
  client.timeout = 5000
  try:
    var headers = newHttpHeaders({"Content-Type": "application/json"})
    if requestId.len > 0:
      headers["X-Request-Id"] = requestId
    let r = await client.request("http://127.0.0.1:" & $TestPort & path, meth,
      body = body, headers = headers)
    result.code = r.code
    result.ct = ctOf(r)
    result.body = await r.body
  finally:
    client.close()

proc getJson(path, requestId = ""): Future[ReqResult] {.async.} =
  await call(HttpGet, path, "", requestId)

proc postJson(path, body: string): Future[ReqResult] {.async.} =
  await call(HttpPost, path, body)

proc rowByRequestId(requestId: string): Future[Option[dbmod.Row]] {.async.} =
  ## Bounded wait, exactly the budget AC-2.1 names: up to 2 s of ticks.
  for _ in 0 ..< 40:
    discard flushPending(db)
    let row = db.queryOne(
      "SELECT route, status, severity, duration_ms::text AS dur, " &
        "attrs::text AS attrs FROM ops_event " &
        "WHERE kind = 'http.request' AND request_id = ?", arg(requestId))
    if row.isSome:
      return row
    await sleepAsync(50)
  none(dbmod.Row)

proc countKind(kind: string, actor = ""): int =
  let row =
    if actor.len > 0:
      db.queryOne("SELECT count(*) AS n FROM ops_event WHERE kind = ? AND actor = ?",
        arg(kind), arg(actor))
    else:
      db.queryOne("SELECT count(*) AS n FROM ops_event WHERE kind = ?", arg(kind))
  if row.isSome: row.get.intv("n") else: 0

proc loginWith(username, password: string): Future[ReqResult] {.async.} =
  await postJson("/api/auth/login",
    $(%*{"username": username, "password": password}))

resetSchema(db)

# --- log capture: the access line and the drop WARN are assertions, not prose -
let capturePath = getTempDir() / "t30_ops_writers.log"
let savedStdout = posix.dup(posix.STDOUT_FILENO)
let savedStderr = posix.dup(posix.STDERR_FILENO)
let captureFd = posix.open(capturePath.cstring,
  posix.O_WRONLY or posix.O_CREAT or posix.O_TRUNC, posix.Mode(0o600))
doAssert captureFd >= 0, "tidak bisa membuka " & capturePath
doAssert posix.dup2(captureFd, posix.STDOUT_FILENO) >= 0
doAssert posix.dup2(captureFd, posix.STDERR_FILENO) >= 0

# The real writer: resolves its own ops_app row and drains every 50 ms.
startOpsWriter(db, AppName)
ensureServer()

var
  okDurDb = 0.0
  badDurDb = 0.0
  sawOkRow = false
  sawBadRow = false

suite "in-process writers (slice 2)":

  test "AC-2.1 http.request carries the access line's id, route, status, ms":
    check writer.appId > 0
    let okRes = waitFor getJson("/api/t30/ok", "t30-ok-1")
    check okRes.code == Http200
    let badRes = waitFor getJson("/api/t30/boom", "t30-bad-1")
    check badRes.code == Http500

    let okRow = waitFor rowByRequestId("t30-ok-1")
    check okRow.isSome
    if okRow.isSome:
      sawOkRow = true
      check okRow.get.str("route") == "/api/t30/ok"
      check okRow.get.intv("status") == 200
      check okRow.get.str("severity") == "info"
      okDurDb = parseFloat(okRow.get.str("dur"))

    let badRow = waitFor rowByRequestId("t30-bad-1")
    check badRow.isSome
    if badRow.isSome:
      sawBadRow = true
      check badRow.get.str("route") == "/api/t30/boom"
      check badRow.get.intv("status") == 500
      check badRow.get.str("severity") == "error"   # 500+ is an error, not info
      badDurDb = parseFloat(badRow.get.str("dur"))

  test "AC-2.2 a full queue drops and warns; every client still gets its status":
    discard flushPending(db)
    resetWriterStats()
    writer.queueCapacity = 4
    writer.paused = true          # the ingest target is stopped
    var codes: seq[HttpCode]
    for _ in 0 ..< 10:
      codes.add (waitFor getJson("/api/t30/ok")).code
    check codes.len == 10
    for c in codes:
      check c == Http200          # never 500, never a timeout
    check writer.dropped > 0
    check writer.queueWarnings == 1   # one WARN per window, not one per drop
    writer.paused = false
    writer.queueCapacity = writer.defaultQueueCapacity
    discard flushPending(db)
    check writer.pendingCount() == 0

  test "AC-2.3 auth.login / auth.register / auth.fail at the decision point":
    let marga = countKind("auth.register")
    check marga == 0

    let reg = waitFor postJson("/api/auth/bootstrap",
      $(%*{"username": "owner", "displayName": "Owner",
           "password": "rahasia-owner"}))
    check reg.code == Http200

    let okLogin = waitFor loginWith("owner", "rahasia-owner")
    check okLogin.code == Http200
    let badLogin = waitFor loginWith("owner", "bukan-password")
    check badLogin.code == Http401

    discard flushPending(db)
    let userRow = db.queryOne(
      "SELECT id FROM app_user WHERE username = 'owner'")
    require userRow.isSome
    let userId = $userRow.get.intv("id")

    let rows = db.queryRows(
      "SELECT kind, actor, attrs::text AS attrs FROM ops_event " &
        "WHERE kind LIKE 'auth.%' ORDER BY id")
    require rows.len == 3
    check rows[0].str("kind") == "auth.register"
    check rows[1].str("kind") == "auth.login"
    check rows[2].str("kind") == "auth.fail"
    # Success is identified by user id, failure by the submitted username.
    check rows[0].str("actor") == userId
    check rows[1].str("actor") == userId
    check rows[2].str("actor") == "owner"
    for r in rows:
      # No password, no hash, no cookie may ride along.
      check not r.str("attrs").contains("password")
      check not r.str("attrs").contains("rahasia")

  test "AC-2.4 five fails give exactly one lockout, a sixth gives nothing":
    # A username that never logs in successfully keeps the actor clean.
    for _ in 0 ..< 5:
      check (waitFor loginWith("hantu", "salah")).code == Http401
    discard flushPending(db)
    check countKind("auth.fail", "hantu") == 5
    check countKind("auth.lockout", "hantu") == 1

    let lock = db.queryOne(
      "SELECT severity, dedupe_key, attrs::text AS attrs FROM ops_event " &
        "WHERE kind = 'auth.lockout' AND actor = 'hantu'")
    require lock.isSome
    check lock.get.str("severity") == "warn"
    let key = lock.get.str("dedupe_key")
    check key.startsWith("lockout:" & AppName & ":hantu:")
    let windowStart = key.split(':')[^1]
    check parseInt(windowStart) mod writer.lockoutWindowSec == 0
    check parseJson(lock.get.str("attrs"))["count"].getInt == 5

    # Re-running the evaluator for the same window is idempotent.
    check evaluateLockout(db, writer.appId, AppName, "hantu",
      eventTsNow()) == false
    check countKind("auth.lockout", "hantu") == 1

    # The sixth failure is recorded as a fail, and produces no second lockout.
    check (waitFor loginWith("hantu", "salah")).code == Http401
    discard flushPending(db)
    check countKind("auth.fail", "hantu") == 6
    check countKind("auth.lockout", "hantu") == 1

# --- restore stdout/stderr, then prove what the run actually logged ---------
flushFile(stdout)
flushFile(stderr)
doAssert posix.dup2(savedStdout, posix.STDOUT_FILENO) >= 0
doAssert posix.dup2(savedStderr, posix.STDERR_FILENO) >= 0
let captured = readFile(capturePath)
stdout.write(captured)
flushFile(stdout)

proc accessLine(reqId: string): string =
  for line in captured.splitLines():
    if line.contains("req=" & reqId & " "):
      return line
  ""

proc msOf(line: string): float =
  ## The access line ends in `ms=<decimal>`.
  let parts = line.split("ms=")
  if parts.len < 2: return -1.0
  parseFloat(parts[^1].strip())

suite "access line vs stored row (AC-2.1)":
  test "the 200 and the 500 match field by field":
    check sawOkRow and sawBadRow

    let okLine = accessLine("t30-ok-1")
    check okLine.len > 0
    check okLine.contains("route=/api/t30/ok")
    check okLine.contains("status=200")
    check abs(msOf(okLine) - okDurDb) < 0.0006

    let badLine = accessLine("t30-bad-1")
    check badLine.len > 0
    check badLine.contains("route=/api/t30/boom")
    check badLine.contains("status=500")
    check abs(msOf(badLine) - badDurDb) < 0.0006

suite "drop WARN (AC-2.2)":
  test "exactly one line, and it names the counter":
    check captured.count("ops: writer queue full, dropped=") == 1
