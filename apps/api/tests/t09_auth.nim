## Test N09: repository + service auth terhadap Postgres lokal.
##
## Cara jalan (cwd harus `apps/api`, sama seperti test lain):
##   nim c -r --hints:off tests/t09_auth.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_auth
## user=fond_app password=fond_app.
##
## Skema direset lalu dibangun dari 11 migrasi **asli** repo Java, jadi SQL auth
## diuji terhadap skema sebenarnya — bukan skema karangan test.

import std/[options, os, strutils, unittest]

import ../src/auth/[bcrypt, repository, service, tokens]
import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ./helpers

const harnessPassword = "harness-secret"

let db = openDb(testCfg("fond_auth"))

proc addOwner(username = "harness"): int64 =
  let created = db.bootstrapOwner(username, "Harness Owner",
    "harness@example.test", harnessPassword)
  doAssert created.isSome, "bootstrap gagal"
  created.get.id

proc sessionRow(hash: string): Option[dbmod.Row] =
  db.queryOne("SELECT token_hash, last_seen_at, expires_at FROM user_session " &
    "WHERE token_hash = ?", arg(hash))

suite "token sesi":
  test "tokenHash sama dengan vektor resmi SHA-256":
    # Penjaga dependensi nimcrypto (D-14): kalau implementasi hash berubah,
    # test ini yang gagal lebih dulu.
    check tokenHash("abc") ==
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    check tokenHash("") ==
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

  test "token acak: 32 byte, base64url, tanpa padding":
    let a = generateToken()
    let b = generateToken()
    check a.len == 43            # 32 byte -> 43 karakter tanpa padding
    check b.len == 43
    check a != b                 # praktis tak mungkin sama
    check not a.contains('=')
    check not a.contains('+')
    check not a.contains('/')

suite "bootstrap":
  test "skema hasil migrasi asli siap dipakai":
    resetSchema(db)
    check db.needsBootstrap()
    check db.countUsers() == 0
    for tabel in ["app_user", "user_session"]:
      let row = db.queryOne(
        "SELECT count(*) AS n FROM information_schema.tables " &
          "WHERE table_schema = 'public' AND table_name = ?", arg(tabel))
      check row.get.intv("n") == 1

  test "owner pertama dibuat, yang kedua ditolak":
    resetSchema(db)
    let id = addOwner()
    check id > 0
    check not db.needsBootstrap()
    check db.countUsers() == 1

    let lagi = db.bootstrapOwner("lain", "Lain", "lain@example.test", "rahasia")
    check lagi.isNone
    check db.countUsers() == 1

  test "hash tersimpan bcrypt $2a$ cost 12 (F-15)":
    resetSchema(db)
    discard addOwner()
    let row = db.queryOne("SELECT password_hash FROM app_user WHERE username = ?",
      arg("harness"))
    let hash = row.get.str("password_hash")
    # D-12: Elytron menolak $2b$, jadi prefix wajib $2a$. F-15: cost 12.
    check hash.startsWith("$2a$12$")
    check verifyPassword(harnessPassword, hash)
    check not verifyPassword("salah", hash)

