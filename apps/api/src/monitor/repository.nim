## Akses data monitoring. SQL-nya **porting langsung** dari
## `MonitorRepository.java` supaya perilakunya sama terhadap DB yang sama
## (tabel `monitor`, `check_result`, `incident`, `push_heartbeat` —
## `V5__health_monitoring.sql`).
##
## `created_at`/`checked_at` diformat ISO-8601 UTC langsung di SQL lewat `tsSql`
## (selalu `AT TIME ZONE 'UTC'`) supaya tidak bergantung pada TimeZone sesi
## Postgres — sama seperti modul freelance/billing.

import std/[options, strutils, sysrand, tables]

import ../db
import ../timestamp

type
  Monitor* = object
    id*: int64
    name*, url*, kind*: string
    intervalSec*: int
    active*: bool
    createdAt*: string

  LatestStatus* = object
    ## Baris mentah status terakhir — identitas monitor + hasil `check_result`
    ## terbaru (boleh null bila belum pernah dicek).
    monitorId*: int64
    name*, url*, kind*: string
    active*: bool
    up*: Option[bool]
    statusCode*: Option[int]
    latencyMs*: Option[int]
    checkedAt*: Option[string]

  Incident* = object
    id*: int64
    monitorId*: int64
    monitorName*: string
    startedAt*: string
    resolvedAt*: Option[string]
    cause*: Option[string]

const
  monitorColumns =
    "id, name, url, kind, interval_sec, active, " &
      tsSql("created_at") & " AS created_at"

proc optInt(row: Row, col: string): Option[int] =
  if row.isNull(col): none(int) else: some(row.intv(col))

proc optBool(row: Row, col: string): Option[bool] =
  if row.isNull(col): none(bool) else: some(row.boolv(col))

proc toMonitor(row: Row): Monitor =
  Monitor(
    id: int64(row.intv("id")),
    name: row.str("name"),
    url: row.str("url"),
    kind: row.str("kind"),
    intervalSec: row.intv("interval_sec"),
    active: row.boolv("active"),
    createdAt: formatTimestamp(row.str("created_at")))

# ── monitor ─────────────────────────────────────────────────────────────────

proc findAll*(db: Db): seq[Monitor] =
  for row in db.queryRows("SELECT " & monitorColumns & " FROM monitor ORDER BY name"):
    result.add toMonitor(row)

proc findById*(db: Db, id: int64): Option[Monitor] =
  let row = db.queryOne("SELECT " & monitorColumns & " FROM monitor WHERE id = ?",
    arg($id))
  if row.isSome: some(toMonitor(row.get)) else: none(Monitor)

proc create*(db: Db, name, url, kind: string, intervalSec: int): int64 =
  let row = db.queryOne(
    "INSERT INTO monitor (name, url, kind, interval_sec) VALUES (?, ?, ?, ?) " &
      "RETURNING id",
    arg(name), arg(url), arg(kind), arg(intervalSec))
  if row.isNone:
    raise newException(DbError, "gagal membuat monitor")
  int64(row.get.intv("id"))

proc delete*(db: Db, id: int64): bool =
  db.exec("DELETE FROM monitor WHERE id = ?", arg($id)) > 0

proc setActive*(db: Db, id: int64, active: bool): bool =
  db.exec("UPDATE monitor SET active = ? WHERE id = ?", arg(active), arg($id)) > 0

# ── hasil cek ───────────────────────────────────────────────────────────────

proc latestStatuses*(db: Db): seq[LatestStatus] =
  ## Status + identitas tiap monitor untuk halaman, satu kueri (LATERAL).
  const sql = "SELECT m.id AS monitor_id, m.name, m.url, m.kind, m.active, " &
    "r.up, r.status_code, r.latency_ms, " &
    tsSql("r.checked_at") & " AS checked_at " &
    "FROM monitor m " &
    "LEFT JOIN LATERAL (SELECT up, status_code, latency_ms, checked_at " &
    "  FROM check_result c WHERE c.monitor_id = m.id " &
    "  ORDER BY checked_at DESC LIMIT 1) r ON true " &
    "ORDER BY m.name"
  for row in db.queryRows(sql):
    result.add LatestStatus(
      monitorId: int64(row.intv("monitor_id")),
      name: row.str("name"),
      url: row.str("url"),
      kind: row.str("kind"),
      active: row.boolv("active"),
      up: optBool(row, "up"),
      statusCode: optInt(row, "status_code"),
      latencyMs: optInt(row, "latency_ms"),
      checkedAt: row.optStr("checked_at").map(formatTimestamp))

