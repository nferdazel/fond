## Bentuk JSON ringkasan (Overview). Dipisah dari rute supaya bisa diuji
## langsung, dan supaya urutan field-nya satu tempat saja.
##
## Uang dikirim sebagai **token angka apa adanya** (`1600500.00`, bukan
## `"1600500.00"` dan bukan `1600500.0`): kontrak frontend menuntut `number`,
## sementara D-03 melarang lewat float. Caranya sama dengan modul billing —
## `std/json` tidak punya pembuat node tak-dikutip, jadi teks desimal di-parse
## ulang dengan `rawIntegers`/`rawFloats`.

import std/json

import service

proc jmoney(token: string): JsonNode =
  parseJson(token, rawIntegers = true, rawFloats = true)

proc summaryNode*(s: Summary): JsonNode =
  result = newJObject()
  result["clients"] = %s.clients
  result["projects"] = %s.projects
  result["invoicesDraft"] = %s.invoicesDraft
  result["invoicesSent"] = %s.invoicesSent
  result["invoicesPaid"] = %s.invoicesPaid
  result["incomeIdr"] = jmoney(s.incomeIdr)

  var aktif = newJArray()
  for p in s.activeProjects:
    var item = newJObject()
    item["id"] = %p.id
    item["name"] = %p.name
    item["clientName"] = %p.clientName
    item["status"] = %p.status
    aktif.add item
  result["activeProjects"] = aktif

  var terbuka = newJArray()
  for inv in s.openInvoices:
    var item = newJObject()
    item["id"] = %inv.id
    item["number"] = %inv.number
    item["clientName"] = %inv.clientName
    item["status"] = %inv.status
    item["total"] = jmoney(inv.total)
    item["currency"] = %inv.currency
    terbuka.add item
  result["openInvoices"] = terbuka
