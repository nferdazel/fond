## Test N18: penulis PDF + tata letak invoice.
##
## Cara jalan (cwd harus `apps/api`):
##   nim c -r --hints:off tests/t18_pdf.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_billing
## user=fond_app password=fond_app.
##
## Dua lapis uji:
##  1. **Struktur PDF** — bukan sekadar "berawalan %PDF": offset `startxref`
##     harus menunjuk ke kata `xref`, tiap entri xref menunjuk ke `<N> 0 obj`
##     yang cocok, jumlah objek konsisten, `/Count` halaman sesuai jumlah objek
##     halaman, dan `%%EOF` di akhir. Stream tidak dikompres → isi teks dicek.
##  2. **Tata letak & label** — invoice nyata lewat `invoice_service` (DB),
##     membandingkan label `lang=id` vs `lang=en`, pemformatan uang id-ID,
##     baris pajak yang muncul/hilang, dan penanda penerbit kosong.

import std/[options, os, strutils, tables, unittest]

import ../src/billing/[invoice_pdf, invoice_service, pdf_writer, types]
import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/money

proc checkPdfStructure(pdf: string) =
  check pdf.startsWith("%PDF-1.4\n")
  check pdf.endsWith("%%EOF")

  # startxref harus menunjuk tepat ke kata "xref".
  let sx = pdf.rfind("startxref")
  check sx > 0
  let tok = pdf[sx + "startxref".len .. ^1].splitWhitespace()
  check tok.len >= 1
  let xrefOff = parseInt(tok[0])
  check xrefOff > 0 and xrefOff + 4 <= pdf.len
  check pdf[xrefOff ..< xrefOff + 4] == "xref"

  # tabel xref: "xref\n0 N\n" lalu N entri.
  let lines = pdf[xrefOff .. ^1].splitLines()
  check lines[0] == "xref"
  let hdr = lines[1].splitWhitespace()
  check hdr.len == 2
  check hdr[0] == "0"
  let size = parseInt(hdr[1])
  check size >= 5
  check lines.len >= 2 + size

  let free = lines[2].splitWhitespace()
  check free.len == 3
  check free[2] == "f"

  # tiap entri 'n' menunjuk ke objek yang benar-benar ada.
  var maxObj = 0
  for i in 1 ..< size:
    let parts = lines[2 + i].splitWhitespace()
    check parts.len == 3
    check parts[1] == "00000"
    check parts[2] == "n"
    let marker = $i & " 0 obj"
    let off = parseInt(parts[0])
    check off >= 0 and off + marker.len <= pdf.len
    check pdf[off ..< off + marker.len] == marker
    maxObj = i
  check maxObj == size - 1

  # jumlah objek konsisten (semua 1..maxObj ada).
  for i in 1 .. maxObj:
    check pdf.contains($i & " 0 obj")

  # /Count = jumlah objek halaman = jumlah content stream.
  let pagesIdx = pdf.find("/Count ")
  check pagesIdx > 0
  let pages = parseInt(pdf[pagesIdx + 7 .. ^1].splitWhitespace()[0])
  check pages >= 1
  check pdf.count("/Type /Page ") == pages
  check pdf.count("/Contents ") == pages
  check pdf.count("/Length ") == pages

proc unescapePdf(s: string): string =
  ## Kebalikan `escapePdf`: `\\`, `\(`, `\)` kembali jadi satu karakter.
  var i = 0
  while i < s.len:
    if s[i] == '\\' and i + 1 < s.len:
      result.add s[i + 1]
      i += 2
    else:
      result.add s[i]
      inc i

proc parseTextOps(pdf: string):
    seq[tuple[x, y, size: float, bold: bool, text: string]] =
  ## Ambil tiap operasi teks dari content stream (tidak dikompres):
  ## `BT /Fn <size> Tf <x> <y> Td (<teks>) Tj ET`. `x`/`y` di sini koordinat
  ## ruang pengguna PDF (asal kiri-bawah), jadi `y < margin` = di luar halaman.
  var i = 0
  while true:
    let bt = pdf.find("BT ", i)
    if bt < 0:
      break
    let et = pdf.find(" ET", bt)
    if et < 0:
      break
    i = et + 1
    let op = pdf[bt ..< et]
    let tfPos = op.find(" Tf ")
    let tdPos = op.find(" Td ")
    let openParen = op.find('(')
    let closeParen = op.find(") Tj")
    if tfPos < 0 or tdPos < 0 or openParen < 0 or closeParen < 0:
      continue
    let head = op[0 ..< tfPos].splitWhitespace()
    let coords = op[tfPos + 4 ..< tdPos].splitWhitespace()
    result.add (parseFloat(coords[0]), parseFloat(coords[1]),
      parseFloat(head[^1]), head[^2] == "/F2",
      unescapePdf(op[openParen + 1 ..< closeParen]))

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_billing", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false)

