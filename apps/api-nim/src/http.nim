## Lapisan HTTP: router tipis di atas asynchttpserver (versi vendored, lihat
## vendor/asynchttpserver.PROVENANCE.md — POST tanpa Content-Length harus
## diterima seperti versi Java).
##
## Sengaja tanpa dependensi luar (lihat NIM_PLAN.local.md D-01). Tugasnya cuma
## mencocokkan rute (termasuk path param `{id}`) dan membalas JSON dengan bentuk
## yang sama seperti fond-api versi Java.

import std/[asyncdispatch, json, strutils, tables, uri]

import ../vendor/asynchttpserver
import log

export asynchttpserver

type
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
    handler: Handler

var routes: seq[Route]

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
  routes.add Route(meth: meth, parts: splitPath(path), handler: handler)

proc get*(path: string, handler: Handler) = addRoute(HttpGet, path, handler)

proc post*(path: string, handler: Handler) = addRoute(HttpPost, path, handler)

proc put*(path: string, handler: Handler) = addRoute(HttpPut, path, handler)

proc delete*(path: string, handler: Handler) = addRoute(HttpDelete, path, handler)

proc patch*(path: string, handler: Handler) = addRoute(HttpPatch, path, handler)

proc jsonHeaders*(): HttpHeaders =
  ## Parity RESTEasy: respons resource JSON memakai charset UTF-8 (34 dari 54
  ## berkas golden). Filter auth sengaja memakai "application/json" polos —
  ## itu diurus pemanggilnya, bukan di sini.
  newHttpHeaders({"Content-Type": "application/json;charset=UTF-8"})

var beforeHandlers: seq[BeforeHandler]

proc before*(handler: BeforeHandler) =
  ## Daftarkan filter yang berjalan sebelum routing.
  beforeHandlers.add handler

proc allBefore(): seq[BeforeHandler] {.gcsafe.} =
  {.cast(gcsafe).}:
    result = beforeHandlers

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

proc body*(ctx: Ctx): string =
  ctx.req.body

proc jsonBody*(ctx: Ctx): JsonNode =
  if ctx.req.body.len == 0:
    return newJNull()
  parseJson(ctx.req.body)

proc allRoutes(): seq[Route] {.gcsafe.} =
  ## Tabel rute untuk dipakai dari callback server (yang wajib `gcsafe`).
  ##
  ## `cast(gcsafe)` di sini adalah klaim eksplisit, bukan sihir: tabel hanya
  ## ditulis saat registrasi rute (sebelum server jalan) dan hanya dibaca
  ## setelahnya, di proses single-thread.
  {.cast(gcsafe).}:
    result = routes

proc dispatch(req: Request) {.async, gcsafe.} =
  let pathParts = splitPath(req.url.path)
  for filter in allBefore():
    if not (await filter(Ctx(req: req, params: initTable[string, string]()))):
      return
  var allowed: seq[string]
  for route in allRoutes():
    var params = initTable[string, string]()
    if matchRoute(route.parts, pathParts, params):
      if route.meth == req.reqMethod:
        await route.handler(Ctx(req: req, params: params))
        return
      allowed.add $route.meth
  if allowed.len > 0:
    var headers = newHttpHeaders()
    headers["Allow"] = allowed.join(", ")
    await req.respond(Http405, "", headers)
  else:
    # Body kosong tanpa content-type, seperti RESTEasy.
    # (dikonfirmasi terhadap respons Java asli lewat harness golden N06)
    await req.respond(Http404, "", newHttpHeaders())

proc handleRequest*(req: Request) {.async, gcsafe.} =
  ## Pembungkus tahan-crash: exception yang lolos dari filter/handler TIDAK boleh
  ## mematikan proses. Versi Java menjawab 500 untuk exception tak terduga dan
  ## tetap hidup; sebelum ini satu KeyError di handler mematikan seluruh proses
  ## (terbukti pada uji irisan auth).
  try:
    await dispatch(req)
  except CatchableError as e:
    try:
      log.error("permintaan gagal: " & $e.name & ": " & e.msg)
      await req.respond(Http500, "", newHttpHeaders())
    except CatchableError:
      discard

proc start*(port: int, address = "0.0.0.0"): Future[void] {.async.} =
  ## Jalankan server: bind + listen dulu (supaya log startup tidak bohong),
  ## baru masuk loop accept.
  let server = newAsyncHttpServer()
  server.listen(Port(port), address)
  echo "fond-api (nim) listening on ", address, ":", port
  while true:
    if server.shouldAcceptRequest():
      await server.acceptRequest(handleRequest)
    else:
      await sleepAsync(100)
