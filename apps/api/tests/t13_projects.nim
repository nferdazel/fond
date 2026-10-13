## Test N13: repository + service + wire project terhadap Postgres lokal.
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t13_projects.nim
##
## Menekankan `price`/`hours` (numeric) dibaca sebagai TEKS apa adanya (D-03)
## dan bentuk JSON-nya token angka, bukan string.

import std/[json, options, os, strutils, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/freelance/[jsonraw, repository, service, wire]
import ../src/migrate

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_work", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false)

proc findMigrationsDir(): string =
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
  let res = runMigrations(db, findMigrationsDir())
  doAssert res.applied.len >= 11, "migrasi tidak lengkap: " & $res.applied.len

proc newClient(name = "Klien Uji", currency = "IDR"): int64 =
  createClient(db, ClientInput(name: name, defaultCurrency: some(currency))).id

proc projInput(clientId: int64, name: string, price = none(string),
    hours = none(string)): ProjectInput =
  ProjectInput(clientId: clientId, name: name, status: none(string),
    price: price, hours: hours, currency: none(string),
    startedAt: none(string), endedAt: none(string))

suite "jsonraw menolak JSON rusak (A-33)":
  test "token nilai tak dikenal ditolak":
    check parseRawObject("""{"name":"x"junk}""").isNone
    check parseRawObject("""{"name":truex}""").isNone
    check parseRawObject("""{"name":@#$}""").isNone
    check parseRawObject("""{"price":12.3.4}""").isNone
    # nilai sah tetap lolos (angka numeric apa adanya)
    check parseRawObject("""{"price":1234.56,"hours":10.5}""").isSome

  test "A-58: skalar non-string di-coerce ke String, null/objek absen":
    let o = parseRawObject("{\"name\":123,\"status\":true,\"currency\":12.5," &
      "\"startedAt\":null,\"x\":{\"a\":1}}").get
    check o.strValue("name") == some("123")
    check o.strValue("status") == some("true")
    check o.strValue("currency") == some("12.5")
    check o.strValue("startedAt").isNone
    check o.strValue("x").isNone

  test "A-58 tidak melonggarkan A-33: token JSON tak sah tetap ditolak":
    check parseRawObject("""{"name":truex}""").isNone
    check parseRawObject("""{"status":@#$}""").isNone
    check parseRawObject("""{"name":1x}""").isNone

suite "project repository":
  test "create menyimpan price/hours sebagai numeric dan join clientName":
    resetSchema()
    let cid = newClient("PT Alpha")
    let id = db.createProject(cid, "Proyek Satu", some("active"),
      some("1234.56"), some("10.5"), "IDR", some("2026-10-03"),
      some("2026-11-03"))
    let p = db.findProjectById(id).get
    check p.clientId == cid
    check p.clientName == "PT Alpha"
    check p.name == "Proyek Satu"
    check p.status == "active"
    check p.price.get == "1234.56" # teks numeric, bukan float
    check p.hours.get == "10.50"   # NUMERIC(8,2) menambahkan skala
    check p.currency == "IDR"
    check p.startedAt.get == "2026-10-03"
    check p.endedAt.get == "2026-11-03"
    check p.createdAt.endsWith("Z")

  test "price/hours null tetap NULL":
    resetSchema()
    let cid = newClient()
    let id = db.createProject(cid, "Tanpa Harga", some("active"),
      none(string), none(string), "IDR", none(string), none(string))
    let p = db.findProjectById(id).get
    check p.price.isNone
    check p.hours.isNone
    check p.startedAt.isNone
    check p.endedAt.isNone

  test "findAll urut nama, filter client, missing -> none":
    resetSchema()
    let a = newClient("A")
    let b = newClient("B")
    discard db.createProject(a, "Zeta", some("active"), none(string),
      none(string), "IDR", none(string), none(string))
    discard db.createProject(a, "Alpha", some("active"), none(string),
      none(string), "IDR", none(string), none(string))
    discard db.createProject(b, "Beta", some("active"), none(string),
      none(string), "USD", none(string), none(string))
    let all = db.findAllProjects()
    check all.len == 3
    check all[0].name == "Alpha"
    check all[2].name == "Zeta"
    let byA = db.findProjectsByClient(a)
    check byA.len == 2
    check byA[0].clientName == "A"
    check db.findProjectById(999999).isNone

  test "update mengubah field; id hilang -> false":
    resetSchema()
    let cid = newClient("Klien Ganti")
    let id = db.createProject(cid, "Lama", some("active"), some("100"), some("2"),
      "IDR", some("2026-01-01"), some("2026-02-01"))
    check db.updateProject(id, cid, "Baru", some("paused"), some("999.00"),
      some("4.25"), "USD", some("2026-01-02"), none(string))
    let p = db.findProjectById(id).get
    check p.name == "Baru"
    check p.status == "paused"
    check p.price.get == "999.00"
    check p.hours.get == "4.25"
    check p.currency == "USD"
    check p.endedAt.isNone
    check not db.updateProject(999999, cid, "X", some("active"), none(string),
      none(string), "IDR", none(string), none(string))

  test "delete menghapus; id hilang -> false":
    resetSchema()
    let cid = newClient()
    let id = db.createProject(cid, "Hapus", some("active"), none(string),
      none(string), "IDR", none(string), none(string))
    check repository.deleteProject(db, id)
    check db.findProjectById(id).isNone
    check not repository.deleteProject(db, id)

suite "project service":
  test "create default status active & currency IDR":
    resetSchema()
    let cid = newClient()
    let p = createProject(db, projInput(cid, "Default"))
    check p.status == "active"
    check p.currency == "IDR"
    check p.clientName == "Klien Uji"

  test "A-58: name dari angka diterima dan tersimpan sebagai teks":
    # Sama seperti jalur rute: `strValue("name").get("")`.
    resetSchema()
    let cid = newClient()
    let o = parseRawObject("""{"name":123}""").get
    let p = createProject(db, projInput(cid, o.strValue("name").get("")))
    check p.name == "123"

  test "create dengan klien tak ada -> 400":
    resetSchema()
    try:
      discard createProject(db, projInput(999999, "X"))
      check false
    except ApiError as e:
      check e.status == 400
      check e.msg == "klien tidak ditemukan"

  test "get hilang -> 404":
    resetSchema()
    try:
      discard getProject(db, 999999)
      check false
    except ApiError as e:
      check e.status == 404
      check e.msg == "project tidak ditemukan"

  test "update hilang -> 404, delete hilang -> 404":
    resetSchema()
    let cid = newClient()
    try:
      discard updateProject(db, 999999, projInput(cid, "X"))
      check false
    except ApiError as e:
      check e.status == 404
    try:
      service.deleteProject(db, 999999)
      check false
    except ApiError as e:
      check e.status == 404

  test "update status null ditolak kolom NOT NULL (parity Java -> gagal keras)":
    resetSchema()
    let cid = newClient()
    let id = createProject(db, projInput(cid, "P")).id
    var pesan = ""
    try:
      discard updateProject(db, id, projInput(cid, "P2"))
      check false
    except DbError as e:
      pesan = e.msg
    # Assertion yang bermakna (bukan `check true`): kegagalannya memang dari kolom
    # NOT NULL yang dimaksud, bukan DbError lain.
    check pesan.contains("not-null") or pesan.contains("null value")

  test "A-51: kegagalan NOT NULL BUKAN ApiError (jalur 500, bukan 4xx)":
    # Test di atas mengunci tipe exception internal (`DbError`). Yang menentukan
    # kontrak HTTP bukan tipe internalnya, melainkan apakah service memetakannya
    # ke `ApiError`: rute hanya menangkap `ApiError`, jadi kegagalan ini lolos ke
    # pembungkus HTTP sebagai 500 polos (dikunci sungguhan di t25). Bila kelak
    # berubah jadi `ApiError`, kontrak HTTP-nya ikut berubah dan t25 harus ubah.
    resetSchema()
    let cid = newClient()
    let id = createProject(db, projInput(cid, "Q")).id
    var dapats: ref CatchableError = nil
    try:
      discard updateProject(db, id, projInput(cid, "Q2"))
    except CatchableError as e:
      dapats = e
    check dapats != nil
    check not (dapats of ApiError)

suite "wire project":
  test "price/hours jadi token angka JSON, null tetap null":
    let p = Project(id: 1, clientId: 2, clientName: "Klien", name: "P",
      status: "active", price: some("1234.56"), hours: some("10.50"),
      currency: "IDR", startedAt: some("2026-10-03"), endedAt: none(string),
      createdAt: "2026-10-12T00:00:00.000000Z")
    let node = parseJson(renderProject(p))
    check node["price"].kind in {JInt, JFloat}
    check node["price"].getFloat == 1234.56
    check node["hours"].kind in {JInt, JFloat}
    check node["endedAt"].kind == JNull
    check node["clientName"].getStr == "Klien"

  test "price null dirender null (bukan 0)":
    let p = Project(id: 1, clientId: 2, clientName: "Klien", name: "P",
      status: "active", price: none(string), hours: none(string), currency: "IDR",
      startedAt: none(string), endedAt: none(string), createdAt: "2026-10-12T00:00:00.000000Z")
    let node = parseJson(renderProject(p))
    check node["price"].kind == JNull
    check node["hours"].kind == JNull
