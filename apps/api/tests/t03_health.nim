## Integration test health (N03): server sungguhan di port acak, lalu respons
## `/q/health/live` dibandingkan dengan capture produksi.
##
## Capture: `ssh sachiel@43.133.148.191 'curl -s -i http://127.0.0.1:8099/q/health/live'`
## tanggal 2026-10-12 (content-length: 45).
##
## HTTP/1.1 200 OK
## content-type: application/json; charset=UTF-8
## cache-control: no-store
## content-length: 45
##
## {
##     "status": "UP",
##     "checks": [
##     ]
## }
## offline: no database, no network

import std/[unittest, asyncdispatch, httpclient, net, strutils]

import ../src/http
import ../src/routes/health

const
  prodLiveBody = "{\n    \"status\": \"UP\",\n    \"checks\": [\n    ]\n}"
  prodLiveContentType = "application/json; charset=UTF-8"

proc freePort(start: int): int =
  ## Cari port yang bebas dengan mencoba bind di 127.0.0.1.
  for p in start .. start + 50:
    let s = newSocket()
    try:
      s.bindAddr(Port(p), "127.0.0.1")
      s.close()
      return p
    except CatchableError:
      s.close()
  raise newException(IOError, "tidak ada port bebas untuk test")

suite "health":
  test "/q/health/live sama dengan produksi":
    let port = freePort(18766)
    registerRoutes()
    asyncCheck start(port)

    proc probe(): Future[tuple[code: int, ctype: string, body: string]] {.async.} =
      await sleepAsync(300) # beri kesempatan server bind + listen
      let client = newAsyncHttpClient()
      let resp = await client.get("http://127.0.0.1:" & $port & "/q/health/live")
      result = (resp.code.int, resp.headers["content-type"], await resp.body)
      client.close()

    let got = waitFor probe()
    check got.code == 200
    check got.ctype == prodLiveContentType
    check got.body.len == 45
    check got.body == prodLiveBody
