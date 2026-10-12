## Titik masuk fond-api (port Nim).
##
## Bentuknya sengaja mengikuti versi Java: satu proses, satu port, JSON REST.
## Port default sama (8099) supaya unit quadlet tetap cocok saat cutover nanti.

import std/asyncdispatch

import config
import http
import log
import routes/[ping, health]

proc main() =
  let cfg = loadConfig()
  ping.registerRoutes()
  health.registerRoutes()
  log.info("fond-api (nim) profil=" & cfg.profile & " port=" & $cfg.port)
  waitFor start(cfg.port)

main()
