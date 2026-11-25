## Test N22: repository + service + wire monitor, plus irisan HTTP (status code
## 201/204/401/404) terhadap Postgres lokal.
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t22_monitors.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_monitor22
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## **asli** repo Java (pola t09/t12), jadi SQL-nya diuji terhadap skema nyata.
##
## Scheduler TIDAK dijalankan (itu N24): `check_result` kosong → semua status
## `up=null` + `uptime24h=-1.0`, sama seperti golden capture.

import std/[asyncdispatch, httpclient, httpcore, json, options, os, strutils,
  unittest]

import ../src/auth/[cookie, filter, service]
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/monitor/guard
import ../src/monitor/repository as mrepo
import ../src/monitor/service as msvc
import ../src/monitor/wire
import ../src/routes/heartbeat as heartbeatRoutes
import ../src/routes/monitors as monitorRoutes
import ./helpers

const TestPort = 18771

proc testCfg(): Config =
  var host, port, user, password: string
  testDbEnv(host, port, user, password)
  Config(profile: "dev", port: 0, dbHost: host, dbPort: parseInt(port),
    dbName: "fond_monitor22", dbUser: user, dbPassword: password,
    cookieSecure: false, monitorFailThreshold: 2)

let db = openDb(testCfg())

suite "monitor repository":
  test "migrasi menyemai 13 monitor, findAll urut nama":
    resetSchema(db)
    let all = mrepo.findAll(db)
    check all.len == 13
    check all[0].name == "Dash API" # urut Alfabet
    check all[^1].name == "SDS Web"
    var kinds: seq[string]
    for m in all:
      kinds.add m.kind
    check "tcp" in kinds
    check all[0].createdAt.contains("T")
    check all[0].createdAt.endsWith("Z")

  test "create + findById bulat-balik":
    resetSchema(db)
    let id = mrepo.create(db, "Probe Uji", "https://example.test/health", "http", 300)
    let m = mrepo.findById(db, id).get
    check m.name == "Probe Uji"
    check m.kind == "http"
    check m.intervalSec == 300
    check m.active
    check mrepo.findById(db, 999999).isNone

  test "create push membuat token; monitorIdByToken menemukannya":
    resetSchema(db)
    let id = mrepo.create(db, "Push Uji", "push-label", "push", 300)
    let token = mrepo.createPushToken(db, id)
    check token.len == 32
    check mrepo.findPushToken(db, id).get == token
    check mrepo.monitorIdByToken(db, token).get == id
    check mrepo.monitorIdByToken(db, "tidak-ada").isNone

  test "setActive & delete mengembalikan false untuk id hilang":
    resetSchema(db)
    let id = mrepo.create(db, "Toggle", "x", "http", 60)
    check mrepo.setActive(db, id, false)
    check not mrepo.findById(db, id).get.active
    check mrepo.setActive(db, id, true)
    check mrepo.findById(db, id).get.active
    check not mrepo.setActive(db, 999999, false)
    check mrepo.delete(db, id)
    check mrepo.findById(db, id).isNone
    check not mrepo.delete(db, id)

  test "latestStatuses: hasil cek kosong -> semua null":
    resetSchema(db)
    let latest = mrepo.latestStatuses(db)
    check latest.len == 13
    check latest[0].up.isNone
    check latest[0].statusCode.isNone
    check latest[0].latencyMs.isNone
    check latest[0].checkedAt.isNone

  test "uptimePercent: -1.0 tanpa data, 100.0 bila semua up":
    resetSchema(db)
    let id = mrepo.create(db, "Uptime", "x", "http", 60)
    check mrepo.uptimePercent(db, id, 24) == -1.0
    discard db.exec("INSERT INTO check_result (monitor_id, up) VALUES (?, ?)",
      arg($id), arg(true))
    check mrepo.uptimePercent(db, id, 24) == 100.0

  test "touchHeartbeat mengisi last_seen_at":
    resetSchema(db)
    let id = mrepo.create(db, "Push", "x", "push", 300)
    let token = mrepo.createPushToken(db, id)
    check db.queryOne("SELECT last_seen_at FROM push_heartbeat WHERE token = ?",
      arg(token)).get.isNull("last_seen_at")
    mrepo.touchHeartbeat(db, token)
    check not db.queryOne("SELECT last_seen_at FROM push_heartbeat WHERE token = ?",
      arg(token)).get.isNull("last_seen_at")

