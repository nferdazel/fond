## Helper resource bersama — sebelumnya disalin identik di beberapa berkas rute
## (audit A-28: `clients.nim`, `projects.nim`, `monitors.nim`).
##
## `parseRawBody` membaca badan sebagai objek JSON datar lewat `jsonraw` (pemetaan
## tipe nilai dilakukan di sana, seperti Jackson). `send` menulis respons sukses
## resource (JSON + charset UTF-8, parity RESTEasy); `fail` memetakan `ApiError`
## domain ke `ctx.error` (badan `application/json` polos, parity
## `ApiExceptionMapper`). Keduanya menjaga bentuk respons yang dikunci golden —
## jangan dipakai untuk jalur 204/404 yang memang tanpa content-type.

import std/[asyncdispatch, httpcore, options]

import ../apierror
import ../freelance/jsonraw
import ../http

proc parseRawBody*(ctx: Ctx): Option[RawObject] =
  ## `none` bila badan kosong atau bukan objek JSON — pemanggil yang menjawab 400,
  ## sama seperti resource yang tidak pernah masuk ke `@Valid`.
  if ctx.req.body.len == 0:
    return none(RawObject)
  parseRawObject(ctx.req.body)

proc send*(ctx: Ctx, code: HttpCode, body: string) {.async, gcsafe.} =
  ## Respons sukses resource: JSON + charset UTF-8 (parity RESTEasy).
  await ctx.req.respond(code, body, jsonHeaders())

proc fail*(ctx: Ctx, e: ref ApiError) {.async, gcsafe.} =
  ## `ApiError` domain -> respons error seragam (parity `ApiExceptionMapper`).
  await ctx.error(e.status, e.msg)
