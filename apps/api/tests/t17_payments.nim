## Test N17: repository + service pembayaran terhadap Postgres lokal.
##
## Cara jalan (cwd harus `apps/api`):
##   nim c -r --hints:off tests/t17_payments.nim
##
## DB dev: host=/tmp port=15433 dbname=fond_payments user/pass fond_app/fond_app.
## Vektor dari `PaymentResourceTest.java`: sinkronisasi status invoice pada basis
## IDR (termasuk pembayaran lintas mata uang), draft yang dibayar penuh, dan
## pembatalan pembayaran yang mengembalikan status ke `sent`.

import std/[httpcore, json, options, os, strutils, unittest]

import ../src/billing/[errors, types]
import ../src/billing/invoice_service as invSvc
import ../src/billing/payment_service as paySvc
import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/money
import ./helpers

let db = openDb(testCfg("fond_payments"))

proc seedClient(): int =
  db.queryOne("INSERT INTO client (name, default_currency) VALUES ('Klien Uji', 'IDR') " &
    "RETURNING id").get.intv("id")

proc item(desc, qty, price: string): InvoiceItemInput =
  InvoiceItemInput(description: desc, quantity: parseMoney(qty),
    unitPrice: parseMoney(price))

proc makeInvoice(amount: string, currency = "IDR", rate = "1"): Invoice =
  var inp = InvoiceInput(clientId: some(seedClient()), projectId: none(int),
    currency: some(currency), exchangeRate: some(parseMoney(rate)),
    issuedAt: some("2026-10-01"), dueDays: 14, taxRate: none(Money),
    notes: none(string), items: @[item("Kerja", "1", amount)])
  invSvc.create(db, inp)

proc payInput(invoiceId: int, amount: string, currency = "IDR",
    rate = "1"): PaymentInput =
  PaymentInput(invoiceId: some(invoiceId), paidAt: some("2026-10-05"),
    amount: some(parseMoney(amount)), currency: some(currency),
    exchangeRate: some(parseMoney(rate)), payMethod: some("transfer"),
    note: some("uji"))

proc invoiceStatus(id: int): string =
  invSvc.get(db, id).status

suite "sinkronisasi status (IDR)":
  test "bayar sebagian tetap sent, pelunasan jadi paid, batal jadi sent":
    resetSchema(db)
    let inv = makeInvoice("200000")
    check inv.total == parseMoney("200000.00")
    discard invSvc.updateStatus(db, inv.id, some("sent"))

    let p1 = paySvc.create(db, payInput(inv.id, "100000"))
    check $p1.amountIdr == "100000.00"
    check invoiceStatus(inv.id) == "sent"

    discard paySvc.create(db, payInput(inv.id, "100000"))
    check invoiceStatus(inv.id) == "paid"
    check paySvc.byInvoice(db, inv.id).len == 2

    paySvc.delete(db, p1.id)
    check invoiceStatus(inv.id) == "sent"

suite "lintas mata uang (basis IDR)":
  test "invoice USD dibayar IDR":
    resetSchema(db)
    # total 10 USD @ 15500 = 155.000 IDR
    let inv = makeInvoice("10", "USD", "15500")
    discard invSvc.updateStatus(db, inv.id, some("sent"))
    discard paySvc.create(db, payInput(inv.id, "100000"))
    check invoiceStatus(inv.id) == "sent" # 100.000 < 155.000
    discard paySvc.create(db, payInput(inv.id, "55000"))
    check invoiceStatus(inv.id) == "paid"

  test "invoice IDR dibayar valas":
    resetSchema(db)
    let inv = makeInvoice("100000")
    discard invSvc.updateStatus(db, inv.id, some("sent"))
    let p = paySvc.create(db, payInput(inv.id, "10", "USD", "15500"))
    check $p.amountIdr == "155000.00"
    check invoiceStatus(inv.id) == "paid"

suite "draft":
  test "draft lunas jadi paid; batal bayar kembali ke sent (bukan draft)":
    resetSchema(db)
    let inv = makeInvoice("50000")
    check inv.status == "draft"
    let p = paySvc.create(db, payInput(inv.id, "50000"))
    check invoiceStatus(inv.id) == "paid"
    paySvc.delete(db, p.id)
    check invoiceStatus(inv.id) == "sent"

