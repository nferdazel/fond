## Helper resource bersama — sebelumnya disalin identik di beberapa berkas rute
## (audit A-28: `clients.nim`, `projects.nim`, `monitors.nim`).
##
## `parseRawBody` membaca badan sebagai objek JSON datar lewat `jsonraw` (pemetaan
## tipe nilai dilakukan di sana, seperti Jackson). `send` menulis respons sukses
## resource (JSON + charset UTF-8, parity RESTEasy); `fail` memetakan `ApiError`
## domain ke `ctx.error` (badan `application/json` polos, parity
## `ApiExceptionMapper`). Keduanya menjaga bentuk respons yang dikunci golden —
## jangan dipakai untuk jalur 204/404 yang memang tanpa content-type.

import std/[asyncdispatch, httpcore, options, strutils, tables]

import ../apierror
import ../auth/[cookie, repository, service]
import ../db
import ../freelance/jsonraw
import ../http

proc currentUser*(ctx: Ctx, db: Db): Option[AuthUser] =
  let token = ctx.cookieValue(cookieName)
  if token.len == 0:
    return none(AuthUser)
  authenticate(db, token)

proc userRole*(ctx: Ctx): string =
  let tbl = ctx.req.headers.table
  if tbl.hasKey("x-user-role") and tbl["x-user-role"].len > 0:
    return tbl["x-user-role"][0]
  return ""

proc requireRoleImpl(ctx: Ctx, allowed: seq[string]): Future[bool] {.async, gcsafe.} =
  let r = userRole(ctx)
  if r.len > 0:
    for role in allowed:
      if r == role:
        return true
    await ctx.error(Http403, "access denied")
    return false
  await ctx.error(Http401, "login required")
  return false

proc requireRoleImpl(ctx: Ctx, db: Db, allowed: seq[string]): Future[bool] {.async, gcsafe.} =
  var r = userRole(ctx)
  if r.len == 0 and not db.isNil:
    let u = currentUser(ctx, db)
    if u.isSome:
      r = u.get.role
  if r.len > 0:
    for role in allowed:
      if r == role:
        return true
    await ctx.error(Http403, "access denied")
    return false
  await ctx.error(Http401, "login required")
  return false

proc requireRole*(ctx: Ctx, allowed: varargs[string]): Future[bool] =
  ## Pastikan user yang login memiliki salah satu peran yang diizinkan.
  ## Menjawab 403 Forbidden bila peran tidak memadai (misal viewer mencoba mutasi),
  ## atau 401 bila belum login.
  requireRoleImpl(ctx, @allowed)

proc requireRole*(ctx: Ctx, db: Db, allowed: varargs[string]): Future[bool] =
  ## Versi requireRole dengan fallback pengecekan database langsung jika filter
  ## belum menyetel x-user-role.
  requireRoleImpl(ctx, db, @allowed)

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
