## Logika bisnis pembayaran — porting `PaymentService.java`.
##
## Menghitung `amount_idr` (kurs dibekukan saat transaksi) dan menyinkronkan
## status invoice: `paid` bila total bayar (basis IDR) >= total tagihan, kembali
## `sent` bila kurang. Perbandingan WAJIB di basis IDR supaya pembayaran lintas
## mata uang tetap benar (lihat `PaymentResourceTest` Java).

import std/[options, httpcore]

import ../db
import ../text
import ../money
import errors
import types
import invoice_repo as invoiceRepo
import payment_repo as pay
import settle

proc requireInvoice(db: Db, invoiceId: int) =
  let found = invoiceRepo.findById(db, invoiceId)
  if found.isNone:
    raiseApi(Http400, "invoice not found")
  # `settleIfPaid` sengaja tidak menghidupkan invoice `void`, jadi pembayaran
  # yang dicatat ke sana tidak pernah mengubah status dan hanya menambah angka
  # pendapatan. Invoice batal bukan tujuan pembayaran.
  if found.get.status == "void":
    raiseApi(Http409, "invoice is already voided")

proc resolveRate(currency: string, exchangeRate: Option[Money]): Money =
  ## Kurs efektif: IDR tak butuh kurs; mata uang lain wajib kurs > 0 — tanpa itu
  ## `amount_idr` salah dan ikut menentukan settlement.
  if exchangeRate.isSome and exchangeRate.get.signum > 0:
    return exchangeRate.get
  if currency == "IDR":
    return moneyFromInt(1)
  raiseApi(Http400, "exchange rate is required for payments other than IDR")

proc validate(inp: PaymentInput) =
  ## Satu pesan pertama yang menang (Java menggabung semua pelanggaran `@Valid`
  ## dengan "; ", urutan tak terjamin — deviasi dicatat di audit). Pesan mengikuti
  ## pesan bawaan Hibernate Validator.
  if inp.amount.isNone or inp.amount.get.signum <= 0:
    raiseApi(Http400, "amount: must be greater than 0")
  if not fitsNumeric(inp.amount.get, 14, 2):
    # `payment.amount` NUMERIC(14,2). Tanpa cek ini nilai 16 digit lolos ke
    # Postgres, ditolak dengan `numeric field overflow`, dan rutenya menjawab 500.
    raiseApi(Http400, "invalid data")
  if inp.paidAt.isNone or inp.paidAt.get.len == 0:
    # Jackson meng-coerce string KOSONG (bukan berisi spasi) menjadi null untuk
    # `LocalDate`, jadi `{"paidAt":""}` = tidak diisi → `@NotNull`.
    raiseApi(Http400, "paidAt: must not be null")
  if not validPaidAt(inp.paidAt.get):
    raiseApi(Http400, "paidAt: must be a valid ISO-8601 date")
  if inp.currency.isSome and inp.currency.get.len != 3:
    raiseApi(Http400, "currency: size must be between 3 and 3")
  if inp.exchangeRate.isSome and inp.exchangeRate.get.signum < 0:
    # Java `@PositiveOrZero`: negatif ditolak. Tanpa cek ini, kurs negatif untuk
    # IDR ditelan `resolveRate` jadi 1 — klien tidak tahu isinya diabaikan.
    raiseApi(Http400, "exchangeRate: must be greater than or equal to 0")
  if inp.exchangeRate.isSome and not fitsNumeric(inp.exchangeRate.get, 18, 6):
    # `payment.exchange_rate` NUMERIC(18,6): 13 digit bulat tidak muat, dan
    # Postgres menolaknya dengan 500 kosong.
    raiseApi(Http400, "invalid data")
  if inp.payMethod.isSome and javaLen(inp.payMethod.get) > 100:
    raiseApi(Http400, "method: size must be between 0 and 100")
  if inp.note.isSome and javaLen(inp.note.get) > 500:
    raiseApi(Http400, "note: size must be between 0 and 500")

proc paymentValues(inp: PaymentInput): (string, Money, Money) =
  ## (currency, rate, amountIdr) dari input — dipakai create & update.
  let currency = if inp.currency.isSome: inp.currency.get else: "IDR"
  let rate = resolveRate(currency, inp.exchangeRate)
  let amountIdr = toIdr(inp.amount.get, rate)
  if not fitsNumeric(amountIdr, 16, 2):
    # `payment.amount_idr` NUMERIC(16,2) adalah HASIL KALI amount x kurs, jadi
    # dua nilai yang masing-masing muat bisa menghasilkan total yang tidak muat.
    raiseApi(Http400, "invalid data")
  (currency, rate, amountIdr)

proc list*(db: Db): seq[Payment] =
  pay.findAll(db)

proc byInvoice*(db: Db, invoiceId: int): seq[Payment] =
  pay.findByInvoice(db, invoiceId)

proc create*(db: Db, inp: PaymentInput): Payment =
  validate(inp)
  if inp.invoiceId.isSome:
    requireInvoice(db, inp.invoiceId.get)
  let (currency, rate, amountIdr) = paymentValues(inp)
  db.withTx:
    let id = pay.create(db, inp.invoiceId, inp.paidAt.get, inp.amount.get,
      currency, rate, amountIdr, inp.payMethod, inp.note)
    settleIfPaid(db, inp.invoiceId)
    result = pay.findById(db, id).get

proc update*(db: Db, id: int, inp: PaymentInput): Payment =
  let existing = pay.findById(db, id)
  if existing.isNone:
    raiseApi(Http404, "payment not found")
  validate(inp)
  if inp.invoiceId.isSome:
    requireInvoice(db, inp.invoiceId.get)
  let (currency, rate, amountIdr) = paymentValues(inp)
  db.withTx:
    if not pay.update(db, id, inp.invoiceId, inp.paidAt.get, inp.amount.get,
        currency, rate, amountIdr, inp.payMethod, inp.note):
      raiseApi(Http404, "payment not found")
    settleIfPaid(db, existing.get.invoiceId)
    if inp.invoiceId.isSome and (existing.get.invoiceId.isNone or
        existing.get.invoiceId.get != inp.invoiceId.get):
      settleIfPaid(db, inp.invoiceId)
    result = pay.findById(db, id).get

proc delete*(db: Db, id: int) =
  let existing = pay.findById(db, id)
  if existing.isNone:
    raiseApi(Http404, "payment not found")
  db.withTx:
    discard pay.delete(db, id)
    settleIfPaid(db, existing.get.invoiceId)
