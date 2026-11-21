## Stream metrik server (SSE) — porting `ServerStreamResource`.
##
## Desain yang dipertahankan dari Java: **SATU publisher**. Metrik host + status
## layanan dihitung SEKALI per interval lalu disiarkan ke semua klien; kalau
## dihitung per klien, jumlah probe HTTP ke layanan publik berlipat mengikuti
## jumlah klien yang membuka halaman server.
##
## Bingkai yang dikirim harus berbentuk ini, karena klien frontend
## (`apps/web/src/lib/server.ts`) memakai EventSource +
## `addEventListener('metrics')` + `JSON.parse(ev.data)`:
##
##     event: metrics\n
##     data: <json satu baris>\n
##     \n
##
## Klien yang putus/macet dibuang dari daftar (kirim gagal atau lewat batas
## waktu), sehingga satu klien macet tidak menahan yang lain.

import std/[asyncdispatch, asyncnet, json, strutils, times]

import ../config
import ../http
import ../log
import status

const sendTimeoutMs* = 5000
  ## Batas tunggu kirim satu event sebelum klien dianggap macet (parity Java).
const maxSubscribers* = 64
  ## Batas langganan SSE. Tiap langganan menahan satu slot `koneksiAktif`
  ## (512) sampai publisher menemukan kirim yang gagal, jadi tanpa batas ini
  ## beberapa lusin klien setengah-terbuka bisa memenuhi kuota koneksi dan
  ## menolak permintaan biasa dengan 503.

type
  Subscriber = object
    id: int
    sock: AsyncSocket

var subscribers: seq[Subscriber]
var nextId = 0

proc snapshot(): seq[Subscriber] {.gcsafe.} =
  ## Salinan daftar: dipakai saat menyiarkan supaya pembuangan klien di tengah
  ## iterasi tidak mengacak urutan.
  {.cast(gcsafe).}:
    result = subscribers

proc subscriberCount*(): int {.gcsafe.} =
  {.cast(gcsafe).}:
    result = subscribers.len

proc addSubscriber(idOut: var int, sock: AsyncSocket) {.gcsafe.} =
  {.cast(gcsafe).}:
    inc nextId
    idOut = nextId
    subscribers.add Subscriber(id: nextId, sock: sock)

proc removeSubscriber(id: int) {.gcsafe.} =
  {.cast(gcsafe).}:
    var sisa: seq[Subscriber]
    for sub in subscribers:
      if sub.id != id:
        sisa.add sub
    subscribers = sisa

proc aktif(id: int): bool {.gcsafe.} =
  {.cast(gcsafe).}:
    for sub in subscribers:
      if sub.id == id:
        return true
    false

proc kirim(sock: AsyncSocket, data: string): Future[bool] {.async.} =
  ## true = terkirim; false = klien macet (lewat batas waktu).
  ##
  ## `flags = {}` sengaja: bawaan `SafeDisconn` membuat EPIPE/ECONNRESET
  ## dilaporkan sebagai **sukses** (lihat `asyncdispatch.send`), sehingga klien
  ## yang sudah putus tidak akan pernah dibuang. Di sini putus koneksi justru
  ## sinyal yang kita butuhkan, jadi error dibiarkan naik dan ditangkap
  ## pemanggil untuk membuang langganan.
  let fut = sock.send(data, flags = {})
  if await withTimeout(fut, sendTimeoutMs):
    fut.read()
    return true
  false

proc broadcastOnce*(cfg: Config): Future[int] {.async.} =
  ## Hitung sekali, kirim ke semua. Mengembalikan jumlah event yang terkirim
  ## (pemanggil saat ini membuangnya; berguna bila kelak perlu dicatat).
  let daftar = snapshot()
  if daftar.len == 0:
    return 0

  var payload: JsonNode
  try:
    payload = await statusNode(cfg)
  except CatchableError as e:
    log.warn("fond-sse: hitung metrik gagal; putaran dilewati: " & e.msg)
    return 0
  payload["at"] = %int64(epochTime() * 1000)

  let frame = "event: metrics\ndata: " & $payload & "\n\n"
  # Semua kiriman dimulai bersamaan: dulu `await kirim` di dalam loop membuat
  # satu klien macet menahan semua yang lain sampai `sendTimeoutMs` (5 dtk),
  # jadi 10 klien macet = putaran 50 dtk padahal intervalnya 3 dtk.
  var futs: seq[Future[bool]]
  for sub in daftar:
    futs.add kirim(sub.sock, frame)
  # `all(futs)` melempar ulang kegagalan pertama dan melewati sisanya, jadi
  # setiap future dibaca sendiri; kirimannya sudah berjalan bersamaan.
  for i, sub in daftar:
    try:
      if await futs[i]:
        inc result
      else:
        removeSubscriber(sub.id)
    except CatchableError:
      removeSubscriber(sub.id)

proc startStreamer*(cfg: Config) =
  ## Satu loop publisher. Putaran pertama langsung (parity `scheduleWithFixedDelay(..., 0, ...)`),
  ## jadi klien yang baru tersambung tidak menunggu satu interval penuh.
  let intervalMs = max(1, cfg.streamSeconds) * 1000

  proc putaran() {.async, gcsafe.} =
    while true:
      try:
        discard await broadcastOnce(cfg)
      except CatchableError as e:
        log.warn("fond-sse: putaran gagal: " & e.msg)
      await sleepAsync(intervalMs)

  asyncCheck putaran()

proc handleStream*(ctx: Ctx) {.async, gcsafe.} =
  ## Pasang header, daftarkan klien, lalu TAHAN koneksi. `layaniKoneksi` menutup
  ## soket begitu handler kembali, jadi kita bertahan sampai publisher membuang
  ## klien ini karena kirim gagal.
  let sock = ctx.req.client
  if subscriberCount() >= maxSubscribers:
    await ctx.error(Http503, "too many stream subscribers")
    return
  await sock.send("HTTP/1.1 200 OK\r\n" &
    "Content-Type: text/event-stream\r\n" &
    "Cache-Control: no-cache\r\n" &
    "Connection: keep-alive\r\n" &
    "X-Accel-Buffering: no\r\n\r\n")
  var id = 0
  addSubscriber(id, sock)
  while aktif(id):
    await sleepAsync(500)
