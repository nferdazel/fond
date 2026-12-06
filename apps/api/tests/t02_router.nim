## N02 — router: pencocokan rute (unit) dan perilaku HTTP (integrasi).
##
## Sengaja mendaftarkan rutenya sendiri di sini, bukan memakai `routes/`
## milik modul lain, supaya test ini tidak ikut merah hanya karena modul lain
## sedang dikerjakan paralel.
##
## Catatan: `check` dari std/unittest tidak bisa dipakai di dalam prosedur
## `{.async.}` (template `quote`-nya bertabrakan dengan transformasi async),
## karena itu hasil request ditampung dulu lalu di-`check` di luar.
## offline: no database, no network

import std/[unittest, asyncdispatch, asyncnet, httpclient, json, net, strutils, tables]

import ../src/http
import ../src/dns
import ../src/routes/auth
import ../src/routes/helpers

const TestPort = 18768

proc pingHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.json(Http200, %*{"service": "fond-api", "status": "ok"})

proc clientHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.json(Http200, %*{"id": parseInt(ctx.params["id"])})

proc boomHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  ## Handler yang MELEMPAR. Pelindung di `handleRequest` harus menjawab 500 dan
  ## proses tetap hidup (AGENTS §8 #4: exception tak tertangkap mematikan proses,
  ## bukan hanya satu permintaan).
  raise newException(ValueError, "boom internal")

proc defectHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  ## Handler yang melempar `Defect` (bukan `CatchableError`): jalur yang dulu
  ## mematikan proses meski pelindung `handleRequest` ada.
  var kosong: seq[int]
  discard kosong[0]

proc hapusHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  ## 204 tanpa badan: dipakai mengunci aturan "tanpa Content-Length" (RFC 7230).
  await ctx.req.respond(Http204, "", newHttpHeaders())

proc registerTestRoutes() =
  get("/api/ping", pingHandler)
  get("/api/clients/{id}", clientHandler)
  get("/api/boom", boomHandler)
  get("/api/defect", defectHandler)
  delete("/api/hapus", hapusHandler)

var serverDimulai = false

proc pastikanServer() =
  ## Daftarkan rute lalu nyalakan server test — sekali per proses. Dulu test
  ## kedua bergantung pada test pertama yang menyalakan server; sekarang tidak,
  ## dan pendaftaran rute pun tidak berulang (dulu ikut berulang tiap test).
  if not serverDimulai:
    registerTestRoutes()
    asyncCheck start(TestPort)
    serverDimulai = true

proc kirimMentah(permintaan: string, ms = 3000): string =
  ## Kirim byte mentah ke server test, kembalikan balasan apa adanya ("TIMEOUT"
  ## bila tak ada balasan dalam `ms`). `httpclient` selalu mengirim header yang
  ## benar, jadi jalur galat parser hanya bisa dijangkau lewat soket mentah.
  var hasil = "TIMEOUT"
  proc skenario() {.async.} =
    let sock = newAsyncSocket(buffered = false)
    await sock.connect("127.0.0.1", Port(TestPort))
    await sock.send(permintaan)
    let fut = sock.recv(8192)
    if await withTimeout(fut, ms):
      hasil = fut.read()
    if not sock.isClosed:
      sock.close()
  waitFor skenario()
  hasil

proc kodeStatus(balasan: string): string =
  ## "HTTP/1.1 413 Content Too Large\r\n..." -> "413". Frasa alasan sengaja tidak
  ## dikunci di test jalur galat; yang penting kodenya.
  let bagian = balasan.split("\r\n")[0].split(' ')
  if bagian.len >= 2: bagian[1] else: balasan

proc kirimMentahUtuh(permintaan: string, ms = 1000): string =
  ## Varian `kirimMentah` yang menampung SELURUH balasan sampai server menutup
  ## koneksi. Perlu karena balasan `100 Continue` bisa tiba di paket terpisah dari
  ## respons final; satu `recv` saja bisa menangkap yang pertama saja.
  var buf = ""
  proc skenario() {.async.} =
    let sock = newAsyncSocket(buffered = false)
    await sock.connect("127.0.0.1", Port(TestPort))
    await sock.send(permintaan)
    for _ in 0 ..< 30:
      let fut = sock.recv(8192)
      if not (await withTimeout(fut, ms)):
        break
      let data = fut.read()
      if data.len == 0:
        break
      buf.add data
    if not sock.isClosed:
      sock.close()
  waitFor skenario()
  buf

