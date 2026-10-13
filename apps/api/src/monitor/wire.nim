## Bentuk JSON (wire) untuk modul monitor — pengganti peran Jackson di versi Java.
##
## Ditulis tangan (bukan serializer otomatis) supaya kunci, null-vs-absen, dan
## bentuk angka terkontrol (D-04). `uptime24h` sengaja tetap `number` (bukan
## dibungkus kutip) agar sama dengan kontrak frontend; nilainya `-1.0` saat belum
## ada data. Kunci objek tidak mengikat urutan — harness memakai `jq -S`.

import std/[json, options, strutils]

import repository
import service

proc jstr(s: string): string = escapeJson(s)

proc jstrOrNull(s: Option[string]): string =
  if s.isSome: escapeJson(s.get) else: "null"

proc jintOrNull(i: Option[int]): string =
  if i.isSome: $i.get else: "null"

proc jbool(b: bool): string =
  if b: "true" else: "false"

proc jboolOrNull(b: Option[bool]): string =
  if b.isSome: jbool(b.get) else: "null"

proc renderRows(rows: seq[string]): string =
  ## Bungkus deretan JSON yang sudah dirender menjadi satu array JSON.
  "[" & rows.join(",") & "]"

proc renderMonitor*(m: Monitor): string =
  ## `push` = turunan `kind` (parity getter `Monitor.isPush()` yang ikut
  ## diserialisasi Jackson di golden `monitors_raw`/`monitors_create`).
  "{" &
    "\"id\":" & $m.id & "," &
    "\"name\":" & jstr(m.name) & "," &
    "\"url\":" & jstr(m.url) & "," &
    "\"kind\":" & jstr(m.kind) & "," &
    "\"intervalSec\":" & $m.intervalSec & "," &
    "\"active\":" & jbool(m.active) & "," &
    "\"createdAt\":" & jstr(m.createdAt) & "," &
    "\"push\":" & jbool(m.kind == "push") &
    "}"

proc renderMonitors*(ms: openArray[Monitor]): string =
  var parts = newSeq[string](ms.len)
  for i, m in ms:
    parts[i] = renderMonitor(m)
  renderRows(parts)

proc renderStatus*(s: MonitorStatus): string =
  "{" &
    "\"id\":" & $s.id & "," &
    "\"name\":" & jstr(s.name) & "," &
    "\"url\":" & jstr(s.url) & "," &
    "\"kind\":" & jstr(s.kind) & "," &
    "\"active\":" & jbool(s.active) & "," &
    "\"up\":" & jboolOrNull(s.up) & "," &
    "\"statusCode\":" & jintOrNull(s.statusCode) & "," &
    "\"latencyMs\":" & jintOrNull(s.latencyMs) & "," &
    "\"checkedAt\":" & jstrOrNull(s.checkedAt) & "," &
    "\"uptime24h\":" & $s.uptime24h & "," &
    "\"pushToken\":" & jstrOrNull(s.pushToken) &
    "}"

proc renderStatuses*(ss: openArray[MonitorStatus]): string =
  var parts = newSeq[string](ss.len)
  for i, s in ss:
    parts[i] = renderStatus(s)
  renderRows(parts)

proc renderIncident*(i: Incident): string =
  "{" &
    "\"id\":" & $i.id & "," &
    "\"monitorId\":" & $i.monitorId & "," &
    "\"monitorName\":" & jstr(i.monitorName) & "," &
    "\"startedAt\":" & jstr(i.startedAt) & "," &
    "\"resolvedAt\":" & jstrOrNull(i.resolvedAt) & "," &
    "\"cause\":" & jstrOrNull(i.cause) &
    "}"

proc renderIncidents*(xs: openArray[Incident]): string =
  var parts = newSeq[string](xs.len)
  for i, inc in xs:
    parts[i] = renderIncident(inc)
  renderRows(parts)
