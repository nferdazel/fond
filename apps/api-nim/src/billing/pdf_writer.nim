## pdf_writer.nim — penulis PDF minimal (item N18).
##
## Versi Java memakai OpenPDF (`com.github.librepdf:openpdf`), yang tidak punya
## padanan di Nim. Aturan repo melarang menambah dependency, jadi berkas ini
## menulis byte PDF sendiri: cukup untuk satu hal — halaman teks invoice —
## tanpa klaim menjadi PDF lengkap.
##
## Yang ditulis (semuanya wajib agar berkas BENAR-BENAR bisa dibuka penampil,
## bukan sekadar "berawalan %PDF"):
##
##   * header `%PDF-1.4`;
##   * objek: catalog, pages, dua font (Helvetica + Helvetica-Bold, tanpa
##     embedding), dan per halaman satu objek halaman + satu content stream;
##   * tabel `xref` dengan offset BYTE yang benar, `trailer`, `startxref`, `%%EOF`;
##   * stream TIDAK dikompres sehingga teksnya bisa diperiksa test lewat `contains`.
##
## Font dasar PDF memakai StandardEncoding di dalam spesifikasi, tetapi hampir
## semua penampil menganggap WinAnsiEncoding. Kita menuliskannya eksplisit
## (`/Encoding /WinAnsiEncoding`) dan mengubah teks UTF-8 ke byte CP1252 supaya
## aksen/tanda kutip tampil benar. Karakter di luar CP1252 menjadi `?`.
##
## Koordinat: `y` dihitung dari ATAS halaman (lebih alami untuk tata letak
## dokumen); saat menulis byte, dikonversi ke ruang pengguna PDF (asal kiri-bawah).

import std/strutils

type
  PdfCanvas* = ref object
    ## Kanvas teks multi-halaman. `buildPdf` merangkainya jadi satu berkas PDF.
    pageW*: float
    pageH*: float
    pages: seq[string] ## halaman yang sudah selesai (isi stream konten)
    cur: string ## halaman yang sedang ditulis

const
  # Lebar glyph Helvetica untuk kode 32..126 (unit 1/1000 em, AFM standar).
  helvWidths = [
    278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278,
    278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584,
    584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556,
    833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278,
    278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222,
    500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500,
    500, 334, 260, 334, 584]
  # Lebar glyph Helvetica-Bold untuk kode 32..126.
  boldWidths = [
    278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278,
    278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584,
    584, 611, 975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611,
    833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333,
    278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278,
    556, 278, 889, 611, 611, 611, 611, 389, 556, 333, 611, 556, 778, 556, 556,
    500, 389, 280, 389, 584]

# ── konversi teks ke byte WinAnsi (CP1252) ──────────────────────────────────

proc winAnsiByte(cp: int): int =
  ## Satu titik kode Unicode -> posisi byte WinAnsi. 0x3F ('?') bila tak ada.
  if cp < 0x80 or (cp >= 0xA0 and cp <= 0xFF):
    return cp
  case cp
  of 0x20AC: 0x80
  of 0x201A: 0x82
  of 0x0192: 0x83
  of 0x201E: 0x84
  of 0x2026: 0x85
  of 0x2020: 0x86
  of 0x2021: 0x87
  of 0x02C6: 0x88
  of 0x2030: 0x89
  of 0x0160: 0x8A
  of 0x2039: 0x8B
  of 0x0152: 0x8C
  of 0x017D: 0x8E
  of 0x2018: 0x91
  of 0x2019: 0x92
  of 0x201C: 0x93
  of 0x201D: 0x94
  of 0x2022: 0x95
  of 0x2013: 0x96
  of 0x2014: 0x97
  of 0x02DC: 0x98
  of 0x2122: 0x99
  of 0x0161: 0x9A
  of 0x203A: 0x9B
  of 0x0153: 0x9C
  of 0x017E: 0x9E
  of 0x0178: 0x9F
  else: 0x3F

proc toWinAnsi(s: string): string =
  ## Dekode UTF-8 lalu petakan tiap titik kode ke byte WinAnsi.
  var i = 0
  while i < s.len:
    let b = uint8(s[i])
    var cp = 0
    if b < 0x80:
      cp = int(b)
      inc i
    elif (b and 0xE0) == 0xC0 and i + 1 < s.len:
      cp = (int(b and 0x1F) shl 6) or int(uint8(s[i + 1]) and 0x3F)
      i += 2
    elif (b and 0xF0) == 0xE0 and i + 2 < s.len:
      cp = (int(b and 0x0F) shl 12) or (int(uint8(s[i + 1]) and 0x3F) shl 6) or
        int(uint8(s[i + 2]) and 0x3F)
      i += 3
    elif (b and 0xF8) == 0xF0 and i + 3 < s.len:
      cp = (int(b and 0x07) shl 18) or (int(uint8(s[i + 1]) and 0x3F) shl 12) or
        (int(uint8(s[i + 2]) and 0x3F) shl 6) or int(uint8(s[i + 3]) and 0x3F)
      i += 4
    else:
      cp = 0x3F
      inc i
    result.add chr(winAnsiByte(cp))

