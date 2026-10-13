# BACKLOG fond

Hanya **item terbuka**. Pekerjaan selesai tidak dicatat di sini (lihat riwayat git).

## Menu utama

- [ ] **Blog/CMS** — kelola artikel untuk `qouver.com`. Backend blog ke git
  (markdown + commit ke repo `qouver_web`) belum ada; `/cms` masih placeholder.

## Teknis

- [ ] **A12 — Composable `createCrudStore`.** Pertimbangkan hanya bila pola CRUD
  terbukti berulang ≥3 modul (lihat `AGENTS.md` §3).
- [ ] **Purge `user_session` kedaluwarsa.** Versi Java dulu melakukannya tiap hari
  03:15; versi Nim belum. Baris kedaluwarsa tidak dipakai saat lookup, jadi ini
  soal kebersihan tabel, bukan bug. Kandidat: satu loop harian di
  `apps/api/src/monitor/scheduler.nim` (atau modul auth) + satu query hapus.

## Monitoring — catatan

- **Retensi otomatis `check_result`**: `monitor/scheduler.nim` (`purge`) jalan tiap
  hari 03:30 (waktu lokal, dihitung dari jam proses), jendela **14 hari**, ter-index
  (`idx_check_result_monitor_time (monitor_id, checked_at DESC)`). Log selalu
  ditulis (termasuk saat 0 baris) supaya "log kosong" tidak ambigu.
- **Retensi `user_session`** belum diport — lihat item di bagian Teknis.
- **`incident` tanpa retensi** (hanya tumbuh saat ada insiden).
- Scheduler cek mandiri (fond), notifikasi Telegram aktif, watchdog internal
  (`selfCheck` untuk scheduler macet) dan watchdog luar (`FOND_WATCHDOG_URL`,
  no-op bila kosong). Uptime Kuma sudah dihapus total (2026-10-06).
- Keputusan pemilik: **watchdog luar box diabaikan** — risiko "seluruh box mati
  tanpa alarm" diterima sadar. Kodenya tetap ada untuk diaktifkan kapan saja.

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
- **Build**: image Docker dipin versi (`nim:2.2.12`, `debian:bookworm-slim`).
- **Format**: web pakai Prettier **ratchet** (`origin/main`) supaya tidak reformat
  massal; sisi Nim tidak punya formatter otomatis (ikuti gaya sekitarnya).
- **Verifikasi**: compile jalan lokal (Nim 2.2 + libpq); `nimble test` butuh
  PostgreSQL lokal (DB per modul), dan kontrak HTTP diverifikasi harness golden.
- **Peta alur = satu scene WebGL** (`ServerScene`) di halaman Server, bukan SVG.
  Pengecualian tunggal, tercatat di `DESIGN.md` v3 (§5): `canvas` aria-hidden,
  data yang sama ada sebagai teks di DOM, hormati `prefers-reduced-motion`.
