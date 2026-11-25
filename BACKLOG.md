# BACKLOG fond

Hanya **item terbuka**. Pekerjaan selesai tidak dicatat di sini (lihat riwayat git).

## Menu utama

- [ ] **Blog/CMS** — kelola artikel untuk `qouver.com`. Backend blog ke git
  (markdown + commit ke repo `qouver_web`) belum ada; `/cms` masih placeholder.

## Teknis

- [ ] **Ukuran halaman — pecah saat sentuh berikutnya.** Halaman terbesar
  `server` (1502 baris), `invoice` (1377), `work` (782); kerangka
  `routes/+layout.svelte` 559 dan `components/ServerScene.svelte` 614. Aturan:
  **pecah per halaman saat feature pass berikutnya menyentuhnya**, bukan rewrite
  khusus demi baris. Detail alasan di "Keputusan sadar (audit 2026-11-25)".

## Monitoring — catatan

- **Retensi otomatis `check_result`**: `monitor/scheduler.nim` (`purge`) jalan tiap
  hari 03:30 **waktu container** (UTC di produksi = 10:30 WIB — host WIB, container
  tanpa TZ, sama seperti versi Java dulu), jendela **14 hari**, ter-index
  (`idx_check_result_monitor_time (monitor_id, checked_at DESC)`). Log selalu
  ditulis (termasuk saat 0 baris) supaya "log kosong" tidak ambigu.
- **Retensi `user_session`**: loop harian 03:15 waktu container (UTC → 10:15 WIB)
  di `monitor/scheduler.nim` (`purgeSesi`) hapus baris `expires_at < now()`. Log
  selalu ditulis (termasuk saat 0 baris) supaya "log kosong" tidak ambigu.
- **`incident` tanpa retensi** (hanya tumbuh saat ada insiden).
- Scheduler cek mandiri (fond), notifikasi Telegram aktif, watchdog internal
  (`selfCheck` untuk scheduler macet) dan watchdog luar (`FOND_WATCHDOG_URL`,
  no-op bila kosong). Uptime Kuma sudah dihapus total (2026-10-06).
- Keputusan pemilik: **watchdog luar box diabaikan** — risiko "seluruh box mati
  tanpa alarm" diterima sadar. Kodenya tetap ada untuk diaktifkan kapan saja.

## Keputusan sadar (audit 2026-11-25)

### Tidak ada `createCrudStore` — duplikasi CRUD lebih murah (F-10)

A12 ditutup: **tidak** dibuat. Bukti dari tiga halaman (baris per 2026-11-25):

| Halaman | Baris | Test | Panggilan API |
|---|---|---|---|
| `routes/work/+page.svelte` | 782 | `page.test.ts` 66 | 5 `clientApi`/`projectApi`, 2 muat paralel |
| `routes/invoice/+page.svelte` | 1377 | `page.test.ts` 167 | 8 `invoiceApi`, ledger + modal + pembayaran |
| `routes/server/+page.svelte` | 1502 | `page.test.ts` 158 | 3 sumber (`status`, `list`, `incidents`) |

Yang benar-benar berulang cuma kerangka ~6 baris (`cached = api.getCached()` →
`$state(cached ?? [])` → `loading` → `error` → `async function load`). Yang
berbeda adalah **semantik gagal**, dan justru itu yang diuji:

- `work`: `Promise.allSettled` per sumber; jumlah project tidak boleh tampil 0
  saat fetch gagal tanpa cache.
- `server`: tiap sumber punya pesan gagal sendiri (`statusFailed` /
  `monitorsFailed` / `incidentsFailed`) supaya satu 500 tidak mengosongkan dua
  bagian lain.
- `invoice`: hapus baris optimistis dengan rollback, status, dan pembayaran.

Store bersama harus mengekspos tiga model error yang berbeda plus optimistic
update opsional — lebih besar daripada 18 baris yang ia hemat, dan test yang ada
sudah mengunci perilaku tiap halaman dengan biaya rendah. `AGENTS.md` §3
mensyaratkan pola terbukti di ≥3 modul **dengan bentuk yang sama**; di sini
bentuknya tidak sama.

### Ukuran halaman (F-09)

`server` 1502, `invoice` 1377, `work` 782, `+layout` 559, `ServerScene` 614
baris — semuanya masih bisa dibaca, tapi sudah melewati titik nyaman. Aturan:
pecah **per halaman** ketika halaman itu disentuh untuk fitur berikutnya
(ekstrak bagian yang berubah ke komponen), tanpa rewrite khusus demi angka.
Rewrite terpisah pada halaman yang sedang stabil hanya memindahkan risiko.

### Cookie `Version=1` dipertahankan (F-16)

Atribut RFC 2109 itu diabaikan RFC 6265 dan tidak mengubah perilaku browser,
tetapi ia ada di 54 berkas golden. Menghapusnya berarti mengubah kontrak demi
nol keamanan; dicatat sebagai risiko diterima, bukan utang.

### Tidak ada rate limit umum untuk endpoint terautentikasi (F-17)

Hanya login (20/menit/IP) dan ops ingest yang dibatasi. Endpoint sesi
single-owner, dan pembatas per-sesi akan menambah state bersama yang harus
akurat di bawah SSE + PDF. Bila PDF menjadi beban, batasi **hanya**
`POST /api/invoices/{id}/pdf`; jangan bangun limiter umum sebelum ada angkanya.

### Komentar kode baru berbahasa Inggris (F-18)

Komentar lama berbahasa Indonesia dan repo konsisten; **jangan** ditulis ulang
massal. Komentar baru di `apps/api` dan `apps/web` memakai bahasa Inggris,
dokumen internal tetap Indonesia (sesuai standar workspace).

