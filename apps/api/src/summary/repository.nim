## Akses data ringkasan (Overview) — **porting langsung** `SummaryRepository.java`
## supaya nilainya sama terhadap DB yang sama.
##
## Tanpa aturan bisnis; orkestrasi ada di `summary/service.nim`.
##
## Uang dibaca sebagai **teks** numeric apa adanya (D-03). SUM/COALESCE numeric
## dari Postgres sudah berbentuk teks dengan skala yang benar (`1600500.00`),
## jadi tidak perlu — dan tidak boleh — melewati float.

import std/[options]

import ../db
import ../timestamp

type
  ProjectRow* = object
    id*: int64
    name*, clientName*, status*: string

  InvoiceRow* = object
    ## Satu invoice yang belum lunas, dengan angka mentah yang dibutuhkan
    ## ringkasan. Perhitungan pajak/sisa ada di `service.nim`.
    id*: int64
    number*, clientName*, status*, currency*: string
    total*: string
      ## Subtotal item invoice (`SUM(invoice_item.amount)`), teks numeric apa
      ## adanya: `500.00`. Arti lama (`total`) dipertahankan.
    taxRate*, exchangeRate*: string
      ## `tax_rate` dan `exchange_rate` invoice apa adanya.
    paid*: string
      ## Total pembayaran dalam **mata uang invoice**: nilai nominal bila
      ## pembayaran sejenis, atau `amount_idr / exchange_rate` bila beda mata
      ## uang. Pembagian dilakukan di SQL karena `money.nim` tidak punya
      ## pembagian, dan numeric Postgres tetap desimal eksak (bukan float).
    issuedAt*, dueAt*: string
      ## `YYYY-MM-DD`.
    daysLate*: int
      ## Selisih hari lewat `dueAt` (boleh 0); nol untuk yang lunas diatur service.
    pastDue*: bool
      ## `dueAt < CURRENT_DATE` — dipakai service untuk `overdue`.

  ChecksRow* = object
    ## Angka panel coverage dari tabel `check_result`.
    monitors*, up*: int64
      ## Hanya monitor AKTIF. Monitor yang dimatikan pemilik tidak dicek lagi,
      ## jadi hasil terakhirnya bisa berumur berhari-hari: menghitungnya membuat
      ## rasio turun karena host yang sudah dipensiunkan, bukan karena ada yang
      ## mati. Jumlahnya dipisah ke `inactive`.
    inactive*: int64
      ## Monitor dengan `active = false`, dilaporkan terpisah supaya panel bisa
      ## jujur soal apa yang tidak dihitung.
    lastRunAt*: Option[string]
    observedHours*, windowHours*: string
      ## Teks numeric apa adanya, dua desimal: `7.58`, `192.39`. Dua desimal
      ## dipilih supaya rasio yang ditampilkan desain (3,9%) bisa dihitung dari
      ## nilai ini tanpa berubah jadi 4,0%.

proc countClients*(db: Db): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM client").get.intv("n"))

proc countProjects*(db: Db): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM project").get.intv("n"))

proc countInvoicesByStatus*(db: Db, status: string): int64 =
  int64(db.queryOne("SELECT count(*) AS n FROM invoice WHERE status = ?",
    arg(status)).get.intv("n"))

proc incomeIdr*(db: Db): string =
  ## `COALESCE(SUM(amount_idr),0)` dari pembayaran — teks numeric apa adanya.
  ##
  ## Pembayaran pada invoice `void` tidak dihitung: invoice itu dibatalkan, jadi
  ## uangnya bukan pendapatan. Tanpa filter ini, membatalkan invoice tidak
  ## mengubah pendapatan sama sekali. Pembayaran tanpa invoice (kas bebas) tetap
  ## dihitung — LEFT JOIN mempertahankan baris dengan `invoice_id` NULL.
  db.queryOne(
    "SELECT COALESCE(SUM(p.amount_idr),0) AS income FROM payment p " &
    "LEFT JOIN invoice i ON i.id = p.invoice_id " &
    "WHERE i.id IS NULL OR i.status <> 'void'").get.str("income")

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

