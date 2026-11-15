## Titik masuk fond-api (port Nim).
##
## Bentuknya sengaja mengikuti versi Java: satu proses, satu port, JSON REST.
## Port default sama (8099) supaya unit quadlet tetap cocok saat cutover nanti.
##
## Migrasi dijalankan saat start seperti `quarkus.flyway.migrate-at-start=true`,
## tetapi hanya bila `FOND_MIGRATIONS_DIR` diisi (direktori berisi `V*.sql`).
## Kalau kosong, migrasi dilewati dan itu dicatat di log — supaya menjalankan app
## tanpa direktori migrasi tetap mungkin, tanpa diam-diam melewati sesuatu.

import std/[asyncdispatch, os]

import auth/filter
import config
import db
import http
import log
import migrate
import monitor/scheduler
import ops/cli
import ops/collector
import ops/writer
import routes/[auth, clients, health, heartbeat, invoices, monitors, ops,
  payments, ping, projects, server, summary]
import server/stream

proc main() =
  # `ops-token` is an admin command on the same binary: it must exit without
  # binding a port (AC-1.10), so it is handled before anything starts.
  let params = commandLineParams()
  if params.len > 0 and params[0] == "ops-token":
    quit(runOpsTokenCommand(loadConfig(), params[1 .. ^1]))
  if params.len > 0 and params[0] == "ops-collect":
    quit(runCollectCommand(loadConfig(collectorMode = true)))

  let cfg = loadConfig()
  let conn = openDb(cfg)

  ping.registerRoutes()
  health.registerRoutes(conn)
  auth.registerRoutes(conn, cfg)
  clients.registerRoutes(conn)
  projects.registerRoutes(conn)
  invoices.registerRoutes(conn, cfg)
  payments.registerRoutes(conn)
  server.registerRoutes(conn, cfg)
  summary.registerRoutes(conn)
  monitors.registerRoutes(conn, cfg)
  heartbeat.registerRoutes(conn)
  ops.registerRoutes(conn, cfg)
  registerAuthFilter(conn)

  if cfg.migrationsDir.len > 0:
    let res = runMigrations(conn, cfg.migrationsDir)
    log.info("migrasi: " & $res.applied.len & " diterapkan, " &
      $res.skipped.len & " dilewati")
  else:
    log.info("migrasi dilewati (FOND_MIGRATIONS_DIR kosong)")

  # Slice 2: this process writes its own events (AC-2.1, 2.3, 2.8, 2.9). Started
  # before the monitor scheduler so the first probe transition can be published.
  startOpsWriter(conn, cfg.opsAppName)

  # Pengecek health berkala (parity @Scheduled Java); dimatikan oleh
  # FOND_SCHEDULER_ENABLED=false saat verifikasi golden.
  startMonitorScheduler(conn, cfg)

  # Publisher SSE: satu loop, dihitung sekali per interval (parity Java).
  startStreamer(cfg)

  log.info("fond-api (nim) profil=" & cfg.profile & " port=" & $cfg.port)
  waitFor start(cfg.port)

main()
