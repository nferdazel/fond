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

import std/[options, strutils]

import ../db
import repository

type
  ApiError* = object of CatchableError
    ## Kegagalan bisnis yang dipetakan resource ke `{"error": ...}`.
    status*: int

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

proc apiError*(status: int, message: string): ref ApiError =
  ## Dipakai service dan resource (resource perlu melempar 400 saat nilai JSON
  ## tidak bisa dipetakan, sebelum service dipanggil).
  result = newException(ApiError, message)
  result.status = status

proc statuses*(db: Db): seq[MonitorStatus] =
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
      uptime24h: repository.uptimePercent(db, s.monitorId, 24),
      pushToken: token)

proc list*(db: Db): seq[Monitor] =
  repository.findAll(db)

proc create*(db: Db, input: MonitorInput): Monitor =
  if input.name.strip.len == 0:
    raise apiError(400, "nama wajib")
  if input.url.strip.len == 0:
    raise apiError(400, "url wajib")
  let kind =
    if input.kind.isSome and input.kind.get.strip.len > 0: input.kind.get
    else: "http"
  if kind != "http" and kind != "push":
    raise apiError(400, "kind harus http|push")
  let intervalSec = if input.intervalSec <= 0: 60 else: input.intervalSec
  withTx(db):
    let id = repository.create(db, input.name.strip, input.url.strip, kind,
      intervalSec)
    if kind == "push":
      discard repository.createPushToken(db, id)
    let created = repository.findById(db, id)
    if created.isNone:
      raise apiError(404, "monitor tidak ditemukan")
    result = created.get

proc delete*(db: Db, id: int64) =
  withTx(db):
    if not repository.delete(db, id):
      raise apiError(404, "monitor tidak ditemukan")

proc setActive*(db: Db, id: int64, active: bool) =
  withTx(db):
    if not repository.setActive(db, id, active):
      raise apiError(404, "monitor tidak ditemukan")

proc incidents*(db: Db, limit: int): seq[Incident] =
  ## Java membatasi limit ke rentang 1..100 (`Math.min(Math.max(limit, 1), 100)`).
  repository.recentIncidents(db, min(max(limit, 1), 100))

proc heartbeat*(db: Db, token: string) =
  ## Terima heartbeat push monitor. Token tak dikenal → 404 (parity Java).
  if repository.monitorIdByToken(db, token).isNone:
    raise apiError(404, "token tidak dikenal")
  withTx(db):
    repository.touchHeartbeat(db, token)
