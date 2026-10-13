## Rute ringkasan dashboard (item N19): `GET /api/summary`.
##
## Transport saja: ambil dari service, format lewat `wire`. Dilindungi AuthFilter
## (semua `/api/*` butuh sesi), jadi 401-nya datang dari filter — sama seperti
## modul lain.

import std/asyncdispatch

import ../db
import ../http
import ../summary/[service, wire]

proc registerRoutes*(db: Db) =
  get("/api/summary", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.json(Http200, summaryNode(loadSummary(db))))
