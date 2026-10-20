## Klien HTTP async kecil untuk kebutuhan monitor (N24): probe HTTP, notifikasi
## Telegram, dan ping watchdog.
##
## **Kenapa tidak `std/httpclient`.** Pustaka itu sinkron/memblokir: satu
## panggilan jaringan yang lambat (timeout 8 dtk) akan membekukan SELURUH API,
## karena proses ini single-thread async. Ini juga alasan Java menaruh I/O
## jaringan di luar transaksi DB.
##
## **Kenapa tidak memakai `server/probe.nim`.** Modul itu milik halaman Server
## (timeout 3s/5s, hanya butuh status, tanpa badan respons). Monitor butuh
## 5s/8s seperti Java dan kadang butuh badan respons untuk log kegagalan
## (mis. pesan dari Telegram).
##
## Soket klien `buffered = false`: pada soket buffered, data yang dikirim bisa
## mengendap di buffer ruang-pengguna (lihat catatan di `src/http.nim`).

import std/[asyncdispatch, asyncnet, monotimes, nativesockets, net, strutils,
  times, uri]

import ../tls

type
  HasilHttp* = object
    code*: int      ## 0 = tidak sampai balasan (koneksi/TLS/waktu habis)
    body*: string   ## badan respons apa adanya (tanpa kepala)
    error*: string  ## pesan kegagalan transport; "" bila tidak ada

const
  maxBadanRespons* = 256 * 1024
    ## Batas badan respons. Badan tidak pernah diurai (Java juga membuangnya:
    ## `BodyHandlers.discarding()`), hanya dipakai untuk pesan kegagalan seperti
    ## balasan Telegram. Tanpa batas ini, target yang mengalirkan data besar
    ## menahan memori tanpa perlu.

proc batasWaktu[T](fut: Future[T], ms: int, tahap: string): Future[T] {.async.} =
  ## `withTimeout` hanya melaporkan selesai/tidak, bukan nilainya (pola sama
  ## dengan `server/probe.nim`).
  if not (await withTimeout(fut, ms)):
    raise newException(TimeoutError, tahap & " melewati " & $ms & " ms")
  fut.read()

proc nilaiHost(host, scheme: string, port: int): string =
  ## Nilai kepala `Host`. Port non-standar WAJIB disertakan: vhost berbasis nama
  ## dapat menjawab 404 bila portnya hilang, sehingga `https://host:8443` yang
  ## hidup terlihat DOWN. Literal IPv6 diberi tanda kurung sesuai RFC 3986
  ## (AUDIT_API.local.md A-24).
  result = if host.contains(':'): "[" & host & "]" else: host
  let portStandar = (scheme == "https" and port == 443) or
    (scheme != "https" and port == 80)
  if not portStandar:
    result.add ":" & $port

proc sambungSemua(host: string, port: Port, ms: int): Future[AsyncSocket] {.async.} =
  ## Resolusi `AF_UNSPEC` lalu coba tiap alamat sampai satu tersambung — IPv4
  ## maupun IPv6. `newAsyncSocket()`/`getAddrInfo(..., AF_INET)` bawaan membuang
  ## AAAA, jadi host IPv6-only selalu DOWN (AUDIT_API.local.md A-25). Deadline
  ## `ms` berlaku untuk TOTAL percobaan, bukan per alamat.
  ##
  ## Risiko diketahui (AUDIT_API.local.md A-26): `getAddrInfo` di bawah berjalan
  ## sinkron, SEBELUM `batasWaktu`/`withTimeout` berlaku; resolver DNS yang
  ## menggantung akan membekukan event loop. Tidak bisa dibatasi tanpa dependency
  ## tambahan.
  let alamat = getAddrInfo(host, port, AF_UNSPEC)
  defer: freeAddrInfo(alamat)
  let batas = getMonoTime() + initDuration(milliseconds = ms)
  var terakhir: ref CatchableError = nil
  var ai = alamat
  while ai != nil:
    let sisa = int((batas - getMonoTime()).inMilliseconds)
    if sisa <= 0:
      break
    # getAddrInfo (hints AF_UNSPEC) hanya menghasilkan AF_INET/AF_INET6, dan
    # `cint(AF_INET6)` sama dengan konstanta native di platform yang didukung.
    let dom = if ai.ai_family == cint(AF_INET6): AF_INET6 else: AF_INET
    var sock = newAsyncSocket(dom, buffered = false)
    try:
      await batasWaktu(sock.connect(getAddrString(ai.ai_addr), port), sisa,
        "connect")
      return sock
    except CatchableError as e:
      terakhir = e
      if not sock.isClosed:
        sock.close()
    ai = ai.ai_next
  if terakhir != nil:
    raise terakhir
  raise newException(TimeoutError, "connect melewati " & $ms & " ms")

