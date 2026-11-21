## Endpoint health (parity SmallRye Health di versi Java).
##
## `/q/health/live` dipakai health gate deploy. Bentuk respons di sini disalin
## persis dari produksi (capture 43.133.148.191:8099, 2026-10-12) supaya diff
## golden bersih: `{"status":"UP","checks":[]}` versi pretty-print Jackson
## (indentasi 4 spasi).
##
## `/q/health/ready` memeriksa koneksi DB dengan `SELECT 1`, seperti Java yang
## punya "Database connections health check" dari datasource Agroal. Bentuk badan
## UP disalin dari capture prod; bentuk DOWN tidak ada di capture, jadi dibuat
## mengikuti bentuk UP dengan status DOWN — bukan klaim parity byte-per-byte.

import std/[asyncdispatch, httpcore, options]

import ../db
import ../http

const
  liveBody = "{\n    \"status\": \"UP\",\n    \"checks\": [\n    ]\n}"

  readyBody = "{\n    \"status\": \"UP\",\n    \"checks\": [\n        {\n" &
    "            \"name\": \"Database connections health check\",\n" &
    "            \"status\": \"UP\",\n" &
    "            \"data\": {\n" &
    "                \"<default>\": \"UP\"\n" &
    "            }\n" &
    "        }\n" &
    "    ]\n" &
    "}"

  readyDownBody = "{\n    \"status\": \"DOWN\",\n    \"checks\": [\n        {\n" &
    "            \"name\": \"Database connections health check\",\n" &
    "            \"status\": \"DOWN\",\n" &
    "            \"data\": {\n" &
    "                \"<default>\": \"DOWN\"\n" &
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

proc registerRoutes*(db: Db = nil) =
  ## `db` = koneksi aplikasi, diserahkan `fond.nim`. Tanpa `db` (jalur test
  ## bebas-DB seperti `t03_health`) ready menjawab **503 DOWN** — fail-closed,
  ## supaya lupa menyerahkan koneksi tidak pernah terlihat seperti "sehat".
  get("/q/health/live", liveHandler)

  get("/q/health/ready", proc (ctx: Ctx) {.async, gcsafe.} =
    # Satu `SELECT 1` bisa gagal sesaat (pool penuh, statement timeout sekali).
    # Ini endpoint yang dipantau alat uptime, jadi satu kegagalan sesaat tidak
    # boleh dilaporkan sebagai container tidak sehat: percobaan kedua, baru DOWN.
    var hidup = db != nil and db.ping()
    if not hidup and db != nil:
      hidup = db.ping()
    if hidup:
      await ctx.req.respond(Http200, readyBody, healthHeaders())
    else:
      await ctx.req.respond(Http503, readyDownBody, healthHeaders()))
