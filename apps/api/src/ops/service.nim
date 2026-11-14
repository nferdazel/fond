## Envelope validation and ingest for the ops platform (spec slice 1).
##
## This module owns every rule about what an event may contain, so the route
## stays transport: token -> app, size/rate limits, response shape.
##
## Privacy boundary (AC-1.8, AC-1.9): nothing here keeps a body, a query
## string, a cookie or a raw IP. `route` is cut at `?`/`#`, and `attrs.ip` is
## replaced by a salted hash of the /24 network, scoped to one WIB day.

import std/[json, options, strutils, tables, times]

import ../auth/tokens
import ../db
import ../log
import repository

const
  maxEventsPerBatch* = 200
  maxAttrsBytes* = 1024
  maxAttrsKeys* = 16
    ## Beyond this the rest of `attrs` is dropped, not rejected: a rule that
    ## reads one key must not go blind because a collector sent nineteen.
  maxAttrStringLen* = 128
  maxRouteLen* = 200
  maxRequestIdLen* = 64
  maxActorLen* = 64
  maxDedupeKeyLen* = 128
  maxFutureSkewSec* = 300
  eventRetentionDays* = 30
  hourlyRetentionDays* = 180
  minIpSaltLen* = 16
    ## Below this an `ip_hash` is a 256-guess lookup table per /24 per day, so
    ## ingest refuses to run at all (Galih P1-1) instead of storing it.

  knownKinds* = [
    "http.request", "auth.login", "auth.register", "auth.fail", "auth.lockout",
    "deploy.start", "deploy.ok", "deploy.fail", "probe.up", "probe.down",
    "probe.miss", "sec.suspicious", "app.error", "log.line", "collector.miss"]

  knownSeverities = ["info", "warn", "error", "critical"]

  # Allowlist, not a blocklist (Galih P1-2). A blocklist of seven risky words
  # let `passwd`, `api_key`, `remote_ip` and any nested object through verbatim;
  # here nothing is stored unless it is named below and holds a scalar.
  allowedAttrKeys = ["ip", "app", "ref", "commit", "exit_code", "latency_ms",
    "cause", "count", "monitor", "name", "reason", "unit"]

type
  Reject* = object
    index*: int
    reason*: string

  IngestResult* = object
    accepted*: int
    duplicates*: int
    rejected*: int
    errors*: seq[Reject]

  AttrResult = object
    json*: string
    reason*: string  ## "" when the attrs are usable

