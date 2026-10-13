## Test N16: repository + service invoice terhadap Postgres lokal.
##
## Cara jalan (cwd harus `apps/api`):
##   nim c -r --hints:off tests/t16_invoices.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_billing
## user=fond_app password=fond_app.
##
## Skema direset lalu dibangun dari 11 migrasi **asli** repo Java, jadi SQL
## diuji terhadap skema sebenarnya. Vektor hitung diambil dari
## `InvoiceMathTest.java`, ditambah hal yang belum dicakup `t14_money.nim`:
## nomor invoice, status/void, agregasi tersimpan, dan serialisasi JSON.

import std/[httpcore, json, options, os, strutils, unittest]

import ../src/billing/[errors, invoice_service, types]
from ../src/billing/invoice_repo import createHeader
import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/money

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_billing", dbUser: "fond_app", dbPassword: "fond_app",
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
  doAssert res.applied.len == 11, "migrasi tidak lengkap: " & $res.applied.len

proc seedClient(name = "PT Uji"): int =
  db.queryOne("INSERT INTO client (name, default_currency) VALUES (?, 'IDR') " &
    "RETURNING id", arg(name)).get.intv("id")

proc seedProject(clientId: int, name = "Proyek Uji"): int =
  db.queryOne("INSERT INTO project (client_id, name) VALUES (?, ?) RETURNING id",
    arg(clientId), arg(name)).get.intv("id")

proc item(desc, qty, price: string): InvoiceItemInput =
  InvoiceItemInput(description: desc, quantity: parseMoney(qty),
    unitPrice: parseMoney(price))

proc baseInput(clientId, projectId: int): InvoiceInput =
  InvoiceInput(clientId: some(clientId), projectId: some(projectId),
    currency: some("IDR"), exchangeRate: some(parseMoney("1")),
    issuedAt: some("2026-10-03"), dueDays: 10, taxRate: some(parseMoney("0.05")),
    notes: some("harness"), items: @[])

proc expectApi(status: HttpCode, msg: string, body: proc ()) =
  var caught = false
  try:
    body()
  except ApiError as e:
    caught = true
    check e.status == status
    check e.msg == msg
  check caught

suite "nomor invoice":
  test "urut per tahun, format INV-<tahun>-<seq 4 digit>":
    resetSchema()
    let cid = seedClient()
    let pid = seedProject(cid)
    var inp = baseInput(cid, pid)
    inp.items = @[item("A", "1", "100")]
    check create(db, inp).number == "INV-2026-0001"
    check create(db, inp).number == "INV-2026-0002"
    inp.issuedAt = some("2025-12-31")
    check create(db, inp).number == "INV-2025-0001"
    # tahun 2026 lanjut dari MAX, bukan dari 0 lagi
    check create(db, inp).number == "INV-2025-0002"

suite "hitungan (vektor InvoiceMathTest lewat service + DB)":
  test "subtotal/tax/total disimpan & dihitung ulang":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.taxRate = some(parseMoney("0.11"))
    inp.items = @[item("a", "1", "100"), item("b", "2", "50")]
    let inv = create(db, inp)
    check $inv.subtotal == "200.00"
    check $inv.taxAmount == "22.00"
    check $inv.total == "222.00"
    # dibaca ulang dari DB: skala kolom NUMERIC dipertahankan
    let again = get(db, inv.id)
    check $again.subtotal == "200.00"
    check $again.exchangeRate == "1.000000"
    check $again.taxRate == "0.1100"

  test "agregasi garis desimal":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.taxRate = none(Money)
    inp.items = @[item("a", "1.5", "100000"), item("b", "0.25", "100000"),
      item("c", "0.1", "33333")]
    let inv = create(db, inp)
    check $inv.subtotal == "178333.30"
    check $inv.taxAmount == "0.00"
    check $inv.total == "178333.30"

  test "amount baris dibulatkan HALF_UP (3 x 3.335 = 10.01)":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("halus", "3", "3.335")]
    let inv = create(db, inp)
    check $inv.items[0].amount == "10.01"
    check inv.items[0].sortOrder == 0

