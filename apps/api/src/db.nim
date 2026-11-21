## Lapisan DB: libpq (paket `db_connector`) + pool koneksi sederhana.
##
## Kontraknya beku di NIM_PLAN.local.md §8. Dua aturan membentuk modul ini:
##   * SQL selalu berparameter — nilai tak pernah dirangkai ke teks SQL.
##   * Semua nilai dibaca sebagai string (D-03) — `numeric` tak lewat float,
##     jadi skala aslinya utuh (`1234.50` tetap `1234.50`).
##
## libpq (`PQexecParams`) memakai penanda `$1, $2, ...`. Karena kontrak memakai
## `?` (sepola jOOQ), `?` diterjemahkan ke `$n` — nilai tetap dikirim di luar
## teks SQL, jadi tidak ada interpolasi.

import std/[options, os, strutils, tables]

import db_connector/postgres

import config

type
  DbError* = object of CatchableError
    ## Error lapisan DB. Pesannya selalu memuat pesan libpq — tidak pernah sink.

  Arg* = object ## Parameter kueri; `isNull` memisahkan NULL dari "".
    isNull*: bool
    text*: string

  Cell = object
    isNull: bool
    text: string

  Row* = object ## Satu baris hasil; dibaca lewat `str`/`intv`/`boolv`.
    cells: Table[string, Cell]

  Rows* = seq[Row]

  Db* = ref object
    cfg: Config
    idle: seq[PPGconn] ## koneksi menganggur yang siap dipinjam
    total: int         ## total koneksi dibuka (idle + sedang dipakai)
    tx: PPGconn        ## koneksi transaksi aktif; nil bila tak di transaksi

const
  maxConns = 5
    ## Parity `quarkus.datasource.jdbc.max-size=5` versi Java.
  maxSqlInError = 200
    ## SQL yang disertakan di pesan error dipotong sepanjang ini.
  connectTimeoutSec* = 5
    ## Batas `pqsetdbLogin`. libpq bawaannya 0 = tanpa batas, jadi DB yang
    ## routable tapi tidak menjawab membekukan SELURUH proses (kueri libpq
    ## sinkron di event loop) sampai SYN-retry OS habis. Env pemanggil yang
    ## sudah mengisi `PGCONNECT_TIMEOUT` tetap dihormati.

# ---------------------------------------------------------------------------
# Arg
# ---------------------------------------------------------------------------

proc arg*(s: string): Arg = Arg(isNull: false, text: s)

proc arg*(i: int): Arg = Arg(isNull: false, text: $i)

proc arg*(b: bool): Arg = Arg(isNull: false, text: (if b: "true" else: "false"))

proc argNull*(): Arg = Arg(isNull: true, text: "")

# ---------------------------------------------------------------------------
# Koneksi & pool
# ---------------------------------------------------------------------------

proc describe(res: PPGresult, sql: string): string =
  let pgMsg =
    if res == nil: "libpq tidak mengembalikan hasil"
    else: ($pqresultErrorMessage(res)).strip
  let shortSql =
    if sql.len > maxSqlInError: sql[0 ..< maxSqlInError] & "…"
    else: sql
  result = "kueri DB gagal: " & pgMsg & " | sql: " & shortSql

proc connectDb(cfg: Config): PPGconn =
  # libpq membaca PGCONNECT_TIMEOUT dari environment, bukan argumen; set sekali
  # bila pemanggil belum menentukan batasnya sendiri.
  if getEnv("PGCONNECT_TIMEOUT", "").len == 0:
    putEnv("PGCONNECT_TIMEOUT", $connectTimeoutSec)
  let portStr = $cfg.dbPort
  let conn = pqsetdbLogin(cfg.dbHost.cstring, portStr.cstring, nil, nil,
    cfg.dbName.cstring, cfg.dbUser.cstring, cfg.dbPassword.cstring)
  if conn == nil:
    raise newException(DbError,
      "gagal koneksi PostgreSQL ke " & cfg.dbHost & ":" & $cfg.dbPort & "/" &
      cfg.dbName & ": libpq mengembalikan koneksi nol")
  if pqstatus(conn) != CONNECTION_OK:
    let msg = ($pqerrorMessage(conn)).strip
    pqfinish(conn)
    raise newException(DbError,
      "gagal koneksi PostgreSQL ke " & cfg.dbHost & ":" & $cfg.dbPort & "/" &
      cfg.dbName & " (" & cfg.dbUser & "): " & msg)
  # Kueri libpq sinkron dieksekusi di event loop: satu kueri yang menggantung
  # (lock, tabel membengkak) membekukan SELURUH proses — HTTP, SSE, scheduler
  # sekaligus — karena proses ini single-thread. Java tidak punya masalah ini
  # (thread per request). Batas 30 detik jauh di atas kueri normal modul ini
  # (semuanya pencarian berindeks) sehingga hanya menggigit saat ada yang rusak.
  let timeout = pqexec(conn, "SET statement_timeout = '30s'".cstring)
  if timeout == nil or pqresultStatus(timeout) != PGRES_COMMAND_OK:
    let msg = if timeout == nil: "pqexec nil" else: ($pqerrorMessage(conn)).strip
    if timeout != nil: pqclear(timeout)
    pqfinish(conn)
    raise newException(DbError,
      "gagal memasang statement_timeout pada koneksi baru: " & msg)
  pqclear(timeout)
  result = conn