proc textOk*(s: string): bool =
  ## False for a NUL or a malformed UTF-8 sequence. `jsonb` refuses a stored
  ## string containing U+0000 ("unsupported Unicode escape sequence") and an
  ## invalid byte makes the INSERT fail, which used to be a 500 for the whole
  ## batch. Callers turn it into one event's reject instead (Galih M1).
  var i = 0
  while i < s.len:
    let b = uint8(s[i])
    if b == 0'u8:
      return false
    if b < 0x80'u8:
      inc i
      continue
    var need: int
    var cp, minimum: uint32
    if (b and 0xE0'u8) == 0xC0'u8:
      need = 1
      cp = uint32(b and 0x1F'u8)
      minimum = 0x80'u32
    elif (b and 0xF0'u8) == 0xE0'u8:
      need = 2
      cp = uint32(b and 0x0F'u8)
      minimum = 0x800'u32
    elif (b and 0xF8'u8) == 0xF0'u8:
      need = 3
      cp = uint32(b and 0x07'u8)
      minimum = 0x10000'u32
    else:
      return false
    if i + need >= s.len:
      return false
    for k in 1 .. need:
      let c = uint8(s[i + k])
      if (c and 0xC0'u8) != 0x80'u8:
        return false
      cp = (cp shl 6) or uint32(c and 0x3F'u8)
    if cp < minimum or cp > 0x10FFFF'u32:
      return false
    if cp >= 0xD800'u32 and cp <= 0xDFFF'u32:
      return false
    i += need + 1
  true

proc truncateUtf8*(s: string, maxBytes: int): string =
  ## Cut at a codepoint boundary: the result is at most `maxBytes` and never
  ## ends in half of a multi-byte sequence, so our own cap cannot produce the
  ## invalid UTF-8 that item 1 is about.
  if s.len <= maxBytes:
    return s
  var i = maxBytes
  while i > 0 and (uint8(s[i]) and 0xC0'u8) == 0x80'u8:
    dec i
  s[0 ..< i]

proc strField(ev: JsonNode, key: string): string =
  ## Missing, null or non-string -> "" (the field is simply absent).
  if ev.kind == JObject and ev.hasKey(key) and ev[key].kind == JString:
    ev[key].getStr
  else:
    ""

proc intField(ev: JsonNode, key: string): Option[int] =
  if ev.kind == JObject and ev.hasKey(key) and ev[key].kind == JInt:
    some(ev[key].getInt)
  else:
    none(int)

proc parseEventTs(raw: string): Option[DateTime] =
  ## Envelope timestamps are UTC with an optional fraction:
  ## `2026-11-14T13:05:00.123Z` or `2026-11-14T13:05:00Z`.
  for fmt in ["yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"]:
    try:
      return some(parse(raw, fmt, utc()))
    except TimeParseError:
      discard
  none(DateTime)

proc formatTs(t: DateTime): string =
  t.utc.format("yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'")

proc wibDay(t: DateTime): string =
  ## WIB is a fixed +07:00 (no DST), so no tz database lookup is needed.
  (t.utc + initDuration(hours = 7)).format("yyyy-MM-dd")

proc ipNetwork(ip: string): string =
  ## `/24` for IPv4 (`203.0.113.44` -> `203.0.113.0/24`). IPv6 is left whole:
  ## shortening it needs prefix arithmetic this slice does not need.
  let parts = ip.split('.')
  if parts.len == 4:
    return parts[0] & "." & parts[1] & "." & parts[2] & ".0/24"
  ip

proc hashIp*(salt, ip, day: string): string =
  ## Stable inside one WIB day, different the next day, and two addresses in
  ## the same /24 collide (AC-1.9). Salt comes from config, never from a repo
  ## default, so rotating it changes every hash at once.
  tokenHash(salt & "|" & day & "|" & ipNetwork(ip))[0 ..< 16]

proc saltUsable*(salt: string): bool =
  ## Fail-closed salt check (Galih P1-1). `strip` on purpose: an env line
  ## `FOND_OPS_IP_SALT=   ` looks "set" to a shell and is worth nothing here.
  salt.strip.len >= minIpSaltLen

const
  saltEnvName = "FOND_OPS_IP_SALT"
  disabledLogWindowSec = 60.0

var
  disabledSince: Table[int64, float]
  disabledLines* = 0
    ## How many "ingest disabled" lines have been emitted. Tests assert the
    ## bound from here instead of counting lines in captured stdout.

proc logDisabledOnce*(appId: int64, nowTs: float) =
  ## One line per rate window per app (Galih residual 3). The salt gate sits
  ## before the per-app call budget, so without this a valid token could spam
  ## the ERROR line while the 429 semantics for the normal path stay untouched.
  ## Called from the route gate and from `ingest` itself, so slice 2's direct
  ## writer gets the same bound.
  {.cast(gcsafe).}:
    if nowTs < disabledSince.getOrDefault(appId, 0.0):
      return
    disabledSince[appId] = nowTs + disabledLogWindowSec
    inc disabledLines
    log.error("ops: ingest disabled, " & saltEnvName & " unset or shorter than " &
      $minIpSaltLen & " chars")

proc cleanAttrs(attrs: JsonNode, salt, day: string): AttrResult =
  ## Returns the scrubbed JSON, or a reason when it cannot be stored.
  ##
  ## Allowlist + scalars only (Galih P1-2): unknown keys, nested objects and
  ## arrays are dropped instead of copied, so `passwd`, `api_key` or a whole
  ## request body cannot ride in through `attrs`. Keys are stored lowercased,
  ## string values are cut at 128 bytes on a codepoint boundary, and a value
  ## carrying NUL or invalid UTF-8 rejects its own event (Galih M1) instead of
  ## failing the INSERT for the whole batch.
  var node = newJObject()
  if attrs.kind == JObject:
    for key, value in attrs:
      let k = key.toLowerAscii
      if k == "ip":
        if value.kind == JString and value.getStr.len > 0 and
            node.len < maxAttrsKeys:
          node["ip_hash"] = %hashIp(salt, value.getStr, day)
        continue
      if k notin allowedAttrKeys:
        continue
      if node.len >= maxAttrsKeys:
        continue
      case value.kind
      of JString:
        let s = value.getStr
        if not textOk(s):
          return AttrResult(reason: "invalid_text")
        node[k] = %truncateUtf8(s, maxAttrStringLen)
      of JInt, JFloat, JBool:
        node[k] = value
      else:
        discard  # JArray, JObject, JNull
  let text = $node
  if text.len > maxAttrsBytes:
    return AttrResult(reason: "attrs_too_large")
  AttrResult(json: text)

proc normalizeRoute(raw: string): string =
  ## Anything from the first `?` or `#` on is dropped: query strings carry
  ## heartbeat tokens and `?token=` values we must never store.
  var s = raw
  let q = s.find('?')
  if q >= 0:
    s = s[0 ..< q]
  let h = s.find('#')
  if h >= 0:
    s = s[0 ..< h]
  s

proc buildRow(ev: JsonNode, salt: string, nowTs: DateTime): tuple[row: OpsEventRow,
    reason: string] =
  ## `reason` is "" when the event is acceptable. Check order is fixed so a
  ## batch test can name one reason per event.
  let kind = strField(ev, "kind")
  if kind notin knownKinds:
    return (OpsEventRow(), "unknown_kind")

  let severity = strField(ev, "severity")
  if severity notin knownSeverities:
    return (OpsEventRow(), "invalid_severity")

  let tsOpt = parseEventTs(strField(ev, "ts"))
  if tsOpt.isNone:
    return (OpsEventRow(), "invalid_ts")
  let ts = tsOpt.get
  if ts > nowTs + initDuration(seconds = maxFutureSkewSec):
    return (OpsEventRow(), "ts_future")
  if ts < nowTs - initDuration(days = eventRetentionDays):
    return (OpsEventRow(), "ts_too_old")

  let route = normalizeRoute(strField(ev, "route"))
  if not textOk(route):
    return (OpsEventRow(), "invalid_text")
  if route.len > maxRouteLen:
    return (OpsEventRow(), "route_too_long")

  # Field caps (Galih condition): a 9.6 KB dedupe_key was a 500 for the whole
  # batch. Over-length is one event's reject, the siblings still land.
  let requestId = strField(ev, "request_id")
  if not textOk(requestId):
    return (OpsEventRow(), "invalid_text")
  if requestId.len > maxRequestIdLen:
    return (OpsEventRow(), "field_too_long")
  let actor = strField(ev, "actor")
  if not textOk(actor):
    return (OpsEventRow(), "invalid_text")
  if actor.len > maxActorLen:
    return (OpsEventRow(), "field_too_long")
  let dedupeKey = strField(ev, "dedupe_key")
  if not textOk(dedupeKey):
    return (OpsEventRow(), "invalid_text")
  if dedupeKey.len > maxDedupeKeyLen:
    return (OpsEventRow(), "field_too_long")

  var attrs = newJObject()
  if ev.hasKey("attrs"):
    attrs = ev["attrs"]
  # Measured on the raw form: a 200 KB bucket of junk under an unknown key is
  # still a rejected event, not a silently emptied one.
  if attrs.kind == JObject and ($attrs).len > maxAttrsBytes:
    return (OpsEventRow(), "attrs_too_large")
  let scrubbed = cleanAttrs(attrs, salt, wibDay(ts))
  if scrubbed.reason.len > 0:
    return (OpsEventRow(), scrubbed.reason)

  var row = OpsEventRow(kind: kind, severity: severity, ts: formatTs(ts),
    requestId: requestId, actor: actor,
    route: route, attrsJson: scrubbed.json, dedupeKey: dedupeKey)
  let status = intField(ev, "status")
  if status.isSome:
    row.status = status.get
    row.hasStatus = true
  if ev.hasKey("duration_ms"):
    case ev["duration_ms"].kind
    of JFloat: row.durationMs = $ev["duration_ms"].getFloat
    of JInt: row.durationMs = $ev["duration_ms"].getInt
    else: discard
  (row, "")

proc ingest*(db: Db, appId: int64, events: JsonNode, nowTs: DateTime,
    salt: string): IngestResult =
  ## Validates and writes one batch in a single short transaction. Per-event
  ## rejects are counted, never thrown: valid siblings are still accepted
  ## (AC-1.7). No `await` in here — `withTx` requires it.
  ##
  ## The salt is checked here and not only in the route (Galih residual 2):
  ## slice 2's direct writer calls this proc, and a short salt must produce
  ## zero writes and no hash rather than a weak one. The line is bounded per
  ## app per window by `logDisabledOnce`.
  if not saltUsable(salt):
    logDisabledOnce(appId, epochTime())
    return IngestResult()
  db.withTx:
    for i in 0 ..< events.len:
      let ev = events[i]
      if ev.kind != JObject:
        inc result.rejected
        result.errors.add Reject(index: i, reason: "invalid_event")
        continue
      let built = buildRow(ev, salt, nowTs)
      if built.reason.len > 0:
        inc result.rejected
        result.errors.add Reject(index: i, reason: built.reason)
        continue
      if insertEvent(db, appId, built.row):
        inc result.accepted
      else:
        inc result.duplicates
