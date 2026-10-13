## Akses data invoice — porting `InvoiceRepository.java` (jOOQ `resultQuery`).
##
## SQL berparameter penanda `?` (libpq menerjemahkan ke `$n`), pola sama seperti
## `src/auth/repository.nim`. Kolom `numeric` dibaca sebagai teks (db.nim),
## lalu diurai `money.parseMoney` — tidak lewat float.
##
## `created_at` diformat di SQL ke UTC agar tidak bergantung TimeZone server.
## `overdue` dihitung di SQL (`status='sent'` dan `issued_at + due_days` sudah
## lewat) — sama dengan `mapHeader` versi Java.

import std/[options, sequtils, tables]

import ../db
import ../timestamp
import ../money
import types

const
  headerColumns = "i.id, i.client_id, c.name AS client_name, i.project_id, " &
    "p.name AS project_name, i.number, i.status, i.currency, i.exchange_rate, " &
    "i.issued_at, i.due_days, i.tax_rate, i.notes, " &
    tsSql("i.created_at") &
    "AS created_at, " &
    "(i.status = 'sent' AND i.issued_at + i.due_days < CURRENT_DATE) AS overdue"

  headerFrom = " FROM invoice i JOIN client c ON c.id = i.client_id " &
    "LEFT JOIN project p ON p.id = i.project_id"

  itemColumns = "id, description, quantity, unit_price, amount, sort_order"

proc mapItem(row: Row): InvoiceItem =
  InvoiceItem(
    id: row.intv("id"),
    description: row.str("description"),
    quantity: parseMoney(row.str("quantity")),
    unitPrice: parseMoney(row.str("unit_price")),
    amount: parseMoney(row.str("amount")),
    sortOrder: row.intv("sort_order"))

proc mapHeader(row: Row, items: seq[InvoiceItem]): Invoice =
  let taxRate = parseMoney(row.str("tax_rate"))
  let sub = subtotal(items.mapIt(it.amount))
  let taxAmount = tax(sub, taxRate)
  Invoice(
    id: row.intv("id"),
    clientId: row.intv("client_id"),
    clientName: row.str("client_name"),
    projectId: if row.isNull("project_id"): none(int)
               else: some(row.intv("project_id")),
    projectName: row.optStr("project_name"),
    number: row.str("number"),
    status: row.str("status"),
    currency: row.str("currency"),
    exchangeRate: parseMoney(row.str("exchange_rate")),
    issuedAt: row.str("issued_at"),
    dueDays: row.intv("due_days"),
    taxRate: taxRate,
    notes: row.optStr("notes"),
    createdAt: formatTimestamp(row.str("created_at")),
    subtotal: sub,
    taxAmount: taxAmount,
    total: total(sub, taxAmount),
    overdue: row.boolv("overdue"),
    items: items)

proc findItems*(db: Db, invoiceId: int): seq[InvoiceItem] =
  for r in db.queryRows("SELECT " & itemColumns &
      " FROM invoice_item WHERE invoice_id = ? ORDER BY sort_order, id",
      arg(invoiceId)):
    result.add mapItem(r)

proc findAll*(db: Db): seq[Invoice] =
  ## Header dulu, baru semua item sekaligus (hindari N+1), persis urutan Java.
  ##
  ## Kedua kueri berjalan terpisah, di luar transaksi: bukan satu snapshot. Bila
  ## invoice dihapus di antara keduanya, header-nya bisa muncul dengan daftar item
  ## kosong (jendela sempit). Membungkusnya `withTx` tidak menutup celah itu —
  ## Postgres default READ COMMITTED tetap memberi snapshot baru tiap pernyataan —
  ## jadi risikonya dibiarkan dan dicatat di sini, bukan diklaim atomik.
  let headers = db.queryRows("SELECT " & headerColumns & headerFrom &
    " ORDER BY i.issued_at DESC, i.id DESC")
  var itemsByInvoice = initTable[int, seq[InvoiceItem]]()
  for r in db.queryRows("SELECT invoice_id, " & itemColumns &
      " FROM invoice_item ORDER BY invoice_id, sort_order, id"):
    itemsByInvoice.mgetOrPut(r.intv("invoice_id"), @[]).add mapItem(r)
  for r in headers:
    result.add mapHeader(r, itemsByInvoice.getOrDefault(r.intv("id"), @[]))

proc findById*(db: Db, id: int): Option[Invoice] =
  let row = db.queryOne("SELECT " & headerColumns & headerFrom & " WHERE i.id = ?",
    arg(id))
  if row.isNone:
    return none(Invoice)
  some(mapHeader(row.get, findItems(db, id)))

proc nextSequence*(db: Db, year: string): int =
  ## `seq = MAX(urut tahun ini) + 1`. UNIQUE(number) tetap penjaga tabrakan.
  let row = db.queryOne(
    "SELECT COALESCE(MAX(CAST(split_part(number, '-', 3) AS INTEGER)), 0) AS n " &
      "FROM invoice WHERE number LIKE ?", arg("INV-" & year & "-%"))
  if row.isSome: row.get.intv("n") + 1 else: 1

proc createHeader*(db: Db, clientId: int, projectId: Option[int], number,
    currency: string, exchangeRate: Money, issuedAt: string, dueDays: int,
    taxRate: Money, notes: Option[string]): int =
  let row = db.queryOne(
    "INSERT INTO invoice (client_id, project_id, number, currency, " &
      "exchange_rate, issued_at, due_days, tax_rate, notes) " &
      "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
    arg(clientId),
    (if projectId.isSome: arg(projectId.get) else: argNull()),
    arg(number), arg(currency), arg(exchangeRate.toPlainString()),
    arg(issuedAt), arg(dueDays), arg(taxRate.toPlainString()),
    (if notes.isSome: arg(notes.get) else: argNull()))
  if row.isNone:
    raise newException(DbError, "gagal membuat invoice")
  row.get.intv("id")

proc createItem*(db: Db, invoiceId: int, description: string, quantity,
    unitPrice, amount: Money, sortOrder: int) =
  discard db.exec(
    "INSERT INTO invoice_item (invoice_id, description, quantity, unit_price, " &
      "amount, sort_order) VALUES (?, ?, ?, ?, ?, ?)",
    arg(invoiceId), arg(description), arg(quantity.toPlainString()),
    arg(unitPrice.toPlainString()), arg(amount.toPlainString()), arg(sortOrder))

proc deleteItems*(db: Db, invoiceId: int) =
  discard db.exec("DELETE FROM invoice_item WHERE invoice_id = ?", arg(invoiceId))

proc updateHeader*(db: Db, id: int, clientId: int, projectId: Option[int],
    currency: string, exchangeRate: Money, issuedAt: string, dueDays: int,
    taxRate: Money, notes: Option[string]): bool =
  db.exec(
    "UPDATE invoice SET client_id = ?, project_id = ?, currency = ?, " &
      "exchange_rate = ?, issued_at = ?, due_days = ?, tax_rate = ?, notes = ? " &
      "WHERE id = ?",
    arg(clientId),
    (if projectId.isSome: arg(projectId.get) else: argNull()),
    arg(currency), arg(exchangeRate.toPlainString()), arg(issuedAt),
    arg(dueDays), arg(taxRate.toPlainString()),
    (if notes.isSome: arg(notes.get) else: argNull()),
    arg(id)) > 0

proc updateStatus*(db: Db, id: int, status: string): bool =
  db.exec("UPDATE invoice SET status = ? WHERE id = ?", arg(status), arg(id)) > 0

proc delete*(db: Db, id: int): bool =
  db.exec("DELETE FROM invoice WHERE id = ?", arg(id)) > 0
