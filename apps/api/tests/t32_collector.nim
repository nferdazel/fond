## Test N32: journald collector, one-shot `fond ops-collect` (AC-2.10).
##
## The command never calls journalctl here: `FOND_COLLECTOR_FIXTURE` feeds
## journald JSON lines instead. Everything else is the production path —
## parsing, per-unit aggregation, dedupe keys, cursor write.
##
## DB: `fond_collect32` (own database). No port: this command binds none.
##
## Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/t32_collector.nim`

import std/[json, options, os, strutils, times, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/ops/collector
import ./helpers

const DbName = "fond_collect32"

let db = openDb(testCfg(DbName))

proc findFixture(): string =
  ## Walk up from cwd so the test runs from `apps/api` or the repo root.
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "ops" / "tests" / "fixtures" / "journal.jsonl"
    if fileExists(cand):
      return cand
    let parent = parentDir(d)
    if parent == d:
      break
    d = parent
  raise newException(ValueError,
    "fixture journal.jsonl tidak ditemukan dari " & getCurrentDir())

let fixturePath = findFixture()
let cursorPath = getTempDir() / "fond_collector_t32_cursor.json"

proc buatCfg(): Config =
  result = testCfg(DbName)
  result.collectorUnits = "fond-api.service:fond,fond-worker.service:fond-worker"
  result.collectorFixture = fixturePath
  result.collectorCursor = cursorPath
  result.collectorStaleSeconds = 600

proc jumlahEvent(): int =
  let row = db.queryOne("SELECT count(*) AS n FROM ops_event")
  require row.isSome
  row.get.intv("n")

resetSchema(db)
if fileExists(cursorPath):
  removeFile(cursorPath)

suite "journald collector (AC-2.10)":

  test "fixture: exact counts per unit and kind, no line text stored":
    let stats = collectOnce(buatCfg(), db, false)
    check stats.units == 2
    check stats.lines == 4        # 3 fond-api + 1 fond-worker
    check stats.errors == 1       # one PRIORITY 3 line
    check stats.malformed == 1    # the truncated last line
    check stats.rows == 3
    check stats.written == 3
    check stats.duplicates == 0

    let rows = db.queryRows(
      "SELECT kind, attrs->>'unit' AS unit, (attrs->>'count')::int AS n " &
        "FROM ops_event ORDER BY kind, unit")
    require rows.len == 3
    check rows[0].str("kind") == "app.error"
    check rows[0].str("unit") == "fond-api.service"
    check rows[0].intv("n") == 1
    check rows[1].str("kind") == "log.line"
    check rows[1].str("unit") == "fond-api.service"
    check rows[1].intv("n") == 3
    check rows[2].str("kind") == "log.line"
    check rows[2].str("unit") == "fond-worker.service"
    check rows[2].intv("n") == 1

    # Only the two counters; the message text never leaves the parser.
    let attrs = db.queryRows("SELECT attrs::text AS a FROM ops_event")
    for r in attrs:
      let node = parseJson(r.str("a"))
      check node.len == 2
      check node.hasKey("unit")
      check node.hasKey("count")
      check r.str("a").find("layout") < 0
    let teks = db.queryOne(
      "SELECT count(*) AS n FROM ops_event WHERE attrs::text LIKE '%layout%' " &
        "OR route IS NOT NULL OR actor IS NOT NULL")
    require teks.isSome
    check teks.get.intv("n") == 0

    # Cursor written after the inserts, carrying the newest cursor in the batch.
    check fileExists(cursorPath)
    let cursor = parseJson(readFile(cursorPath))
    check cursor["cursor"].getStr == "s=fixture4;i=4"
    check cursor["ts"].getStr.len > 0

  test "dry run: events derived, zero rows, cursor untouched":
    writeFile(cursorPath, """{"cursor":"sentinel","ts":"sentinel"}""")
    let sebelum = jumlahEvent()

    let stats = collectOnce(buatCfg(), nil, true)
    check stats.events.len == 3
    check stats.written == 0
    for e in stats.events:
      let node = parseJson(e)
      check node["kind"].getStr.len > 0
      check node["attrs"].hasKey("unit")
      check e.find("layout") < 0     # no line text, ever
    check jumlahEvent() == sebelum

    # ... and the command path itself, which prints those same lines.
    var cfg = buatCfg()
    cfg.collectorDryRun = true
    check runCollectCommand(cfg) == 0

    check readFile(cursorPath) == """{"cursor":"sentinel","ts":"sentinel"}"""

  test "rerun in the same minute bucket dedupes":
    let sebelum = jumlahEvent()
    let stats = collectOnce(buatCfg(), db, false)
    check stats.written == 0
    check stats.duplicates == 3
    check jumlahEvent() == sebelum

  test "no units configured: exit 0, one WARN, no writes":
    var cfg = buatCfg()
    cfg.collectorUnits = ""
    let sebelum = jumlahEvent()
    let stats = collectOnce(cfg, db, false)
    check stats.units == 0
    check stats.rows == 0
    check jumlahEvent() == sebelum
    check runCollectCommand(cfg) == 0
    check jumlahEvent() == sebelum

  test "heartbeat: a quiet run touches the cursor file even with zero rows":
    # The collector watchdog reads the file's mtime. A healthy host that emitted
    # no line for its configured units must still prove it ran, otherwise the
    # watchdog opens a false collector.miss after FOND_COLLECTOR_STALE_SECONDS.
    let quietFixture = getTempDir() / "fond_collector_t32_quiet.jsonl"
    writeFile(quietFixture, """{"__CURSOR":"s=other1;i=1",""" &
      """"__REALTIME_TIMESTAMP":"1763125600000000","PRIORITY":"6",""" &
      """"_SYSTEMD_UNIT":"unrelated.service","MESSAGE":"not mine"}\n""")
    if fileExists(cursorPath):
      removeFile(cursorPath)

    var cfg = buatCfg()
    cfg.collectorFixture = quietFixture
    let sebelum = jumlahEvent()
    let stats = collectOnce(cfg, db, false)
    check stats.lines == 0        # the only line belongs to no configured unit
    check stats.rows == 0
    check jumlahEvent() == sebelum

    check fileExists(cursorPath)  # the heartbeat, not a cursor advance
    let umur = int(epochTime()) - int(getLastModificationTime(cursorPath).toUnix)
    check umur >= 0
    check umur < 10
    check parseJson(readFile(cursorPath))["cursor"].getStr == ""

    # A second quiet run keeps the heartbeat fresh and still writes nothing.
    setLastModificationTime(cursorPath, getTime() - initDuration(hours = 1))
    discard collectOnce(cfg, db, false)
    let umur2 = int(epochTime()) - int(getLastModificationTime(cursorPath).toUnix)
    check umur2 < 10

    # The stored cursor survives a quiet run instead of being wiped.
    writeFile(cursorPath, """{"cursor":"s=kept;i=9","ts":"kept"}""")
    discard collectOnce(cfg, db, false)
    check parseJson(readFile(cursorPath))["cursor"].getStr == "s=kept;i=9"

    # Dry run writes no heartbeat: it must not fake a successful run.
    removeFile(cursorPath)
    discard collectOnce(cfg, nil, true)
    check not fileExists(cursorPath)

    removeFile(quietFixture)
