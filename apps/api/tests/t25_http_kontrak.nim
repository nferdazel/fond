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

import std/[asyncdispatch, httpclient, httpcore, json, options, os, sequtils,
  strutils, tables, unittest]

import ../src/auth/[cookie, filter, service]
import ../src/config
import ../src/db as dbmod
import ../src/http
import ../src/migrate
import ../src/routes/[auth, clients, health, heartbeat, invoices, monitors,
  payments, ping, projects, server, summary]
import ./helpers

const TestPort = 18773

let db = openDb(testCfg("fond_server25"))

var serverStarted = false

proc ensureServer() =
  ## Daftarkan seluruh rute produksi lalu nyalakan server test (sekali per proses).
  if serverStarted:
    return
  serverStarted = true
  ping.registerRoutes()
  health.registerRoutes(db)
  auth.registerRoutes(db, testCfg("fond_server25"))
  clients.registerRoutes(db)
  projects.registerRoutes(db)
  invoices.registerRoutes(db, testCfg("fond_server25"))
  payments.registerRoutes(db)
  server.registerRoutes(db, testCfg("fond_server25"))
  summary.registerRoutes(db)
  monitors.registerRoutes(db, testCfg("fond_server25"))
  heartbeat.registerRoutes(db)
  registerAuthFilter(db)
  asyncCheck start(TestPort)

type ReqResult = tuple[code: HttpCode, ct: string, body: string, allow: string,
  reqId: string]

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
    if r.headers.hasKey("allow"):
      result.allow = r.headers["allow"]
    else:
      result.allow = ""
    if r.headers.hasKey("x-request-id"):
      result.reqId = r.headers["x-request-id"]
    else:
      result.reqId = ""
    result.body = await r.body
  finally:
    client.close()

