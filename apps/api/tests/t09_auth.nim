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

const harnessPassword = "harness-secret"

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_auth", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false)

proc findMigrationsDir(): string =
  ## Cari direktori migrasi dari cwd ke atas, supaya test jalan baik dari
  ## `apps/api` maupun dari akar repo.
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "apps" / "api" / "db" / "migration"
    if dirExists(cand):
      return cand
    let parent = parentDir(d)
    if parent == d:
      break
    d = parent
  raise newException(ValueError,
    "direktori migrasi tidak ditemukan dari " & getCurrentDir())

let db = openDb(testCfg())

proc resetSchema() =
  ## Idempoten: buang skema lalu bangun ulang dari migrasi asli.
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")
  let res = runMigrations(db, findMigrationsDir())
  doAssert res.applied.len == 11, "migrasi tidak lengkap: " & $res.applied.len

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
    resetSchema()
    check db.needsBootstrap()
    check db.countUsers() == 0
    for tabel in ["app_user", "user_session"]:
      let row = db.queryOne(
        "SELECT count(*) AS n FROM information_schema.tables " &
          "WHERE table_schema = 'public' AND table_name = ?", arg(tabel))
      check row.get.intv("n") == 1

  test "owner pertama dibuat, yang kedua ditolak":
    resetSchema()
    let id = addOwner()
    check id > 0
    check not db.needsBootstrap()
    check db.countUsers() == 1

    let lagi = db.bootstrapOwner("lain", "Lain", "lain@example.test", "rahasia")
    check lagi.isNone
    check db.countUsers() == 1

  test "hash tersimpan bcrypt $2a$ cost 10 (diterima Elytron Java)":
    resetSchema()
    discard addOwner()
    let row = db.queryOne("SELECT password_hash FROM app_user WHERE username = ?",
      arg("harness"))
    let hash = row.get.str("password_hash")
    # D-12: Elytron menolak $2b$, jadi prefix wajib $2a$.
    check hash.startsWith("$2a$10$")
    check verifyPassword(harnessPassword, hash)
    check not verifyPassword("salah", hash)

suite "login":
  test "kredensial benar, salah, dan user tidak dikenal":
    resetSchema()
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
    resetSchema()
    discard addOwner()
    discard db.exec("UPDATE app_user SET active = false WHERE username = ?",
      arg("harness"))
    check db.login("harness", harnessPassword).isNone

  test "sesi disimpan sebagai hash, bukan token mentah":
    resetSchema()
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
    resetSchema()
    discard addOwner()
    check db.login("harness", "salah").isNone
    check db.queryOne("SELECT 1 AS x FROM user_session").isNone

suite "verifikasi sesi":
  test "token sah diterima, token kosong/sampah ditolak":
    resetSchema()
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token

    let user = db.authenticate(token)
    check user.isSome
    check user.get.username == "harness"

    check db.authenticate("").isNone
    check db.authenticate("   ").isNone
    check db.authenticate("token-palsu").isNone

  test "authenticate meng-update last_seen_at":
    resetSchema()
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token
    let hash = tokenHash(token)
    check sessionRow(hash).get.isNull("last_seen_at")
    discard db.authenticate(token)
    check not sessionRow(hash).get.isNull("last_seen_at")

  test "sesi kedaluwarsa ditolak":
    resetSchema()
    let id = addOwner()
    let hash = tokenHash("token-kedaluwarsa")
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, ?, now() - interval '1 hour')", arg($id), arg(hash))
    check db.authenticate("token-kedaluwarsa").isNone

  test "logout menghapus sesi":
    resetSchema()
    discard addOwner()
    let token = db.login("harness", harnessPassword).get.token
    check db.authenticate(token).isSome
    db.logout(token)
    check db.authenticate(token).isNone
    check db.queryOne("SELECT 1 AS x FROM user_session").isNone

  test "sesi kedaluwarsa dibersihkan":
    resetSchema()
    let id = addOwner()
    discard db.exec("INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, ?, now() - interval '1 hour')", arg($id),
      arg(tokenHash("basi")))
    let hidup = db.login("harness", harnessPassword).get.token
    check db.deleteExpiredSessions() == 1
    check db.authenticate(hidup).isSome

  test "sesi user non-aktif tidak lagi berlaku (A-36)":
    resetSchema()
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
