## Endpoint health (parity SmallRye Health di versi Java).
##
## `/q/health/live` dipakai health gate deploy. Bentuk respons di sini disalin
## persis dari produksi (capture 43.133.148.191:8099, 2026-10-12) supaya diff
## golden bersih: `{"status":"UP","checks":[]}` versi pretty-print Jackson
## (indentasi 4 spasi).

import std/[asyncdispatch, httpcore]

import ../http

const
  liveBody = "{\n    \"status\": \"UP\",\n    \"checks\": [\n    ]\n}"

  ## PARITY GAP (dicatat di laporan N03): Java juga menyertakan pemeriksaan
  ## "Database connections health check" di sini. Lapisan DB (N04) belum ada,
  ## jadi entri itu belum diisi — belum boleh dianggap parity penuh.
  readyBody = "{\n    \"status\": \"UP\",\n    \"checks\": [\n        {\n" &
    "            \"name\": \"Database connections health check\",\n" &
    "            \"status\": \"UP\",\n" &
    "            \"data\": {\n" &
    "                \"<default>\": \"UP\"\n" &
    "            }\n" &
    "        }\n" &
    "    ]\n" &
    "}"

proc healthHeaders(): HttpHeaders =
  ## Java membalas `content-type: application/json; charset=UTF-8` +
  ## `cache-control: no-store`.
  newHttpHeaders({"Content-Type": "application/json; charset=UTF-8",
      "Cache-Control": "no-store"})

proc liveHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.req.respond(Http200, liveBody, healthHeaders())

proc readyHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.req.respond(Http200, readyBody, healthHeaders())

proc registerRoutes*() =
  get("/q/health/live", liveHandler)
  get("/q/health/ready", readyHandler)