suite "login":
  test "needsRehash: cost lama true, cost sekarang false, bentuk asing false":
    check needsRehash(hashPassword("apa-saja", rounds = 10))
    check not needsRehash(hashPassword("apa-saja"))
    check not needsRehash("$2b$10$abcdefghijklmnopqrstuvwxyz0123456789012345678901234567")
    check not needsRehash("bukan-hash")

  test "login menaikkan hash cost 10 ke cost 12 (rehash-on-login)":
    resetSchema(db)
    discard addOwner()
    # Turunkan hash ke cost 10 seperti baris lama di DB produksi.
    let lama = hashPassword(harnessPassword, rounds = 10)
    check lama.startsWith("$2a$10$")
    discard db.exec("UPDATE app_user SET password_hash = ? WHERE username = ?",
      arg(lama), arg("harness"))

    let ok = db.login("harness", harnessPassword)
    check ok.isSome
    let baru = db.queryOne(
      "SELECT password_hash FROM app_user WHERE username = ?",
      arg("harness")).get.str("password_hash")
    check baru.startsWith("$2a$12$")
    check baru != lama
    check verifyPassword(harnessPassword, baru)

  test "kredensial benar, salah, dan user tidak dikenal":
    resetSchema(db)
    discard addOwner()

    let ok = db.login("harness", harnessPassword)
    check ok.isSome
    check ok.get.user.username == "harness"
    check ok.get.user.displayName == "Harness Owner"
    check ok.get.user.role == "owner"
    check ok.get.user.active

    check db.login("harness", "salah").isNone
    check db.login("tidak-ada", harnessPassword).isNone

  test "user non-aktif tidak bisa login":
    resetSchema(db)
    discard addOwner()
    discard db.exec("UPDATE app_user SET active = false WHERE username = ?",
      arg("harness"))
    check db.login("harness", harnessPassword).isNone

  test "sesi disimpan sebagai hash, bukan token mentah":
    resetSchema(db)
    let id = addOwner()
    let token = db.login("harness", harnessPassword).get.token

    check token.len == 43
    check db.queryOne("SELECT 1 AS x FROM user_session WHERE token_hash = ?",
      arg(token)).isNone          # token mentah TIDAK ada di DB
    let stored = sessionRow(tokenHash(token))
    check stored.isSome
    check stored.get.isNull("last_seen_at")
    check db.queryOne("SELECT 1 AS x FROM user_session WHERE user_id = ?",
      arg($id)).isSome

  test "password salah tidak membuat sesi":
    resetSchema(db)
    discard addOwner()
    check db.login("harness", "salah").isNone
    check db.queryOne("SELECT 1 AS x FROM user_session").isNone

suite "verifikasi sesi":
  test "token sah diterima, token kosong/sampah ditolak":
    resetSchema(db)
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token

    let user = db.authenticate(token)
    check user.isSome
    check user.get.username == "harness"

    check db.authenticate("").isNone
    check db.authenticate("   ").isNone
    check db.authenticate("token-palsu").isNone

  test "authenticate meng-update last_seen_at":
    resetSchema(db)
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token
    let hash = tokenHash(token)
    check sessionRow(hash).get.isNull("last_seen_at")
    discard db.authenticate(token)
    check not sessionRow(hash).get.isNull("last_seen_at")

  test "sesi kedaluwarsa ditolak":
    resetSchema(db)
    let id = addOwner()
    let hash = tokenHash("token-kedaluwarsa")
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, ?, now() - interval '1 hour')", arg($id), arg(hash))
    check db.authenticate("token-kedaluwarsa").isNone

  test "logout menghapus sesi":
    resetSchema(db)
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token
    check db.authenticate(token).isSome
    db.logout(token)
    check db.authenticate(token).isNone
    check db.queryOne("SELECT 1 AS x FROM user_session").isNone

  test "sesi kedaluwarsa dibersihkan":
    resetSchema(db)
    let id = addOwner()
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, ?, now() - interval '1 hour')", arg($id),
      arg(tokenHash("basi")))
    let hidup = db.login("harness", harnessPassword).get.token
    check db.deleteExpiredSessions() == 1
    check db.authenticate(hidup).isSome

  test "sesi user non-aktif tidak lagi berlaku (A-36)":
    resetSchema(db)
    discard db.bootstrapOwner("owner", "Owner", "o@example.test",
      "rahasia-owner")
    let sesi = db.login("owner", "rahasia-owner").get
    check db.authenticate(sesi.token).isSome

    # Java tidak menyaring `active` di query sesi (dan tidak ada UI untuk
    # menonaktifkan user), jadi sesi 14 hari tetap hidup. Di sini sesi dicabut —
    # penyimpangan sengaja, arahnya lebih aman.
    discard db.execRaw(
      "UPDATE app_user SET active = false WHERE username = 'owner'")
    check db.authenticate(sesi.token).isNone
