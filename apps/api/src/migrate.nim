## Runner migrasi SQL (item N05).
##
## Sumber migrasi app ini: `apps/api/db/migration/V*.sql` — direktori dilewatkan
## sebagai parameter `dir` (dipakai `fond.nim` dan test), tidak disalin ke dalam
## biner. Selama cutover belum tuntas ada salinan untuk app Java di
## `apps/api-java/src/main/resources/db/migration/`; yang canonical yang di app ini.
##
## Tabel riwayat: **`flyway_schema_history` milik Flyway** (keputusan D-05).
## Keputusan ini diambil setelah uji banding empiris terhadap DB `fond_nim`
## (dibuat app Java): checksum CRC32 yang dihitung di sini **cocok persis**
## dengan kolom `checksum` untuk 11 berkas. Karena itu Nim dan Java (Flyway)
## bisa bergantian memakai DB yang sama.
##
## Bentuk checksum (terverifikasi, bukan asumsi): CRC32 atas **byte UTF-8
## berkas dengan seluruh `\r` dan `\n` dibuang**, dibaca sebagai `int32`
## bertanda. Ini meniru `ChecksumCalculator` Flyway yang membaca baris demi
## baris lalu menggabungkannya tanpa pemisah.
##
## Migrasi dijalankan apa adanya lewat `execRaw` (bukan jalur berparameter
## `?`→`$n`) di dalam satu transaksi, mengikuti catatan N04.

import std/[algorithm, monotimes, options, os, sets, strutils, times]

import db

type
  MigrateResult* = object
    applied*: seq[string] ## versi yang baru dijalankan, urut
    skipped*: seq[string] ## versi yang sudah tercatat, urut

  Migration = object
    version: string
    order: int
    name: string
    path: string
    description: string
    script: string

const
  historyTable = "flyway_schema_history"

  scriptPrefix = "db/migration/"
    ## Awalan `script` yang ditulis Flyway (`quarkus.flyway.locations` default
    ## `db/migration`). Dipakai supaya baris buatan runner identik dengan baris
    ## Flyway, sehingga validasi Java tidak mengeluh.

  historyDdl = """
CREATE TABLE IF NOT EXISTS flyway_schema_history (
    installed_rank INTEGER NOT NULL,
    version VARCHAR(50),
    description VARCHAR(200) NOT NULL,
    type VARCHAR(20) NOT NULL,
    script VARCHAR(1000) NOT NULL,
    checksum INTEGER,
    installed_by VARCHAR(100) NOT NULL,
    installed_on TIMESTAMP NOT NULL DEFAULT now(),
    execution_time INTEGER NOT NULL,
    success BOOLEAN NOT NULL,
    CONSTRAINT flyway_schema_history_pk PRIMARY KEY (installed_rank)
)"""
    ## Persis DDL Flyway (dibaca dari `\d flyway_schema_history` di `fond_nim`).

  historyIndexDdl =
    "CREATE INDEX IF NOT EXISTS flyway_schema_history_s_idx " &
    "ON flyway_schema_history (success)"

# ---------------------------------------------------------------------------
# CRC32
# ---------------------------------------------------------------------------

const crcTable: array[256, uint32] = block:
  var t: array[256, uint32]
  for i in 0 ..< 256:
    var c = uint32(i)
    for _ in 0 ..< 8:
      c = if (c and 1'u32) != 0: (c shr 1) xor 0xEDB88320'u32 else: c shr 1
    t[i] = c
  t

proc crc32Bytes(data: openArray[byte]): int32 =
  var crc = 0xFFFFFFFF'u32
  for b in data:
    crc = (crc shr 8) xor crcTable[int((crc xor uint32(b)) and 0xFF'u32)]
  cast[int32](crc xor 0xFFFFFFFF'u32)

proc fileChecksum(path: string): int32 =
  ## CRC32 Flyway: byte UTF-8 berkas tanpa `\r`/`\n`.
  let raw = readFile(path)
  var buf = newSeqOfCap[byte](raw.len)
  for ch in raw:
    let b = byte(ch)
    if b != 0x0A'u8 and b != 0x0D'u8:
      buf.add b
  crc32Bytes(buf)

# ---------------------------------------------------------------------------
# Penemuan berkas migrasi
# ---------------------------------------------------------------------------

proc parseMigration(dir, name: string): Option[Migration] =
  ## Terima pola Flyway `V<digit>__<deskripsi>.sql`. Berkas lain diabaikan.
  if name.len <= 6 or name[0] != 'V' or not name.endsWith(".sql"):
    return none(Migration)
  let stem = name[1 ..< name.len - 4] # buang "V" dan ".sql"
  let sep = stem.find("__")
  if sep <= 0:
    return none(Migration)
  let ver = stem[0 ..< sep]
  var order = 0
  for c in ver:
    if c notin {'0' .. '9'}:
      return none(Migration)
    order = order * 10 + (ord(c) - ord('0'))
  let desc = stem[sep + 2 .. ^1].replace('_', ' ')
  if desc.len == 0:
    return none(Migration)
  some(Migration(version: ver, order: order, name: name, path: dir / name,
    description: desc, script: scriptPrefix & name))

proc collectMigrations(dir: string): seq[Migration] =
  if not dirExists(dir):
    raise newException(DbError, "direktori migrasi tidak ada: " & dir)
  for kind, path in walkDir(dir):
    if kind == pcFile:
      let m = parseMigration(dir, extractFilename(path))
      if m.isSome:
        result.add m.get
  # Urut versi numerik (V2 < V10), bukan urutan alfabet.
  result.sort(proc(a, b: Migration): int = cmp(a.order, b.order))
  for i in 1 ..< result.len:
    if result[i - 1].version == result[i].version:
      raise newException(DbError,
        "versi migrasi ganda: V" & result[i].version)
  if result.len == 0:
    # Jangan diam-diam menjalankan nol migrasi: app memanggil ini saat start,
    # path yang salah harus gagal keras (bukan jalan dengan DB kosong).
    raise newException(DbError, "tidak ada berkas migrasi V*.sql di " & dir)

# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

proc runMigrations*(db: Db, dir: string): MigrateResult =
  ## Jalankan migrasi yang belum tercatat di `flyway_schema_history`. Versi yang
  ## sudah ada di `skipped`, yang baru dijalankan di `applied` — keduanya urut
  ## versi numerik.
  let migrations = collectMigrations(dir)

  discard db.execRaw(historyDdl)
  discard db.execRaw(historyIndexDdl)

  var appliedSet = initHashSet[string]()
  for row in db.queryRows(
    "SELECT version FROM " & historyTable & " WHERE success = true"):
    if not row.isNull("version"):
      appliedSet.incl row.str("version")

  var rank = 0
  let maxRow = db.queryOne(
    "SELECT COALESCE(MAX(installed_rank), 0) AS r FROM " & historyTable)
  if maxRow.isSome:
    rank = maxRow.get.intv("r")

  for m in migrations:
    if appliedSet.contains(m.version):
      result.skipped.add m.version
      continue
    let checksum = fileChecksum(m.path)
    let start = getMonoTime()
    db.withTx:
      discard db.execRaw(readFile(m.path))
      let elapsed = int((getMonoTime() - start).inMilliseconds)
      inc rank
      discard db.exec(
        "INSERT INTO " & historyTable &
          " (installed_rank, version, description, type, script, checksum," &
          " installed_by, execution_time, success)" &
          " VALUES (?, ?, ?, 'SQL', ?, ?, current_user, ?, true)",
        arg(rank), arg(m.version), arg(m.description), arg(m.script),
        arg(int(checksum)), arg(elapsed))
    result.applied.add m.version
