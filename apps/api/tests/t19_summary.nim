## Test N19: ringkasan dashboard (`GET /api/summary`) terhadap Postgres lokal.
##
## Yang diuji di sini adalah angka yang dihitung repository/service dan BENTUK
## JSON-nya — khususnya uang sebagai token angka apa adanya (D-03): bukan string,
## bukan lewat float. Kontrak lengkap per endpoint sudah dipatok harness golden
## (`summary.200`, `summary_unauth.401`).
##
## Cara jalan (cwd `apps/api`):
##   nim c -r --hints:off tests/t19_summary.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_summary
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## ASLI repo Java, jadi SQL-nya diuji terhadap skema sebenarnya.

import std/[json, options, os, strutils, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/money
import ../src/summary/[repository, service, wire]
import ./helpers

let db = openDb(testCfg("fond_summary"))

# ── pembantu data uji ───────────────────────────────────────────────────────
# Nilai uang selalu teks desimal (tanpa float), dan `issued_at` selalu eksplisit
# supaya urutan `ORDER BY issued_at DESC` tidak bergantung jam.

proc buatKlien(nama: string): int64 =
  int64(db.queryOne(
    "INSERT INTO client (name, email) VALUES (?, ?) RETURNING id",
    arg(nama), arg("klien" & $nama.len & "@example.test")).get.intv("id"))

proc buatProject(clientId: int64, nama: string, status = "active"): int64 =
  int64(db.queryOne(
    "INSERT INTO project (client_id, name, status) VALUES (?, ?, ?) RETURNING id",
    arg(int(clientId)), arg(nama), arg(status)).get.intv("id"))

proc buatInvoice(clientId: int64, nomor: string, status: string,
    issuedAt: string, currency = "IDR", dueDays = 14,
    taxRate = "0", exchangeRate = "1",
    items: seq[tuple[qty, unit, amount: string]] = @[]): int64 =
  let id = int64(db.queryOne(
    "INSERT INTO invoice (client_id, number, status, currency, issued_at, " &
    "due_days, tax_rate, exchange_rate) " &
    "VALUES (?, ?, ?, ?, ?::date, ?, ?::numeric, ?::numeric) RETURNING id",
    arg(int(clientId)), arg(nomor), arg(status), arg(currency),
    arg(issuedAt), arg(dueDays), arg(taxRate), arg(exchangeRate)).get.intv("id"))
  for it in items:
    discard db.exec(
      "INSERT INTO invoice_item (invoice_id, description, quantity, unit_price, amount) " &
      "VALUES (?, 'jasa', ?::numeric, ?::numeric, ?::numeric)",
      arg(int(id)), arg(it.qty), arg(it.unit), arg(it.amount))
  id

proc buatPembayaran(invoiceId: int64, amountIdr: string,
    amount = "", currency = "IDR", exchangeRate = "1") =
  ## `amount` kosong = sama dengan `amount_idr` (pembayaran IDR biasa).
  let nominal = if amount.len == 0: amountIdr else: amount
  discard db.exec(
    "INSERT INTO payment (invoice_id, paid_at, amount, currency, exchange_rate, amount_idr) " &
    "VALUES (?, CURRENT_DATE, ?::numeric, ?, ?::numeric, ?::numeric)",
    arg(int(invoiceId)), arg(nominal), arg(currency), arg(exchangeRate),
    arg(amountIdr))

proc buatMonitor(nama: string, active = true): int64 =
  int64(db.queryOne(
    "INSERT INTO monitor (name, url, kind, interval_sec, active) " &
    "VALUES (?, ?, 'http', 60, ?) RETURNING id",
    arg(nama), arg("https://" & nama & ".example.test/"), arg(active)).get.intv("id"))

proc buatCek(monitorId: int64, menitLalu: int, up: bool) =
  discard db.exec(
    "INSERT INTO check_result (monitor_id, checked_at, up) " &
    "VALUES (?, now() - (? || ' minutes')::interval, ?)",
    arg(int(monitorId)), arg(menitLalu), arg(up))

suite "ringkasan (summary)":
  setup:
    resetSchema(db)
    # Skema direset tiap test, jadi memo checks dari test sebelumnya harus
    # dibuang. Tanpa ini test kedua membaca angka DB lama.
    resetChecksMemo()

  test "hitung klien, project, status invoice, dan pendapatan IDR":
    let c1 = buatKlien("PT Alpha")
    let c2 = buatKlien("Beta LLC")
    discard buatProject(c1, "Proyek A")
    discard buatProject(c2, "Proyek B", "done")
    let inv1 = buatInvoice(c1, "INV-2026-0001", "draft", "2026-01-02",
      items = @[("2", "1000.00", "2000.00")])
    discard buatInvoice(c2, "INV-2026-0002", "sent", "2026-01-01",
      currency = "USD", items = @[("1", "500.00", "500.00")])
    let inv3 = buatInvoice(c1, "INV-2026-0003", "paid", "2025-12-31",
      items = @[("1", "300.00", "300.00")])
    buatPembayaran(inv3, "1600500.00")
    buatPembayaran(inv3, "100.00")

    let s = loadSummary(db)
    check s.clients == 2
    check s.projects == 2
    check s.invoicesDraft == 1
    check s.invoicesSent == 1
    check s.invoicesPaid == 1
    # SUM numeric apa adanya, tanpa lewat float: 1600500.00 + 100.00.
    check s.incomeIdr == "1600600.00"

    # Project 'done' tidak ikut.
    check s.activeProjects.len == 1
    check s.activeProjects[0].name == "Proyek A"
    check s.activeProjects[0].clientName == "PT Alpha"

    # Hanya draft/sent; terbaru dulu; total = subtotal item.
    check s.openInvoices.len == 2
    check s.openInvoices[0].number == "INV-2026-0001"
    check s.openInvoices[0].total == "2000.00"
    check s.openInvoices[0].currency == "IDR"
    check s.openInvoices[1].number == "INV-2026-0002"
    check s.openInvoices[1].total == "500.00"

  test "activeProjects paling banyak 8 dan urut nama":
    let c = buatKlien("PT Banyak")
    for i in 1 .. 10:
      discard buatProject(c, "Proyek " & align($i, 2, '0'))

    let s = loadSummary(db)
    check s.activeProjects.len == 8
    check s.activeProjects[0].name == "Proyek 01"
    check s.activeProjects[7].name == "Proyek 08"

  test "incomeIdr tidak menghitung pembayaran pada invoice void":
    let c = buatKlien("PT Batal")
    let invVoid = buatInvoice(c, "INV-2026-0010", "void", "2026-01-01")
    buatPembayaran(invVoid, "500000.00")
    let invSent = buatInvoice(c, "INV-2026-0011", "sent", "2026-01-01")
    buatPembayaran(invSent, "250000.00")
    # Pembayaran kas tanpa invoice (invoice_id NULL) tetap pendapatan.
    discard db.exec(
      "INSERT INTO payment (invoice_id, paid_at, amount, currency, " &
      "exchange_rate, amount_idr) VALUES (NULL, CURRENT_DATE, 100.00, " &
      "'IDR', 1, 100.00)")

    let s = loadSummary(db)
    # 250000 + 100 kas; 500000 pada invoice void tidak dihitung.
    check s.incomeIdr == "250100.00"

  test "invoice tanpa item dan tanpa pembayaran dihitung nol, bukan kosong":
    let c = buatKlien("PT Kosong")
    discard buatInvoice(c, "INV-2026-0009", "sent", "2026-01-01")

    let s = loadSummary(db)
    check s.incomeIdr == "0"
    check s.openInvoices.len == 1
    check s.openInvoices[0].total == "0"

  test "field aditif: PPN, pembayaran, sisa, tanggal, dan overdue":
    let c = buatKlien("PT Pajak")
    discard buatInvoice(c, "INV-2026-0010", "sent", "2026-01-10",
      dueDays = 14, taxRate = "0.11",
      items = @[("1", "18500000.00", "18500000.00")])
    let inv4 = buatInvoice(c, "INV-2026-0011", "draft", "2026-01-15",
      dueDays = 30, taxRate = "0.11",
      items = @[("1", "1000.00", "1000.00")])
    discard buatInvoice(c, "INV-2026-0012", "sent", "2026-01-20",
      items = @[("1", "300.00", "300.00")])
    discard buatInvoice(c, "INV-2026-0013", "sent", "2026-01-25",
      dueDays = 0, items = @[("1", "900.00", "900.00")])
    buatPembayaran(inv4, "500.00")

    let s = loadSummary(db)
    let inv = s.openInvoices[0] # terbaru dulu: INV-2026-0013
    check inv.number == "INV-2026-0013"
    check inv.subtotal == parseMoney("900.00")
    check inv.taxAmount == parseMoney("0.00")
    check inv.totalWithTax == parseMoney("900.00")
    check inv.paid == parseMoney("0.00")
    check inv.remaining == parseMoney("900.00")

    let pajak = s.openInvoices[1] # INV-2026-0012
    check pajak.taxAmount == parseMoney("0.00")

    let draft = s.openInvoices[2] # INV-2026-0011
    check draft.subtotal == parseMoney("1000.00")
    check draft.taxAmount == parseMoney("110.00")
    check draft.totalWithTax == parseMoney("1110.00")
    check draft.paid == parseMoney("500.00")
    check draft.remaining == parseMoney("610.00")
    check draft.issuedAt == "2026-01-15"
    check draft.dueAt == "2026-02-14"
    # Draft sudah lewat jatuh tempo, jadi lateDays > 0, tapi tidak pernah
    # dihitung overdue karena statusnya bukan `sent`.
    check draft.overdue == false
    check draft.lateDays > 0

  test "remaining tidak pernah negatif walau dibayar lebih":
    let c = buatKlien("PT Lebih")
    let inv = buatInvoice(c, "INV-2026-0020", "sent", "2026-01-01",
      dueDays = 14, items = @[("1", "100.00", "100.00")])
    buatPembayaran(inv, "150.00")

    let s = loadSummary(db)
    check s.openInvoices[0].paid == parseMoney("150.00")
    check s.openInvoices[0].remaining == parseMoney("0.00")
    check s.openInvoices[0].lateDays == 0
    # Invoice lunas tidak ikut outstanding.
    check s.outstanding.len == 0

  test "outstanding: satu entri per mata uang, tanpa penjumlahan lintas mata uang":
    let c = buatKlien("PT Dua Mata Uang")
    let idr1 = buatInvoice(c, "INV-2026-0030", "sent", "2026-01-02",
      taxRate = "0.11", items = @[("1", "1000.00", "1000.00")])
    discard buatInvoice(c, "INV-2026-0031", "draft", "2026-01-03",
      taxRate = "0.11", items = @[("1", "500.00", "500.00")])
    let usd = buatInvoice(c, "INV-2026-0032", "sent", "2026-01-04",
      currency = "USD", exchangeRate = "16000",
      items = @[("1", "500.00", "500.00")])
    # Invoice lunas tidak boleh ikut.
    let lunas = buatInvoice(c, "INV-2026-0033", "sent", "2026-01-05",
      items = @[("1", "300.00", "300.00")])
    buatPembayaran(idr1, "500.00")
    buatPembayaran(usd, "100.00", amount = "100.00", currency = "USD",
      exchangeRate = "16000")
    buatPembayaran(lunas, "300.00")

    let s = loadSummary(db)
    check s.outstanding.len == 2
    check s.outstanding[0].currency == "IDR"
    check s.outstanding[0].count == 2
    check s.outstanding[0].totalWithTax == parseMoney("1665.00") # 1110 + 555
    check s.outstanding[0].paid == parseMoney("500.00")
    check s.outstanding[0].remaining == parseMoney("1165.00")
    check s.outstanding[1].currency == "USD"
    check s.outstanding[1].count == 1
    check s.outstanding[1].totalWithTax == parseMoney("500.00")
    check s.outstanding[1].paid == parseMoney("100.00")
    check s.outstanding[1].remaining == parseMoney("400.00")

  test "pembayaran beda mata uang dikonversi ke mata uang invoice":
    let c = buatKlien("PT Valas")
    let inv = buatInvoice(c, "INV-2026-0040", "sent", "2026-01-01",
      currency = "USD", exchangeRate = "16000",
      items = @[("1", "100.00", "100.00")])
    # 800.000 IDR = 50 USD di kurs invoice.
    buatPembayaran(inv, "800000.00", amount = "800000.00", currency = "IDR")

    let s = loadSummary(db)
    check s.openInvoices[0].paid == parseMoney("50.00")
    check s.openInvoices[0].remaining == parseMoney("50.00")

  test "overdue hanya sent, belum lunas, dan sudah lewat dueAt":
    let c = buatKlien("PT Telat")
    discard buatInvoice(c, "INV-2026-0050", "sent", "2020-01-01",
      dueDays = 14, items = @[("1", "100.00", "100.00")])
    discard buatInvoice(c, "INV-2026-0051", "sent", "2020-01-01", dueDays = 0,
      items = @[("1", "100.00", "100.00")])
    let lunas = buatInvoice(c, "INV-2026-0052", "sent", "2020-01-01",
      items = @[("1", "100.00", "100.00")])
    discard buatInvoice(c, "INV-2026-0053", "draft", "2020-01-01",
      items = @[("1", "100.00", "100.00")])
    buatPembayaran(lunas, "100.00")

    let s = loadSummary(db)
    for inv in s.openInvoices:
      if inv.number == "INV-2026-0052":
        check inv.overdue == false
        check inv.lateDays == 0
      elif inv.number == "INV-2026-0053":
        check inv.overdue == false # draft tidak pernah overdue
      else:
        check inv.overdue == true
        check inv.lateDays > 0

  test "checks: observedHours dihitung dari jam teramati, bukan count baris":
    let dasar = db.queryOne(
      "SELECT count(*) AS n FROM monitor WHERE active").get.intv("n")
    let m1 = buatMonitor("Monitor Satu")
    discard buatMonitor("Monitor Dua", active = false)
    # Tiga cek di menit yang sama = satu menit teramati, bukan tiga.
    for _ in 1 .. 30:
      buatCek(m1, 60, true)
    # Menit lain: total dua menit teramati.
    buatCek(m1, 59, false)

    resetChecksMemo()
    let s = loadSummary(db)
    # Hanya monitor AKTIF yang dihitung; yang dimatikan dilaporkan terpisah.
    check s.checks.monitors == dasar + 1
    check s.checks.inactive == 1
    # Terakhir dicek = monitor yang up terakhir; m1 cek terakhirnya down.
    check s.checks.up == 0
    check s.checks.lastRunAt.isSome
    # 31 baris, tapi hanya 2 menit yang teramati → 0.03 jam. Kalau dihitung
    # per baris, hasilnya 0.52 dan test ini merah.
    check s.checks.observedHours == "0.03"
    # Jarak cek pertama..terakhir = 1 menit → 0.02 jam.
    check s.checks.windowHours == "0.02"

  test "checks: monitor nonaktif tidak masuk monitors/up, tetap di inactive":
    let dasarAktif = db.queryOne(
      "SELECT count(*) AS n FROM monitor WHERE active").get.intv("n")
    let m1 = buatMonitor("Monitor Aktif")
    buatCek(m1, 1, true)
    let m2 = buatMonitor("Monitor Mati", active = false)
    # Hasil terakhir monitor nonaktif adalah UP, tapi ia tidak boleh menaikkan
    # rasio: tidak ada yang mengeceknya lagi.
    buatCek(m2, 1, true)

    resetChecksMemo()
    let s = loadSummary(db)
    check s.checks.monitors == dasarAktif + 1
    check s.checks.up == 1
    check s.checks.inactive == 1

  test "checks: memo 60 detik, panggilan kedua tidak menjalankan kueri lagi":
    let dasar = db.queryOne(
      "SELECT count(*) AS n FROM monitor WHERE active").get.intv("n")
    let m1 = buatMonitor("Monitor Memo")
    buatCek(m1, 1, true)

    resetChecksMemo()
    let a = checksBlock(db, 60.0, nowTs = 1000.0)
    check a.monitors == dasar + 1
    check a.inactive == 0

    # Ubah data; dalam jendela memo, hasil lama harus dikembalikan. Kalau kueri
    # jalan lagi, monitor ini akan terlihat dan test merah.
    discard buatMonitor("Monitor Baru")
    let b = checksBlock(db, 60.0, nowTs = 1030.0)
    check b.monitors == dasar + 1

    # Lewat jendela: kueri jalan lagi dan data baru terlihat.
    let c = checksBlock(db, 60.0, nowTs = 1061.0)
    check c.monitors == dasar + 2

  test "checks: satu monitor up terakhir dihitung, windowHours dari jarak cek":
    let dasar = db.queryOne(
      "SELECT count(*) AS n FROM monitor WHERE active").get.intv("n")
    let m1 = buatMonitor("Monitor Naik")
    let m2 = buatMonitor("Monitor Turun")
    var menit = 0
    while menit <= 60:
      buatCek(m1, 120 - menit, menit < 60)
      buatCek(m2, 120 - menit, false)
      menit += 1
    buatCek(m1, 60, true)

    resetChecksMemo()
    let s = loadSummary(db)
    check s.checks.monitors == dasar + 2
    check s.checks.up == 1
    # 62 menit teramati (0..60 plus 60) = 1.02 jam; yang dipatok di sini adalah
    # jamnya terisi, bukan jumlah baris.
    check s.checks.observedHours == "1.02"
    check s.checks.windowHours == "1.00"

  test "bentuk JSON: uang token angka apa adanya, field lengkap":
    let c = buatKlien("PT Alpha")
    let inv = buatInvoice(c, "INV-2026-0001", "sent", "2026-01-01",
      items = @[("1", "500.00", "500.00")])
    buatPembayaran(inv, "1600500.00")

    let node = summaryNode(loadSummary(db))
    check node["clients"].getInt == 1
    check node["invoicesSent"].getInt == 1
    check node["activeProjects"].kind == JArray
    check node["openInvoices"].len == 1
    check node["openInvoices"][0]["number"].getStr == "INV-2026-0001"

    # Serialisasi: tanpa kutip (angka), dan skala 2 dipertahankan.
    let teks = $node
    check "\"incomeIdr\":1600500.00" in teks
    check "\"total\":500.00" in teks
    check "\"subtotal\":500.00" in teks
    check "\"totalWithTax\":500.00" in teks
    check "\"paid\":1600500.00" in teks
    check "\"remaining\":0.00" in teks
    check "\"incomeIdr\":\"1600500.00\"" notin teks
    check "\"total\":\"500.00\"" notin teks
    check "\"remaining\":\"0.00\"" notin teks

    # Blok baru di root. Invoice di atas dibayar penuh, jadi `outstanding`
    # kosong: lunas bukan utang.
    check node["outstanding"].kind == JArray
    check node["outstanding"].len == 0
    check node["checks"].kind == JObject
    let jumlahMonitor =
      db.queryOne("SELECT count(*) AS n FROM monitor WHERE active").get.intv("n")
    check node["checks"]["monitors"].getInt == jumlahMonitor
    check node["checks"]["up"].getInt == 0
    check node["checks"]["inactive"].getInt == 0
    check node["checks"]["lastRunAt"].kind == JNull
    check node["checks"]["observedHours"].getFloat == 0.0
    check node["checks"]["windowHours"].getFloat == 0.0
    # Skala dua desimal dipertahankan walau nol: token `0.00`, bukan `0`.
    check "\"observedHours\":0.00" in teks
    check "\"windowHours\":0.00" in teks