suite "validasi":
  test "kurs wajib untuk pembayaran non-IDR":
    resetSchema(db)
    let inv = makeInvoice("100000")
    var inp = payInput(inv.id, "10", "USD")
    inp.exchangeRate = none(Money)
    expectApi(Http400, "exchange rate is required for payments other than IDR"):
      discard paySvc.create(db, inp)

  test "amount harus > 0, paidAt wajib":
    resetSchema(db)
    let inv = makeInvoice("100000")
    var inp = payInput(inv.id, "0")
    expectApi(Http400, "amount: must be greater than 0"):
      discard paySvc.create(db, inp)
    inp = payInput(inv.id, "100")
    inp.paidAt = none(string)
    expectApi(Http400, "paidAt: must not be null"):
      discard paySvc.create(db, inp)

  test "batas @Size/positif seperti bean validation Java":
    resetSchema(db)
    let inv = makeInvoice("100000")

    # Java `@PositiveOrZero`: negatif ditolak (sebelumnya ditelan jadi kurs 1).
    var inp = payInput(inv.id, "10", "IDR", "-1")
    expectApi(Http400, "exchangeRate: must be greater than or equal to 0"):
      discard paySvc.create(db, inp)

    inp = payInput(inv.id, "10")
    inp.payMethod = some(repeat('m', 101))
    expectApi(Http400, "method: size must be between 0 and 100"):
      discard paySvc.create(db, inp)

    inp = payInput(inv.id, "10")
    inp.note = some(repeat('n', 501))
    expectApi(Http400, "note: size must be between 0 and 500"):
      discard paySvc.create(db, inp)

  test "nilai di luar kolom NUMERIC -> 400, bukan 500 dari DB":
    # payment.amount NUMERIC(14,2), exchange_rate NUMERIC(18,6),
    # amount_idr NUMERIC(16,2). Sebelumnya semua nilai ini sampai ke Postgres,
    # ditolak `numeric field overflow`, dan rutenya menjawab 500 kosong.
    resetSchema(db)
    let inv = makeInvoice("100000")

    var inp = payInput(inv.id, "99999999999999.99") # 14 digit + 2 desimal
    expectApi(Http400, "invalid data"):
      discard paySvc.create(db, inp)

    # Kurs sendiri di luar NUMERIC(18,6): 13 digit bulat tidak muat. Jumlahnya
    # kecil, jadi yang gagal bukan kolom `amount` maupun `amount_idr`.
    inp = payInput(inv.id, "0.01", "USD", "9999999999999")
    expectApi(Http400, "invalid data"):
      discard paySvc.create(db, inp)

    # amount & kurs masing-masing muat, hasil kalinya tidak (amount_idr 16,2).    inp = payInput(inv.id, "99999999.99", "USD", "100000000")
    expectApi(Http400, "invalid data"):
      discard paySvc.create(db, inp)

    # Tepat di batas tetap diterima.
    inp = payInput(inv.id, "999999999999.99")
    check paySvc.create(db, inp).id > 0

  test "batas yang DITERIMA & tanggal rusak bukan 'must not be null'":
    resetSchema(db)
    let inv = makeInvoice("100000")

    # Tepat di batas: `method` 100, `note` 500, `exchangeRate` 0
    # (`@PositiveOrZero` menerima nol).
    var inp = payInput(inv.id, "10")
    inp.payMethod = some(repeat('m', 100))
    inp.note = some(repeat('n', 500))
    inp.exchangeRate = some(parseMoney("0"))
    check paySvc.create(db, inp).id > 0

    # Bulan tak sah: Java gagal deserialisasi `LocalDate` (400 dengan pesan
    # deserialisasi), bukan "must not be null" yang menyesatkan.
    inp = payInput(inv.id, "10")
    inp.paidAt = some("2026-13-01")
    expectApi(Http400, "paidAt: must be a valid ISO-8601 date"):
      discard paySvc.create(db, inp)

    # String kosong: Jackson meng-coerce jadi null untuk `LocalDate` → @NotNull.
    inp = payInput(inv.id, "10")
    inp.paidAt = some("")
    expectApi(Http400, "paidAt: must not be null"):
      discard paySvc.create(db, inp)

  test "invoice tak ditemukan -> 400, pembayaran tak ditemukan -> 404":
    resetSchema(db)
    expectApi(Http400, "invoice not found"):
      discard paySvc.create(db, payInput(999999, "100"))
    expectApi(Http404, "payment not found"):
      paySvc.delete(db, 999999)

  test "pembayaran ke invoice void ditolak 409, bukan dicatat tanpa efek":
    resetSchema(db)
    let inv = makeInvoice("100000")
    discard invSvc.updateStatus(db, inv.id, some("void"))
    # Sebelum ini pembayaran diterima: settle melewati invoice void, jadi baris
    # tersimpan, status tidak berubah, dan pendapatan ikut naik.
    expectApi(Http409, "invoice is already voided"):
      discard paySvc.create(db, payInput(inv.id, "100"))
    let n = db.queryOne("SELECT count(*) AS n FROM payment").get.intv("n")
    check n == 0

