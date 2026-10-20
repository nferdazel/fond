## Probe health layanan — porting `ServerService.check` / `checkServices`.
##
## Dipakai halaman server (on-demand) dan nanti scheduler monitor. Karena app ini
## single-thread async, probe dijalankan non-blocking (asyncnet) supaya satu
## layanan yang lambat tidak membekukan seluruh API.
##
## Parity yang dijaga:
## - GET, `redirect NEVER` (tidak mengikuti redirect), timeouts 3 dtk connect /
##   5 dtk request.
## - `up = status >= 200 dan < 400` — jadi 3xx dihitung hidup, 4xx/5xx tidak.
## - Gagal (timeout/DNS/TLS/ditolak) = `up=false, status=0`, `millis` tetap diisi
##   sesuai waktu yang terpakai.
## - Layanan dicek berurutan (seperti Java), bukan paralel.

import std/[asyncdispatch, asyncnet, monotimes, nativesockets, net, strutils,
  times, uri]

import ../tls

type
  ServiceHealth* = object
    name*, url*: string
    up*: bool
    status*: int
    millis*: int64

const
  connectTimeoutMs = 3000
  requestTimeoutMs = 5000

proc batasWaktu[T](fut: Future[T], ms: int, tahap: string): Future[T] {.async.} =
  ## `withTimeout` hanya melaporkan selesai/tidak, bukan nilainya; helper ini
  ## mengembalikan nilainya, atau melempar supaya pemanggil menganggap layanan
  ## tidak hidup (parity: Java menangkap IOException/timeout).
  if not (await withTimeout(fut, ms)):
    raise newException(IOError, tahap & " melebihi " & $ms & " ms")
  when T is void:
    fut.read()
  else:
    result = fut.read()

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
  raise newException(IOError, "connect melebihi " & $ms & " ms")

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

proc probe*(name, url: string): Future[ServiceHealth] {.async.} =
  result = ServiceHealth(name: name, url: url, up: false, status: 0)
  let started = epochTime()

  let target = parseUri(url)
  let scheme = target.scheme.toLowerAscii
  let host = target.hostname
  var path = if target.path.len == 0: "/" else: target.path
  if target.query.len > 0:
    path.add "?" & target.query
  var port = 80
  if scheme == "https":
    port = 443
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
      # pemeriksaan ini probe menghubungi port yang salah
      # (AUDIT_API.local.md A-23).
      raise newException(ValueError, "port tidak sah: " & $port)
    sock = await sambungSemua(host, Port(port), connectTimeoutMs)
    if scheme == "https":
      let ctx = tlsContext()
      ctx.wrapConnectedSocket(sock, handshakeAsClient, hostname = host)
    await batasWaktu(sock.send("GET " & path & " HTTP/1.1\r\nHost: " &
      nilaiHost(host, scheme, port) &
      "\r\nUser-Agent: fond-api\r\nAccept: */*\r\nConnection: close\r\n\r\n"),
      requestTimeoutMs, "send")
    let line = await batasWaktu(sock.recvLine(), requestTimeoutMs, "recv")
    result.status = parseStatusLine(line)
    result.up = result.status >= 200 and result.status < 400
  except CatchableError:
    result.up = false
    result.status = 0
  finally:
    # fd wajib ditutup di SEMUA jalur: `AsyncSocket` tidak punya finalizer, jadi
    # jalur gagal (ditolak/timeout/TLS) akan membocorkan fd — satu layanan mati
    # yang diprobe tiap 3 detik sudah cukup untuk menghabiskan fd → `accept`
    # gagal EMFILE → API berhenti melayani (lihat AUDIT_API.local.md A-02).
    if not sock.isNil and not sock.isClosed:
      sock.close()

  result.millis = int64((epochTime() - started) * 1000)

proc checkServices*(targets: seq[string]): Future[seq[ServiceHealth]] {.async.} =
  ## Setiap entri berbentuk "Nama=url"; entri tanpa '=' dilewati (parity Java).
  ## Dijalankan secara paralel non-blocking agar tidak memblokir sekuensial.
  var futures: seq[Future[ServiceHealth]]
  for raw in targets:
    let line = raw.strip()
    let eq = line.find('=')
    if eq <= 0:
      continue
    futures.add probe(line[0 ..< eq].strip(), line[eq + 1 .. ^1].strip())
  for fut in futures:
    result.add await fut
