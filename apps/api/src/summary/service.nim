## Orkestrasi ringkasan dashboard — porting `SummaryService.java`.
##
## Aturan "angka apa yang dihitung" ada di sini (satu tempat), resource hanya
## memformat. Urutan/isi field sengaja sama dengan Java supaya kontrak JSON tidak
## bergeser.

import ../db
import repository

export repository

type
  Summary* = object
    clients*, projects*, invoicesDraft*, invoicesSent*, invoicesPaid*: int64
    incomeIdr*: string
      ## Teks numeric apa adanya (D-03); dikirim sebagai token angka JSON.
    activeProjects*: seq[ProjectRow]
    openInvoices*: seq[InvoiceRow]

proc loadSummary*(db: Db): Summary =
  ## Namanya bukan `get` seperti Java: di Nim `get` sudah dipakai router untuk
  ## mendaftarkan rute, dan dua `get` dalam satu modul jadi ambigu.
  Summary(
    clients: db.countClients(),
    projects: db.countProjects(),
    invoicesDraft: db.countInvoicesByStatus("draft"),
    invoicesSent: db.countInvoicesByStatus("sent"),
    invoicesPaid: db.countInvoicesByStatus("paid"),
    incomeIdr: db.incomeIdr(),
    activeProjects: db.activeProjects(),
    openInvoices: db.openInvoices())