suite "kontrak HTTP lintas modul":
  test "404 polos untuk {id} non-numerik, seragam di kelima modul":
    resetSchema(db)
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
    resetSchema(db)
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
    check klienBody == """{"error":"client not found"}"""
    check proyekCode == 200
    check proyekBody == "[]"
    check bayarCode == 200
    check bayarBody == "[]"
    check queryCode == 404
    check queryCt == ""
    check queryLen == 0

  test "angka di luar jangkauan long -> 404 polos, bukan 500":
    # `parseBiggestInt` melempar ValueError untuk angka > int64, dan dulu
    # ValueError itu lolos keluar `apiTry` (pathId dipanggil sebelum apiTry)
    # sehingga jawabannya 500. Java `Long.valueOf` → NumberFormatException →
    # 404 polos, jadi perilaku yang benar sudah ditentukan kontrak.
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let hdr = newHttpHeaders({"Cookie": cookieName & "=" & session})
    const besar = "99999999999999999999999" # 23 digit, > int64
    var hasil: seq[tuple[path: string, code: int, ct: string, len: int]]

    proc skenario() {.async.} =
      for path in ["/api/clients/" & besar, "/api/projects/" & besar,
          "/api/invoices/" & besar, "/api/projects?clientId=" & besar,
          "/api/payments?invoiceId=" & besar]:
        let r = await oneRequest(HttpGet, base & path, "", hdr)
        hasil.add (path, ord(r.code), r.ct, r.body.len)

    waitFor skenario()

    check hasil.len == 5
    for h in hasil:
      check h.code == 404
      check h.ct == ""
      check h.len == 0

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

  test "@Size dihitung karakter ala Java (A-16) di klien/project/monitor":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})
    var hasil: seq[tuple[label: string, code: int, body: string]]

    proc skenario() {.async.} =
      # 200 huruf 'é' = 400 byte di UTF-8, tetapi 200 karakter di Java → 201.
      let klien = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"" & repeat("é", 200) & "\"}", jsonHdr)
      hasil.add ("klien 200 karakter", ord(klien.code), klien.body)
      let cid = if klien.code == Http201: parseJson(klien.body)["id"].getInt else: 0

      let klienPanjang = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"" & repeat("é", 201) & "\"}", jsonHdr)
      hasil.add ("klien 201 karakter", ord(klienPanjang.code), klienPanjang.body)

      let proyek = await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"" & repeat("é", 200) & "\"}",
        jsonHdr)
      hasil.add ("project 200 karakter", ord(proyek.code), proyek.body)

      let proyekPanjang = await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"" & repeat("é", 201) & "\"}",
        jsonHdr)
      hasil.add ("project 201 karakter", ord(proyekPanjang.code),
        proyekPanjang.body)

      let monitor = await oneRequest(HttpPost, base & "/api/monitors",
        "{\"name\":\"" & repeat("é", 120) &
        "\",\"url\":\"https://example.test/a16\"}", jsonHdr)
      hasil.add ("monitor 120 karakter", ord(monitor.code), monitor.body)

      let monitorPanjang = await oneRequest(HttpPost, base & "/api/monitors",
        "{\"name\":\"" & repeat("é", 121) &
        "\",\"url\":\"https://example.test/a16b\"}", jsonHdr)
      hasil.add ("monitor 121 karakter", ord(monitorPanjang.code),
        monitorPanjang.body)

    waitFor skenario()

    check hasil.len == 6
    check hasil[0].code == 201
    check hasil[1].code == 400
    check hasil[1].body == """{"error":"name: size must be between 0 and 200"}"""
    check hasil[2].code == 201
    check hasil[3].code == 400
    check hasil[3].body == """{"error":"name: size must be between 0 and 200"}"""
    check hasil[4].code == 201
    check hasil[5].code == 400
    check hasil[5].body == """{"error":"name: size must be between 0 and 120"}"""

  test "filter auth: OPTIONS preflight lolos tanpa cookie (bukan 401)":
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    var
      code = 0
      allow = ""

    proc skenario() {.async.} =
      let r = await oneRequest(HttpOptions, base & "/api/clients", "",
        newHttpHeaders())
      code = ord(r.code)
      allow = r.allow

    waitFor skenario()

    # Filter melewatkan OPTIONS; router menjawab 200 + Allow (JAX-RS §3.2).
    check code == 200
    check allow.contains("GET")
    check allow.contains("POST")

  test "filter auth: jalur non-/api lolos tanpa cookie (health 200)":
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    var
      code = 0
      body = ""

    proc skenario() {.async.} =
      let r = await oneRequest(HttpGet, base & "/q/health/live", "",
        newHttpHeaders())
      code = ord(r.code)
      body = r.body

    waitFor skenario()

    check code == 200
    check body.contains("\"status\": \"UP\"")

  test "tanggal project tak sah -> 400, bukan 500 dari Postgres":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    proc buat(kolom, tanggal: string): Future[ReqResult] {.async.} =
      let klien = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"PT " & tanggal & "\"}", jsonHdr)
      let cid = parseJson(klien.body)["id"].getInt
      return await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"P\",\"" & kolom & "\":\"" &
        tanggal & "\"}", jsonHdr)

    var hasil: seq[tuple[label: string, code: int, body: string]]
    proc skenario() {.async.} =
      # Bentuk `YYYY-MM-DD` sah tetapi tanggalnya tidak ada: sebelumnya
      # diteruskan ke Postgres, yang menolaknya, jadi rute menjawab 500.
      for (kolom, tanggal) in [("startedAt", "2026-02-30"),
          ("endedAt", "2026-13-01"), ("startedAt", "0000-00-00")]:
        let r = await buat(kolom, tanggal)
        hasil.add (kolom & "=" & tanggal, ord(r.code), r.body)
      # Tanggal yang benar tetap diterima.
      let sah = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"PT Sah\"}", jsonHdr)
      let cid = parseJson(sah.body)["id"].getInt
      let ok = await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"P\",\"startedAt\":\"2024-02-29\"}",
        jsonHdr)
      hasil.add ("startedAt=2024-02-29", ord(ok.code), ok.body)

    waitFor skenario()

    check hasil.len == 4
    check hasil[0].code == 400
    check hasil[1].code == 400
    check hasil[2].code == 400
    check hasil[3].code == 201

  test "status project di luar active/paused/done -> 400":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})

    var cid = 0
    proc mkClient() {.async.} =
      let klien = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"PT Status\"}", jsonHdr)
      cid = parseJson(klien.body)["id"].getInt
    waitFor mkClient()

    proc buat(status: string): Future[ReqResult] {.async.} =
      await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"P\",\"status\":\"" & status &
        "\"}", jsonHdr)

    var hasil: seq[tuple[status: string, code: int, body: string]]
    proc skenario() {.async.} =
      for s in ["active", "paused", "done", "completed", "", "ACTIVE"]:
        let r = await buat(s)
        hasil.add (s, ord(r.code), r.body)

    waitFor skenario()
    # Tiga kata kanonik diterima; `completed` adalah sinonim yang dulu lolos dan
    # membuat `activeProjects` (status <> 'done') menghitungnya sebagai aktif.
    check hasil[0].code == 201
    check hasil[1].code == 201
    check hasil[2].code == 201
    check hasil[3].code == 400
    check "status: must be one of active, paused, done" in hasil[3].body
    check hasil[4].code == 400
    check hasil[5].code == 400

  test "A-51: kegagalan DB project -> 500 polos lewat HTTP":
    resetSchema(db)
    discard bootstrapOwner(db, "harness", "Harness Owner",
      "harness@example.test", "harness-secret")
    let session = login(db, "harness", "harness-secret").get.token
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    let jsonHdr = newHttpHeaders({"Content-Type": "application/json",
      "Cookie": cookieName & "=" & session})
    var
      kode = 0
      ct = ""
      body = ""

    proc skenario() {.async.} =
      # Klien + project nyata, lalu PUT tanpa `status`. Service TIDAK memberi
      # default saat update (parity Java), jadi kolom NOT NULL menolaknya:
      # `DbError` lolos dari `except ApiError` rute → pembungkus HTTP → 500.
      let klien = await oneRequest(HttpPost, base & "/api/clients",
        "{\"name\":\"PT A51\"}", jsonHdr)
      let cid = parseJson(klien.body)["id"].getInt
      let proyek = await oneRequest(HttpPost, base & "/api/projects",
        "{\"clientId\":" & $cid & ",\"name\":\"P\"}", jsonHdr)
      let pid = parseJson(proyek.body)["id"].getInt
      let r = await oneRequest(HttpPut, base & "/api/projects/" & $pid,
        "{\"clientId\":" & $cid & ",\"name\":\"P2\"}", jsonHdr)
      kode = ord(r.code)
      ct = r.ct
      body = r.body

    waitFor skenario()

    # 500 dari `handleRequest`: tanpa content-type, tanpa badan (bukan
    # `application/json` polos seperti error 4xx — itu hanya untuk `ctx.error`).
    check kode == 500
    check ct == ""
    check body == ""

  test "access log: tiap respons membawa X-Request-Id, ID kiriman klien dipakai":
    ensureServer()

    let base = "http://127.0.0.1:" & $TestPort
    var
      idPertama = ""
      idKedua = ""
      idDipakai = ""
      idDitolak = ""
      idTanpaRute = ""

    proc skenario() {.async.} =
      idPertama = (await oneRequest(HttpGet, base & "/q/health/live", "",
        newHttpHeaders())).reqId
      idKedua = (await oneRequest(HttpGet, base & "/q/health/live", "",
        newHttpHeaders())).reqId
      idDipakai = (await oneRequest(HttpGet, base & "/q/health/live", "",
        newHttpHeaders({"X-Request-Id": "trace-abc.123"}))).reqId
      # Isi yang tidak aman masuk log (spasi, kutip) tidak boleh diteruskan.
      idDitolak = (await oneRequest(HttpGet, base & "/q/health/live", "",
        newHttpHeaders({"X-Request-Id": "a b\"c"}))).reqId
      # 404 tidak punya template rute, tapi tetap wajib punya ID.
      idTanpaRute = (await oneRequest(HttpGet, base & "/tidak/ada", "",
        newHttpHeaders())).reqId

    waitFor skenario()

    check idPertama.len > 0
    check idKedua.len > 0
    check idPertama != idKedua          # satu permintaan satu ID
    check idDipakai == "trace-abc.123"  # ID dari proxy/klien dipertahankan
    check idDitolak.len > 0 and idDitolak != "a b\"c"
    check idTanpaRute.len > 0

  # HARUS TERAKHIR di berkas ini: throttle jendela-60-detik bersifat GLOBAL untuk
  # proses, jadi setelah kena 429 test yang butuh login akan ikut tertahan.
  test "login dibatasi (A-34): percobaan beruntun berhenti di 429":
    ensureServer()
    # Bucket throttle bersifat proses-global, dan tiap percobaan butuh detik
    # (bcrypt). Menembak 25 request sungguhan berarti jendela 60 detik bisa
    # habis di tengah loop, lalu hitungan mulai dari 1 lagi — test merah di
    # mesin lambat dan hijau di mesin cepat. Isi bucket sampai batas secara
    # langsung (unit), lalu buktikan bentuk 429-nya lewat satu request.
    resetLoginThrottle()
    var ditolak = -1
    for i in 1 .. loginLimit + 1:
      if not bolehCobaLogin("127.0.0.1"):
        ditolak = i
        break
    check ditolak == loginLimit + 1
    check not bolehCobaLogin("127.0.0.1")
    # IP lain tidak ikut tertahan: batas per-IP, bukan global.
    check bolehCobaLogin("203.0.113.77")

    let base = "http://127.0.0.1:" & $TestPort
    let hdr = newHttpHeaders({"Content-Type": "application/json"})
    var
      body429 = ""
      ct429 = ""
      kode = 0

    proc skenario() {.async.} =
      let r = await oneRequest(HttpPost, base & "/api/auth/login",
        "{\"username\":\"harness\",\"password\":\"salah\"}", hdr)
      kode = ord(r.code)
      body429 = r.body
      ct429 = r.ct

    waitFor skenario()

    check kode == 429
    check ct429 == "application/json"
    check body429 == """{"error":"too many login attempts"}"""
    resetLoginThrottle()
