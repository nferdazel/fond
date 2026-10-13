## Endpoint heartbeat push — porting `HeartbeatResource.java`.
##
## Berada di bawah `/api` tetapi di-whitelist `AuthFilter` (dipanggil skrip
## server tanpa sesi) dan dilindungi token acak per monitor. Token tak dikenal →
## 404 `application/json` polos lewat `ctx.error`.

import std/[asyncdispatch, httpcore, tables]

import ../db
import ../http
import ../monitor/service

proc registerRoutes*(db: Db) =
  post("/api/monitor-heartbeat/{token}", proc (ctx: Ctx) {.async, gcsafe.} =
    try:
      heartbeat(db, ctx.params["token"])
      await ctx.req.respond(Http200, """{"ok":true}""", jsonHeaders())
    except ApiError as e:
      await ctx.error(HttpCode(e.status), e.msg))
