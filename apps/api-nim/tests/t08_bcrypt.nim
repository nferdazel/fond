## N08/D-11/D-12 — bcrypt: verifikasi hash legacy + generate hash baru.
##
## Vektor di bawah **diverifikasi independen** saat probe N08 (python `bcrypt` 5.0
## dan Apache `htpasswd`/crypt_blowfish menghasilkan nilai yang sama):
## vektor contoh pertama yang dipakai di brief orkestrator ternyata SALAH, jadi
## jangan pernah "memperbaiki" test dengan vektor yang tidak bisa dibuktikan.
##
## Catatan: di build debug satu hash ~267 ms; produksi wajib `-d:release` (~57 ms).

import std/[unittest, strutils]

import ../src/auth/bcrypt

const
  # = "password"
  hash2a = "$2a$10$TRuPSwgglXxpCWUej4at4.TO.HrznEsIwsxomUS2C70ICb7MF84Wa"
  # = "password" (varian $2b$, hanya untuk kompatibilitas baca)
  hash2b = "$2b$10$xCOIGe5Np.wJTeL/n1OUQ.QgYV6H7V2Ko2ZmNH310Yj/Fau9JnRxq"

suite "bcrypt (legacy $2a$ harus tetap valid)":
  test "vektor uji $2a$ (hash legacy fond)":
    check verifyPassword("password", hash2a)

  test "password salah":
    check not verifyPassword("Password", hash2a)
    check not verifyPassword("passwordx", hash2a)

  test "varian $2b$ masih bisa dibaca":
    check verifyPassword("password", hash2b)

suite "bcrypt (generate baru)":
  test "D-12: prefix wajib $2a$, cost 10, panjang 60":
    let h = hashPassword("rahasia-sekali")
    check h.len == 60
    check h.startsWith("$2a$10$")

  test "bulat-balik, termasuk password non-ASCII":
    let h = hashPassword("pässwörd☃")
    check verifyPassword("pässwörd☃", h)
    check not verifyPassword("pässwörd", h)

  test "password sama, hash berbeda (salt acak)":
    check hashPassword("sama") != hashPassword("sama")

  test "rounds di luar 4..31 ditolak":
    expect ValueError:
      discard genSalt(rounds = 3)
    expect ValueError:
      discard genSalt(rounds = 32)

suite "bcrypt (verifikasi tidak pernah melempar)":
  test "masukan rusak/asing -> false, bukan exception":
    check not verifyPassword("x", "")
    check not verifyPassword("x", "bukan-hash")
    check not verifyPassword("x", "$2a$10$terlalupendek")
    check not verifyPassword("x", "$9x$10$" & repeat('a', 53))
    check not verifyPassword("", "")
    check not verifyPassword("", hash2a)
