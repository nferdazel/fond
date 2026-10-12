## Titik masuk fond-api (port Nim).
##
## Bentuknya sengaja mengikuti versi Java: satu proses, satu port, JSON REST.
## Port default sama (8099) supaya unit quadlet tetap cocok saat cutover nanti.

import std/[asyncdispatch, os, strutils]

import http
import routes/ping

proc main() =
  let port = parseInt(getEnv("PORT", "8099"))
  registerRoutes()
  waitFor start(port)

main()
