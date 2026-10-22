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
import ../text
import ../monitor/[service, wire]
import ./helpers

proc parseObject(ctx: Ctx): Option[JsonNode] =
  if ctx.req.body.len == 0:
    return none(JsonNode)
  try:
    let node = parseJson(ctx.req.body)
    if node.kind == JObject: some(node) else: none(JsonNode)
  except CatchableError:
    none(JsonNode)

proc optStrField(node: JsonNode, key: string): Option[string] =
  ## Jackson memetakan skalar lain ke `String` juga — `{"name":123}` → "123",
  ## `true` → "true"; hanya `null`, objek, dan array yang dianggap absen
  ## (`none`). Sebelumnya skalar non-string jatuh ke "" dan berakhir "must not be
  ## blank", padahal Java menerima "123".
  if not node.hasKey(key):
    return none(string)
  let f = node[key]
  case f.kind
  of JString: some(f.getStr)
  of JInt: some($f.getInt)
  of JFloat: some($f.getFloat)
  of JBool: some(if f.getBool: "true" else: "false")
  else: none(string)

proc strField(node: JsonNode, key: string): string =
  ## Field hilang / `null` / bukan skalar → "", lalu jatuh ke validasi `@NotBlank`
  ## seperti di Java — bukan error 500.
  optStrField(node, key).get("")

proc cekInt32(v: int): int =
  ## `int` di Java = 32 bit: nilai di luar itu gagal dideserialisasi (400), bukan
  ## tersimpan sebagai nilai lain atau berakhir 500 di kolom INTEGER.
  if v > int(high(int32)) or v < int(low(int32)):
    raise apiError(400, "data tidak valid")
  v

proc intCoerce(node: JsonNode, key: string): int =
  ## Jackson memetakan angka MAUPUN string angka ke `int intervalSec` ("300" →
  ## 300). Field hilang/null → 0, lalu service memakai 60 seperti
  ## `MonitorService.create`. Nilai yang tak bisa dipetakan → 400, bukan
  ## diam-diam 0 (dulu `"300"` berubah jadi interval 60 tanpa kabar).
  if not node.hasKey(key) or node[key].kind == JNull:
    return 0
  let f = node[key]
  case f.kind
  of JInt: cekInt32(f.getInt)
  of JString:
    try: cekInt32(parseInt(f.getStr.strip()))
    except ValueError: raise apiError(400, "data tidak valid")
  else: raise apiError(400, "data tidak valid")

proc boolCoerce(node: JsonNode, key: string): bool =
  ## `boolean` primitif di Java (`ActiveInput`): hilang/null → false. Jackson juga
  ## meng-coerce string "true"/"false" dan angka 0/1; nilai lain → 400. Sebelumnya
  ## `{"active":"true"}` justru MEMATIKAN monitor (bukan string JString → false).
  if not node.hasKey(key) or node[key].kind == JNull:
    return false
  let f = node[key]
  case f.kind
  of JBool: f.getBool
  of JString:
    case f.getStr.strip().toLowerAscii
    of "true": true
    of "false": false
    else: raise apiError(400, "data tidak valid")
  of JInt: f.getInt != 0
  else: raise apiError(400, "data tidak valid")

proc toInput(node: JsonNode): MonitorInput =
  MonitorInput(
    name: strField(node, "name"),
    url: strField(node, "url"),
    kind: optStrField(node, "kind"),
    intervalSec: intCoerce(node, "intervalSec"))

proc problems(inp: MonitorInput): seq[string] =
  ## Pesan meniru Hibernate Validator (locale Inggris), urut sebagai `@NotBlank`
  ## lalu `@Size` pada `MonitorInput.java`. Dua `if` terpisah, bukan `elif`: nama
  ## yang seluruhnya spasi DAN lebih dari 120 karakter melanggar KEDUANYA, dan
  ## Java menggabung kedua pesan itu dengan "; " (A-57).
  if inp.name.strip.len == 0:
    result.add "name: must not be blank"
  if javaLen(inp.name) > 120:
    result.add "name: size must be between 0 and 120"
  if inp.url.strip.len == 0:
    result.add "url: must not be blank"

proc registerRoutes*(db: Db, cfg: Config) =
  get("/api/monitors", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      await send(ctx, Http200, renderStatuses(statuses(db))))

  get("/api/monitors/raw", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      await send(ctx, Http200, renderMonitors(list(db))))

  get("/api/monitors/incidents", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      await send(ctx, Http200, renderIncidents(incidents(db, 50))))

  post("/api/monitors", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let node = parseObject(ctx)
    if node.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    apiTry(ctx):
      # Di dalam `apiTry`: `toInput` melempar 400 bila tipe nilainya tak bisa
      # dipetakan Jackson (bukan hanya validasi field).
      let inp = toInput(node.get)
      let ps = problems(inp)
      if ps.len > 0:
        await ctx.error(Http400, ps.join("; "))
        return
      await send(ctx, Http201, renderMonitor(create(db, inp))))

  put("/api/monitors/{id}/active", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    let node = parseObject(ctx)
    if node.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    # `boolean` primitif di Java: field hilang → false (bukan null/ditolak).
    apiTry(ctx):
      let active = boolCoerce(node.get, "active")
      setActive(db, id.get, active)
      await ctx.req.respond(Http204, "", newHttpHeaders()))

  delete("/api/monitors/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      delete(db, id.get)
      await ctx.req.respond(Http204, "", newHttpHeaders()))