suite "serialisasi JSON (uang token angka mentah)":
  test "skala numeric dipertahankan, bukan float":
    resetSchema()
    let cid = seedClient()
    let pid = seedProject(cid)
    var inp = baseInput(cid, pid)
    inp.items = @[item("Extra", "1", "100.00")]
    let inv = create(db, inp)
    let js = $toJson(inv)
    check js.contains("\"subtotal\":100.00")
    check js.contains("\"taxAmount\":5.00")
    check js.contains("\"total\":105.00")
    check js.contains("\"exchangeRate\":1.000000")
    check js.contains("\"taxRate\":0.0500")
    check js.contains("\"quantity\":1.00")

  test "field null tetap ada (projectName/notes)":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.notes = none(string)
    inp.items = @[item("x", "1", "1")]
    let js = $toJson(create(db, inp))
    check js.contains("\"projectId\":null")
    check js.contains("\"projectName\":null")
    check js.contains("\"notes\":null")

suite "status":
  test "status tersimpan dan divalidasi":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "1000")]
    let inv = create(db, inp)
    check updateStatus(db, inv.id, some("sent")).status == "sent"
    expectApi(Http400, "status tidak valid"):
      discard updateStatus(db, inv.id, some("bogus"))
    expectApi(Http400, "status tidak valid"):
      discard updateStatus(db, inv.id, none(string))
    expectApi(Http404, "invoice tidak ditemukan"):
      discard updateStatus(db, 999999, some("sent"))

  test "void final: tak bisa diubah/dihidupkan":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "1000")]
    let inv = create(db, inp)
    check updateStatus(db, inv.id, some("void")).status == "void"
    expectApi(Http409, "invoice sudah dibatalkan (void)"):
      discard updateStatus(db, inv.id, some("sent"))
    expectApi(Http409, "invoice sudah dibatalkan (void)"):
      discard update(db, inv.id, inp)

suite "validasi ukuran NUMERIC (400, bukan 500)":
  test "tanpa item, kuantitas 0, harga/kuantitas/total terlalu besar":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[]
    expectApi(Http400, "invoice harus punya minimal satu item"):
      discard create(db, inp)

    inp.items = @[item("nol", "0", "100")]
    expectApi(Http400, "kuantitas item harus lebih dari 0"):
      discard create(db, inp)

    inp.items = @[item("besar", "1", "1000000000000")] # 13 digit integer
    expectApi(Http400, "harga satuan item terlalu besar"):
      discard create(db, inp)

    inp.items = @[item("besar", "1000000", "100000000")] # amount > NUMERIC(14,2)
    expectApi(Http400, "total baris item terlalu besar"):
      discard create(db, inp)

    inp.items = @[item("kuantitas", "10000000000", "1")] # > NUMERIC(12,2)
    expectApi(Http400, "kuantitas item terlalu besar"):
      discard create(db, inp)

  test "batas @NotBlank/@Size/positif seperti bean validation Java":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)

    inp.items = @[item("", "1", "100")]
    expectApi(Http400, "description: must not be blank"):
      discard create(db, inp)

    inp.items = @[item("   ", "1", "100")]
    expectApi(Http400, "description: must not be blank"):
      discard create(db, inp)

    inp.items = @[item(repeat('a', 501), "1", "100")]
    expectApi(Http400, "description: size must be between 0 and 500"):
      discard create(db, inp)

    inp.items = @[item("negatif", "1", "-100")]
    expectApi(Http400, "unitPrice: must be greater than or equal to 0"):
      discard create(db, inp)

    inp.items = @[item("ok", "1", "100")]
    inp.notes = some(repeat('n', 1001))
    expectApi(Http400, "notes: size must be between 0 and 1000"):
      discard create(db, inp)

    # `int dueDays` di Java: di luar int32 = gagal deserialisasi (400), bukan 500.
    inp.notes = none(string)
    inp.dueDays = int(high(int32)) + 1
    expectApi(Http400, "data tidak valid"):
      discard create(db, inp)

  test "description absen di JSON = string kosong (bukan 'data tidak valid')":
    resetSchema()
    let cid = seedClient()
    let inp = parseInvoiceInput("{\"clientId\":" & $cid &
      ",\"items\":[{\"quantity\":1,\"unitPrice\":100}]}")
    check inp.items[0].description == ""
    expectApi(Http400, "description: must not be blank"):
      discard create(db, inp)

  test "batas yang DITERIMA: description 500, notes 1000, unitPrice 0":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.notes = some(repeat('n', 1000))
    inp.items = @[item(repeat('a', 500), "1", "0")]
    check create(db, inp).number.len > 0

  test "dueDays ekstrem ditolak (bukan meracuni GET /api/invoices)":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("ok", "1", "100")]

    # Terukur di psql: `DATE '2026-10-03' + 2146000000` → `date out of range`.
    # Ekspresi itu dievaluasi untuk tiap baris invoice, jadi satu baris begini
    # membuat SELURUH `GET /api/invoices` 500 — dan invoice yang sudah `sent`
    # tak bisa dihapus lagi dari API.
    inp.dueDays = 2146000000
    expectApi(Http400, "data tidak valid"):
      discard create(db, inp)

    inp.dueDays = int(high(int32))
    expectApi(Http400, "data tidak valid"):
      discard create(db, inp)

    inp.dueDays = 36500 # 100 tahun: tetap wajar untuk PostgreSQL
    check create(db, inp).number.len > 0

  test "quantity negatif memakai pesan bean, nol memakai pesan service":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)

    # Java: `@PositiveOrZero` menembak lebih dulu untuk negatif…
    inp.items = @[item("negatif", "-1", "100")]
    expectApi(Http400, "quantity: must be greater than or equal to 0"):
      discard create(db, inp)

    # …sedangkan nol lolos bean lalu ditolak `InvoiceService.validate`.
    inp.items = @[item("nol", "0", "100")]
    expectApi(Http400, "kuantitas item harus lebih dari 0"):
      discard create(db, inp)

  test "batas muat NUMERIC(14,2) diterima":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("maks", "1", "999999999999.99")]
    check $create(db, inp).subtotal == "999999999999.99"

