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

import std/[asyncdispatch, asyncnet, json, nativesockets, net, posix, strutils,
  times, unittest]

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

proc bukaKlienPasif(): Future[AsyncSocket] {.async.} =
  ## Klien yang TIDAK pernah membaca balasan. Buffer terimanya dikecilkan
  ## sebelum `connect`, supaya buffer kirim server penuh setelah beberapa
  ## bingkai saja — tanpa itu, autotuning TCP bisa menyerap megabyte dan
  ## pengujian eviksi butuh ribuan putaran.
  let sock = newAsyncSocket(buffered = false)
  try:
    sock.getFd().setSockOptInt(int(SOL_SOCKET), int(SO_RCVBUF), 2048)
  except CatchableError:
    discard # batas ukur hanya mempercepat; eviksi tetap diuji tanpanya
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

var serverSiap = false
proc pastikanServer() =
  ## Server dinyalakan SEKALI per proses: `start()` tidak pernah selesai, dan
  ## memanggilnya dua kali mengikat port yang sama -> EADDRINUSE. Test eviksi
  ## ditaruh paling awal di suite karena ia menyiarkan putaran sendiri; kalau
  ## `startStreamer` dari test lain sudah jalan, publisher latar itu ikut
  ## mengisi buffer dan pengukuran jadi tidak bisa dipertanggungjawabkan.
  if not serverSiap:
    serverSiap = true
    asyncCheck start(TestPort)

suite "stream SSE":
  test "klien yang berhenti membaca dibuang lewat batas waktu kirim, tanpa menahan klien lain":
    ## Beda dengan test berikutnya: soket klien di sini TETAP TERBUKA dan hanya
    ## berhenti membaca. Satu-satunya jalan keluarnya `sendTimeoutMs` di
    ## `server/stream.nim`: `kirim` menyerah, `broadcastOnce` memanggil
    ## `removeSubscriber`. Hapus jalur itu dan klien macet menempati slot
    ## `koneksiAktif` selamanya.
    ##
    ## Urutan sengaja begini: tiga klien macet didaftarkan LEBIH DULU, klien yang
    ## membaca terakhir. Pada kode lama (`await kirim` di dalam loop) klien
    ## terakhir itu baru menerima bingkai setelah 3 x 5 dtk = 15 dtk. Sekarang
    ## semua kiriman dimulai bersamaan, jadi bingkainya tiba hampir seketika
    ## meski putaran itu baru berakhir 5 dtk kemudian. Itu yang diperiksa: ada
    ## bingkai yang tiba di jendela awal putaran yang macet.
    ##
    ## Test ini sengaja TIDAK memakai `startStreamer`: putaran disiarkan manual
    ## supaya tidak ada publisher latar dari test lain yang ikut mengisi buffer.
    get("/api/server/stream", proc (ctx: Ctx) {.async, gcsafe.} =
      await handleStream(ctx))

    let cfg = testCfg()
    const
      maksPutaran = 6000
      batasLambat = 4000 # ms; putaran yang lebih lambat dari ini = kena timeout

    var
      terdaftar = -1
      totalPutaran = 0
      sisaSubscriber = -1
      jumlahDibuang = 0
      durasiLambat = 0.0
      bingkaiAwalPutaranLambat = false
      maksCelah = 0.0

    proc skenario() {.async.} =
      pastikanServer()
      await sleepAsync(200)

      var macet: seq[AsyncSocket]
      for _ in 0 ..< 3:
        macet.add(await bukaKlienPasif())
      let normal = await bukaKlien()

      var tunggu = 0
      while subscriberCount() < 4 and tunggu < 100:
        await sleepAsync(50)
        inc tunggu
      terdaftar = subscriberCount()

      # Pembaca klien sehat: catat kapan tiap bingkai tiba.
      var
        kedatangan: seq[float] = @[]
        bacaSelesai = false
      proc baca() {.async.} =
        try:
          while not bacaSelesai:
            let fut = normal.recv(8192)
            if not await withTimeout(fut, 5000):
              continue
            let d = fut.read()
            if d.len == 0:
              break
            let sekarang = epochTime()
            for _ in 0 ..< d.count("event: metrics"):
              kedatangan.add sekarang
        except CatchableError:
          discard
      asyncCheck baca()

      # Isi buffer kirim server sampai klien macet kena batas waktu. Jeda kecil
      # memberi pembaca klien sehat waktu menguras, jadi yang macet benar-benar
      # hanya tiga klien pasif.
      var
        putaran = 0
        awalLambat = 0.0
        batasWaktu = epochTime() + 60.0
      while subscriberCount() > 1 and putaran < maksPutaran and
          epochTime() < batasWaktu:
        let mulai = epochTime()
        discard await broadcastOnce(cfg)
        let durasi = epochTime() - mulai
        inc putaran
        if durasi * 1000.0 >= batasLambat.float and awalLambat == 0.0:
          awalLambat = mulai
          durasiLambat = durasi
        await sleepAsync(2)
      totalPutaran = putaran
      sisaSubscriber = subscriberCount()
      jumlahDibuang = terdaftar - sisaSubscriber

      # Bingkai klien sehat tiba di detik-detik awal putaran yang macet.
      if awalLambat > 0.0:
        for a in kedatangan:
          if a > awalLambat and a < awalLambat + 2.0:
            bingkaiAwalPutaranLambat = true
      # Celah antar-bingkai terbesar: harus jauh di bawah 3 x timeout.
      var sebelumnya = 0.0
      for a in kedatangan:
        if sebelumnya > 0.0 and a - sebelumnya > maksCelah:
          maksCelah = a - sebelumnya
        sebelumnya = a

      bacaSelesai = true
      for s in macet:
        if not s.isClosed:
          s.close()
      if not normal.isClosed:
        normal.close()

    let selesai = waitFor withTimeout(skenario(), 180000)
    check selesai
    check terdaftar == 4

    # Buffer benar-benar penuh: loop berhenti karena klien macet dibuang, bukan
    # karena kehabisan putaran. Kalau OS menyerap semuanya, test gagal terang.
    check totalPutaran < maksPutaran
    # Ada putaran yang memang menghabiskan waktu sebesar batas kirim.
    check durasiLambat * 1000.0 >= batasLambat.float
    check durasiLambat * 1000.0 <= sendTimeoutMs.float + 3000.0
    # Klien macet pergi, klien yang membaca tinggal.
    check jumlahDibuang >= 1
    check sisaSubscriber == 1
    # Bukti "tidak menahan yang lain": bingkai tetap tiba di awal putaran macet,
    # dan celah antar-bingkai tidak pernah mendekati 3 x 5 dtk.
    check bingkaiAwalPutaranLambat
    check maksCelah < 10.0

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
      pastikanServer()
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

