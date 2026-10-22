## Resolusi DNS asynchronous non-blocking untuk monitor httpx & server probe.
##
## `getAddrInfo` bawaan libc berjalan sinkron dan dapat memblokir event loop
## server selama beberapa detik jika resolver DNS lambat atau menggantung (Event Loop DoS).
##
## Modul ini:
## 1. Menangani literal IP (IPv4 maupun IPv6) secara instan tanpa thread.
## 2. Menjalankan `getAddrInfo` nama domain di worker thread terpisah.
## 3. Menghubungkan selesainya resolusi ke event loop lewat polling non-blocking
##    `await sleepAsync(...)` yang yielding ke loop, sehingga request lain tetap dilayani.
## 4. Menghormati batas waktu timeout tanpa kebocoran thread atau memori.

import std/[asyncdispatch, atomics, monotimes, nativesockets, net, strutils, times]

when not defined(windows):
  proc pthread_detach(th: auto): cint {.importc: "pthread_detach", header: "<pthread.h>".}

type
  ResolvedAddr* = object
    domain*: Domain
    ip*: string

  ResolveState = object
    host: string
    port: Port
    refCount: Atomic[int]
    done: Atomic[bool]
    error: string
    addresses: seq[ResolvedAddr]

proc resolveWorker(box: ptr ResolveState) {.thread.} =
  try:
    let ai = getAddrInfo(box.host, box.port, AF_UNSPEC)
    if ai != nil:
      defer: freeAddrInfo(ai)
      var curr = ai
      while curr != nil:
        let dom = if curr.ai_family == cint(AF_INET6): AF_INET6 else: AF_INET
        box.addresses.add(ResolvedAddr(domain: dom, ip: getAddrString(curr.ai_addr)))
        curr = curr.ai_next
  except CatchableError as e:
    box.error = e.msg
  finally:
    box.done.store(true)
    if box.refCount.fetchSub(1) == 1:
      dealloc(box)

proc resolveHostAsync*(host: string, port: Port, timeoutMs: int): Future[seq[ResolvedAddr]] {.async.} =
  let cleanHost = if host.startsWith('[') and host.endsWith(']'): host[1 .. ^2] else: host

  # 1. Cek bila sudah berupa literal IP (IPv4 / IPv6) tanpa lookup DNS
  try:
    let parsed = parseIpAddress(cleanHost)
    let dom = if parsed.family == IpAddressFamily.IPv6: AF_INET6 else: AF_INET
    return @[ResolvedAddr(domain: dom, ip: cleanHost)]
  except ValueError:
    discard

  # 2. Lookup di worker thread agar tidak memblokir main event loop
  var box = create(ResolveState)
  box.host = cleanHost
  box.port = port
  box.refCount.store(2)
  box.done.store(false)
  box.error = ""
  box.addresses = @[]

  var th: Thread[ptr ResolveState]
  createThread(th, resolveWorker, box)

  let deadline = getMonoTime() + initDuration(milliseconds = timeoutMs)
  var timedOut = false
  while not box.done.load():
    if getMonoTime() > deadline:
      timedOut = true
      break
    await sleepAsync(5)

  if timedOut:
    when not defined(windows):
      discard pthread_detach(th.sys)
    if box.refCount.fetchSub(1) == 1:
      dealloc(box)
    raise newException(TimeoutError, "DNS resolution timeout melebihi " & $timeoutMs & " ms")

  joinThread(th)
  let err = box.error
  let addrs = box.addresses
  if box.refCount.fetchSub(1) == 1:
    dealloc(box)

  if err.len > 0:
    raise newException(IOError, err)
  if addrs.len == 0:
    raise newException(IOError, "Alamat host tidak ditemukan: " & host)
  return addrs
