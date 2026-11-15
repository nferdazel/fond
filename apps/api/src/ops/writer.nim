## In-process event writer (spec slice 2, AC-2.1 .. AC-2.4, AC-2.8, AC-2.9).
##
## fond-api instruments itself: the access line in `http.respond`, the auth
## service and the monitor scheduler hand a finished row to `submit`. That call
## only appends to a bounded in-memory queue; a background tick drains it. That
## is what keeps AC-2.2 true — the response path never touches the database and
## never waits on it.
##
## The queue is bounded on purpose. A database that is down or slow must cost
## dropped telemetry and one WARN line, never a stalled API. Rows are dropped
## rather than retried forever: an unbounded retry buffer is how a slow database
## turns into an outage.
##
## `auth.lockout` is derived here and nowhere else (AC-2.4): after a batch lands,
## the writer counts what is already stored for that actor and records the fact
## once per window. It never changes what a login attempt answers.

import std/[asyncdispatch, deques, json, options, times]

import ../auth/tokens
import ../db
import ../log
import repository
import service

const
  defaultQueueCapacity* = 1024
    ## Roughly a few seconds of traffic at the ingest ceiling; a test lowers it
    ## to fill the queue without sending a thousand requests.
  flushBatchSize = 500
  queueWarnWindowSec = 60.0
    ## One WARN per window, not one per dropped event: a full queue drops in
    ## bursts and forty identical lines hide the counter they are about.
  lockoutWindowSec* = 15 * 60
  lockoutThreshold* = 5
  isoFmt = "yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'"

var
  queue: Deque[OpsEventRow]
  queueCapacity* = defaultQueueCapacity
  appId* = 0'i64
    ## Resolved once at start; 0 means "not configured", and `submit` is a no-op
    ## so a process without the writer (most tests, `ops-token`) pays nothing.
  appName* = ""
  enabled* = false
  paused* = false
    ## Test seam for AC-2.2: "the ingest target stopped" is the drain stopped.
  dropped* = 0
  written* = 0
  deduped* = 0
  queueWarnings* = 0
  nextQueueWarnAt = 0.0

proc eventTsNow*(): string =
  now().utc.format(isoFmt)

proc pendingCount*(): int {.gcsafe.} =
  {.cast(gcsafe).}:
    result = queue.len

proc resetWriterStats*() {.gcsafe.} =
  ## Tests share one process and one queue; this is only for them.
  {.cast(gcsafe).}:
    dropped = 0
    written = 0
    deduped = 0
    queueWarnings = 0
    nextQueueWarnAt = 0.0

proc submit*(row: OpsEventRow): bool {.gcsafe.} =
  ## Fire and forget (AC-2.2). Returns false when the row was not queued: the
  ## writer is not configured, or the queue is full and the row was counted as
  ## dropped.
  var ev = row
  if ev.attrsJson.len == 0:
    # The column is `NOT NULL DEFAULT '{}'`; an empty string is not JSON.
    ev.attrsJson = "{}"
  {.cast(gcsafe).}:
    if not enabled:
      return false
    if queue.len >= queueCapacity:
      inc dropped
      let nowTs = epochTime()
      if nowTs >= nextQueueWarnAt:
        nextQueueWarnAt = nowTs + queueWarnWindowSec
        inc queueWarnings
        log.warn("ops: writer queue full, dropped=" & $dropped & " events")
      return false
    queue.addLast ev
    true

proc windowStartOf(ts: DateTime): int64 =
  ## Fixed 15-minute window, so the dedupe key has one obvious meaning.
  let epoch = ts.toTime.toUnix
  epoch - (epoch mod int64(lockoutWindowSec))

