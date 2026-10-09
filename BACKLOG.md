# BACKLOG fond

Hanya **item terbuka**. Pekerjaan selesai tidak dicatat di sini (lihat riwayat git).

## Menu utama

- [ ] **Blog/CMS** — kelola artikel untuk `qouver.com`. Backend blog ke git
  (markdown + commit ke repo `qouver_web`) belum ada; `/cms` masih placeholder.

## Teknis

- [ ] **A1 — jOOQ codegen** (ditunda). Keputusan saat ini: jOOQ sebagai *runner*
  SQL, tanpa type-safety; lihat `AGENTS.md` §1. Bila dikerjakan, pakai pendekatan
  teruji (generate dari DB di CI), bukan coba-coba.
- [ ] **A2 — Rotasi sesi kedaluwarsa.** `deleteExpiredSessions` ada tapi belum
  dijadwalkan. Tambah `@Scheduled` harian.
- [ ] **A3/A9 — Lockfile web.** `apps/web/package-lock.json` belum ada (deploy &
  CI pakai `npm install`). Bila lockfile ditambahkan, ganti ke `npm ci`.
- [ ] **A11 — Verifikasi nama archive CDS** (`app-cds.jsa`) di image hasil build.
- [ ] **A12 — Composable `createCrudStore`.** Pertimbangkan hanya bila pola CRUD
  terbukti berulang ≥3 modul (lihat `AGENTS.md` §6).

## Monitoring — catatan

- Scheduler cek mandiri (fond), notifikasi Telegram aktif, watchdog internal
  (`MonitorScheduler.selfCheck`) dan watchdog luar (`Watchdog`, no-op bila
  `FOND_WATCHDOG_URL` kosong). Uptime Kuma sudah dihapus total (2026-10-06).
- Keputusan pemilik: **watchdog luar box diabaikan** — risiko "seluruh box mati
  tanpa alarm" diterima sadar. Kode `Watchdog` tetap ada untuk diaktifkan kapan saja.
