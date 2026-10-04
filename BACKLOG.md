# BACKLOG fond

> Dibuat 2026-10-02. Loop mandiri: kerjakan item → audit/review → fix → micro-commit → lanjut.
> **Tidak push** (repo GitHub belum ada). Tanda status: [ ] todo · [~] dikerjakan · [x] selesai.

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

- [ ] **A1** — jOOQ codegen belum disiapkan. Quarkus jOOQ butuh generated classes
  dari skema. Tambah plugin `jooq-codegen` (Gradle) atau tulis query via `DSL.using`
  manual. Blocking saat modul freelance mulai.
- [ ] **A2** — Auth belum diimplementasi (hanya `quarkus-security` dasar). Perlu
  skema user + hashing + session saat modul dikerjakan.
- [ ] **A3** — `web/package-lock.json` (lihat Open).
- [x] **A4** — Tambah test nyata. `PingResourceTest` + `application.properties` test
  (Dev Services untuk DB). ⚠️ Catatan: Dev Services butuh container runtime di CI
  (GitHub runner punya Docker → aman).
- [ ] **A5** — Caddy `fond.qouver.com` (blok server, belum ditambah).
- [ ] **A6** — Dependabot / Renovate config.

## Open (butuh repo GitHub / keputusan lain)
- Push ke GitHub + branch protection + Dependabot.
- Uji CI build native di Actions (belum ada repo).
- DNS/Caddy `fond.qouver.com` di server.
- DB `fond` di `qouver-postgres`.
- **`web/package-lock.json` belum ada** — `npm install` menggantung di mesin
  pengembangan (jaringan). Hasilkan dari CI atau mesin lain, lalu ganti
  `npm install` → `npm ci` di `ci.yml`. **(blocker untuk reproducibility web)**
- **Secrets GitHub** yang perlu diisi: `FOND_WEBHOOK_SIGNATURE` (untuk trigger deploy).
- **Env server** untuk webhook: `FOND_GIT_URL`, `FOND_API_IMAGE`.
