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

import std/[asyncdispatch, asyncnet, net, strutils, times, uri]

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
    sock = newAsyncSocket()
    await batasWaktu(sock.connect(host, Port(port)), connectTimeoutMs, "connect")
    if scheme == "https":
      let ctx = tlsContext()
      ctx.wrapConnectedSocket(sock, handshakeAsClient, hostname = host)
    await batasWaktu(sock.send("GET " & path & " HTTP/1.1\r\nHost: " & host &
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
  for raw in targets:
    let line = raw.strip()
    let eq = line.find('=')
    if eq <= 0:
      continue
    result.add await probe(line[0 ..< eq].strip(), line[eq + 1 .. ^1].strip())
