## Rute pembayaran (item N17) — porting `PaymentResource.java`.
##
## Hanya transport; logika di `billing/payment_service`. Filter opsional
## `?invoiceId=` memilih daftar per invoice, selain itu seluruh pembayaran.

import std/[asyncdispatch, httpcore, json, options, strutils, tables, uri]

import ../billing/[errors, types]
import ../billing/payment_service as svc
import ../db
import ../http

proc intParam(ctx: Ctx): int =
  try:
    parseInt(ctx.params["id"])
  except KeyError, ValueError:
    raiseApi(Http404, "pembayaran tidak ditemukan")

proc queryParamInt(ctx: Ctx, name: string): Option[int] =
  let q = ctx.req.url.query
  if q.len == 0:
    return none(int)
  for part in q.split('&'):
    let eq = part.find('=')
    let k = if eq >= 0: decodeUrl(part[0 ..< eq]) else: decodeUrl(part)
    if k == name:
      let v = if eq >= 0: decodeUrl(part[eq + 1 .. ^1]) else: ""
      try:
        return some(parseInt(v))
      except ValueError:
        raiseApi(Http400, "data tidak valid")
  none(int)

proc registerRoutes*(db: Db) =
  get("/api/payments", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let invoiceId = queryParamInt(ctx, "invoiceId")
      var arr = newJArray()
      let rows = if invoiceId.isSome: svc.byInvoice(db, invoiceId.get)
                 else: svc.list(db)
      for p in rows:
        arr.add toJson(p)
      await ctx.json(Http200, arr))

  post("/api/payments", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let inp = parsePaymentInput(ctx.body)
      await ctx.json(Http201, toJson(svc.create(db, inp))))

  put("/api/payments/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let inp = parsePaymentInput(ctx.body)
      await ctx.json(Http200, toJson(svc.update(db, intParam(ctx), inp))))

  delete("/api/payments/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      svc.delete(db, intParam(ctx))
      await ctx.req.respond(Http204, "", newHttpHeaders()))
