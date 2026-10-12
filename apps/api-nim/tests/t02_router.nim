## N02 — router: pencocokan rute (unit) dan perilaku HTTP (integrasi).
##
## Sengaja mendaftarkan rutenya sendiri di sini, bukan memakai `routes/`
## milik modul lain, supaya test ini tidak ikut merah hanya karena modul lain
## sedang dikerjakan paralel.
##
## Catatan: `check` dari std/unittest tidak bisa dipakai di dalam prosedur
## `{.async.}` (template `quote`-nya bertabrakan dengan transformasi async),
## karena itu hasil request ditampung dulu lalu di-`check` di luar.

import std/[unittest, asyncdispatch, asyncnet, httpclient, json, strutils, tables]

import ../src/http

const TestPort = 18768

proc pingHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.json(Http200, %*{"service": "fond-api", "status": "ok"})

proc clientHandler(ctx: Ctx): Future[void] {.async, gcsafe.} =
  await ctx.json(Http200, %*{"id": parseInt(ctx.params["id"])})

proc registerTestRoutes() =
  get("/api/ping", pingHandler)
  get("/api/clients/{id}", clientHandler)

suite "matchRoute (unit)":
  test "path identik cocok":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/api/ping"), splitPath("/api/ping"), p)

  test "trailing slash TIDAK cocok":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/ping/"), p)

  test "root saja":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/"), splitPath("/"), p)
    check not matchRoute(splitPath("/api/ping"), splitPath("/"), p)

  test "path param terisi":
    var p = initTable[string, string]()
    check matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients/42"), p)
    check p["id"] == "42"

  test "segmen kosong bukan param yang sah":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients//"), p)

  test "jumlah segmen beda":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/ping/extra"), p)
    check not matchRoute(splitPath("/api/clients/{id}"), splitPath("/api/clients"), p)

  test "literal beda":
    var p = initTable[string, string]()
    check not matchRoute(splitPath("/api/ping"), splitPath("/api/pings"), p)

suite "router (integrasi)":
  test "200 / 404 / 405 / trailing slash / path param":
    registerTestRoutes()
    asyncCheck start(TestPort)

    var
      pingCode = 0
      pingBody = ""
      notFoundCode = 0
      notFoundBodyLen = -1
      trailingCode = 0
      methodCode = 0
      allowHeader = ""
      paramCode = 0
      paramBody = ""

    proc skenario() {.async.} =
      let client = newAsyncHttpClient()
      let base = "http://127.0.0.1:" & $TestPort

      # Tunggu server siap (bind + accept), maksimal ~2 detik.
      for _ in 0 ..< 40:
        try:
          let r = await client.get(base & "/api/ping")
          pingCode = ord(r.code)
          pingBody = await r.body
          break
        except CatchableError:
          await sleepAsync(50)

      let nf = await client.get(base & "/api/tidak-ada")
      notFoundCode = ord(nf.code)
      notFoundBodyLen = (await nf.body).len

      let ts = await client.get(base & "/api/ping/")
      trailingCode = ord(ts.code)

      let na = await client.post(base & "/api/ping", "")
      methodCode = ord(na.code)
      allowHeader = na.headers["allow"]

      let pm = await client.get(base & "/api/clients/42")
      paramCode = ord(pm.code)
      paramBody = await pm.body

      client.close()

    waitFor skenario()

    check pingCode == 200
    check pingBody == """{"service":"fond-api","status":"ok"}"""
    check notFoundCode == 404
    check notFoundBodyLen == 0
    check trailingCode == 404
    check methodCode == 405
    check allowHeader == "GET"
    check paramCode == 200
    check paramBody == """{"id":42}"""

  test "POST tanpa Content-Length sampai ke router (bukan 411, patch D-15)":
    # `httpclient` selalu mengirim `Content-Length: 0`, jadi kasus ini hanya bisa
    # diuji dengan soket mentah. Server sudah dijalankan test di atas (urutan
    # test dalam satu berkas berurutan), jadi di sini cukup mengirim request.
    var statusLine = ""

    proc kirimMentah() {.async.} =
      let sock = newAsyncSocket()
      await sock.connect("127.0.0.1", Port(TestPort))
      await sock.send("POST /api/ping HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
        "Connection: close\r\n\r\n")
      statusLine = (await sock.recv(4096)).split("\r\n")[0]
      sock.close()

    waitFor kirimMentah()
    # Yang penting: request sampai ke router (405 karena /api/ping hanya GET).
    # Versi stdlib menjawab 411 sebelum router sempat jalan.
    check statusLine == "HTTP/1.1 405 Method Not Allowed"