proc findMigrationsDir(): string =
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "apps" / "api" / "db" / "migration"
    if dirExists(cand):
      return cand
    let parent = parentDir(d)
    if parent == d:
      break
    d = parent
  raise newException(ValueError,
    "direktori migrasi tidak ditemukan dari " & getCurrentDir())

let db = openDb(testCfg())

proc resetSchema() =
  discard db.execRaw("DROP SCHEMA IF EXISTS public CASCADE")
  discard db.execRaw("CREATE SCHEMA public")
  let res = runMigrations(db, findMigrationsDir())
  doAssert res.applied.len == 11, "migrasi tidak lengkap: " & $res.applied.len

proc seedClient(name = "PT Uji"): int =
  db.queryOne("INSERT INTO client (name, default_currency) VALUES (?, 'IDR') " &
    "RETURNING id", arg(name)).get.intv("id")

proc item(desc, qty, price: string): InvoiceItemInput =
  InvoiceItemInput(description: desc, quantity: parseMoney(qty),
    unitPrice: parseMoney(price))

proc baseInput(clientId: int, taxRate = "0.00"): InvoiceInput =
  InvoiceInput(clientId: some(clientId), projectId: none(int),
    currency: some("IDR"), exchangeRate: some(parseMoney("1")),
    issuedAt: some("2026-10-03"), dueDays: 10, taxRate: some(parseMoney(taxRate)),
    notes: some("Catatan uji"), items: @[])

suite "penulis PDF (murni, tanpa DB)":
  test "PDF minimal berstruktur benar dan bisa dibuka":
    let inv = Invoice(id: 1, clientId: 1, clientName: "PT Contoh", number:
      "INV-2026-0001", status: "draft", currency: "IDR",
      exchangeRate: parseMoney("1"), issuedAt: "2026-10-03", dueDays: 10,
      taxRate: parseMoney("0.11"), subtotal: parseMoney("100.00"),
      taxAmount: parseMoney("11.00"), total: parseMoney("111.00"), notes:
      some("hai"), items: @[InvoiceItem(id: 1, description: "Jasa",
      quantity: parseMoney("1.00"), unitPrice: parseMoney("100.00"),
      amount: parseMoney("100.00"), sortOrder: 0)])
    let pdf = renderInvoicePdf(inv, @["PT Contoh", "Jl. Contoh 1"], "id")
    checkPdfStructure(pdf)

  test "penerbit kosong -> penanda jujur, tanpa nama karangan":
    let lines = issuerLines(Config())
    check lines == @["[Nama penerbit belum diisi]"]
    let inv = Invoice(number: "INV-2026-0002", currency: "IDR",
      exchangeRate: parseMoney("1"), issuedAt: "2026-10-03", dueDays: 0,
      taxRate: parseMoney("0"), subtotal: parseMoney("0"), taxAmount:
      parseMoney("0"), total: parseMoney("0"), items: @[])
    let pdf = renderInvoicePdf(inv, lines, "id")
    check pdf.contains("[Nama penerbit belum diisi]")

  test "issuerLines: alamat berbaris, baris kosong dibuang, spasi dipangkas":
    let lines = issuerLines(Config(issuerName: "PT Contoh",
      issuerAddress: "Jl. A\n\n  Jl. B  \n", issuerEmail: "a@b.c"))
    check lines == @["PT Contoh", "Jl. A", "Jl. B", "a@b.c"]

  test "isi panjang -> lebih dari satu halaman, /Count konsisten":
    var items: seq[InvoiceItem]
    for i in 0 ..< 120:
      items.add InvoiceItem(id: i, description: "Baris " & $i,
        quantity: parseMoney("1.00"), unitPrice: parseMoney("1000.00"),
        amount: parseMoney("1000.00"), sortOrder: i)
    let inv = Invoice(number: "INV-2026-0003", currency: "IDR",
      exchangeRate: parseMoney("1"), issuedAt: "2026-10-03", dueDays: 1,
      taxRate: parseMoney("0"), subtotal: parseMoney("120000.00"), taxAmount:
      parseMoney("0"), total: parseMoney("120000.00"), items: items)
    let pdf = renderInvoicePdf(inv, @["Penerbit"], "en")
    checkPdfStructure(pdf)
    let pagesIdx = pdf.find("/Count ")
    check parseInt(pdf[pagesIdx + 7 .. ^1].splitWhitespace()[0]) > 1

  test "A-32: 42 item + catatan panjang tetap di dalam margin":
    var items: seq[InvoiceItem]
    for i in 0 ..< 42:
      items.add InvoiceItem(id: i, description: "Baris item " & $i,
        quantity: parseMoney("1.00"), unitPrice: parseMoney("1000.00"),
        amount: parseMoney("1000.00"), sortOrder: i)
    let notes = "Catatan sangat panjang yang harus dibungkus rapi. ".repeat(40)
    let inv = Invoice(id: 9, clientId: 1, clientName: "PT Uji",
      number: "INV-2026-0009", status: "draft", currency: "IDR",
      exchangeRate: parseMoney("1"), issuedAt: "2026-10-03", dueDays: 10,
      taxRate: parseMoney("0.11"), subtotal: parseMoney("45000.00"),
      taxAmount: parseMoney("4950.00"), total: parseMoney("49950.00"),
      notes: some(notes), items: items)
    let pdf = renderInvoicePdf(inv, @["PT Penerbit"], "id")
    checkPdfStructure(pdf)

    const m = 48.0
    let right = 595.28 - m
    let ops = parseTextOps(pdf)
    check ops.len > 0
    var minY = 1.0e9
    var maxX = 0.0
    for o in ops:
      let w = textWidth(o.size, o.bold, o.text)
      minY = min(minY, o.y)
      maxX = max(maxX, o.x + w)
      # tidak jatuh di bawah margin bawah (koordinat PDF harus positif)
      check o.y >= m - 0.01
      check o.y <= 841.89
      # mulai dan berakhir di dalam batas kiri/kanan
      check o.x >= m - 0.01
      check o.x + w <= right + 0.5

    let pagesIdx = pdf.find("/Count ")
    let pages = parseInt(pdf[pagesIdx + 7 .. ^1].splitWhitespace()[0])
    echo "A-32: halaman=", pages, " item=", inv.items.len,
      " minY=", formatFloat(minY, ffDecimal, 2),
      " maxX=", formatFloat(maxX, ffDecimal, 2),
      " (margin bawah=", formatFloat(m, ffDecimal, 2),
      ", batas kanan=", formatFloat(right, ffDecimal, 2), ")"
    check pages >= 2
    check minY >= m - 0.01
    check maxX <= right + 0.5