proc openDb*(cfg: Config): Db =
  ## Buka pool dan uji koneksi pertama. DB mati → gagal keras di sini dengan
  ## pesan yang jelas, bukan error samar saat kueri pertama.
  result = Db(cfg: cfg, idle: @[], total: 0, tx: nil)
  let c = connectDb(cfg)
  result.idle.add c
  inc result.total

proc acquireConn(db: Db): PPGconn =
  ## Pinjam koneksi. Di dalam transaksi, selalu koneksi transaksi itu.
  if db.tx != nil:
    return db.tx
  while db.idle.len > 0:
    let c = db.idle.pop()
    if pqstatus(c) == CONNECTION_OK:
      return c
    pqfinish(c) # koneksi mati (mis. server restart) — buang
    dec db.total
  if db.total < maxConns:
    result = connectDb(db.cfg)
    inc db.total
    return
  raise newException(DbError,
    "pool koneksi habis (maksimum " & $maxConns & "); ada koneksi yang bocor?")

proc releaseConn(db: Db, c: PPGconn) =
  if c == db.tx:
    return # koneksi transaksi tidak kembali sampai withTx selesai
  if pqstatus(c) != CONNECTION_OK:
    pqfinish(c)
    dec db.total
    return
  db.idle.add c

proc close*(db: Db) =
  if db == nil:
    return
  for c in db.idle:
    pqfinish(c)
  db.idle.setLen(0)
  if db.tx != nil: # transaksi menggantung: pqfinish otomatis rollback
    pqfinish(db.tx)
    db.tx = nil
  db.total = 0

# ---------------------------------------------------------------------------
# Eksekusi berparameter
# ---------------------------------------------------------------------------

proc dollarize(sql: string): string =
  ## `?` → `$1, $2, ...`. Hanya penanda yang diganti, bukan nilainya.
  ##
  ## Batasan (sama seperti dbFormat bawaan db_connector): `?` di dalam literal
  ## string ikut diganti. Kueri fond tidak memakai literal berisi `?`.
  var n = 0
  result = newStringOfCap(sql.len + 16)
  for c in sql:
    if c == '?':
      inc n
      result.add '$'
      result.add $n
    else:
      result.add c

proc toParams(args: openArray[Arg]): cstringArray =
  ## Susun array parameter libpq. NULL dikirim sebagai pointer nil.
  let n = args.len
  if n == 0:
    return nil
  result = cast[cstringArray](alloc0(n * sizeof(cstring)))
  for i in 0 ..< n:
    if not args[i].isNull:
      result[i] = args[i].text.cstring

proc freeParams(p: cstringArray) =
  if p != nil:
    dealloc(cast[pointer](p))

template withBorrowed(db: Db, body: untyped) =
  ## Pinjam koneksi, jalankan body, kembalikan koneksi walau body error
  ## (supaya kueri yang gagal tidak membocorkan koneksi dari pool).
  block:
    let conn {.inject.} = acquireConn(db)
    try:
      body
    finally:
      releaseConn(db, conn)

proc exec*(db: Db, sql: string, args: varargs[Arg]): int =
  ## Jalankan perintah tulis; kembalikan jumlah baris terpengaruh.
  let sqlText = dollarize(sql)
  let params = toParams(args)
  defer:
    freeParams(params)
  withBorrowed(db):
    let res = pqexecParams(conn, sqlText.cstring, int32(args.len), nil, params,
      nil, nil, 0)
    if res == nil:
      raise newException(DbError, describe(res, sql))
    let status = pqresultStatus(res)
    if status == PGRES_COMMAND_OK:
      let tuples = $pqcmdTuples(res)
      result = if tuples.len == 0: 0 else: parseInt(tuples)
    elif status == PGRES_TUPLES_OK: # mis. INSERT ... RETURNING
      result = int(pqntuples(res))
    else:
      let msg = describe(res, sql)
      pqclear(res)
      raise newException(DbError, msg)
    pqclear(res)

