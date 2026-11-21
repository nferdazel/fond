## Helper test bersama (audit A-44).
##
## Hanya berisi salinan yang **benar-benar identik** antar berkas test. Helper
## yang punya kekhususan berkas (mis. `testCfg` dengan field tambahan, atau
## `ensureServer`/`jsonHdr` yang memakai port+sesi berkas itu sendiri) tetap
## tinggal di berkasnya masing-masing.
##
## `resetSchema` sengaja menghitung jumlah migrasi yang berlaku dari direktori
## migrasi, bukan angka ajaib `11` — menambah `V12__*.sql` tidak boleh
## memerahkan berkas test mana pun.

import std/[asyncdispatch, httpclient, httpcore, os, strutils, unittest]

import ../src/config
import ../src/db
import ../src/migrate
from ../src/billing/errors import ApiError

proc testDbEnv*(host, port, user, password: var string) =
  ## Connection the integration suite uses. Defaults are the dev convention
  ## (unix socket /tmp:15433, fond_app), and CI overrides them with DB_HOST /
  ## DB_PORT / DB_USER / DB_PASSWORD instead of patching the test sources.
  host = getEnv("DB_HOST", "/tmp")
  port = getEnv("DB_PORT", "15433")
  user = getEnv("DB_USER", "fond_app")
  password = getEnv("DB_PASSWORD", "fond_app")

proc testCfg*(dbName: string): Config =
  ## Config test standar; tiap berkas test memakai DB-nya sendiri.
  var host, port, user, password: string
  testDbEnv(host, port, user, password)
  Config(profile: "dev", port: 0, dbHost: host, dbPort: parseInt(port),
    dbName: dbName, dbUser: user, dbPassword: password,
    cookieSecure: false)

proc findMigrationsDir*(): string =
  ## Cari `apps/api/db/migration` dari cwd ke atas, supaya test jalan baik dari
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

proc namaMigrasiSah*(nama: string): bool =
  ## `V<n>__<desc>.sql` and nothing else: the runner only accepts that shape,
  ## so counting a stray `V16.sql` here would make a broken directory look
  ## complete (Adit M2).
  if not nama.endsWith(".sql") or nama.len < 5 or nama[0] != 'V':
    return false
  let sep = nama.find("__")
  if sep < 2:
    return false
  for i in 1 ..< sep:
    if nama[i] notin {'0' .. '9'}:
      return false
  # The runner drops a file whose description is empty (migrate.nim:113-114),
  # so `V1__.sql` must not be counted here either.
  if nama.len - 4 <= sep + 2:
    return false
  true

proc jumlahMigrasi*(dir: string): int =
  ## Cacah `V<n>__<desc>.sql` yang berlaku di direktori migrasi. Angka inilah
  ## yang harus sama dengan `applied.len` setelah skema dibuat ulang — bukan
  ## konstanta.
  for kind, path in walkDir(dir):
    if kind == pcFile and namaMigrasiSah(extractFilename(path)):
      inc result

proc resetSchema*(db: Db) =
  ## Idempoten: buang skema `public`, lalu bangun ulang dari migrasi asli.
  ## Jumlah migrasi yang diharapkan dihitung dari direktori, bukan angka tetap.
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")
  let dir = findMigrationsDir()
  let res = runMigrations(db, dir)
  let expected = jumlahMigrasi(dir)
  doAssert res.applied.len == expected,
    "migrasi tidak lengkap: " & $res.applied.len & " dari " & $expected

proc expectApi*(status: HttpCode, msg: string, body: proc ()) =
  var caught = false
  try:
    body()
  except ApiError as e:
    caught = true
    check e.status == status
    check e.msg == msg
  check caught

proc ctOf*(r: AsyncResponse): string =
  if r.headers.hasKey("content-type"):
    result = r.headers["content-type"]
  else:
    result = ""

type ReqResult* = tuple[code: HttpCode, ct: string, body: string]

proc oneRequest*(meth: HttpMethod, url, body: string,
    headers: HttpHeaders): Future[ReqResult] {.async.} =
  ## Satu request = satu koneksi (server memakai `Connection: close`).
  let client = newAsyncHttpClient()
  client.timeout = 3000 # jangan menggantung bila server tidak menjawab
  try:
    let r = await client.request(url, meth, body = body, headers = headers)
    result.code = r.code
    result.ct = ctOf(r)
    result.body = await r.body
  finally:
    client.close()
