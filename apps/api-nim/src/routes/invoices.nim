## Rute invoice (item N16) — porting `InvoiceResource.java`.
##
## Hanya transport; logika di `billing/invoice_service`. Bentuk respons:
## sukses → `application/json;charset=UTF-8` (`ctx.json`), error 4xx →
## `application/json` polos (`ctx.error`) — parity `ApiExceptionMapper` Java.
## DELETE → 204 tanpa badan & tanpa content-type.
##
## Catatan cakupan: `GET /api/invoices/{id}/pdf` (PDF) SENGAJA tidak ada di sini
## — itu item N18 di luar cakupan N16.

import std/[asyncdispatch, httpcore, json, strutils, tables]

import ../billing/[errors, types]
import ../billing/invoice_service as svc
import ../config
import ../db
import ../http

proc intParam(ctx: Ctx): int =
  ## `{id}` non-numerik → 404 (padanan gagal konversi `@PathParam long` RESTEasy).
  try:
    parseInt(ctx.params["id"])
  except KeyError, ValueError:
    raiseApi(Http404, "invoice tidak ditemukan")

proc registerRoutes*(db: Db, cfg: Config) =
  get("/api/invoices", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      var arr = newJArray()
      for inv in svc.list(db):
        arr.add toJson(inv)
      await ctx.json(Http200, arr))

  get("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      await ctx.json(Http200, toJson(svc.get(db, intParam(ctx)))))

  post("/api/invoices", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let inp = parseInvoiceInput(ctx.body)
      await ctx.json(Http201, toJson(svc.create(db, inp))))

  put("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let inp = parseInvoiceInput(ctx.body)
      await ctx.json(Http200, toJson(svc.update(db, intParam(ctx), inp))))

  patch("/api/invoices/{id}/status", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      let status = parseStatusInput(ctx.body)
      await ctx.json(Http200,
        toJson(svc.updateStatus(db, intParam(ctx), status))))

  delete("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      svc.delete(db, intParam(ctx))
      await ctx.req.respond(Http204, "", newHttpHeaders()))
