## Payload status server — dipakai `GET /api/server/status` DAN stream SSE
## (`/api/server/stream`), jadi duduk di paket `server` supaya tidak ada impor
## melingkar antara rute dan streamer.
##
## Bentuknya dikunci golden `server_status.200.json`:
##   {"host":{load1,load5,load15,memTotalKb,memAvailableKb,diskTotalBytes,
##            diskFreeBytes},
##    "services":[{name,url,up,status,millis}, ...]}
## Stream menambahkan `at` (epoch milidetik) seperti versi Java.

import std/[asyncdispatch, json, strutils]

import ../config
import metrics
import probe

proc statusNode*(cfg: Config): Future[JsonNode] {.async.} =
  var targets: seq[string]
  for part in cfg.serverServices.split(','):
    if part.strip().len > 0:
      targets.add part.strip()

  let health = await checkServices(targets)
  let host = readHostMetrics(cfg.procDir, cfg.hostRoot)

  var hostNode = newJObject()
  hostNode["load1"] = %host.load1
  hostNode["load5"] = %host.load5
  hostNode["load15"] = %host.load15
  hostNode["memTotalKb"] = %host.memTotalKb
  hostNode["memAvailableKb"] = %host.memAvailableKb
  hostNode["diskTotalBytes"] = %host.diskTotalBytes
  hostNode["diskFreeBytes"] = %host.diskFreeBytes

  var services = newJArray()
  for h in health:
    var item = newJObject()
    item["name"] = %h.name
    item["url"] = %h.url
    item["up"] = %h.up
    item["status"] = %h.status
    item["millis"] = %h.millis
    services.add item

  result = newJObject()
  result["host"] = hostNode
  result["services"] = services
