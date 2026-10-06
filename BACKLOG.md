# BACKLOG fond

## Refactor arsitektur (2026-10-05) — SELESAI (lokal, belum push)

Tujuan: pola konsisten & reliable sebelum fitur bertambah. Pola didokumentasikan
di `AGENTS.md`.

- [x] **P0** — `AGENTS.md` (pola pengembangan: layering, error, db, fe, workflow).
- [x] **R1** — Backend: `Service` layer + `@Transactional` + `ApiException` +
  `ApiExceptionMapper`. Pilot: Client.
- [x] **R2** — Terapkan pola ke Project & TimeEntry (resource jadi tipis).
- [x] **R3** — Frontend: komponen generik (`PageHeader`, `DataTable`, `FormField`,
  `ErrorBanner`, `ConfirmDialog`) + alias `$components`.
- [x] **R4** — Frontend: module per-resource (`lib/clients|projects|timeEntries.ts`)
  + refactor 3 halaman pakai komponen; `confirm()` -> `ConfirmDialog`.
- [x] **R5** — Keputusan jOOQ: dipakai sebagai runner SQL (bukan type-safety);
  codegen ditunda.

**Verifikasi:** backend `gradle test` + frontend `svelte-check`/`build` lolos di server.
**Belum di-push** (menunggu perintah user). Produksi masih versi sebelum refactor;
perilaku eksternal tidak berubah.

## Fitur

- [x] Auth (login/logout/me/bootstrap)
- [x] Klien (API + `/freelance`)
- [x] Project (API + `/project`)
- [x] Waktu (API + `/waktu`)
- [x] Invoice (API + `/invoice`) + PDF + generate dari waktu
- [x] Pembayaran (sinkron status) + Pengeluaran + Keuangan (`/keuangan`)
- [x] Server dashboard (`/server`): health via URL publik, metrik host (/proc
  read-only), log deploy (mount log per-project read-only). Tanpa podman socket.
- [ ] Blog/CMS

## Keputusan server dashboard

- Health dicek via **URL publik** (cara Uptime Kuma), bukan loopback host
  (`fond-api` terisolasi; service host listen di 127.0.0.1).
- Metrik dari `/proc` (bind-mount **read-only**), log dari direktori logs
  per-project (mount sempit, read-only).
- **Tanpa podman socket** (setara root) dan **tanpa systemctl** (terisolasi).

## Item lanjutan (dari audit)

- [ ] **A1** — jOOQ codegen (ditunda; lihat AGENTS.md — butuh pendekatan teruji).
- [ ] **A2** — Rotasi/pembersihan otomatis sesi kedaluwarsa (`deleteExpiredSessions` ada, belum dijadwalkan).
- [ ] **A3** — `apps/web/package-lock.json` belum ada (pakai `npm install`).
- [ ] **A9** — Ganti `npm install` -> `npm ci` setelah lockfile ada.
- [ ] **A11** — Verifikasi nama archive CDS (`app-cds.jsa`).
- [ ] **A12** — Pertimbangkan composable `createCrudStore` bila pola CRUD terbukti
  berulang ≥3 modul (lihat AGENTS.md §6).

## Monitoring (ganti Uptime Kuma) — 2026-10-06

- [x] **M1** scheduler + riwayat (fond cek sendiri; tabel monitor/check_result/
  incident/push_heartbeat; retensi 14 hari).
- [x] **M2** notifikasi Telegram (Notifier; no-op bila env kosong).
- [x] **M3** push monitor (heartbeat skrip server paralel dgn Kuma).
- [x] **M4** UI monitoring di halaman Server (status/uptime/insiden).
- [ ] **M5** sunset Kuma — menunggu Telegram aktif + watchdog luar box.
  Lihat `docs/MIGRASI_KUMA.md`.
