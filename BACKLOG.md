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
- [ ] Invoice (API + `/invoice`)
- [ ] Blog/CMS
- [ ] Server dashboard

## Item lanjutan (dari audit)

- [ ] **A1** — jOOQ codegen (ditunda; lihat AGENTS.md — butuh pendekatan teruji).
- [ ] **A2** — Rotasi/pembersihan otomatis sesi kedaluwarsa (`deleteExpiredSessions` ada, belum dijadwalkan).
- [ ] **A3** — `web/package-lock.json` belum ada (pakai `npm install`).
- [ ] **A9** — Ganti `npm install` -> `npm ci` setelah lockfile ada.
- [ ] **A11** — Verifikasi nama archive CDS (`app-cds.jsa`).
- [ ] **A12** — Pertimbangkan composable `createCrudStore` bila pola CRUD terbukti
  berulang ≥3 modul (lihat AGENTS.md §6).
