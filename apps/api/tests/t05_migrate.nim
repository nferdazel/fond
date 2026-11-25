## Test integrasi runner migrasi `src/migrate.nim` (item N05).
##
## Butuh PostgreSQL lokal (lihat NIM_PLAN.local.md §9) dan database `fond_mig`
## yang dibuat sekali oleh superuser, mis.:
##   CREATE DATABASE fond_mig OWNER fond_app;
##
## Test memakai schema `public` milik `fond_mig`, lalu mengembalikannya ke
## keadaan kosong di akhir — jadi bisa dijalankan ulang tanpa sisa.

import std/[algorithm, options, os, strutils, tables, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ./helpers

const
  expectedChecksums = {
    "1": -1540634138, "2": 1426932328, "3": -797280325, "4": 2109165338,
    "5": 1588030470, "6": -1989091293, "7": 863902269, "8": 615325679,
    "9": 1974725246, "10": 396332792, "11": 1560031987,
  }.toTable
    ## Kolom `checksum` di `flyway_schema_history` DB `fond_nim` (hasil Flyway),
    ## dibaca langsung dari VPS pada N05. Runner harus menghasilkan angka yang
    ## sama persis. Versi di luar daftar ini (V12+) belum punya pembanding dari
    ## Flyway, jadi hanya dicatat -- jumlahnya tetap diuji lewat direktori.

proc versiAngka(nama: string): int =
  parseInt(nama[1 ..< nama.find("__")])

proc versiDariDir(dir: string): seq[string] =
  ## Urutan versi numerik (V2 sebelum V10), dihitung dari direktori: menambah
  ## migrasi baru tidak boleh memerahkan berkas ini (AC-1.1). Hanya bentuk yang
  ## juga diterima runner yang dihitung, jadi `V16.sql` atau `V1__.sql` dilewati
  ## alih-alih memicu `parseInt` yang gagal dengan ValueError tanpa nama berkas.
  var pasangan: seq[(int, string)]
  for kind, path in walkDir(dir):
    let nama = extractFilename(path)
    if kind == pcFile and namaMigrasiSah(nama):
      pasangan.add (versiAngka(nama), nama)
  pasangan.sort(proc (a, b: (int, string)): int = cmp(a[0], b[0]))
  for p in pasangan:
    result.add $p[0]

let db = openDb(testCfg("fond_mig"))

proc resetSkemaKosong() =
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")

# --- setup: DB bersih, lalu jalankan migrasi sekali ------------------------
resetSkemaKosong()
let migrationsDir = findMigrationsDir()
let jumlah = jumlahMigrasi(migrationsDir)
let expectedVersions = versiDariDir(migrationsDir)
let first = runMigrations(db, migrationsDir)

suite "migrate.nim (N05)":

  test "DB kosong → semua migrasi dijalankan, urut versi numerik":
    # Directory-derived counts let a deleted file pass (Adit M2): a fresh DB has
    # no history row to trip the "hilang" check, so the floor is explicit.
    check jumlah >= 15
    check first.applied.len == jumlah
    check first.skipped.len == 0
    check first.applied == expectedVersions # V2 sebelum V10

  test "idempoten: jalan ulang → applied kosong, skipped semua":
    let second = runMigrations(db, migrationsDir)
    check second.applied.len == 0
    check second.skipped.len == jumlah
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

  test "data seed V6/V7/V12/V14/V16: 13 monitor, Postgres Database bertipe tcp":
    # V12 mengganti nama 'Postgres TCP' -> 'Postgres Database' (tetap kind tcp),
    # V14 menghapus pasangan Skyward, V12 menghapus 'Qouver WWW'. Angka 13 adalah
    # hasil akhir rangkaian seed itu, bukan jumlah baris V6 (10), V6+V7 (11), atau
    # V6+V7+V16 sebelum V12/V14 menghapus dua baris (12).
    let row = db.queryOne("SELECT count(*) AS n FROM monitor")
    require row.isSome
    check row.get.intv("n") == 13
    let tcp = db.queryOne(
      "SELECT kind FROM monitor WHERE name = ?", arg("Postgres Database"))
    require tcp.isSome
    check tcp.get.str("kind") == "tcp"
    for nama in ["Skyward Web", "Skyward API", "Qouver WWW", "CBS Web"]:
      let hilang = db.queryOne(
        "SELECT count(*) AS n FROM monitor WHERE name = ?", arg(nama))
      require hilang.isSome
      check hilang.get.intv("n") == 0

  test "checksum riwayat cocok persis dengan Flyway":
    let rows = db.queryRows(
      "SELECT version, description, type, script, checksum, installed_by " &
      "FROM flyway_schema_history WHERE success = true ORDER BY installed_rank")
    require rows.len == jumlah
    for r in rows:
      let v = r.str("version")
      if expectedChecksums.hasKey(v):
        check r.intv("checksum") == expectedChecksums[v]
      else:
        check r.intv("checksum") != 0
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

  test "berkas bercacat bentuk tidak dihitung dan tidak memicu ValueError":
    # `V16.sql` (tanpa deskripsi) dan `V99__.sql` (deskripsi kosong) ditolak
    # runner, jadi penghitung di sini harus menolak yang sama; `versiDariDir`
    # melewatinya alih-alih `parseInt` pada potongan nama yang kosong.
    let tmp = getTempDir() / "fond_mig_cacat"
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    for kind, path in walkDir(migrationsDir):
      if kind == pcFile and namaMigrasiSah(extractFilename(path)):
        copyFile(path, tmp / extractFilename(path))
    check jumlahMigrasi(tmp) == jumlah
    check versiDariDir(tmp) == expectedVersions

    writeFile(tmp / "V16.sql", "select 1")
    writeFile(tmp / "V99__.sql", "select 1")
    check jumlahMigrasi(tmp) == jumlah          # keduanya dilewati
    check versiDariDir(tmp) == expectedVersions  # dan tidak meledak

    writeFile(tmp / "V17__tambahan.sql", "select 1")
    check jumlahMigrasi(tmp) == jumlah + 1
    check versiDariDir(tmp)[^1] == "17"
    removeDir(tmp)

# --- teardown: kembalikan ke DB kosong -------------------------------------
resetSkemaKosong()
db.close()
