## Ingest endpoint for the ops platform: `POST /api/ops/events`.
##
## Transport only: bearer token -> app row, body/rate limits, response shape.
## What an event may contain is decided in `ops/service`.
##
## Session auth does not apply here (the auth filter lists this path as public):
## the caller is another app on the box, authenticated by its own token.

import std/[asyncdispatch, httpcore, json, math, options, strutils, tables,
  times]

import ../auth/tokens
import ../config
import ../db
import ../http
import ../ops/[repository, service]

type
  RateBucket = object
    count: int
    resetAt: float

const
  rateWindowSec = 60.0
  bodyLimitDefault = 131072
  rateLimitDefault = 120
    ## Matches the config default: 120 calls x 200 events = 24k rows/min, the
    ## ceiling Galih asked for after a 600 default allowed 120k rows/min.
  unauthLimitPerMin = 60
    ## Failed bearer checks per peer address per minute. Separate from the
    ## per-app budget on purpose: this one is for someone guessing tokens.

var
  rateBuckets: Table[int64, RateBucket]
  unauthBuckets: Table[string, RateBucket]

  ingestSalt* = ""
    ## The salt the handler actually uses. `registerRoutes` seeds it from
    ## `cfg.opsIpSalt`; a test replaces it to exercise the fail-closed path,
    ## since an empty salt is exactly the state being detected and the server
    ## cannot be restarted inside one process.

proc bearerToken(ctx: Ctx): string =
  let tbl = ctx.req.headers.table
  if not tbl.hasKey("authorization") or tbl["authorization"].len == 0:
    return ""
  let raw = tbl["authorization"][0].strip()
  if not raw.toLowerAscii.startsWith("bearer "):
    return ""
  raw[7 .. ^1].strip()

proc rateCheck(appId: int64, limit: int, nowTs: float): int =
  ## 0 = allowed; otherwise the `Retry-After` value in seconds (1..60).
  ## Fixed window per app, in memory like the login throttle: a restart
  ## forgives the window, which is fine for a per-minute call budget.
  {.cast(gcsafe).}:
    var bucket = rateBuckets.getOrDefault(appId)
    if bucket.resetAt == 0.0 or nowTs > bucket.resetAt:
      rateBuckets[appId] = RateBucket(count: 1, resetAt: nowTs + rateWindowSec)
      return 0
    inc bucket.count
    rateBuckets[appId] = bucket
    if bucket.count <= limit:
      return 0
    let sisa = bucket.resetAt - nowTs
    result = int(ceil(sisa))
    if result < 1: result = 1
    if result > 60: result = 60

proc unauthCheck(peer: string, limit: int, nowTs: float): int =
  ## 0 = allowed; otherwise `Retry-After` seconds. Counts only failed bearer
  ## checks (missing or unknown token), keyed by peer address, in memory: a
  ## caller trying tokens gets 60 tries a minute instead of unlimited ones.
  {.cast(gcsafe).}:
    var bucket = unauthBuckets.getOrDefault(peer)
    if bucket.resetAt == 0.0 or nowTs > bucket.resetAt:
      unauthBuckets[peer] = RateBucket(count: 1, resetAt: nowTs + rateWindowSec)
      return 0
    inc bucket.count
    unauthBuckets[peer] = bucket
    if bucket.count <= limit:
      return 0
    let sisa = bucket.resetAt - nowTs
    result = int(ceil(sisa))
    if result < 1: result = 1
    if result > 60: result = 60

proc unauthForgive(peer: string) =
  ## A token that resolves proves the peer is not guessing, so its debt goes.
  {.cast(gcsafe).}:
    unauthBuckets.del(peer)

proc ingestSaltNow(): string =
  ## Read through a proc so the async handler stays `gcsafe` without a cast.
  {.cast(gcsafe).}:
    result = ingestSalt

