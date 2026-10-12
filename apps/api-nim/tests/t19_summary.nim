## Test N19: ringkasan dashboard (`GET /api/summary`) terhadap Postgres lokal.
##
## Yang diuji di sini adalah angka yang dihitung repository/service dan BENTUK
## JSON-nya — khususnya uang sebagai token angka apa adanya (D-03): bukan string,
## bukan lewat float. Kontrak lengkap per endpoint sudah dipatok harness golden
## (`summary.200`, `summary_unauth.401`).
##
## Cara jalan (cwd `apps/api-nim`):
##   nim c -r --hints:off tests/t19_summary.nim
##
## DB dev (NIM_PLAN.local.md §9): host=/tmp port=15433 dbname=fond_summary
## user=fond_app password=fond_app. Skema direset lalu dibangun dari 11 migrasi
## ASLI repo Java, jadi SQL-nya diuji terhadap skema sebenarnya.

import std/[json, options, os, strutils, unittest]

import ../src/config
import ../src/db as dbmod
import ../src/migrate
import ../src/summary/[repository, service, wire]

proc testCfg(): Config =
  Config(profile: "dev", port: 0, dbHost: "/tmp", dbPort: 15433,
    dbName: "fond_summary", dbUser: "fond_app", dbPassword: "fond_app",
    cookieSecure: false)

proc findMigrationsDir(): string =
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    let cand = d / "apps" / "api" / "src" / "main" / "resources" / "db" / "migration"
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
    issuedAt: string, currency = "IDR",
    items: seq[tuple[qty, unit, amount: string]] = @[]): int64 =
  let id = int64(db.queryOne(
    "INSERT INTO invoice (client_id, number, status, currency, issued_at) " &
    "VALUES (?, ?, ?, ?, ?::date) RETURNING id",
    arg(int(clientId)), arg(nomor), arg(status), arg(currency),
    arg(issuedAt)).get.intv("id"))
  for it in items:
    discard db.exec(
      "INSERT INTO invoice_item (invoice_id, description, quantity, unit_price, amount) " &
      "VALUES (?, 'jasa', ?::numeric, ?::numeric, ?::numeric)",
      arg(int(id)), arg(it.qty), arg(it.unit), arg(it.amount))
  id

proc buatPembayaran(invoiceId: int64, amountIdr: string) =
  discard db.exec(
    "INSERT INTO payment (invoice_id, paid_at, amount, currency, amount_idr) " &
    "VALUES (?, CURRENT_DATE, ?::numeric, 'IDR', ?::numeric)",
    arg(int(invoiceId)), arg(amountIdr), arg(amountIdr))

suite "ringkasan (summary)":
  setup:
    resetSchema()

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

  test "invoice tanpa item dan tanpa pembayaran dihitung nol, bukan kosong":
    let c = buatKlien("PT Kosong")
    discard buatInvoice(c, "INV-2026-0009", "sent", "2026-01-01")

    let s = loadSummary(db)
    check s.incomeIdr == "0"
    check s.openInvoices.len == 1
    check s.openInvoices[0].total == "0"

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
    check "\"incomeIdr\":\"1600500.00\"" notin teks
    check "\"total\":\"500.00\"" notin teks
