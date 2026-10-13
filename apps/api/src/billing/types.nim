## Tipe domain billing + serialisasi JSON yang menjaga presisi uang.
##
## Aturan uang (D-03): desimal TIDAK pernah lewat float.
##
##   * Keluar — teks numeric dari Postgres (`1234.50`) dan hasil hitung
##     `money.nim` dikirim apa adanya sebagai token angka JSON lewat
##     `jmoney` (node tak-dikutip). Jadi `100.00` tetap `100.00`, bukan
##     `100.0`; bentuk kontrak frontend (`number`) tetap, presisi tetap.
##   * Masuk — body dibaca dengan `parseJson(rawIntegers = true,
##     rawFloats = true)` sehingga literal angka tersimpan sebagai teks mentah
##     (`JString` tak-dikutip), lalu diurai `parseMoney`/`parseInt`. Tidak ada
##     double di jalur uang.

import std/[json, options, strutils, times, httpcore]

import ../money
import errors

type
  InvoiceItem* = object
    id*: int
    description*: string
    quantity*: Money
    unitPrice*: Money
    amount*: Money
    sortOrder*: int

  Invoice* = object
    id*: int
    clientId*: int
    clientName*: string
    projectId*: Option[int]
    projectName*: Option[string]
    number*: string
    status*: string
    currency*: string
    exchangeRate*: Money
    issuedAt*: string
    dueDays*: int
    taxRate*: Money
    notes*: Option[string]
    createdAt*: string
    subtotal*: Money
    taxAmount*: Money
    total*: Money
    overdue*: bool
    items*: seq[InvoiceItem]

  Payment* = object
    id*: int
    invoiceId*: Option[int]
    invoiceNumber*: Option[string]
    paidAt*: string
    amount*: Money
    currency*: string
    exchangeRate*: Money
    amountIdr*: Money
    payMethod*: Option[string] ## JSON `method` (`method` = keyword Nim)
    note*: Option[string]
    createdAt*: string

  InvoiceItemInput* = object
    description*: string
    quantity*: Money
    unitPrice*: Money

  InvoiceInput* = object
    clientId*: Option[int]
    projectId*: Option[int]
    currency*: Option[string]
    exchangeRate*: Option[Money]
    issuedAt*: Option[string]
    dueDays*: int
    taxRate*: Option[Money]
    notes*: Option[string]
    items*: seq[InvoiceItemInput]

  PaymentInput* = object
    invoiceId*: Option[int]
    paidAt*: Option[string]
    amount*: Option[Money]
    currency*: Option[string]
    exchangeRate*: Option[Money]
    payMethod*: Option[string]
    note*: Option[string]

# ── serialisasi JSON (uang sebagai token angka apa adanya) ──────────────────

proc jmoney*(m: Money): JsonNode =
  ## Token angka JSON mentah. `std/json` tidak mengekspor pembuat node
  ## tak-dikutip, jadi teks desimal di-parse ulang dengan `rawFloats`/
  ## `rawIntegers`: hasilnya node `JString` tak-dikutip yang diserialkan sebagai
  ## angka apa adanya (`100.00`, bukan `100.0`).
  parseJson(m.toPlainString(), rawIntegers = true, rawFloats = true)

proc joptStr*(o: Option[string]): JsonNode =
  if o.isSome: %o.get else: newJNull()

proc toJson*(item: InvoiceItem): JsonNode =
  result = newJObject()
  result["id"] = %item.id
  result["description"] = %item.description
  result["quantity"] = jmoney(item.quantity)
  result["unitPrice"] = jmoney(item.unitPrice)
  result["amount"] = jmoney(item.amount)
  result["sortOrder"] = %item.sortOrder

