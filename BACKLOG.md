# BACKLOG fond

> Dibuat 2026-10-02. Loop mandiri: kerjakan item → audit/review → fix → micro-commit → lanjut.
> **Tidak push** (repo GitHub belum ada). Tanda status: [ ] todo · [~] dikerjakan · [x] selesai.
>
> **Status 2026-10-02:** kerangka + fondasi auth selesai (B1–B12, A1–A2, A4,
> A6–A7). 14 commit lokal. **Tidak bisa diverifikasi di mesin ini:** build Java
> (JDK 21/Gradle tidak ada), `npm install` (menggantung). Verifikasi sebenarnya =
> CI saat repo dibuat.
>
> **Item tersisa (A3, A5, A8–A10, Open) semuanya butuh repo GitHub / CI / akses
> server.** Loop berhenti di sini karena tidak ada lagi yang bisa dikerjakan tanpa
> menebak. Lanjutkan setelah repo dibuat.

## Aturan loop
1. Ambil item teratas yang belum selesai.
2. Kerjakan.
3. Audit/review sendiri: baca ulang hasilnya, cek konsistensi & kesalahan.
4. Fix temuan (loop audit sampai bersih).
5. Micro-commit item itu.
6. Lanjut item berikutnya.

## Item

- [x] **B1** — Struktur repo + `git init`
- [x] **B2** — Backend skeleton: `build.gradle.kts`, `gradle.properties`, `application.properties`, `PingResource`, Flyway `V1__init.sql`
- [x] **B3** — Frontend skeleton: SvelteKit static (`package.json`, `svelte.config.js`, `vite.config.ts`, `tsconfig.json`, `app.html`, layout, halaman index)
- [x] **B4** — `.gitignore` menyeluruh (Java/Gradle, Node, editor, env)
- [x] **B5** — Kontrak deploy: `deploy/fond-api.container`, `deploy/webhook.json`, `deploy/deploy-vps.sh`, `deploy/env/fond-api.env.example`
- [x] **B6** — CI: `.github/workflows/ci.yml` (test saja).
- [x] **B7** — Dokumen repo: `README.md`, `ARCHITECTURE.md`, `SECURITY.md`, `CONTRIBUTING.md`
- [x] **B8** — Sanity/security: `.gitleaks.toml`, `.editorconfig`, `.dockerignore`
- [x] **B9** — Halaman frontend inti: layout nav + halaman (freelance, invoice, cms, server) sebagai placeholder
- [x] **B10** — `.gitattributes` (line ending, linguist)
- [x] **B11** — `api/Dockerfile` (JVM + AppCDS).

## Keputusan arsitektur (2026-10-02)

- **Build di VPS, JVM mode, TANPA registry/GHCR, TANPA secrets GitHub** (pola
  sama dengan cbs/sds/majadu). Menggantikan rancangan awal (CI native + GHCR).
- **Optimasi**: AppCDS + JVM tuning (`MaxRAMPercentage`, `UseSerialGC`,
  `TieredStopAtLevel`, `-Xshare:auto`). Native GraalVM ditunda (butuh RAM besar,
  tidak layak di VPS ini).
- **DB**: database baru `fond` (bukan schema di DB existing), mengikuti pola server.

## Open (butuh repo GitHub / CI / server)
- Push ke GitHub + branch protection.
- Uji build API di VPS (AppCDS + verifikasi nama archive `app-cds.jsa`).
- DNS/Caddy `fond.qouver.com` di server.
- Database `fond` + role di `qouver-postgres`.
- **`web/package-lock.json` belum ada** — `npm install` menggantung di mesin
  pengembangan (jaringan). Hasilkan dari CI/mesin lain, lalu ganti `npm install`
  → `npm ci` di `ci.yml` dan `deploy-vps.sh`.
- **Env server** untuk webhook: `FOND_GIT_URL`.
- **Nol secrets GitHub** (tidak ada `VPS_*` / `GHCR_*` — deploy lewat webhook).
- [x] **B12** — Audit akhir menyeluruh + fix

## Temuan audit & follow-up (loop berikutnya)

- [x] **A1** — jOOQ codegen disiapkan (plugin `nu.studer.jooq` + `DDLDatabase`
  membaca `V1__init.sql`; tanpa DB hidup). Output: `build/generated-sources/jooq`.
  ⚠️ **RISIKO:** `DDLDatabase` (jooq-meta-extensions) parsing SQL via H2 dan dikenal
  rewel pada beberapa dialek. **Belum diuji** (tidak bisa build di mesin ini).
  Jika gagal di CI, alternatif: (a) codegen dari DB hidup di CI (service postgres),
  atau (b) buang codegen, pakai `DSL.field(...)` manual. Keputusan ditunda sampai CI.
- [~] **A2** — Auth: **fondasi selesai, integrasi HTTP belum.**
  - Sudah: `V2__user_auth.sql` (app_user, user_session), `PasswordHasher` (bcrypt
    via `BcryptUtil` Quarkus — bukan library pihak ketiga), `SessionTokens`
    (generate + SHA-256), test unit.
  - ⚠️ Test `PasswordHasherTest`/`SessionTokensTest` tidak `@QuarkusTest`; jika
    `BcryptUtil` ternyata butuh runtime Quarkus, ubah ke `@QuarkusTest`.
  - Belum: `IdentityProvider`/filter Quarkus, endpoint login/logout, cookie,
    seed user owner, proteksi route `/api/*`.
  - Keputusan tertunda: session berbasis DB (dipilih) — perlu middleware
    Quarkus yang memvalidasi cookie → cari `user_session`. Dikerjakan saat modul
    pertama (freelance) yang butuh proteksi.
- [ ] **A3** — `web/package-lock.json` (lihat Open).
- [x] **A4** — Tambah test nyata. `PingResourceTest` + `application.properties` test
  (Dev Services untuk DB). ⚠️ Catatan: Dev Services butuh container runtime di CI
  (GitHub runner punya Docker → aman).
- [ ] **A5** — Caddy `fond.qouver.com` (blok server, belum ditambah; contoh ada
  di `deploy/Caddyfile.fond.example`).
- [x] **A6** — Dependabot config + PR template.
- [x] **A7** — ~~Pisahkan jalur deploy API vs WEB~~ → **DIBATALKAN.** Rancangan
  "API via CI+SSH" digantikan keputusan build-di-VPS (lihat §Keputusan arsitektur).
  Satu jalur: `deploy-vps.sh` build API + web di VPS.
- [ ] **A8** — Webhook GitHub untuk repo `fond` belum dikonfigurasi (butuh repo).
- [ ] **A9** — `deploy-vps.sh` bergantung pada `npm install` (lockfile belum ada).
  Setelah lockfile ada → ganti ke `npm ci`.
- [ ] **A10** — Pastikan `PingResourceTest` hijau (belum dijalankan; butuh CI).
- [ ] **A11** — Verifikasi nama archive CDS (`app-cds.jsa`) setelah build pertama;
  sesuaikan `-XX:SharedArchiveFile` bila berbeda.
