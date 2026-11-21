## Test N21: stream metrik SSE (`GET /api/server/stream`).
##
## SSE tidak pernah "selesai" selama klien tersambung, jadi tidak bisa masuk
## capture golden (curl menggantung). Diuji di sini dengan soket mentah, meniru
## cara klien sebenarnya bekerja (`apps/web/src/lib/server.ts`: EventSource +
## `addEventListener('metrics')` + `JSON.parse(ev.data)`).
##
## Soket klien WAJIB `buffered = false`: pada soket buffered, `recv(size)` baru
## kembali setelah `size` byte terkumpul (lihat dokumentasi asyncnet), sehingga
## pembacaan bingkai SSE yang kecil akan menggantung sampai batas waktu.
## Ini juga berlaku untuk soket server — lihat catatan di `src/http.nim`.
## offline: no database, no network

import std/[asyncdispatch, asyncnet, json, net, strutils, unittest]

import ../src/config
import ../src/http
import ../src/server/[status, stream]
import ./helpers

const TestPort = 18769
const batasTerima = 5000

proc terima(sock: AsyncSocket, ms: int): Future[string] {.async.} =
  ## Baca satu bingkai dengan batas waktu, supaya kegagalan muncul sebagai
  ## check yang gagal — bukan test yang menggantung.
  let fut = sock.recv(8192)
  if await withTimeout(fut, ms):
    return fut.read()
  ""

proc ambilData(frames: string): JsonNode =
  ## Ambil JSON dari baris `data: ...` bingkai SSE.
  for baris in frames.splitLines():
    if baris.startsWith("data: "):
      return parseJson(baris[6 .. ^1])
  newJNull()

proc bukaKlien(): Future[AsyncSocket] {.async.} =
  let sock = newAsyncSocket(buffered = false)
  await sock.connect("127.0.0.1", Port(TestPort))
  await sock.send("GET /api/server/stream HTTP/1.1\r\nHost: 127.0.0.1\r\n" &
    "Accept: text/event-stream\r\n\r\n")
  sock

proc testCfg(): Config =
  var host, port, user, password: string
  testDbEnv(host, port, user, password)
  ## Khusus berkas ini: `streamSeconds: 1` + layanan uji menunjuk server sendiri —
  ## sengaja TIDAK memakai `helpers.testCfg` yang polos (audit A-44).
  Config(profile: "dev", port: 0, dbHost: host, dbPort: parseInt(port),
    dbName: "fond_server21", dbUser: user, dbPassword: password,
    cookieSecure: false, procDir: "/tidak-ada", hostRoot: "/tidak-ada",
    streamSeconds: 1,
    # Ditujukan ke server test ini sendiri: cukup untuk menguji BENTUK, tanpa
    # jaringan luar (path itu tidak terdaftar -> 404, dan itu tidak masalah).
    serverServices: "stub=http://127.0.0.1:" & $TestPort & "/api/ping")

suite "stream SSE":
  test "dua klien menerima event 'metrics' berisi host/services/at":
    get("/api/server/stream", proc (ctx: Ctx) {.async, gcsafe.} =
      await handleStream(ctx))

    var
      headerFrame = ""
      event1 = ""
      event2 = ""
      saatTersambung = -1
      saatPutus = -1

    proc skenario() {.async.} =
      asyncCheck start(TestPort)
      await sleepAsync(200)
      startStreamer(testCfg())

      let c1 = await bukaKlien()
      let c2 = await bukaKlien()

      # Pendaftaran klien terjadi di tugas masing-masing koneksi, jadi tunggu
      # sampai keduanya terdaftar sebelum memeriksa jumlah.
      var tunggu = 0
      while subscriberCount() < 2 and tunggu < 50:
        await sleepAsync(100)
        inc tunggu
      saatTersambung = subscriberCount()

      headerFrame = await terima(c1, batasTerima)   # header terkirim langsung
      event1 = await terima(c1, batasTerima)        # event dari publisher
      event2 = await terima(c2, batasTerima)

      c1.close()
      c2.close()
      # Klien yang putus dibuang publisher. Pembuangannya bisa lewat kegagalan
      # kirim atau lewat batas waktu kirim (5 dtk, sama seperti Java), jadi beri
      # waktu sampai ~12 dtk.
      var t = 0
      while subscriberCount() > 0 and t < 120:
        await sleepAsync(100)
        inc t
      saatPutus = subscriberCount()

    let selesai = waitFor withTimeout(skenario(), 30000)
    check selesai                                  # bukan sekadar menggantung

    check headerFrame.startsWith("HTTP/1.1 200 OK")
    check "content-type: text/event-stream" in headerFrame.toLowerAscii
    check saatTersambung == 2

    check "event: metrics" in event1
    let data1 = ambilData(event1)
    check data1.kind == JObject
    if data1.kind == JObject:
      check data1.hasKey("host")
      check data1.hasKey("services")
      check data1.hasKey("at")
      check data1["host"].hasKey("diskFreeBytes")
      check data1["services"].len == 1
      check data1["services"][0]["name"].getStr == "stub"

    # Klien kedua menerima event yang sama (satu hitung, disiarkan ke semua).
    check "event: metrics" in event2
    check ambilData(event2).kind == JObject

    # Klien yang putus dibuang, bukan menumpuk selamanya.
    check saatPutus == 0

  test "langganan di atas batas dijawab 503, bukan menahan slot koneksi":
    startStreamer(testCfg())
    var kode = 0
    proc skenario() {.async.} =
      # Isi kuota dengan soket yang tidak pernah membaca balasan.
      var socks = newSeq[AsyncSocket]()
      for _ in 0 ..< maxSubscribers:
        socks.add(await bukaKlien())
      var tunggu = 0
      while subscriberCount() < maxSubscribers and tunggu < 100:
        await sleepAsync(50)
        inc tunggu
      let lebih = await bukaKlien()
      let fut = lebih.recv(512)
      if await withTimeout(fut, 5000):
        kode = parseInt(fut.read().split("\r\n")[0].split(' ')[1])
      if not lebih.isClosed:
        lebih.close()
      for s in socks:
        if not s.isClosed:
          s.close()
    let selesai = waitFor withTimeout(skenario(), 30000)
    check selesai
    check kode == 503

