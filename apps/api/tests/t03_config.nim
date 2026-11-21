## Unit test config (N03). Mandiri: `nim c -r tests/t03_config.nim`.
## offline: no database, no network

import std/[unittest, os]

import ../src/config

const envKeys = ["FOND_PROFILE", "QUARKUS_PROFILE", "PORT", "DB_HOST", "DB_PORT",
  "DB_NAME", "DB_USER", "DB_PASSWORD", "FOND_AUTH_COOKIE_SECURE",
  "FOND_SCHEDULER_ENABLED", "QUARKUS_SCHEDULER_ENABLED", "FOND_OPS_APP"]

proc clearEnv() =
  for k in envKeys:
    delEnv(k)

suite "config":
  setup:
    clearEnv()

  test "default sama dengan versi Java (application.properties)":
    putEnv("DB_PASSWORD", "rahasia") # agar profil prod tidak gagal keras
    let cfg = loadConfig()
    check cfg.profile == "prod"
    check cfg.port == 8099
    check cfg.dbHost == "127.0.0.1"
    check cfg.dbPort == 5432
    check cfg.dbName == "fond"
    check cfg.dbUser == "fond_app"
    check cfg.dbPassword == "rahasia"
    check cfg.cookieSecure == true

  test "override dari env":
    putEnv("FOND_PROFILE", "dev")
    putEnv("PORT", "8499")
    putEnv("DB_HOST", "10.0.0.5")
    putEnv("DB_PORT", "6432")
    putEnv("DB_NAME", "fond_nim")
    putEnv("DB_USER", "nim")
    putEnv("DB_PASSWORD", "p")
    putEnv("FOND_AUTH_COOKIE_SECURE", "false")
    let cfg = loadConfig()
    check cfg.profile == "dev"
    check cfg.port == 8499
    check cfg.dbHost == "10.0.0.5"
    check cfg.dbPort == 6432
    check cfg.dbName == "fond_nim"
    check cfg.dbUser == "nim"
    check cfg.dbPassword == "p"
    check cfg.cookieSecure == false

  test "QUARKUS_PROFILE dipakai sebagai fallback":
    putEnv("QUARKUS_PROFILE", "dev")
    putEnv("DB_PASSWORD", "p")
    check loadConfig().profile == "dev"

  test "FOND_PROFILE menang atas QUARKUS_PROFILE":
    putEnv("QUARKUS_PROFILE", "dev")
    putEnv("FOND_PROFILE", "test")
    putEnv("DB_PASSWORD", "p")
    check loadConfig().profile == "test"

  test "profil dev: password sentinel/kosong tidak gagal":
    putEnv("FOND_PROFILE", "dev")
    check loadConfig().dbPassword == passwordSentinel # default = sentinel
    putEnv("DB_PASSWORD", "")
    check loadConfig().dbPassword == ""

  test "profil prod: password sentinel (default) gagal keras":
    putEnv("FOND_PROFILE", "prod")
    expect ConfigError:
      discard loadConfig()

  test "profil prod: DB_PASSWORD kosong gagal keras":
    putEnv("FOND_PROFILE", "prod")
    putEnv("DB_PASSWORD", "")
    expect ConfigError:
      discard loadConfig()

  test "profil prod: DB_PASSWORD eksplisit sentinel gagal keras":
    putEnv("FOND_PROFILE", "prod")
    putEnv("DB_PASSWORD", passwordSentinel)
    expect ConfigError:
      discard loadConfig()

  test "PORT/DB_PORT non-numerik -> ConfigError":
    putEnv("DB_PASSWORD", "p")
    putEnv("PORT", "bukan-angka")
    expect ConfigError:
      discard loadConfig()

  test "PORT/DB_PORT di luar 1..65535 -> ConfigError":
    # `Port(99999)` dipotong modulo 65536, jadi tanpa cek ini app mengikat port
    # 34463 sambil log menyebut 99999.
    putEnv("DB_PASSWORD", "p")
    for salah in ["0", "65536", "99999", "-1"]:
      putEnv("PORT", salah)
      expect ConfigError:
        discard loadConfig()
      putEnv("DB_PORT", salah)
      expect ConfigError:
        discard loadConfig()
      delEnv("PORT")
      delEnv("DB_PORT")

  test "envBool tak sah -> ConfigError":
    putEnv("DB_PASSWORD", "p")
    putEnv("FOND_AUTH_COOKIE_SECURE", "mungkin")
    expect ConfigError:
      discard loadConfig()

  test "scheduler default hidup":
    putEnv("DB_PASSWORD", "p")
    check loadConfig().schedulerEnabled == true

  test "QUARKUS_SCHEDULER_ENABLED dipakai sebagai fallback":
    putEnv("DB_PASSWORD", "p")
    putEnv("QUARKUS_SCHEDULER_ENABLED", "false")
    check loadConfig().schedulerEnabled == false

  test "FOND_SCHEDULER_ENABLED menang atas QUARKUS_SCHEDULER_ENABLED":
    putEnv("DB_PASSWORD", "p")
    putEnv("QUARKUS_SCHEDULER_ENABLED", "true")
    putEnv("FOND_SCHEDULER_ENABLED", "false")
    check loadConfig().schedulerEnabled == false
    putEnv("QUARKUS_SCHEDULER_ENABLED", "false")
    putEnv("FOND_SCHEDULER_ENABLED", "true")
    check loadConfig().schedulerEnabled == true

  test "FOND_SCHEDULER_ENABLED tak sah -> ConfigError":
    putEnv("DB_PASSWORD", "p")
    putEnv("FOND_SCHEDULER_ENABLED", "kadang")
    expect ConfigError:
      discard loadConfig()

  test "FOND menang walau QUARKUS_SCHEDULER_ENABLED tak sah":
    # Presedensi harus benar: nilai QUARKUS yang tak sah tidak boleh dipakai
    # ketika FOND sudah menentukan sakelarnya.
    putEnv("DB_PASSWORD", "p")
    putEnv("QUARKUS_SCHEDULER_ENABLED", "kadang")
    putEnv("FOND_SCHEDULER_ENABLED", "false")
    check loadConfig().schedulerEnabled == false

  test "FOND_OPS_APP kosong berarti fond, sama seperti tidak diisi":
    # Berkas env contoh (ops/env/fond-api.env.example) mengirim baris
    # `FOND_OPS_APP=`; tanpa fallback ini event fond tercatat di app "".
    putEnv("DB_PASSWORD", "p")
    check loadConfig().opsAppName == "fond" # tidak diisi
    putEnv("FOND_OPS_APP", "")
    check loadConfig().opsAppName == "fond" # diisi tapi kosong
    putEnv("FOND_OPS_APP", "lainnya")
    check loadConfig().opsAppName == "lainnya"
