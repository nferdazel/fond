## bcrypt untuk fond: pembungkus tipis di atas crypt_blowfish (vendored).
##
## Kenapa di-vendor, bukan `nimble install bcryptrocks` (D-11): build image Docker
## harus deterministik, tanpa bergantung pada repo/branch pihak ketiga. C-nya
## public domain (Solar Designer) — lihat vendor/crypt_blowfish/PROVENANCE.md.
##
## Dua aturan yang mengikat modul ini:
##
## * **D-12 — hash yang DIHASILKAN wajib `$2a$`.** Elytron 2.5.2 (dipakai versi
##   Java) menolak `$2b$` dengan `ELY08003`, sedangkan default crypt_blowfish
##   justru `$2b$`. Kalau prefix ini diubah tanpa uji silang ke `BcryptUtil`,
##   login akan pecah di sisi Java.
## * **Verifikasi tidak pernah melempar.** Hash rusak/asing/format tak dikenal
##   menghasilkan `false`, meniru `PasswordHasher.verify` versi Java yang
##   menangkap `RuntimeException` lalu mengembalikan `false`.
##
## Hash lama di DB produksi harus tetap bisa diverifikasi: verifikasi tidak
## berubah (membaca cost dari hash tersimpan), dan hash cost 10 yang ada
## dinaikkan ke 12 saat login lewat `needsRehash` — bukan dengan reset password.

import std/[strutils, sysrand]

{.compile: "../../vendor/crypt_blowfish/crypt_blowfish.c".}

const
  cost* = 12
    ## F-15: dinaikkan dari 10 (parity Elytron lama) ke 12. Hash lama cost 10
    ## tetap diverifikasi; `needsRehash` + login yang menaikkannya diam-diam.
  generatedPrefix* = "$2a$"
    ## D-12: `$2b$` ditolak Elytron. Jangan diganti tanpa uji silang.
  saltBytes = 16
    ## crypt_blowfish memakai 16 byte acak untuk salt.
  bufSize = 64
    ## Cukup untuk hash (60 char) / salt (29 char) + terminator NUL.
  minHashLen = 59
    ## Hash bcrypt yang sah selalu 60 char; di bawah ini pasti bukan hash kita.

proc cryptGensaltBlowfishRn(prefix: cstring, count: culong, input: cstring,
    size: cint, output: cstring, outputSize: cint): cstring
  {.cdecl, importc: "_crypt_gensalt_blowfish_rn".}

proc cryptBlowfishRn(key: cstring, setting: cstring, output: cstring,
    size: cint): cstring {.cdecl, importc: "_crypt_blowfish_rn".}

proc randomBytes(n: int): string =
  ## CSPRNG sistem, bukan `random`.
  let raw = urandom(n)
  result = newString(n)
  for i in 0 ..< n:
    result[i] = char(raw[i])

proc hashWithSalt(plain, salt: string): string =
  ## Hitung hash. Melempar `CatchableError` bila salt/prefix tidak dikenali
  ## (dipakai internal; pemanggil publik tidak boleh terkena lemparan ini).
  var buf: array[bufSize, char]
  let res = cryptBlowfishRn(plain.cstring, salt.cstring,
    cast[cstring](addr buf[0]), cint(bufSize))
  if res == nil:
    raise newException(CatchableError,
      "bcrypt: hash gagal (salt/prefix tidak dikenali)")
  result = $res

proc genSalt*(rounds = cost, prefix = generatedPrefix): string =
  ## Salt acak. `rounds` di luar 4..31 ditolak (bcrypt membekukan cost di salt).
  if rounds < 4 or rounds > 31:
    raise newException(ValueError, "bcrypt: rounds harus 4..31, dapat " & $rounds)
  var buf: array[bufSize, char]
  let input = randomBytes(saltBytes)
  let res = cryptGensaltBlowfishRn(prefix.cstring, culong(rounds),
    input.cstring, cint(saltBytes), cast[cstring](addr buf[0]), cint(bufSize))
  if res == nil:
    raise newException(CatchableError,
      "bcrypt: gensalt gagal (prefix tidak dikenali)")
  result = $res

proc hashPassword*(plain: string, rounds = cost): string =
  ## Hash password baru. Selalu memakai `genSalt` (salt acak per panggilan),
  ## jadi dua panggilan dengan password sama menghasilkan hash berbeda.
  hashWithSalt(plain, genSalt(rounds))

proc secureEquals(a, b: string): bool =
  ## Perbandingan dengan akumulasi XOR: tidak keluar lebih awal saat byte berbeda.
  ## Nilai hash bukan rahasia (ada di DB), tapi tidak ada alasan memakai
  ## perbandingan yang bocor.
  if a.len != b.len:
    return false
  var diff = 0
  for i in 0 ..< a.len:
    diff = diff or (ord(a[i]) xor ord(b[i]))
  result = diff == 0

proc verifyPassword*(plain, stored: string): bool =
  ## Verifikasi password terhadap hash tersimpan. **Tidak pernah melempar.**
  if stored.len < minHashLen:
    return false
  let computed =
    try:
      hashWithSalt(plain, stored)
    except CatchableError:
      return false
  secureEquals(computed, stored)

proc needsRehash*(stored: string): bool =
  ## True bila hash tersimpan dibuat dengan cost di bawah `cost` sekarang.
  ## Hanya bentuk `$2a$NN$` yang dikenali (itu satu-satunya bentuk yang
  ## dihasilkan modul ini, D-12); bentuk asing tidak di-rehash — hash yang tidak
  ## bisa kita baca juga tidak bisa kita timbang cost-nya.
  if stored.len < 7 or not stored.startsWith(generatedPrefix):
    return false
  let nn = stored[4 .. 5]
  if nn.len != 2 or nn[0] notin {'0' .. '9'} or nn[1] notin {'0' .. '9'}:
    return false
  parseInt(nn) < cost

# ── async seam (thread offload) ──────────────────────────────────────────────
#
# bcrypt dipilih lambat dengan sengaja: ~57 ms per hash di build release, ~250 ms
# di debug. Proses ini single-thread async, jadi memanggilnya langsung di handler
# membekukan SSE, scheduler dan SEMUA request lain selama itu — dan biaya itu
# dibayar penyerang tanpa sesi, cukup dengan mengirim login.
#
# Jadi hash/verify bisa dijalankan di worker thread. Hasilnya tetap fungsi murni
# (tidak menyentuh DB), jadi tidak ada yang perlu dipindah selain komputasinya.
#
# `std/threadpool` resmi ditandai deprecated (saran: malebolgia/taskpools/weave),
# tapi ketiganya dependency baru dan aturan repo ini menolak itu tanpa alasan
# kuat. Satu antrean pekerjaan seukuran ini cukup dengan pool bawaan stdlib.

import std/[asyncdispatch, threadpool]

proc verifyPasswordAsync*(plain, stored: string): Future[bool] {.async.} =
  ## Versi `verifyPassword` yang tidak menahan event loop. Tetap tidak pernah
  ## melempar: worker mengembalikan `false` untuk hash tak dikenal.
  let fv = spawn verifyPassword(plain, stored)
  while not isReady(fv):
    await sleepAsync(1)
  result = ^fv

proc hashPasswordAsync*(plain: string, rounds = cost): Future[string] {.async.} =
  ## Versi `hashPassword` yang tidak menahan event loop (dipakai bootstrap).
  let fv = spawn hashPassword(plain, rounds)
  while not isReady(fv):
    await sleepAsync(1)
  result = ^fv
