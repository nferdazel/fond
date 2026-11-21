# AGENTS.md — Pola Pengembangan fond

Dokumen ini **kontrak pola tingkat repo** untuk `fond`. Detail teknis backend
(routes → service → repository, kontrak HTTP, jebakan Nim, peta test) ada di
[`apps/api/AGENTS.md`](apps/api/AGENTS.md) — jangan diduplikasi di sini.

Stack: **Nim 2.4 + PostgreSQL (libpq) + migrasi SQL** · **Svelte 5 (runes) +
TypeScript**, static adapter.

> Catatan sejarah: backend sebelumnya Java 21 + Quarkus dan dihapus saat cutover
> 2026-10-13. Kontrak REST-nya tidak hilang — itu yang disimpan di
> `apps/api/tests/golden/` dan dijadikan patokan parity.

---

## 1. Backend (ringkas — detail di `apps/api/AGENTS.md`)

- Satu arah: **routes → service → repository → DB**. Tidak ada SQL di rute, tidak
  ada aturan bisnis di repository.
- Satu jalur error: service melempar `ApiException`, rute memetakannya lewat
  `apiTry` → `ctx.error` (`application/json` polos); respons normal ber-charset.
- **Uang tidak pernah `float`** — lewat `apps/api/src/money.nim`, kolom `NUMERIC`.
- Semua env dibaca di `apps/api/src/config.nim`; kode lain menerima `Config`.
- Skema beku per perilisan: perubahan hanya lewat file migrasi baru
  `apps/api/db/migration/V<n>__<nama>.sql`. **Jangan menyunting migrasi lama.**
- Verifikasi kontrak: `./task diff --fresh` (target `54 entri, 0 beda`; me-reset DB
  harness, menyalakan binary, lalu mematikannya lagi — juga jalan di CI job `contract`).

## 2. Frontend — struktur

```
apps/web/src/
├── lib/
│   ├── api.ts          Pembungkus fetch (credentials, ApiError)
│   ├── types.ts        Tipe API (mencerminkan bentuk JSON backend)
│   ├── <modul>.ts      Fungsi data per modul (listClients, createClient, ...)
│   └── auth.svelte.ts  Store auth (runes)
├── components/         Komponen UI generik (DataTable, FormField, ...)
└── routes/             Halaman (SvelteKit)
```

### Aturan
- **Semua akses API lewat `lib/<modul>.ts`** (fungsi typed), bukan `api('/...')`
  yang berserakan di halaman.
- **Tipe di `lib/types.ts`** mencerminkan bentuk API.
- **Jangan SSR**; aplikasi client-side (`ssr=false`).

### Komponen generik (kurangi duplikasi)
- `DataTable` — tabel data (kolom, baris, aksi).
- `FormField` — label + kontrol + pesan error.
- `ErrorBanner` — pesan error seragam.
- `PageHeader` — judul halaman + aksi.
- `ConfirmDialog` — pengganti `confirm()` bawaan browser.
- `Modal` — dialog generik.
- `Stat` — kartu label+nilai (KPI), opsi link/accent/danger + slot.
- `Sparkline` — grafik garis kecil (SVG).
- `Toast` — notifikasi sesaat.

## 3. Frontend — pola CRUD

Halaman CRUD mengikuti pola seragam:
1. Muat data (`onMount`).
2. Daftar via `DataTable` + tombol aksi (Ubah/Hapus).
3. Form tambah/ubah di samping (`FormField`).
4. Error via `ErrorBanner`; konfirmasi hapus via `ConfirmDialog`.
5. Setelah mutasi → muat ulang.

Bila pola ini berulang di banyak modul, pertimbangkan composable bersama
(mis. `createCrudStore`) — **tetapi hanya setelah polanya terbukti** (≥3 modul).

## 4. Desain & teks

Arah desain ada di `DESIGN.md`; tanpa itu, output dilabeli "draft without
direction". Kerja UI, tulisan, aksesibilitas, layout mobile, atau komentar kode:
muat skill `antislop` (inti) dulu, lalu skill spesifik. Untuk kerja UI serius,
pakai Delivery Gate — bukan untuk perubahan sepele.

## 5. Alur kerja

- **Kerjakan → audit → perbaiki → commit kecil.** Satu perubahan satu commit.
- **Satu pintu perintah (`./task`):**
  - `./task check` → periksa statis (Nim check backend + svelte-check & prettier frontend).
  - `./task test` → jalankan test frontend (vitest) + 7 offline test backend. Gunakan `--all` bila Postgres lokal aktif.
  - `./task build` → bangun binary backend (`apps/api/build/fond`) & static bundle frontend (`apps/web/build`).
  - `./task fmt` → rapikan format frontend (Prettier).
  - `./task ci` → sama dengan `gate-full`: satu implementasi gate untuk commit/push, termasuk
    suite DB, kontrak golden, dan e2e saat Postgres lokal terjangkau (kalau tidak, dilewati
    dengan satu baris yang menyebutnya).
  - `./task diff --fresh` → verifikasi kontrak golden (target `54 entri, 0 beda`). Perintah
    ini me-reset DB harness dan menyalakan binary sendiri, jadi tidak perlu menyiapkan DB
    atau env manual; CI menjalankannya di job `contract`.
- **Verifikasi nyata**, dengan perintah yang benar-benar dijalankan:
  - Backend: `./task test:api` (offline) atau `cd apps/api && nim c src/fond.nim` (butuh
    PostgreSQL lokal bila menjalankan test DB; daftar DB per modul ada di `apps/api/AGENTS.md` §9).
  - Kontrak: `./task diff --fresh` (target `54 entri, 0 beda`; reset DB dan binary
    ditangani perintahnya sendiri — lihat `apps/api/tests/harness/README.md`).
  - Frontend: `./task check:web` & `./task test:web` (atau `npm ci`, `npm run check`, `npm test`, `npm run build`,
    `npm run format:check`).
- **Jangan commit/push tanpa persetujuan.** Push ke `main` memicu deploy di VPS.
- Jalankan hanya test yang terdampak; jaga suite tetap hijau.

## 6. Yang dihindari

- Logika bisnis di rute atau halaman langsung.
- `double`/`float` untuk uang.
- Query/DB di luar repository.
- Error handling ad-hoc per rute.
- Duplikasi halaman CRUD (pakai komponen generik).
- Menambah dependency tanpa alasan jelas.
- Over-engineering (CQRS, DDD penuh, microservices) — skala ini tidak butuh.

## 7. Peta modul

| Modul | Backend (`apps/api/src/`) | Frontend |
|---|---|---|
| Auth | `auth/`, `routes/auth.nim` | `/login`, `lib/auth.svelte.ts` |
| Klien | `freelance/client*`, `routes/clients.nim` | `/work` |
| Project | `freelance/project*`, `routes/projects.nim` | `/work` |
| Invoice | `billing/invoice_*`, `pdf_writer.nim`, `invoice_pdf.nim`, `routes/invoices.nim` | `/invoice` |
| Pembayaran | `billing/payment_*`, `routes/payments.nim` | `/invoice` |
| Ringkasan | `summary/`, `routes/summary.nim` | `/` (Overview) |
| Monitor | `monitor/` (repo, service, scheduler, notifier, httpx) | `/server` |
| Server | `server/` (status, stream, probe), `routes/server.nim` | `/server` |
| Blog/CMS | belum | `/cms` (placeholder) |

> Route lama `/freelance`, `/project`, `/waktu` hanya **redirect** ke `/work`.
