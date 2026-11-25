## offline: no database, no network
##
## Test N34: TOTP (RFC 6238) + base32 — murni, tanpa DB dan tanpa jaringan.
##   nim c -r --hints:off tests/t34_totp.nim
##
## Vektor diambil dari RFC 6238 Appendix B (SHA-1, secret ASCII
## "12345678901234567890"), dipotong ke 6 digit seperti yang dipakai modul.

import std/unittest

import ../src/auth/totp

const
  rfcSecret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"  # base32 dari "12345678901234567890"

suite "base32":
  test "encode/decode bulat-balik tanpa padding":
    let data = [byte 0x00, 0x01, 0x02, 0xFB, 0xFC]
    let enc = encodeBase32(data)
    check not enc.contains('=')
    check decodeBase32(enc) == @data

  test "decode menerima huruf kecil dan spasi di dalam":
    check decodeBase32("gezd gnbv gy3t qojq gezd gnbv gy3t qojq") ==
      decodeBase32(rfcSecret)
    check decodeBase32(rfcSecret).len == 20

  test "karakter di luar alfabet -> kosong, bukan lemparan":
    check decodeBase32("GEZD!GNBV").len == 0
    check decodeBase32("").len == 0

suite "RFC 6238 (SHA-1, 6 digit)":
  test "vektor resmi t=59 -> 287082":
    check verifyCode(rfcSecret, "287082", now = 59)
  test "vektor resmi t=1111111109 -> 081804":
    check verifyCode(rfcSecret, "081804", now = 1111111109)
  test "kode dari vektor lain ditolak":
    check not verifyCode(rfcSecret, "942870", now = 59)
    check not verifyCode(rfcSecret, "000000", now = 59)

suite "jendela waktu":
  test "satu langkah sebelum/sesudah diterima":
    # t=59 ada di langkah 1 (30..59). Langkah 0 = 0..29, langkah 2 = 60..89.
    check verifyCode(rfcSecret, "287082", now = 29)   # langkah 1 dari langkah 0
    check verifyCode(rfcSecret, "287082", now = 89)   # langkah 1 dari langkah 2
  test "dua langkah jauhnya ditolak":
    check not verifyCode(rfcSecret, "287082", now = 100)  # langkah 3
    check not verifyCode(rfcSecret, "287082", now = 300)  # langkah 10

suite "input tidak sah":
  test "secret kosong/rusak ditolak":
    check not verifyCode("", "287082", now = 59)
    check not verifyCode("bukan-base32!", "287082", now = 59)

  test "kode bukan 6 digit atau bukan angka ditolak":
    check not verifyCode(rfcSecret, "", now = 59)
    check not verifyCode(rfcSecret, "28708", now = 59)
    check not verifyCode(rfcSecret, "2870821", now = 59)
    check not verifyCode(rfcSecret, "abcdef", now = 59)

suite "validSecret (boot guard, Galih C3)":
  test "secret base32 sah diterima":
    check validSecret(rfcSecret)
    check validSecret(generateSecret())
    check validSecret("gezd gnbv gy3t qojq gezd gnbv gy3t qojq")

  test "secret tidak sah ditolak":
    check not validSecret("")
    check not validSecret("   ")
    check not validSecret("GEZD!GNBV")
    check not validSecret("GEZDGNBV1")     # '1' bukan alfabet base32
    check not validSecret("JBSWY3DP=")     # padding tidak dipakai

suite "secret baru":
  test "generateSecret: 32 karakter base32, bisa dipakai, selalu berbeda":
    let a = generateSecret()
    let b = generateSecret()
    check a.len == 32
    check b.len == 32
    check a != b
    check decodeBase32(a).len == 20
    check not a.contains('=')

  test "otpauthUri membawa parameter yang dipakai authenticator":
    let uri = otpauthUri("JBSWY3DPEHPK3PXP")
    check uri == "otpauth://totp/fond:owner?secret=JBSWY3DPEHPK3PXP" &
      "&issuer=fond&algorithm=SHA1&digits=6&period=30"
