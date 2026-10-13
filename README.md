# fond

**A private operations instrument for freelance work and a self-hosted server.**

`fond` is a small internal control panel for one person: clients, projects,
invoices, payments, and server monitoring, in a single place.

> **Private repository.** It holds business data and server operations. Do not make it public.

---

## What it does

| Area | What you get | State |
|---|---|---|
| **Clients** | Registry of clients (currency, tax id, contacts) | Done |
| **Projects** | Projects per client, pricing (`price` + `hours`; hourly rate derived), status | Done |
| **Invoices** | Create invoices linked to a project; multi-currency (IDR/USD, rate frozen at issue); **PDF export** (ID/EN); status flow | Done |
| **Payments** | Record payments; invoice status follows the total paid automatically | Done |
| **Server** | 3D operations map + live host metrics (load, memory, disk) over **SSE**; uptime monitors and incidents | Done |
| **Monitoring** | Uptime checks (HTTP/TCP/push), incidents, Telegram alerts (replaced Uptime Kuma) | Done |
| **Blog / CMS** | Manage articles for `qouver.com` | Planned |

It is a tool, not a showcase: dense, fast, usable on a phone.

---

## Why it looks the way it does

The interface is intentional, not generated. The direction lives in
[`DESIGN.md`](DESIGN.md): an **editorial-industrial instrument** built on
typography, a single terracotta accent, and data that moves only when it means
something. No gradient meshes, glass, or 3D decoration.

The engineering patterns live in [`AGENTS.md`](AGENTS.md): a layered backend
(Resource, Service, Repository with one error contract), a frontend of small
reusable components, and a strict "verify before done" workflow.

Architecture details (deploy paths, isolation, security) are in
[`ARCHITECTURE.md`](ARCHITECTURE.md) and [`SECURITY.md`](SECURITY.md).

---

## Stack

- **API:** Nim 2.2 — server HTTP async dari stdlib, PostgreSQL lewat libpq,
  SSE untuk endpoint real-time. Berlapis routes → service → repository, tanpa
  ORM. (Versi Java 21 + Quarkus masih ada di `apps/api-java/` sebagai jalur
  rollback; dihapus setelah app Nim terbukti di produksi.)
- **Web:** Svelte 5 (runes) + TypeScript, SvelteKit with `adapter-static`
  (no SSR, no Node runtime). Lightweight self-built i18n (English default,
  Indonesian available). Archivo typeface, self-hosted.
- **Database:** PostgreSQL (`qouver-postgres`), database `fond`.

No chart library, no UI framework: the interface is SVG and CSS, plus one
Three.js scene for the operations map, sized for a small VPS.

---

## Repository layout

```
apps/api/       API (Nim) + migrasi SQL (db/migration)
apps/api-java/  Backend versi Java (legacy; dihapus setelah cutover terbukti)
apps/web/       Svelte static frontend
deploy/     Deploy contract (quadlet unit, webhook, script, env example)
DESIGN.md   Design direction
AGENTS.md   Engineering patterns
```

---

## Local development

Requires Nim 2.2+, libpq, OpenSSL, and Node 22+.

```bash
# API (lihat apps/api/README.md untuk Postgres lokal & test)
cd apps/api && nim c src/fond.nim && ./build/fond

# Web
cd apps/web && npm install && npm run dev
```

The web dev server proxies `/api` to `http://127.0.0.1:8099`
(see `apps/web/vite.config.ts`).

---

## Build and deploy

- **CI** (`.github/workflows/ci.yml`): build + test tanpa DB (Nim), svelte-check,
  Prettier, vitest, gitleaks — pada setiap push dan pull request. Tidak
  membangun/mendeploy.
- **Deploy:** a GitHub webhook calls `deploy/deploy-vps.sh` on the VPS (the same
  pattern as the other Qouver projects). The API is built **on the VPS**
  (container image, dari `apps/api/`);
  the web is built on the VPS (`npm ci` + `npm run build`). **No container
  registry, no GitHub secrets.**
- **Manual deploy:** `deploy/deploy-vps.sh fond refs/heads/main`. The ref argument
  is required — without it the fail-closed guard skips the deploy.

The API image is multi-stage (`apps/api/Dockerfile`): stage build `nim:2.2.12`,
stage runtime Debian slim dengan libpq + libssl + CA store. Migrasi SQL dibakar
ke `/migrations` dan dijalankan saat start.

---

## Configuration

See `deploy/env/fond-api.env.example`. Real values live only on the server
(`/srv/qouver/apps/fond/env/fond-api.env`, mode 600). No secrets in the repo.

Issuer identity for invoice PDFs comes from environment variables
(`FOND_ISSUER_NAME`, `FOND_ISSUER_ADDRESS`, `FOND_ISSUER_EMAIL`). When unset, the
PDF shows an honest placeholder instead of inventing a name.

---

## Status

Actively built and used. Blog/CMS is planned, not started.

## License

Private. See [`LICENSE`](LICENSE).
