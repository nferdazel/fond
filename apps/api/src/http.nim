## Lapisan HTTP: router + server tipis.
##
## **Kenapa bukan `std/asynchttpserver` (D-17).** `acceptRequest` menggabungkan
## "terima koneksi" dengan "proses seluruh siklus hidup koneksi", dan selalu
## meng-`await` callback-nya. Konsekuensinya terukur saat mengerjakan N21 (SSE):
## satu koneksi yang panjang — stream SSE yang memang tidak pernah selesai, atau
## sekadar tab browser yang menahan keep-alive — membekukan SELURUH API. Percobaan
## "detach" dengan `asyncCheck acceptRequest` malah membuat loop tanpa yield
## (busy-spin 100% CPU, tidak melayani apa pun) — bug itu ditemukan worker N12/N13
## saat replay golden, dan dilaporkan dengan jujur.
##
## Server di sini: SATU penerima (`await accept`) + SATU TUGAS per koneksi + satu
## request per koneksi (`Connection: close`). SSE menulis langsung ke soketnya
## (`req.client`) dan tidak pernah kembali, sehingga tidak memblokir koneksi lain.
##
## API publik (`Ctx`, `get/post/put/delete/patch`, `ctx.json`, `ctx.error`,
## `req.respond`, `req.body`, `req.url`, `req.headers`, `req.client`) sengaja
## dipertahankan supaya modul rute tidak perlu diubah.

import std/[asyncdispatch, asyncnet, httpcore, json, monotimes, net, options,
  strutils, tables, times, uri]

import log
import ops/[repository, writer]

export httpcore

const
  maxBodyBytes* = 8 * 1024 * 1024
    ## Batas badan request (asynchttpserver memakai 8 MiB, dipertahankan).
  maxBodyBytesAuth = 4 * 1024
    ## Batas badan untuk dua rute publik `auth` (login/bootstrap). Badannya
    ## beberapa ratus byte; 8 MiB di rute tanpa sesi berarti siapa pun bisa
    ## memaksa alokasi besar sebelum auth berjalan.
  maxHeaderBytes = 64 * 1024
var
  maxBodyBytesInFlight* = 32 * 1024 * 1024
    ## Total byte badan yang boleh ditahan SEMUA koneksi sekaligus. Tanpa ini
    ## `maxBodyBytes` x `maxKoneksiAktif` = ~4 GiB RSS, dapat dicapai tanpa
    ## login. Bisa diturunkan test.
  bacaRequestMs* = 10_000
    ## Batas TOTAL untuk membaca kepala + badan satu request (audit A-18). Klien
    ## yang membuka koneksi lalu diam, atau mengirim byte pelan, dulu menahan
    ## task + fd tanpa batas. Eksposur sudah diredam reverse proxy (Caddy), tetapi
    ## ini murah dan menutup jalur lewat koneksi langsung. Bisa diturunkan test
    ## supaya jalur 408 cepat diuji; produksi memakai bawaan.
  maxKoneksiAktif* = 512
    ## Batas koneksi yang dilayani bersamaan, supaya koneksi lambat tidak
    ## menghabiskan fd proses (di prod `ulimit -n` 1024). Seperti di atas, hanya
    ## test yang menurunkannya.
  koneksiAktif = 0
    ## Jumlah koneksi yang sedang dilayani (lihat `maxKoneksiAktif`).
  bodyBytesInFlight* = 0
    ## Byte badan yang sedang ditahan semua koneksi (lihat `maxBodyBytesInFlight`).

type
  Request* = object
    client*: AsyncSocket
    reqMethod*: HttpMethod
    url*: Uri
    headers*: HttpHeaders
    body*: string
    headOnly*: bool
      ## Dipakai jalur HEAD: handler `GET` tetap dijalankan, tetapi `respond`
      ## hanya menulis kepala (RFC 7231 §4.3.2).
    remoteAddress*: string
      ## Alamat IP remote socket peer yang terhubung langsung
    reqId*: string
      ## ID satu permintaan: dipakai access log dan dikembalikan sebagai
      ## `X-Request-Id`, supaya satu keluhan bisa dilacak ke satu baris log.
    rute*: string
      ## Template rute yang cocok (`/api/clients/{id}`), bukan path mentah —
      ## heartbeat membawa token di URL, jadi path mentah tidak boleh masuk log.
    mulai*: MonoTime
      ## Saat permintaan mulai diproses; dipakai untuk `ms` di access log.

  Ctx* = object
    req*: Request
    params*: Table[string, string]

  Handler* = proc (ctx: Ctx): Future[void] {.closure, gcsafe.}

  BeforeHandler* = proc (ctx: Ctx): Future[bool] {.closure, gcsafe.}
    ## Filter sebelum routing (parity ContainerRequestFilter). Kembalikan `false`
    ## bila filter sudah membalas sendiri — request dihentikan.

  Route = object
    meth: HttpMethod
    parts: seq[string]
    tpl: string
      ## Path pendaftaran apa adanya, dipakai access log (`{id}` tetap `{id}`).
    handler: Handler

