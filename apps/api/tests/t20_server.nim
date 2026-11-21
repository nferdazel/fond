## Test N20: metrik host, probe layanan, dan bentuk respons `/api/server/status`.
##
## Mandiri: tidak butuh database (modul server tidak menyentuh DB) dan tidak
## butuh jaringan luar — semua probe diarahkan ke server stub lokal di 127.0.0.1.
## offline: no database, no network

import std/[asyncdispatch, asyncnet, json, nativesockets, os, strutils, tables,
  unittest]

import ../src/config
import ../src/http
import ../src/server/metrics
import ../src/server/probe
import ../src/server/status
import ../src/tls
import ./helpers

const
  stubPort = 8095
  ipv6Port = 18780   ## bukan 8097 (dipakai app/agen lain saat suite paralel; A-49)

var hostTerakhir = ""
  ## Kepala `Host` yang diterima stub terakhir (uji A-24).

proc jumlahFd(): int =
  ## Cacah fd proses ini (macOS `/dev/fd`, Linux `/proc/self/fd`). Dipakai
  ## membuktikan probe yang gagal tidak membocorkan fd: `AsyncSocket` tidak punya
  ## finalizer, jadi jalur gagal wajib menutup sendiri (AUDIT_API.local.md A-02).
  let dir =
    when defined(macosx): "/dev/fd"
    else: "/proc/self/fd"
  for _ in walkDir(dir):
    inc result

# ── server stub untuk probe ──────────────────────────────────────────────────

proc teksHeader(): HttpHeaders =
  newHttpHeaders({"Content-Type": "text/plain"})

proc daftarkanStub() =
  ## Stub memakai server kita sendiri (bukan std/asynchttpserver): sekaligus
  ## membuktikan jalur respons 2xx/3xx/4xx/5xx benar.
  get("/ok", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http200, "stub", teksHeader()))
  get("/catat-host", proc (ctx: Ctx) {.async, gcsafe.} =
    # Balas 200 sambil mencatat kepala Host yang diterima (uji A-24).
    # `HttpHeaderValues` punya converter ke `string` (nilai pertama).
    {.cast(gcsafe).}:
      hostTerakhir = ctx.req.headers["host"]
    await ctx.req.respond(Http200, "stub", teksHeader()))
  get("/pindah", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http302, "", newHttpHeaders({"Location": "/ok"})))
  get("/tidak-ada", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http404, "stub", teksHeader()))
  get("/boom", proc (ctx: Ctx) {.async, gcsafe.} =
    await ctx.req.respond(Http500, "stub", teksHeader()))

var stubStarted = false

proc ensureStub() =
  ## Nyalakan stub sekali saja; tiap test yang butuh memanggil ini sendiri
  ## sehingga tidak ada ketergantungan urutan test (A-49). `start` menjalankan
  ## bind/listen sinkron sampai `await accept` pertama, jadi soket siap setelah
  ## pemanggilan ini.
  if stubStarted:
    return
  stubStarted = true
  daftarkanStub()
  asyncCheck start(stubPort)

# ── responder mentah (bukan server kita) ─────────────────────────────────────

var diterima = 0

proc hitungKoneksi(srv: AsyncSocket) {.async.} =
  ## Terima lalu tutup; hanya mencacah koneksi (uji A-23: port tak sah harus
  ## TIDAK pernah menghubungi soket). `accept` yang gagal (mis. soket ditutup
  ## setelah test) ditelan supaya tidak mematikan proses.
  while true:
    var c: AsyncSocket
    try:
      c = await srv.accept()
    except CatchableError:
      return
    {.cast(gcsafe).}:
      inc diterima
    if not c.isClosed:
      c.close()