proc execRaw*(db: Db, sql: string): int =
  ## Jalankan SQL **apa adanya** — tanpa terjemahan `?`→`$n`, tanpa parameter.
  ##
  ## Dipakai untuk DDL/migrasi: satu berkas bisa berisi beberapa pernyataan dan
  ## libpq menjalankannya lewat simple query protocol. JANGAN dipakai untuk kueri
  ## yang nilainya berasal dari input pengguna (itu tugas `exec`).
  withBorrowed(db):
    let res = pqexec(conn, sql.cstring)
    if res == nil:
      raise newException(DbError, describe(res, sql))
    let status = pqresultStatus(res)
    if status == PGRES_COMMAND_OK:
      let tuples = $pqcmdTuples(res)
      result = if tuples.len == 0: 0 else: parseInt(tuples)
    elif status == PGRES_TUPLES_OK:
      result = int(pqntuples(res))
    else:
      let msg = describe(res, sql)
      pqclear(res)
      raise newException(DbError, msg)
    pqclear(res)

proc queryRowsOnce(db: Db, sql, sqlText: string,
    args: varargs[Arg]): Rows =
  let params = toParams(args)
  defer:
    freeParams(params)
  withBorrowed(db):
    let res = pqexecParams(conn, sqlText.cstring, int32(args.len), nil, params,
      nil, nil, 0)
    if res == nil:
      raise newException(DbError, describe(res, sql))
    if pqresultStatus(res) != PGRES_TUPLES_OK:
      let msg = describe(res, sql)
      pqclear(res)
      raise newException(DbError, msg)
    let nrows = pqntuples(res)
    let ncols = pqnfields(res)
    result = newSeqOfCap[Row](nrows)
    for r in 0'i32 ..< nrows:
      var row = Row(cells: initTable[string, Cell]())
      for c in 0'i32 ..< ncols:
        let name = $pqfname(res, c)
        if pqgetisnull(res, r, c) == 1:
          row.cells[name] = Cell(isNull: true, text: "")
        else:
          row.cells[name] = Cell(isNull: false, text: $pqgetvalue(res, r, c))
      result.add row
    pqclear(res)

proc koneksiMati(msg: string): bool =
  ## Apakah pesan libpq berarti "koneksi ini sudah tidak bisa dipakai"? Hanya
  ## dua bentuk ini yang muncul saat server restart atau socket ditutup; kegagalan
  ## kueri biasa (constraint, timeout, sintaks) TIDAK termasuk, jadi tidak ada
  ## kueri yang dijalankan dua kali tanpa alasan.
  msg.contains("server closed the connection unexpectedly") or
    msg.contains("Connection reset by peer") or
    msg.contains("could not receive data from server")

proc queryRows*(db: Db, sql: string, args: varargs[Arg]): Rows =
  ## Jalankan SELECT; kembalikan semua baris sebagai string.
  ##
  ## Baca diulang SEKALI bila koneksi ternyata sudah mati (Postgres restart):
  ## `releaseConn` membuang koneksi rusak, tapi pemanggilnya sudah menerima
  ## DbError dari percobaan pertama — satu request pertama setelah restart
  ## menjawab 500 padahal request berikutnya normal. Percobaan kedua memakai
  ## koneksi baru dari pool. `exec`/`execRaw` TIDAK diulang: menulis ulang
  ## perintah yang mungkin sudah sempat dijalankan adalah risiko data ganda,
  ## sedangkan SELECT aman.
  let sqlText = dollarize(sql)
  let percobaan = 2
  for i in 0 ..< percobaan:
    try:
      return queryRowsOnce(db, sql, sqlText, args)
    except DbError as e:
      if i + 1 < percobaan and koneksiMati(e.msg):
        continue
      raise

proc queryOne*(db: Db, sql: string, args: varargs[Arg]): Option[Row] =
  ## Baris pertama kueri, atau `none` bila hasilnya kosong.
  ##
  ## Aman HANYA bila kueri mengembalikan paling banyak SATU baris: `queryRows`
  ## memuat seluruh hasil lebih dulu, baru `[0]` diambil. Semua pemanggil di repo
  ## ini sudah disapu (audit A-39, 34 titik): kunci primer/`UNIQUE`,
  ## `INSERT ... RETURNING`, agregat (`count`/`sum`/`max`), atau `LIMIT 1`.
  ## Pemanggil baru wajib masuk salah satu kategori itu.
  let rows = queryRows(db, sql, args)
  if rows.len > 0:
    result = some(rows[0])

