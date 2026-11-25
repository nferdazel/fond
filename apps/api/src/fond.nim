## Titik masuk fond-api (port Nim).
##
## Bentuknya sengaja mengikuti versi Java: satu proses, satu port, JSON REST.
## Port default sama (8099) supaya unit quadlet tetap cocok saat cutover nanti.
##
## Migrasi dijalankan saat start seperti `quarkus.flyway.migrate-at-start=true`,
## tetapi hanya bila `FOND_MIGRATIONS_DIR` diisi (direktori berisi `V*.sql`).
## Kalau kosong, migrasi dilewati dan itu dicatat di log — supaya menjalankan app
## tanpa direktori migrasi tetap mungkin, tanpa diam-diam melewati sesuatu.

import std/[asyncdispatch, os, posix]

import auth/filter
import auth/totp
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

# ── Graceful shutdown ──
# Di container proses ini adalah PID 1, dan kernel mengabaikan sinyal tanpa
# handler yang ditujukan ke PID 1 (signal(7), "The special case for init").
# Tanpa handler, SIGTERM dari `podman stop` tidak pernah menghentikan proses:
# app tetap melayani request sampai timeout 10 detik habis, lalu SIGKILL —
# container mati dengan 137 dan OnFailure memicu alarm deploy gagal.
#
# Handler hanya menyalakan flag (async-signal-safe); loop di `main` yang
# melakukan shutdown dan `quit(0)`. SIGKILL tetap tidak bisa ditangkap, jadi
# tanda OOM tidak tersamarkan.
var berhenti {.global, volatile.}: bool = false

proc mintaBerhenti(sig: cint) {.noconv.} =
  berhenti = true

proc main() {.async.} =
  # `ops-token` is an admin command on the same binary: it must exit without
  # binding a port (AC-1.10), so it is handled before anything starts.
  let params = commandLineParams()
  if params.len > 0 and params[0] == "totp-generate":
    # F-03: prints a fresh secret + otpauth URI and exits; no DB, no port.
    let secret = generateSecret()
    echo "secret: ", secret
    echo "add FOND_TOTP_SECRET=", secret, " to the API env file (mode 600)"
    echo otpauthUri(secret)
    quit(0)
  if params.len > 0 and params[0] == "ops-token":
    quit(runOpsTokenCommand(loadConfig(), params[1 .. ^1]))
  if params.len > 0 and params[0] == "ops-collect":
    quit(runCollectCommand(loadConfig(collectorMode = true)))

  let cfg = loadConfig()

  # Galih C3: satu baris jujur soal 2FA saat start, dan secret yang tidak sah
  # menghentikan start. Secret yang salah ketik akan membuat setiap kode
  # authenticator ditolak — lebih baik gagal di sini daripada pemilik terkunci
  # di halaman login tanpa tahu sebabnya. Nilai secret tidak pernah dicetak.
  if cfg.totpSecret.len > 0:
    if not validSecret(cfg.totpSecret):
      log.error("FOND_TOTP_SECRET tidak sah: harus base32 (A-Z, 2-7), tanpa padding")
      quit(2)
    log.info("totp=on")
  else:
    log.info("totp=off")

  # Dipasang SEBELUM koneksi DB: `pqsetdbLogin` sinkron dan dulu bisa menahan
  # proses tanpa batas, sedangkan SIGTERM ke PID 1 diabaikan kernel tanpa
  # handler — `podman stop` lalu berakhir SIGKILL (137) alih-alih shutdown bersih.
  discard signal(SIGTERM, mintaBerhenti)
  discard signal(SIGINT, mintaBerhenti)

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
    # F-04: the runtime role (`DB_USER`) is granted DML only. When a migration
    # role is configured, the schema change runs on its own short-lived
    # connection and that connection is closed before the server starts, so the
    # pool the routes borrow from never holds DDL. Without `FOND_MIGRATION_DB_USER`
    # the old behaviour stands: migrate on the runtime credentials.
    var migCfg = cfg
    if cfg.migrationDbUser.len > 0:
      migCfg.dbUser = cfg.migrationDbUser
      migCfg.dbPassword = cfg.migrationDbPassword
    let migDb = if cfg.migrationDbUser.len > 0: openDb(migCfg) else: conn
    try:
      let res = runMigrations(migDb, cfg.migrationsDir)
      log.info("migrasi (" & migCfg.dbUser & "): " & $res.applied.len & " diterapkan, " &
        $res.skipped.len & " dilewati")
    finally:
      # Closing the migration pool drops the only connection that can change the
      # schema. The runtime pool below is a separate, DML-only connection.
      if migDb != conn:
        migDb.close()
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
  let server = start(cfg.port)

  # Satu-satunya tempat event loop berjalan: selama menunggu sinyal, `sleepAsync`
  # menyerahkan kendali ke dispatcher sehingga penerima koneksi tetap melayani.
  while not berhenti and not server.finished:
    await sleepAsync(100)

  if server.finished:
    # Listener berhenti sendiri (mis. port sudah terpakai): teruskan error-nya
    # supaya systemd melihat start yang gagal, bukan shutdown yang bersih.
    await server
    quit(1)

  log.info("shutdown: sinyal berhenti diterima, keluar 0")
  # Keluar segera: exit menutup listener, koneksi DB dan semua loop (scheduler,
  # ops writer, SSE). Urutan berhenti bertahap tidak dibutuhkan karena tidak ada
  # yang harus di-flush — event ops yang belum terkirim maksimal berumur 50 ms.
  conn.close()
  quit(0)

waitFor main()
