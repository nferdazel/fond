# AGENTS.md — Pola Pengembangan fond

Dokumen ini adalah **kontrak pola** untuk `fond`. Semua kode baru WAJIB mengikuti
pola di sini. Tujuannya: konsisten, mudah diuji, reliable. Bukan over-engineering.

Stack: **Quarkus (Java 21) + jOOQ + PostgreSQL + Flyway** · **Svelte 5 (runes) + TypeScript**, static adapter.

---

## 1. Backend — layering

Alur data satu arah, tiap lapis punya satu tanggung jawab:

```
Resource  →  Service  →  Repository  →  DB
 (HTTP)      (bisnis)      (SQL)
```

### Resource (JAX-RS)
- **Hanya** transport: parse input, validasi *bentuk* (`@Valid`), panggil service,
  format respons.
- **TIDAK** berisi logika bisnis, query, atau transaksi.
- `@Path("/api/<plural>")`, JSON.
- Data masukan = `record` bertingkat di dalam resource (mis. `ClientInput`).

### Service
- Logika bisnis, aturan domain, orkestrasi.
- **WAJIB** `@Transactional` untuk operasi tulis.
- Melempar exception domain (`ApiException`) — bukan `Response`.
- 1 service per modul (mis. `ClientService`, `ProjectService`).

### Repository
- **Hanya** akses data (SQL via jOOQ). Tanpa aturan bisnis.
- Mengembalikan record domain (`Client`, `Project`, ...) atau `Optional`.
- Nama method deskriptif: `findAll`, `findById`, `create`, `update`, `delete`.
- **Pola query (penting):** pakai `dsl.resultQuery("<sql bertanda-tanya>", arg...)`.
  Alasannya: jOOQ dipakai **tanpa codegen** (lihat catatan di bawah), sehingga
  builder API (DSL.field/table) rawan salah dan baru ketahuan saat compile/run.
  SQL bertanda-tanya lebih eksplisit dan dapat diprediksi.
- Kirim `java.sql.Date` / `java.sql.Timestamp` untuk kolom DATE/timestamptz.

> **Catatan jOOQ (keputusan 2026-10-05):** jOOQ dipakai sebagai *runner* SQL +
> integrasi datasource/transaksi Quarkus — **bukan** untuk type-safety (codegen
> tidak dipakai; percobaan awal gagal karena API plugin). Jangan berpura-pura
> mendapat type-safety jOOQ. Codegen ditunda sebagai item backlog; bila
> dikerjakan, harus dengan pendekatan yang teruji (mis. generate dari DB di CI),
> bukan coba-coba.

### Record domain
- `record` Java, immutable. Boleh menyertakan field hasil join untuk tampilan
  (mis. `Project.clientName`).
- **Uang selalu `BigDecimal`** (kolom `NUMERIC`), bukan `double`.

---

## 2. Backend — error handling

Satu jalur, konsisten:

- Lempar **`ApiException(status, message)`** dari service.
- **`ApiExceptionMapper`** (satu, global) mengubahnya menjadi JSON:
  `{"error": "<message>"}` dengan status yang tepat.
- Kasus umum:
  - `400` input/relasi tidak valid (mis. klien tak ditemukan)
  - `401` belum login (ditangani `AuthFilter`)
  - `404` resource tidak ada
  - `409` konflik (mis. FK masih dipakai, bootstrap ulang)
- Jangan menulis `Response.status(...)` untuk error di resource — cukup lempar.

**Pengecualian:** hasil autentikasi (kredensial salah, sesi tak ada) BUKAN exception
— itu hasil yang wajar. `AuthService` mengembalikan `Optional` dan `AuthResource`
memetakannya ke `401`. Ini satu-satunya modul yang boleh menentukan status login
sendiri.

---

## 3. Backend — keamanan

- **Semua `/api/*` butuh login**, kecuali daftar publik di `AuthFilter`
  (`api/auth/*`, `api/ping`).
- Cookie sesi: `HttpOnly`, `SameSite=Strict`, `Secure` di produksi.
- Password: bcrypt (`BcryptUtil`). Token sesi disimpan **ter-hash** (SHA-256).
- Validasi input di boundary (`@Valid`), bukan manual berulang.

