## Logika bisnis monitoring — porting `MonitorService.java`.
##
## Service satu-satunya lapisan yang membuka transaksi dan melempar `ApiError`
## (padanan `ApiException` Java); resource memetakannya ke HTTP.
##
## Status turunan (up/statusCode/...) dibaca dari hasil `check_result` terbaru
## yang ditulis scheduler. **Scheduler/loop probe sendiri bukan bagian item ini**
## (N24): tanpa loop itu tidak ada baris `check_result`, jadi semua monitor
## tampil `up=null` + `uptime24h=-1.0` — persis seperti golden capture yang
## mematikan scheduler.
##
## `ApiError`/`apiError` kini menjadi satu definisi bersama di `apierror.nim`
## (audit A-28); modul ini me-reekspornya agar pemanggil lama tetap jalan.

import std/[options, strutils, tables]

import ../apierror
import ../db
import guard
import repository

export apierror

type
  MonitorInput* = object
    name*, url*: string
    kind*: Option[string]
    intervalSec*: int

  MonitorStatus* = object
    ## Status tampilan: identitas monitor + hasil cek terbaru + uptime + token.
    id*: int64
    name*, url*, kind*: string
    active*: bool
    up*: Option[bool]
    statusCode*: Option[int]
    latencyMs*: Option[int]
    checkedAt*: Option[string]
    uptime24h*: float
    pushToken*: Option[string]

proc statuses*(db: Db): seq[MonitorStatus] =
  let uptimes = repository.uptimePercents(db, 24)
  for s in repository.latestStatuses(db):
    # Token hanya diambil untuk monitor push (parity Java: `"push".equals(kind)`).
    let token =
      if s.kind == "push": repository.findPushToken(db, s.monitorId)
      else: none(string)
    result.add MonitorStatus(
      id: s.monitorId,
      name: s.name,
      url: s.url,
      kind: s.kind,
      active: s.active,
      up: s.up,
      statusCode: s.statusCode,
      latencyMs: s.latencyMs,
      checkedAt: s.checkedAt,
      uptime24h: uptimes.getOrDefault(s.monitorId, -1.0),
      pushToken: token)

proc list*(db: Db): seq[Monitor] =
  repository.findAll(db)

proc create*(db: Db, input: MonitorInput): Monitor =
  if input.name.strip.len == 0:
    raise apiError(400, "name is required")
  if input.url.strip.len == 0:
    raise apiError(400, "url is required")
  let kind =
    if input.kind.isSome and input.kind.get.strip.len > 0: input.kind.get
    else: "http"
  # F-11: a monitor URL is executed by this process, so a metadata/loopback
  # target is refused at the write boundary (see monitor/guard.nim for why
  # RFC1918 hosts like the seeded qouver-postgres monitor stay allowed). Order
  # matters: a forbidden tcp target gets "url is not allowed", any other
  # unknown kind still gets the kind message below.
  if (kind == "http" or kind == "tcp") and
      forbiddenHost(hostFromTarget(kind, input.url.strip)):
    raise apiError(400, "url is not allowed")
  if kind != "http" and kind != "push":
    raise apiError(400, "kind must be http or push")
  let intervalSec = if input.intervalSec <= 0: 60 else: input.intervalSec
  withTx(db):
    var id: int64
    try:
      id = repository.create(db, input.name.strip, input.url.strip, kind,
        intervalSec)
    except DbError as e:
      # Hanya tabrakan pada indeks NAMA yang berarti "nama sudah dipakai".
      # Dulu setiap pesan "unique"/"duplicate key" dipetakan ke 409 yang sama,
      # jadi tabrakan `push_heartbeat.token` (unik juga) menjawab pesan yang
      # salah dan menyesatkan saat investigasi.
      if e.msg.contains("monitor_name_key"):
        raise apiError(409, "monitor name is already taken")
      raise e
    if kind == "push":
      discard repository.createPushToken(db, id)
    let created = repository.findById(db, id)
    if created.isNone:
      raise apiError(404, "monitor not found")
    result = created.get

proc delete*(db: Db, id: int64) =
  withTx(db):
    if not repository.delete(db, id):
      raise apiError(404, "monitor not found")

proc setActive*(db: Db, id: int64, active: bool) =
  withTx(db):
    if not repository.setActive(db, id, active):
      raise apiError(404, "monitor not found")

proc incidents*(db: Db, limit: int): seq[Incident] =
  ## Java membatasi limit ke rentang 1..100 (`Math.min(Math.max(limit, 1), 100)`).
  repository.recentIncidents(db, min(max(limit, 1), 100))

proc heartbeat*(db: Db, token: string) =
  ## Terima heartbeat push monitor. Token tak dikenal → 404 (parity Java).
  if repository.monitorIdByToken(db, token).isNone:
    raise apiError(404, "unknown token")
  withTx(db):
    repository.touchHeartbeat(db, token)
