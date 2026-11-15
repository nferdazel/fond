## Journald collector (spec slice 2, AC-2.10; watchdog in `monitor/scheduler`).
##
## One-shot subcommand of the same binary: `fond ops-collect`. It is dispatched
## before the ops writer and the HTTP server start, so one run binds no port and
## exits 0 on a clean pass.
##
## Privacy boundary: only per-unit counters leave here. The message text, the
## `_PID`, the raw journal line and any address in it are never stored, logged
## or printed; a dry run prints the same derived events and nothing else.
##
## Write path: direct DB in process, not `POST /api/ops/events`. One run covers
## every published unit, and a per-app bearer token cannot write for several
## apps, so a token is the wrong instrument here.

import std/[json, options, os, osproc, strutils, tables, times]

import ../auth/tokens
import ../config
import ../db
import ../log
import repository

const
  isoFmt = "yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'"
  defaultSince = "-15 min"
    ## A missing cursor must not mean "read since boot": a fresh box would then
  ## replay days of journal into counters.
  minuteUs = 60_000_000'i64

type
  UnitMap* = object
    unit*: string
    app*: string

  CollectStats* = object
    units*: int
    lines*: int
    errors*: int
    malformed*: int
    rows*: int       ## rows the run wanted to write (dry run included)
    written*: int    ## rows actually inserted
    duplicates*: int ## rows skipped by dedupe_key
    events*: seq[string]
      ## Derived events as JSON, in the order they would be written. The dry
      ## run prints exactly these lines.

  UnitAgg = object
    total: int
    errors: int
    maxUs: int64

  LineInfo = object
    unit: string
    cursor: string
    priority: int
    hasPriority: bool
    us: int64

proc parseUnits*(spec: string): seq[UnitMap] =
  ## `"fond-api.service:fond,fond-worker.service:fond"`. Split at the LAST
  ## colon: systemd unit names may contain `@` and `-`, and the app is always
  ## the tail.
  for raw in spec.split(','):
    let item = raw.strip()
    if item.len == 0:
      continue
    let sep = item.rfind(':')
    if sep <= 0 or sep == item.high:
      continue
    result.add UnitMap(unit: item[0 ..< sep].strip(),
      app: item[sep + 1 .. ^1].strip())

proc jsonStr(node: JsonNode, key: string): string =
  if node.kind == JObject and node.hasKey(key):
    case node[key].kind
    of JString: node[key].getStr
    of JInt: $node[key].getInt
    else: ""
  else:
    ""

proc parseLine(raw: string): Option[LineInfo] =
  ## One journald JSON object. Unknown unit or unparseable line = malformed;
  ## the caller counts it and moves on, never aborts the run.
  var node: JsonNode
  try:
    node = parseJson(raw)
  except CatchableError:
    return none(LineInfo)
  if node.kind != JObject:
    return none(LineInfo)
  var unit = jsonStr(node, "_SYSTEMD_UNIT")
  if unit.len == 0:
    unit = jsonStr(node, "_SYSTEMD_USER_UNIT")  # --user units
  if unit.len == 0:
    return none(LineInfo)
  let prio = jsonStr(node, "PRIORITY")
  var info = LineInfo(unit: unit, cursor: jsonStr(node, "__CURSOR"))
  if prio.len > 0:
    try:
      info.priority = parseInt(prio)
      info.hasPriority = true
    except ValueError:
      discard
  let us = jsonStr(node, "__REALTIME_TIMESTAMP")
  if us.len > 0:
    try:
      info.us = parseBiggestInt(us)
    except ValueError:
      discard
  some(info)

proc formatUs(us: int64): string =
  fromUnix(us div 1_000_000).utc.format(isoFmt)

proc nowIso(): string = now().utc.format(isoFmt)

proc readCursor(path: string): string =
  if path.len == 0 or not fileExists(path):
    return ""
  try:
    let node = parseJson(readFile(path))
    if node.kind == JObject and node.hasKey("cursor") and
        node["cursor"].kind == JString:
      return node["cursor"].getStr
  except CatchableError:
    discard
  log.warn("collector: cursor tidak terbaca, memakai --since " & defaultSince)
  ""

proc writeCursor(path, cursor: string) =
  ## tmp + rename, only after the inserts succeeded: a crash mid-write would
  ## otherwise leave a half JSON file that the next run cannot read.
  ## An empty cursor is a valid value: the file's mtime is the heartbeat the
  ## collector watchdog reads, so a quiet run must still write it.
  if path.len == 0:
    return
  let dir = parentDir(path)
  if dir.len > 0 and not dirExists(dir):
    createDir(dir)
  let tmp = path & ".tmp"
  var node = newJObject()
  node["cursor"] = %cursor
  node["ts"] = %nowIso()
  writeFile(tmp, $node)
  moveFile(tmp, path)

