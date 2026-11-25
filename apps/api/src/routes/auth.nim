## Endpoint autentikasi — porting `AuthResource.java`.
##
## Bentuk respons mengikuti capture golden (harness N06), termasuk tiga bentuk
## 401 yang BERBEDA dan gampang tertukar:
##   - filter (endpoint terlindungi, tanpa sesi) : `{"error":"login required"}`,
##     content-type `application/json` polos,
##   - `/api/auth/me` tanpa sesi                   : badan kosong, tanpa
##     content-type sama sekali,
##   - `/api/auth/login` kredensial salah          : `{"error":"invalid credentials"}`,
##     content-type `application/json;charset=UTF-8`.
##
## Cookie juga di-diff literal oleh harness, jadi bentuknya dikunci di
## `auth/cookie.nim` (perhatikan `Version=1` bawaan RESTEasy).

import std/[algorithm, asyncdispatch, httpcore, json, options, strutils, tables, times]

import ../auth/[cookie, repository, service]
import ../config
import ../db
import ../http

const
  loginLimit = 20         ## percobaan login per jendela
  loginWindowSec = 60.0
  minPasswordLen = 12
  maxPasswordLen = 200
  weakPasswords = ["password", "password123", "123456789012", "qwertyuiop123",
    "changeme123", "administrator123"]
    ## Ditolak HANYA saat bootstrap (satu-satunya titik pembuatan password).
    ## Login tidak divalidasi begini: pemilik lama dengan password pendek harus
    ## tetap bisa masuk dan memperbaikinya.

type
  LoginBucket = object
    count: int
    resetAt: float

var
  loginBuckets: Table[string, LoginBucket]

proc isTrustedProxy*(ip: string): bool =
  ip == "127.0.0.1" or ip == "::1" or ip == "::ffff:127.0.0.1" or ip == "localhost"

proc jumlahBucketLogin*(): int =
  ## Jumlah IP yang sedang di-throttle; dipakai test batas memori.
  {.cast(gcsafe).}:
    result = loginBuckets.len

proc extractClientIp*(ctx: Ctx): string =
  let remote = ctx.req.remoteAddress()
  let effectiveRemote = if remote.len > 0: remote else: "127.0.0.1"

  # Hanya percaya header forwarded/cloudflare jika koneksi berasal dari proxy terpercaya (127.0.0.1 / ::1)
  if isTrustedProxy(effectiveRemote):
    let tbl = ctx.req.headers.table
    if tbl.hasKey("cf-connecting-ip") and tbl["cf-connecting-ip"].len > 0:
      # Cloudflare MENIMPA header ini di edge, jadi isinya tidak bisa dipalsukan
      # klien yang lewat Cloudflare.
      let ip = tbl["cf-connecting-ip"][0].strip()
      if ip.len > 0:
        return ip
    if tbl.hasKey("x-forwarded-for") and tbl["x-forwarded-for"].len > 0:
      # Entri PALING KANAN: itu hop yang ditambahkan proxy terpercaya tepat di
      # depan kita. Entri paling kiri dikirim klien, jadi memakainya membuat
      # throttle login (dan tabel bucket-nya) bisa dipalsukan per request —
      # `X-Forwarded-For: 1.2.3.<n>` menghapus batas 20 percobaan/menit.
      let xff = tbl["x-forwarded-for"][0]
      let hop = xff.split(',')[^1].strip()
      if hop.len > 0:
        return hop

  return effectiveRemote

