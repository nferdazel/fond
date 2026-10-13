## Endpoint klien (item N12) — porting `ClientResource.java`.
##
## Resource hanya transport: baca bentuk, jalankan validasi `@Valid`-nya, panggil
## service, format respons. Logika bisnis ada di `freelance/service`.
##
## Pesan 400 meniru Hibernate Validator (locale Inggris) seperti versi Java, dan
## urutannya mengikuti urutan field `ClientInput.java`. Kegagalan domain lewat
## `ctx.error` (content-type `application/json` polos) — parity `ApiExceptionMapper`.

import std/[asyncdispatch, httpcore, options, sequtils, strutils, tables]

import ../db
import ../freelance/[jsonraw, service, wire]
import ../http
import ../text
import ./helpers

const emailLocalChars = {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '.', '!', '#',
  '$', '%', '&', '\'', '*', '+', '/', '=', '?', '^', '_', '`', '{', '|', '}',
  '~', '-'}

proc validEmail(s: string): bool =
  ## Perkiraan `@Email` Hibernate (regex bawaan). Null/kosong dianggap valid,
  ## seperti validator Java-nya.
  let at = s.find('@')
  if at <= 0 or at == s.len - 1:
    return false
  if s.find('@', at + 1) >= 0:
    return false
  for c in s[0 ..< at]:
    if c notin emailLocalChars:
      return false
  for label in s[at + 1 .. ^1].split('.'):
    if label.len == 0:
      return false
    for i, c in label:
      if c notin {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '-'}:
        return false
      if c == '-' and (i == 0 or i == label.len - 1):
        return false
  true

proc toInput(o: RawObject): ClientInput =
  ClientInput(
    name: o.strValue("name").get(""),
    email: o.strValue("email"),
    phone: o.strValue("phone"),
    address: o.strValue("address"),
    taxId: o.strValue("taxId"),
    notes: o.strValue("notes"),
    defaultCurrency: o.strValue("defaultCurrency"))

proc problems(inp: ClientInput): seq[string] =
  var ps: seq[string] = @[]
  if inp.name.strip.len == 0:
    ps.add "name: must not be blank"
  # `@NotBlank` dan `@Size` bisa sama-sama gagal (nama spasi > 200);
  # Java menggabung kedua pesan dengan "; " (A-57).
  if javaLen(inp.name) > 200:
    ps.add "name: size must be between 0 and 200"
  if inp.email.isSome and inp.email.get.len > 0 and not validEmail(inp.email.get):
    ps.add "email: must be a well-formed email address"
  if inp.defaultCurrency.isSome and inp.defaultCurrency.get.len != 3:
    ps.add "defaultCurrency: size must be between 3 and 3"
  ps.deduplicate()

proc registerRoutes*(db: Db) =
  get("/api/clients", proc (ctx: Ctx) {.async, gcsafe.} =
    try:
      await send(ctx, Http200, renderClients(listClients(db)))
    except ApiError as e:
      await fail(ctx, e))

  get("/api/clients/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    try:
      await send(ctx, Http200, renderClient(getClient(db, id.get)))
    except ApiError as e:
      await fail(ctx, e))

  post("/api/clients", proc (ctx: Ctx) {.async, gcsafe.} =
    let body = parseRawBody(ctx)
    if body.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    let inp = toInput(body.get)
    let ps = problems(inp)
    if ps.len > 0:
      await ctx.error(Http400, ps.join("; "))
      return
    try:
      await send(ctx, Http201, renderClient(createClient(db, inp)))
    except ApiError as e:
      await fail(ctx, e))

  put("/api/clients/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    let body = parseRawBody(ctx)
    if body.isNone:
      await ctx.error(Http400, "data tidak valid")
      return
    let inp = toInput(body.get)
    let ps = problems(inp)
    if ps.len > 0:
      await ctx.error(Http400, ps.join("; "))
      return
    try:
      await send(ctx, Http200, renderClient(updateClient(db, id.get, inp)))
    except ApiError as e:
      await fail(ctx, e))

  delete("/api/clients/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    try:
      deleteClient(db, id.get)
      await ctx.req.respond(Http204, "", newHttpHeaders())
    except ApiError as e:
      await fail(ctx, e))
