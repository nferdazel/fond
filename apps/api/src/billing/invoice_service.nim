## Logika bisnis invoice — porting `InvoiceService.java`.
##
## Lapisan satu-satunya yang `@Transactional` (padanan komentar Java). Aturan
## yang sengaja dipertahankan sama:
##   * nomor `INV-<tahun>-<seq 4 digit>`; seq = MAX tahun itu + 1;
##   * `void` final: invoice yang dibatalkan tak bisa diubah/dihidupkan (409);
##   * validasi ukuran kolom NUMERIC dilakukan di sini supaya nilai kelewat besar
##     jadi 400, bukan 500 dari DB;
##   * hapus invoice yang masih punya pembayaran → 409 (FK), jangan hapus data
##     finansial diam-diam.

import std/[options, strutils, httpcore]

import ../db
import ../text
import ../money
import errors
import types
import invoice_repo
import settle
from ../freelance/repository as freelanceRepo import clientExists, projectExists

const
  validStatus = ["draft", "sent", "paid", "void"]

proc zeroPad(n, width: int): string =
  result = $n
  while result.len < width:
    result = "0" & result

proc requireClient(db: Db, clientId: int) =
  if not freelanceRepo.clientExists(db, int64(clientId)):
    raiseApi(Http400, "klien tidak ditemukan")

proc requireProject(db: Db, projectId: Option[int]) =
  if projectId.isSome and not freelanceRepo.projectExists(db, int64(projectId.get)):
    raiseApi(Http400, "project tidak ditemukan")

proc fitsNumeric(value: Money, precision, scale: int): bool =
  ## Padanan `InvoiceService.fitsNumeric`: bulatkan ke `scale` dulu (seperti
  ## Postgres), lalu digit integer tidak boleh melebihi `precision - scale`.
  let rounded = value.setScale(scale, rmHalfUp)
  rounded.precision - scaleOf(rounded) <= precision - scale

proc validate(inp: InvoiceInput) =
  ## Satu pesan pertama yang menang. Java menggabung SEMUA pelanggaran `@Valid`
  ## dengan "; " (urutan tak terjamin, `ValidationExceptionMapper`), jadi paritas
  ## multi-error tidak mungkin dicapai dengan satu `raise` — deviasi dicatat di
  ## audit. Pesan mengikuti pesan bawaan Hibernate Validator.
  if inp.items.len == 0:
    raiseApi(Http400, "invoice harus punya minimal satu item")
  if not validIssuedAt(inp.issuedAt):
    raiseApi(Http400, "issuedAt: must be a valid ISO-8601 date")
  if inp.dueDays < 0:
    raiseApi(Http400, "dueDays: must be greater than or equal to 0")
  if inp.dueDays > high(int32):
    # Java: `int dueDays` — di luar int32 gagal deserialisasi (400). Di sini
    # int64, jadi tanpa cek ini nilai besar lolos ke kolom INTEGER → 500.
    raiseApi(Http400, "data tidak valid")
  # `issued_at + due_days` dievaluasi SQL untuk SETIAP baris invoice
  # (`invoice_repo.nim`), dan PostgreSQL menolak DATE di luar tahun 5874897: satu
  # invoice ber-`dueDays` ekstrem membuat `GET /api/invoices` 500 PERMANEN
  # (terukur di psql, lihat audit). Batas dihitung dari tahun terbit, memakai
  # 365 hari/tahun supaya konservatif.
  let issuedYear =
    try: parseInt(dateOrToday(inp.issuedAt)[0 .. 3])
    except ValueError: 0
  if issuedYear > 0 and inp.dueDays > (5874897 - issuedYear) * 365:
    raiseApi(Http400, "data tidak valid")
  if inp.currency.isSome and inp.currency.get.len != 3:
    raiseApi(Http400, "currency: size must be between 3 and 3")
  if inp.exchangeRate.isSome and inp.exchangeRate.get.signum <= 0:
    raiseApi(Http400, "exchangeRate: must be greater than 0")
  if inp.taxRate.isSome and (inp.taxRate.get.signum < 0 or
      inp.taxRate.get.cmp(moneyFromInt(1)) > 0):
    raiseApi(Http400, "tarif pajak tidak wajar")
  if inp.exchangeRate.isSome and not fitsNumeric(inp.exchangeRate.get, 18, 6):
    raiseApi(Http400, "kurs terlalu besar")
  if inp.notes.isSome and javaLen(inp.notes.get) > 1000:
    raiseApi(Http400, "notes: size must be between 0 and 1000")
  for it in inp.items:
    if it.description.strip.len == 0:
      raiseApi(Http400, "description: must not be blank")
    if javaLen(it.description) > 500:
      raiseApi(Http400, "description: size must be between 0 and 500")
    if it.quantity.signum < 0:
      # Lapisan bean Java menembak lebih dulu untuk negatif (`@PositiveOrZero`);
      # nol lolos bean lalu ditolak `InvoiceService.validate` dengan pesan
      # Indonesia di bawah.
      raiseApi(Http400, "quantity: must be greater than or equal to 0")
    if it.quantity.signum == 0:
      raiseApi(Http400, "kuantitas item harus lebih dari 0")
    if it.unitPrice.signum < 0:
      raiseApi(Http400, "unitPrice: must be greater than or equal to 0")
    if not fitsNumeric(it.quantity, 12, 2):
      raiseApi(Http400, "kuantitas item terlalu besar")
    if not fitsNumeric(it.unitPrice, 14, 2):
      raiseApi(Http400, "harga satuan item terlalu besar")
    if not fitsNumeric(lineAmount(it.quantity, it.unitPrice), 14, 2):
      raiseApi(Http400, "total baris item terlalu besar")

