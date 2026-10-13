## Test N12: repository + service + wire klien terhadap Postgres lokal.
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t12_clients.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_work
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## **asli** repo Java (pola t09_auth), jadi SQL-nya diuji terhadap skema nyata.

import std/[json, options, os, strutils, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/freelance/[jsonraw, repository, service, wire]
import ../src/migrate
import ../src/timestamp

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

proc baseInput(name: string): ClientInput =
  ClientInput(name: name, defaultCurrency: none(string))

suite "jsonRaw (leksem angka dipertahankan)":
  test "string, angka, null, dan objek bersarang":
    let body = """{"a":"x\"y","b":1234.56,"c":null,"d":{"x":1},"e":[1,2],"f":true}"""
    let o = parseRawObject(body).get
    check o.strValue("a").get == "x\"y"
    check o.rawValue("b").get == "1234.56" # BUKAN lewat float
    check o.isNull("c")
    check o.rawValue("d").get == """{"x":1}"""
    check o.rawValue("e").get == "[1,2]"
    check o.rawValue("f").get == "true"

  test "badan bukan objek ditolak":
    check parseRawObject("").isNone
    check parseRawObject("[1,2]").isNone
    check parseRawObject("""{"a":}""").isNone
    check parseRawObject("""{"a":1""").isNone

  test "nilai rusak: token tak dikenal ditolak, bukan default diam-diam":
    check parseRawObject("""{"name":"x"junk}""").isNone
    check parseRawObject("""{"name":truex}""").isNone
    check parseRawObject("""{"name":@#$}""").isNone
    check parseRawObject("""{"price":12.3.4}""").isNone
    # nilai sah tetap lolos, termasuk angka dan literal boolean/null
    check parseRawObject("""{"name":"x","n":1234.30,"b":true,"z":null}""").isSome

  test "A-58: skalar non-string di-coerce ke String, null/objek tetap absen":
    # Jackson memetakan NUMBER/BOOLEAN ke field String (`{"name":123}` → "123"),
    # bukan menolak — pola yang sama sudah dipakai billing (A-15).
    let o = parseRawObject("{\"name\":123,\"email\":true,\"notes\":12.5," &
      "\"currency\":\"IDR\",\"nil\":null,\"obj\":{\"a\":1},\"arr\":[1]}").get
    check o.strValue("name") == some("123")
    check o.strValue("email") == some("true")
    check o.strValue("notes") == some("12.5")
    check o.strValue("currency") == some("IDR")
    # `null`, objek, array, dan kunci hilang = field absen (bukan string karangan).
    check o.strValue("nil").isNone
    check o.strValue("obj").isNone
    check o.strValue("arr").isNone
    check o.strValue("hilang").isNone

  test "A-58 tidak melonggarkan A-33: token JSON tak sah tetap ditolak":
    check parseRawObject("""{"name":truex}""").isNone
    check parseRawObject("""{"email":@#$}""").isNone
    check parseRawObject("""{"notes":12.3.4}""").isNone

suite "klien repository":
  test "create memberi default currency dan NULL untuk field kosong":
    resetSchema()
    let id = db.createClient("PT Alpha", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    let c = db.findClientById(id).get
    check c.name == "PT Alpha"
    check c.defaultCurrency == "IDR"
    check c.email.isNone
    check c.notes.isNone
    check c.createdAt.contains("T")
    check c.createdAt.endsWith("Z")

  test "bulat-balik semua field":
    resetSchema()
    let id = db.createClient("PT Beta", some("b@example.test"), some("+62"),
      some("Jl. B"), some("NPWP-B"), some("catatan"), "USD")
    let c = db.findClientById(id).get
    check c.email.get == "b@example.test"
    check c.phone.get == "+62"
    check c.address.get == "Jl. B"
    check c.taxId.get == "NPWP-B"
    check c.notes.get == "catatan"
    check c.defaultCurrency == "USD"

  test "findAll urut nama, findById hilang -> none":
    resetSchema()
    discard db.createClient("Zeta", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    discard db.createClient("Alpha", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    let all = db.findAllClients()
    check all.len == 2
    check all[0].name == "Alpha"
    check all[1].name == "Zeta"
    check db.findClientById(999999).isNone

  test "update mengubah field; id hilang -> false":
    resetSchema()
    let id = db.createClient("Lama", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    check db.updateClient(id, "Baru", some("n@example.test"), none(string),
      none(string), none(string), some("catatan"), "USD")
    let c = db.findClientById(id).get
    check c.name == "Baru"
    check c.email.get == "n@example.test"
    check c.defaultCurrency == "USD"
    check not db.updateClient(999999, "X", none(string), none(string),
      none(string), none(string), none(string), "IDR")

  test "delete menghapus; id hilang -> false":
    resetSchema()
    let id = db.createClient("Hapus", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    check repository.deleteClient(db, id)
    check db.findClientById(id).isNone
    check not repository.deleteClient(db, id)

suite "klien service":
  test "create + get + default defaultCurrency":
    resetSchema()
    let c = createClient(db, baseInput("PT Service"))
    check c.id > 0
    check c.defaultCurrency == "IDR"
    check getClient(db, c.id).name == "PT Service"

  test "A-58: name dari angka diterima dan tersimpan sebagai teks":
    # Sama seperti jalur rute (`toInput`): `strValue("name").get("")`.
    resetSchema()
    let o = parseRawObject("""{"name":123}""").get
    let c = createClient(db, ClientInput(name: o.strValue("name").get(""),
      defaultCurrency: none(string)))
    check c.name == "123"
    check getClient(db, c.id).name == "123"

  test "get hilang -> 404":
    resetSchema()
    try:
      discard getClient(db, 999999)
      check false
    except ApiError as e:
      check e.status == 404
      check e.msg == "klien tidak ditemukan"

  test "update hilang -> 404, delete hilang -> 404":
    resetSchema()
    try:
      discard updateClient(db, 999999, baseInput("X"))
      check false
    except ApiError as e:
      check e.status == 404
    try:
      service.deleteClient(db, 999999)
      check false
    except ApiError as e:
      check e.status == 404

  test "delete klien yang masih dipakai project -> 409":
    resetSchema()
    let cid = createClient(db, baseInput("Punya Project")).id
    discard createProject(db, ProjectInput(clientId: cid, name: "P",
      status: none(string), price: none(string), hours: none(string),
      currency: none(string), startedAt: none(string), endedAt: none(string)))
    try:
      service.deleteClient(db, cid)
      check false
    except ApiError as e:
      check e.status == 409
      check e.msg == "klien masih dipakai (mis. project)"

suite "wire klien":
  test "null -> null, string dikutip":
    let c = Client(id: 7, name: "PT \"Uji\"", email: none(string),
      phone: some("+62"), address: none(string), taxId: none(string),
      defaultCurrency: "IDR", notes: none(string), createdAt: "2026-10-12T00:00:00.000000Z")
    let rendered = renderClient(c)
    let node = parseJson(rendered)
    check node["id"].getInt == 7
    check node["name"].getStr == "PT \"Uji\""
    check node["email"].kind == JNull
    check node["phone"].getStr == "+62"
    check node["defaultCurrency"].getStr == "IDR"

  test "list dirender sebagai array":
    resetSchema()
    discard createClient(db, baseInput("Beta"))
    discard createClient(db, baseInput("Alpha"))
    let node = parseJson(renderClients(listClients(db)))
    check node.len == 2
    check node[0]["name"].getStr == "Alpha"

suite "format timestamp (A-09)":
  test "formatTimestamp: pecahan 0/3/6 digit ala OffsetDateTime Java":
    check formatTimestamp("2026-10-03T12:34:56.000000") == "2026-10-03T12:34:56Z"
    check formatTimestamp("2026-10-03T12:34:56.123000") == "2026-10-03T12:34:56.123Z"
    check formatTimestamp("2026-10-03T12:34:56.120000") == "2026-10-03T12:34:56.120Z"
    check formatTimestamp("2026-10-03T12:34:56.123456") ==
      "2026-10-03T12:34:56.123456Z"

  test "createdAt klien dipangkas lewat tsSql":
    resetSchema()
    let id = db.createClient("Ts", none(string), none(string), none(string),
      none(string), none(string), "IDR")
    # Pecahan berakhiran nol: dulu (`.US"Z"` di SQL) ditulis 6 digit, menyimpang
    # dari createdAt invoice di API yang sama.
    discard db.execRaw("UPDATE client SET created_at = " &
      "'2026-10-03 12:34:56.120+00' WHERE id = " & $id)
    check db.findClientById(id).get.createdAt == "2026-10-03T12:34:56.120Z"