suite "klien/project":
  test "klien wajib ada; project opsional tapi bila ada harus ada":
    resetSchema()
    var inp = baseInput(999999, 0)
    inp.items = @[item("x", "1", "1")]
    expectApi(Http400, "klien tidak ditemukan"):
      discard create(db, inp)

    let cid = seedClient()
    inp.clientId = some(cid)
    inp.projectId = some(999999)
    expectApi(Http400, "project tidak ditemukan"):
      discard create(db, inp)

suite "hapus":
  test "invoice dengan pembayaran tidak boleh dihapus (FK -> 409)":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "100")]
    let inv = create(db, inp)
    discard db.exec(
      "INSERT INTO payment (invoice_id, paid_at, amount, currency, " &
        "exchange_rate, amount_idr) VALUES (?, '2026-10-05', 100, 'IDR', 1, 100)",
      arg(inv.id))
    expectApi(Http409, "invoice punya pembayaran; hapus pembayarannya dulu"):
      delete(db, inv.id)

  test "invoice tanpa pembayaran dihapus; yang hilang 404":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "100")]
    let inv = create(db, inp)
    delete(db, inv.id)
    expectApi(Http404, "invoice tidak ditemukan"):
      discard get(db, inv.id)

suite "daftar":
  test "list urut issued_at DESC, id DESC":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "1")]
    inp.issuedAt = some("2026-10-01")
    discard create(db, inp)
    inp.issuedAt = some("2026-10-02")
    discard create(db, inp)
    let rows = list(db)
    check rows.len == 2
    check rows[0].issuedAt == "2026-10-02"
    check rows[1].issuedAt == "2026-10-01"

  test "overdue hanya bila sent dan lewat jatuh tempo":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("x", "1", "1")]
    inp.issuedAt = some("2020-01-01")
    inp.dueDays = 1
    let draft = create(db, inp)
    check not draft.overdue # masih draft
    check updateStatus(db, draft.id, some("sent")).overdue