proc remoteAddress*(req: Request): string =
  if req.remoteAddress.len > 0:
    return req.remoteAddress
  if not req.client.isNil:
    try:
      let (peer, _) = req.client.getPeerAddr()
      return peer
    except CatchableError:
      discard
  return ""

var routes: seq[Route]

# ---------------------------------------------------------------------------
# Parameter rute & query
# ---------------------------------------------------------------------------

proc angkaJavaSah(s: string): bool =
  ## Angka ala `Long.valueOf`/`Integer.valueOf` Java: awalan '-'/'+' opsional lalu
  ## digit desimal saja. `parseBiggestInt` Nim juga menerima `0x10` dan `1_0`,
  ## yang di Java BUKAN angka — kalau dibiarkan, nilai yang di sini "sah" justru
  ## 404 di Java (atau jadi id yang salah).
  if s.len == 0:
    return false
  var i = 0
  if s[0] == '-' or s[0] == '+':
    i = 1
  if i >= s.len:
    return false
  while i < s.len:
    if s[i] notin {'0' .. '9'}:
      return false
    inc i
  true

proc pathId*(ctx: Ctx, nama = "id"): Option[int64] =
  ## `@PathParam` bertipe `long`. Nilai non-numerik BUKAN 400, melainkan **404
  ## tanpa badan** — JAX-RS §3.2: konversi `@PathParam`/`@QueryParam`/`@MatrixParam`
  ## yang gagal "MUST generate an instance of NotFoundException ... and no entity".
  ## Pemanggil menjawab `respond(Http404, "", newHttpHeaders())` bila hasilnya
  ## `none`, sehingga kelima modul berperilaku sama (dulu invoices/payments
  ## menjawab 404 berbadan).
  let teks = ctx.params.getOrDefault(nama)
  if not angkaJavaSah(teks):
    return none(int64)
  try:
    some(parseBiggestInt(teks).int64)
  except ValueError:
    # Lebih dari 19 digit: di luar jangkauan `long` Java, jadi `Long.valueOf`
    # melempar NumberFormatException → 404 polos, bukan 500.
    none(int64)

proc queryId*(ctx: Ctx, nama: string): tuple[ada, sah: bool, nilai: int64] =
  ## `@QueryParam("x") Long`: aturan 404-tanpa-badan yang sama seperti
  ## `@PathParam` (JAX-RS §3.2). `ada=false` = parameter tidak dikirim;
  ## `sah=false` = nilainya tak bisa dipetakan → pemanggil menjawab 404 polos
  ## (bukan 400 berbadan, dan bukan pula diabaikan diam-diam).
  for (k, v) in decodeQuery(ctx.req.url.query):
    if k == nama:
      result.ada = true
      if angkaJavaSah(v):
        try:
          result.nilai = parseBiggestInt(v).int64
          result.sah = true
        except ValueError:
          discard # di luar jangkauan long: `sah` tetap false → 404 polos
      return

# ---------------------------------------------------------------------------
# Router
# ---------------------------------------------------------------------------

proc splitPath*(path: string): seq[string] =
  ## Pisahkan path menjadi segmen.
  ##
  ## Sengaja KETAT: segmen kosong di ujung dipertahankan, sehingga
  ## `/api/ping/` TIDAK dianggap sama dengan `/api/ping` (parity dengan JAX-RS,
  ## yang tidak memaafkan trailing slash).
  result = path.split('/')
  if result.len > 0 and result[0].len == 0:
    result.delete(0)

proc matchRoute*(routeParts, pathParts: seq[string],
    params: var Table[string, string]): bool =
  ## Cocokkan segmen rute dengan segmen path. `{nama}` = path param.
  if routeParts.len != pathParts.len:
    return false
  for i in 0 ..< routeParts.len:
    let r = routeParts[i]
    let isParam = r.len > 2 and r[0] == '{' and r[^1] == '}'
    if isParam:
      # Segmen kosong bukan nilai param yang sah (`/api/clients//` -> 404).
      if pathParts[i].len == 0:
        return false
      params[r[1 .. ^2]] = pathParts[i]
    elif r != pathParts[i]:
      return false
  result = true