suite "monitor service":
  test "statuses: token hanya untuk push, uptime -1.0 tanpa data":
    resetSchema(db)
    let pushId = msvc.create(db, msvc.MonitorInput(name: "Push", url: "push-label",
      kind: some("push"), intervalSec: 300)).id
    let all = msvc.statuses(db)
    check all.len == 14
    for s in all:
      check s.uptime24h == -1.0
      if s.kind == "push":
        check s.pushToken.isSome
      else:
        check s.pushToken.isNone
    # token benar-benar milik monitor push itu
    var found = false
    for s in all:
      if s.id == pushId:
        found = true
        check s.pushToken.get.len == 32
    check found

  test "create: validasi wajib & kind, intervalSec <= 0 -> 60":
    resetSchema(db)
    try:
      discard msvc.create(db, msvc.MonitorInput(name: "  ", url: "u"))
      check false
    except msvc.ApiError as e:
      check e.status == 400
      check e.msg == "name is required"
    try:
      discard msvc.create(db, msvc.MonitorInput(name: "n", url: " "))
      check false
    except msvc.ApiError as e:
      check e.status == 400
      check e.msg == "url is required"
    try:
      discard msvc.create(db, msvc.MonitorInput(name: "n", url: "u",
        kind: some("tcp")))
      check false
    except msvc.ApiError as e:
      check e.status == 400
      check e.msg == "kind must be http or push"
    let m = msvc.create(db, msvc.MonitorInput(name: " n ", url: " u "))
    check m.name == "n"           # di-trim seperti Java
    check m.url == "u"
    check m.kind == "http"
    check m.intervalSec == 60     # <= 0 -> 60

  test "create: nama kembar -> 409 nama, bukan pesan unique lain":
    resetSchema(db)
    discard msvc.create(db, msvc.MonitorInput(name: "kembar", url: "http://a"))
    # Nama yang sama memicu indeks `monitor_name_key` → 409 yang memang tentang
    # nama. Tabrakan pada indeks lain (mis. push_heartbeat.token) tidak boleh
    # memakai pesan ini; itu diuji lewat pemeriksaan nama constraint.
    try:
      discard msvc.create(db, msvc.MonitorInput(name: "kembar", url: "http://b"))
      check false
    except msvc.ApiError as e:
      check e.status == 409
      check e.msg == "monitor name is already taken"

  test "delete & setActive id hilang -> 404":
    resetSchema(db)
    try:
      msvc.setActive(db, 999999, false)
      check false
    except msvc.ApiError as e:
      check e.status == 404
      check e.msg == "monitor not found"
    try:
      msvc.delete(db, 999999)
      check false
    except msvc.ApiError as e:
      check e.status == 404

  test "heartbeat: token sah mengisi, token asing -> 404":
    resetSchema(db)
    let token = msvc.create(db, msvc.MonitorInput(name: "Push", url: "x",
      kind: some("push"))).id
    let tok = mrepo.findPushToken(db, token).get
    msvc.heartbeat(db, tok)
    check not db.queryOne("SELECT last_seen_at FROM push_heartbeat WHERE token = ?",
      arg(tok)).get.isNull("last_seen_at")
    try:
      msvc.heartbeat(db, "token-tidak-dikenal-xyz")
      check false
    except msvc.ApiError as e:
      check e.status == 404
      check e.msg == "unknown token"

  test "incidents: limit dijepit ke 1..100":
    resetSchema(db)
    let id = msvc.create(db, msvc.MonitorInput(name: "Inc", url: "x")).id
    for i in 1 .. 3:
      discard db.exec("INSERT INTO incident (monitor_id, cause) VALUES (?, ?)",
        arg($id), arg("sebab-" & $i))
    check msvc.incidents(db, 0).len == 1
    check msvc.incidents(db, 500).len == 3
    check msvc.incidents(db, 50)[0].cause.get == "sebab-3"

