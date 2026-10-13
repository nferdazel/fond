## invoice_pdf.nim — tata letak PDF invoice (item N18), porting `InvoicePdf.java`.
##
## Murni (tanpa DB/HTTP): menerima `Invoice` + identitas penerbit, mengembalikan
## byte PDF. Gaya sama dengan versi Java: informatif, tanpa grafis dekoratif;
## baris pajak hanya muncul bila `taxRate > 0` (non-PKP tidak tampil).
## Bilingual ID/EN dengan label dan pemformatan yang sama.
##
## Pemformatan uang meniru `DecimalFormat("#,##0.00", Locale("id-ID"))` milik Java:
## pemisah ribuan `.` dan desimal `,` — untuk SEMUA mata uang (versi Java selalu
## memakai simbol id-ID, bahkan untuk USD). Tidak ada float: angka diambil dari
## teks desimal `money.nim` lalu digitnya dikelompokkan sebagai string.
##
## Bulan singkat mengikuti CLDR yang dipakai Java (`MMM`): id = Jan Feb Mar Apr
## Mei Jun Jul Agu Sep Okt Nov Des; en = Jan..Dec (diverifikasi dengan menjalankan
## JDK: `DateTimeFormatter.ofPattern("dd MMM yyyy")`).

import std/[options, strutils, times]

import ../config
import ../money
import pdf_writer
import types

const
  # A4 dalam poin (1 pt = 1/72 inci), sama dengan `PageSize.A4` OpenPDF.
  pageW = 595.28
  pageH = 841.89
  margin = 48.0
  bodySize = 9.0
  rowHeight = 15.0
  lineHeight = 12.0

  monthsId = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep",
    "Okt", "Nov", "Des"]
  monthsEn = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep",
    "Oct", "Nov", "Dec"]

type
  Labels = object
    ## Label teks per bahasa (padanan `record Labels` Java).
    invoice, fromParty, toParty, number, issued, due, description, qty,
      unitPrice, amount, subtotal, tax, total, notes, terms: string

proc labels(lang: string): Labels =
  if lang.toLowerAscii == "en":
    Labels(invoice: "INVOICE", fromParty: "From", toParty: "To",
      number: "Number", issued: "Issued", due: "Due",
      description: "Description", qty: "Qty", unitPrice: "Unit price",
      amount: "Amount", subtotal: "Subtotal", tax: "Tax", total: "Total",
      notes: "Notes", terms: "Thank you for your business.")
  else:
    Labels(invoice: "INVOICE", fromParty: "Dari", toParty: "Kepada",
      number: "Nomor", issued: "Tanggal", due: "Jatuh tempo",
      description: "Deskripsi", qty: "Jumlah", unitPrice: "Harga satuan",
      amount: "Total baris", subtotal: "Subtotal", tax: "Pajak", total: "Total",
      notes: "Catatan", terms: "Terima kasih.")

proc issuerLines*(cfg: Config): seq[string] =
  ## Baris identitas penerbit (padanan `IssuerConfig.lines()`).
  ##
  ## Nama kosong → penanda jujur `[Nama penerbit belum diisi]`, JANGAN mengarang
  ## nama. Alamat boleh berbaris-baris (dipisah `\n`); baris kosong dibuang dan
  ## spasi tepi dipangkas. Email ditambahkan apa adanya.
  if cfg.issuerName.strip.len == 0:
    result.add "[Nama penerbit belum diisi]"
  else:
    result.add cfg.issuerName
  if cfg.issuerAddress.strip.len > 0:
    for line in cfg.issuerAddress.split('\n'):
      if line.strip.len > 0:
        result.add line.strip()
  if cfg.issuerEmail.strip.len > 0:
    result.add cfg.issuerEmail

proc formatMoneyId(m: Money): string =
  ## Uang ala `#,##0.00` id-ID: "1234.50" -> "1.234,50".
  var s = m.toPlainString()
  var neg = false
  if s.len > 0 and s[0] == '-':
    neg = true
    s = s[1 .. ^1]
  let dot = s.find('.')
  var ip = if dot < 0: s else: s[0 ..< dot]
  var frac = if dot < 0: "" else: s[dot + 1 .. ^1]
  while frac.len < 2:
    frac.add '0'
  if frac.len > 2:
    frac = frac[0 ..< 2]
  while ip.len > 1 and ip[0] == '0':
    ip = ip[1 .. ^1]
  if ip.len == 0:
    ip = "0"
  var grouped = ""
  let n = ip.len
  for i in 0 ..< n:
    if i > 0 and (n - i) mod 3 == 0:
      grouped.add '.'
    grouped.add ip[i]
  (if neg: "-" else: "") & grouped & "," & frac

