# AGENTS.md — pola fond-api (Nim)

Kontrak pola untuk **`apps/api`** (API produksi, Nim). Backend versi Java sudah
dihapus saat cutover 2026-10-13; kontrak REST-nya tersimpan sebagai berkas golden.
Frontend (`apps/web`) diatur `AGENTS.md` di akar repo — jangan diganggu.

Yang mengikat kedua app selama masa cutover: **kontrak REST**. Bentuk badan,
status, content-type, nama field, dan format JSON harus sama. Kalau ragu, sumber
kebenaran bukan dokumen ini, melainkan `tests/golden/` (hasil capture dari Java).

Stack: **Nim 2.4** + stdlib (`asyncdispatch`, `asyncnet`) + `db_connector` (libpq)
+ `nimcrypto`. Tanpa framework web, tanpa ORM, tanpa dependency lain tanpa alasan.

---

## 1. Lapisan

Alur satu arah, satu tanggung jawab per lapis (sama seperti versi Java):

```
routes/*.nim  →  */service.nim  →  */repository.nim  →  DB
 (transport)      (bisnis)           (SQL)
```

- **routes**: parse input, panggil service, bentuk respons. Tidak ada SQL, tidak
  ada aturan bisnis.
- **service**: aturan domain; operasi tulis wajib `withTx db:` (transaksi
  pendek). Melempar `ApiException`, bukan membentuk respons.
- **repository**: hanya SQL. Mengembalikan record domain (`Option` bila bisa
  kosong). Tidak tahu HTTP.

SQL ditulis dengan tanda tanya (`?`) lewat `resultQuery`-nya `db.nim`
(`exec`/`queryOne`/`queryRows`) + `arg`/`argNull`. Ini pilihan sadar (lihat
catatan jOOQ tanpa codegen di versi Java): lebih mudah dibaca daripada builder.

## 2. Lapisan HTTP

Server ditulis sendiri di `src/http.nim` (bukan `std/asynchttpserver`): satu
penerima koneksi, satu **task per koneksi**, **satu permintaan per koneksi**
(`Connection: close`). API publik yang dipakai rute: `get/post/put/delete/patch`,
`Ctx` (`ctx.params`, `ctx.body`, `ctx.req`), `ctx.json`, `ctx.error`.

**Kontrak content-type (beku, dari 54 berkas golden):**

| Kasus | Content-Type | Perantara |
|---|---|---|
| Respons resource normal (200/201/409) | `application/json;charset=UTF-8` | `ctx.json` |
| Error resource 4xx (400/404/409/…) | `application/json` (polos) | `ctx.error` |
| 401 dari AuthFilter | `application/json` (polos) | filter |
| 401 `/api/auth/me` | tanpa content-type, tanpa badan | rute auth |
| 401 login (kredensial salah) | `application/json;charset=UTF-8` | rute auth |
| 204 (DELETE) | tanpa content-type | rute |
| SSE | `text/event-stream` | `server/stream` |

Parser permintaan: kepala dibaca mentah sampai `CRLFCRLF`, sisa byte jadi awal
badan. **POST tanpa `Content-Length` = badan kosong** (seperti Java). Badan
`Transfer-Encoding: chunked` **tidak didukung** → dijawab 411; celah yang
disengaja (tidak ada klien yang memakainya; dicatat di backlog).

SSE bukan respons biasa: handler tidak pernah selesai dan menulis langsung ke
`ctx.req.client`. Bingkai harus tetap `event: <nama>\ndata: <json satu baris>\n\n`
(dibaca `apps/web/src/lib/server.ts`). Langganan yang putus dibuang dengan
`client.send(flags = {})` — lihat jebakan #3 di bawah.

**Pelindung proses:** exception tak tertangkap di handler/filter akan mematikan
seluruh proses, bukan cuma satu permintaan. `handleRequest` membungkus semuanya
dengan try/except dan menjawab 500. Jangan melepas pembungkus itu.

## 3. Penanganan error

Satu jalur, konsisten:

- Service melempar `ApiException(status, message)`.
- Rute membungkusnya dengan `apiTry(ctx)` → `ctx.error(status, message)`.
- 400 relasi/input tidak sah · 404 baris tidak ada · 409 konflik (mis. bootstrap
  saat owner sudah ada).

Pengecualian: hasil autentikasi **bukan** exception. `AuthService` mengembalikan
`Option`; rute yang memetakan ke 401. Ini satu-satunya tempat status login
ditentukan sendiri.

## 4. Uang dan angka

- Uang **tidak pernah** `float`/`float64`. Lewat `src/money.nim` (aritmetika
  desimal), kolom `NUMERIC`.
- JSON uang ditulis sebagai **token angka mentah**:
  `parseJson(text, rawIntegers = true, rawFloats = true)`. Kalau tidak, nilai
  seperti `1500000.00` berubah bentuk.
- Harness golden menormalkan `id`/`createdAt`/`overdue`/`pushToken`, jadi format
  uang **tidak** diuji harness — diuji unit test (t14/t16/t17/t19).

