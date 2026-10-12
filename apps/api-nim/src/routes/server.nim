## Rute server (item N20/N21): status + stream metrik (SSE).
##
## `statusNode` pindah ke `src/server/status.nim` karena dipakai bersama rute ini
## dan streamer SSE (menghindari impor melingkar).

import std/asyncdispatch

import ../config
import ../db
import ../http
import ../server/[status, stream]

proc registerRoutes*(db: Db, cfg: Config) =
  get("/api/server/status", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.json(Http200, await statusNode(cfg)))

  ## SSE: tidak pernah "selesai" selama klien tersambung, jadi tidak pernah
  ## masuk capture golden (harness memakai curl). Diuji terpisah di t21.
  get("/api/server/stream", proc (ctx: Ctx) {.async, gcsafe.} =
    await handleStream(ctx))
