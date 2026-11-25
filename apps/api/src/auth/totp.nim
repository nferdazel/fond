## TOTP (RFC 6238) untuk faktor kedua login — tanpa tabel, tanpa kolom DB.
##
## Kenapa secret di env, bukan di DB (F-03): satu pemilik, satu akun. Menambah
## kolom berarti migrasi + jalur baca/tulis baru untuk satu nilai yang juga harus
## ada di berkas env agar bisa dirotasi tanpa SQL. `FOND_TOTP_SECRET` kosong =
## 2FA mati; mengisi env + restart cukup untuk menyalakannya.
##
## Parameter dikunci ke yang paling luas didukung aplikasi authenticator:
## SHA-1, 6 digit, langkah 30 detik, jendela ±1 langkah (jam ponsel yang
## bergeser setengah menit tetap diterima, dua kode lampau tidak).

import std/[strutils, sysrand, times]

import nimcrypto

const
  digits = 6
  stepSeconds = 30
  window = 1
  alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

proc decodeBase32*(input: string): seq[byte] =
  ## RFC 4648 base32 tanpa padding. Huruf kecil dan spasi di dalam diterima
  ## (secret yang disalin dari aplikasi authenticator sering berkelompok).
  ## Karakter di luar alfabet -> hasil kosong; pemanggil memperlakukannya
  ## sebagai verifikasi gagal, bukan pengecualian.
  var bersih = newStringOfCap(input.len)
  for c in input:
    if c == ' ' or c == '\t' or c == '-':
      continue
    bersih.add c.toUpperAscii
  var buffer: uint64 = 0
  var bitCount = 0
  for c in bersih:
    let idx = alphabet.find(c)
    if idx < 0:
      return @[]
    buffer = (buffer shl 5) or uint64(idx)
    bitCount += 5
    if bitCount >= 8:
      bitCount -= 8
      result.add byte((buffer shr bitCount) and 0xFF)
  # Sisa bit < 8 dibuang; padding '=' tidak diterima karena tidak pernah
  # dikirim oleh `generateSecret` maupun `otpauthUri`.

proc validSecret*(s: string): bool =
  ## True bila seluruh isi `s` adalah base32 yang bisa didekode. Dipakai boot
  ## path: secret yang tidak sah harus menghentikan start, bukan diam-diam
  ## mematikan 2FA (atau lebih buruk, menerima kode yang tidak pernah cocok).
  ## Kosong = tidak ada secret = false; pemanggil memeriksa panjang dulu.
  if s.strip.len == 0:
    return false
  for c in s:
    if c in {' ', '\t', '-'}:
      continue
    if alphabet.find(c.toUpperAscii) < 0:
      return false
  decodeBase32(s).len > 0

proc encodeBase32*(data: openArray[byte]): string =
  ## Kebalikan `decodeBase32`, tanpa padding.
  var buffer: uint64 = 0
  var bitCount = 0
  for b in data:
    buffer = (buffer shl 8) or uint64(b)
    bitCount += 8
    while bitCount >= 5:
      bitCount -= 5
      result.add alphabet[int((buffer shr bitCount) and 0x1F)]
  if bitCount > 0:
    result.add alphabet[int((buffer shl (5 - bitCount)) and 0x1F)]

proc hotp(key: seq[byte], counter: uint64): string =
  ## HMAC-SHA1 lalu dynamic truncation (RFC 4226 §5.3), 6 digit.
  var msg: array[8, byte]
  for i in 0 ..< 8:
    msg[7 - i] = byte((counter shr (i * 8)) and 0xFF)
  let mac = sha1.hmac(key, msg)
  let offset = int(mac.data[19] and 0x0F)
  let binary = (uint32(mac.data[offset]) and 0x7F) shl 24 or
    uint32(mac.data[offset + 1]) shl 16 or
    uint32(mac.data[offset + 2]) shl 8 or
    uint32(mac.data[offset + 3])
  result = $int(binary mod 1_000_000)
  while result.len < digits:
    result = "0" & result

proc constantTimeEquals(a, b: string): bool =
  ## Sama seperti `auth/bcrypt.secureEquals`: akumulasi XOR, tanpa keluar awal.
  if a.len != b.len:
    return false
  var diff = 0
  for i in 0 ..< a.len:
    diff = diff or (ord(a[i]) xor ord(b[i]))
  diff == 0

proc verifyCode*(secretBase32, code: string, now: int64 = epochTime().int64): bool =
  ## `code` 6 digit untuk langkah waktu `now`, diterima juga bila berasal dari
  ## satu langkah sebelum/sesudah. Secret tak sah -> false, tidak melempar.
  let secret = decodeBase32(secretBase32)
  if secret.len == 0:
    return false
  let kode = code.strip.replace(" ", "")
  if kode.len != digits:
    return false
  for c in kode:
    if c notin {'0' .. '9'}:
      return false
  let counter = now div stepSeconds
  for geser in -window .. window:
    let c = counter + int64(geser)
    if c < 0:
      continue
    if constantTimeEquals(hotp(secret, uint64(c)), kode):
      return true
  false

proc generateSecret*(): string =
  ## 20 byte (160 bit, ukuran yang disarankan RFC 4226 untuk HMAC-SHA1).
  encodeBase32(urandom(20))

proc otpauthUri*(secretBase32: string, account = "owner"): string =
  ## URI yang dipindai aplikasi authenticator. Issuer "fond" (set password:
  ## `issuer` harus sama dengan label agar Google Authenticator menampilkannya
  ## benar).
  "otpauth://totp/fond:" & account & "?secret=" & secretBase32 &
    "&issuer=fond&algorithm=SHA1&digits=6&period=30"