proc evaluateLockout*(db: Db, appId: int64, appName, actor,
    failTs: string): bool =
  ## AC-2.4: derived, never enforced. Counts the `auth.fail` rows already stored
  ## for this actor inside the fixed window and writes one `auth.lockout` with
  ## `dedupe_key = lockout:<app>:<actor>:<window-start>`. A sixth failure in the
  ## same window hits the unique index and changes nothing. Returns true when a
  ## row was written.
  if appId == 0 or actor.len == 0:
    return false
  var ts: DateTime
  try:
    ts = parse(failTs, isoFmt, utc())
  except TimeParseError:
    return false
  let start = windowStartOf(ts)
  let startTs = fromUnix(start).utc.format(isoFmt)
  let endTs = fromUnix(start + int64(lockoutWindowSec)).utc.format(isoFmt)
  let counted = db.queryOne(
    "SELECT count(*) AS n FROM ops_event WHERE app_id = ? AND kind = 'auth.fail' " &
      "AND actor = ? AND ts >= ? AND ts < ?",
    arg($appId), arg(actor), arg(startTs), arg(endTs))
  if counted.isNone or counted.get.intv("n") < lockoutThreshold:
    return false
  insertEvent(db, appId, OpsEventRow(kind: "auth.lockout", severity: "warn",
    ts: failTs, actor: actor, attrsJson: $(%*{"count": counted.get.intv("n")}),
    dedupeKey: truncateUtf8("lockout:" & appName & ":" & actor & ":" & $start,
      maxDedupeKeyLen)))

proc flushPending*(db: Db): int {.gcsafe.} =
  ## Drain one batch synchronously. No `await` anywhere in here, so it cannot
  ## interleave with a request that is mid-transaction.
  var isPaused = false
  var targetId = 0'i64
  var targetName = ""
  {.cast(gcsafe).}:
    isPaused = paused
    targetId = appId
    targetName = appName
  if isPaused:
    return 0
  var batch: seq[OpsEventRow]
  {.cast(gcsafe).}:
    while batch.len < flushBatchSize and queue.len > 0:
      batch.add queue.popFirst()
  if batch.len == 0:
    return 0
  try:
    db.withTx:
      for row in batch:
        if insertEvent(db, targetId, row):
          inc written
        else:
          inc deduped
  except CatchableError as e:
    # Dropped, not retried: the counter and the one line are the signal.
    {.cast(gcsafe).}:
      dropped += batch.len
    log.warn("ops: writer flush failed, dropped " & $batch.len & " events: " & e.msg)
    return 0
  for row in batch:
    if row.kind == "auth.fail":
      try:
        discard evaluateLockout(db, targetId, targetName, row.actor, row.ts)
      except CatchableError as e:
        log.warn("ops: lockout evaluation failed: " & e.msg)
  batch.len

proc configure*(db: Db, name: string): bool {.gcsafe.} =
  ## Resolve this app's own `ops_app` row, creating it on first use with a random
  ## token hash nobody holds. Self-instrumentation must not depend on someone
  ## having run `ops-token issue` first; `rotate` still installs a known token
  ## later.
  try:
    let id = ensureAppByName(db, name, tokenHash(generateToken()))
    if id == 0:
      log.warn("ops: writer disabled, app '" & name & "' tidak bisa dipastikan")
      return false
    {.cast(gcsafe).}:
      appId = id
      appName = name
      enabled = true
    true
  except CatchableError as e:
    log.warn("ops: writer disabled, app '" & name & "' gagal: " & e.msg)
    false

proc startOpsWriter*(db: Db, name: string, tickMs = 50) =
  ## One draining loop per process. 50 ms keeps AC-2.1's "up to 2 s" window
  ## comfortable without making the drain a busy loop.
  if not configure(db, name):
    return
  log.info("ops: writer aktif untuk app '" & name & "'")
  proc loop() {.async, gcsafe.} =
    while true:
      await sleepAsync(tickMs)
      discard flushPending(db)
  asyncCheck loop()

# ── convenience builders for the three sources ─────────────────────────────

proc missDedupeKey*(windowSec: int, nowTs: float): string {.gcsafe.} =
  ## AC-2.9: one `probe.miss` per stale window, not one per tick. The bucket is
  ## the stale threshold itself, so a second tick inside the same window lands on
  ## the same key and the unique index keeps exactly one row.
  {.cast(gcsafe).}:
    let w = int64(max(windowSec, 1))
    result = "miss:" & appName & ":" & $(int64(nowTs) div w)

proc authLogin*(userId: int64) =
  discard submit(OpsEventRow(kind: "auth.login", severity: "info",
    ts: eventTsNow(), actor: $userId))

proc authRegister*(userId: int64) =
  discard submit(OpsEventRow(kind: "auth.register", severity: "info",
    ts: eventTsNow(), actor: $userId))

proc authFail*(username: string) =
  ## `actor` is the submitted username on failure, never an id and never the
  ## password or its hash.
  discard submit(OpsEventRow(kind: "auth.fail", severity: "warn",
    ts: eventTsNow(), actor: truncateUtf8(username, maxActorLen)))