proc toJson*(inv: Invoice): JsonNode =
  result = newJObject()
  result["id"] = %inv.id
  result["clientId"] = %inv.clientId
  result["clientName"] = %inv.clientName
  result["projectId"] = if inv.projectId.isSome: %inv.projectId.get else: newJNull()
  result["projectName"] = joptStr(inv.projectName)
  result["number"] = %inv.number
  result["status"] = %inv.status
  result["currency"] = %inv.currency
  result["exchangeRate"] = jmoney(inv.exchangeRate)
  result["issuedAt"] = %inv.issuedAt
  result["dueDays"] = %inv.dueDays
  result["taxRate"] = jmoney(inv.taxRate)
  result["notes"] = joptStr(inv.notes)
  result["createdAt"] = %inv.createdAt
  result["subtotal"] = jmoney(inv.subtotal)
  result["taxAmount"] = jmoney(inv.taxAmount)
  result["total"] = jmoney(inv.total)
  result["overdue"] = %inv.overdue
  var items = newJArray()
  for item in inv.items:
    items.add toJson(item)
  result["items"] = items

proc toJson*(p: Payment): JsonNode =
  result = newJObject()
  result["id"] = %p.id
  result["invoiceId"] = if p.invoiceId.isSome: %p.invoiceId.get else: newJNull()
  result["invoiceNumber"] = joptStr(p.invoiceNumber)
  result["paidAt"] = %p.paidAt
  result["amount"] = jmoney(p.amount)
  result["currency"] = %p.currency
  result["exchangeRate"] = jmoney(p.exchangeRate)
  result["amountIdr"] = jmoney(p.amountIdr)
  result["method"] = joptStr(p.payMethod)
  result["note"] = joptStr(p.note)
  result["createdAt"] = %p.createdAt

# ── timestamp ───────────────────────────────────────────────────────────────

proc formatTimestamp*(ts: string): string =
  ## Ubah keluaran `to_char(..., 'YYYY-MM-DD"T"HH24:MI:SS.US')` (UTC) ke bentuk
  ## ISO-8601 ala `OffsetDateTime.toString()` Java: pecahan hanya 0/3/6 digit
  ## (kelompok yang bermakna), sisanya dipangkas.
  let dot = ts.find('.')
  if dot < 0:
    return ts & "Z"
  var frac = ts[dot + 1 .. ^1]
  var n = frac.len
  while n > 0 and frac[n - 1] == '0':
    dec n
  frac.setLen(n)
  if frac.len == 0:
    return ts[0 ..< dot] & "Z"
  let width = if frac.len <= 3: 3 else: 6
  while frac.len < width:
    frac.add '0'
  ts[0 ..< dot] & "." & frac & "Z"

# ── baca body JSON mentah ───────────────────────────────────────────────────

proc parseRaw*(raw: string): JsonNode =
  ## Parse body dengan literal angka dibiarkan sebagai teks mentah.
  if raw.len == 0:
    raiseApi(Http400, "data tidak valid")
  try:
    result = parseJson(raw, rawIntegers = true, rawFloats = true)
  except CatchableError:
    raiseApi(Http400, "data tidak valid")
  if result.kind != JObject:
    raiseApi(Http400, "data tidak valid")

proc field(n: JsonNode, key: string): JsonNode =
  if n.kind == JObject and n.hasKey(key): n[key] else: nil

proc numText(n: JsonNode): Option[string] =
  ## Teks mentah sebuah literal angka. `parseRaw` menyimpan literal angka sebagai
  ## `JString` tak-dikutip; string JSON asli juga `JString` tetapi `$`-nya
  ## berkutip, jadi bisa dibedakan. Nilai non-angka → `none`.
  ##
  ## Angka yang DIKUTIP diterima (parity Jackson default: `"5"` → 5). String yang
  ## bukan angka bukan urusan di sini — `parseInt`/`parseMoney` pemanggilnya yang
  ## menolaknya dengan 400.
  if n == nil: return none(string)
  case n.kind
  of JInt: some($n.num)
  of JFloat: some($n.fnum)
  of JString: some(n.str)
  else: none(string)

proc optIntField*(n: JsonNode, key: string): Option[int] =
  let f = field(n, key)
  if f == nil or f.kind == JNull: return none(int)
  let t = numText(f)
  if t.isNone: raiseApi(Http400, "data tidak valid")
  try:
    some(parseInt(t.get))
  except ValueError:
    raiseApi(Http400, "data tidak valid")