suite "tata letak dari invoice nyata (DB)":
  test "lang=id: label, uang id-ID, tanggal, jumlah item":
    resetSchema()
    let cid = seedClient("PT Harness Alpha")
    var inp = baseInput(cid, "0.11")
    inp.items = @[item("Design", "2.00", "500.00"), item("Dev", "1.00",
      "1000.00")]
    let inv = create(db, inp)

    let pdf = renderInvoicePdf(inv, @["PT Harness Alpha", "Jl. Alpha 1"], "id")
    checkPdfStructure(pdf)
    # isi penting
    check pdf.contains("INVOICE")
    check pdf.contains(inv.number)
    check pdf.contains("PT Harness Alpha")
    check pdf.contains("Dari")
    check pdf.contains("Kepada")
    check pdf.contains("Nomor")
    check pdf.contains("Jatuh tempo")
    check pdf.contains("Deskripsi")
    check pdf.contains("Harga satuan")
    check pdf.contains("Total baris")
    check pdf.contains("Pajak")
    check pdf.contains("Catatan: Catatan uji")
    check pdf.contains("Terima kasih.")
    # uang gaya id-ID: subtotal 2000.00, pajak 220.00, total 2220.00
    check pdf.contains("IDR 2.000,00")
    check pdf.contains("IDR 220,00")
    check pdf.contains("IDR 2.220,00")
    check pdf.contains("IDR 500,00")
    # tanggal id + jumlah hari
    check pdf.contains("03 Okt 2026")
    check pdf.contains("13 Okt 2026")
    check pdf.contains("10 hari")
    # kuantitas di-trim (2.00 -> 2)
    check pdf.contains("(2) Tj")

  test "lang=en: label Inggris, tanpa label Indonesia":
    resetSchema()
    let cid = seedClient("Harness Beta LLC")
    var inp = baseInput(cid, "0.11")
    inp.items = @[item("Consulting", "5.00", "100.00")]
    let inv = create(db, inp)

    let pdf = renderInvoicePdf(inv, @["Issuer Co"], "en")
    checkPdfStructure(pdf)
    check pdf.contains("Number")
    check pdf.contains("Issued")
    check pdf.contains("Due")
    check pdf.contains("Description")
    check pdf.contains("Unit price")
    check pdf.contains("Subtotal")
    check pdf.contains("Tax")
    check pdf.contains("Notes: Catatan uji")
    check pdf.contains("Thank you for your business.")
    check pdf.contains("From")
    check pdf.contains("To")
    check pdf.contains("03 Oct 2026")
    check pdf.contains("days")
    check not pdf.contains("Dari")
    check not pdf.contains("Kepada")
    check not pdf.contains("Terima kasih")
    check not pdf.contains("Jatuh tempo")

  test "taxRate 0 (non-PKP): baris pajak tidak tampil":
    resetSchema()
    let cid = seedClient("PT Non PKP")
    var inp = baseInput(cid, "0.00")
    inp.items = @[item("Jasa", "1.00", "100.00")]
    let inv = create(db, inp)

    let idPdf = renderInvoicePdf(inv, @["Penerbit"], "id")
    let enPdf = renderInvoicePdf(inv, @["Issuer"], "en")
    # label ringkasan "Pajak"/"Tax" harus absen saat tarif 0 (non-PKP).
    check not idPdf.contains("Pajak")
    check not enPdf.contains("Tax")
    check idPdf.contains("Subtotal")
    check idPdf.contains("Total")