proc uptimePercent*(db: Db, monitorId: int64, hours: int): float =
  ## Persen uptime N jam terakhir; -1.0 bila belum ada data (unknown) —
  ## parity `MonitorRepository.uptimePercent`.
  let totalRow = db.queryOne(
    "SELECT count(*) AS n FROM check_result WHERE monitor_id = ? " &
      "AND checked_at > now() - (? || ' hours')::interval",
    arg($monitorId), arg(hours))
  let total = if totalRow.isSome: totalRow.get.intv("n") else: 0
  if total == 0:
    return -1.0
  let upRow = db.queryOne(
    "SELECT count(*) AS n FROM check_result WHERE monitor_id = ? AND up = true " &
      "AND checked_at > now() - (? || ' hours')::interval",
    arg($monitorId), arg(hours))
  let up = if upRow.isSome: upRow.get.intv("n") else: 0
  (up.float * 100.0) / total.float

proc uptimePercents*(db: Db, hours: int): Table[int64, float] =
  ## Persen uptime N jam terakhir untuk seluruh monitor sekaligus (agregasi SQL).
  ## Menggantikan N*2 kueri individual dengan 1 kueri GROUP BY efisien.
  result = initTable[int64, float]()
  let rows = db.queryRows(
    "SELECT monitor_id, count(*) AS total, " &
    "count(*) FILTER (WHERE up = true) AS up_count " &
    "FROM check_result " &
    "WHERE checked_at > now() - (? || ' hours')::interval " &
    "GROUP BY monitor_id",
    arg(hours))
  for row in rows:
    let mid = int64(row.intv("monitor_id"))
    let total = row.intv("total")
    if total > 0:
      let up = row.intv("up_count")
      result[mid] = (up.float * 100.0) / total.float

# ── insiden ─────────────────────────────────────────────────────────────────

proc recentIncidents*(db: Db, limit: int): seq[Incident] =
  const sql = "SELECT i.id, i.monitor_id, m.name AS monitor_name, " &
    tsSql("i.started_at") & " AS started_at, " &
    tsSql("i.resolved_at") & " AS resolved_at, " &
    "i.cause " &
    "FROM incident i JOIN monitor m ON m.id = i.monitor_id " &
    "ORDER BY i.started_at DESC LIMIT ?"
  for row in db.queryRows(sql, arg(limit)):
    result.add Incident(
      id: int64(row.intv("id")),
      monitorId: int64(row.intv("monitor_id")),
      monitorName: row.str("monitor_name"),
      startedAt: formatTimestamp(row.str("started_at")),
      resolvedAt: row.optStr("resolved_at").map(formatTimestamp),
      cause: row.optStr("cause"))

# ── push heartbeat ──────────────────────────────────────────────────────────

proc createPushToken*(db: Db, monitorId: int64): string =
  ## Token acak 32 heksadesimal huruf kecil, setara `UUID.randomUUID()` tanpa
  ## tanda hubung versi Java. Sumber acak dari OS (`sysrand`), bukan time-seed.
  var token = ""
  for b in urandom(16):
    token.add toHex(b, 2)
  token = token.toLowerAscii()
  discard db.exec("INSERT INTO push_heartbeat (monitor_id, token) VALUES (?, ?)",
    arg($monitorId), arg(token))
  token

proc findPushToken*(db: Db, monitorId: int64): Option[string] =
  ## LIMIT 1 agar aman walau ada baris duplikat lama (parity Java).
  let row = db.queryOne(
    "SELECT token FROM push_heartbeat WHERE monitor_id = ? LIMIT 1", arg($monitorId))
  if row.isSome: some(row.get.str("token")) else: none(string)

proc monitorIdByToken*(db: Db, token: string): Option[int64] =
  let row = db.queryOne("SELECT monitor_id FROM push_heartbeat WHERE token = ?",
    arg(token))
  if row.isSome: some(int64(row.get.intv("monitor_id"))) else: none(int64)

proc touchHeartbeat*(db: Db, token: string) =
  discard db.exec("UPDATE push_heartbeat SET last_seen_at = now() WHERE token = ?",
    arg(token))

