version       = "0.2.6"
author        = "Sachiel"
description   = "fond API (Nim) — pengganti fond-api (Quarkus, dihapus saat cutover)"
license       = "MIT"
srcDir        = "src"
bin           = @["fond"]

requires "nim >= 2.4.0"
requires "db_connector"
# SHA-256 untuk hash token sesi. Nim dari Homebrew tidak menyertakan
# lib/std/sha2.nim (diperiksa 2026-10-12), dan nimcrypto murni Nim sehingga
# tidak menambah kebutuhan library native di image.
requires "nimcrypto"

task test, "jalankan semua test (tests/t*.nim)":
  # `listFiles` mengembalikan path lengkap (mis. "tests/t02_router.nim"), tapi
  # kita jaga-jaga kalau returnnya relatif. `extractFilename` tidak tersedia di
  # lingkungan nimscript, jadi pencocokan dilakukan lewat prefix.
  for f in listFiles("tests"):
    var path = f
    if not path.startsWith("tests/"):
      path = "tests/" & path
    if path.startsWith("tests/t") and path.endsWith(".nim"):
      exec "nim c -r --hints:off " & path