suite "guard SSRF (F-11)":
  test "forbiddenHost: loopback, any, link-local, metadata, IPv6 khusus":
    for h in ["127.0.0.1", "127.9.9.9", "0.0.0.0", "0.1.2.3", "169.254.169.254",
        "::", "::1", "0:0:0:0:0:0:0:1", "fe80::1", "fc00::1", "fd12:3456::1",
        "localhost", "LOCALHOST.", "localhost.localdomain", "metadata",
        "metadata.google.internal", "::ffff:127.0.0.1"]:
      check forbiddenHost(h)

  test "forbiddenHost: bentuk numerik alternatif (inet_aton)":
    # Resolver menerima semua ini sebagai loopback; penjaga harus setara.
    for h in ["127.1", "127.0.1", "2130706433", "0x7f000001", "017700000001",
        "0x7f.1", "::ffff:7f00:1", "0:0:0:0:0:ffff:7f00:1",
        "0000:0000:0000:0000:0000:ffff:7f00:1", "::FFFF:169.254.1.1"]:
      check forbiddenHost(h)

  test "forbiddenHost: ejaan lain dari ::1 tetap sama alamatnya":
    # Galih C1: semua ini 16 byte yang sama dengan ::1 dan dial loopback.
    for h in ["0::1", "::01", "0:0:0:0:0:0:0:01",
        "0000:0000:0000:0000:0000:0000:0000:0001"]:
      check forbiddenHost(h)

  test "forbiddenHost: RFC1918 dan host biasa tetap boleh":
    # qouver-postgres adalah monitor internal yang disengaja (lihat guard.nim).
    for h in ["qouver-postgres", "10.0.0.5", "192.168.1.10", "172.16.0.1",
        "example.test", "a", "u", "8.8.8.8", "1.1"]:
      check not forbiddenHost(h)

  test "forbiddenHost: IPv6 publik dan non-loopback tetap boleh":
    for h in ["::2", "2001:db8::1"]:
      check not forbiddenHost(h)

  test "forbiddenHost: zone id tidak menyamarkan kelas alamat":
    check forbiddenHost("fe80::1%eth0")
    check not forbiddenHost("2001:db8::1%eth0")

  test "hostFromTarget: URL, port, userinfo, IPv6 bracket, tcp":
    check hostFromTarget("http", "https://example.test/x?y=1") == "example.test"
    check hostFromTarget("http", "https://user:pw@Host.Example:8443/x") ==
      "Host.Example"   # host dikembalikan apa adanya; guard yang menormalkan
    check hostFromTarget("http", "http://[::1]:8080/x") == "::1"
    check hostFromTarget("tcp", "qouver-postgres:5432") == "qouver-postgres"
    check hostFromTarget("tcp", "127.0.0.1:5432") == "127.0.0.1"

  test "create menolak target terlarang, menerima yang publik":
    resetSchema(db)
    for (url, kind) in [("http://127.0.0.1/x", "http"),
        ("https://169.254.169.254/", "http"),
        ("http://localhost:8099/api/ping", "http"),
        ("localhost:5432", "tcp")]:
      try:
        discard msvc.create(db, msvc.MonitorInput(name: "Terlarang",
          url: url, kind: some(kind)))
        check false
      except msvc.ApiError as e:
        check e.status == 400
        check e.msg == "url is not allowed"
    # Fixture lama (url tanpa skema) dan target publik tetap lolos.
    check msvc.create(db, msvc.MonitorInput(name: "Boleh 1",
      url: "https://example.test/x")).id > 0
    check msvc.create(db, msvc.MonitorInput(name: "Boleh 2", url: "u")).id > 0