proc escapePdf(s: string): string =
  ## Escape karakter istimewa dalam literal string PDF.
  result = newStringOfCap(s.len)
  for ch in s:
    case ch
    of '\\': result.add "\\\\"
    of '(': result.add "\\("
    of ')': result.add "\\)"
    else: result.add ch

proc fmtCoord(x: float): string =
  ## Angka koordinat ringkas: "48", "595.28", "12.5".
  result = formatFloat(x, ffDecimal, 2)
  if result.contains('.'):
    while result.len > 0 and result[^1] == '0':
      result.setLen(result.len - 1)
    if result.len > 0 and result[^1] == '.':
      result.setLen(result.len - 1)
  if result.len == 0 or result == "-0":
    result = "0"

proc glyphWidth(bold: bool, code: int): int =
  if code < 32 or code > 126:
    return 278 ## tak diketahui: pakai lebar spasi (aman, tidak menarik garis)
  if bold: boldWidths[code - 32] else: helvWidths[code - 32]

proc textWidth*(size: float, bold: bool, s: string): float =
  ## Lebar teks pada ukuran `size` (satuan 1/1000 em dikalikan ukuran).
  var w = 0
  for ch in toWinAnsi(s):
    w += glyphWidth(bold, ord(ch))
  float(w) * size / 1000.0

# ── kanvas ──────────────────────────────────────────────────────────────────

proc newCanvas*(pageW, pageH: float): PdfCanvas =
  new(result)
  result.pageW = pageW
  result.pageH = pageH
  result.pages = @[]
  result.cur = ""

proc newPage*(c: PdfCanvas) =
  ## Tutup halaman sekarang dan mulai yang baru.
  c.pages.add c.cur
  c.cur = ""

proc text*(c: PdfCanvas, x, y, size: float, bold: bool, s: string) =
  ## Tulis teks; `y` = garis dasar dihitung dari atas halaman.
  let font = if bold: "F2" else: "F1"
  c.cur.add "BT /" & font & " " & fmtCoord(size) & " Tf " & fmtCoord(x) & " " &
    fmtCoord(c.pageH - y) & " Td (" & escapePdf(toWinAnsi(s)) & ") Tj ET\n"

proc line*(c: PdfCanvas, x1, y1, x2, y2, width: float) =
  ## Garis lurus; `y` dari atas halaman.
  c.cur.add fmtCoord(width) & " w " & fmtCoord(x1) & " " & fmtCoord(c.pageH - y1) &
    " m " & fmtCoord(x2) & " " & fmtCoord(c.pageH - y2) & " l S\n"

proc pad10(n: int): string =
  result = $n
  while result.len < 10:
    result = "0" & result

proc buildPdf*(c: PdfCanvas): string =
  ## Rangkai seluruh halaman menjadi berkas PDF utuh.
  let streams = c.pages & @[c.cur]
  let n = streams.len
  let maxObj = 4 + 2 * n
  let w = fmtCoord(c.pageW)
  let h = fmtCoord(c.pageH)

  var obj = newSeq[string](maxObj + 1)
  obj[1] = "<< /Type /Catalog /Pages 2 0 R >>"

  var kids = ""
  for i in 0 ..< n:
    if i > 0: kids.add ' '
    kids.add $(5 + 2 * i) & " 0 R"
  obj[2] = "<< /Type /Pages /Kids [" & kids & "] /Count " & $n & " >>"

  obj[3] =
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"
  obj[4] =
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"

  for i in 0 ..< n:
    let pageNum = 5 + 2 * i
    let contNum = 6 + 2 * i
    obj[pageNum] = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 " & w & " " & h &
      "] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents " &
      $contNum & " 0 R >>"
    var data = streams[i]
    if data.len > 0 and data[^1] == '\n':
      data.setLen(data.len - 1)
    obj[contNum] = "<< /Length " & $data.len & " >>\nstream\n" & data &
      "\nendstream"

  var buf = "%PDF-1.4\n"
  var offs = newSeq[int](maxObj + 1)
  for i in 1 .. maxObj:
    offs[i] = buf.len
    buf.add $i & " 0 obj\n" & obj[i] & "\nendobj\n"

  let xrefOff = buf.len
  buf.add "xref\n0 " & $(maxObj + 1) & "\n"
  buf.add "0000000000 65535 f \n"
  for i in 1 .. maxObj:
    buf.add pad10(offs[i]) & " 00000 n \n"
  buf.add "trailer\n<< /Size " & $(maxObj + 1) & " /Root 1 0 R >>\n"
  buf.add "startxref\n" & $xrefOff & "\n%%EOF"

  result = buf
