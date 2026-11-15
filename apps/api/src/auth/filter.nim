## Filter keamanan API — porting `AuthFilter.java`.
##
## Semua `/api/*` butuh sesi sah, kecuali:
## - rute publik (`api/auth/login|logout|me|bootstrap`, `api/ping`),
## - `api/ops/events` (ingest dari app lain, pakai bearer token sendiri),
## - `api/monitor-heartbeat/*` (dipanggil skrip server, dilindungi token sendiri),
## - `OPTIONS` (preflight).
##
## Balasan gagal: 401 `{"error":"login required"}` dengan content-type
## `application/json` polos (tanpa charset) — persis seperti `abortWith` versi
## Java, dan berbeda dari respons resource yang memakai `...;charset=UTF-8`.

import std/[asyncdispatch, httpcore, options, strutils]

import ../db
import ../http
import cookie
import service

const publicPaths = [
  "api/auth/login",
  "api/auth/logout",
  "api/auth/me",
  "api/auth/bootstrap",
  "api/ping",
  "api/ops/events"
]

proc makeAuthFilter*(db: Db): BeforeHandler =
  result = proc (ctx: Ctx): Future[bool] {.async, gcsafe.} =
    var path = ctx.req.url.path
    while path.startsWith("/"):
      path = path[1 .. ^1]
    if not path.startsWith("api/"):
      return true
    if path.startsWith("api/monitor-heartbeat/"):
      return true
    if ctx.req.reqMethod == HttpOptions:
      return true
    for public in publicPaths:
      if path == public:
        return true
    let userOpt = authenticate(db, ctx.cookieValue(cookieName))
    if userOpt.isNone:
      await ctx.req.respond(Http401, """{"error":"login required"}""",
        newHttpHeaders({"Content-Type": "application/json"}))
      return false
    ctx.req.headers["x-user-role"] = userOpt.get.role
    ctx.req.headers["x-user-name"] = userOpt.get.username
    return true

proc registerAuthFilter*(db: Db) =
  ## Dipanggil sekali saat start; urutannya bebas karena hanya ada satu filter.
  before(makeAuthFilter(db))
