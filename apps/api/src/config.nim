## Konfigurasi aplikasi dari environment.
##
## Kontraknya beku di NIM_PLAN.local.md §8. Default sengaja sama dengan versi
## Java (yang dulu): port 8099 dan
## DB_* menunjuk 127.0.0.1:5432/fond/fond_app.

import std/[os, strutils]

type
  ConfigError* = object of CatchableError
    ## Wajib gagal keras (parity Java): proses harus berhenti, bukan jalan
    ## diam-diam memakai default yang diketahui publik.

  Config* = object
    profile*: string        ## FOND_PROFILE, fallback QUARKUS_PROFILE, default "prod"
    port*: int              ## PORT, default 8099
    dbHost*: string         ## DB_HOST, default 127.0.0.1
    dbPort*: int            ## DB_PORT, default 5432
    dbName*: string         ## DB_NAME, default fond
    dbUser*: string         ## DB_USER, default fond_app
    dbPassword*: string     ## DB_PASSWORD; sentinel "__set_me__" -> gagal bila prod
    cookieSecure*: bool     ## FOND_AUTH_COOKIE_SECURE, default (profile == "prod")
    migrationsDir*: string  ## FOND_MIGRATIONS_DIR; kosong -> migrasi dilewati
    migrationDbUser*: string
      ## FOND_MIGRATION_DB_USER; kosong -> migrasi memakai kredensial runtime
      ## (perilaku lama). Diisi -> langkah migrasi memakai koneksi sendiri
      ## dengan role pemilik, lalu menutupnya sebelum server menerima request.
    migrationDbPassword*: string ## FOND_MIGRATION_DB_PASSWORD; hanya dipakai bila user diisi
    serverServices*: string ## FOND_SERVER_SERVICES; daftar "Nama=url" dipisah koma
    procDir*: string        ## FOND_SERVER_PROC_DIR, default /host/proc
    hostRoot*: string       ## FOND_SERVER_HOST_ROOT, default /host
    monitorFailThreshold*: int
      ## FOND_MONITOR_FAIL_THRESHOLD, default 2 (parity fond.monitor.fail-threshold)
    streamSeconds*: int
      ## FOND_SERVER_STREAM_SECONDS, default 3 (parity fond.server.stream-seconds)
    issuerName*: string     ## FOND_ISSUER_NAME — identitas penerbit di PDF invoice
    issuerAddress*: string  ## FOND_ISSUER_ADDRESS — boleh beberapa baris (dipisah \n)
    issuerEmail*: string    ## FOND_ISSUER_EMAIL
    telegramBotToken*: string ## FOND_TELEGRAM_BOT_TOKEN; kosong -> notifikasi no-op
    telegramChatId*: string   ## FOND_TELEGRAM_CHAT_ID; kosong -> notifikasi no-op
    monitorStaleSeconds*: int
      ## FOND_MONITOR_STALE_SECONDS, default 300: ambang watchdog scheduler monitor
    monitorRetentionDays*: int
      ## FOND_MONITOR_RETENTION_DAYS, default 14: retensi riwayat check_result
    watchdogUrl*: string    ## FOND_WATCHDOG_URL; kosong -> watchdog no-op
    schedulerEnabled*: bool
      ## FOND_SCHEDULER_ENABLED (fallback QUARKUS_SCHEDULER_ENABLED), default
      ## true. Dimatikan saat capture/verifikasi golden supaya riwayat cek tidak
      ## mengubah respons `/api/monitors*` — sama seperti capture Java.
    opsRateLimitPerMin*: int
      ## FOND_OPS_RATE_LIMIT_PER_MIN, default 120: ingest calls per app per
      ## minute. Row math: 120 calls x 200 events = 24.000 rows/min ceiling,
      ## which is the budget the 600 default (120.000 rows/min) blew past.
      ## A value of 0 means "use the default" so older Config literals in tests
      ## do not block every request.
    opsMaxBodyBytes*: int
      ## FOND_OPS_MAX_BODY_BYTES, default 131072 (128 KB), hanya untuk
      ## `POST /api/ops/events`; batas global 8 MiB tetap berlaku.
    opsIpSalt*: string
      ## FOND_OPS_IP_SALT: garam hash IP di `attrs`. IP mentah tidak pernah
      ## disimpan, jadi garam ini yang membuat hash tidak bisa dibalik. Kosong
      ## atau di bawah 16 karakter -> ingest menjawab 503 `ingest_disabled` dan
      ## tidak menulis apa pun (fail-closed, bukan hash yang bisa ditebak).
    opsAppName*: string
      ## FOND_OPS_APP, default "fond": baris `ops_app` tempat proses ini menulis
      ## event-nya sendiri (access line, auth, probe). Nama yang sama dipakai
      ## hook deploy, jadi satu app tidak terpecah jadi dua baris.
    collectorCursor*: string
      ## FOND_COLLECTOR_CURSOR, default /var/lib/fond-collector/cursor. Kosong
      ## mematikan watchdog collector.miss (run lokal tetap sunyi).
    collectorUnits*: string
      ## FOND_COLLECTOR_UNITS, daftar "unit:app" dipisah koma. Kosong -> `fond
      ## ops-collect` keluar 0 dengan satu WARN dan tidak menulis apa pun.
    collectorFixture*: string
      ## FOND_COLLECTOR_FIXTURE: berkas JSONL sebagai pengganti journalctl.
      ## Hanya untuk test; produksi tidak mengisinya.
    collectorDryRun*: bool
      ## FOND_COLLECTOR_DRY_RUN: cetak event turunan tanpa menyentuh DB/kursor.
    collectorStaleSeconds*: int
      ## FOND_COLLECTOR_STALE_SECONDS, default 600: umur kursor yang dianggap
      ## "collector mati" oleh selfCheck.
    totpSecret*: string
      ## FOND_TOTP_SECRET: 2FA secret, empty = disabled.
    trustedProxyCidrs*: string
      ## FOND_TRUSTED_PROXY_CIDRS: daftar CIDR IPv4/IPv6 dipisah koma untuk peer
      ## yang boleh memberi header `CF-Connecting-IP` / `X-Forwarded-For`.
      ## Kosong = hanya loopback (perilaku lama). Produksi menjalankan API di
      ## container, jadi peer-nya gateway pasta `10.89.0.0/24`, bukan 127.0.0.1:
      ## tanpa nilai ini header Cloudflare diabaikan dan throttle login menjadi
      ## satu bucket global.

