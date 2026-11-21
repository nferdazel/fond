## Test integrasi `src/db.nim` (item N04).
##
## Butuh PostgreSQL lokal (lihat NIM_BACKLOG.local.md / laporan N04):
##   host=/tmp port=15433 dbname=fond_dev user=fond_app password=fond_app
##
## Test membuat schema-nya sendiri (`nm_test`) dan menghapusnya di akhir —
## tidak menyentuh tabel lain di database yang sama.

import std/[options, strutils, times, unittest]

import ../src/config
import ../src/db as dbmod
import ./helpers

const
  testSchema = "nm_test"

let db = openDb(testCfg("fond_dev"))

# --- setup -----------------------------------------------------------------
discard db.exec("DROP SCHEMA IF EXISTS " & testSchema & " CASCADE")
discard db.exec("CREATE SCHEMA " & testSchema)
discard db.exec("""CREATE TABLE nm_test.t (
  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  amount numeric(12,2),
  d date,
  ts timestamptz,
  label text,
  flag boolean
)""")

proc reset() =
  discard db.exec("TRUNCATE nm_test.t RESTART IDENTITY")

suite "db.nim (N04)":

  test "numeric(12,2) dibaca sebagai teks apa adanya (bukan float)":
    reset()
    discard db.exec("INSERT INTO nm_test.t (amount) VALUES (?)", arg("1234.50"))
    discard db.exec("INSERT INTO nm_test.t (amount) VALUES (?)", arg("0.10"))
    let rows = db.queryRows("SELECT amount FROM nm_test.t ORDER BY id")
    require rows.len == 2
    check rows[0].str("amount") == "1234.50" # bukan "1234.5"
    check rows[1].str("amount") == "0.10" # bukan "0.1"

  test "date dibaca bulat-balik":
    reset()
    discard db.exec("INSERT INTO nm_test.t (d) VALUES (?)", arg("2026-10-12"))
    let row = db.queryOne("SELECT d FROM nm_test.t")
    require row.isSome
    check row.get.str("d") == "2026-10-12"

  test "timestamptz dibaca bulat-balik":
    reset()
    discard db.exec("INSERT INTO nm_test.t (ts) VALUES (?)",
      arg("2026-10-12T08:30:00+07:00"))
    # Diformat eksplisit ke UTC supaya hasil tak tergantung TimeZone server.
    let row = db.queryOne(
      """SELECT to_char(ts AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS') AS ts_utc
         FROM nm_test.t""")
    require row.isSome
    check row.get.str("ts_utc") == "2026-10-12T01:30:00"

  test "text & boolean":
    reset()
    discard db.exec("INSERT INTO nm_test.t (label, flag) VALUES (?, ?)",
      arg("halo"), arg(true))
    let row = db.queryOne("SELECT label, flag FROM nm_test.t")
    require row.isSome
    check row.get.str("label") == "halo"
    check row.get.boolv("flag") == true
    # boolean NULL (baris tanpa flag) tidak dianggap false diam-diam
    discard db.exec("INSERT INTO nm_test.t (label) VALUES (?)", arg("tanpa-flag"))
    let nullFlag = db.queryOne(
      "SELECT flag FROM nm_test.t WHERE label = ?", arg("tanpa-flag"))
    require nullFlag.isSome
    check nullFlag.get.isNull("flag")

  test "NULL dibedakan dari string kosong":
    reset()
    discard db.exec("INSERT INTO nm_test.t (label) VALUES (?)", argNull())
    discard db.exec("INSERT INTO nm_test.t (label) VALUES (?)", arg(""))
    let rows = db.queryRows("SELECT label FROM nm_test.t ORDER BY id")
    require rows.len == 2
    check rows[0].isNull("label")
    check rows[0].str("label") == "" # NULL → ""
    check rows[0].optStr("label").isNone
    check not rows[1].isNull("label")
    check rows[1].str("label") == ""
    check rows[1].optStr("label").get == ""

  test "exec mengembalikan jumlah baris terpengaruh":
    reset()
    discard db.exec("INSERT INTO nm_test.t (label) VALUES (?), (?), (?)",
      arg("a"), arg("b"), arg("c"))
    check db.exec("UPDATE nm_test.t SET label = ?", arg("z")) == 3
    check db.exec("UPDATE nm_test.t SET label = ? WHERE id = ?",
      arg("x"), arg(999999)) == 0
    check db.exec("DELETE FROM nm_test.t") == 3

  test "queryOne kosong → none":
    reset()
    check db.queryOne("SELECT label FROM nm_test.t WHERE id = ?",
      arg(999999)).isNone

  test "withTx sukses → commit":
    reset()
    db.withTx:
      discard db.exec("INSERT INTO nm_test.t (label) VALUES (?)", arg("simpan"))
    check db.queryRows("SELECT label FROM nm_test.t").len == 1

  test "withTx error → rollback nyata":
    reset()
    expect DbError:
      db.withTx:
        discard db.exec("INSERT INTO nm_test.t (label) VALUES (?)",
          arg("harus-hilang"))
        raise newException(DbError, "boom")
    # Bukti: baris yang di-insert tidak ada.
    check db.queryRows("SELECT label FROM nm_test.t").len == 0

  test "20 kueri berurutan dari pool tidak kehabisan koneksi":
    for i in 0 ..< 20:
      let row = db.queryOne("SELECT ?::int AS n", arg(i))
      require row.isSome
      check row.get.intv("n") == i

# --- A-19: statement_timeout ------------------------------------------------
suite "statement_timeout":
  test "terpasang di tiap koneksi pool; kueri menggantung jadi DbError":
    check db.queryOne("SELECT current_setting('statement_timeout') AS t")
      .get.str("t") == "30s"
    # Koneksi baru (pool membuka sendiri) juga harus mendapat batas yang sama.
    let lain = openDb(testCfg("fond_dev"))
    check lain.queryOne("SELECT current_setting('statement_timeout') AS t")
      .get.str("t") == "30s"
    lain.close()

    # Bukti mekanismenya: dengan batas kecil, kueri menggantung gagal sebagai
    # DbError (tidak menahan event loop selamanya).
    discard db.execRaw("SET statement_timeout = '100ms'")
    var kena = false
    try:
      discard db.queryOne("SELECT pg_sleep(1)")
    except dbmod.DbError:
      kena = true
    check kena
    discard db.execRaw("SET statement_timeout = '30s'")

# --- A-19: statement_timeout ------------------------------------------------
suite "koneksi mati":
  test "openDb ke port tertutup gagal berbatas waktu dengan pesan jelas":
    ## Tanpa `PGCONNECT_TIMEOUT`, `pqsetdbLogin` sinkron bisa menahan seluruh
    ## proses sampai SYN-retry OS habis. Port 1 di localhost menolak seketika,
    ## jadi ini menguji jalur error-nya; batas waktunya menjaga test sendiri
    ## (kalau timeout env-nya hilang, test ini menggantung, bukan lulus).
    var cfg = testCfg("fond_dev")
    cfg.dbPort = 1
    let mulai = epochTime()
    var pesan = ""
    try:
      openDb(cfg).close()
    except dbmod.DbError as e:
      pesan = e.msg
    let detik = epochTime() - mulai
    check pesan.contains("gagal koneksi PostgreSQL")
    check pesan.contains(":1/fond_dev")
    check detik < 15.0

# --- teardown --------------------------------------------------------------
discard db.exec("DROP SCHEMA " & testSchema & " CASCADE")
db.close()
