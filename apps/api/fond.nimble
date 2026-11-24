version       = "0.2.6"
author        = "Sachiel"
description   = "fond API (Nim) — pengganti fond-api (Quarkus, dihapus saat cutover)"
license       = "MIT"
srcDir        = "src"
bin           = @["fond"]

requires "nim >= 2.4.0"
# Pinned exactly, not floated. `requires "db_connector"` accepts whatever the
# registry resolves to on the day the image is built, so an upstream release can
# change the build without a commit here. `==` fails the build instead of silently
# taking a newer one, and resolves to the commit the image has been built from:
#   db_connector 0.1.0 -> 4f2e67d0e4b61af9ac5575509305660b473f01a4
#   nimcrypto    0.7.3 -> f72b90fe3f4da09efa482de4f8729e7ee4abea2f
# Verified on 2026-11-24 by resolving both into an empty NIMBLE_DIR: the resulting
# checkouts name those two commits, and `nim c -d:release src/fond.nim` builds.
requires "db_connector == 0.1.0"
# SHA-256 untuk hash token sesi. Nim dari Homebrew tidak menyertakan
# lib/std/sha2.nim (diperiksa 2026-10-12), dan nimcrypto murni Nim sehingga
# tidak menambah kebutuhan library native di image.
requires "nimcrypto == 0.7.3"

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