const
  passwordSentinel* = "__set_me__"
    ## Sama dengan `${DB_PASSWORD:__set_me__}` di application.properties.

proc envInt(name: string, default: int): int =
  let raw = getEnv(name, "")
  if raw.len == 0:
    return default
  try:
    parseInt(raw)
  except ValueError:
    raise newException(ConfigError,
      name & " harus berupa bilangan bulat, dapat: " & raw)

proc envBool(name: string, default: bool): bool =
  let raw = getEnv(name, "")
  if raw.len == 0:
    return default
  case raw.toLowerAscii
  of "1", "true", "yes", "on": true
  of "0", "false", "no", "off": false
  else:
    raise newException(ConfigError,
      name & " harus berupa boolean, dapat: " & raw)

proc loadConfig*(collectorMode = false): Config =
  ## `collectorMode` is set only by `fond ops-collect`: a dry run never opens a
  ## database, so the prod password guard must not block the one command whose
  ## whole point is to run without one. A real collector run still fails closed
  ## (the guard is skipped only when FOND_COLLECTOR_DRY_RUN is on).
  ## Baca env. Melempar `ConfigError` bila password produksi masih kosong /
  ## sentinel — inilah "gagal keras" yang meniru Flyway migrate-at-start.
  let profile =
    if getEnv("FOND_PROFILE", "").len > 0: getEnv("FOND_PROFILE")
    else: getEnv("QUARKUS_PROFILE", "prod")

  result.profile = profile
  result.port = envInt("PORT", 8099)
  if result.port < 1 or result.port > 65535:
    # `Port(x)` Nim memotong modulo 65536 (99999 -> 34463), jadi PORT yang salah
    # dulu mengikat port lain sambil log tetap menyebut nilai aslinya.
    raise newException(ConfigError,
      "PORT harus 1..65535, dapat: " & $result.port)
  result.dbHost = getEnv("DB_HOST", "127.0.0.1")
  result.dbPort = envInt("DB_PORT", 5432)
  if result.dbPort < 1 or result.dbPort > 65535:
    raise newException(ConfigError,
      "DB_PORT harus 1..65535, dapat: " & $result.dbPort)
  result.dbName = getEnv("DB_NAME", "fond")
  result.dbUser = getEnv("DB_USER", "fond_app")
  result.dbPassword = getEnv("DB_PASSWORD", passwordSentinel)
  result.cookieSecure = envBool("FOND_AUTH_COOKIE_SECURE", profile == "prod")
  result.migrationsDir = getEnv("FOND_MIGRATIONS_DIR", "")
  result.migrationDbUser = getEnv("FOND_MIGRATION_DB_USER", "")
  result.migrationDbPassword = getEnv("FOND_MIGRATION_DB_PASSWORD", "")
  # Nilai bawaan sama dengan application.properties versi Java, supaya cutover
  # tidak butuh env baru (dan perilaku lokal pun sama).
  result.serverServices = getEnv("FOND_SERVER_SERVICES",
    "fond=https://fond.qouver.com/api/ping,sds=https://sds.qouver.com," &
      "cbs=https://cbs.qouver.com,qouver=https://qouver.com")
  result.procDir = getEnv("FOND_SERVER_PROC_DIR", "/host/proc")
  result.hostRoot = getEnv("FOND_SERVER_HOST_ROOT", "/host")
  result.monitorFailThreshold = envInt("FOND_MONITOR_FAIL_THRESHOLD", 2)
  result.streamSeconds = envInt("FOND_SERVER_STREAM_SECONDS", 3)
  result.issuerName = getEnv("FOND_ISSUER_NAME", "")
  result.issuerAddress = getEnv("FOND_ISSUER_ADDRESS", "")
  result.issuerEmail = getEnv("FOND_ISSUER_EMAIL", "")
  result.telegramBotToken = getEnv("FOND_TELEGRAM_BOT_TOKEN", "")
  result.telegramChatId = getEnv("FOND_TELEGRAM_CHAT_ID", "")
  result.monitorStaleSeconds = envInt("FOND_MONITOR_STALE_SECONDS", 300)
  result.monitorRetentionDays = envInt("FOND_MONITOR_RETENTION_DAYS", 14)
  result.watchdogUrl = getEnv("FOND_WATCHDOG_URL", "")
  result.opsRateLimitPerMin = envInt("FOND_OPS_RATE_LIMIT_PER_MIN", 120)
  result.opsMaxBodyBytes = envInt("FOND_OPS_MAX_BODY_BYTES", 131072)
  result.opsIpSalt = getEnv("FOND_OPS_IP_SALT", "")
  # Kosong harus sama dengan tidak diisi: berkas env contoh mengirim baris
  # `FOND_OPS_APP=` dan tanpa ini event fond tercatat di app bernama "".
  result.opsAppName = getEnv("FOND_OPS_APP", "fond")
  if result.opsAppName.len == 0:
    result.opsAppName = "fond"
  result.collectorCursor = getEnv("FOND_COLLECTOR_CURSOR",
    "/var/lib/fond-collector/cursor")
  result.collectorUnits = getEnv("FOND_COLLECTOR_UNITS", "")
  result.collectorFixture = getEnv("FOND_COLLECTOR_FIXTURE", "")
  result.collectorDryRun = envBool("FOND_COLLECTOR_DRY_RUN", false)
  result.collectorStaleSeconds = envInt("FOND_COLLECTOR_STALE_SECONDS", 600)
  # Nama env Java dihormati juga: saat cutover, unit quadlet yang sudah ada
  # (memakai QUARKUS_SCHEDULER_ENABLED) tidak perlu diubah.
  #
  # Presedensi harus benar-benar "FOND menang": fallback QUARKUS hanya dibaca
  # saat FOND kosong. Versi sebelumnya menaruh `envBool("QUARKUS...")` sebagai
  # argumen default, dan Nim mengevaluasi argumen itu lebih dulu — sehingga
  # QUARKUS yang tak sah menggagalkan start walaupun FOND sudah menang.
  if getEnv("FOND_SCHEDULER_ENABLED", "").len > 0:
    result.schedulerEnabled = envBool("FOND_SCHEDULER_ENABLED", true)
  else:
    result.schedulerEnabled = envBool("QUARKUS_SCHEDULER_ENABLED", true)

  # F-03: secret TOTP dibaca di sini, bukan di rute, sesuai aturan §6 AGENTS.
  # Spasi/newline dari berkas env dibuang; kosong berarti 2FA mati.
  result.totpSecret = getEnv("FOND_TOTP_SECRET", "").strip

  # Daftar CIDR peer proxy. Kosong = loopback saja. Nilai tidak sah dibuang saat
  # parse (lihat routes/auth.nim), bukan menggagalkan start: salah ketik CIDR
  # tidak boleh mematikan panel, cukup membuat header diabaikan.
  result.trustedProxyCidrs = getEnv("FOND_TRUSTED_PROXY_CIDRS", "").strip

  if profile == "prod" and not (collectorMode and result.collectorDryRun) and
      (result.dbPassword.len == 0 or result.dbPassword == passwordSentinel):
    raise newException(ConfigError,
      "DB_PASSWORD wajib diisi di profil prod (sentinel \"" & passwordSentinel &
      "\" ditolak)")
