# BACKLOG fond

Hanya **item terbuka**. Pekerjaan selesai tidak dicatat di sini (lihat riwayat git).

## Menu utama

- [ ] **Blog/CMS** — kelola artikel untuk `qouver.com`. Backend blog ke git
  (markdown + commit ke repo `qouver_web`) belum ada; `/cms` masih placeholder.

## Teknis

- [ ] **A1 — jOOQ codegen** (ditunda). Keputusan saat ini: jOOQ sebagai *runner*
  SQL, tanpa type-safety; lihat `AGENTS.md` §1. Bila dikerjakan, pakai pendekatan
  teruji (mis. generate dari DB di CI), bukan coba-coba.
- [ ] **A12 — Composable `createCrudStore`.** Pertimbangkan hanya bila pola CRUD
  terbukti berulang ≥3 modul (lihat `AGENTS.md` §6).

## Monitoring — catatan

- **Retensi otomatis `check_result`**: `MonitorScheduler.purge()` jalan tiap hari
  03:30 (`cron = "0 30 3 * * ?"`), jendela **14 hari**, ter-index
  (`idx_check_result_monitor_time (monitor_id, checked_at DESC)`). Purge hanya
  menulis log kalau ada baris terhapus, jadi "log kosong" belum berarti gagal
  (data fond baru mulai 2026-10-06, belum ada yang >14 hari).
- **Retensi `user_session`**: `SessionScheduler.purge()` jalan tiap hari **03:15**
  (`cron = "0 15 3 * * ?"`), hapus baris `expires_at < now()`. Sama seperti purge
  `check_result`, log selalu ditulis (termasuk saat 0 baris) supaya "log kosong"
  tidak ambigu. (`AuthRepository.deleteExpiredSessions`, sengaja tidak menambah
  config baru.)
- **`incident` tanpa retensi** (hanya tumbuh saat ada insiden; 2 baris sekarang).
- Scheduler cek mandiri (fond), notifikasi Telegram aktif, watchdog internal
  (`MonitorScheduler.selfCheck`) dan watchdog luar (`Watchdog`, no-op bila
  `FOND_WATCHDOG_URL` kosong). Uptime Kuma sudah dihapus total (2026-10-06).
- Keputusan pemilik: **watchdog luar box diabaikan** — risiko "seluruh box mati
  tanpa alarm" diterima sadar. Kode `Watchdog` tetap ada untuk diaktifkan kapan saja.

## Keputusan sadar (audit 2026-10-12)

Hasil audit SME; jangan diulang tanpa alasan baru.

- **Single-owner.** Satu akun owner (bootstrap `createOwnerIfNone`); tak ada cek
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
- **Build**: Gradle wrapper dipin **8.10**; base image Docker dipin digest.
- **Format**: Spotless (`palantir-java-format`) + Prettier, keduanya **ratchet**
  (`origin/main`) supaya tidak reformat massal.
- **Verifikasi**: compile/format bisa lokal (JDK 21 via sdkman); `test` butuh
  PostgreSQL (CI menyediakan `fond_test`).
- **AppCDS tidak dipakai** (2026-10-12): archive selalu ditolak JVM di layout
  Docker ini (3 mode kegagalan terbukti; butuh `use-container` = podman dalam
  podman). Untungnya hanya ~0,3-0,4 detik startup. Lihat `apps/api/Dockerfile`.
- **Peta alur = satu scene WebGL** (`ServerScene`) di halaman Server, bukan SVG.
  Pengecualian tunggal, tercatat di `DESIGN.md` v3 (§5): `canvas` aria-hidden,
  data yang sama ada sebagai teks di DOM, hormati `prefers-reduced-motion`.