proc fmtMoney(amount: Money, currency: string): string =
  currency & " " & formatMoneyId(amount)

proc trimNumber(m: Money): string =
  ## Padanan `BigDecimal.stripTrailingZeros().toPlainString()`: "2.00" -> "2".
  var s = m.toPlainString()
  if s.find('.') < 0:
    return s
  var n = s.len
  while n > 0 and s[n - 1] == '0':
    dec n
  if n > 0 and s[n - 1] == '.':
    dec n
  s[0 ..< n]

proc fmtDate(date: string, en: bool): string =
  ## `dd MMM yyyy`; "-" bila tanggal tidak ada (padanan `fmt(null)` Java).
  if date.len < 10:
    return "-"
  var month = 0
  try:
    month = parseInt(date[5 ..< 7])
  except ValueError:
    return "-"
  if month < 1 or month > 12:
    return "-"
  date[8 ..< 10] & " " & (if en: monthsEn[month - 1] else: monthsId[month - 1]) &
    " " & date[0 ..< 4]

proc dueDate(inv: Invoice): string =
  ## issuedAt + dueDays; issuedAt kosong → hari ini (padanan Java).
  let base = if inv.issuedAt.len >= 10: inv.issuedAt
             else: now().format("yyyy-MM-dd")
  try:
    result = (parse(base, "yyyy-MM-dd") + initDuration(days = inv.dueDays)).format(
      "yyyy-MM-dd")
  except CatchableError:
    result = "-"

proc ellipsize(s: string, size: float, bold: bool, maxW: float): string =
  ## Pangkas deskripsi yang lebih lebar dari kolomnya.
  if textWidth(size, bold, s) <= maxW:
    return s
  var t = s
  while t.len > 1 and textWidth(size, bold, t & "...") > maxW:
    t.setLen(t.len - 1)
  t & "..."

proc wrapText(s: string, size: float, bold: bool, maxW: float): seq[string] =
  ## Bungkus teks menjadi baris-baris tak lebih lebar dari `maxW`. Baris baru
  ## (`\n`) dipertahankan; kata yang lebih lebar dari `maxW` dipotong paksa
  ## supaya tidak ada baris yang menembus batas kanan.
  for para in s.split('\n'):
    var baris = ""
    for kata in para.splitWhitespace():
      var sisa = kata
      while sisa.len > 0:
        let gabung = if baris.len == 0: sisa else: baris & " " & sisa
        if textWidth(size, bold, gabung) <= maxW:
          baris = gabung
          break
        if baris.len > 0:
          result.add baris
          baris = ""
          continue
        # satu kata lebih lebar dari satu baris: potong pada titik terpanjang
        # yang masih muat (minimal satu karakter agar pasti maju).
        var potong = sisa.len - 1
        while potong > 1 and textWidth(size, bold, sisa[0 ..< potong]) > maxW:
          dec potong
        if potong < 1:
          potong = 1
        result.add sisa[0 ..< potong]
        sisa = sisa[potong .. ^1]
    result.add baris
  if result.len == 0:
    result.add ""

