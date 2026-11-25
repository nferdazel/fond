## Penjaga target monitor (F-11, SSRF).
##
## Monitor diisi pemilik, tetapi URL-nya dieksekusi proses ini — sebuah URL yang
## menunjuk server metadata cloud atau loopback bisa dipakai membaca jawaban
## dari dalam jaringan. Penjaga di sini menolak target yang secara struktural
## BUKAN situs publik.
##
## Dua hal yang SENGAJA tidak dilakukan:
##
## * **Tidak resolve DNS.** Resolusi menambah I/O dan titik gagal di jalur
##   create, dan jawabannya bisa berubah antara cek dan dial (rebinding). Yang
##   dinilai hanya apa yang tertulis di URL.
## * **Tidak memblokir RFC 1918.** Monitor internal memang dipakai: seed punya
##   `qouver-postgres:5432` tcp, dan pemilik sengaja memonitor Postgres lewat
##   jaringan podman. Konsekuensinya hostname internal tetap boleh — yang
##   ditutup adalah metadata link-local, loopback dan "any".
##
## Bentuk numerik alternatif yang diterima resolver tetap dinilai: `127.1`,
## `2130706433`, `0x7f000001`, `017700000001`, `0x7f.1` dan IPv4-mapped
## `::ffff:7f00:1` semuanya jatuh ke aturan IPv4 yang sama (semantik inet_aton,
## tanpa resolusi).
##
## Batas yang diketahui: hostname yang resolve ke 127.0.0.1 (mis. `localhost`
## sudah ditangkap, tapi `nyata.example` yang DNS-nya milik penyerang tidak).
## Itu memang tidak ditutup di sini — keputusannya sengaja tanpa DNS.
##
## Alamat IPv6 dinilai dari 16 BYTE hasil `parseIpAddress`, bukan dari ejaan
## teksnya: `::1`, `0::1`, `::01` dan `0000:0000:0000:0000:0000:0000:0000:0001`
## adalah alamat yang sama dan harus dijawab sama. Kalau `parseIpAddress`
## menolak bentuknya, hanya ekor IPv4 bertitik dan awalan fe80::/10, fc00::/7
## yang masih bisa dinilai dari string.

import std/[net, strutils]

const blockedNames = ["localhost", "localhost.localdomain", "metadata",
  "metadata.google.internal", "instance-data", "instance-data.ec2.internal"]

proc normalizeHost(host: string): string =
  result = host.strip.toLowerAscii
  # Zone id (`fe80::1%eth0`) tidak mengubah kelas alamat.
  let persen = result.find('%')
  if persen >= 0:
    result = result[0 ..< persen]
  # Trailing dot adalah root DNS; `localhost.` tetap localhost.
  while result.len > 0 and result[^1] == '.':
    result.setLen(result.len - 1)
  if result.len >= 2 and result[0] == '[' and result[^1] == ']':
    result = result[1 .. ^2]

proc digitValue(c: char; basis: int): int =
  if c in {'0' .. '9'}:
    return ord(c) - ord('0')
  if basis == 16 and c in {'a' .. 'f'}:
    return ord(c) - ord('a') + 10
  -1