proc readJournalLines(cfg: Config, units: seq[UnitMap], cursor: string): seq[string] =
  var args = @["--user", "-o", "json", "--no-pager"]
  if cursor.len > 0:
    args.add "--after-cursor"
    args.add cursor
  else:
    args.add "--since"
    args.add defaultSince
  for u in units:
    args.add "-u"
    args.add u.unit
  try:
    let teks = execProcess("journalctl", args = args)
    for line in teks.splitLines():
      if line.strip.len > 0:
        result.add line
  except OSError as e:
    log.warn("collector: journalctl gagal dijalankan: " & e.msg)

proc eventJson(app, kind, severity, unit: string, count: int): string =
  var node = newJObject()
  node["app"] = %app
  node["kind"] = %kind
  node["severity"] = %severity
  node["attrs"] = %*{"unit": unit, "count": count}
  $node

proc collectOnce*(cfg: Config, db: Db, dryRun: bool): CollectStats =
  ## One pass. `db` must be nil exactly when `dryRun` is true: a dry run opens
  ## no connection, writes no row and leaves the cursor file untouched.
  let units = parseUnits(cfg.collectorUnits)
  result.units = units.len
  if units.len == 0:
    log.warn("collector: FOND_COLLECTOR_UNITS kosong, tidak ada yang " &
      "dikumpulkan")
    return

  var appOf = initTable[string, string]()
  for u in units:
    appOf[u.unit] = u.app

  var lines: seq[string]
  if cfg.collectorFixture.len > 0:
    if not fileExists(cfg.collectorFixture):
      log.warn("collector: fixture tidak ada: " & cfg.collectorFixture)
      return
    lines = readFile(cfg.collectorFixture).splitLines()
  else:
    lines = readJournalLines(cfg, units, readCursor(cfg.collectorCursor))

  var agg = initTable[string, UnitAgg]()
  var newestUs = 0'i64
  var newestCursor = ""
  for raw in lines:
    if raw.strip.len == 0:
      continue
    let parsed = parseLine(raw)
    if parsed.isNone:
      inc result.malformed
      continue
    let info = parsed.get
    if not appOf.hasKey(info.unit):
      continue
    inc result.lines
    var a = agg.getOrDefault(info.unit)
    inc a.total
    let isError = info.hasPriority and info.priority in 0 .. 3
    if isError:
      inc a.errors
      inc result.errors
    if info.us > a.maxUs:
      a.maxUs = info.us
    agg[info.unit] = a
    if info.us >= newestUs and info.cursor.len > 0:
      newestUs = info.us
      newestCursor = info.cursor

  for u in units:
    let a = agg.getOrDefault(u.unit)
    if a.total == 0:
      # No row for a quiet unit: one zero row per unit per minute is pure noise
      # (39k rows/day for 27 units), and the cursor mtime is the liveness
      # signal the watchdog reads.
      continue
    let us = if a.maxUs > 0: a.maxUs else: 0
    let ts = if us > 0: formatUs(us) else: nowIso()
    let minute = if us > 0: us div minuteUs
      else: int64(epochTime()) div 60
    let appId = if dryRun: 0'i64
      else: ensureAppByName(db, u.app, tokenHash(generateToken()))
    if not dryRun and appId == 0:
      log.warn("collector: tidak bisa menyiapkan baris ops_app untuk " & u.app)
      continue

    var wants: seq[tuple[kind, severity: string, count: int, prefix: string]]
    wants.add (("log.line", "info", a.total, "logline"))
    if a.errors > 0:
      wants.add (("app.error", "error", a.errors, "error"))
    for w in wants:
      let key = w.prefix & ":" & u.app & ":" & u.unit & ":" & $minute
      inc result.rows
      if dryRun:
        result.events.add eventJson(u.app, w.kind, w.severity, u.unit, w.count)
      else:
        var attrs = newJObject()
        attrs["unit"] = %u.unit
        attrs["count"] = %w.count
        let row = OpsEventRow(kind: w.kind, severity: w.severity, ts: ts,
          attrsJson: $attrs, dedupeKey: key)
        if insertEvent(db, appId, row):
          inc result.written
        else:
          inc result.duplicates

  if not dryRun:
    # Heartbeat: a run that saw no line for a configured unit still touches the
    # file, keeping the cursor already stored (empty is valid on a first run).
    let stored =
      if newestCursor.len > 0: newestCursor
      else: readCursor(cfg.collectorCursor)
    writeCursor(cfg.collectorCursor, stored)

proc runCollectCommand*(cfg: Config): int =
  ## `fond ops-collect`: 0 on a clean run. Never starts the writer or the
  ## server, so a timer run cannot double-report the host's own traffic.
  if cfg.collectorDryRun:
    let stats = collectOnce(cfg, nil, true)
    for line in stats.events:
      stdout.writeLine(line)
    log.info("collector: dry run unit=" & $stats.units & " baris=" &
      $stats.lines & " error=" & $stats.errors & " rusak=" & $stats.malformed &
      " event=" & $stats.rows)
    return 0

  let conn = openDb(cfg)
  defer: conn.close()
  let stats = collectOnce(cfg, conn, false)
  log.info("collector: unit=" & $stats.units & " baris=" & $stats.lines &
    " error=" & $stats.errors & " rusak=" & $stats.malformed &
    " tulis=" & $stats.written & " duplikat=" & $stats.duplicates)
  0