proc reqIntField*(n: JsonNode, key: string): int =
  let v = optIntField(n, key)
  if v.isNone: raiseApi(Http400, "data tidak valid")
  v.get

proc optStrField*(n: JsonNode, key: string): Option[string] =
  ## Jackson memetakan skalar lain ke `String` juga — `{"currency":5}` → "5",
  ## `true` → "true"; hanya objek/array yang bukan string. Tanpa ini,
  ## `{"description":123}` dijawab "must not be blank" padahal Java menerimanya
  ## sebagai "123".
  let f = field(n, key)
  if f == nil or f.kind == JNull: return none(string)
  case f.kind
  of JString: some(f.str)
  of JInt, JFloat: numText(f)
  of JBool: some(if f.getBool: "true" else: "false")
  else: none(string)

proc reqStrField*(n: JsonNode, key: string): string =
  let v = optStrField(n, key)
  if v.isNone: raiseApi(Http400, "data tidak valid")
  v.get

proc optMoneyField*(n: JsonNode, key: string): Option[Money] =
  let f = field(n, key)
  if f == nil or f.kind == JNull: return none(Money)
  let t = numText(f)
  if t.isNone: raiseApi(Http400, "data tidak valid")
  some(parseMoney(t.get)) # MoneyError dipetakan 400 di rute

proc reqMoneyField*(n: JsonNode, key: string): Money =
  let v = optMoneyField(n, key)
  if v.isNone: raiseApi(Http400, "data tidak valid")
  v.get

proc validDate(s: string): bool =
  if s.len != 10 or s[4] != '-' or s[7] != '-':
    return false
  try:
    discard parse(s, "yyyy-MM-dd")
    true
  except CatchableError:
    false

proc parseInvoiceInput*(raw: string): InvoiceInput =
  let n = parseRaw(raw)
  result.clientId = optIntField(n, "clientId")
  result.projectId = optIntField(n, "projectId")
  result.currency = optStrField(n, "currency")
  result.exchangeRate = optMoneyField(n, "exchangeRate")
  result.issuedAt = optStrField(n, "issuedAt")
  result.dueDays = optIntField(n, "dueDays").get(0)
  result.taxRate = optMoneyField(n, "taxRate")
  result.notes = optStrField(n, "notes")

  let items = field(n, "items")
  if items == nil or items.kind != JArray:
    raiseApi(Http400, "data tidak valid")
  for el in items.elems:
    if el.kind != JObject:
      raiseApi(Http400, "data tidak valid")
    result.items.add InvoiceItemInput(
      description: optStrField(el, "description").get(""),
      quantity: reqMoneyField(el, "quantity"),
      unitPrice: reqMoneyField(el, "unitPrice"))

proc parsePaymentInput*(raw: string): PaymentInput =
  let n = parseRaw(raw)
  result.invoiceId = optIntField(n, "invoiceId")
  result.paidAt = optStrField(n, "paidAt")
  result.amount = optMoneyField(n, "amount")
  result.currency = optStrField(n, "currency")
  result.exchangeRate = optMoneyField(n, "exchangeRate")
  result.payMethod = optStrField(n, "method")
  result.note = optStrField(n, "note")

proc parseStatusInput*(raw: string): Option[string] =
  let n = parseRaw(raw)
  optStrField(n, "status")

proc dateOrToday*(o: Option[string]): string =
  ## Tanggal terbit: pakai yang diberikan bila ada, selain itu hari ini.
  if o.isSome and o.get.len > 0: o.get else: now().format("yyyy-MM-dd")

proc validIssuedAt*(o: Option[string]): bool =
  ## true bila tanggal absen/kosong atau berformat ISO `YYYY-MM-DD` sah.
  if o.isNone or o.get.len == 0: return true
  validDate(o.get)

proc validPaidAt*(s: string): bool =
  validDate(s)