proc insertItems(db: Db, invoiceId: int, items: seq[InvoiceItemInput]) =
  var order = 0
  for it in items:
    let amount = lineAmount(it.quantity, it.unitPrice)
    createItem(db, invoiceId, it.description, it.quantity, it.unitPrice, amount,
      order)
    inc order

proc generateNumber(db: Db, issuedAt: Option[string]): string =
  let date = dateOrToday(issuedAt)
  let year = date[0 ..< 4]
  "INV-" & year & "-" & zeroPad(nextSequence(db, year), 4)

proc list*(db: Db): seq[Invoice] =
  findAll(db)

proc get*(db: Db, id: int): Invoice =
  let inv = findById(db, id)
  if inv.isNone:
    raiseApi(Http404, "invoice tidak ditemukan")
  inv.get

proc requireEditable(db: Db, id: int): Invoice =
  let current = findById(db, id)
  if current.isNone:
    raiseApi(Http404, "invoice tidak ditemukan")
  if current.get.status == "void":
    raiseApi(Http409, "invoice sudah dibatalkan (void)")
  current.get

proc create*(db: Db, inp: InvoiceInput): Invoice =
  if inp.clientId.isNone:
    raiseApi(Http400, "klien tidak ditemukan")
  requireClient(db, inp.clientId.get)
  requireProject(db, inp.projectId)
  validate(inp)
  db.withTx:
    let number = generateNumber(db, inp.issuedAt)
    let rate = if inp.exchangeRate.isSome: inp.exchangeRate.get
               else: moneyFromInt(1)
    let currency = if inp.currency.isSome: inp.currency.get else: "IDR"
    let taxRate = if inp.taxRate.isSome: inp.taxRate.get else: zero(0)
    try:
      let id = createHeader(db, inp.clientId.get, inp.projectId, number,
        currency, rate, dateOrToday(inp.issuedAt), inp.dueDays, taxRate,
        inp.notes)
      insertItems(db, id, inp.items)
      result = findById(db, id).get
    except DbError as e:
      # UNIQUE(number): dua pembuatan bersamaan bisa mengambil nomor yang sama.
      if e.msg.toLowerAscii.contains("duplicate key") or
          e.msg.toLowerAscii.contains("unique"):
        raiseApi(Http409, "nomor invoice bentrok; coba lagi")
      raise

proc update*(db: Db, id: int, inp: InvoiceInput): Invoice =
  if inp.clientId.isNone:
    raiseApi(Http400, "klien tidak ditemukan")
  requireClient(db, inp.clientId.get)
  requireProject(db, inp.projectId)
  validate(inp)
  discard requireEditable(db, id)
  db.withTx:
    let rate = if inp.exchangeRate.isSome: inp.exchangeRate.get
               else: moneyFromInt(1)
    let currency = if inp.currency.isSome: inp.currency.get else: "IDR"
    let taxRate = if inp.taxRate.isSome: inp.taxRate.get else: zero(0)
    if not updateHeader(db, id, inp.clientId.get, inp.projectId, currency, rate,
        dateOrToday(inp.issuedAt), inp.dueDays, taxRate, inp.notes):
      raiseApi(Http404, "invoice tidak ditemukan")
    deleteItems(db, id)
    insertItems(db, id, inp.items)
    # A-38: total/kurs bisa berubah di sini, jadi status diselaraskan ulang —
    # dulu invoice `paid` yang dinaikkan totalnya tetap `paid` (kurang bayar).
    settleIfPaid(db, some(id))
    result = findById(db, id).get

proc updateStatus*(db: Db, id: int, status: Option[string]): Invoice =
  let s = if status.isSome: status.get else: ""
  if s.len == 0 or s notin validStatus:
    raiseApi(Http400, "status tidak valid")
  discard requireEditable(db, id)
  db.withTx:
    if not invoice_repo.updateStatus(db, id, s):
      raiseApi(Http404, "invoice tidak ditemukan")
    result = findById(db, id).get

proc delete*(db: Db, id: int) =
  db.withTx:
    try:
      if not invoice_repo.delete(db, id):
        raiseApi(Http404, "invoice tidak ditemukan")
    except DbError as e:
      # FK: masih ada pembayaran menunjuk invoice ini.
      if e.msg.toLowerAscii.contains("foreign key"):
        raiseApi(Http409, "invoice punya pembayaran; hapus pembayarannya dulu")
      raise
