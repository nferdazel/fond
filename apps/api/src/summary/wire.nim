## Bentuk JSON ringkasan (Overview). Dipisah dari rute supaya bisa diuji
## langsung, dan supaya urutan field-nya satu tempat saja.
##
## Uang dikirim sebagai **token angka apa adanya** (`1600500.00`, bukan
## `"1600500.00"` dan bukan `1600500.0`): kontrak frontend menuntut `number`,
## sementara D-03 melarang lewat float. Caranya sama dengan modul billing —
## `std/json` tidak punya pembuat node tak-dikutip, jadi teks desimal di-parse
## ulang dengan `rawIntegers`/`rawFloats`.

import std/[json, options]

import ../money
import service

proc jmoney(token: string): JsonNode =
  parseJson(token, rawIntegers = true, rawFloats = true)

proc jmoney(m: Money): JsonNode =
  jmoney(m.toPlainString)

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
    # `total` tetap subtotal item apa adanya: arti lama tidak berubah.
    item["total"] = jmoney(inv.total)
    item["currency"] = %inv.currency
    item["subtotal"] = jmoney(inv.subtotal)
    item["taxAmount"] = jmoney(inv.taxAmount)
    item["totalWithTax"] = jmoney(inv.totalWithTax)
    item["paid"] = jmoney(inv.paid)
    item["remaining"] = jmoney(inv.remaining)
    item["issuedAt"] = %inv.issuedAt
    item["dueAt"] = %inv.dueAt
    item["lateDays"] = %inv.lateDays
    item["overdue"] = %inv.overdue
    item["exchangeRate"] = jmoney(inv.exchangeRate)
    terbuka.add item
  result["openInvoices"] = terbuka

  var utang = newJArray()
  for row in s.outstanding:
    var item = newJObject()
    item["currency"] = %row.currency
    item["totalWithTax"] = jmoney(row.totalWithTax)
    item["paid"] = jmoney(row.paid)
    item["remaining"] = jmoney(row.remaining)
    item["count"] = %row.count
    utang.add item
  result["outstanding"] = utang

  var cek = newJObject()
  cek["monitors"] = %s.checks.monitors
  cek["up"] = %s.checks.up
  cek["inactive"] = %s.checks.inactive
  cek["lastRunAt"] = (if s.checks.lastRunAt.isSome:
      %s.checks.lastRunAt.get else: newJNull())
  cek["observedHours"] = jmoney(s.checks.observedHours)
  cek["windowHours"] = jmoney(s.checks.windowHours)
  result["checks"] = cek
