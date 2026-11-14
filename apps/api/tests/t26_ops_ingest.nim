## Test N26: ops ingest endpoint (spec slice 1, AC-1.2 .. AC-1.10).
##
## Every request goes through the real route table: ops routes plus the auth
## filter, so the public-path exemption is exercised too.
##
## Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/t26_ops_ingest.nim`
## DB: `fond_ops26`. Port uji 18774.

import std/[asyncdispatch, httpclient, httpcore, json, options, os, posix,
  strutils, times, unicode, unittest]

import ../src/auth/[filter, tokens]
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/ops/[cli, repository, service]
import ../src/routes/ops as opsRoutes
import ./helpers

const
  TestPort = 18774
  DbName = "fond_ops26"
  FixedToken = "TESTTOKEN-do-not-use-0123456789abcdef"
    ## Only for the log check: the server output is grepped for this literal
    ## after the run, so it must not be random.

let db = openDb(testCfg(DbName))

let cfg = block:
  var c = testCfg(DbName)
  c.opsMaxBodyBytes = 131072
  c.opsRateLimitPerMin = 5   # AC-1.4: the sixth call in a minute is 429
  c.opsIpSalt = "t26-salt-0123456789abcdef"   # >= 16 chars: below that ingest is off
  c

var serverStarted = false

proc ensureServer() =
  if serverStarted:
    return
  serverStarted = true
  opsRoutes.registerRoutes(db, cfg)
  registerAuthFilter(db)
  asyncCheck start(TestPort)

proc postJson(token, body: string): Future[ReqResult] {.async.} =
  ## One request per connection, like every test in this repo.
  let client = newAsyncHttpClient()
  client.timeout = 5000
  try:
    var headers = newHttpHeaders({"Content-Type": "application/json"})
    if token.len > 0:
      headers["Authorization"] = "Bearer " & token
    let r = await client.request("http://127.0.0.1:" & $TestPort & "/api/ops/events",
      HttpPost, body = body, headers = headers)
    result.code = r.code
    result.ct = ctOf(r)
    result.body = await r.body
  finally:
    client.close()

proc issue(appName: string): string =
  let outcome = opsTokenRun(db, "issue", appName)
  check outcome.code == 0
  check outcome.token.len == 43
  outcome.token

proc countEvents(appName: string): int =
  let row = db.queryOne(
    "SELECT count(*) AS n FROM ops_event e JOIN ops_app a ON a.id = e.app_id " &
      "WHERE a.name = ?", arg(appName))
  require row.isSome
  row.get.intv("n")

proc iso(delta: Duration): string =
  (now().utc + delta).format("yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'")

proc eventOf(kind = "http.request", severity = "info", ts = "",
    status = 200, extra: JsonNode = nil): JsonNode =
  result = %*{"kind": kind, "severity": severity, "ts": (if ts.len > 0: ts
    else: iso(initDuration())), "status": status}
  if extra != nil:
    for key, value in extra:
      result[key] = value

proc batch(events: seq[JsonNode]): string =
  $(%*{"events": events})

proc bodyJson(res: ReqResult): JsonNode =
  try: parseJson(res.body)
  except CatchableError: newJNull()

proc jalankanBurst(token: string): Future[tuple[codes: seq[HttpCode],
    retry: string]] {.async.} =
  for _ in 0 ..< 6:
    let client = newAsyncHttpClient()
    client.timeout = 5000
    try:
      let r = await client.request("http://127.0.0.1:" & $TestPort &
        "/api/ops/events", HttpPost, body = batch(@[eventOf()]),
        headers = newHttpHeaders({"Content-Type": "application/json",
          "Authorization": "Bearer " & token}))
      result.codes.add r.code
      if r.headers.hasKey("retry-after"):
        result.retry = r.headers["retry-after"]
      discard await r.body
    finally:
      client.close()

resetSchema(db)
doAssert createApp(db, "logapp", tokenHash(FixedToken))