suite "matchRoute (unit)":
  test "path identik cocok":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/api/ping"), splitPath("/api/ping"), p)

  test "trailing slash TIDAK cocok":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/ping/"), p)

  test "root saja":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/"), splitPath("/"), p)
    check not matchRoute(splitPath("/api/ping"), splitPath("/"), p)

  test "path param terisi":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients/42"), p)
    check p["id"] == "42"

  test "segmen kosong bukan param yang sah":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients//"), p)

  test "jumlah segmen beda":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/ping/extra"), p)
    check not matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients"), p)

  test "literal beda":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/pings"), p)

suite "router (integrasi)":
  test "200 / 404 / 405 / trailing slash / path param":
    pastikanServer()

    var
      pingCode = 0
      pingBody = ""
      notFoundCode = 0
      notFoundBodyLen = -1
      trailingCode = 0
      methodCode = 0
      allowHeader = ""
      paramCode = 0
      paramBody = ""

    proc skenario() {.async.} =
      let client = newAsyncHttpClient()
      client.timeout = 3000          # jangan sampai suite menggantung
      let base = "http://127.0.0.1:" & $TestPort

      # Tunggu server siap (bind + accept), maksimal ~2 detik.
      for _ in 0 ..< 40:
        try:
          let r = await client.get(base & "/api/ping")
          pingCode = ord(r.code)
          pingBody = await r.body
          break
        except CatchableError:
          await sleepAsync(50)

      let nf = await client.get(base & "/api/tidak-ada")
      notFoundCode = ord(nf.code)
      notFoundBodyLen = (await nf.body).len

      let ts = await client.get(base & "/api/ping/")
      trailingCode = ord(ts.code)

      let na = await client.post(base & "/api/ping", "")
      methodCode = ord(na.code)
      allowHeader = na.headers["allow"]

      let pm = await client.get(base & "/api/clients/42")
      paramCode = ord(pm.code)
      paramBody = await pm.body

      client.close()

    check waitFor withTimeout(skenario(), 30000)

    check pingCode == 200
    check pingBody == """{"service":"fond-api","status":"ok"}"""
    check notFoundCode == 404
    check notFoundBodyLen == 0
    check trailingCode == 404
    check methodCode == 405
    check allowHeader == "GET, HEAD" # JAX-RS menyertakan HEAD bila ada GET
    check paramCode == 200
    check paramBody == """{"id":42}"""

  test "POST tanpa Content-Length sampai ke router (bukan 411, patch D-15)":
    # `httpclient` selalu mengirim `Content-Length: 0`, jadi kasus ini hanya bisa
    # diuji lewat soket mentah.
    pastikanServer()
    let statusLine = kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")
    # Yang penting: request sampai ke router (405 karena /api/ping hanya GET).
    # Versi stdlib menjawab 411 sebelum router sempat jalan.
    check statusLine.split("\r\n")[0] == "HTTP/1.1 405 Method Not Allowed"

  test "jalur galat parser: 411 chunked, 400 CL/baris rusak, 413 terlalu besar":
    pastikanServer()

    # `Transfer-Encoding: chunked` belum didukung → dilaporkan 411, bukan
    # diam-diam dianggap badan kosong (kontrak di AGENTS §2).
    check kodeStatus(kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Transfer-Encoding: chunked\r\n\r\n")) == "411"

    # `Content-Length` bukan angka / negatif → 400, bukan 500.
    check kodeStatus(kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: abc\r\n\r\n")) == "400"
    check kodeStatus(kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: -1\r\n\r\n")) == "400"

    # Di atas batas 8 MiB → 413 yang dijawab SEBELUM membaca badan, jadi klien
    # yang menjanjikan badan raksasa tidak menahan koneksi ini.
    check kodeStatus(kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: 9000000\r\n\r\n")) == "413"

    # Rute publik `auth` punya batas kecil sendiri: badannya beberapa ratus byte,
    # dan 8 MiB di jalur tanpa sesi berarti alokasi besar sebelum auth berjalan.
    check kodeStatus(kirimMentah("POST /api/auth/login HTTP/1.1\r\n" &
      "Host: 127.0.0.1\r\nContent-Length: 5000\r\n\r\n")) == "413"

    # Baris permintaan rusak / metode tak dikenal → 400.
    check kodeStatus(kirimMentah("GARBAGE\r\n\r\n")) == "400"
    check kodeStatus(kirimMentah("FOO /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")) == "400"

    # Beberapa `Content-Length` dengan nilai BERBEDA → 400 (RFC 7230 §3.3.2:
    # vektor request smuggling lewat front-proxy yang meneruskan keduanya).
    check kodeStatus(kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: 0\r\nContent-Length: 5\r\n\r\n")) == "400"

  test "204 tidak membawa Content-Length (RFC 7230 §3.3.2)":
    pastikanServer()
    let balasan = kirimMentah("DELETE /api/hapus HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
    check kodeStatus(balasan) == "204"
    check not balasan.toLowerAscii.contains("content-length")

  test "Expect: 100-continue dijawab 100 Continue lalu respons final (A-22)":
    pastikanServer()

    # Ada badan → server mengirim `100 Continue` lebih dulu, baru respons rute.
    # `/api/ping` hanya GET, jadi POST dijawab 405.
    let adaBadan = kirimMentahUtuh("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Expect: 100-continue\r\nContent-Length: 5\r\n\r\nhello")
    check adaBadan.startsWith("HTTP/1.1 100 Continue\r\n\r\n")
    check adaBadan.contains("HTTP/1.1 405 Method Not Allowed")

    # Tanpa badan (tak ada Content-Length) → JANGAN ada `100 Continue`
    # (RFC 7231 §5.1.1 hanya berlaku bila klien punya badan untuk ditunggu).
    let tanpaBadan = kirimMentahUtuh("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Expect: 100-continue\r\n\r\n")
    check not tanpaBadan.contains("100 Continue")
    check kodeStatus(tanpaBadan) == "405"

  test "HEAD dijalankan sebagai GET tanpa badan; OPTIONS 200 + Allow (A-41)":
    pastikanServer()

    # HEAD: JAX-RS menjalankan handler `@GET` dan membuang badannya.
    let headBalasan = kirimMentah("HEAD /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
    let pisah = headBalasan.find("\r\n\r\n")
    check pisah > 0
    check kodeStatus(headBalasan) == "200"
    # `Content-Length` tetap ada (ukuran yang akan diterima GET)…
    check headBalasan.toLowerAscii.contains("content-length: ")
    # …tetapi badannya kosong.
    check headBalasan[pisah + 4 .. ^1].len == 0

    # OPTIONS: dibangkitkan dari metadata rute → 200 + Allow (termasuk HEAD).
    let optBalasan = kirimMentah("OPTIONS /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
    check kodeStatus(optBalasan) == "200"
    check optBalasan.toLowerAscii.contains("allow: get, head")

    # OPTIONS pada path yang tidak ada tetap 404.
    check kodeStatus(kirimMentah(
      "OPTIONS /api/tidak-ada HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")) == "404"

  test "handler yang melempar → 500, proses tetap melayani permintaan berikutnya":
    pastikanServer()
    # Pelindung proses (AGENTS §8 #4): handler melempar, jawabannya 500 — dan
    # permintaan setelahnya tetap dilayani normal, bukan proses mati.
    check kodeStatus(kirimMentah("GET /api/boom HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")) == "500"
    check kodeStatus(kirimMentah("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")) == "200"

  test "handler yang melempar Defect juga 500, proses tetap hidup":
    ## `except CatchableError` tidak menangkap `IndexDefect`: dulu satu handler
    ## seperti ini mematikan seluruh API (proses PID 1, tanpa supervisor).
    pastikanServer()
    check kodeStatus(kirimMentah("GET /api/defect HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")) == "500"
    check kodeStatus(kirimMentah("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")) == "200"

  test "klien diam diputus 408, bukan menahan koneksi selamanya (A-18)":
    pastikanServer()
    bacaRequestMs = 300 # percepat; produksi memakai 10 detik

    # Kepala belum lengkap (tanpa CRLF CRLF) lalu klien diam.
    let diam = kirimMentah("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1")
    # Badan yang tak pernah datang (Content-Length 10, dikirim 1 byte).
    let setengah = kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: 10\r\n\r\nA")

    bacaRequestMs = 10_000
    check kodeStatus(diam) == "408"
    check kodeStatus(setengah) == "408"

  test "koneksi di atas batas dijawab 503 (A-18)":
    pastikanServer()
    maxKoneksiAktif = 1
    bacaRequestMs = 3000 # tahan koneksi pertama selama jendela uji

    var tahan: AsyncSocket
    proc bukaPenahan() {.async.} =
      tahan = newAsyncSocket(buffered = false)
      await tahan.connect("127.0.0.1", Port(TestPort))
      await tahan.send("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1")

    waitFor bukaPenahan()  # koneksi ini masih dihitung aktif (kepalanya belum utuh)
    let ditolak = kirimMentah("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")
    if not tahan.isClosed:
      tahan.close()

    maxKoneksiAktif = 512
    bacaRequestMs = 10_000
    check kodeStatus(ditolak) == "503"
    # Setelah penahan ditutup, koneksi berikutnya dilayani normal lagi.
    check kodeStatus(kirimMentah("GET /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Connection: close\r\n\r\n")) == "200"

  test "jatah badan global: koneksi kedua ditolak 503, bukan OOM (A-18)":
    ## Tanpa jatah total, `maxBodyBytes` x `maxKoneksiAktif` = ~4 GiB RSS dan
    ## dapat dicapai tanpa login. Koneksi pertama menahan badannya, koneksi
    ## kedua harus ditolak walau batas per-request belum dilanggar.
    pastikanServer()
    maxBodyBytesInFlight = 1024
    bacaRequestMs = 3000

    var tahan: AsyncSocket
    proc bukaPenahan() {.async.} =
      tahan = newAsyncSocket(buffered = false)
      await tahan.connect("127.0.0.1", Port(TestPort))
      await tahan.send("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
        "Content-Length: 900\r\n\r\nA")

    waitFor bukaPenahan() # meminjam 900 dari 1024 byte
    # Server memproses header secara asinkron; tunggu pinjamannya terpasang.
    for _ in 0 ..< 40:
      if bodyBytesInFlight > 0:
        break
      waitFor sleepAsync(50)
    let ditolak = kirimMentah("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
      "Content-Length: 500\r\n\r\nA")
    if not tahan.isClosed:
      tahan.close()
    maxBodyBytesInFlight = 32 * 1024 * 1024
    bacaRequestMs = 10_000

    check kodeStatus(ditolak) == "503"
    # Pinjamannya kembali saat koneksi penahan ditutup (server memproses close
    # secara asinkron, jadi tunggu sebentar sebelum memeriksa).
    for _ in 0 ..< 40:
      if bodyBytesInFlight == 0:
        break
      waitFor sleepAsync(50)
    check bodyBytesInFlight == 0

suite "non-blocking DNS (dns.nim)":
  test "literal IPv4 & IPv6 langsung selesai tanpa lookup":
    let ip4 = waitFor resolveHostAsync("127.0.0.1", Port(80), 1000)
    check ip4.len == 1
    check ip4[0].ip == "127.0.0.1"

    let ip6 = waitFor resolveHostAsync("::1", Port(80), 1000)
    check ip6.len == 1
    check ip6[0].ip == "::1"

    let ip6b = waitFor resolveHostAsync("[::1]", Port(80), 1000)
    check ip6b.len == 1
    check ip6b[0].ip == "::1"

  test "resolusi hostname di worker thread tanpa memblokir loop":
    let lh = waitFor resolveHostAsync("localhost", Port(80), 2000)
    check lh.len >= 1

  test "domain tak ada gagal, tidak pernah mengembalikan alamat":
    ## Kegagalannya sendiri yang dikontrak, bukan jenisnya. Resolver runner GitHub
    ## bisa menjawab NXDOMAIN dalam milidetik (IOError) atau menggantung sampai
    ## budget habis (TimeoutError); dua-duanya benar, dan yang salah hanyalah diam
    ## lalu mengembalikan alamat. Menuntut IOError saja membuat test merah di
    ## runner dengan resolver lambat tanpa ada yang rusak di kode (2026-11-24).
    var gagal = false
    var alamat = 0
    try:
      alamat = (waitFor resolveHostAsync("domain-palsu-tak-ada.test", Port(80), 2000)).len
    except IOError, TimeoutError:
      gagal = true
    check gagal
    check alamat == 0

suite "otorisasi RBAC per-role (routes/helpers.nim)":
  test "role viewer ditolak 403 Forbidden pada mutating handler":
    var h = newHttpHeaders()
    h["x-user-role"] = "viewer"
    let ctx = Ctx(req: Request(headers: h))
    let ok = waitFor requireRole(ctx, "owner", "staff")
    check not ok

  test "role owner dan staff diizinkan":
    var hOwner = newHttpHeaders()
    hOwner["x-user-role"] = "owner"
    let ctxOwner = Ctx(req: Request(headers: hOwner))
    check waitFor requireRole(ctxOwner, "owner", "staff")

    var hStaff = newHttpHeaders()
    hStaff["x-user-role"] = "staff"
    let ctxStaff = Ctx(req: Request(headers: hStaff))
    check waitFor requireRole(ctxStaff, "owner", "staff")

  test "tanpa role ditolak 401 Unauthorized":
    let ctxAnon = Ctx(req: Request(headers: newHttpHeaders()))
    check not (waitFor requireRole(ctxAnon, "owner", "staff"))

suite "client IP extraction & proxy terpercaya (routes/auth.nim)":
  test "proxy terpercaya 127.0.0.1 membaca header CF-Connecting-IP":
    var h = newHttpHeaders()
    h["cf-connecting-ip"] = "203.0.113.50"
    let ctx = Ctx(req: Request(headers: h, remoteAddress: "127.0.0.1"))
    check extractClientIp(ctx) == "203.0.113.50"

  test "proxy terpercaya ::1 membaca hop KANAN X-Forwarded-For":
    # Entri kanan adalah hop yang ditempel proxy; entri kiri dikirim klien.
    var h = newHttpHeaders()
    h["x-forwarded-for"] = "198.51.100.10, 10.0.0.1"
    let ctx = Ctx(req: Request(headers: h, remoteAddress: "::1"))
    check extractClientIp(ctx) == "10.0.0.1"

  test "entri XFF kiriman klien tidak bisa memindahkan bucket login":
    # Dulu entri paling kiri dipakai, jadi `X-Forwarded-For: 1.2.3.<n>` per
    # request menghapus batas 20 percobaan/menit dan menumbuhkan tabel bucket.
    var a = newHttpHeaders()
    a["x-forwarded-for"] = "1.2.3.4, 127.0.0.1"
    let ctxA = Ctx(req: Request(headers: a, remoteAddress: "127.0.0.1"))
    var b = newHttpHeaders()
    b["x-forwarded-for"] = "5.6.7.8, 127.0.0.1"
    let ctxB = Ctx(req: Request(headers: b, remoteAddress: "127.0.0.1"))
    check extractClientIp(ctxA) == extractClientIp(ctxB)

  test "koneksi langsung non-proxy mengabaikan spoofed headers":
    var h = newHttpHeaders()
    h["cf-connecting-ip"] = "1.2.3.4"
    h["x-forwarded-for"] = "5.6.7.8"
    let ctx = Ctx(req: Request(headers: h, remoteAddress: "203.0.113.99"))
    check extractClientIp(ctx) == "203.0.113.99"

  test "loopback selalu dipercaya tanpa konfigurasi CIDR":
    check isTrustedProxy("127.0.0.1")
    check isTrustedProxy("::1")
    check isTrustedProxy("::ffff:127.0.0.1")

  test "CIDR gateway container dipercaya, di luar CIDR tidak":
    # Produksi: peer API adalah gateway pasta 10.89.0.0/24, bukan 127.0.0.1.
    check isTrustedProxy("10.89.0.73", "10.89.0.0/24")
    check isTrustedProxy("10.89.0.1", "10.0.0.0/8, 10.89.0.0/24")
    check not isTrustedProxy("10.89.1.5", "10.89.0.0/24")
    check not isTrustedProxy("10.90.0.1", "10.89.0.0/24")
    # Prefix byte penuh, bukan prefix string: 10.8.0.0/8 bukan 10.89.
    check not isTrustedProxy("10.89.0.73", "10.8.0.0/16")
    # /0 mencakup semua alamat.
    check isTrustedProxy("203.0.113.9", "0.0.0.0/0")

  test "CIDR rusak diabaikan, tidak melempar":
    check not isTrustedProxy("10.89.0.73", "bukan-cidr")
    check not isTrustedProxy("10.89.0.73", "10.89.0.0/")
    check not isTrustedProxy("10.89.0.73", "10.89.0.0/abc")
    check not isTrustedProxy("10.89.0.73", "999.1.1.1/8")
    check not isTrustedProxy("10.89.0.73", ",,,")
    # Entri rusak di tengah daftar tidak membatalkan entri yang sah.
    check isTrustedProxy("10.89.0.73", "bukan-cidr,10.89.0.0/24")

  test "prefix bukan kelipatan 8 tidak melempar dan cocok dengan benar":
    ## `byte(0xFF shl n)` melempar RangeDefect bila n bukan kelipatan 8. Test ini
    ## menjaga jalur topeng byte-parsial, yang dipakai CIDR seperti /25 dan /20.
    check isTrustedProxy("10.89.0.73", "10.89.0.0/25")
    check not isTrustedProxy("10.89.0.200", "10.89.0.0/25")
    check isTrustedProxy("10.89.15.255", "10.89.0.0/20")
    check not isTrustedProxy("10.89.16.0", "10.89.0.0/20")
    check isTrustedProxy("192.168.3.9", "192.168.0.0/22")
    check not isTrustedProxy("192.168.4.0", "192.168.0.0/22")

  test "peer proxy terpercaya: CF header dihormati, dari luar diabaikan":
    var h = newHttpHeaders()
    h["cf-connecting-ip"] = "203.0.113.50"
    let dariGateway = Ctx(req: Request(headers: h, remoteAddress: "10.89.0.73"))
    check extractClientIp(dariGateway, "10.89.0.0/24") == "203.0.113.50"
    # Peer yang tidak dipercaya mengabaikan header yang sama sekali.
    let dariLuar = Ctx(req: Request(headers: h, remoteAddress: "198.51.100.7"))
    check extractClientIp(dariLuar, "10.89.0.0/24") == "198.51.100.7"

  test "peer gateway tanpa CIDR dikonfigurasi mengabaikan header":
    ## Inilah bug produksi: default kosong harus tetap aman (fail-closed),
    ## bukan mempercayai header dari alamat apa pun.
    var h = newHttpHeaders()
    h["x-forwarded-for"] = "1.2.3.4"
    let ctx = Ctx(req: Request(headers: h, remoteAddress: "10.89.0.73"))
    check extractClientIp(ctx) == "10.89.0.73"
    check extractClientIp(ctx, "10.89.0.0/24") == "1.2.3.4"

  test "tabel bucket login tidak tumbuh tanpa batas":
    ## Dulu prune hanya jalan bila entri KEDALUWARSA, jadi banjir IP yang masih
    ## hidup menumbuhkan tabel selamanya. Batas keras: tetap di bawah 1024 +
    ## satu entri baru walau semuanya hidup.
    for i in 0 ..< 3000:
      discard bolehCobaLogin("10.1." & $(i div 256) & "." & $(i mod 256))
    # IP yang belum pernah muncul tetap mendapat jatah penuh: tabelnya memang
    # dipangkas, bukan sekadar tumbuh lambat.
    check bolehCobaLogin("172.16.0.1")
    check jumlahBucketLogin() <= 1024
