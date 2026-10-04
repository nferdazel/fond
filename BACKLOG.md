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
- [x] **B6** — CI: `.github/workflows/ci.yml` (test + build; native di CI)
- [x] **B7** — Dokumen repo: `README.md`, `ARCHITECTURE.md`, `SECURITY.md`, `CONTRIBUTING.md`
- [x] **B8** — Sanity/security: `.gitleaks.toml`, `.editorconfig`, `.dockerignore`
- [x] **B9** — Halaman frontend inti: layout nav + halaman (freelance, invoice, cms, server) sebagai placeholder
- [x] **B10** — `.gitattributes` (line ending, linguist)
- [x] **B11** — `api/Dockerfile` (JVM mode, fallback bila native gagal di CI)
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
- [x] **A7** — Pisahkan jalur deploy API vs WEB:
  - **WEB** dibangun+deploy oleh `deploy-vps.sh` (webhook GitHub, saat push).
  - **API** dibangun di CI lalu di-roll oleh job `deploy-api` (SSH) SETELAH image
    ter-push — karena webhook terpicu sebelum image siap.
  - Sebelumnya rancangan men-deploy API dengan image lama / salah. **Fixed.**
- [ ] **A8** — Webhook GitHub untuk repo `fond` belum dikonfigurasi (butuh repo).
- [ ] **A9** — `deploy-vps.sh` bergantung pada `npm install` (lockfile belum ada).
  Setelah lockfile ada → ganti ke `npm ci`.
- [ ] **A10** — Pastikan `PingResourceTest` hijau (belum dijalankan; butuh CI).

## Open (butuh repo GitHub / keputusan lain)
- Push ke GitHub + branch protection + Dependabot.
- Uji CI build native di Actions (belum ada repo).
- DNS/Caddy `fond.qouver.com` di server.
- DB `fond` di `qouver-postgres`.
- **`web/package-lock.json` belum ada** — `npm install` menggantung di mesin
  pengembangan (jaringan). Hasilkan dari CI atau mesin lain, lalu ganti
  `npm install` → `npm ci` di `ci.yml`. **(blocker untuk reproducibility web)**
- **Secrets GitHub**: `VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY` (deploy API via SSH).
- **Env server** untuk webhook: `FOND_GIT_URL`.
