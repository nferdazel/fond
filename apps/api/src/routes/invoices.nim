## Rute invoice (item N16) — porting `InvoiceResource.java`.
##
## Hanya transport; logika di `billing/invoice_service`. Bentuk respons:
## sukses → `application/json;charset=UTF-8` (`ctx.json`), error 4xx →
## `application/json` polos (`ctx.error`) — parity `ApiExceptionMapper` Java.
## DELETE → 204 tanpa badan & tanpa content-type.
##
## `GET /api/invoices/{id}/pdf` (PDF) ditambahkan di N18: lihat
## `billing/invoice_pdf`. Content-type `application/pdf`, `Content-Disposition`
## inline dengan nama `<nomor invoice>.pdf`, `lang` default "en" (pass
## `?lang=id` untuk faktur berbahasa Indonesia).

import std/[asyncdispatch, httpcore, json, options, strutils, tables, uri]

import ../billing/[errors, invoice_pdf, types]
import ../billing/invoice_service as svc
import ../config
import ../db
import ../http
import ./helpers

proc langParam(ctx: Ctx): string =
  ## `?lang=` dari query; default "en". Hanya "id" (tanpa peduli huruf
  ## besar/kecil) yang memilih bahasa Indonesia untuk faktur ke klien lokal.
  let q = ctx.req.url.query
  if q.len == 0:
    return "en"
  for part in q.split('&'):
    let eq = part.find('=')
    if eq < 0:
      continue
    if decodeUrl(part[0 ..< eq]) == "lang":
      return decodeUrl(part[eq + 1 .. ^1])
  "en"

proc registerRoutes*(db: Db, cfg: Config) =
  get("/api/invoices", proc (ctx: Ctx) {.async, gcsafe.} =
    apiTry(ctx):
      var arr = newJArray()
      for inv in svc.list(db):
        arr.add toJson(inv)
      await ctx.json(Http200, arr))

  get("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    # `{id}` non-numerik → 404 polos (JAX-RS §3.2), sama seperti modul lain;
    # id numerik yang tak ada tetap 404 berbadan lewat service.
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      await ctx.json(Http200, toJson(svc.get(db, id.get.int))))

  get("/api/invoices/{id}/pdf", proc (ctx: Ctx) {.async, gcsafe.} =
    ## PDF invoice (parity `InvoiceResource.pdf`): `application/pdf` +
    ## `Content-Disposition: inline`. Id tak ada → 404 lewat `ctx.error`
    ## (`application/json` polos, parity `ApiExceptionMapper`).
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      let inv = svc.get(db, id.get.int)
      let body = renderInvoicePdf(inv, issuerLines(cfg), langParam(ctx))
      await ctx.req.respond(Http200, body, newHttpHeaders({
        "Content-Type": "application/pdf",
        "Content-Disposition": "inline; filename=\"" & inv.number & ".pdf\""})))

  post("/api/invoices", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    apiTry(ctx):
      let inp = parseInvoiceInput(ctx.body)
      await ctx.json(Http201, toJson(svc.create(db, inp))))

  put("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      let inp = parseInvoiceInput(ctx.body)
      await ctx.json(Http200, toJson(svc.update(db, id.get.int, inp))))

  patch("/api/invoices/{id}/status", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      let status = parseStatusInput(ctx.body)
      await ctx.json(Http200,
        toJson(svc.updateStatus(db, id.get.int, status))))

  delete("/api/invoices/{id}", proc (ctx: Ctx) {.async, gcsafe.} =
    if not (await requireRole(ctx, "owner", "staff")):
      return
    let id = pathId(ctx)
    if id.isNone:
      await ctx.req.respond(Http404, "", newHttpHeaders())
      return
    apiTry(ctx):
      svc.delete(db, id.get.int)
      await ctx.req.respond(Http204, "", newHttpHeaders()))
