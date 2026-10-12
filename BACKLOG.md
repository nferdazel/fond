# BACKLOG fond

Hanya **item terbuka**. Pekerjaan selesai tidak dicatat di sini (lihat riwayat git).

## Menu utama

- [ ] **Blog/CMS** — kelola artikel untuk `qouver.com`. Backend blog ke git
  (markdown + commit ke repo `qouver_web`) belum ada; `/cms` masih placeholder.

## Teknis

- [ ] **A1 — jOOQ codegen** (ditunda). Keputusan saat ini: jOOQ sebagai *runner*
  SQL, tanpa type-safety; lihat `AGENTS.md` §1. Bila dikerjakan, pakai pendekatan
  teruji (mis. generate dari DB di CI), bukan coba-coba.
- [ ] **A2 — Rotasi sesi kedaluwarsa.** `deleteExpiredSessions` ada tapi belum
  dijadwalkan. Tambah `@Scheduled` harian.
- [ ] **A11 — AppCDS belum benar-benar terpakai.** Build mencatat
  `Unrecognized configuration key "quarkus.package.jar.appcds.use-container-support"`,
  dan saat runtime JVM memperingatkan archive dibuat oleh build HotSpot berbeda →
  archive ditolak lalu diabaikan (`-Xshare:auto`). Verifikasi isi image
  (`podman run --rm localhost/fond-api:local ls /deployments/`), betulkan kunci
  konfigurasinya, atau buang `-XX:SharedArchiveFile` + komentarnya bila tak dipakai.
- [ ] **A12 — Composable `createCrudStore`.** Pertimbangkan hanya bila pola CRUD
  terbukti berulang ≥3 modul (lihat `AGENTS.md` §6).
- [ ] **A13 — Test SSE broadcast.** `ServerStreamResource` (publisher tunggal)
  belum punya test otomatis; butuh harness `@QuarkusTest` + klien SSE.

## Monitoring — catatan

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