suite "monitor wire":
  test "status: null vs nilai, uptime tetap number":
    let s = msvc.MonitorStatus(id: 8, name: "CBS \"API\"", url: "https://x",
      kind: "http", active: true, up: none(bool), statusCode: none(int),
      latencyMs: none(int), checkedAt: none(string), uptime24h: -1.0,
      pushToken: none(string))
    let node = parseJson(renderStatus(s))
    check node["id"].getInt == 8
    check node["name"].getStr == "CBS \"API\""
    check node["up"].kind == JNull
    check node["checkedAt"].kind == JNull
    check node["uptime24h"].getFloat == -1.0
    check node["pushToken"].kind == JNull

  test "monitor: push turunan kind":
    let m = mrepo.Monitor(id: 12, name: "Push", url: "x", kind: "push",
      intervalSec: 300, active: true, createdAt: "2026-10-12T00:00:00.000000Z")
    let node = parseJson(renderMonitor(m))
    check node["push"].getBool
    check node["intervalSec"].getInt == 300

# ── irisan HTTP ─────────────────────────────────────────────────────────────

var serverStarted = false

proc ensureServer() =
  if serverStarted:
    return
  serverStarted = true
  monitorRoutes.registerRoutes(db, testCfg())
  heartbeatRoutes.registerRoutes(db)
  registerAuthFilter(db)
  asyncCheck start(TestPort)