---

## 4. Backend — database

- **Skema beku per perilisan**: perubahan HANYA lewat file migrasi baru
  `V<n>__<nama>.sql`. Jangan edit migrasi lama.
- Nama tabel/kolom `snake_case`; Java memetakannya eksplisit.
- Query lewat `Repository` (jOOQ `resultQuery`). Jangan tulis SQL di resource/service.
- **Tanggal/waktu**: `LocalDate` untuk tanggal, `OffsetDateTime` untuk timestamptz.
  Kirim `java.sql.Date`/`Timestamp` sebagai parameter bila driver meminta.

---

## 5. Frontend — struktur

```
apps/web/src/
├── lib/
│   ├── api.ts          Pembungkus fetch (credentials, ApiError)
│   ├── types.ts        Tipe API (mencerminkan record backend)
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

---

## 6. Frontend — pola CRUD

Halaman CRUD mengikuti pola seragam:
1. Muat data (`onMount`).
2. Daftar via `DataTable` + tombol aksi (Ubah/Hapus).
3. Form tambah/ubah di samping (`FormField`).
4. Error via `ErrorBanner`; konfirmasi hapus via `ConfirmDialog`.
5. Setelah mutasi → muat ulang.

Bila pola ini berulang di banyak modul, pertimbangkan composable bersama
(mis. `createCrudStore`) — **tetapi hanya setelah polanya terbukti** (≥3 modul).

---

## 7. Alur kerja (workflow)

- **Kerjakan -> audit -> perbaiki -> commit kecil.** Satu perubahan satu commit.
- **Verifikasi nyata.** Compile/format berjalan lokal dengan JDK 21 (mis. via
  sdkman: `export JAVA_HOME=$HOME/.sdkman/candidates/java/21.0.11-zulu`); suite
  `./gradlew test` tetap butuh PostgreSQL.
- Backend: `./gradlew compileJava compileTestJava`; format `./gradlew spotlessApply`
  (perbaiki) / `./gradlew spotlessCheck` (cek). `./gradlew test` butuh PostgreSQL;
  CI menyediakan `fond_test`.
- Frontend: `npm ci` (bukan `npm install`), lalu `npm run check` (svelte-check),
  `npm test` (vitest), `npm run build`, `npm run format:check` (Prettier ratchet).
- **Format (ratchet).** Java diformat **Spotless** (palantir-java-format), web
  **Prettier** (+ plugin Svelte). Keduanya hanya memeriksa file yang berubah vs
  `origin/main`. Jalankan `spotlessApply` / `npm run format` sebelum commit; CI
  memakai `spotlessCheck` / `format:check`. Build image Docker melewati Spotless
  (`-PskipSpotless`).
- **Jangan push tanpa persetujuan user.**
- Jalankan hanya test yang terdampak; jaga test tetap hijau.

---

## 8. Yang dihindari

- Logika bisnis di resource/halaman langsung.
- `double`/`float` untuk uang.
- Query/DB di luar repository.
- Error handling ad-hoc per resource.
- Duplikasi halaman CRUD (pakai komponen generik).
- Menambah dependency tanpa alasan jelas.
- Over-engineering (CQRS, DDD penuh, microservices) — skala ini tidak butuh.

---

## 9. Peta modul

| Modul | Backend | Frontend |
|---|---|---|
| Auth | `auth/` (AuthService, AuthFilter) | `/login`, `lib/auth.svelte.ts` |
| Klien | `freelance/Client*` | `/work` (klien & project) |
| Project | `freelance/Project*` | `/work` |
| Invoice | `billing/Invoice*`, `billing/InvoicePdf` | `/invoice` |
| Pembayaran | `billing/Payment*` | `/invoice` |
| Ringkasan | `dashboard/Summary*` | `/` (Overview) |
| Monitor | `monitor/` (scheduler, Notifier) | `/server` |
| Server | `server/` (metrics, SSE) | `/server` |
| Blog/CMS | belum | `/cms` (placeholder) |

> Route lama `/freelance`, `/project`, `/waktu` hanya **redirect** ke `/work`.