proc addRoute(meth: HttpMethod, path: string, handler: Handler) =
  routes.add Route(meth: meth, parts: splitPath(path), tpl: path, handler: handler)

proc get*(path: string, handler: Handler) = addRoute(HttpGet, path, handler)

proc post*(path: string, handler: Handler) = addRoute(HttpPost, path, handler)

proc put*(path: string, handler: Handler) = addRoute(HttpPut, path, handler)

proc delete*(path: string, handler: Handler) = addRoute(HttpDelete, path, handler)

proc patch*(path: string, handler: Handler) = addRoute(HttpPatch, path, handler)

var beforeHandlers: seq[BeforeHandler]

proc before*(handler: BeforeHandler) =
  ## Daftarkan filter yang berjalan sebelum routing.
  beforeHandlers.add handler

proc allBefore(): seq[BeforeHandler] {.gcsafe.} =
  {.cast(gcsafe).}:
    result = beforeHandlers

# ---------------------------------------------------------------------------
# Header & body helper
# ---------------------------------------------------------------------------

proc jsonHeaders*(): HttpHeaders =
  ## Parity RESTEasy: respons resource JSON memakai charset UTF-8 (34 dari 54
  ## berkas golden). Error 4xx memakai `application/json` polos — lihat
  ## `ctx.error`.
  newHttpHeaders({"Content-Type": "application/json;charset=UTF-8"})

proc cookieValue*(ctx: Ctx, name: string): string =
  ## Nilai cookie dari header `Cookie`; "" bila tidak ada.
  ##
  ## `HttpHeaders.[]` MELEMPAR `KeyError` saat header tidak ada (bukan
  ## mengembalikan ""), jadi header dicek lewat `table.hasKey` lebih dulu.
  ## Ini ditemukan lewat uji irisan auth: permintaan tanpa cookie mematikan
  ## seluruh proses, bukan cuma satu request.
  let headers = ctx.req.headers.table
  if not headers.hasKey("cookie") or headers["cookie"].len == 0:
    return ""
  for part in headers["cookie"][0].split(';'):
    let kv = part.strip()
    let eq = kv.find('=')
    if eq <= 0:
      continue
    if kv[0 ..< eq].strip() == name:
      return kv[eq + 1 .. ^1].strip()

proc body*(ctx: Ctx): string =
  ctx.req.body

# ---------------------------------------------------------------------------
# Identitas permintaan
# ---------------------------------------------------------------------------

var nomorPermintaan: uint64 = 0

proc idPermintaanSah*(nilai: string): bool =
  ## ID dari klien/proxy dipakai hanya kalau bentuknya aman masuk log dan
  ## header: alfanumerik serta `-`, `_`, `.`, 1..64 karakter. Isinya tetap bisa
  ## dipalsukan klien, jadi yang tidak lolos dibuang lalu dibuat sendiri.
  if nilai.len == 0 or nilai.len > 64:
    return false
  for c in nilai:
    if c notin {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '-', '_', '.'}:
      return false
  true

proc idPermintaanBaru*(): string {.gcsafe.} =
  ## Ticks monotonic + nomor urut: unik per proses tanpa RNG, termasuk saat dua
  ## permintaan tiba pada waktu yang sama.
  {.cast(gcsafe).}:
    inc nomorPermintaan
    result = toHex(getMonoTime().ticks, 16) & "-" & toHex(nomorPermintaan, 4)

# ---------------------------------------------------------------------------
# Menulis respons
# ---------------------------------------------------------------------------

proc alasan(code: HttpCode): string =
  ## Reason phrase untuk kode yang dipakai fond (manusia yang meng-curl tetap
  ## melihat "200 OK"; harness membandingkan kode, bukan frasa ini).
  case int(code)
  of 200: "OK"
  of 201: "Created"
  of 204: "No Content"
  of 400: "Bad Request"
  of 401: "Unauthorized"
  of 404: "Not Found"
  of 405: "Method Not Allowed"
  of 409: "Conflict"
  of 408: "Request Timeout"
  of 411: "Length Required"
  of 413: "Content Too Large"
  of 429: "Too Many Requests"
  of 500: "Internal Server Error"
  of 503: "Service Unavailable"
  else: ""