suite "pemetaan nilai ala Java (A-15, A-16)":
  test "koersi skalar: angka dikutip diterima, angka → String":
    resetSchema()
    let cid = seedClient()

    # Jackson default: `"5"` untuk field angka = 5, dan `12345` untuk field
    # `String` = "12345". Sebelumnya yang pertama dijawab 400 dan yang kedua
    # "must not be blank".
    let inp = parseInvoiceInput("{\"clientId\":\"" & $cid &
      "\",\"dueDays\":\"7\",\"notes\":12345,\"items\":[{\"description\":123," &
      "\"quantity\":\"2\",\"unitPrice\":\"1500\"}]}")
    check inp.dueDays == 7
    check inp.notes == some("12345")
    check inp.items[0].description == "123"
    check create(db, inp).number.len > 0

    # String yang BUKAN angka tetap 400, bukan diterima diam-diam.
    expectApi(Http400, "data tidak valid"):
      discard parseInvoiceInput("{\"clientId\":" & $cid &
        ",\"dueDays\":\"abc\",\"items\":[{\"description\":\"x\"," &
        "\"quantity\":\"1\",\"unitPrice\":\"1\"}]}")

  test "@Size dihitung karakter ala Java, bukan byte UTF-8":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    # 'é' = 2 byte di UTF-8 tetapi 1 karakter di Java: 500/1000 karakter diterima.
    inp.notes = some(repeat("é", 1000))
    inp.items = @[item(repeat("é", 500), "1", "100")]
    check create(db, inp).number.len > 0

    inp.notes = none(string)
    inp.items = @[item(repeat("é", 501), "1", "100")]
    expectApi(Http400, "description: size must be between 0 and 500"):
      discard create(db, inp)

    inp.notes = some(repeat("é", 1001))
    inp.items = @[item("ok", "1", "100")]
    expectApi(Http400, "notes: size must be between 0 and 1000"):
      discard create(db, inp)


suite "cabang validasi invoice (A-45)":
  test "pesan 400 untuk issuedAt/dueDays/currency/exchangeRate/taxRate":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.taxRate = none(Money)
    inp.notes = none(string)
    inp.items = @[item("Kerja", "1", "100")]

    inp.issuedAt = some("2026-13-01")
    expectApi(Http400, "issuedAt: must be a valid ISO-8601 date"):
      discard create(db, inp)
    inp.issuedAt = some("2026-10-01")

    inp.dueDays = -1
    expectApi(Http400, "dueDays: must be greater than or equal to 0"):
      discard create(db, inp)
    inp.dueDays = 14

    inp.currency = some("ID")
    expectApi(Http400, "currency: size must be between 3 and 3"):
      discard create(db, inp)
    inp.currency = some("IDR")

    inp.exchangeRate = some(parseMoney("0"))
    expectApi(Http400, "exchangeRate: must be greater than 0"):
      discard create(db, inp)
    inp.exchangeRate = some(parseMoney("1"))

    inp.taxRate = some(parseMoney("-0.01"))
    expectApi(Http400, "tarif pajak tidak wajar"):
      discard create(db, inp)

    inp.taxRate = some(parseMoney("1.01"))
    expectApi(Http400, "tarif pajak tidak wajar"):
      discard create(db, inp)
    inp.taxRate = none(Money)

    # Di luar jangkauan NUMERIC(18,6) kolom kurs.
    inp.exchangeRate = some(parseMoney("1000000000000"))
    expectApi(Http400, "kurs terlalu besar"):
      discard create(db, inp)
    inp.exchangeRate = some(parseMoney("1"))

    check create(db, inp).number.len > 0

  test "duplikat nomor invoice: pesan DB cocok dengan pemetaan 409":
    resetSchema()
    let cid = seedClient()
    var inp = baseInput(cid, 0)
    inp.projectId = none(int)
    inp.items = @[item("Kerja", "1", "100")]
    let inv = create(db, inp)

    # `create` menomori dari MAX+1, jadi duplikat hanya bisa datang dari luar
    # (atau dari dua pembuatan bersamaan). Yang diuji di sini: pesan PostgreSQL-nya
    # benar-benar memuat kata kunci yang diperiksa service ("duplicate key" /
    # "unique") - kalau tidak, cabang 409 diam-diam menjadi 500.
    var kena = false
    var pesan = ""
    try:
      discard createHeader(db, cid, none(int), inv.number, "IDR",
        parseMoney("1"), "2026-10-01", 14, zero(0), none(string))
    except dbmod.DbError as e:
      kena = true
      pesan = e.msg
    check kena
    let p = pesan.toLowerAscii
    check p.contains("duplicate key") or p.contains("unique")