suite "irisan HTTP monitor":
  test "401 / 200 / 201 / 204 / heartbeat 200+404":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let authHdr = newHttpHeaders({"Cookie": cookieName & "=" & session})
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    var unauthCode = 0
    var unauthCt = ""
    var unauthBody = ""
    var statusesCode = 0
    var statusesCt = ""
    var statusesLen = 0
    var createCode = 0
    var createCt = ""
    var createdId = 0
    var activeCode = 0
    var activeCt = ""
    var activeBodyLen = -1
    var delCode = 0
    var delBodyLen = -1
    var hbToken = ""
    var hbCode = 0
    var hbCt = ""
    var hbBody = ""
    var hbBadCode = 0
    var hbBadCt = ""
    var hbBadBody = ""

    proc skenario() {.async.} =
      # tunggu server siap (bind + accept), maksimal ~2 detik; request pertama
      # sekaligus jadi bukti 401 (tanpa cookie).
      var got = false
      for _ in 0 ..< 40:
        if got:
          break
        try:
          let r = await oneRequest(HttpGet, base & "/api/monitors", "",
            newHttpHeaders())
          unauthCode = ord(r.code)
          unauthCt = r.ct
          unauthBody = r.body
          got = true
        except CatchableError:
          await sleepAsync(50)

      # push monitor dulu supaya token tersedia (id 12 di skenario golden)
      let push = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"Harness Heartbeat","url":"harness-heartbeat","kind":"push","intervalSec":300}""",
        jsonHdr)
      let pushNode = parseJson(push.body)

      let st = await oneRequest(HttpGet, base & "/api/monitors", "", authHdr)
      statusesCode = ord(st.code)
      statusesCt = st.ct
      let stNode = parseJson(st.body)
      statusesLen = stNode.len
      for s in stNode:
        if s["id"].getInt == pushNode["id"].getInt:
          hbToken = s["pushToken"].getStr

      let cr = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"Harness Probe Throwaway","url":"https://example.test/health","kind":"http","intervalSec":300}""",
        jsonHdr)
      createCode = ord(cr.code)
      createCt = cr.ct
      createdId = parseJson(cr.body)["id"].getInt

      let act = await oneRequest(HttpPut,
        base & "/api/monitors/" & $createdId & "/active", """{"active":false}""",
        jsonHdr)
      activeCode = ord(act.code)
      activeCt = act.ct
      activeBodyLen = act.body.len

      let del = await oneRequest(HttpDelete,
        base & "/api/monitors/" & $createdId, "", authHdr)
      delCode = ord(del.code)
      delBodyLen = del.body.len

      let hb = await oneRequest(HttpPost, base & "/api/monitor-heartbeat/" & hbToken,
        "", newHttpHeaders())
      hbCode = ord(hb.code)
      hbCt = hb.ct
      hbBody = hb.body

      let hbb = await oneRequest(HttpPost,
        base & "/api/monitor-heartbeat/token-tidak-dikenal-xyz", "",
        newHttpHeaders())
      hbBadCode = ord(hbb.code)
      hbBadCt = hbb.ct
      hbBadBody = hbb.body

    waitFor skenario()

    check unauthCode == 401
    check unauthCt == "application/json"
    check unauthBody == """{"error":"login required"}"""
    check statusesCode == 200
    check statusesCt == "application/json;charset=UTF-8"
    # 13 monitor hasil seed migrasi (V16 menambah Dash API) + 1 di atas
    check statusesLen == 14
    check hbToken.len == 32
    check createCode == 201
    check createCt == "application/json;charset=UTF-8"
    check activeCode == 204
    check activeCt == ""
    check activeBodyLen == 0
    check delCode == 204
    check delBodyLen == 0
    check hbCode == 200
    check hbCt == "application/json;charset=UTF-8"
    check hbBody == """{"ok":true}"""
    check hbBadCode == 404
    check hbBadCt == "application/json"
    check hbBadBody == """{"error":"unknown token"}"""

  test "createdAt/checkedAt monitor dipangkas ala Java (A-09)":
    resetSchema(db)
    let m = msvc.create(db, msvc.MonitorInput(name: "TsMonitor",
      url: "https://example.test/ts", kind: some("http"), intervalSec: 60))
    discard db.execRaw("UPDATE monitor SET created_at = " &
      "'2026-10-03 12:34:56.120+00' WHERE id = " & $m.id)
    check mrepo.findById(db, m.id).get.createdAt == "2026-10-03T12:34:56.120Z"

    discard db.execRaw("INSERT INTO check_result (monitor_id, up, " &
      "checked_at) VALUES (" & $m.id & ", true, '2026-10-03 12:00:00.000+00')")
    let st = mrepo.latestStatuses(db)
    for s in st:
      if s.monitorId == m.id:
        check s.checkedAt == some("2026-10-03T12:00:00Z")

  test "intervalSec & active di-coerce seperti Jackson (string angka / bool)":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    var
      strCode = 0
      strInterval = -1
      striId = 0
      junkCode = 0
      junkBody = ""
      bigCode = 0
      onCode = 0
      aktif = false
      wrongBoolCode = 0

    proc skenario() {.async.} =
      # 1) `intervalSec` sebagai string angka → 300 (Jackson memetakan string ke
      #    `int`), bukan jatuh ke 60 tanpa kabar.
      let a = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"Coerce String","url":"https://example.test/a","kind":"http","intervalSec":"300"}""",
        jsonHdr)
      strCode = ord(a.code)
      if a.code == Http201:
        striId = parseJson(a.body)["id"].getInt
        let m = mrepo.findById(db, striId.int64)
        if m.isSome:
          strInterval = m.get.intervalSec

      # 2) `intervalSec` bukan angka → 400, bukan diam-diam 60.
      let b = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"Coerce Junk","url":"https://example.test/b","intervalSec":"abc"}""",
        jsonHdr)
      junkCode = ord(b.code)
      junkBody = b.body

      # 3) di luar rentang int32 (`int intervalSec` di Java) → 400, bukan 500.
      let c = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"Coerce Big","url":"https://example.test/c","intervalSec":99999999999}""",
        jsonHdr)
      bigCode = ord(c.code)

      if striId != 0:
        discard await oneRequest(HttpPut,
          base & "/api/monitors/" & $striId & "/active", """{"active":false}""",
          jsonHdr)
        # 4) `active` sebagai string "true" → aktif (dulu string → false, jadi
        #    permintaan "nyalakan" justru mematikan monitor).
        let d = await oneRequest(HttpPut,
          base & "/api/monitors/" & $striId & "/active", """{"active":"true"}""",
          jsonHdr)
        onCode = ord(d.code)
        let m = mrepo.findById(db, striId.int64)
        if m.isSome:
          aktif = m.get.active

        # 5) `active` dengan nilai yang tak bisa dipetakan → 400.
        let e = await oneRequest(HttpPut,
          base & "/api/monitors/" & $striId & "/active", """{"active":"ya"}""",
          jsonHdr)
        wrongBoolCode = ord(e.code)

    waitFor skenario()

    check strCode == 201
    check strInterval == 300
    check junkCode == 400
    check junkBody == """{"error":"invalid data"}"""
    check bigCode == 400
    check onCode == 204
    check aktif
    check wrongBoolCode == 400

  test "A-57: nama spasi >120 memunculkan DUA pesan, bukan satu":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    var
      bothCode = 0
      bothBody = ""
      blankCode = 0
      blankBody = ""
      longCode = 0
      longBody = ""

    proc skenario() {.async.} =
      # 1) 121 spasi: @NotBlank DAN @Size gagal, Java menggabung keduanya "; ".
      let a = await oneRequest(HttpPost, base & "/api/monitors",
        "{\"name\":\"" & repeat(" ", 121) &
        "\",\"url\":\"https://example.test/a57a\"}", jsonHdr)
      bothCode = ord(a.code)
      bothBody = a.body
      # 2) 120 spasi: hanya @NotBlank (panjang <= 120 → @Size lolos).
      let b = await oneRequest(HttpPost, base & "/api/monitors",
        "{\"name\":\"" & repeat(" ", 120) &
        "\",\"url\":\"https://example.test/a57b\"}", jsonHdr)
      blankCode = ord(b.code)
      blankBody = b.body
      # 3) 121 karakter berisi: hanya @Size.
      let c = await oneRequest(HttpPost, base & "/api/monitors",
        "{\"name\":\"" & repeat("x", 121) &
        "\",\"url\":\"https://example.test/a57c\"}", jsonHdr)
      longCode = ord(c.code)
      longBody = c.body

    waitFor skenario()

    check bothCode == 400
    check bothBody ==
      """{"error":"name: must not be blank; name: size must be between 0 and 120"}"""
    check blankCode == 400
    check blankBody == """{"error":"name: must not be blank"}"""
    check longCode == 400
    check longBody == """{"error":"name: size must be between 0 and 120"}"""

  test "A-58: skalar non-string di-coerce ke String (int/bool), kind juga":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    var
      numCode = 0
      numName = ""
      boolCode = 0
      boolBody = ""
      nullCode = 0

    proc skenario() {.async.} =
      # `{"name":123}` → name "123" (dulu "must not be blank").
      let a = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":123,"url":"https://example.test/a58"}""", jsonHdr)
      numCode = ord(a.code)
      if a.code == Http201:
        numName = parseJson(a.body)["name"].getStr
      # `{"kind":true}` → "true" → service menolak "kind must be http or push".
      let b = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":"A58 Kind","url":"https://example.test/a58b","kind":true}""",
        jsonHdr)
      boolCode = ord(b.code)
      boolBody = b.body
      # `null` tetap absen → "must not be blank".
      let c = await oneRequest(HttpPost, base & "/api/monitors",
        """{"name":null,"url":"https://example.test/a58c"}""", jsonHdr)
      nullCode = ord(c.code)

    waitFor skenario()

    check numCode == 201
    check numName == "123"
    check boolCode == 400
    check boolBody == """{"error":"kind must be http or push"}"""
    check nullCode == 400
