## Rute pembayaran (item N17) — porting `PaymentResource.java`.
##
## Hanya transport; logika di `billing/payment_service`. Filter opsional
## `?invoiceId=` memilih daftar per invoice, selain itu seluruh pembayaran.

import std/[asyncdispatch, httpcore, json, options, strutils, tables, uri]

import ../billing/[errors, types]
import ../billing/payment_service as svc
import ../db
import ../http
import ./helpers

proc registerRoutes*(db: Db) =
  get("/api/payments", proc (ctx: Ctx) {.async, gcsafe.} =
    # `@QueryParam("invoiceId") Long`: nilai tak terpetakan → 404 polos
    # (JAX-RS §3.2), bukan 400 berbadan seperti sebelumnya.
    let q = queryId(ctx, "invoiceId")
    if q.ada and not q.sah:
      # Parameter ADA tapi nilainya tak terpetakan → 404 polos (JAX-RS §3.2);
      # tanpa parameter tetap daftar seluruh pembayaran.
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      var arr = newJArray()
      let rows = if q.ada: svc.byInvoice(db, q.nilai.int) else: svc.list(db)
      for p in rows:
        arr.add toJson(p)
      await ctx.json(Http200, arr))

  post("/api/payments", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    apiTry(ctx):
      let inp = parsePaymentInput(ctx.body)
      await ctx.json(Http201, toJson(svc.create(db, inp))))

  put("/api/payments/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      let inp = parsePaymentInput(ctx.body)
      await ctx.json(Http200, toJson(svc.update(db, id.get.int, inp))))

  delete("/api/payments/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      svc.delete(db, id.get.int)
      await ctx.req.respond(Http204, "", newHttpHeaders()))
