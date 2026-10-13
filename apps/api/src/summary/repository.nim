## Akses data ringkasan (Overview) — **porting langsung** `SummaryRepository.java`
## supaya nilainya sama terhadap DB yang sama.
##
## Tanpa aturan bisnis; orkestrasi ada di `summary/service.nim`.
##
## Uang dibaca sebagai **teks** numeric apa adanya (D-03). SUM/COALESCE numeric
## dari Postgres sudah berbentuk teks dengan skala yang benar (`1600500.00`),
## jadi tidak perlu — dan tidak boleh — melewati float.

import std/options

import ../db

type
  ProjectRow* = object
    id*: int64
    name*, clientName*, status*: string

  InvoiceRow* = object
    id*: int64
    number*, clientName*, status*, currency*: string
    total*: string
      ## Subtotal item invoice (`SUM(invoice_item.amount)`), teks numeric apa
      ## adanya: `500.00`. Java menamainya `subtotal`, lalu mengekspornya
      ## sebagai `total` — di sini namanya langsung mengikuti kontrak JSON.

proc countClients*(db: Db): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM client").get.intv("n"))

proc countProjects*(db: Db): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM project").get.intv("n"))

proc countInvoicesByStatus*(db: Db, status: string): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM invoice WHERE status = ?",
    arg(status)).get.intv("n"))

proc incomeIdr*(db: Db): string =
  ## `COALESCE(SUM(amount_idr),0)` dari pembayaran — teks numeric apa adanya.
  db.queryOne("SELECT COALESCE(SUM(amount_idr),0) AS income FROM payment")
    .get.str("income")

proc activeProjects*(db: Db): seq[ProjectRow] =
  ## Project yang belum selesai, urut nama, maksimum 8 (parity LIMIT 8).
  let rows = db.queryRows(
    "SELECT p.id, p.name, c.name AS client_name, p.status " &
    "FROM project p JOIN client c ON c.id = p.client_id " &
    "WHERE p.status <> 'done' ORDER BY p.name LIMIT 8")
  for row in rows:
    result.add ProjectRow(
      id: int64(row.intv("id")),
      name: row.str("name"),
      clientName: row.str("client_name"),
      status: row.str("status"))

proc openInvoices*(db: Db): seq[InvoiceRow] =
  ## Invoice yang belum lunas (draft/sent), terbaru dulu, maksimum 8.
  let rows = db.queryRows(
    "SELECT i.id, i.number, c.name AS client_name, i.status, i.currency, " &
    "(SELECT COALESCE(SUM(ii.amount),0) FROM invoice_item ii " &
    " WHERE ii.invoice_id = i.id) AS total " &
    "FROM invoice i JOIN client c ON c.id = i.client_id " &
    "WHERE i.status IN ('draft','sent') " &
    "ORDER BY i.issued_at DESC LIMIT 8")
  for row in rows:
    result.add InvoiceRow(
      id: int64(row.intv("id")),
      number: row.str("number"),
      clientName: row.str("client_name"),
      status: row.str("status"),
      currency: row.str("currency"),
      total: row.str("total"))