proc renderInvoicePdf*(inv: Invoice, issuer: seq[string],
    lang: string): string =
  ## Hasilkan byte PDF untuk satu invoice. `lang` "en" → Inggris, selain itu ID.
  let en = lang.toLowerAscii == "en"
  let L = labels(lang)
  let c = newCanvas(pageW, pageH)
  let left = margin
  let right = pageW - margin
  let width = right - left
  let bottom = pageH - margin
    ## Batas bawah area isi: garis dasar `y` tak boleh melewatinya.

  # ── judul + meta ──
  var y = margin + 20.0
  c.text(left, y, 20, true, L.invoice)

  y += 14.0
  c.text(left, y, bodySize, false,
    L.number & ": " & inv.number & "    |    " & L.issued & ": " &
    fmtDate(inv.issuedAt, en) & "    |    " & L.due & ": " &
    fmtDate(dueDate(inv), en) & " (" & $inv.dueDays & " " &
    (if en: "days" else: "hari") & ")")

  # ── Dari / Kepada (dua kolom sama lebar) ──
  y += 22.0
  let half = width / 2
  c.text(left, y, bodySize, true, L.fromParty)
  var ly = y + lineHeight
  for ln in issuer:
    c.text(left, ly, bodySize, false, ln)
    ly += lineHeight
  c.text(left + half, y, bodySize, true, L.toParty)
  var ly2 = y + lineHeight
  c.text(left + half, ly2, bodySize, false, inv.clientName)
  ly2 += lineHeight
  y = max(ly, ly2) + 14.0

  # ── tabel item: bobot kolom [4, 1, 1.6, 1.6] seperti Java ──
  let weights = [4.0, 1.0, 1.6, 1.6]
  var colX: array[4, float]
  var colR: array[4, float]
  var acc = left
  let wsum = 8.2
  for i in 0 .. 3:
    colX[i] = acc
    acc += width * weights[i] / wsum
    colR[i] = acc

  proc tableHeader() =
    c.text(colX[0] + 2, y, bodySize, true, L.description)
    c.text(colX[1] + 2, y, bodySize, true, L.qty)
    c.text(colX[2] + 2, y, bodySize, true, L.unitPrice)
    c.text(colX[3] + 2, y, bodySize, true, L.amount)
    c.line(left, y + 5, right, y + 5, 0.5)
    y += rowHeight

  tableHeader()
  for it in inv.items:
    if y + rowHeight > bottom:
      c.newPage()
      y = margin + 12.0
      tableHeader()
    let descW = colX[1] - colX[0] - 6
    c.text(colX[0] + 2, y, bodySize, false,
      ellipsize(it.description, bodySize, false, descW))
    let q = trimNumber(it.quantity)
    c.text(colR[1] - textWidth(bodySize, false, q) - 2, y, bodySize, false, q)
    let up = fmtMoney(it.unitPrice, inv.currency)
    c.text(colR[2] - textWidth(bodySize, false, up) - 2, y, bodySize, false, up)
    let am = fmtMoney(it.amount, inv.currency)
    c.text(colR[3] - textWidth(bodySize, false, am) - 2, y, bodySize, false, am)
    y += rowHeight

  # ── ringkasan (rata kanan) ──
  proc ensureRoom(tinggi: float) =
    ## Mulai halaman baru bila blok setinggi `tinggi` tak muat lagi — supaya
    ## baris berikutnya tidak tercetak di luar area halaman (koordinat negatif).
    if y + tinggi > bottom:
      c.newPage()
      y = margin + 12.0

  let sumRight = right
  let sumValueW = 100.0
  let labelRight = sumRight - sumValueW - 8.0
  proc sumRow(label, value: string, bold: bool) =
    c.text(labelRight - textWidth(bodySize, bold, label), y, bodySize, bold,
      label)
    c.text(sumRight - textWidth(bodySize, bold, value), y, bodySize, bold, value)
    y += 14.0

  # Ringkasan jangan terpotong di batas bawah: sisakan ruang untuk seluruh blok.
  let barisRingkas = if inv.taxRate.signum > 0: 3 else: 2
  ensureRoom(8.0 + float(barisRingkas) * 14.0)
  y += 8.0
  sumRow(L.subtotal, fmtMoney(inv.subtotal, inv.currency), false)
  if inv.taxRate.signum > 0:
    sumRow(L.tax, fmtMoney(inv.taxAmount, inv.currency), false)
  sumRow(L.total, fmtMoney(inv.total, inv.currency), true)

  # ── catatan (hanya bila tidak kosong) + footer ──
  if inv.notes.isSome and inv.notes.get.strip.len > 0:
    # Catatan bisa panjang (>1000 karakter): bungkus agar tidak melewati batas
    # kanan, dan pecah antar halaman agar tidak jatuh di bawah margin.
    let catatan = wrapText(L.notes & ": " & inv.notes.get, bodySize, false,
      width)
    y += 10.0
    for ln in catatan:
      ensureRoom(lineHeight)
      c.text(left, y, bodySize, false, ln)
      y += lineHeight

  y += 16.0
  ensureRoom(lineHeight)
  c.text(left, y, bodySize, false, L.terms)

  result = buildPdf(c)