# --- log capture (Galih condition) -----------------------------------------
# stdout and stderr go to a file for the whole run and come back at the end:
# "the token never appears in a log" has to be a test, not a manual grep.
let capturePath = getTempDir() / "t26_ops_ingest.log"
let savedStdout = posix.dup(posix.STDOUT_FILENO)
let savedStderr = posix.dup(posix.STDERR_FILENO)
let captureFd = posix.open(capturePath.cstring,
  posix.O_WRONLY or posix.O_CREAT or posix.O_TRUNC, posix.Mode(0o600))
doAssert captureFd >= 0, "tidak bisa membuka " & capturePath
doAssert posix.dup2(captureFd, posix.STDOUT_FILENO) >= 0
doAssert posix.dup2(captureFd, posix.STDERR_FILENO) >= 0

suite "ops ingest (slice 1)":

  test "AC-1.2 missing, malformed and unknown token -> 401, no rows":
    ensureServer()
    let base = batch(@[eventOf()])
    for header in ["", "nonsense", " "]:
      let res = waitFor postJson(header, base)
      check res.code == Http401
      check bodyJson(res)["error"].getStr == "unauthorized"
    check countEvents("logapp") == 0

  test "AC-1.10 issue/rotate/revoke, token printed once, 43 chars":
    ensureServer()
    let lama = issue("lifecycle")
    check opsTokenRun(db, "issue", "lifecycle").code == 1  # name is UNIQUE

    var res = waitFor postJson(lama, batch(@[eventOf()]))
    check res.code == Http200
    check bodyJson(res)["accepted"].getInt == 1

    let baru = opsTokenRun(db, "rotate", "lifecycle")
    check baru.code == 0
    check baru.token.len == 43
    check baru.token != lama

    check (waitFor postJson(lama, batch(@[eventOf()]))).code == Http401
    check (waitFor postJson(baru.token, batch(@[eventOf()]))).code == Http200

    check opsTokenRun(db, "revoke", "lifecycle").code == 0
    check (waitFor postJson(baru.token, batch(@[eventOf()]))).code == Http401
    check opsTokenRun(db, "revoke", "tidak-ada").code == 1

  test "AC-1.3 token for A cannot write for B (403 app_mismatch)":
    ensureServer()
    let tokenA = issue("app-a")
    discard issue("app-b")

    var res = waitFor postJson(tokenA, """{"app":"app-b","events":[]}""")
    check res.code == Http403
    check bodyJson(res)["error"].getStr == "app_mismatch"

    var perEvent = eventOf()
    perEvent["app"] = %"app-b"
    res = waitFor postJson(tokenA, batch(@[perEvent]))
    check res.code == Http403
    check bodyJson(res)["error"].getStr == "app_mismatch"
    check countEvents("app-b") == 0
    check countEvents("app-a") == 0

  test "AC-1.4 sixth call in a minute is 429 with Retry-After":
    ensureServer()
    let token = issue("burst")
    let burst = waitFor jalankanBurst(token)
    check burst.codes[0 ..< 5] == @[Http200, Http200, Http200, Http200, Http200]
    check burst.codes[5] == Http429
    check burst.retry.len > 0
    check parseInt(burst.retry) in 1 .. 60
    check countEvents("burst") == 5

  test "AC-1.5 a retried batch is free (dedupe_key)":
    ensureServer()
    let token = issue("dedupe")
    var a = eventOf(kind = "auth.login")
    a["dedupe_key"] = %"login:42:1731591900"
    var b = eventOf(kind = "auth.login")
    b["dedupe_key"] = %"login:42:1731591901"
    let payload = batch(@[a, b])

    var res = waitFor postJson(token, payload)
    check bodyJson(res)["accepted"].getInt == 2
    check bodyJson(res)["duplicates"].getInt == 0

    res = waitFor postJson(token, payload)
    check res.code == Http200
    check bodyJson(res)["accepted"].getInt == 0
    check bodyJson(res)["duplicates"].getInt == 2
    check countEvents("dedupe") == 2

  test "AC-1.6 413 over 128 KB, 400 over 200 events, nothing inserted":
    ensureServer()
    let token = issue("limits")

    var huge = eventOf()
    var attrs = newJObject()
    attrs["blob"] = %("x".repeat(200 * 1024))
    huge["attrs"] = attrs
    var res = waitFor postJson(token, batch(@[huge]))
    check res.code == Http413
    check countEvents("limits") == 0

    var banyak: seq[JsonNode]
    for _ in 0 ..< 201:
      banyak.add eventOf()
    res = waitFor postJson(token, batch(banyak))
    check res.code == Http400
    check bodyJson(res)["error"].getStr == "too_many_events"
    check countEvents("limits") == 0

  test "AC-1.7 per-event rejects are counted, valid sibling accepted":
    ensureServer()
    let token = issue("mixed")

    var unknown = eventOf(kind = "kind.tidak.ada")
    var attrs = newJObject()
    attrs["blob"] = %("y".repeat(1200))
    var besar = eventOf()
    besar["attrs"] = attrs
    let future = eventOf(ts = iso(initDuration(hours = 1)))
    let tua = eventOf(ts = iso(initDuration(days = -40)))
    let panjang = eventOf(extra = %*{"route": "/api/" & "r".repeat(250)})
    let valid = eventOf(extra = %*{"route": "/api/clients/{id}"})

    let res = waitFor postJson(token,
      batch(@[unknown, besar, future, tua, panjang, valid]))
    check res.code == Http200
    let body = bodyJson(res)
    check body["accepted"].getInt == 1
    check body["rejected"].getInt == 5
    let errs = body["errors"]
    check errs.len == 5
    for i, reason in @["unknown_kind", "attrs_too_large", "ts_future",
                        "ts_too_old", "route_too_long"]:
      check errs[i]["index"].getInt == i
      check errs[i]["reason"].getStr == reason
    check countEvents("mixed") == 1

  test "AC-1.8 no body, query string or raw IP is stored or echoed":
    ensureServer()
    var ev = eventOf()
    ev["route"] = %"/api/x?token=abc123"
    ev["attrs"] = %*{"ip": "203.0.113.44"}
    ev["body"] = %"secret-body"
    let res = waitFor postJson(FixedToken, batch(@[ev]))
    check res.code == Http200
    check not res.body.contains(FixedToken)

    let row = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE " &
        "attrs::text LIKE '%203.0.113.44%' OR attrs::text LIKE '%secret-body%' " &
        "OR route LIKE '%abc123%' OR attrs::text LIKE '%secret%'")
    require row.isSome
    check row.get.intv("n") == 0
    let stored = db.queryOne(
      "SELECT route, attrs::text AS attrs FROM ops_event " &
        "JOIN ops_app a ON a.id = ops_event.app_id WHERE a.name = 'logapp'")
    require stored.isSome
    check stored.get.str("route") == "/api/x"
    check stored.get.str("attrs").contains("ip_hash")
    check countEvents("logapp") == 1

  test "AC-1.9 ip_hash is per WIB day, salted, and /24 truncated":
    ensureServer()
    let token = issue("iphash")
    for ip in ["203.0.113.44", "203.0.113.99"]:
      var ev = eventOf()
      ev["attrs"] = %*{"ip": ip}
      check (waitFor postJson(token, batch(@[ev]))).code == Http200
    let rows = db.queryRows(
      "SELECT attrs->>'ip_hash' AS h FROM ops_event " &
        "JOIN ops_app a ON a.id = ops_event.app_id WHERE a.name = 'iphash'")
    require rows.len == 2
    check rows[0].str("h").len > 0
    check rows[0].str("h") == rows[1].str("h")  # same /24 collides

    let d1 = hashIp("s", "203.0.113.44", "2026-11-14")
    check d1 == hashIp("s", "203.0.113.44", "2026-11-14")
    check d1 != hashIp("s", "203.0.113.44", "2026-11-15")  # next WIB day
    check d1 != hashIp("t", "203.0.113.44", "2026-11-14")  # salt change

  test "AC-1.13 salt empty or short -> 503 ingest_disabled, zero rows":
    ensureServer()
    let token = issue("nosalt")
    opsRoutes.ingestSalt = ""
    var res = waitFor postJson(token, batch(@[eventOf()]))
    check res.code == Http503
    check bodyJson(res)["error"].getStr == "ingest_disabled"
    check countEvents("nosalt") == 0

    opsRoutes.ingestSalt = "pendek-15-char"   # 14 chars: below the 16-char floor
    res = waitFor postJson(token, batch(@[eventOf()]))
    check res.code == Http503
    check countEvents("nosalt") == 0

    opsRoutes.ingestSalt = cfg.opsIpSalt
    res = waitFor postJson(token, batch(@[eventOf()]))
    check res.code == Http200
    check countEvents("nosalt") == 1

  test "AC-1.14 attrs allowlist: unknown keys, nesting and arrays are dropped":
    ensureServer()
    let token = issue("attrs")
    var ev = eventOf()
    ev["attrs"] = %*{"passwd": "x", "api_key": "y", "nested": {"a": 1},
      "body": ["z"], "remote_ip": "198.51.100.7", "ip": "203.0.113.55",
      "reason": "timeout", "count": 3, "ref": "refs/heads/main"}
    check (waitFor postJson(token, batch(@[ev]))).code == Http200

    let row = db.queryOne(
      "SELECT attrs::text AS a FROM ops_event e JOIN ops_app p ON p.id = e.app_id " &
        "WHERE p.name = 'attrs'")
    require row.isSome
    let a = parseJson(row.get.str("a"))
    for key in ["passwd", "api_key", "nested", "body", "remote_ip"]:
      check not a.hasKey(key)
    check a["reason"].getStr == "timeout"
    check a["count"].getInt == 3
    check a["ref"].getStr == "refs/heads/main"
    check a.hasKey("ip_hash")

    var panjang = eventOf()
    panjang["attrs"] = %*{"cause": "c".repeat(200)}
    check (waitFor postJson(token, batch(@[panjang]))).code == Http200
    let capped = db.queryOne(
      "SELECT attrs->>'cause' AS c FROM ops_event e JOIN ops_app p " &
        "ON p.id = e.app_id WHERE p.name = 'attrs' ORDER BY e.id DESC LIMIT 1")
    require capped.isSome
    check capped.get.str("c").len == 128

  test "AC-1.15 field caps: one over-length field rejects only its own event":
    ensureServer()
    let token = issue("caps")
    var longDedupe = eventOf()
    longDedupe["dedupe_key"] = %("k".repeat(129))
    var longReq = eventOf()
    longReq["request_id"] = %("r".repeat(65))
    var longActor = eventOf()
    longActor["actor"] = %("a".repeat(65))
    let valid = eventOf()

    let res = waitFor postJson(token,
      batch(@[longDedupe, longReq, longActor, valid]))
    check res.code == Http200
    let body = bodyJson(res)
    check body["accepted"].getInt == 1
    check body["rejected"].getInt == 3
    for i in 0 ..< 3:
      check body["errors"][i]["index"].getInt == i
      check body["errors"][i]["reason"].getStr == "field_too_long"
    check countEvents("caps") == 1

    var akurat = eventOf()
    akurat["dedupe_key"] = %("k".repeat(128))
    akurat["request_id"] = %("r".repeat(64))
    akurat["actor"] = %("a".repeat(64))
    check bodyJson(waitFor postJson(token, batch(@[akurat])))["accepted"].getInt == 1

  test "AC-1.16 unauthenticated 401s are throttled per peer, nothing written":
    ensureServer()
    let before = db.queryOne("SELECT count(*) AS n FROM ops_event")
    require before.isSome
    var codes: seq[HttpCode]
    for _ in 0 ..< 61:
      let res = waitFor postJson("salah-" & "x".repeat(36), batch(@[eventOf()]))
      codes.add res.code
    check Http401 in codes
    check Http429 in codes
    let after = db.queryOne("SELECT count(*) AS n FROM ops_event")
    require after.isSome
    check after.get.intv("n") == before.get.intv("n")

  test "invalid text: NUL and bad UTF-8 reject their own event, sibling stored":
    ensureServer()
    let token = issue("badtext")
    let ts = iso(initDuration())
    # `\u0000` is legal JSON but jsonb refuses to store U+0000, and 0xFF is not
    # UTF-8 at all. Each used to be one 500 for the whole batch; now each is
    # one event's reject and the third event still lands.
    let payload = "{\"events\":[" &
      "{\"kind\":\"http.request\",\"severity\":\"info\",\"ts\":\"" & ts &
        "\",\"attrs\":{\"name\":\"a\\u0000b\"}}," &
      "{\"kind\":\"http.request\",\"severity\":\"info\",\"ts\":\"" & ts &
        "\",\"route\":\"/api/\xFF\"}," &
      "{\"kind\":\"http.request\",\"severity\":\"info\",\"ts\":\"" & ts &
        "\",\"route\":\"/api/ok\"}]}"
    let res = waitFor postJson(token, payload)
    check res.code == Http200
    let body = bodyJson(res)
    check body["accepted"].getInt == 1
    check body["rejected"].getInt == 2
    check body["errors"][0]["index"].getInt == 0
    check body["errors"][0]["reason"].getStr == "invalid_text"
    check body["errors"][1]["index"].getInt == 1
    check body["errors"][1]["reason"].getStr == "invalid_text"
    check countEvents("badtext") == 1

  test "attrs: the 128-byte cap cuts on a codepoint boundary":
    ensureServer()
    let token = issue("utf8cap")
    var ev = eventOf()
    ev["attrs"] = %*{"name": "é".repeat(100)}   # 200 bytes, 100 codepoints
    let res = waitFor postJson(token, batch(@[ev]))
    check res.code == Http200
    check bodyJson(res)["accepted"].getInt == 1

    let row = db.queryOne(
      "SELECT attrs->>'name' AS n FROM ops_event e JOIN ops_app p " &
        "ON p.id = e.app_id WHERE p.name = 'utf8cap'")
    require row.isSome
    let stored = row.get.str("n")
    check validateUtf8(stored) == -1            # never half a sequence
    check stored.len <= 128
    check stored == "é".repeat(64)              # exactly 128 bytes

  test "service: a direct call with an empty salt writes nothing":
    ensureServer()
    discard issue("directsalt")
    let appRow = db.queryOne("SELECT id FROM ops_app WHERE name = 'directsalt'")
    require appRow.isSome
    let appId = int64(appRow.get.intv("id"))
    let before = countEvents("directsalt")

    let r = ingest(db, appId, parseJson(batch(@[eventOf()])), now(), "")
    check r.accepted == 0
    check r.duplicates == 0
    check r.rejected == 0
    check countEvents("directsalt") == before

  test "salt gate: three 503s in one window emit one ERROR line":
    ensureServer()
    let token = issue("saltspam")
    let sebelum = disabledLines
    let lama = opsRoutes.ingestSalt
    opsRoutes.ingestSalt = ""
    try:
      for _ in 0 ..< 3:
        let res = waitFor postJson(token, batch(@[eventOf()]))
        check res.code == Http503
        check bodyJson(res)["error"].getStr == "ingest_disabled"
    finally:
      opsRoutes.ingestSalt = lama
    check disabledLines == sebelum + 1
    check countEvents("saltspam") == 0

# --- restore stdout/stderr, then prove what the run actually logged ---------
flushFile(stdout)
flushFile(stderr)
doAssert posix.dup2(savedStdout, posix.STDOUT_FILENO) >= 0
doAssert posix.dup2(savedStderr, posix.STDERR_FILENO) >= 0
let captured = readFile(capturePath)
stdout.write(captured)
flushFile(stdout)

suite "log hygiene (Galih condition, AC-1.8)":

  test "server output carries neither the token nor the test IP literal":
    check captured.len > 0
    check captured.count(FixedToken) == 0
    check captured.count("203.0.113.44") == 0

  test "the disabled-ingest ERROR line names the variable, never its value":
    check captured.count("ingest disabled") >= 1
    check captured.contains("FOND_OPS_IP_SALT")