proc respond*(req: Request, code: HttpCode, content: string,
    headers: HttpHeaders = nil) {.async, gcsafe.} =
  ## Tulis respons utuh (tanpa chunked), lalu koneksi ditutup oleh pemanggil
  ## (`layaniKoneksi`), jadi tidak ada keep-alive — sederhana dan cukup: klien
  ## fond (browser & harness) tidak pernah bergantung pada reuse koneksi.
  ##
  ## Di sinilah SATU baris access log ditulis (satu `respond` = satu
  ## permintaan). Dicatat sebelum menulis soket: durasinya waktu pemrosesan
  ## handler, bukan waktu flush ke klien. SSE tidak pernah lewat sini, jadi
  ## stream panjang tidak menghasilkan baris.
  if req.reqId.len > 0:
    let tpl = if req.rute.len > 0: req.rute else: "-"
    # Tiga desimal: hampir semua respons selesai di bawah 1 ms, dan `ms=0`
    # membuat request cepat tidak bisa dibedakan dari yang lambat.
    let ms = formatFloat((getMonoTime() - req.mulai).inMicroseconds.float /
      1000.0, ffDecimal, 3)
    log.info("req=" & req.reqId & " method=" & $req.reqMethod & " route=" &
      tpl & " status=" & $int(code) & " ms=" & ms)
    # AC-2.1: the same request id, route template, status and duration go to
    # the ops platform. `submit` only appends to an in-memory queue, so the
    # response is never slowed or failed by telemetry (AC-2.2).
    discard submit(OpsEventRow(kind: "http.request",
      severity: (if int(code) >= 500: "error" else: "info"),
      ts: eventTsNow(), requestId: req.reqId, route: tpl, status: int(code),
      hasStatus: true, durationMs: ms))
  if req.client.isNil or req.client.isClosed:
    return
  var kepala = "HTTP/1.1 " & $int(code) & " " & alasan(code) & "\r\n"
  var adaPanjang = false
  var adaNosniff = false
  var adaFrame = false
  var adaReferrer = false
  var adaReqId = false
  var adaCache = false
  if headers != nil:
    for kunci, nilaiList in headers.table:
      for nilai in nilaiList:
        let kLower = kunci.toLowerAscii()
        if kLower == "content-length":
          adaPanjang = true
        if kLower == "connection":
          continue
        if kLower == "x-content-type-options":
          adaNosniff = true
        if kLower == "x-frame-options":
          adaFrame = true
        if kLower == "referrer-policy":
          adaReferrer = true
        if kLower == "x-request-id":
          adaReqId = true
        if kLower == "cache-control":
          adaCache = true
        kepala.add kunci & ": " & nilai & "\r\n"
  if not adaNosniff:
    kepala.add "X-Content-Type-Options: nosniff\r\n"
  if not adaFrame:
    kepala.add "X-Frame-Options: DENY\r\n"
  if not adaReferrer:
    kepala.add "Referrer-Policy: strict-origin-when-cross-origin\r\n"
  if not adaCache:
    # API ini hanya menyajikan data panel yang sudah login. Tanpa header ini,
    # browser boleh menyimpan respons GET dan menampilkannya lagi setelah
    # logout, dan cache bersama di jalur (proxy) boleh menyimpan data klien.
    # Handler yang memang ingin boleh di-cache mengeset header sendiri.
    kepala.add "Cache-Control: no-store\r\n"
  if not adaReqId and req.reqId.len > 0:
    kepala.add "X-Request-Id: " & req.reqId & "\r\n"
  # RFC 7230 §3.3.2: respons tanpa badan (204/304/1xx) tidak boleh membawa
  # `Content-Length`. Klien ketat dan sebagian proxy menolaknya.
  let tanpaBadan = int(code) == 204 or int(code) == 304 or int(code) < 200
  if not adaPanjang and not tanpaBadan:
    kepala.add "Content-Length: " & $content.len & "\r\n"
  kepala.add "Connection: close\r\n\r\n"
  if req.headOnly:
    # HEAD: kepala saja, tanpa badan. `Content-Length` sengaja tetap dikirim
    # (ukuran yang AKAN diterima GET), seperti JAX-RS/RFC 7231 §4.3.2.
    await req.client.send(kepala)
    return
  await req.client.send(kepala & content)

proc json*(ctx: Ctx, code: HttpCode, body: JsonNode) {.async, gcsafe.} =
  await ctx.req.respond(code, $body, jsonHeaders())

proc error*(ctx: Ctx, code: HttpCode, message: string) {.async, gcsafe.} =
  ## Satu jalur error, meniru `ApiExceptionMapper` versi Java.
  ##
  ## Content-type-nya `application/json` POLOS (tanpa charset), bukan
  ## `jsonHeaders()`: dari 54 berkas golden, SEMUA error 4xx resource
  ## (404 `clients_get_missing`, 404 `invoices_get_missing`, 400
  ## `invoices_patch_status_invalid`, ...) memakai bentuk polos itu — mapper
  ## Java memanggil `.type("application/json")` eksplisit. Hanya respons resource
  ## normal (200/201/409) yang ber-charset.
  await ctx.req.respond(code, $(%*{"error": message}),
    newHttpHeaders({"Content-Type": "application/json"}))

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------

