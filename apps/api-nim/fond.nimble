version       = "0.1.0"
author        = "Sachiel"
description   = "fond API — port Nim dari fond-api (Quarkus)"
license       = "MIT"
srcDir        = "src"
bin           = @["fond"]

requires "nim >= 2.2.0"
requires "db_connector"

task test, "jalankan semua test (tests/t*.nim)":
  for f in listFiles("tests"):
    if f.len > 0 and f.startsWith("t") and f.endsWith(".nim"):
      exec "nim c -r --hints:off tests/" & f
