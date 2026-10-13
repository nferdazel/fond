## Endpoint monitoring — porting `MonitorResource.java`.
##
## Resource hanya transport: baca bentuk, jalankan validasi `@Valid`, panggil
## service, format respons. Logika bisnis ada di `monitor/service`.
##
## Bentuk respons dikunci golden: `monitors_create` **201** (bukan 200),
## `set_active`/`delete` **204 tanpa badan maupun content-type**, error 4xx lewat
## `ctx.error` (`application/json` polos). Registrasi rute ada di `fond.nim`;
## `cfg` disediakan untuk ambang kegagalan yang dipakai N24 (scheduler).

import std/[asyncdispatch, httpcore, json, options, strutils, tables]

import ../config
import ../db
import ../http
import ../monitor/[service, wire]

proc send(ctx: Ctx, code: HttpCode, body: string) {.async, gcsafe.} =
  ## Respons sukses resource: JSON + charset UTF-8 (parity RESTEasy).
  await ctx.req.respond(code, body, jsonHeaders())

proc fail(ctx: Ctx, e: ref ApiError) {.async, gcsafe.} =
  await ctx.error(HttpCode(e.status), e.msg)

proc pathId(ctx: Ctx): Option[int64] =
  ## `@PathParam("id") long`. Nilai non-angka → 404 polos, meniru kegagalan
  ## konversi RESTEasy (bukan 400), sama seperti modul lain.
  try:
    some(parseBiggestInt(ctx.params["id"]).int64)
  except ValueError:
    none(int64)

proc parseObject(ctx: Ctx): Option[JsonNode] =
  if ctx.req.body.len == 0:
    return none(JsonNode)
  try:
    let node = parseJson(ctx.req.body)
    if node.kind == JObject: some(node) else: none(JsonNode)
  except CatchableError:
    none(JsonNode)

proc strField(node: JsonNode, key: string): string =
  ## Field hilang / bukan string → "" (Jackson: null), lalu jatuh ke validasi
  ## `@NotBlank` seperti di Java — bukan error 500.
  if node.hasKey(key) and node[key].kind == JString: node[key].getStr else: ""

proc toInput(node: JsonNode): MonitorInput =
  MonitorInput(
    name: strField(node, "name"),
    url: strField(node, "url"),
    kind: if node.hasKey("kind") and node["kind"].kind == JString:
        some(node["kind"].getStr)
      else: none(string),
    intervalSec: if node.hasKey("intervalSec") and node["intervalSec"].kind == JInt:
        node["intervalSec"].getInt.int
      else: 0)

proc problems(inp: MonitorInput): seq[string] =
  ## Pesan meniru Hibernate Validator (locale Inggris), urut sebagai `@NotBlank`
  ## lalu `@Size` pada `MonitorInput.java`.
  if inp.name.strip.len == 0:
    result.add "name: must not be blank"
  elif inp.name.len > 120:
    result.add "name: size must be between 0 and 120"
  if inp.url.strip.len == 0:
    result.add "url: must not be blank"

proc registerRoutes*(db: Db, cfg: Config) =
  get("/api/monitors", proc (ctx: Ctx) {.async, gcsafe.} =
    try:
      await send(ctx, Http200, renderStatuses(statuses(db)))
    except ApiError as e:
      await fail(ctx, e))

  get("/api/monitors/raw", proc (ctx: Ctx) {.async, gcsafe.} =
    try:
      await send(ctx, Http200, renderMonitors(list(db)))
    except ApiError as e:
      await fail(ctx, e))

  get("/api/monitors/incidents", proc (ctx: Ctx) {.async, gcsafe.} =
    try:
      await send(ctx, Http200, renderIncidents(incidents(db, 50)))
    except ApiError as e:
      await fail(ctx, e))

  post("/api/monitors", proc (ctx: Ctx) {.async, gcsafe.} =
    let node = parseObject(ctx)
    if node.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    let inp = toInput(node.get)
    let ps = problems(inp)
    if ps.len > 0:
      await ctx.error(Http400, ps.join("; "))
      return
    try:
      await send(ctx, Http201, renderMonitor(create(db, inp)))
    except ApiError as e:
      await fail(ctx, e))

  put("/api/monitors/{id}/active", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    let node = parseObject(ctx)
    if node.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    # `boolean` primitif di Java: field hilang → false (bukan null/ditolak).
    let active = node.get.hasKey("active") and node.get["active"].kind == JBool and
      node.get["active"].getBool
    try:
      setActive(db, id.get, active)
      await ctx.req.respond(Http204, "", newHttpHeaders())
    except ApiError as e:
      await fail(ctx, e))

  delete("/api/monitors/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    try:
      delete(db, id.get)
      await ctx.req.respond(Http204, "", newHttpHeaders())
    except ApiError as e:
      await fail(ctx, e))
