## Endpoint autentikasi — porting `AuthResource.java`.
##
## Bentuk respons mengikuti capture golden (harness N06), termasuk tiga bentuk
## 401 yang BERBEDA dan gampang tertukar:
##   - filter (endpoint terlindungi, tanpa sesi) : `{"error":"harus login"}`,
##     content-type `application/json` polos,
##   - `/api/auth/me` tanpa sesi                   : badan kosong, tanpa
##     content-type sama sekali,
##   - `/api/auth/login` kredensial salah          : `{"error":"kredensial salah"}`,
##     content-type `application/json;charset=UTF-8`.
##
## Cookie juga di-diff literal oleh harness, jadi bentuknya dikunci di
## `auth/cookie.nim` (perhatikan `Version=1` bawaan RESTEasy).

import std/[asyncdispatch, httpcore, json, options, strutils, times]

import ../auth/[cookie, repository, service]
import ../config
import ../db
import ../http

const
  loginLimit = 20         ## percobaan login per jendela
  loginWindowSec = 60.0

var
  loginWindowStart = 0.0
  loginCount = 0

proc bolehCobaLogin(): bool =
  ## Throttle fixed-window sederhana. Dua alasan (audit A-34):
  ##   1. `login` menjalankan bcrypt SINKRON (cost 10 ≈ 50-100 ms) di dalam
  ##      handler `{.async.}`, jadi puluhan permintaan paralel bisa membekukan
  ##      seluruh event loop termasuk monitoring dan SSE;
  ##   2. `/api/auth/login` publik — tanpa batas, password bisa di-brute-force.
  ## Kuncinya GLOBAL, bukan per-IP: peer selalu Caddy di 127.0.0.1 (tidak ada
  ## penanganan X-Forwarded-For), jadi kunci per-IP hanya menyesatkan.
  {.cast(gcsafe).}:
    let now = epochTime()
    if now - loginWindowStart > loginWindowSec:
      loginWindowStart = now
      loginCount = 0
    inc loginCount
    result = loginCount <= loginLimit

proc jsonString(node: JsonNode, key: string): string =
  ## Field yang hilang / bukan string dianggap string kosong, sehingga jatuh ke
  ## validasi `@NotBlank` seperti di Java (dan bukan error 500).
  if node.kind == JObject and node.hasKey(key) and node[key].kind == JString:
    node[key].getStr
  else:
    ""

proc publicUser(user: AuthUser): JsonNode =
  ## Bentuk `Map.of("username", ..., "displayName", ..., "role", ...)`.
  result = newJObject()
  result["username"] = %user.username
  result["displayName"] = %user.displayName
  result["role"] = %user.role

proc parseBody(ctx: Ctx): Option[JsonNode] =
  if ctx.req.body.len == 0:
    return none(JsonNode)
  try:
    let node = parseJson(ctx.req.body)
    if node.kind == JObject: some(node) else: none(JsonNode)
  except CatchableError:
    none(JsonNode)

proc plainJsonHeaders(): HttpHeaders =
  ## Parity `ValidationExceptionMapper` / `abortWith`: `application/json` polos.
  newHttpHeaders({"Content-Type": "application/json"})

proc badRequest(ctx: Ctx, message: string) {.async, gcsafe.} =
  await ctx.req.respond(Http400, $(%*{"error": message}), plainJsonHeaders())

proc blankMessage(name, value: string): string =
  ## Pesan bawaan Hibernate Validator untuk `@NotBlank` (locale Inggris).
  if value.strip.len == 0: name & ": must not be blank" else: ""

proc problemsOf(pairs: openArray[(string, string)]): seq[string] =
  for (name, value) in pairs:
    let problem = blankMessage(name, value)
    if problem.len > 0:
      result.add problem

proc registerRoutes*(db: Db, cfg: Config) =
  post("/api/auth/login", proc (ctx: Ctx) {.async, gcsafe.} =
    let body = parseBody(ctx)
    if body.isNone:
      await badRequest(ctx, "data tidak valid")
      return
    let username = jsonString(body.get, "username")
    let password = jsonString(body.get, "password")
    let problems = problemsOf([("username", username), ("password", password)])
    if problems.len > 0:
      await badRequest(ctx, problems.join("; "))
      return
    if not bolehCobaLogin():
      # 429 dengan bentuk error yang sama seperti 4xx lain (`application/json`
      # polos). Ini penyimpangan SENGAJA dari Java (Java tidak membatasi sama
      # sekali) — lihat komentar `bolehCobaLogin`.
      await ctx.error(Http429, "terlalu banyak percobaan login")
      return
    let loggedIn = login(db, username, password)
    if loggedIn.isNone:
      await ctx.req.respond(Http401, $(%*{"error": "kredensial salah"}),
        jsonHeaders())
      return
    var headers = jsonHeaders()
    headers["Set-Cookie"] = sessionCookie(loggedIn.get.token,
      cookieTtlSeconds, cfg.cookieSecure)
    await ctx.req.respond(Http200, $publicUser(loggedIn.get.user), headers))

  post("/api/auth/logout", proc (ctx: Ctx) {.async, gcsafe.} =
    logout(db, ctx.cookieValue(cookieName))
    var headers = jsonHeaders()
    headers["Set-Cookie"] = clearCookie(cfg.cookieSecure)
    await ctx.req.respond(Http200, """{"ok":true}""", headers))

  get("/api/auth/me", proc (ctx: Ctx) {.async, gcsafe.} =
    let user = authenticate(db, ctx.cookieValue(cookieName))
    if user.isNone:
      # Java: `Response.status(UNAUTHORIZED).build()` — tanpa badan, tanpa
      # content-type.
      await ctx.req.respond(Http401, "", newHttpHeaders())
      return
    await ctx.req.respond(Http200, $publicUser(user.get), jsonHeaders()))

  get("/api/auth/bootstrap", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http200, $(%*{"needed": needsBootstrap(db)}),
      jsonHeaders()))

  post("/api/auth/bootstrap", proc (ctx: Ctx) {.async, gcsafe.} =
    let body = parseBody(ctx)
    if body.isNone:
      await badRequest(ctx, "data tidak valid")
      return
    let username = jsonString(body.get, "username")
    let displayName = jsonString(body.get, "displayName")
    let email = jsonString(body.get, "email")   # opsional di Java
    let password = jsonString(body.get, "password")
    let problems = problemsOf([
      ("username", username), ("displayName", displayName),
      ("password", password)])
    if problems.len > 0:
      await badRequest(ctx, problems.join("; "))
      return
    let created = bootstrapOwner(db, username, displayName, email, password)
    if created.isNone:
      await ctx.req.respond(Http409,
        $(%*{"error": "bootstrap sudah dilakukan"}), jsonHeaders())
      return
    var node = newJObject()
    node["username"] = %created.get.username
    node["role"] = %"owner"
    await ctx.req.respond(Http200, $node, jsonHeaders()))