proc parseStatusLine(line: string): int =
  ## "HTTP/1.1 200 OK" -> 200; bentuk tak dikenal -> 0.
  let parts = line.splitWhitespace()
  if parts.len >= 2:
    try:
      parseInt(parts[1])
    except ValueError:
      0
  else:
    0

proc mintaAsync*(metode, url: string, body = "", connectMs = 5000,
    requestMs = 15000): Future[HasilHttp] {.async.} =
  ## Satu permintaan HTTP/1.1 tanpa keep-alive (`Connection: close`).
  ## Redirect TIDAK diikuti — sama seperti probe Java (`Redirect.NEVER`).
  let target = parseUri(url)
  let scheme = target.scheme.toLowerAscii
  let host = target.hostname
  var path = if target.path.len == 0: "/" else: target.path
  if target.query.len > 0:
    path.add "?" & target.query
  var port = if scheme == "https": 443 else: 80
  if target.port.len > 0:
    try:
      port = parseInt(target.port)
    except ValueError:
      discard

  var sock: AsyncSocket = nil
  try:
    if host.len == 0:
      raise newException(ValueError, "url tanpa host")
    if port < 1 or port > 65535:
      # `Port(x)` Nim memotong modulo 65536 (99999 -> 34463), jadi tanpa
      # pemeriksaan ini monitor memeriksa port yang salah
      # (AUDIT_API.local.md A-23).
      raise newException(ValueError, "port tidak sah: " & $port)
    sock = await sambungSemua(host, Port(port), connectMs)
    if scheme == "https":
      let ctx = tlsContext()
      ctx.wrapConnectedSocket(sock, handshakeAsClient, hostname = host)

    var kepala = metode & " " & path & " HTTP/1.1\r\nHost: " &
      nilaiHost(host, scheme, port) & "\r\n" &
      "User-Agent: fond-api\r\nAccept: */*\r\nConnection: close\r\n"
    if body.len > 0:
      kepala.add "Content-Type: application/json\r\nContent-Length: " &
        $body.len & "\r\n"
    kepala.add "\r\n"
    await batasWaktu(sock.send(kepala & body), requestMs, "send")

    let status = await batasWaktu(sock.recvLine(), requestMs, "recv")
    result.code = parseStatusLine(status)

    # Badan dibaca sampai EOF (kita meminta Connection: close), dengan dua
    # pengaman: deadline **total** dan batas ukuran. `batasWaktu` di bawah hanya
    # timeout per potongan, jadi tanpa deadline total sebuah target yang
    # mengalirkan data pelan terus-menerus menahan loop ini — dan seluruh putaran
    # scheduler — tanpa batas. Java setara: timeout request 8 dtk (gagal) +
    # badan dibuang (tidak pernah gagal karena ukuran).
    let selesai = getMonoTime() + initDuration(milliseconds = requestMs)
    var mentah = ""
    while true:
      let sisa = int((selesai - getMonoTime()).inMilliseconds)
      if sisa <= 0:
        raise newException(TimeoutError,
          "badan respons melewati " & $requestMs & " ms")
      let potongan = await batasWaktu(sock.recv(4096), sisa, "recv")
      if potongan.len == 0:
        break
      mentah.add potongan
      if mentah.len > maxBadanRespons:
        # Status sudah didapat; berhenti membaca (Java juga membuang badan).
        break
    let akhir = mentah.find("\r\n\r\n")
    if akhir >= 0:
      result.body = mentah[akhir + 4 .. ^1]
    else:
      result.body = mentah
  except CatchableError as e:
    result.code = 0
    result.error = e.msg
  finally:
    if not sock.isNil and not sock.isClosed:
      sock.close()