proc tooManyCalls(ctx: Ctx, retry: int) {.async, gcsafe.} =
  var headers = newHttpHeaders({"Content-Type": "application/json"})
  headers["Retry-After"] = $retry
  await ctx.req.respond(Http429, """{"error":"too_many_calls"}""", headers)

proc appMismatch(node: JsonNode, appName: string): bool =
  ## The app comes from the token; an app named in the body is a mistake worth
  ## refusing loudly (AC-1.3), never a way to write for someone else.
  node.kind == JObject and node.hasKey("app") and node["app"].kind == JString and
    node["app"].getStr != appName

proc registerRoutes*(db: Db, cfg: Config) =
  ingestSalt = cfg.opsIpSalt
  let maxBody =
    if cfg.opsMaxBodyBytes > 0: cfg.opsMaxBodyBytes else: bodyLimitDefault
  let rateLimit =
    if cfg.opsRateLimitPerMin > 0: cfg.opsRateLimitPerMin else: rateLimitDefault

  # 413 before the handler runs (AC-1.6). Registered before the auth filter
  # (fond.nim calls this earlier), so a huge body never reaches either.
  before(proc (ctx: Ctx): Future[bool] {.async, gcsafe.} =
    var path = ctx.req.url.path
    while path.startsWith("/"):
      path = path[1 .. ^1]
    if path == "api/ops/events" and ctx.req.body.len > maxBody:
      await ctx.error(Http413, "body_too_large")
      return false
    true)

  post("/api/ops/events", proc (ctx: Ctx) {.async, gcsafe.} =
    let token = bearerToken(ctx)
    var appOpt: Option[OpsApp] = none(OpsApp)
    if token.len > 0:
      appOpt = findAppByTokenHash(db, tokenHash(token))
    if appOpt.isNone or not appOpt.get.active:
      let peer = ctx.req.remoteAddress
      let retry = unauthCheck(peer, unauthLimitPerMin, epochTime())
      if retry > 0:
        await tooManyCalls(ctx, retry)
        return
      await ctx.error(Http401, "unauthorized")
      return
    let app = appOpt.get
    unauthForgive(ctx.req.remoteAddress)

    # Fail-closed salt (Galih P1-1): an empty salt makes `ip_hash` a 256-guess
    # lookup table, so ingest answers 503 and writes nothing. The ERROR line is
    # bounded per app per window because this gate runs before the call budget
    # (Galih residual 3); `ops/service` applies the same bound on its own path.
    if not saltUsable(ingestSaltNow()):
      logDisabledOnce(app.id, epochTime())
      await ctx.error(Http503, "ingest_disabled")
      return

    let retry = rateCheck(app.id, rateLimit, epochTime())
    if retry > 0:
      await tooManyCalls(ctx, retry)
      return

    var node: JsonNode
    try:
      node = parseJson(ctx.req.body)
    except CatchableError:
      await ctx.error(Http400, "data tidak valid")
      return
    if node.kind != JObject or appMismatch(node, app.name):
      if node.kind != JObject:
        await ctx.error(Http400, "data tidak valid")
      else:
        await ctx.error(Http403, "app_mismatch")
      return
    if not node.hasKey("events") or node["events"].kind != JArray:
      await ctx.error(Http400, "data tidak valid")
      return

    let events = node["events"]
    for ev in events:
      if appMismatch(ev, app.name):
        await ctx.error(Http403, "app_mismatch")
        return
    if events.len > maxEventsPerBatch:
      await ctx.error(Http400, "too_many_events")
      return

    let res = ingest(db, app.id, events, now(), ingestSaltNow())

    var body = newJObject()
    body["accepted"] = %res.accepted
    body["duplicates"] = %res.duplicates
    body["rejected"] = %res.rejected
    var errs = newJArray()
    for e in res.errors:
      errs.add(%*{"index": e.index, "reason": e.reason})
    body["errors"] = errs
    await ctx.req.respond(Http200, $body, jsonHeaders()))
