## Test N25: kontrak HTTP lintas modul — bentuk respons untuk kasus tepi yang
## tidak di-capture golden.
##
## Fokus (audit A-08): `@PathParam long` dan `@QueryParam Long` yang gagal
## dikonversi harus **404 tanpa badan & tanpa content-type** (JAX-RS §3.2).
## Sebelumnya invoices/payments menjawab 404 berbadan, sedangkan
## projects/payments menjawab 400 berbadan untuk query — dua perilaku untuk
## situasi yang sama, dan tak satu pun teruji.
##
## Semua rute produksi didaftarkan seperti `fond.nim` (tanpa scheduler & SSE)
## supaya yang diuji benar-benar bentuk respons aplikasi.
##
## Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/t25_http_kontrak.nim`
## DB: `fond_server` (skema penuh dari 11 migrasi). Port uji 18773.

import std/[asyncdispatch, httpclient, httpcore, json, options, os, strutils,
  tables, unittest]

import ../src/auth/[cookie, filter, service]
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/routes/[auth, clients, health, heartbeat, invoices, monitors,
  payments, ping, projects, server, summary]

const TestPort = 18773

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_server", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false, monitorFailThreshold: 2)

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
  doAssert res.applied.len >= 11, "migrasi tidak lengkap: " & $res.applied.len

var serverStarted = false

proc ensureServer() =
  ## Daftarkan seluruh rute produksi lalu nyalakan server test (sekali per proses).
  if serverStarted:
    return
  serverStarted = true
  ping.registerRoutes()
  health.registerRoutes(db)
  auth.registerRoutes(db, testCfg())
  clients.registerRoutes(db)
  projects.registerRoutes(db)
  invoices.registerRoutes(db, testCfg())
  payments.registerRoutes(db)
  server.registerRoutes(db, testCfg())
  summary.registerRoutes(db)
  monitors.registerRoutes(db, testCfg())
  heartbeat.registerRoutes(db)
  registerAuthFilter(db)
  asyncCheck start(TestPort)

type ReqResult = tuple[code: HttpCode, ct: string, body: string]

proc oneRequest(meth: HttpMethod, url, body: string,
    headers: HttpHeaders): Future[ReqResult] {.async.} =
  let client = newAsyncHttpClient()
  client.timeout = 3000 # jangan menggantung bila server tidak menjawab
  try:
    let r = await client.request(url, meth, body = body, headers = headers)
    result.code = r.code
    if r.headers.hasKey("content-type"):
      result.ct = r.headers["content-type"]
    else:
      result.ct = ""
    result.body = await r.body
  finally:
    client.close()

suite "kontrak HTTP lintas modul":
  test "404 polos untuk {id} non-numerik, seragam di kelima modul":
    resetSchema()
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let hdr = newHttpHeaders({"Cookie": cookieName & "=" & session})
    # Metodenya dipilih yang benar-benar ada di Java: payments/monitors punya
    # `@DELETE {id}` tetapi TIDAK punya `@GET {id}` (GET di sana memang 405).
    let kasus = [("GET", "/api/clients/abc"), ("GET", "/api/projects/abc"),
      ("GET", "/api/invoices/abc"), ("DELETE", "/api/payments/abc"),
      ("DELETE", "/api/monitors/abc")]
    var hasil: seq[tuple[path: string, code: int, ct: string, len: int]]

    proc skenario() {.async.} =
      # tunggu server siap (bind + accept), maksimal ~2 detik
      var siap = false
      for _ in 0 ..< 40:
        if siap:
          break
        try:
          discard await oneRequest(HttpGet, base & "/api/ping", "",
            newHttpHeaders())
          siap = true
        except CatchableError:
          await sleepAsync(50)
      for (meth, path) in kasus:
        let r = await oneRequest(parseEnum[HttpMethod](meth), base & path, "",
          hdr)
        hasil.add (path, ord(r.code), r.ct, r.body.len)

    waitFor skenario()

    check hasil.len == 5
    for h in hasil:
      check h.code == 404     # bukan 400, dan bukan 500
      check h.ct == ""        # polos: tanpa content-type
      check h.len == 0        # …dan tanpa badan

  test "id/query numerik tetap seperti semula (404 berbadan, filter 200)":
    resetSchema()
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let hdr = newHttpHeaders({"Cookie": cookieName & "=" & session})
    var
      klienCode = 0
      klienCt = ""
      klienBody = ""
      proyekCode = 0
      proyekBody = ""
      bayarCode = 0
      bayarBody = ""
      queryCode = 0
      queryCt = ""
      queryLen = -1
      polosProyekCode = 0
      polosBayarCode = 0

    proc skenario() {.async.} =
      # TANPA parameter: daftar normal (bukan 404). Ini pernah rusak: cek `sah`
      # saja membuat daftar tanpa filter dijawab 404 (tertangkap harness golden).
      polosProyekCode = ord((await oneRequest(HttpGet, base & "/api/projects",
        "", hdr)).code)
      polosBayarCode = ord((await oneRequest(HttpGet, base & "/api/payments",
        "", hdr)).code)

      # id numerik yang tidak ada → 404 BERBADAN lewat service (`ctx.error`),
      # bukan jalur konversi; ini yang harus tetap sama.
      let a = await oneRequest(HttpGet, base & "/api/clients/999999", "", hdr)
      klienCode = ord(a.code)
      klienCt = a.ct
      klienBody = a.body

      # `?clientId=` numerik yang tidak ada → daftar kosong (bukan 404).
      let b = await oneRequest(HttpGet, base & "/api/projects?clientId=999999",
        "", hdr)
      proyekCode = ord(b.code)
      proyekBody = b.body

      let c = await oneRequest(HttpGet, base & "/api/payments?invoiceId=999999",
        "", hdr)
      bayarCode = ord(c.code)
      bayarBody = c.body

      # `?clientId=` non-numerik → 404 polos (JAX-RS §3.2), bukan 400 berbadan.
      let d = await oneRequest(HttpGet, base & "/api/projects?clientId=abc", "",
        hdr)
      queryCode = ord(d.code)
      queryCt = d.ct
      queryLen = d.body.len

    waitFor skenario()

    check polosProyekCode == 200
    check polosBayarCode == 200
    check klienCode == 404
    check klienCt == "application/json"
    check klienBody == """{"error":"klien tidak ditemukan"}"""
    check proyekCode == 200
    check proyekBody == "[]"
    check bayarCode == 200
    check bayarBody == "[]"
    check queryCode == 404
    check queryCt == ""
    check queryLen == 0

  test "/q/health/ready memeriksa DB (UP dengan koneksi hidup)":
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    var
      upCode = 0
      upCt = ""
      upBody = ""

    proc skenario() {.async.} =
      let a = await oneRequest(HttpGet, base & "/q/health/ready", "",
        newHttpHeaders())
      upCode = ord(a.code)
      upCt = a.ct
      upBody = a.body

    waitFor skenario()

    check upCode == 200
    check upCt == "application/json; charset=UTF-8"
    check upBody.contains("\"status\": \"UP\"")
    check upBody.contains("Database connections health check")