proc allRoutes(): seq[Route] {.gcsafe.} =
  ## Tabel rute untuk dipakai dari callback server (yang wajib `gcsafe`).
  ##
  ## `cast(gcsafe)` di sini adalah klaim eksplisit, bukan sihir: tabel hanya
  ## ditulis saat registrasi rute (sebelum server jalan) dan hanya dibaca
  ## setelahnya, di proses single-thread.
  {.cast(gcsafe).}:
    result = routes

proc daftarAllow(meth: seq[string]): string =
  ## Daftar metode untuk header `Allow`, tiap metode sekali (bisa berulang bila
  ## rute terdaftar lebih dari sekali). JAX-RS menambahkan `HEAD` begitu ada
  ## `GET` (HEAD dilayani handler GET), jadi klien tahu HEAD tersedia.
  var unik: seq[string]
  for m in meth:
    if m notin unik:
      unik.add m
  if "GET" in unik and "HEAD" notin unik:
    unik.add "HEAD"
  unik.join(", ")

proc dispatch(req: Request) {.async, gcsafe.} =
  let pathParts = splitPath(req.url.path)
  for filter in allBefore():
    if not (await filter(Ctx(req: req, params: initTable[string, string]()))):
      return
  var
    allowed: seq[string]
    ruteGet = none(Route)
    ruteHead = none(Route)
  for route in allRoutes():
    var params = initTable[string, string]()
    if matchRoute(route.parts, pathParts, params):
      if route.meth == req.reqMethod:
        var salinan = req
        salinan.rute = route.tpl
        await route.handler(Ctx(req: salinan, params: params))
        return
      allowed.add $route.meth
      if route.meth == HttpGet:
        ruteGet = some(route)
      elif route.meth == HttpHead:
        ruteHead = some(route)

  # HEAD tanpa rute HEAD sendiri: jalankan handler GET-nya (JAX-RS §3.3.5) dan
  # buang badannya di `respond`.
  if req.reqMethod == HttpHead and ruteHead.isNone and ruteGet.isSome:
    var params = initTable[string, string]()
    discard matchRoute(ruteGet.get.parts, pathParts, params)
    # `dispatch` menerima `req` sebagai nilai, jadi tandanya dipasang di salinan
    # yang ikut ke `Ctx` (handler membalas lewat `ctx.req`).
    var salinan = req
    salinan.headOnly = true
    salinan.rute = ruteGet.get.tpl
    await ruteGet.get.handler(Ctx(req: salinan, params: params))
    return

  # OPTIONS: JAX-RS membangkitkan respons dari metadata rute → 200 + `Allow`.
  if req.reqMethod == HttpOptions and (allowed.len > 0 or ruteHead.isSome):
    var headers = newHttpHeaders()
    headers["Allow"] = daftarAllow(allowed)
    await req.respond(Http200, "", headers)
    return

  if allowed.len > 0:
    var headers = newHttpHeaders()
    headers["Allow"] = daftarAllow(allowed)
    await req.respond(Http405, "", headers)
  else:
    # Body kosong tanpa content-type, seperti RESTEasy.
    # (dikonfirmasi terhadap respons Java asli lewat harness golden N06)
    await req.respond(Http404, "", newHttpHeaders())

proc klienPutus(e: ref CatchableError): bool =
  ## Kegagalan kirim karena klien menutup koneksi (EPIPE/ECONNRESET). Itu bukan
  ## kerusakan server: dulu jalur ini mencatat ERROR "permintaan gagal" dan
  ## mencoba `respond(500)` ke soket yang sudah mati, sehingga log penuh galat
  ## yang tidak bisa dibedakan dari crash handler sungguhan.
  if e == nil:
    return false
  let teks = ($e.name & " " & e.msg).toLowerAscii
  "broken pipe" in teks or "connection reset" in teks or
    "connection closed" in teks or "epipe" in teks or "econnreset" in teks

