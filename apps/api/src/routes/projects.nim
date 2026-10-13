## Endpoint project (item N13) — porting `ProjectResource.java`.
##
## Sama seperti klien: transport saja, validasi `@Valid` di sini, bisnis di
## `freelance/service`.
##
## `price`/`hours` dibaca sebagai LEKSEM angka dari badan permintaan (lewat
## `jsonraw`) lalu dinormalisasi `money.parseMoney` — tidak pernah float (D-03).

import std/[asyncdispatch, httpcore, options, sequtils, strutils, tables, uri]

import ../db
import ../freelance/[jsonraw, service, wire]
import ../http
import ../text
import ../money

proc parseBody(ctx: Ctx): Option[RawObject] =
  if ctx.req.body.len == 0:
    return none(RawObject)
  parseRawObject(ctx.req.body)

proc send(ctx: Ctx, code: HttpCode, body: string) {.async, gcsafe.} =
  await ctx.req.respond(code, body, jsonHeaders())

proc fail(ctx: Ctx, e: ref ApiError) {.async, gcsafe.} =
  await ctx.error(HttpCode(e.status), e.msg)

proc numberText(o: RawObject, key: string): Option[string] =
  ## Leksem angka: teks mentah, atau isi bila nilainya dikutip (Jackson menerima
  ## string untuk `BigDecimal`/`Long`). `none` bila tak ada atau `null`.
  if o.isNull(key):
    return none(string)
  let raw = o.rawValue(key)
  if raw.isNone:
    return none(string)
  let v = raw.get
  if v.len > 0 and v[0] == '"':
    o.strValue(key)
  else:
    some(v)

proc moneyText(o: RawObject, key: string, ps: var seq[string]): Option[string] =
  ## Normalisasi uang lewat `money`; menambah masalah `@PositiveOrZero` bila
  ## negatif. `none` bila tak ada/null.
  let raw = numberText(o, key)
  if raw.isNone:
    return none(string)
  try:
    let m = parseMoney(raw.get)
    if m.signum < 0:
      ps.add key & ": must be greater than or equal to 0"
      return none(string)
    some(m.toPlainString())
  except MoneyError:
    ps.add "data tidak valid"
    none(string)

proc isIsoDate(s: string): bool =
  ## Bentuk `YYYY-MM-DD` yang diterima `LocalDate` Jackson.
  if s.len != 10 or s[4] != '-' or s[7] != '-':
    return false
  for i in 0 ..< 10:
    if i == 4 or i == 7:
      continue
    if s[i] notin {'0' .. '9'}:
      return false
  true

proc dateText(o: RawObject, key: string, ps: var seq[string]): Option[string] =
  let v = o.strValue(key)
  if v.isNone:
    return none(string)
  if not isIsoDate(v.get):
    ps.add "data tidak valid"
    return none(string)
  some(v.get)

proc projectInput(o: RawObject): tuple[inp: ProjectInput, problems: seq[string]] =
  var ps: seq[string] = @[]
  var clientId = 0'i64
  let cid = numberText(o, "clientId")
  if cid.isNone:
    ps.add "clientId: must not be null"
  else:
    try:
      clientId = parseBiggestInt(cid.get).int64
    except ValueError:
      ps.add "data tidak valid"
  let name = o.strValue("name").get("")
  if name.strip.len == 0:
    ps.add "name: must not be blank"
  elif javaLen(name) > 200:
    ps.add "name: size must be between 0 and 200"
  let status = o.strValue("status")
  let price = moneyText(o, "price", ps)
  let hours = moneyText(o, "hours", ps)
  let currency = o.strValue("currency")
  if currency.isSome and currency.get.len != 3:
    ps.add "currency: size must be between 3 and 3"
  let startedAt = dateText(o, "startedAt", ps)
  let endedAt = dateText(o, "endedAt", ps)
  (ProjectInput(clientId: clientId, name: name, status: status, price: price,
      hours: hours, currency: currency, startedAt: startedAt, endedAt: endedAt),
    ps.deduplicate())

proc registerRoutes*(db: Db) =
  get("/api/projects", proc (ctx: Ctx) {.async, gcsafe.} =
    # `@QueryParam("clientId") Long`: nilai tak terpetakan → 404 polos
    # (JAX-RS §3.2), bukan 400 berbadan seperti sebelumnya.
    let q = queryId(ctx, "clientId")
    if q.ada and not q.sah:
      # Parameter ADA tapi nilainya tak terpetakan → 404 polos (JAX-RS §3.2).
      # `ada = false` (tanpa filter) tetap daftar normal.
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    let filter = if q.ada: some(q.nilai) else: none(int64)
    try:
      await send(ctx, Http200, renderProjects(listProjects(db, filter)))
    except ApiError as e:
      await fail(ctx, e))

  get("/api/projects/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    try:
      await send(ctx, Http200, renderProject(getProject(db, id.get)))
    except ApiError as e:
      await fail(ctx, e))

  post("/api/projects", proc (ctx: Ctx) {.async, gcsafe.} =
    let body = parseBody(ctx)
    if body.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    let (inp, ps) = projectInput(body.get)
    if ps.len > 0:
      await ctx.error(Http400, ps.join("; "))
      return
    try:
      await send(ctx, Http201, renderProject(createProject(db, inp)))
    except ApiError as e:
      await fail(ctx, e))

  put("/api/projects/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    let body = parseBody(ctx)
    if body.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    let (inp, ps) = projectInput(body.get)
    if ps.len > 0:
      await ctx.error(Http400, ps.join("; "))
      return
    try:
      await send(ctx, Http200, renderProject(updateProject(db, id.get, inp)))
    except ApiError as e:
      await fail(ctx, e))

  delete("/api/projects/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    try:
      deleteProject(db, id.get)
      await ctx.req.respond(Http204, "", newHttpHeaders())
    except ApiError as e:
      await fail(ctx, e))
