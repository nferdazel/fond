## Orkestrasi ringkasan dashboard — porting `SummaryService.java`.
##
## Aturan "angka apa yang dihitung" ada di sini (satu tempat), resource hanya
## memformat. Urutan/isi field sengaja sama dengan Java supaya kontrak JSON tidak
## bergeser; field baru (subtotal..exchangeRate, outstanding, checks) aditif.
##
## Uang tetap desimal (`money.nim`), tidak pernah float.

import std/[algorithm, tables, times]

import ../db
import ../money
import repository
export repository

const displayLimit* = 8
  ## Daftar `openInvoices` tetap delapan baris seperti sebelumnya; `outstanding`
  ## menjumlahkan SEMUA invoice draft/sent.

const checksMemoTtlSec* = 60.0
  ## Umur memo blok `checks`. Satu kueri `checksRow` memindai seluruh
  ## `check_result` (produksi: 111 ms, external merge 6 MB). Proses ini
  ## single-thread, jadi setiap muat Overview memblokir SSE dan scheduler.
  ## Retensi (`FOND_MONITOR_RETENTION_DAYS`, default 14) membatasi tabel sekitar
  ## 260 ribu baris, jadi memo ini soal muat berulang, bukan pertumbuhan.
  ## Data monitor berubah paling cepat per menit, jadi 60 detik tidak menipu.

var
  checksMemoValid = false
  checksMemoAt: float
  checksMemoRow: ChecksRow

proc resetChecksMemo*() =
  ## Dipakai test: skema direset antar-test, jadi nilai memo lama harus dibuang.
  {.cast(gcsafe).}:
    checksMemoValid = false

proc checksBlock*(db: Db, ttlSec = checksMemoTtlSec,
    nowTs = epochTime()): ChecksRow =
  ## `checksRow` dengan memo proses-lokal. `ttlSec` dan `nowTs` bisa diisi test.
  ## Akses global ber-GC lewat `cast(gcsafe)` — pola yang sama dipakai
  ## `http.nim` dan `monitor/stream.nim` untuk state proses.
  {.cast(gcsafe).}:
    if checksMemoValid and nowTs - checksMemoAt < ttlSec:
      return checksMemoRow
    result = db.checksRow()
    checksMemoRow = result
    checksMemoAt = nowTs
    checksMemoValid = true

type
  OpenInvoice* = object
    ## Satu invoice terbuka dengan angka jujur: subtotal → PPN → total → bayar →
    ## sisa. `subtotal` menamai hal yang sama dengan `total` lama.
    id*: int64
    number*, clientName*, status*, currency*: string
    total*: string
      ## Subtotal mentah item (`SUM(invoice_item.amount)`) apa adanya — `total`
      ## lama yang artinya tidak berubah, termasuk skala aslinya (`0`).
    subtotal*, taxAmount*, totalWithTax*, paid*, remaining*: Money
    exchangeRate*: Money
    issuedAt*, dueAt*: string
    lateDays*: int64
    overdue*: bool

  OutstandingRow* = object
    ## Sisa utang per mata uang. Tanpa kurs, tanpa penjumlahan lintas mata uang.
    currency*: string
    totalWithTax*, paid*, remaining*: Money
    count*: int64

  Summary* = object
    clients*, projects*, invoicesDraft*, invoicesSent*, invoicesPaid*: int64
    incomeIdr*: string
      ## Teks numeric apa adanya (D-03); dikirim sebagai token angka JSON.
    activeProjects*: seq[ProjectRow]
    openInvoices*: seq[OpenInvoice]
    outstanding*: seq[OutstandingRow]
    checks*: ChecksRow

proc toOpenInvoice*(row: InvoiceRow): OpenInvoice =
  ## Turunan satu invoice. Rumusnya sama dengan `billing/invoice_repo.nim`
  ## (porting `InvoiceMath`), supaya ringkasan dan `/api/invoices` tidak punya
  ## dua jawaban untuk angka yang sama.
  let subtotal = parseMoney(row.total).setScale(2, rmHalfUp)
  let taxAmount = tax(subtotal, parseMoney(row.taxRate))
  let totalWithTax = total(subtotal, taxAmount)
  let paid = parseMoney(row.paid).setScale(2, rmHalfUp)
  var remaining = (totalWithTax - paid).setScale(2, rmHalfUp)
  if remaining.signum < 0:
    remaining = zero(2)
  let lunas = remaining.signum == 0
  OpenInvoice(
    id: row.id,
    number: row.number,
    clientName: row.clientName,
    status: row.status,
    currency: row.currency,
    total: row.total,
    subtotal: subtotal,
    taxAmount: taxAmount,
    totalWithTax: totalWithTax,
    paid: paid,
    remaining: remaining,
    exchangeRate: parseMoney(row.exchangeRate),
    issuedAt: row.issuedAt,
    dueAt: row.dueAt,
    lateDays: (if lunas: 0 else: int64(row.daysLate)),
    overdue: row.status == "sent" and not lunas and row.pastDue)

proc outstandingOf*(invoices: openArray[OpenInvoice]): seq[OutstandingRow] =
  ## Satu entri per mata uang dari invoice yang belum lunas, urut nama mata uang
  ## supaya keluarannya deterministik. Penjumlahan desimal eksak, tidak lewat
  ## IDR: 400 USD tetap 400 USD.
  var perCurrency = initOrderedTable[string, OutstandingRow]()
  for inv in invoices:
    if inv.remaining.signum == 0:
      continue
    if not perCurrency.hasKey(inv.currency):
      perCurrency[inv.currency] = OutstandingRow(
        currency: inv.currency,
        totalWithTax: zero(2),
        paid: zero(2),
        remaining: zero(2),
        count: 0)
    var acc = perCurrency[inv.currency]
    acc.totalWithTax = acc.totalWithTax + inv.totalWithTax
    acc.paid = acc.paid + inv.paid
    acc.remaining = acc.remaining + inv.remaining
    acc.count = acc.count + 1
    perCurrency[inv.currency] = acc
  for currency in perCurrency.keys:
    result.add perCurrency[currency]
  result.sort(proc (a, b: OutstandingRow): int = cmp(a.currency, b.currency))

proc loadSummary*(db: Db): Summary =
  ## Namanya bukan `get` seperti Java: di Nim `get` sudah dipakai router untuk
  ## mendaftarkan rute, dan dua `get` dalam satu modul jadi ambigu.
  let rows = db.openInvoiceRows()
  var open: seq[OpenInvoice]
  for row in rows:
    open.add toOpenInvoice(row)
  Summary(
    clients: db.countClients(),
    projects: db.countProjects(),
    invoicesDraft: db.countInvoicesByStatus("draft"),
    invoicesSent: db.countInvoicesByStatus("sent"),
    invoicesPaid: db.countInvoicesByStatus("paid"),
    incomeIdr: db.incomeIdr(),
    activeProjects: db.activeProjects(),
    openInvoices: open[0 ..< min(open.len, displayLimit)],
    outstanding: outstandingOf(open),
    checks: db.checksBlock())