proc handleRequest*(req: Request) {.async, gcsafe.} =
  ## Pembungkus tahan-crash: exception yang lolos dari filter/handler TIDAK boleh
  ## mematikan proses. Versi Java menjawab 500 untuk exception tak terduga dan
  ## tetap hidup; sebelum ini satu KeyError di handler mematikan seluruh proses
  ## (terbukti pada uji irisan auth).
  ##
  ## Di sini juga identitas dan jam mulai permintaan dipasang: `dispatch`
  ## menyalin `req` (termasuk ke `Ctx`), jadi semua jalur respons — handler,
  ## filter, 404/405/OPTIONS, 500 — membawa ID dan waktu yang sama.
  var salinan = req
  salinan.mulai = getMonoTime()
  if salinan.reqId.len == 0:
    salinan.reqId = idPermintaanBaru()
  try:
    await dispatch(salinan)
  except CatchableError as e:
    if e.klienPutus:
      # Klien menutup koneksi lebih dulu: tidak ada yang bisa dijawab, dan ini
      # bukan error handler. Satu baris warn, tanpa percobaan 500.
      log.warn("koneksi ditutup klien saat membalas: " & e.msg)
      return
    try:
      log.error("permintaan gagal: " & $e.name & ": " & e.msg)
      await salinan.respond(Http500, "", newHttpHeaders())
    except CatchableError:
      discard
  except Defect as e:
    # `except CatchableError` TIDAK menangkap Defect (`IndexDefect`,
    # `RangeDefect`, `NilAccessDefect`). Di proses PID-1 tanpa supervisor tiap
    # container, satu defect dari input pengguna berarti API mati sampai
    # restart — jadi defect di sini juga dijawab 500 dan dicatat, bukan
    # dilepas. Test t02 membuktikan proses tetap melayani permintaan berikutnya.
    try:
      log.error("permintaan gagal (defect): " & $e.name & ": " & e.msg)
      await salinan.respond(Http500, "", newHttpHeaders())
    except CatchableError:
      discard

# ---------------------------------------------------------------------------
# Membaca permintaan dari soket
# ---------------------------------------------------------------------------

proc keMetode(token: string): Option[HttpMethod] =
  case token
  of "GET": some(HttpGet)
  of "POST": some(HttpPost)
  of "PUT": some(HttpPut)
  of "DELETE": some(HttpDelete)
  of "PATCH": some(HttpPatch)
  of "OPTIONS": some(HttpOptions)
  of "HEAD": some(HttpHead)
  else: none(HttpMethod)

proc kirimKode(client: AsyncSocket, code: HttpCode) {.async.} =
  ## Balasan minimal untuk permintaan yang tidak bisa diproses sama sekali.
  ## Jalur ini tidak lewat `respond`, jadi tidak menghasilkan access log;
  ## penolakannya dicatat di sini supaya 400/408/411/413 tidak hilang.
  log.warn("permintaan ditolak sebelum dispatch: " & $int(code))
  await client.send("HTTP/1.1 " & $int(code) & " " & alasan(code) & "\r\n" &
    "Content-Length: 0\r\nConnection: close\r\n\r\n")

proc batasWaktu[T](fut: Future[T], ms: int): Future[T] {.async.} =
  ## `withTimeout` hanya melaporkan selesai/tidak, bukan nilainya (pola yang sama
  ## dipakai `monitor/httpx.nim` dan `server/probe.nim`). Dipakai untuk membaca
  ## request: satu batas TOTAL, bukan per potongan, supaya klien yang meneteskan
  ## byte tidak memperpanjang batas tanpa henti.
  if not (await withTimeout(fut, ms)):
    raise newException(TimeoutError, "baca request melewati " & $ms & " ms")
  fut.read()

proc ingin100Continue(tbl: TableRef[string, seq[string]]): bool =
  ## `Expect: 100-continue` (RFC 7231 §5.1.1). Nama header tak peka huruf
  ## besar/kecil (`HttpHeaders` menormalkannya ke huruf kecil); nilainya
  ## dicocokkan longgar supaya `100-Continue`/spasi/parameter ikut terbaca.
  if not tbl.hasKey("expect"):
    return false
  for nilai in tbl["expect"]:
    if "100-continue" in nilai.strip().toLowerAscii():
      return true
  false

