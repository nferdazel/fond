## Logging ringkas, format meniru konsol Quarkus.
##
## Java: `%d{HH:mm:ss} %-5p [%c{2.}] %s%e%n` → `16:11:00 INFO  [routes.health] ...`
## Di sini kategori dilepas; yang penting jam + level (lebar 5) + pesan, tetap
## rapi saat disedot `journalctl -u fond-api`.

import std/[times, strutils]

proc emit(level: string, msg: string) =
  stdout.writeLine(getTime().local.format("HH:mm:ss") & " " &
    alignLeft(level, 5) & " " & msg)
  flushFile(stdout)   # journald harus menerima baris segera, bukan saat buffer penuh

proc info*(msg: string) = emit("INFO", msg)

proc warn*(msg: string) = emit("WARN", msg)

proc error*(msg: string) = emit("ERROR", msg)
