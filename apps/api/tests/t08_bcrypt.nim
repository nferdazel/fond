## N08/D-11/D-12 — bcrypt: verifikasi hash legacy + generate hash baru.
##
## Vektor di bawah **diverifikasi independen** saat probe N08 (python `bcrypt` 5.0
## dan Apache `htpasswd`/crypt_blowfish menghasilkan nilai yang sama):
## vektor contoh pertama yang dipakai di brief orkestrator ternyata SALAH, jadi
## jangan pernah "memperbaiki" test dengan vektor yang tidak bisa dibuktikan.
##
## Catatan: di build debug satu hash ~267 ms; produksi wajib `-d:release` (~57 ms).
## offline: no database, no network

import std/[asyncdispatch, strutils, threadpool, unittest]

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
  test "D-12: prefix wajib $2a$, cost 12 (F-15), panjang 60":
    let h = hashPassword("rahasia-sekali")
    check h.len == 60
    check h.startsWith("$2a$12$")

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

suite "async seam (offload dari event loop)":

  test "verifyPasswordAsync memberi jawaban yang sama dengan versi sinkron":
    # Handler HTTP memakai versi async supaya satu hash 250 ms tidak membekukan
    # SSE + scheduler. Hasilnya harus identik, termasuk untuk hash rusak.
    check waitFor verifyPasswordAsync("password", hash2a)
    check not waitFor verifyPasswordAsync("Password", hash2a)
    check not waitFor verifyPasswordAsync("x", "bukan-hash")

  test "hashPasswordAsync menghasilkan $2a$ yang bisa diverifikasi":
    let h = waitFor hashPasswordAsync("rahasia-async")
    check h.startsWith("$2a$")
    check verifyPassword("rahasia-async", h)

  test "event loop tetap jalan selama hash berlangsung":
    # Bukti perilakunya, bukan sekadar kompilasi: loop harus bisa memproses
    # giliran selama worker hashing.
    var giliran = 0
    proc hitung() {.async.} =
      let fv = spawn verifyPassword("password", hash2a)
      while not isReady(fv):
        inc giliran
        await sleepAsync(1)
      check ^fv

    proc jalan() {.async.} =
      await hitung()

    waitFor jalan()
    check giliran > 0