proc openInvoiceRows*(db: Db): seq[InvoiceRow] =
  ## Semua invoice draft/sent, terbaru dulu. **Tanpa LIMIT**: blok `outstanding`
  ## harus menjumlahkan seluruh utang, bukan delapan baris yang tampil; service
  ## yang memotong daftar tampilan ke delapan (parity lama).
  let rows = db.queryRows(
    "SELECT i.id, i.number, c.name AS client_name, i.status, i.currency, " &
    "i.tax_rate, i.exchange_rate, " &
    "to_char(i.issued_at, 'YYYY-MM-DD') AS issued_at, " &
    "to_char(i.issued_at + i.due_days, 'YYYY-MM-DD') AS due_at, " &
    "GREATEST(CURRENT_DATE - (i.issued_at + i.due_days), 0) AS days_late, " &
    "(i.issued_at + i.due_days < CURRENT_DATE) AS past_due, " &
    "(SELECT COALESCE(SUM(ii.amount),0) FROM invoice_item ii " &
    " WHERE ii.invoice_id = i.id) AS total, " &
    "COALESCE((SELECT ROUND(SUM(CASE WHEN p.currency = i.currency " &
    "  THEN p.amount ELSE p.amount_idr / NULLIF(i.exchange_rate, 0) END), 2) " &
    " FROM payment p WHERE p.invoice_id = i.id), 0) AS paid " &
    "FROM invoice i JOIN client c ON c.id = i.client_id " &
    "WHERE i.status IN ('draft','sent') " &
    "ORDER BY i.issued_at DESC")
  for row in rows:
    result.add InvoiceRow(
      id: int64(row.intv("id")),
      number: row.str("number"),
      clientName: row.str("client_name"),
      status: row.str("status"),
      currency: row.str("currency"),
      taxRate: row.str("tax_rate"),
      exchangeRate: row.str("exchange_rate"),
      paid: row.str("paid"),
      issuedAt: row.str("issued_at"),
      dueAt: row.str("due_at"),
      daysLate: row.intv("days_late"),
      pastDue: row.boolv("past_due"),
      total: row.str("total"))

proc checksRow*(db: Db): ChecksRow =
  ## Register cek: jumlah monitor AKTIF, monitor aktif yang hasil terakhirnya
  ## up, jumlah monitor nonaktif, cek terakhir, dan cakupan waktu.
  ##
  ## `monitors`/`up` hanya menghitung `active = true`. Monitor nonaktif berhenti
  ## dicek, jadi hasil terakhirnya bisa berumur berhari-hari dan bukan bukti apa
  ## pun; jumlahnya dilaporkan di `inactive` supaya selisihnya terlihat.
  ##
  ## `observedHours` = waktu yang benar-benar teramati: menit yang punya minimal
  ## satu `check_result` dibagi 60, **bukan** banyak baris. Satu bucket jam akan
  ## menghitung celah di dalam jam itu sebagai teramati (di fond_v7_demo: 10 jam,
  ## padahal yang benar-benar teramati 7,6 jam — ada lubang 6 dan 19 menit).
  ## `windowHours` = jarak `min(checked_at)`..`max(...)`. Bucket memakai UTC
  ## supaya tidak bergantung TimeZone sesi Postgres (di sini Asia/Jakarta, di
  ## produksi UTC). Keduanya numeric teks dua desimal.
  let row = db.queryOne(
    "SELECT " &
    "(SELECT count(*) FROM monitor WHERE active) AS monitors, " &
    "(SELECT count(*) FROM monitor m LEFT JOIN LATERAL (" &
    "  SELECT up FROM check_result c WHERE c.monitor_id = m.id " &
    "  ORDER BY c.checked_at DESC, c.id DESC LIMIT 1) r ON true " &
    " WHERE m.active AND r.up) AS up, " &
    "(SELECT count(*) FROM monitor WHERE NOT active) AS inactive, " &
    tsSql("(SELECT max(checked_at) FROM check_result)") & " AS last_run_at, " &
    "COALESCE(round((SELECT count(DISTINCT date_trunc('minute', " &
    "  checked_at AT TIME ZONE 'UTC'))::numeric / 60 FROM check_result), 2), 0.0) " &
    "  AS observed_hours, " &
    "round(COALESCE(extract(epoch FROM (" &
    "  (SELECT max(checked_at) FROM check_result) - " &
    "  (SELECT min(checked_at) FROM check_result))) / 3600, 0.0)::numeric, 2) " &
    "  AS window_hours").get
  ChecksRow(
    monitors: int64(row.intv("monitors")),
    up: int64(row.intv("up")),
    inactive: int64(row.intv("inactive")),
    lastRunAt: row.optStr("last_run_at").map(formatTimestamp),
    observedHours: row.str("observed_hours"),
    windowHours: row.str("window_hours"))
