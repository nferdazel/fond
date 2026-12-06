# Changelog

All notable changes to fond are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). This file is maintained by
hand. A release cuts the `Unreleased` section into a version heading, bumps `VERSION` and the web
manifest, and creates an annotated tag (see `./task release` and the Status section of the README).

An entry is written in the same commit as the change it describes. History before 2026-11-18 is
not reconstructed here; the git history is the record for it.

## [Unreleased]

## [0.6.0] - 2026-12-06

### Added

- `FOND_TRUSTED_PROXY_CIDRS`: comma separated CIDR list of peers that may set
  `CF-Connecting-IP` / `X-Forwarded-For`. The API runs in a container, so the
  peer is the pasta gateway (`10.89.0.0/24`), not loopback: without this value
  the Cloudflare header was ignored and the login throttle became one global
  bucket, so one attacker could lock the owner out for a minute.
- `checks.inactive` in `/api/summary`: the number of monitors the owner switched
  off, reported apart from the active count instead of being counted as down.
- `Cache-Control: no-store` on every API response that does not set its own, so
  a logged-out browser cannot re-show a cached panel.
- `X-Robots-Tag: noindex, nofollow` on every web response: the panel is private,
  and a crawler that finds the login page keeps the URL in an index.
- `ops/logrotate/fond.conf`: weekly rotation of `logs/deploy.log`, which the
  deploy script appends to and never truncates.

### Changed

- The text face (`Public Sans`) loads with `font-display: swap` and both faces
  are preloaded. `block` left every sentence invisible for about 1.7 s on a slow
  link.
- `Intl.NumberFormat` instances are cached per locale, currency and digits. The
  ledger built one per call, about 30 us each, for every row and balance line.
- The invoice ledger foot is a table of two labelled figures per currency,
  Outstanding and Paid, derived from payments. It used to print one unlabelled
  sum of every invoice total, including paid ones.
- `incomeIdr` skips payments attached to a void invoice: a cancelled invoice is
  not revenue. Cash payments with no invoice still count.

### Fixed

- Login throttle was global, not per client, because `isTrustedProxy` accepted
  loopback only while the container peer is the pasta gateway.
- The checks block counted inactive monitors in `monitors` and `up`, so a
  retired host lowered the coverage figure with no outage behind it.
- The checks query scanned every `check_result` row on each dashboard load
  (production: 111 ms, 6 MB external merge) on a single-threaded process. It is
  memoised for 60 seconds; retention bounds the table near 260k rows.
- Pay was offered on a `paid` invoice and prefilled the full total, so one click
  recorded a second full payment. It is hidden when nothing is owed, and the
  dialog prefills what is still owed, computed from payments.
- The payment amount input used `step="100"`, so the browser rejected 2220 and
  any USD amount with cents. It is `step="0.01"`.
- A payment to a void invoice was stored, changed no status and still raised the
  income figure. It now answers `409 invoice is already voided`.
- `project.status` accepted free text, so `completed` and `done` both existed and
  `activeProjects` counted finished work as active. Only `active`, `paused` and
  `done` are accepted now.
- `Modal` captured the first `onClose` in its focus trap, so Escape ran a stale
  handler after the parent re-rendered.
- Pre-deploy dumps landed as `0644` in a `0755` directory, readable by every user
  on the host: they hold client PII, invoices and payments. The script now sets
  `umask 077` and tightens an existing directory.
- The heartbeat token appeared in plaintext in the Caddy access log (578 lines),
  and a log reader could mark a monitor up or down. The path is now skipped by
  `log_skip`, and both leaked tokens were rotated.
- The `(app_fond)` CSP header still carried `script-src 'unsafe-inline'` while
  the page policy is hash-based from `<meta>`. The header now carries only the
  directives `<meta>` cannot.
- `fond_app` was the owner of the `fond` database and held `CREATE`, `TRUNCATE`,
  `REFERENCES` and `TRIGGER` on all 17 tables. `fond_migrator` now owns the
  database and runs migrations; the runtime role keeps DML only. A `CREATE
  TABLE` from the runtime role answers `permission denied`.
- Payment action markup nested `details` and `div` inside a `span`.

## [0.5.0] - 2026-11-26

### Added

- Optional TOTP second factor for login. `FOND_TOTP_SECRET` (empty = off) holds a
  base32 secret; `fond totp-generate` prints a fresh one plus its `otpauth://` URI.
  Six digits, 30 s step, ±1 window, checked after the password and before the
  session row; a missing code answers `401 totp required` only once the password
  is already correct.