proc layaniKoneksi*(client: AsyncSocket) {.async, gcsafe.} =
  ## Satu koneksi = satu request, lalu ditutup. Pengecualian: SSE — handler-nya
  ## menahan koneksi (dan menulis langsung ke soket) sampai klien putus.
  ##
  ## Kepala request dibaca mentah sampai `CRLFCRLF`, **tidak** memakai
  ## `recvLine`: perilakunya terhadap baris kosong tidak dapat diandalkan
  ## (terbukti di sini — baris kosong terakhir kembali sebagai `"\r\n\n"`, dan
  ## loop berbasis recvLine jadi menunggu baris yang tidak pernah datang).
  ## Byte yang terlanjur terbaca setelah kepala dipakai sebagai awal badan.
  var remoteIp = ""
  try:
    if not client.isNil:
      let (peer, _) = client.getPeerAddr()
      remoteIp = peer
  except CatchableError:
    remoteIp = ""
  var req = Request(client: client, headers: newHttpHeaders(), remoteAddress: remoteIp)
  let mulai = getMonoTime() # batas TOTAL dihitung dari satu titik waktu
  var dicadangkan = 0  # byte badan yang dipinjam koneksi ini dari jatah global
  try:
    var buf = ""
    var akhirKepala = -1
    while akhirKepala < 0:
      if buf.len > maxHeaderBytes:
        await kirimKode(client, Http400)
        return
      let sisaMs = bacaRequestMs - (getMonoTime() - mulai).inMilliseconds
      if sisaMs <= 0:
        await kirimKode(client, Http408)
        return
      let potongan = await batasWaktu(client.recv(4096), int(sisaMs))
      if potongan.len == 0:
        return
      buf.add potongan
      akhirKepala = buf.find("\r\n\r\n")

    let barisKepala = buf[0 ..< akhirKepala].split("\r\n")
    var badan = buf[akhirKepala + 4 .. ^1]

    # `"".split("\r\n")` selalu menghasilkan minimal satu elemen, jadi tidak ada
    # kasus "tanpa baris permintaan" yang perlu dijaga; baris tak masuk akal
    # ditolak oleh pemeriksaan di bawah.
    let bagian = barisKepala[0].split(' ')
    if bagian.len < 2:
      await kirimKode(client, Http400)
      return
    let metode = keMetode(bagian[0])
    if metode.isNone:
      await kirimKode(client, Http400)
      return
    req.reqMethod = metode.get
    req.url = parseUri(bagian[1])

    for i in 1 ..< barisKepala.len:
      let baris = barisKepala[i]
      let titikDua = baris.find(':')
      if titikDua > 0:
        # `add` (bukan `[]=`) supaya header berulang tidak saling menimpa;
        # `HttpHeaders` menyimpan kunci dalam huruf kecil.
        req.headers.add(baris[0 ..< titikDua].strip(),
          baris[titikDua + 1 .. ^1].strip())

    let tbl = req.headers.table
    # Bersihkan header internal keamanan agar tidak dapat dipalsukan klien luar
    if tbl.hasKey("x-user-role"):
      tbl.del("x-user-role")
    if tbl.hasKey("x-user-name"):
      tbl.del("x-user-name")
    # ID permintaan dari proxy/klien dipakai bila bentuknya aman; kalau tidak,
    # `handleRequest` membuat sendiri. Nilai ini masuk log, jadi tidak boleh
    # dibiarkan apa adanya.
    if tbl.hasKey("x-request-id") and tbl["x-request-id"].len > 0:
      let kandidatId = tbl["x-request-id"][0]
      if idPermintaanSah(kandidatId):
        req.reqId = kandidatId
    if tbl.hasKey("transfer-encoding"):
      # Klien fond (browser, curl, harness) memakai Content-Length. Java menerima
      # chunked; di sini belum didukung dan itu DILAPORKAN (411), bukan dianggap
      # badan kosong diam-diam.
      await kirimKode(client, Http411)
      return
    if tbl.hasKey("content-length"):
      # Beberapa `Content-Length` dengan nilai BERBEDA wajib ditolak
      # (RFC 7230 §3.3.2) — itu vektor request smuggling lewat front-proxy yang
      # meneruskan keduanya. Nilai yang identik masih boleh lewat.
      let nilaiPanjang = tbl["content-length"]
      for i in 1 ..< nilaiPanjang.len:
        if nilaiPanjang[i].strip() != nilaiPanjang[0].strip():
          await kirimKode(client, Http400)
          return
      var panjang = 0
      try:
        panjang = parseInt(nilaiPanjang[0].strip())
      except ValueError:
        await kirimKode(client, Http400)
        return
      if panjang < 0:
        await kirimKode(client, Http400)
        return
      # Rute publik `auth` tidak butuh badan besar; batas 8 MiB di sana hanya
      # memberi penyerang tanpa sesi satu alokasi besar sebelum auth berjalan.
      let jalur = req.url.path.strip(chars = {'/'})
      let batasBadan =
        if jalur == "api/auth/login" or jalur == "api/auth/bootstrap":
          maxBodyBytesAuth
        else:
          maxBodyBytes
      if panjang > batasBadan:
        await kirimKode(client, Http413)
        return
      # Jatah total semua koneksi: dicadangkan di sini, dikembalikan di `finally`
      # `layaniKoneksi`. Tidak ada `await` antara cek dan penambahan, jadi
      # event loop kooperatif tidak bisa menyelipkan koneksi lain.
      var terlaluBanyak = false
      {.cast(gcsafe).}:
        if bodyBytesInFlight + panjang > maxBodyBytesInFlight:
          terlaluBanyak = true
        else:
          bodyBytesInFlight += panjang
          dicadangkan = panjang
      if terlaluBanyak:
        await kirimKode(client, Http503)
        return
      if badan.len > panjang:
        badan.setLen(panjang)
      # RFC 7231 §5.1.1: klien (curl, dsb.) yang mengirim `Expect: 100-continue`
      # menunggu balasan ini ~1 detik sebelum mengirim badan. Undertow/Quarkus
      # (Java) menjawabnya otomatis, jadi ini paritas perilaku — tanpa ini
      # porting terasa lebih lambat dari Java. Hanya dikirim bila memang ADA
      # badan (Content-Length > 0); respons final tetap satu-satunya respons yang
      # bermakna. Batas waktu baca dan cap koneksi di atas tidak berubah.
      if panjang > 0 and ingin100Continue(tbl):
        await client.send("HTTP/1.1 100 Continue\r\n\r\n")
      req.body = badan
      var sisa = panjang - badan.len
      while sisa > 0:
        let sisaMs = bacaRequestMs - (getMonoTime() - mulai).inMilliseconds
        if sisaMs <= 0:
          await kirimKode(client, Http408)
          return
        let potongan = await batasWaktu(client.recv(min(sisa, 65536)),
          int(sisaMs))
        if potongan.len == 0:
          break
        req.body.add potongan
        sisa -= potongan.len
      if sisa != 0:
        await kirimKode(client, Http400)
        return

    await handleRequest(req)
  except TimeoutError:
    # Klien diam atau meneteskan byte. Ini bukan kerusakan server: jawab 408
    # (bukan 500) lalu tutup lewat `finally`.
    try:
      await kirimKode(client, Http408)
    except CatchableError:
      discard
  except CatchableError as e:
    if e.klienPutus:
      log.warn("koneksi ditutup klien saat membaca: " & e.msg)
    else:
      log.error("koneksi gagal: " & $e.name & ": " & e.msg)
      try:
        await kirimKode(client, Http500)
      except CatchableError:
        discard
  finally:
    {.cast(gcsafe).}:
      dec koneksiAktif
      if dicadangkan > 0:
        dec bodyBytesInFlight, dicadangkan
    if not client.isClosed:
      client.close()