# ── jalur tulis + pembacaan untuk scheduler (N24) ────────────────────────────
#
# Dipakai `monitor/scheduler.nim`; SQL-nya porting `MonitorRepository.java`.
# Umur (usia detik) dihitung di SQL, bukan di proses, supaya tidak bergantung
# selisih jam proses vs jam DB.

proc findActive*(db: Db): seq[Monitor] =
  ## Monitor yang dipantau (aktif), urut nama seperti Java `findActive()`.
  let rows = db.queryRows("SELECT " & monitorColumns &
    " FROM monitor WHERE active = true ORDER BY name")
  for row in rows:
    result.add toMonitor(row)

proc recordCheck*(db: Db, monitorId: int64, up: bool, statusCode: Option[int],
    latencyMs: Option[int], error: Option[string]) =
  ## Satu baris riwayat cek. Nilai kosong dikirim sebagai NULL (parity Java yang
  ## mengirim null, bukan "").
  discard db.exec(
    "INSERT INTO check_result (monitor_id, up, status_code, latency_ms, error) " &
    "VALUES (?, ?, ?, ?, ?)",
    arg(int(monitorId)), arg(up),
    (if statusCode.isSome: arg(int(statusCode.get)) else: argNull()),
    (if latencyMs.isSome: arg(int(latencyMs.get)) else: argNull()),
    (if error.isSome: arg(error.get) else: argNull()))

proc recentAllDown*(db: Db, monitorId: int64, n: int): bool =
  ## Apakah N hasil cek terbaru monitor semuanya gagal (histeresis).
  let limit = max(n, 1)
  let row = db.queryOne(
    "SELECT count(*) >= ? AND bool_and(up = false) AS semua_gagal " &
    "FROM (SELECT up FROM check_result WHERE monitor_id = ? " &
    "      ORDER BY checked_at DESC, id DESC LIMIT ?) t",
    arg(limit), arg(int(monitorId)), arg(limit))
  if row.isNone or row.get.isNull("semua_gagal"):
    return false
  row.get.boolv("semua_gagal")

proc secondsSinceLastCheck*(db: Db): Option[int] =
  ## Usia hasil cek terbaru (detik). `none` bila belum ada hasil cek sama sekali
  ## (Java: `max(checked_at)` NULL → dianggap sangat tua).
  let row = db.queryOne(
    "SELECT extract(epoch FROM (now() - max(checked_at)))::int AS usia " &
    "FROM check_result")
  if row.isNone or row.get.isNull("usia"):
    return none(int)
  some(row.get.intv("usia"))

proc openIncidentId*(db: Db, monitorId: int64): Option[int64] =
  ## Insiden yang belum resolved untuk monitor ini.
  let row = db.queryOne(
    "SELECT id FROM incident WHERE monitor_id = ? AND resolved_at IS NULL " &
    "ORDER BY started_at DESC LIMIT 1", arg(int(monitorId)))
  if row.isNone:
    none(int64)
  else:
    some(int64(row.get.intv("id")))

proc insertIncident*(db: Db, monitorId: int64, cause: Option[string]) =
  if cause.isSome:
    discard db.exec("INSERT INTO incident (monitor_id, cause) VALUES (?, ?)",
      arg(int(monitorId)), arg(cause.get))
  else:
    discard db.exec("INSERT INTO incident (monitor_id, cause) VALUES (?, ?)",
      arg(int(monitorId)), argNull())

proc resolveIncident*(db: Db, incidentId: int64) =
  discard db.exec("UPDATE incident SET resolved_at = now() WHERE id = ?",
    arg(int(incidentId)))

proc lastHeartbeatSeconds*(db: Db, monitorId: int64): Option[int] =
  ## Usia heartbeat terakhir (detik); `none` bila belum pernah ada.
  let row = db.queryOne(
    "SELECT extract(epoch FROM (now() - last_seen_at))::int AS usia " &
    "FROM push_heartbeat WHERE monitor_id = ? LIMIT 1", arg(int(monitorId)))
  if row.isNone or row.get.isNull("usia"):
    return none(int)
  some(row.get.intv("usia"))

proc purgeOldChecks*(db: Db, days: int): int =
  ## Retensi riwayat cek; mengembalikan jumlah baris yang dihapus.
  db.exec(
    "DELETE FROM check_result WHERE checked_at < now() - (? || ' days')::interval",
    arg(days))
