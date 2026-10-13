## Akses data pembayaran — porting `PaymentRepository.java`.
##
## `amount_idr` dibaca apa adanya (dibekukan saat transaksi). Total IDR untuk
## sinkronisasi status dihitung di DB dengan `SUM(amount_idr)`.

import std/[options]

import ../db
import ../money
import types

const
  selectCols = "p.id, p.invoice_id, i.number AS invoice_number, p.paid_at, " &
    "p.amount, p.currency, p.exchange_rate, p.amount_idr, p.method, p.note, " &
    "to_char(p.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US') " &
    "AS created_at"

  fromClause = " FROM payment p LEFT JOIN invoice i ON i.id = p.invoice_id "

proc mapPayment(row: Row): Payment =
  Payment(
    id: row.intv("id"),
    invoiceId: if row.isNull("invoice_id"): none(int)
               else: some(row.intv("invoice_id")),
    invoiceNumber: row.optStr("invoice_number"),
    paidAt: row.str("paid_at"),
    amount: parseMoney(row.str("amount")),
    currency: row.str("currency"),
    exchangeRate: parseMoney(row.str("exchange_rate")),
    amountIdr: parseMoney(row.str("amount_idr")),
    payMethod: row.optStr("method"),
    note: row.optStr("note"),
    createdAt: formatTimestamp(row.str("created_at")))

proc findAll*(db: Db): seq[Payment] =
  for r in db.queryRows("SELECT " & selectCols & fromClause &
      "ORDER BY p.paid_at DESC, p.id DESC"):
    result.add mapPayment(r)

proc findByInvoice*(db: Db, invoiceId: int): seq[Payment] =
  for r in db.queryRows("SELECT " & selectCols & fromClause &
      "WHERE p.invoice_id = ? ORDER BY p.paid_at, p.id", arg(invoiceId)):
    result.add mapPayment(r)

proc findById*(db: Db, id: int): Option[Payment] =
  let row = db.queryOne("SELECT " & selectCols & fromClause & "WHERE p.id = ?",
    arg(id))
  if row.isSome: some(mapPayment(row.get)) else: none(Payment)

proc totalPaidIdrForInvoice*(db: Db, invoiceId: int): Money =
  ## Total dibayar (basis IDR, `amount_idr` sudah terbeku saat transaksi).
  let row = db.queryOne(
    "SELECT COALESCE(SUM(amount_idr), 0) AS t FROM payment WHERE invoice_id = ?",
    arg(invoiceId))
  if row.isSome: parseMoney(row.get.str("t")) else: zero(2)

proc create*(db: Db, invoiceId: Option[int], paidAt: string, amount: Money,
    currency: string, exchangeRate, amountIdr: Money, payMethod: Option[string],
    note: Option[string]): int =
  let row = db.queryOne(
    "INSERT INTO payment (invoice_id, paid_at, amount, currency, " &
      "exchange_rate, amount_idr, method, note) " &
      "VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
    (if invoiceId.isSome: arg(invoiceId.get) else: argNull()),
    arg(paidAt), arg(amount.toPlainString()), arg(currency),
    arg(exchangeRate.toPlainString()), arg(amountIdr.toPlainString()),
    (if payMethod.isSome: arg(payMethod.get) else: argNull()),
    (if note.isSome: arg(note.get) else: argNull()))
  if row.isNone:
    raise newException(DbError, "gagal membuat payment")
  row.get.intv("id")

proc update*(db: Db, id: int, invoiceId: Option[int], paidAt: string,
    amount: Money, currency: string, exchangeRate, amountIdr: Money,
    payMethod: Option[string], note: Option[string]): bool =
  db.exec(
    "UPDATE payment SET invoice_id = ?, paid_at = ?, amount = ?, currency = ?, " &
      "exchange_rate = ?, amount_idr = ?, method = ?, note = ? WHERE id = ?",
    (if invoiceId.isSome: arg(invoiceId.get) else: argNull()),
    arg(paidAt), arg(amount.toPlainString()), arg(currency),
    arg(exchangeRate.toPlainString()), arg(amountIdr.toPlainString()),
    (if payMethod.isSome: arg(payMethod.get) else: argNull()),
    (if note.isSome: arg(note.get) else: argNull()),
    arg(id)) > 0

proc delete*(db: Db, id: int): bool =
  db.exec("DELETE FROM payment WHERE id = ?", arg(id)) > 0
