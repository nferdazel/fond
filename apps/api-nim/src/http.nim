## Lapisan HTTP: router tipis di atas std/asynchttpserver.
##
## Sengaja tanpa dependensi luar (lihat NIM_PLAN.local.md D-01). Tugasnya cuma
## mencocokkan rute (termasuk path param `{id}`) dan membalas JSON dengan bentuk
## yang sama seperti fond-api versi Java.

import std/[asynchttpserver, asyncdispatch, json, strutils, tables, uri]

export asynchttpserver

type
  Ctx* = object
    req*: Request
    params*: Table[string, string]

  Handler* = proc (ctx: Ctx): Future[void] {.closure, gcsafe.}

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

proc jsonHeaders(): HttpHeaders =
  newHttpHeaders({"Content-Type": "application/json"})

proc json*(ctx: Ctx, code: HttpCode, body: JsonNode) {.async, gcsafe.} =
  await ctx.req.respond(code, $body, jsonHeaders())

proc error*(ctx: Ctx, code: HttpCode, message: string) {.async, gcsafe.} =
  ## Satu jalur error, sama seperti ApiExceptionMapper di versi Java.
  await ctx.json(code, %*{"error": message})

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

proc handleRequest*(req: Request) {.async, gcsafe.} =
  let pathParts = splitPath(req.url.path)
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