suite "serialisasi JSON":
  test "amountIdr token angka mentah":
    resetSchema(db)
    let inv = makeInvoice("100000")
    discard invSvc.updateStatus(db, inv.id, some("sent"))
    let p = paySvc.create(db, payInput(inv.id, "10", "USD", "15500"))
    let js = $toJson(p)
    check js.contains("\"amountIdr\":155000.00")
    check js.contains("\"exchangeRate\":15500.000000")
    check js.contains("\"invoiceNumber\":\"" & inv.number & "\"")

suite "daftar":
  test "list urut paid_at DESC, id DESC; byInvoice filter":
    resetSchema(db)
    let inv = makeInvoice("1000000")
    discard invSvc.updateStatus(db, inv.id, some("sent"))
    var p1 = payInput(inv.id, "100")
    var p2 = payInput(inv.id, "200")
    p2.paidAt = some("2026-10-07")
    discard paySvc.create(db, p1)
    discard paySvc.create(db, p2)
    let rows = paySvc.list(db)
    check rows.len == 2
    check rows[0].paidAt == "2026-10-07"
    check paySvc.byInvoice(db, inv.id).len == 2
    check paySvc.byInvoice(db, 999999).len == 0

  test "update memindahkan pembayaran ke invoice lain menyinkronkan keduanya":
    resetSchema(db)
    let a = makeInvoice("100000")
    let b = makeInvoice("100000")
    discard invSvc.updateStatus(db, a.id, some("sent"))
    discard invSvc.updateStatus(db, b.id, some("sent"))
    let p = paySvc.create(db, payInput(a.id, "100000"))
    check invoiceStatus(a.id) == "paid"
    var move = payInput(b.id, "100000")
    discard paySvc.update(db, p.id, move)
    check invoiceStatus(b.id) == "paid"
    check invoiceStatus(a.id) == "sent"

    # A-16: batas `@Size` dihitung karakter ala Java, bukan byte UTF-8 —
    # 100/500 karakter non-ASCII (200/1000 byte) diterima, lebih satu ditolak.
    var inp = payInput(a.id, "10")
    inp.payMethod = some(repeat("é", 100))
    inp.note = some(repeat("é", 500))
    check paySvc.create(db, inp).id > 0

    inp = payInput(a.id, "10")
    inp.payMethod = some(repeat("é", 101))
    expectApi(Http400, "method: size must be between 0 and 100"):
      discard paySvc.create(db, inp)

    inp = payInput(a.id, "10")
    inp.note = some(repeat("é", 501))
    expectApi(Http400, "note: size must be between 0 and 500"):
      discard paySvc.create(db, inp)

  test "edit invoice `paid` menyelaraskan ulang status (A-38)":
    resetSchema(db)
    let inv = makeInvoice("100000")
    discard invSvc.updateStatus(db, inv.id, some("sent"))
    discard paySvc.create(db, payInput(inv.id, "100000"))
    check invoiceStatus(inv.id) == "paid"

    # Total dinaikkan setelah lunas: kurang bayar → kembali `sent`. Java sengaja
    # tidak menyentuh status di update, jadi dulu invoice tetap `paid` padahal
    # kurang bayar — dan UI tak punya jalan mengembalikannya.
    var ubah = InvoiceInput(clientId: some(inv.clientId), projectId: none(int),
      currency: some(inv.currency), exchangeRate: some(inv.exchangeRate),
      issuedAt: some("2026-10-01"), dueDays: inv.dueDays, taxRate: none(Money),
      notes: none(string), items: @[item("Kerja Tambahan", "1", "250000")])
    discard invSvc.update(db, inv.id, ubah)
    check invoiceStatus(inv.id) == "sent"

    # Diturunkan lagi sampai lunas: status kembali `paid` tanpa aksi manual.
    ubah.items = @[item("Kerja", "1", "100000")]
    discard invSvc.update(db, inv.id, ubah)
    check invoiceStatus(inv.id) == "paid"

    # Invoice `void` tetap final (settle tidak menghidupkannya).
    discard invSvc.updateStatus(db, inv.id, some("void"))
    ubah.items = @[item("Kerja", "1", "10")]
    expectApi(Http409, "invoice is already voided"):
      discard invSvc.update(db, inv.id, ubah)
