## Lapisan HTTP: router tipis di atas std/asynchttpserver.
##
## Sengaja tanpa dependensi luar (lihat NIM_PLAN.local.md D-01). Tugasnya cuma
## dua: mencocokkan rute (termasuk path param `{id}`) dan membalas JSON dengan
## bentuk yang sama seperti fond-api versi Java.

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

proc splitPath(path: string): seq[string] =
  ## "/api/clients/{id}" -> @["api", "clients", "{id}"]
  for p in path.split('/'):
    if p.len > 0:
      result.add p

proc addRoute(meth: HttpMethod, path: string, handler: Handler) =
  routes.add Route(meth: meth, parts: splitPath(path), handler: handler)

proc get*(path: string, handler: Handler) = addRoute(HttpGet, path, handler)

proc post*(path: string, handler: Handler) = addRoute(HttpPost, path, handler)

proc put*(path: string, handler: Handler) = addRoute(HttpPut, path, handler)

proc delete*(path: string, handler: Handler) = addRoute(HttpDelete, path, handler)

proc patch*(path: string, handler: Handler) = addRoute(HttpPatch, path, handler)

proc matches(routeParts: seq[string], pathParts: seq[string],
    params: var Table[string, string]): bool =
  if routeParts.len != pathParts.len:
    return false
  for i in 0 ..< routeParts.len:
    let r = routeParts[i]
    if r.len > 2 and r[0] == '{' and r[^1] == '}':
      params[r[1 .. ^2]] = pathParts[i]
    elif r != pathParts[i]:
      return false
  true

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
    if matches(route.parts, pathParts, params):
      if route.meth == req.reqMethod:
        await route.handler(Ctx(req: req, params: params))
        return
      allowed.add $route.meth
  if allowed.len > 0:
    await req.respond(Http405, "{}", jsonHeaders())
  else:
    await req.respond(Http404, "{}", jsonHeaders())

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