- Monitor targets are refused at the write boundary and never dialed: loopback,
  `0.0.0.0/8`, `169.254/16` and the IPv6 special ranges (`::`, `::1`, `fe80::/10`,
  `fc00::/7`, IPv4-mapped), plus `localhost` and the cloud metadata names. RFC 1918
  stays allowed because the seeded `qouver-postgres:5432` monitor is deliberate.
- `FOND_MIGRATION_DB_USER` / `FOND_MIGRATION_DB_PASSWORD`: migrations can run on a
  separate owner connection, closed before the server accepts requests; the runtime
  pool stays on the DML role.
- CSP (hash mode, produced by the SvelteKit build) and `Strict-Transport-Security`
  at the proxy.
- CI: base images pinned tag+digest, Trivy gate (CRITICAL/HIGH) and a CycloneDX SBOM
  before push, cosign on the pushed digest, monthly report-only Nim pin check,
  Dependabot watching both Dockerfiles.
- ESLint (flat config) inside `./task check:web`; line coverage for the API and the
  web client, report only.

### Changed

- bcrypt cost 10 → 12 with silent rehash on the next successful login; old `$2a$10$`
  hashes keep verifying and never lock anyone out.
- Bootstrap passwords must be 12–200 characters and not one of six common strings.
  Login is not re-validated, so existing shorter passwords still work.

### Fixed

- Database suites and monitor goldens after the V16 seed (`t05`/`t22` still expected
  12 monitors, the seed has 13); `./task diff --fresh` is 54 entries, 0 differences.
- README, ARCHITECTURE and the ops docs describe the pull-on-VPS deploy that is
  actually running, not a build on the host.

## [0.4.0] - 2026-11-25

### Changed

- Web UI rebuilt to DESIGN.md v7 "quiet product": the frame, Overview, Work,
  Billing and Server are rebuilt to direction C. The frame gains a 236px sidebar
  and a 56px top bar, money figures are 40px tabular numbers that no longer grow
  at 1440, tables read as cards with 44px rows, and status becomes a neutral grey
  pill. Blue returns for exactly two things, the primary button and the selected
  nav item; red stays for late, destructive, degraded and stale.

- Newsreader is gone: its four `@font-face` blocks and both `woff2` files are
  deleted and the interface is system sans only. Every font token name stays, so
  `--font-serif` and `--font-serif-display` keep resolving to `--font-sans`.

## [0.3.0] - 2026-11-25

### Changed

