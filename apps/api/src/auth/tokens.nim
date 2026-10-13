## Token sesi: acak, dikirim ke klien; di DB hanya hash-nya yang disimpan.
##
## Parity `SessionTokens.java`: 32 byte acak → base64url **tanpa padding**
## (43 karakter), di DB disimpan sebagai SHA-256 heksadesimal huruf kecil.
##
## Catatan D-14: SHA-256 diambil dari `nimcrypto`, **bukan** `std/sha2`, karena
## Nim yang dipasang lewat Homebrew tidak menyertakan `lib/std/sha2.nim`
## (diperiksa 2026-10-12; `lib/std/sha1.nim` ada, `sha2` tidak). nimcrypto murni
## Nim, jadi tidak menambah kebutuhan library native di image Docker.
## Kebenarannya diuji dengan vektor resmi SHA-256 (lihat tests/t09_*).

import std/[base64, strutils, sysrand]

import nimcrypto

const tokenBytes = 32

proc generateToken*(): string =
  let raw = urandom(tokenBytes)
  result = base64.encode(raw, safe = true)
  # Java memakai Base64.getUrlEncoder().withoutPadding()
  while result.len > 0 and result[^1] == '=':
    result.setLen(result.len - 1)

proc tokenHash*(token: string): string =
  ($sha256.digest(token)).toLowerAscii()
