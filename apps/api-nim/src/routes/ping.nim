## Rute yang tidak butuh login (parity dengan daftar publik di AuthFilter).

import std/[asyncdispatch, json]

import ../http

proc pingHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  ## Bentuk respons HARUS sama dengan PingResource.java.
  await ctx.json(Http200, %*{"service": "fond-api", "status": "ok"})

proc registerRoutes*() =
  get("/api/ping", pingHandler)