proc bolehCobaLogin*(ip: string): bool =
  ## Throttle fixed-window per-IP (audit 22 Okt 2026).
  ## Mencegah penyerang me-lockout seluruh user lain (DoS).
  {.cast(gcsafe).}:
    let now = epochTime()
    # Prune dijalankan setiap kali tabel tumbuh melewati batas, tidak hanya saat
    # entri kedaluwarsa: entri yang masih hidup pun bisa membanjiri tabel
    # (banyak IP), dan mempercayai satu header saja dulu membuat tabel ini bisa
    # ditumbuhkan per request.
    if loginBuckets.len > 1024:
      var toDel: seq[string] = @[]
      for k, v in loginBuckets:
        if now > v.resetAt:
          toDel.add(k)
      for k in toDel:
        loginBuckets.del(k)
      # Masih penuh berarti banjirnya nyata: buang seperempatnya, mulai dari
      # yang reset-nya paling jauh. Batas memori lebih penting daripada
      # ketepatan throttle untuk IP yang tidak akan mencoba lagi.
      if loginBuckets.len > 1024:
        var sisa: seq[tuple[resetAt: float, ip: string]]
        for k, v in loginBuckets:
          sisa.add (v.resetAt, k)
        sisa.sort(proc (a, b: tuple[resetAt: float, ip: string]): int =
          cmp(a.resetAt, b.resetAt))
        for i in 0 ..< min(sisa.len div 4, sisa.len):
          loginBuckets.del(sisa[i].ip)

    if not loginBuckets.hasKey(ip):
      loginBuckets[ip] = LoginBucket(count: 1, resetAt: now + loginWindowSec)
      return true

    var bucket = loginBuckets[ip]
    if now > bucket.resetAt:
      bucket.count = 1
      bucket.resetAt = now + loginWindowSec
      loginBuckets[ip] = bucket
      return true

    inc bucket.count
    loginBuckets[ip] = bucket
    return bucket.count <= loginLimit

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

proc passwordProblems(password: string): seq[string] =
  ## Kebijakan password bootstrap (F-07). Urutan pesan dikunci: blank dulu
  ## (parity test lama), lalu ukuran, lalu deny-list. Satu masalah dilaporkan
  ## per pemanggilan supaya pesannya tidak menumpuk.
  let blank = blankMessage("password", password)
  if blank.len > 0:
    return @[blank]
  if password.len < minPasswordLen or password.len > maxPasswordLen:
    return @["password: size must be between 12 and 200"]
  for weak in weakPasswords:
    if cmpIgnoreCase(password, weak) == 0:
      return @["password: too weak"]
  @[]

proc registerRoutes*(db: Db, cfg: Config) =
  post("/api/auth/login", proc (ctx: Ctx) {.async, gcsafe.} =
    let body = parseBody(ctx)
    if body.isNone:
      await badRequest(ctx, "invalid data")
      return
    let username = jsonString(body.get, "username")
    let password = jsonString(body.get, "password")
    let problems = problemsOf([("username", username), ("password", password)])
    if problems.len > 0:
      await badRequest(ctx, problems.join("; "))
      return
    let ip = extractClientIp(ctx)
    if not bolehCobaLogin(ip):
      # 429 dengan bentuk error yang sama seperti 4xx lain (`application/json`
      # polos). Ini penyimpangan SENGAJA dari Java (Java tidak membatasi sama
      # sekali) — lihat komentar `bolehCobaLogin`.
      await ctx.error(Http429, "too many login attempts")
      return
    let loggedIn = await loginWithTotpAsync(db, username, password,
      cfg.totpSecret, jsonString(body.get, "totp"))
    if loggedIn.result.isNone:
      # F-03: dua bentuk 401 yang dibedakan dengan sengaja. `totp required`
      # hanya muncul setelah password terbukti benar, jadi ia tidak membocorkan
      # apa pun tentang username; kode yang salah tetap "invalid credentials"
      # supaya penyerang tidak tahu apakah faktor pertama sudah lolos.
      let pesan =
        if loggedIn.denial == ldTotpRequired: "totp required"
        else: "invalid credentials"
      await ctx.req.respond(Http401, $(%*{"error": pesan}), jsonHeaders())
      return
    var headers = jsonHeaders()
    headers["Set-Cookie"] = sessionCookie(loggedIn.result.get.token,
      cookieTtlSeconds, cfg.cookieSecure)
    await ctx.req.respond(Http200, $publicUser(loggedIn.result.get.user), headers))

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
      await badRequest(ctx, "invalid data")
      return
    let username = jsonString(body.get, "username")
    let displayName = jsonString(body.get, "displayName")
    let email = jsonString(body.get, "email")   # opsional di Java
    let password = jsonString(body.get, "password")
    let problems = problemsOf([
      ("username", username), ("displayName", displayName)]) &
      passwordProblems(password)
    if problems.len > 0:
      await badRequest(ctx, problems.join("; "))
      return
    let created = await bootstrapOwnerAsync(db, username, displayName, email, password)
    if created.isNone:
      await ctx.req.respond(Http409,
        $(%*{"error": "bootstrap already completed"}), jsonHeaders())
      return
    var node = newJObject()
    node["username"] = %created.get.username
    node["role"] = %"owner"
    await ctx.req.respond(Http200, $node, jsonHeaders()))
