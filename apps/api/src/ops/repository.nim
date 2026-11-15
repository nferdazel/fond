## Data access for the ops observability platform (`ops_*`, V15__ops_events.sql).
##
## SQL only: this module knows nothing about HTTP or about the JSON envelope.
## `ops/service` decides what an event is and hands over an `OpsEventRow`.

import std/options

import ../db

type
  OpsApp* = object
    id*: int64
    name*: string
    active*: bool

  OpsEventRow* = object
    kind*: string
    severity*: string
    ts*: string        ## UTC ISO-8601 (`...Z`); PostgreSQL casts it to timestamptz
    requestId*: string  ## "" -> NULL
    actor*: string      ## "" -> NULL
    route*: string      ## "" -> NULL
    status*: int
    hasStatus*: bool
    durationMs*: string ## "" -> NULL
    attrsJson*: string
    dedupeKey*: string  ## "" -> NULL (no dedupe)

proc nullIfEmpty(s: string): Arg =
  if s.len == 0: argNull() else: arg(s)

proc findAppByTokenHash*(db: Db, hash: string): Option[OpsApp] =
  ## `token_hash` is UNIQUE, so at most one row (queryOne's contract holds).
  let row = db.queryOne(
    "SELECT id, name, active FROM ops_app WHERE token_hash = ?", arg(hash))
  if row.isNone:
    return none(OpsApp)
  let r = row.get
  some(OpsApp(id: int64(r.intv("id")), name: r.str("name"),
    active: r.boolv("active")))

proc createApp*(db: Db, name, tokenHash: string): bool =
  ## False when the app already exists (caller tells the owner to rotate).
  db.exec(
    "INSERT INTO ops_app (name, token_hash) VALUES (?, ?) " &
      "ON CONFLICT (name) DO NOTHING",
    arg(name), arg(tokenHash)) == 1

proc rotateAppToken*(db: Db, name, tokenHash: string): bool =
  ## Updates the existing row in place: `name` is UNIQUE, so a second row for
  ## one app is impossible (AC-1.10). Rotation also re-enables a revoked app.
  db.exec(
    "UPDATE ops_app SET token_hash = ?, rotated_at = now(), active = true " &
      "WHERE name = ?",
    arg(tokenHash), arg(name)) == 1

proc revokeApp*(db: Db, name: string): bool =
  db.exec("UPDATE ops_app SET active = false WHERE name = ?", arg(name)) == 1

proc ensureAppByName*(db: Db, name, tokenHash: string): int64 =
  ## Id of this app's own row, creating it on first use. Slice 2's in-process
  ## writer runs before anyone has necessarily issued a token, so it needs a row
  ## without one; the random hash it gets means "no usable token yet" and
  ## `ops-token rotate` still installs a known one later. 0 when the row could
  ## not be created or read.
  discard db.exec(
    "INSERT INTO ops_app (name, token_hash) VALUES (?, ?) " &
      "ON CONFLICT (name) DO NOTHING", arg(name), arg(tokenHash))
  let row = db.queryOne("SELECT id FROM ops_app WHERE name = ?", arg(name))
  if row.isNone:
    return 0'i64
  int64(row.get.intv("id"))

proc openIncident*(db: Db, appName, ruleName, openedAt: string): bool =
  ## True when a new incident row was opened, false when one is already open
  ## for that (app, rule). One statement, so two ticks cannot both open one.
  db.exec(
    "INSERT INTO ops_incident (app_name, rule_name, opened_at, event_count) " &
      "SELECT ?, ?, ?, 1 " &
      "WHERE NOT EXISTS (SELECT 1 FROM ops_incident " &
      "WHERE app_name = ? AND rule_name = ? AND resolved_at IS NULL)",
    arg(appName), arg(ruleName), arg(openedAt), arg(appName),
    arg(ruleName)) == 1

proc resolveIncidents*(db: Db, appName, ruleName, resolvedAt: string): int =
  ## Closes every open row for that (app, rule); 0 when nothing was open.
  db.exec(
    "UPDATE ops_incident SET resolved_at = ? " &
      "WHERE app_name = ? AND rule_name = ? AND resolved_at IS NULL",
    arg(resolvedAt), arg(appName), arg(ruleName))

proc insertEvent*(db: Db, appId: int64, ev: OpsEventRow): bool =
  ## True when the row was written, false when `dedupe_key` already existed for
  ## this app (a retry, AC-1.5). The ON CONFLICT predicate must repeat the
  ## partial index predicate or PostgreSQL cannot infer the index.
  let statusArg = if ev.hasStatus: arg(ev.status) else: argNull()
  db.exec(
    "INSERT INTO ops_event (app_id, kind, severity, ts, request_id, actor, " &
      "route, status, duration_ms, attrs, dedupe_key) " &
      "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?::jsonb, ?) " &
      "ON CONFLICT (app_id, dedupe_key) WHERE dedupe_key IS NOT NULL " &
      "DO NOTHING",
    arg($appId), arg(ev.kind), arg(ev.severity), arg(ev.ts),
    nullIfEmpty(ev.requestId), nullIfEmpty(ev.actor), nullIfEmpty(ev.route),
    statusArg, nullIfEmpty(ev.durationMs), arg(ev.attrsJson),
    nullIfEmpty(ev.dedupeKey)) == 1

proc purgeOpsEvents*(db: Db, keepDays: int, batch: int = 10000,
    maxBatches: int = 10): int =
  ## Raw retention (AC-1.11), deleted in batches so one tick cannot hold the
  ## single-threaded process for long. Ordering by `ts` uses the (ts DESC) index.
  for _ in 0 ..< maxBatches:
    let n = db.exec(
      "DELETE FROM ops_event WHERE id IN (" &
        "SELECT id FROM ops_event WHERE ts < now() - make_interval(days => ?::int) " &
        "ORDER BY ts LIMIT ?)",
      arg(keepDays), arg(batch))
    result += n
    if n < batch:
      break

proc purgeOpsHourly*(db: Db, keepDays: int, batch: int = 10000,
    maxBatches: int = 10): int =
  ## Rollup retention (AC-1.11). Composite primary key, no `id`: batch by ctid.
  for _ in 0 ..< maxBatches:
    let n = db.exec(
      "DELETE FROM ops_event_hourly WHERE ctid IN (" &
        "SELECT ctid FROM ops_event_hourly " &
        "WHERE hour < now() - make_interval(days => ?::int) LIMIT ?)",
      arg(keepDays), arg(batch))
    result += n
    if n < batch:
      break

proc fillOpsHourly*(db: Db, lookbackHours: int = 48): int =
  ## Hourly rollup (AC-1.12): counts and max only. Only complete hours are
  ## filled (`ts < date_trunc('hour', now())`), and the upsert makes a repeated
  ## run harmless. 48 hours is far wider than the hourly tick, so a short
  ## outage still catches up; raw rows live 30 days, so this is lossless for
  ## any gap shorter than that.
  db.exec(
    "INSERT INTO ops_event_hourly (app_id, kind, hour, count, max_ms) " &
      "SELECT app_id, kind, date_trunc('hour', ts), count(*), max(duration_ms) " &
      "FROM ops_event " &
      "WHERE ts >= date_trunc('hour', now()) - make_interval(hours => ?::int) " &
      "AND ts < date_trunc('hour', now()) " &
      "GROUP BY app_id, kind, date_trunc('hour', ts) " &
      "ON CONFLICT (app_id, kind, hour) DO UPDATE " &
      "SET count = EXCLUDED.count, max_ms = EXCLUDED.max_ms",
    arg(lookbackHours))
