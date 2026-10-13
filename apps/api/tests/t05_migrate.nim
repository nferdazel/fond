## Test integrasi runner migrasi `src/migrate.nim` (item N05).
##
## Butuh PostgreSQL lokal (lihat NIM_PLAN.local.md §9) dan database `fond_mig`
## yang dibuat sekali oleh superuser, mis.:
##   CREATE DATABASE fond_mig OWNER fond_app;
##
## Test memakai schema `public` milik `fond_mig`, lalu mengembalikannya ke
## keadaan kosong di akhir — jadi bisa dijalankan ulang tanpa sisa.

import std/[options, os, strutils, tables, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate

const
  expectedChecksums = {
    "1": -1540634138, "2": 1426932328, "3": -797280325, "4": 2109165338,
    "5": 1588030470, "6": -1989091293, "7": 863902269, "8": 615325679,
    "9": 1974725246, "10": 396332792, "11": 1560031987,
  }.toTable
    ## Kolom `checksum` di `flyway_schema_history` DB `fond_nim` (hasil Flyway),
    ## dibaca langsung dari VPS pada N05. Runner harus menghasilkan angka yang
    ## sama persis.

const expectedVersions = @[
  "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"]

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_mig", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false)

proc findMigrationsDir(): string =
  ## Cari `apps/api/db/migration` dari cwd ke atas, supaya
  ## test jalan baik dari `apps/api` maupun dari akar repo.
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
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")

# --- setup: DB bersih, lalu jalankan migrasi sekali ------------------------
resetSchema()
let migrationsDir = findMigrationsDir()
let first = runMigrations(db, migrationsDir)

suite "migrate.nim (N05)":

  test "DB kosong → 11 migrasi dijalankan, urut versi numerik":
    check first.applied.len == 11
    check first.skipped.len == 0
    check first.applied == expectedVersions # V2 sebelum V10

  test "idempoten: jalan ulang → applied kosong, skipped 11":
    let second = runMigrations(db, migrationsDir)
    check second.applied.len == 0
    check second.skipped.len == 11
    check second.skipped == expectedVersions

  test "tabel hasil migrasi terbentuk":
    for t in ["client", "project", "invoice", "invoice_item", "payment",
              "app_user", "user_session", "monitor", "check_result",
              "incident", "push_heartbeat"]:
      let row = db.queryOne(
        "SELECT count(*) AS n FROM information_schema.tables " &
        "WHERE table_schema = 'public' AND table_name = ?", arg(t))
      require row.isSome
      check row.get.intv("n") == 1
    # V4/V8: tabel lama benar-benar hilang.
    for t in ["time_entry", "expense"]:
      let row = db.queryOne(
        "SELECT count(*) AS n FROM information_schema.tables " &
        "WHERE table_schema = 'public' AND table_name = ?", arg(t))
      require row.isSome
      check row.get.intv("n") == 0

  test "data seed V6/V7 masuk (11 monitor, satu tcp)":
    let row = db.queryOne("SELECT count(*) AS n FROM monitor")
    require row.isSome
    check row.get.intv("n") == 11
    let tcp = db.queryOne(
      "SELECT kind FROM monitor WHERE name = ?", arg("Postgres TCP"))
    require tcp.isSome
    check tcp.get.str("kind") == "tcp"

  test "checksum riwayat cocok persis dengan Flyway":
    let rows = db.queryRows(
      "SELECT version, description, type, script, checksum, installed_by " &
      "FROM flyway_schema_history WHERE success = true ORDER BY installed_rank")
    require rows.len == 11
    for r in rows:
      let v = r.str("version")
      check expectedChecksums.hasKey(v)
      if expectedChecksums.hasKey(v):
        check r.intv("checksum") == expectedChecksums[v]
      check r.str("type") == "SQL"
      check r.str("script").startsWith("db/migration/V" & v & "__")
      check r.str("script").endsWith(".sql")
      check r.str("installed_by") == "fond_app"

  test "direktori migrasi tidak ada → gagal keras (bukan 0 migrasi diam-diam)":
    # Ditemukan saat menulis t09: path migrasi yang salah membuat runner
    # melaporkan applied=0 tanpa keluhan. App memanggil ini saat start, jadi
    # path salah harus berisik.
    expect dbmod.DbError:
      discard runMigrations(db, "/tidak/ada/direktori/migrasi")

  test "berkas migrasi tercatat yang berubah → gagal keras (drift checksum)":
    # Tanpa cek ini, "jangan menyunting migrasi lama" hanya imbauan: skema bisa
    # bergeser antar-environment tanpa ada yang tahu.
    let tmp = getTempDir() / "fond_mig_drift"
    if dirExists(tmp): removeDir(tmp)
    createDir(tmp)
    for kind, path in walkDir(migrationsDir):
      if kind == pcFile and path.endsWith(".sql"):
        copyFile(path, tmp / extractFilename(path))
    let target = tmp / "V11__push_heartbeat_unique.sql"
    writeFile(target, readFile(target) & "\n-- suntingan tak sah\n")

    var pesan = ""
    try:
      discard runMigrations(db, tmp)
    except dbmod.DbError as e:
      pesan = e.msg
    check pesan.contains("checksum")
    check pesan.contains("V11")
    removeDir(tmp)

  test "berkas migrasi tercatat yang hilang → gagal keras":
    let tmp = getTempDir() / "fond_mig_kurang"
    if dirExists(tmp): removeDir(tmp)
    createDir(tmp)
    for kind, path in walkDir(migrationsDir):
      if kind == pcFile and path.endsWith(".sql") and
          extractFilename(path) != "V11__push_heartbeat_unique.sql":
        copyFile(path, tmp / extractFilename(path))

    var pesan = ""
    try:
      discard runMigrations(db, tmp)
    except dbmod.DbError as e:
      pesan = e.msg
    check pesan.contains("V11")
    check pesan.contains("tidak ada")
    removeDir(tmp)

  test "direktori migrasi kosong → gagal keras":
    let kosong = getTempDir() / "fond_mig_kosong"
    if dirExists(kosong):
      removeDir(kosong)
    createDir(kosong)
    defer: removeDir(kosong)
    expect dbmod.DbError:
      discard runMigrations(db, kosong)

# --- teardown: kembalikan ke DB kosong -------------------------------------
resetSchema()
db.close()
