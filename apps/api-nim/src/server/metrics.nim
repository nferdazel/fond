## Metrik host dari `/proc` yang di-mount read-only + statvfs root host.
##
## Porting `ServerService.metrics()`: gagal baca = 0, bukan error. Itu perilaku
## yang disengaja versi Java (log-nya hanya DEBUG, jadi tidak terlihat) dan
## tujuannya jelas — halaman server tetap tampil walau /proc tidak ter-mount
## (mis. saat pengembangan lokal).
##
## Disk: Java memakai `Files.getFileStore(root).getTotalSpace()/getUsableSpace()`
## pada root host, fallback "/" bila mount-nya tidak ada.

import std/[os, posix, strutils]

type
  HostMetrics* = object
    load1*, load5*, load15*: float
    memTotalKb*, memAvailableKb*: int64
    diskTotalBytes*, diskFreeBytes*: int64

proc firstInt(line: string): int64 =
  ## Angka pertama di baris (Java: buang semua non-digit lalu ambil kata pertama).
  var digits = ""
  for c in line:
    if c in {'0' .. '9'}:
      digits.add c
    elif digits.len > 0:
      break
  if digits.len == 0: 0 else: parseBiggestInt(digits).int64

proc readHostMetrics*(procDir, hostRoot: string): HostMetrics =
  try:
    let parts = readFile(procDir / "loadavg").splitWhitespace()
    if parts.len >= 3:
      result.load1 = parseFloat(parts[0])
      result.load5 = parseFloat(parts[1])
      result.load15 = parseFloat(parts[2])
  except CatchableError:
    discard

  try:
    for line in lines(procDir / "meminfo"):
      if line.startsWith("MemTotal:"):
        result.memTotalKb = firstInt(line)
      elif line.startsWith("MemAvailable:"):
        result.memAvailableKb = firstInt(line)
  except CatchableError:
    discard

  try:
    let root = if dirExists(hostRoot): hostRoot else: "/"
    var buf: Statvfs
    if statvfs(root.cstring, buf) == 0:
      # f_frsize = ukuran blok untuk perhitungan ruang (POSIX). Sebagian
      # filesystem melaporkan 0, jadi f_bsize dipakai sebagai cadangan.
      let ukuranBlok =
        if buf.f_frsize != 0: int64(buf.f_frsize)
        else: int64(buf.f_bsize)
      result.diskTotalBytes = int64(buf.f_blocks) * ukuranBlok
      result.diskFreeBytes = int64(buf.f_bavail) * ukuranBlok
  except CatchableError:
    discard