## 5. Database dan migrasi

- SQL hanya di repository.
- Skema beku per perilisan: perubahan **hanya** lewat berkas migrasi baru
  `V<n>__<nama>.sql` di `apps/api/db/migration/` (satu-satunya sumber; app Java
  yang dulu memakainya sudah dihapus). **Jangan pernah menyunting migrasi lama.**
- App menjalankan migrasi yang belum tercatat saat start bila
  `FOND_MIGRATIONS_DIR` diisi; riwayatnya di tabel `flyway_schema_history` (nama
  warisan Flyway, dipertahankan agar riwayat lama tetap terbaca).
- Image Java masih disimpan di VPS sebagai jalan darurat (`fond-api-java:last`).
  Rollback ke image itu hanya aman **selama belum ada migrasi baru** — setelah ada
  migrasi baru, Java tidak tahu soal kolom/tabel itu.

## 6. Konfigurasi

- **Semua** environment variable dibaca di `src/config.nim`. Rute/service/worker
  menerima `Config`, tidak pernah memanggil `getEnv` sendiri. Menambah env baru =
  menambah field di sana.
- Profil prod gagal keras: `DB_PASSWORD` bernilai sentinel `__set_me__` → proses
  menolak jalan (parity Java yang juga fail-closed).
- `FOND_SCHEDULER_ENABLED` (fallback `QUARKUS_SCHEDULER_ENABLED`) mematikan
  scheduler monitor. Dipakai saat menjalankan harness golden (lihat §9).

## 7. Waktu

- Kolom `TIMESTAMPTZ`. Format JSON lewat `tsSql` + `formatTimestamp`
  (`src/timestamp.nim`): selalu UTC, pecahan detik dipangkas ke 0/3/6 digit ala
  `OffsetDateTime.toString()` Java — **satu bentuk untuk semua modul**.
- Selisih waktu (umur heartbeat, usia cek terakhir) dihitung di SQL
  (`now() - ...`), bukan di proses — supaya selisih jam proses vs jam DB tidak
  mengubah keputusan.

## 8. Jebakan Nim yang sudah kami tabrak (jangan diulang)

1. **`newAsyncSocket()` bawaannya `buffered = true`.** Pada soket buffered,
   respons mengendap di buffer ruang-pengguna dan **hilang saat `close()`**:
   klien menerima 0 byte tanpa error di server. Soket server dan semua soket
   klien di repo ini `buffered = false`. Efek samping: `recv(size)` pada soket
   buffered baru kembali setelah `size` byte penuh (bingkai SSE menggantung).
2. **`recvLine()` tidak membuang CRLF dengan andal.** Baris kosong pemisah kepala
   bisa kembali `"\r\n\n"`; loop header berbasis `recvLine` menunggu baris yang
   tidak pernah datang. Parser membaca byte sampai `CRLFCRLF`.
3. **`SocketFlag.SafeDisconn` (bawaan `send`) melaporkan EPIPE/ECONNRESET
   sebagai SUKSES.** Kalau kegagalan kirim justru sinyal yang dibutuhkan (buang
   klien SSE yang putus), pakai `send(flags = {})`.
4. **Exception tak tertangkap di handler mematikan proses.** Ditangani di
   `handleRequest`; jangan hapus try/except-nya.
5. **`withTimeout` mengembalikan bool, bukan nilai.** Setelah `await
   withTimeout(fut, ms)` bernilai true, nilainya diambil `fut.read()`.
6. **Global yang diakses proc `{.async, gcsafe.}` perlu klaim eksplisit**
   (`{.cast(gcsafe).}`). Dipakai di seam test notifier.
7. **`await` di dalam `withTx` merusak transaksi.** `withTx` tidak punya
   kepemilikan koneksi per-task: selama `db.tx != nil`, `acquireConn` menyerahkan
   koneksi transaksi itu ke pemanggil mana pun. Aman hanya karena **nol** `await`
   di dalam `withTx` (diperiksa: seluruh `*service*` dan scheduler) — event loop
   kooperatif tidak memberi kendali ke task lain selama tidak ada `await`. Satu
   `await` yang ditambahkan nanti = dua task menulis ke satu koneksi libpq. I/O
   asinkron dikerjakan DI LUAR `withTx`.

## 9. Test dan verifikasi

Setiap modul punya berkas sendiri di `tests/`, dengan **DB sendiri**, yang skemanya
direset lalu dibangun dari migrasi di `db/migration/`. Jumlah migrasi yang
diharapkan dihitung dari isi direktori itu (bukan angka tetap), jadi menambah
migrasi baru tidak memerahkan berkas test.

Helper bersama ada di `tests/helpers.nim` (`testCfg(dbName)`, `findMigrationsDir`,
`resetSchema`, `expectApi`, `ctOf`, `oneRequest`). Helper yang khusus berkas tetap
tinggal di berkasnya masing-masing.