proc start*(port: int, address = "0.0.0.0"): Future[void] {.async.} =
  ## Satu penerima + satu tugas per koneksi. `await accept` mengembalikan kendali
  ## ke dispatcher secara alami (tidak ada busy loop) dan hanya ada satu
  ## `accept()` berjalan, jadi tidak ada balapan menerima koneksi.
  ## `buffered = false` WAJIB. Bawaan `newAsyncSocket()` adalah `buffered = true`
  ## (dan soket hasil `accept` mewarisinya), dan pada soket buffered respons kita
  ## mengendap di buffer ruang-pengguna lalu hilang saat `close()` — gejalanya
  ## klien menerima 0 byte lalu timeout, tanpa error di sisi server. Terbukti
  ## lewat uji A/B: `buffered=true` -> timeout, `buffered=false` -> 200.
  let socket = newAsyncSocket(buffered = false)
  socket.setSockOpt(OptReuseAddr, true)
  socket.bindAddr(Port(port), address)
  socket.listen()
  echo "fond-api (nim) listening on ", address, ":", port
  while true:
    var client: AsyncSocket
    try:
      client = await socket.accept()
    except CatchableError as e:
      # Tanpa jeda, `accept` yang gagal terus-menerus (mis. EMFILE karena fd
      # habis) menjadi busy loop yang membakar CPU dan menenggelamkan log
      # (audit A-18).
      log.error("accept gagal: " & $e.name & ": " & e.msg)
      await sleepAsync(100)
      continue
    var terlaluBanyak = false
    {.cast(gcsafe).}:
      if koneksiAktif >= maxKoneksiAktif:
        terlaluBanyak = true
      else:
        inc koneksiAktif
    if terlaluBanyak:
      log.error("koneksi ditolak: sudah " & $maxKoneksiAktif & " aktif")
      try:
        await kirimKode(client, Http503)
      except CatchableError:
        discard
      if not client.isClosed:
        client.close()
      continue
    asyncCheck layaniKoneksi(client)
