# Changelog

All notable changes to fond are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). This file is maintained by
hand: there is no tag and no generator, releases ship from `main`, and the commit is the version
(see the Status section of the README).

An entry is written in the same commit as the change it describes. History before 2026-11-18 is
not reconstructed here; the git history is the record for it.

## [Unreleased]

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