| Berkas | DB | Port uji |
|---|---|---|
| `t02_router` | (tanpa DB) | 18768 |
| `t03_config`, `t03_health` | (tanpa DB) | — |
| `t04_db` | `fond_dev` | — |
| `t05_migrate` | `fond_mig` | — |
| `t09_auth` | `fond_auth` | — |
| `t12_clients` | `fond_clients` | — |
| `t13_projects` | `fond_projects` | — |
| `t16_invoices` | `fond_invoices` | — |
| `t17_payments` | `fond_payments` | — |
| `t18_pdf` | `fond_pdf` | — |
| `t19_summary` | `fond_summary` | — |
| `t20_server` | `fond_server20` | 8095 (stub), 18780 (IPv6) |
| `t21_stream` | `fond_server21` | 18769 |
| `t22_monitors` | `fond_monitor22` | 18771 |
| `t23_heartbeat` | `fond_monitor23` | 18772 |
| `t24_scheduler` | `fond_monitor24` | 18770 (stub), 18781, 18799 (port mati) |
| `t25_http_kontrak` | `fond_server25` | 18773 |
| `t26_ops_ingest` | `fond_ops26` | 18774 |
| `t28_ops_retention` | `fond_ops28` | — (pekerjaan DB saja) |
| `t32_collector` | `fond_collect32` | — (pekerjaan DB saja) |
| `t30_ops_writers` | `fond_ops30` | 18775 |

Cara jalan (cwd `apps/api`): `nim c -r --hints:off tests/tXX_nama.nim` per berkas.
`nimble test` **tidak** menjalankan semua berkas (berhenti di `t12`), jadi jangan
pakai itu untuk verifikasi menyeluruh. Butuh Postgres lokal — cara menyiapkan
dan daftar DB/port-nya ada di `README.md` + rencana lokal `NIM_PLAN.local.md` §9
di akar worktree (tidak di-commit).

**Harness golden** — lapis verifikasi kontrak, jalankan setiap kali inti HTTP
atau rute disentuh. Dari akar repo, satu perintah (tidak perlu menyiapkan DB atau env
manual; perintah ini yang me-reset DB harness dan menyalakan/mematikan binary sendiri):

```sh
./task diff --fresh
```

Perintah tadi memakai `FOND_HARNESS_DB_*` (bawaan cocok dengan `tests/helpers.nim`)
dan `FOND_HARNESS_PSQL` bila klien `psql` ada di container. Ia juga jalan di CI job
`contract`, jadi regresi kontrak memerahkan `Gate` sebelum bisa di-push.

Manual, kalau app-nya memang sudah jalan di DB baru + scheduler mati:

```sh
FOND_SCHEDULER_ENABLED=false PORT=8098 ./build/fond &
cd tests/harness && ./diff.sh http://127.0.0.1:8098
```

Target: `54 entri golden, 0 beda`. Harness mem-bootstrap dan seed sendiri, jadi
DB harus benar-benar kosong. Scheduler wajib mati: capture Java juga mematikannya,
dan riwayat cek akan mengubah respons `/api/monitors*` sehingga perbandingan jadi
tidak deterministik (bukan perbedaan kontrak).

## 10. Alur kerja

- Satu item satu commit kecil (micro commit); pesan commit menyebut bukti
  verifikasi yang benar-benar dijalankan.
- **Jangan push** tanpa persetujuan (push ke `main` memicu deploy di VPS).
  **Jangan sentuh** `apps/web`.
- Jalankan hanya test yang terdampak, tapi jaga suite tetap hijau.
- Jangan menambah dependency tanpa alasan yang jelas.
- Verifikasi harus nyata: kalau perubahan menyentuh endpoint, jalankan
  harness-nya; kalau menyentuh PDF, buka PDF-nya.

## 11. Peta modul

| Modul | Berkas Nim | Rute |
|---|---|---|
| Inti HTTP | `src/http.nim` | — |
| Auth | `src/auth/`, `src/routes/auth.nim` | `/api/auth/*` |
| Klien | `src/freelance/client*`, `src/routes/clients.nim` | `/api/clients*` |
| Project | `src/freelance/project*`, `src/routes/projects.nim` | `/api/projects*` |
| Invoice | `src/billing/invoice_*`, `pdf_writer.nim`, `invoice_pdf.nim`, `src/routes/invoices.nim` | `/api/invoices*` (+`/pdf`) |
| Pembayaran | `src/billing/payment_*`, `src/routes/payments.nim` | `/api/payments*` |
| Ringkasan | `src/summary/`, `src/routes/summary.nim` | `/api/summary` |
| Monitor | `src/monitor/` (repo, service, scheduler, notifier, httpx), `src/routes/monitors.nim`, `heartbeat.nim` | `/api/monitors*`, `/api/monitor-heartbeat/{token}` |
| Server | `src/server/` (status, stream, probe), `src/routes/server.nim` | `/api/server/status`, `/api/server/stream` |
| Kesehatan | `src/routes/health.nim` | `/q/health/live`, `/q/health/ready` |
