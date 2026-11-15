## Test N28: retensi dan rollup per jam platform ops (AC-1.11, AC-1.12).
##
## No HTTP here: both are DB-side jobs, called the way the scheduler calls them.
##
## Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/t28_ops_retention.nim`
## DB: `fond_ops28`.

import std/[options, strutils, times, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/ops/[repository, service]
import ./helpers

let db = openDb(testCfg("fond_ops28"))

resetSchema(db)
doAssert db.createApp("retensi", "hash-retensi")
let appRow = db.queryOne("SELECT id FROM ops_app WHERE name = ?", arg("retensi"))
require appRow.isSome
let appId = $appRow.get.intv("id")

proc iso(t: DateTime): string =
  t.utc.format("yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'")

proc seedEvent(ts: DateTime, durationMs = "") =
  if durationMs.len > 0:
    discard db.exec(
      "INSERT INTO ops_event (app_id, kind, severity, ts, duration_ms, attrs) " &
        "VALUES (?, 'http.request', 'info', ?, ?::double precision, '{}'::jsonb)",
      arg(appId), arg(iso(ts)), arg(durationMs))
  else:
    discard db.exec(
      "INSERT INTO ops_event (app_id, kind, severity, ts, attrs) " &
        "VALUES (?, 'http.request', 'info', ?, '{}'::jsonb)",
      arg(appId), arg(iso(ts)))

proc countEvents(): int =
  let row = db.queryOne("SELECT count(*) AS n FROM ops_event")
  require row.isSome
  row.get.intv("n")

proc countHourly(): int =
  let row = db.queryOne("SELECT count(*) AS n FROM ops_event_hourly")
  require row.isSome
  row.get.intv("n")

suite "ops retention & rollup":

  test "AC-1.12 hourly rollup: one row per (app, kind, hour), count and max":
    # Three events in one completed hour, durations 5 / 12.5 / 40.
    let jam = (now().utc - initDuration(hours = 3))
    seedEvent(jam, "5")
    seedEvent(jam, "12.5")
    seedEvent(jam, "40")

    let ditulis = db.fillOpsHourly()
    check ditulis >= 1
    check countHourly() == 1

    let row = db.queryOne(
      "SELECT count, max_ms FROM ops_event_hourly WHERE app_id = ?", arg(appId))
    require row.isSome
    check row.get.intv("count") == 3
    check parseFloat(row.get.str("max_ms")) == 40.0

    # Idempotent: a second pass updates the same row, never duplicates it.
    discard db.fillOpsHourly()
    check countHourly() == 1

    # Counts only: no route, actor or attrs column exists on the rollup.
    let kolom = db.queryRows(
      "SELECT column_name FROM information_schema.columns " &
        "WHERE table_schema = 'public' AND table_name = 'ops_event_hourly' " &
        "ORDER BY column_name")
    var nama: seq[string]
    for r in kolom:
      nama.add r.str("column_name")
    check nama == @["app_id", "count", "hour", "kind", "max_ms"]

  test "AC-1.11 raw events: 31 days deleted, 29 days kept":
    # Rollup rows from the previous test are only hours old, so they survive.
    seedEvent(now().utc - initDuration(days = 31))
    seedEvent(now().utc - initDuration(days = 29))

    let sebelum = countEvents()
    let dihapus = db.purgeOpsEvents(eventRetentionDays)
    check dihapus == 1
    check countEvents() == sebelum - 1

    let umur = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE ts < now() - interval '30 days'")
    require umur.isSome
    check umur.get.intv("n") == 0
    let muda = db.queryOne(
      "SELECT count(*) AS n FROM ops_event " &
        "WHERE ts > now() - interval '30 days' AND ts < now() - interval '28 days'")
    require muda.isSome
    check muda.get.intv("n") == 1

  test "AC-1.11 hourly rollup: 181 days deleted, 179 days kept":
    proc seedHourly(daysAgo, jml: int) =
      discard db.exec(
        "INSERT INTO ops_event_hourly (app_id, kind, hour, count, max_ms) " &
          "VALUES (?, 'http.request', ?, ?, ?)",
        arg(appId), arg(iso(now().utc - initDuration(days = daysAgo))),
        arg(jml), arg(12))
    seedHourly(181, 7)
    seedHourly(179, 5)

    let sebelum = countHourly()
    let dihapus = db.purgeOpsHourly(hourlyRetentionDays)
    check dihapus == 1
    check countHourly() == sebelum - 1
    let tua = db.queryOne(
      "SELECT count(*) AS n FROM ops_event_hourly " &
        "WHERE hour < now() - interval '180 days'")
    require tua.isSome
    check tua.get.intv("n") == 0
