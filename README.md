# fond

Panel internal untuk kerja freelance, invoice, blog, dan server.

> **Repo privat.** Berisi data bisnis & operasional server. Jangan dijadikan publik.

## Isi

| Bagian | Fungsi |
|---|---|
| **Freelance** | Klien, project, milestone, work log (time entry) |
| **Invoice** | Generator invoice dari work log, multi-currency (IDR/USD), PDF |
| **Blog (CMS)** | Kelola artikel untuk `qouver.com` (commit markdown ke repo situs) |
| **Server** | Status layanan, log deploy, kesehatan host |

## Stack

- **API**: Java 21 + Quarkus (JVM, AppCDS + JVM tuning), jOOQ + PostgreSQL + Flyway.
- **Web**: Svelte 5 + TypeScript, SvelteKit `adapter-static` (tanpa SSR).
- **DB**: PostgreSQL (`qouver-postgres`), database `fond`.

## Struktur

```
api/     Backend Quarkus (Java)
web/     Frontend Svelte static
deploy/  Kontrak deploy (unit, webhook, script, env contoh)
```

## Pengembangan lokal

Butuh JDK 21+ dan Node 20+.

```bash
# API (dev mode, auto-reload)
cd api && gradle quarkusDev

# Web
cd web && npm install && npm run dev
```

Web dev mem-proxy `/api` ke `http://127.0.0.1:8099` (lihat `web/vite.config.ts`).

## Build & deploy

- **CI** (`.github/workflows/ci.yml`): test + check, tiap push/PR. Hanya test.
- **Deploy**: GitHub webhook → `deploy/deploy-vps.sh` di VPS (pola sama dengan
  project Qouver lain). API di-build **di VPS** (JVM), web di-build di VPS.
  **Tanpa registry, tanpa secrets GitHub.**

Optimasi JVM (AppCDS + tuning) ada di `api/Dockerfile` dan `application.properties`.

## Konfigurasi

Lihat `deploy/env/fond-api.env.example`. Nilai asli hanya di server
(`/srv/qouver/apps/fond/env/fond-api.env`, mode 600). Tidak ada secret di repo.

## Lisensi

Privat. Lihat `LICENSE`.