### Backup offsite — concern ditutup pemilik (F-01)

2026-11-26: pemilik memutuskan concern backup offsite **di-drop**, bukan
ditunda. Tidak ada salinan terenkripsi ke object storage dan tidak ada restore
drill terjadwal; dump di `/srv/qouver/backups/` tetap ada dengan retensi 10 dan
tetap divalidasi sebelum deploy. Risiko "disk qouver1 mati = data + backup hilang"
diterima sadar. Jangan buka lagi tanpa keputusan baru dari pemilik.

### Guard SSRF: tanpa DNS, RFC1918 tetap boleh, cek di `putaran` (F-11)

Target monitor dinilai dari **apa yang tertulis di URL** (tidak ada resolusi
DNS, jadi rebinding tidak tertutup) dan hanya kelas loopback/any/link-local/
metadata yang ditolak. RFC1918 sengaja lolos karena monitor internal
`qouver-postgres:5432` memang dipakai. Pemeriksaan runtime ada di `putaran`
sebelum dial (bukan di dalam `probeHttp`/`probeTcp`, supaya t24 tetap bisa
memakai stub loopback); `create` juga menolak di batas tulis. Monitor lama yang
sudah tersimpan tetap tidak pernah didial dan dicatat `up=false` "target not
allowed".

### 2FA: secret di env, bukan kolom DB (F-03)

TOTP memakai `FOND_TOTP_SECRET` (kosong = mati) supaya rotasi cukup ganti env +
restart, tanpa migrasi. Konsekuensi yang diterima: satu kode bisa dipakai ulang
di dalam jendela ±1 langkah (tidak ada tabel anti-replay) dan secret tersimpan
di berkas env mode 600, bukan di secret manager. Untuk satu pemilik dengan
rate limit login 20/menit/IP, itu memadai.

## Perkakas frontend (sejak 2026-11-25)

- **ESLint** flat config (`apps/web/eslint.config.js`): `js` recommended +
  typescript-eslint recommended + `svelte/flat-recommended`. Tanpa rule type-aware
  (svelte-check sudah membangun program sendiri). Ikut `./task check:web`.
- **Coverage** report-only: `npm run test:coverage` (`@vitest/coverage-v8`),
  ambang **tidak** ditegakkan. Angka awal 2026-11-25: statements 51.4%, branches
  41.3%, functions 49.0%, lines 53.8% (`src/**` non-test; `.svelte` tidak
  terinstrumentasi provider V8, jadi angka ini hanya TS/runes module).
- **Coverage backend** juga report-only: `./task coverage` menjalankan suite
  offline dengan `--coverage --lineDir:on` lalu `apps/api/tests/coverage.py`
  membaca `gcov` (tanpa `--lineDir:on`, gcov melaporkan berkas C di nimcache,
  bukan `.nim`). Angka awal 2026-11-25: **83.9% baris** dari 19 berkas `src/`
  yang tersentuh suite offline. Berkas yang hanya diuji suite DB (repository,
  service billing) tidak muncul sampai `--all` ikut diinstrumentasi.
- Tidak ada rule yang diturunkan ke `warn`: temuan awal 25, semuanya diperbaiki
  di sumber atau diakui lewat opsi yang memang konvensinya
  (`argsIgnorePattern: '^_'`, `no-empty` `allowEmptyCatch`, dua `eslint-disable`
  untuk href non-route: URL PDF API dan endpoint monitor eksternal).

## Keputusan sadar (audit 2026-10-12)

Hasil audit SME; jangan diulang tanpa alasan baru.

- **Single-owner.** Satu akun owner (dibuat lewat bootstrap); tak ada cek
  kepemilikan per-resource. Multi-user bukan prioritas.
- **Uang**: settlement **eksak** (tanpa toleransi pembulatan); sisa dibetulkan
  lewat PATCH status manual. `amount_idr` hanya untuk transaksi kas/`payment` —
  bukan kolom di `invoice`.
- **`overdue` diturunkan** di respons, bukan kolom.
- **`uptimePercent = -1.0`** saat belum ada data; UI menampilkan "Tanpa data".
- **Satu aturan locale**: ikut `i18n.intlLocale()`.
- **Metrik host**: host `/` di-mount **read-only** di `/host` (disk + `/proc`).
  Container `User=1001`, `DropCapability=ALL`, `NoNewPrivileges`.
- **Webhook** HMAC-SHA256 (`payload-hmac-sha256`); `gitleaks` di CI lewat **CLI**
  (bukan action) agar tanpa lisensi.
- **Build**: image dibangun CI, base image dipin **tag+digest**, trivy gate
  CRITICAL/HIGH + SBOM CycloneDX sebelum push, cosign menandatangani digest index
  yang benar-benar diterbitkan buildx. VPS hanya menarik dan memverifikasi.
  (Sebelum 2026-11-25: build di VPS, pin versi saja.)
- **Format**: web pakai Prettier **ratchet** (`origin/main`) supaya tidak reformat
  massal; sisi Nim tidak punya formatter otomatis (ikuti gaya sekitarnya).
- **Verifikasi**: compile jalan lokal (Nim 2.4 + libpq); `nimble test` butuh
  PostgreSQL lokal (DB per modul), dan kontrak HTTP diverifikasi harness golden.
- **Peta alur = satu scene WebGL** (`ServerScene`) di halaman Server, bukan SVG.
  Pengecualian tunggal, tercatat di `DESIGN.md` v3 (§5): `canvas` aria-hidden,
  data yang sama ada sebagai teks di DOM, hormati `prefers-reduced-motion`.