proc ping*(db: Db): bool =
  ## Tes konektivitas database; mengembalikan true bila query `SELECT 1` berhasil.
  if db == nil: return false
  try:
    db.queryOne("SELECT 1 AS x").isSome
  except DbError:
    false

# ---------------------------------------------------------------------------
# Baca kolom
# ---------------------------------------------------------------------------

proc cellAt(row: Row, col: string): Cell =
  if not row.cells.hasKey(col):
    raise newException(DbError, "kolom tidak ada di hasil kueri: " & col)
  row.cells[col]

proc isNull*(row: Row, col: string): bool = row.cellAt(col).isNull

proc str*(row: Row, col: string): string =
  ## Teks kolom apa adanya; "" bila NULL.
  let c = row.cellAt(col)
  if c.isNull: "" else: c.text

proc optStr*(row: Row, col: string): Option[string] =
  let c = row.cellAt(col)
  if c.isNull: none(string) else: some(c.text)

proc intv*(row: Row, col: string): int =
  let c = row.cellAt(col)
  if c.isNull:
    raise newException(DbError, "kolom " & col & " NULL, tidak bisa jadi int")
  parseInt(c.text)

proc boolv*(row: Row, col: string): bool =
  let c = row.cellAt(col)
  if c.isNull:
    raise newException(DbError, "kolom " & col & " NULL, tidak bisa jadi bool")
  case c.text.toLowerAscii
  of "t", "true", "1", "on", "yes": true
  of "f", "false", "0", "off", "no": false
  else:
    raise newException(DbError, "kolom " & col & " bukan boolean: " & c.text)

# ---------------------------------------------------------------------------
# Transaksi
# ---------------------------------------------------------------------------

template withTx*(db: Db, body: untyped) =
  ## BEGIN/COMMIT/ROLLBACK. Bila body melempar, transaksi di-rollback lalu error
  ## diteruskan. `return`/`break` di dalam body diperlakukan sebagai keluar
  ## normal → COMMIT.

  ## **JANGAN memakai `await` di dalam `withTx`** (audit A-27). `acquireConn`
  ## menyerahkan koneksi transaksi kepada SIAPA PUN yang meminta selama
  ## `db.tx != nil` — tidak ada kepemilikan per-task. Aman HANYA karena tidak
  ## ada satu pun `await` di dalam body: di event loop yang kooperatif, kode
  ## tanpa `await` berjalan sampai selesai tanpa memberi kendali ke task lain,
  ## jadi tidak ada task kedua yang menyentuh koneksi libpq yang sama. Satu
  ## `await` yang ditambahkan nanti (panggilan HTTP/Telegram, `sleepAsync`,
  ## …) membuat dua task menulis ke satu koneksi — data korup atau `DbError`
  ## yang membingungkan. I/O asinkron dikerjakan DI LUAR `withTx`.
  block:
    if db.tx != nil:
      raise newException(DbError, "withTx bersarang tidak didukung")
    let txConn {.inject.} = acquireConn(db)
    db.tx = txConn
    let beginRes = pqexec(txConn, "BEGIN".cstring)
    if beginRes == nil or pqresultStatus(beginRes) != PGRES_COMMAND_OK:
      let msg = describe(beginRes, "BEGIN")
      if beginRes != nil:
        pqclear(beginRes)
      db.tx = nil
      releaseConn(db, txConn)
      raise newException(DbError, msg)
    pqclear(beginRes)

    var failed = false
    try:
      body
    except Exception:
      # `except:` polos berhenti menangkap `Defect` sejak Nim 2.4, padahal transaksi yang kena
      # `Defect` juga harus di-ROLLBACK — bukan di-COMMIT oleh `finally` di bawah.
      failed = true
      raise
    finally:
      if failed:
        let rollbackRes = pqexec(txConn, "ROLLBACK".cstring)
        if rollbackRes != nil:
          pqclear(rollbackRes)
        db.tx = nil
        releaseConn(db, txConn)
      else:
        let commitRes = pqexec(txConn, "COMMIT".cstring)
        if commitRes == nil or pqresultStatus(commitRes) != PGRES_COMMAND_OK:
          let msg = describe(commitRes, "COMMIT")
          if commitRes != nil:
            pqclear(commitRes)
          db.tx = nil
          releaseConn(db, txConn)
          raise newException(DbError, msg)
        pqclear(commitRes)
        db.tx = nil
        releaseConn(db, txConn)
