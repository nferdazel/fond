# fond

A private operations instrument for freelance work and a self-hosted server.

## What this is

`fond` is a small internal control panel for one person: clients, projects, invoices, payments, and
server monitoring, in a single place.

| Area | What you get | State |
|---|---|---|
| Clients | Registry of clients (currency, tax id, contacts) | Done |
| Projects | Projects per client, pricing (`price` + `hours`; hourly rate derived), status | Done |
| Invoices | Create invoices linked to a project; multi-currency (IDR/USD, rate frozen at issue); PDF export (ID/EN); status flow | Done |
| Payments | Record payments; invoice status follows the total paid automatically | Done |
| Server | 3D operations map + live host metrics (load, memory, disk) over SSE; uptime monitors and incidents | Done |
| Monitoring | Uptime checks (HTTP/TCP/push), incidents, Telegram alerts (replaced Uptime Kuma) | Done |
| Blog / CMS | Manage articles for `qouver.com` | Planned |

It is a tool, not a showcase: dense, fast, usable on a phone.

This repository is private and holds business data and server operations. It must not be made public.

## Status

Actively built and used. The blog/CMS area is planned and not started. It is deployed from `main`,
and each release carries a `VERSION` file, an annotated `vX.Y.Z` tag and a GitHub release.

## Architecture

The interface is intentional, not generated. The direction lives in [`DESIGN.md`](DESIGN.md): an
editorial-industrial instrument built on typography, a single terracotta accent, and data that moves
only when it means something. No gradient meshes, glass, or 3D decoration.

The engineering patterns live in [`AGENTS.md`](AGENTS.md): a layered backend (Resource, Service,
Repository with one error contract), a frontend of small reusable components, and a strict "verify
before done" workflow. Deploy paths, isolation and security are in [`ARCHITECTURE.md`](ARCHITECTURE.md)
and [`SECURITY.md`](SECURITY.md).

| Part | Stack |
|---|---|
| API | Nim 2.4: async HTTP from the standard library, PostgreSQL through libpq, SSE for real-time endpoints. Layered routes → service → repository, no ORM |
| Web | Svelte 5 (runes) + TypeScript, SvelteKit with `adapter-static` (no SSR, no Node runtime), self-built i18n (English default, Indonesian available), Archivo self-hosted |
| Database | PostgreSQL (`qouver-postgres`), database `fond` |

No chart library and no UI framework: the interface is SVG and CSS, plus one Three.js scene for the
operations map, sized for a small VPS.

## Repository layout

```
apps/api/       API (Nim) + SQL migrations (db/migration)
apps/web/       Svelte static frontend
ops/            deploy contract (quadlet unit, webhook, script, env example)
tests/          e2e harness
DESIGN.md       Design direction
AGENTS.md       Engineering patterns
ARCHITECTURE.md Deploy paths, isolation, security posture
```

## Local development

### Prerequisites

Nim 2.4+, libpq, OpenSSL, and Node 22+.

### Quickstart

```sh
# API (see apps/api/README.md for local Postgres and tests)
cd apps/api && nim c src/fond.nim && ./build/fond

# Web
cd apps/web && pnpm install && pnpm run dev
```

The web dev server proxies `/api` to `http://127.0.0.1:8099` (see `apps/web/vite.config.ts`).

The e2e harness resets `fond_e2e` before it runs. On a host without a local `psql`, that reset step
needs `FOND_E2E_PSQL` pointed at a working client, or the harness runs against whatever is already in
the database.

## Configuration

Every real value lives only on the server (`/srv/qouver/apps/fond/env/fond-api.env`, mode 600). The
shape is [`ops/env/fond-api.env.example`](ops/env/fond-api.env.example).

- `FOND_DATABASE_URL` is the database connection.
- `FOND_BIND` and `FOND_AUTH_COOKIE_SECURE` control the listener and the cookie flag.
- `FOND_ISSUER_NAME`, `FOND_ISSUER_ADDRESS`, `FOND_ISSUER_EMAIL` are the invoice PDF issuer identity.
  When unset, the PDF shows an honest placeholder instead of inventing a name.
- `FOND_MONITOR_*` and `FOND_COLLECTOR_*` tune the uptime monitor and the metrics collector.
- `FOND_MIGRATIONS_DIR` tells the binary where the baked-in migrations sit.

No secret is committed, and no `.env` file belongs in this repository.

## Quality gates

CI (`.github/workflows/ci.yml`) runs on every push and pull request: build plus test without a
database (Nim), `svelte-check`, Prettier, vitest, gitleaks, the shared golden CI/CD contract
check, and the HTTP contract gate (`./task diff --fresh`, 54 golden entries, against a real
Postgres service). It does not build or deploy.

Before calling a change done, the run is: `nim c -d:release --hints:off src/fond.nim` in `apps/api`
plus its test suite, `./task diff --fresh` when a route or HTTP core changed, and `pnpm run check`,
`pnpm run format:check` and `pnpm run test` in `apps/web`.

## Deployment

A GitHub webhook calls `ops/scripts/deploy-vps.sh` on the VPS, the same pattern as the other Qouver
projects. The API is built on the VPS (a container image from `apps/api/`), and the web is built there
too (`pnpm install --frozen-lockfile` plus `pnpm run build`). No container registry, no GitHub
secrets.

- Manual deploy: `ops/scripts/deploy-vps.sh fond refs/heads/main`. The ref argument is required:
  without it the fail-closed guard skips the deploy.
- The API image is multi-stage (`apps/api/Dockerfile`): a Debian slim build stage with the official
  Nim 2.4.0 tarball (sha256 verified), and a Debian slim runtime stage with libpq, libssl and the CA
  store. SQL migrations are baked into `/migrations` and run at start.

## Documentation

- [`ARCHITECTURE.md`](ARCHITECTURE.md): deploy paths, isolation, security posture.
- [`DESIGN.md`](DESIGN.md): the visual direction and the rules that follow from it.
- [`AGENTS.md`](AGENTS.md): the engineering patterns a change has to follow.
- [`BACKLOG.md`](BACKLOG.md): what is queued and what is deliberately not.
- [`CHANGELOG.md`](CHANGELOG.md): notable changes, newest first.
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md): the conduct expected in this repository.
- [`apps/api/README.md`](apps/api/README.md): the API's own notes, including local Postgres.

## Security

This is a private repository. A vulnerability here is reported to the maintainer directly, not through
a public channel: see [`SECURITY.md`](SECURITY.md) for what is in scope and what to send. Never commit
a credential, a connection string or a real customer record; the data in this repository is business
data, and a mistake here is not a typo.

## Contributing

Single maintainer. Send a patch or an issue to the maintainer; there is no fork workflow. A change
has to keep the gates above green and follow `AGENTS.md`, in particular the verify-before-done rule.

## License

Private. See [`LICENSE`](LICENSE).