proc layaniIpv6(srv: AsyncSocket) {.async.} =
  ## Balas satu respons HTTP 200 minimal di loopback IPv6 (uji A-25).
  while true:
    var c: AsyncSocket
    try:
      c = await srv.accept()
    except CatchableError:
      return
    var buf = ""
    while not buf.contains("\r\n\r\n"):
      let potongan = await c.recv(1024)
      if potongan.len == 0:
        break
      buf.add potongan
    await c.send(
      "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
    if not c.isClosed:
      c.close()

proc bukaListener(host: string, port: int): AsyncSocket =
  result = newAsyncSocket(if host.contains(':'): AF_INET6 else: AF_INET,
    buffered = false)
  result.setSockOpt(OptReuseAddr, true)
  result.bindAddr(Port(port), host)
  result.listen()

proc procFixture(): string =
  ## Direktori /proc tiruan agar hasilnya deterministik.
  result = getTempDir() / "fond_proc_fixture"
  createDir(result)
  writeFile(result / "loadavg", "1.25 0.50 0.25 1/234 5678\n")
  writeFile(result / "meminfo",
    "MemTotal:       16384000 kB\nMemFree:           1024 kB\n" &
      "MemAvailable:    8192000 kB\n")

proc testCfg(): Config =
  var host, port, user, password: string
  testDbEnv(host, port, user, password)
  ## Khusus berkas ini: fixture `/proc` + daftar layanan uji — sengaja TIDAK
  ## memakai `helpers.testCfg` yang polos (audit A-44: hanya salinan identik yang
  ## dipindah).
  Config(profile: "dev", port: 0, dbHost: host, dbPort: parseInt(port),
    dbName: "fond_server20", dbUser: user, dbPassword: password,
    cookieSecure: false, procDir: procFixture(), hostRoot: "/tidak-ada",
    # Entri "tanpa-tanda-sama" harus dilewati (parity Java).
    serverServices: "stub=http://127.0.0.1:" & $stubPort & "/ok," &
      "tanpa-tanda-sama," &
      "mati=http://127.0.0.1:1/tidak-ada")

suite "metrik host":
  test "loadavg & meminfo dibaca dari direktori /proc tiruan":
    let m = readHostMetrics(procFixture(), "/tidak-ada")
    check m.load1 == 1.25
    check m.load5 == 0.50
    check m.load15 == 0.25
    check m.memTotalKb == 16384000
    check m.memAvailableKb == 8192000
    # hostRoot tidak ada -> fallback "/" (parity Java), jadi disk bukan nol.
    check m.diskTotalBytes > 0
    check m.diskFreeBytes > 0
    check m.diskFreeBytes <= m.diskTotalBytes

  test "/proc tidak ada -> nol, bukan error (halaman server tetap tampil)":
    let m = readHostMetrics("/direktori/tidak-ada", "/juga/tidak-ada")
    check m.load1 == 0.0
    check m.memTotalKb == 0
    check m.memAvailableKb == 0
    check m.diskTotalBytes > 0     # disk tetap terbaca dari "/"
    removeDir(getTempDir() / "fond_proc_fixture")

suite "probe layanan":
  test "2xx/3xx hidup, 4xx/5xx dan port mati tidak":
    ensureStub()

    var
      okUp = false
      okStatus = 0
      okMillis = -1'i64
      pindahUp = false
      missingUp = true
      missingStatus = 0
      boomUp = true
      boomStatus = 0
      matiUp = true
      matiStatus = -1

    proc skenario() {.async.} =
      let base = "http://127.0.0.1:" & $stubPort
      # Tunggu stub siap (bind + accept), maksimal ~2 detik.
      for _ in 0 ..< 40:
        let hangat = await probe("stub", base & "/ok")
        if hangat.status != 0:
          okUp = hangat.up
          okStatus = hangat.status
          okMillis = hangat.millis
          break
        await sleepAsync(50)

      pindahUp = (await probe("pindah", base & "/pindah")).up

      let tidakAda = await probe("tidak-ada", base & "/tidak-ada")
      missingUp = tidakAda.up
      missingStatus = tidakAda.status

      let boom = await probe("boom", base & "/boom")
      boomUp = boom.up
      boomStatus = boom.status

      let mati = await probe("mati", "http://127.0.0.1:1/tidak-ada")
      matiUp = mati.up
      matiStatus = mati.status

    waitFor skenario()

    check okStatus == 200
    check okUp
    check okMillis >= 0
    check pindahUp                 # 302 masuk rentang 200..399
    check not missingUp            # 404 di luar rentang
    check missingStatus == 404
    check not boomUp
    check boomStatus == 500
    check not matiUp               # koneksi ditolak
    check matiStatus == 0

  test "probe yang gagal tidak membocorkan fd (regresi A-02)":
    proc coba(n: int) {.async.} =
      for _ in 0 ..< n:
        discard await probe("mati", "http://127.0.0.1:1/tidak-ada")

    waitFor coba(1)                 # pemanasan: selector/loop sudah siap
    let sebelum = jumlahFd()
    waitFor coba(30)
    let sesudah = jumlahFd()
    # 30 probe gagal; kebocoran fd (30 berkas) pasti jauh melebihi toleransi ini.
    check sesudah <= sebelum + 2

  test "Host memuat port non-standar (regresi A-24)":
    ensureStub()
    # Port stub bukan port standar skema http, jadi Host WAJIB memuat `:port` —
    # tanpa itu vhost bisa menjawab 404 dan layanan yang hidup terlihat DOWN.
    let h = waitFor probe("catat", "http://127.0.0.1:" & $stubPort & "/catat-host")
    check h.up
    check hostTerakhir == "127.0.0.1:" & $stubPort

  test "port di luar 1..65535 ditolak, tidak dipotong (regresi A-23)":
    # Listener di port acak Q; port palsu = 65536 + Q. Bila `Port()` memotong
    # modulo 65536 (bug lama), probe akan menghubungi Q dan `diterima` > 0.
    let srv = bukaListener("127.0.0.1", 0)
    let (_, p) = srv.getLocalAddr()
    let palsu = 65536 + int(p)
    asyncCheck hitungKoneksi(srv)

    let hasil = waitFor probe("palsu", "http://127.0.0.1:" & $palsu & "/ok")
    waitFor sleepAsync(100)
    check not hasil.up
    check hasil.status == 0
    check diterima == 0             # tidak pernah menghubungi port hasil potongan
    srv.close()

  test "probe menjangkau loopback IPv6 ::1 (regresi A-25)":
    let srv = bukaListener("::1", ipv6Port)
    asyncCheck layaniIpv6(srv)
    let h = waitFor probe("ipv6", "http://[::1]:" & $ipv6Port & "/ok")
    check h.up
    check h.status == 200
    srv.close()

suite "context TLS":
  test "satu SslContext dipakai ulang lintas permintaan (regresi A-01)":
    let pertama = tlsContext()
    check not pertama.isNil
    check cast[pointer](pertama) == cast[pointer](tlsContext())

suite "respons /api/server/status":
  test "bentuk JSON + urutan layanan mengikuti konfigurasi":
    ensureStub()
    var node: JsonNode
    proc skenario() {.async.} =
      node = await statusNode(testCfg())
    waitFor skenario()

    check node.hasKey("host")
    check node.hasKey("services")

    let host = node["host"]
    for kunci in ["load1", "load5", "load15", "memTotalKb", "memAvailableKb",
        "diskTotalBytes", "diskFreeBytes"]:
      check host.hasKey(kunci)
    check host["load1"].getFloat == 1.25
    check host["memTotalKb"].getBiggestInt == 16384000

    let services = node["services"]
    check services.len == 2        # entri tanpa '=' dilewati
    check services[0]["name"].getStr == "stub"
    check services[0]["url"].getStr == "http://127.0.0.1:" & $stubPort & "/ok"
    check services[0]["up"].getBool
    check services[0]["status"].getInt == 200
    check services[1]["name"].getStr == "mati"
    check not services[1]["up"].getBool
    check services[1]["status"].getInt == 0
    for svc in services:
      check svc.hasKey("millis")
    removeDir(getTempDir() / "fond_proc_fixture")