proc parsePart(p: string; bits: int; value: var uint32): bool =
  ## Satu komponen inet_aton: desimal, oktal (awalan `0`) atau hex (`0x`).
  ## False bila ada karakter asing atau nilainya melewati lebar `bits`.
  if p.len == 0:
    return false
  var basis = 10
  var i = 0
  if p.len > 2 and p[0] == '0' and p[1] in {'x', 'X'}:
    basis = 16
    i = 2
  elif p.len > 1 and p[0] == '0':
    basis = 8
    i = 1
  if i >= p.len:
    return false
  var n = 0'u64
  while i < p.len:
    let d = digitValue(p[i], basis)
    if d < 0 or d >= basis:
      return false
    n = n * basis.uint64 + d.uint64
    if n > 0xffffffff'u64:
      return false
    inc i
  if bits < 32 and n >= (1'u64 shl bits):
    return false
  value = n.uint32
  true

proc ipv4Value(host: string; value: var uint32): bool =
  ## True bila `host` seluruhnya numerik dan membentuk alamat IPv4 menurut
  ## inet_aton: 1 bagian = 32 bit, 2 = 8+24, 3 = 8+8+16, 4 = 8+8+8+8.
  ## Tidak ada resolusi DNS di sini.
  let parts = host.split('.')
  var widths: array[4, int]
  case parts.len
  of 1:
    widths[0] = 32
  of 2:
    widths[0] = 8
    widths[1] = 24
  of 3:
    widths[0] = 8
    widths[1] = 8
    widths[2] = 16
  of 4:
    for k in 0 .. 3:
      widths[k] = 8
  else:
    return false
  var v = 0'u32
  for k in 0 ..< parts.len:
    var pv: uint32
    if not parsePart(parts[k], widths[k], pv):
      return false
    if widths[k] >= 32:
      v = pv
    else:
      v = (v shl widths[k]) or pv
  value = v
  true

proc valueForbidden(v: uint32): bool =
  ## 127/8, 0/8 dan 169.254/16 ditolak; kelas lain dibiarkan.
  let o0 = int((v shr 24) and 0xff'u32)
  let o1 = int((v shr 16) and 0xff'u32)
  (o0 == 127) or (o0 == 0) or (o0 == 169 and o1 == 254)

proc ipv4Forbidden(host: string): bool =
  ## Dinilai hanya bila bentuknya memang IPv4 literal.
  var v: uint32
  if not ipv4Value(host, v):
    return false
  valueForbidden(v)

proc ipv6Fallback(host: string): bool =
  ## Dipakai hanya bila `parseIpAddress` menolak bentuknya. Yang masih bisa
  ## dinilai dari teks: ekor IPv4 bertitik, dan awalan fe80::/10, fc00::/7.
  let titikDua = host.rfind(':')
  if titikDua >= 0 and host.len > titikDua + 1:
    let ekor = host[titikDua + 1 .. ^1]
    if ekor.contains('.') and ipv4Forbidden(ekor):
      return true
  let grup = host.split(':')
  if grup.len == 0 or grup[0].len < 3:
    return false
  let g0 = grup[0]
  if g0.len == 4 and g0[0 .. 1] == "fe" and g0[2] in {'8', '9', 'a', 'b'}:
    return true
  if g0.len >= 2 and g0[0] == 'f' and g0[1] in {'c', 'd'}:
    return true
  false

proc ipv6Forbidden(host: string): bool =
  ## Dinilai per BYTE alamat, bukan per ejaan teks: `::1`, `0::1`, `::01` dan
  ## `0000:...:0001` semuanya 16 byte yang sama. Zone id dan bracket sudah
  ## dibuang `normalizeHost`.
  var alamat: IpAddress
  try:
    alamat = parseIpAddress(host)
  except ValueError:
    return ipv6Fallback(host)
  if alamat.family != IPv6:
    return false
  let b = alamat.address_v6
  var semuaNol = true
  for i in 0 .. 15:
    if b[i] != 0:
      semuaNol = false
      break
  if semuaNol:
    return true                      # ::
  var hanyaTerakhir = true
  for i in 0 .. 14:
    if b[i] != 0:
      hanyaTerakhir = false
      break
  if hanyaTerakhir and b[15] == 1:
    return true                      # ::1
  var mapped = true
  for i in 0 .. 9:
    if b[i] != 0:
      mapped = false
      break
  if mapped and b[10] == 0xff and b[11] == 0xff:
    let v = (uint32(b[12]) shl 24) or (uint32(b[13]) shl 16) or
      (uint32(b[14]) shl 8) or uint32(b[15])
    return valueForbidden(v)         # ::ffff:a.b.c.d
  if b[0] == 0xfe and (b[1] and 0xc0) == 0x80:
    return true                      # fe80::/10
  if (b[0] and 0xfe) == 0xfc:
    return true                      # fc00::/7
  false

proc forbiddenHost*(host: string): bool =
  ## True bila target tidak boleh didial maupun disimpan sebagai monitor.
  let h = normalizeHost(host)
  if h.len == 0:
    return false
  if h in blockedNames:
    return true
  if h.contains(':'):
    return ipv6Forbidden(h)
  ipv4Forbidden(h)

proc hostFromTarget*(kind, target: string): string =
  ## Ambil host dari bentuk yang dipakai monitor: `tcp` = "host:port",
  ## selain itu URL ("https://host/path"). Bentuk tak dikenal dikembalikan
  ## kosong; pemanggil memperlakukannya sebagai "tidak bisa dinilai" dan
  ## membiarkan validasi lama yang memutuskan.
  let t = target.strip
  if t.len == 0:
    return ""
  if kind == "tcp":
    let colon = t.rfind(':')
    if colon <= 0:
      return t
    return t[0 ..< colon]
  var sisa = t
  let skema = t.find("://")
  if skema >= 0:
    sisa = t[skema + 3 .. ^1]
  for c in ['/', '?', '#']:
    let i = sisa.find(c)
    if i >= 0:
      sisa = sisa[0 ..< i]
  let at = sisa.rfind('@')
  if at >= 0:
    sisa = sisa[at + 1 .. ^1]
  if sisa.len == 0:
    return ""
  if sisa[0] == '[':
    let tutup = sisa.find(']')
    if tutup > 0:
      return sisa[1 ..< tutup]
    return sisa
  let colon = sisa.find(':')
  if colon >= 0:
    return sisa[0 ..< colon]
  sisa