- Web UI rebuilt to DESIGN.md v6 "Ink and whitespace" (PR #44): the shell, the
  Overview screen and Billing are rebuilt on a new token layer. The palette moves
  to warm paper (`#fbfbfa` canvas, `#ffffff` surface) with a single ink colour;
  there is no accent colour any more, because an accent used for both "primary"
  and "money" is how an outstanding invoice started reading like an alarm. Red is
  kept for one meaning only: late and destructive. Every control box, radius and
  decorative rule is gone. Control heights go from five to three
  (`--control-sm` 28px, `--control-md` 34px, `--control-touch` 44px).

- Typography: Newsreader (SIL OFL 1.1) is self-hosted in `apps/web/static/fonts/`
  as two subset woff2 files, 22.9 KB each, with `font-display: swap` and two
  metric-matched fallbacks (`size-adjust` 95.8% and 99.2%) so a blocked font
  moves nothing on the page. Measured with the woff2 files blocked: every box
  moves 0.00px and the document height is identical. The build contains zero
  references to Google Fonts. `apps/web/nginx.conf` serves `/fonts/` as
  immutable, and that is the one part that only starts existing on the deployed
  image.

- `/work` and `/server` keep their v5 composition. They lose their borders
  because `--line`, `--line-strong`, `--rule-ink` and `--rule-hair` are now
  `0 none`; no other change was made to either screen.

### Removed

- `apps/web/src/components/Stat.svelte`, dead after the Overview rebuild.

### Fixed

- Seven theme-blind colour literals inherited from the v5 cost sheet, one of them
  in `work/+page.svelte`, replaced with tokens. They only failed in dark mode.

- `tokens.test.ts` asserted invariants v6 abolishes: `--line-strong` as a hex and
  a 1px border on the shared button rule. Both assertions were rewritten to lock
  what still holds — decorative rules are `0 none`, the only control boundary is
  the input underline, and the button keeps its 34px height with no box.

## [0.2.7] - 2026-11-25

### Fixed

- E2E harness: the startup budget was 3 seconds, and the harness itself is what
  makes that too short — it drops `fond_e2e` first, so the binary applies all 15
  migrations before it listens. Measured on 2026-11-24: 1.3s against a migrated
  database, over 3.1s against an empty one. The harness then killed a server that
  was working correctly and reported "failed to start", which blocked the release
  gate for v0.2.7. The budget is 20s now, and the message states the real number.

### Changed

- API dependencies are pinned exactly: `db_connector == 0.1.0` and `nimcrypto ==
  0.7.3` instead of an unconstrained `requires`. An unconstrained requires accepts
  whatever the registry resolves to on the day the image is built, so an upstream
  release could change the image with no commit here. `./task gate` still warns
  "no commit pin in .nimble" because that contract rule reads `*.nimble` at the
  repository root, and this repo's manifest is `apps/api/fond.nimble`; the script is
  a byte-identical copy of the server repo's, so the rule is fixed there, not here.
  Both exact versions resolve to the commits the image was already built from,
  checked by resolving them into an empty nimble directory.

- CI: Dependabot pull requests no longer run the two image builds. They can push
  neither image, and they spent two cold docker builds proving what the `api` and
  `web` jobs already proved (contract rule W10).

## [0.2.6] - 2026-11-24

### Fixed

- Deploy: the cosign retry window was 15 seconds, and a signature that exists but
  has not propagated through the registry yet is not a bad image. On 2026-11-24 the
  `Image: api` job reported `Sign the digest: success`, the deploy failed five
  verifies inside 15s, and the same digest verified by hand a minute later. The
  window is 10 attempts of 6s now, still bounded and still fail-closed when it runs
  out: an unverified digest is never tagged. Measured twice on qouver1: the deploy
  that had failed this way went through on a rerun, and the next release deployed
  first try.

## [0.2.5] - 2026-11-24

### Fixed

- Pre-deploy backup retention ordered the files it kept by NAME, not by time. A
  dump is named `<rev>-<timestamp>Z.dump`, so `sort -r` sorted the revision hash
  first: a newer dump whose hash sorted low was deleted while an older one
  survived. Measured on 2026-11-24 — with three files, keeping two deleted the one
  written eight minutes earlier and kept one written eight hours earlier. Five
  valid pre-deploy dumps left the window that way in one session; all of them are
  replayable from the nightly dumps (`fond_2026-11-24_02:00` covers every one, and
  no migration has run since 2026-11-05). Retention now sorts by modification
  time, and never deletes the dump it has just verified.
- The pre-deploy gate refused a valid 3 MB dump of a 17-table database during the
  v0.2.4 deploy ("tidak memuat definisi tabel apa pun") while a second webhook
  arrived four seconds later, then passed five manual reruns minutes afterwards.
  The cause was never reproduced. The check now counts the archive's table entries
  instead of grepping for the word, retries an empty listing once, and prints what
  it saw when it refuses.

## [0.2.4] - 2026-11-24

### Fixed

- Release notes no longer carry the blank line that separates two `## ` sections
  as their first line, or the trailing separator as their last. Cosmetic alone,
  but it is the kind of leftover that makes a generated page look hand-broken.
  All five releases were rewritten with the corrected extractor.

## [0.2.3] - 2026-11-24

### Fixed

- Deploy retention: `:prev` no longer collapses onto `:local`. A second deploy of
  the same revision (a queued webhook) ran `podman tag X:local X:prev` while X was
  already current, so a rollback would have restored the running image and changed
  nothing. The tag now moves only when the image really differs, and the image the
  rotation untagged is removed instead of staying as `<none>`. Found on qouver1 on
  2026-11-24 with `:prev` equal to `:local` on both images and three dangling
  images; both repaired by hand, and the store now holds `:local` and `:prev` only.
- API test `t02_router` accepted only `IOError` for a missing domain, so a runner
  whose resolver hangs instead of answering NXDOMAIN failed it with `TimeoutError`
  after a second. That turned the v0.2.2 release commit red while the same job was
  green on the two pushes before it; the contract is that resolution fails and
  returns no address, not which of the two errors carries the failure.
- Release workflow: `gh release create` no longer creates a missing tag. It did
  exactly that for v0.1.0, because the tag was never pushed, so the release pointed
  at the head of `main` instead of the release commit and the step still reported
  success. The run now refuses a tag it cannot resolve in the clone and passes
  `--verify-tag`. The v0.1.0 tag was pushed to its real commit (`e5a9335`) and its
  release rebuilt from it.
- Release notes stop at the next `## ` heading. The first cut only ended on
  `## [`, so the v0.1.0 body carried on into "Areas in service before this file",
  an archive section rather than notes.
- The release hook no longer names the workspace-root `package.json`, which
  declares no version on purpose: every release printed "declares no version, not
  stamped" and read like a half-failed step.

## [0.2.2] - 2026-11-24

### Fixed

- Release: `apps/api/fond.nimble` is stamped with the release version. It was
  missing from the release hook and stayed at 0.1.0 through v0.2.0 and v0.2.1, so
  the API manifest named a release the repository had left behind twice over.
  `ops/scripts/version-check.sh` now compares every manifest against `VERSION`,
  and both `./task gate` and the CI preflight job fail on the disagreement instead
  of shipping it a third time.

### Changed

- Dependabot ignores TypeScript majors. `@sveltejs/kit` 3.4 declares peer
  `typescript@^6` and TypeScript 7 dropped the JavaScript compiler API
  `svelte-check` loads, so the bump in #43 could never pass. One block to delete
  when Kit accepts 7. (Shipped in `15ca2f6`, after the v0.2.1 tag.)
- README and CHANGELOG state the release process the repository actually has: a
  `VERSION` file, an annotated `vX.Y.Z` tag and a GitHub release. (Shipped in
  `5f6e807`, after the v0.2.1 tag.)

### Added

- `Release` workflow: pushing a `vX.Y.Z` tag publishes the GitHub release from
  this file, so the notes cannot be forgotten the way v0.1.0 and v0.2.0 were.

## [0.2.1] - 2026-11-24

### Fixed

- CI: the secret scan no longer dies with a 403 on every pull request.
  gitleaks-action v3 lists the pull request's commits before it scans, so the
  `security` job needs `pull-requests: read`; without it the run failed in seven
  seconds with "Resource not accessible by integration" and never scanned
  anything. The action's PR commenting is off, because the verdict is the scan
  and not the comment.
- CI: dependabot edits the workspace from the repository root. Pointed at
  `/apps/web` it could bump the manifest but not `pnpm-lock.yaml`, so every pull
  request it opened failed at `pnpm install --frozen-lockfile`.
- Web dependencies: `@sveltejs/kit` 3.4.0, `svelte` 5.59.1, `vitest` 5.1.1,
  `jsdom` 31.0.1, `prettier-plugin-svelte` 4.2.0 and `@testing-library/jest-dom`
  8.0.0, with the lockfile updated in the same commit.

## [0.2.0] - 2026-11-21

### Fixed

- API: a dead pooled connection is retried once instead of answering 500; a date
  Postgres cannot store and an amount no NUMERIC column can hold answer 400;
  a `Defect` answers 500 instead of taking the process down, and a client
  disconnect is no longer logged as a handler failure; `PORT`/`DB_PORT` outside
  1..65535 are refused at boot.
- Web: every API call has a 15s timeout and a dead boot says so; the metrics
  stream reconnects after a 502 or a 401 instead of staying closed; one failed
  server call no longer blanks the page; invoice fractions survive typing and
  each currency totals on its own line; timers and probes stop while the tab is
  hidden; a failed logout is swallowed.
- Ops: the deploy health gate reads `/q/health/ready`, so a container that
  cannot reach its database is not called healthy; a deploy whose image never
  arrives fails instead of recording a revision that was never installed; the
  pre-migration dump aborts the deploy when it cannot be validated; `fond-api`
  starts after its database.

### Changed

- Performance: bcrypt runs off the event loop (maximum ping during a login
  77.1 ms -> 11.8 ms).
- Accessibility: input and button boundaries meet WCAG 1.4.11, the machine state
  is announced instead of a ticking stale age, the skip link lands on a visible
  focus ring, and touch targets are no longer 28 px.
- Release: `./task release` stamps the manifest with a sed BSD/macOS honours.

### Added

- Tests: `withTx`'s no-`await` rule is enforced by `t01_source_rules`, the
  online test list is derived from `tests/`, the e2e runner stops the server it
  started, and a stuck SSE client is evicted without holding the others.
- CI: `contract` and `api-db` and `e2e` jobs now sit behind the `Gate` job;
  images are published and signed from `refs/heads/main` only.

## [0.1.0] - 2026-11-20

### Changed

- CI/CD v2.0: one local gate (`./task gate`, `./task gate-full`), one release mechanism
  (`./task release`, no push without `--push`), the golden contract job renamed to `preflight`
  and required by every expensive job. Plus, in the same range: the repository documentation
  moved to the shared standard (README reordered to the twelve sections, the link to a README that
  does not exist dropped, this file and `CODE_OF_CONDUCT.md` added).

## Areas in service before this file

These shipped before 2026-11-18 and the git history is their record:

- Clients, projects, invoices (multi-currency, PDF in ID and EN) and payments, with the invoice
  status following the amount paid.
- Server area: topology view of the host, live metrics over SSE, uptime monitors and incidents
  with Telegram alerts, plus `fond ops-collect` for journald counters.
- CI and deploy: images built on GitHub and pulled on the host after the gate, with the signed
  index verified by cosign; the audit hardening on the systemd unit restored after a deploy
  erased it.
- Web: the Shift Console pass, English only, one motion verb for press and hover, the ruled
  ledger layout, and empty states that carry their own weight.
