## Token lifecycle for ops ingest: `fond ops-token issue|rotate|revoke <app>`.
##
## Same binary, no port bound, no UI (AC-1.10). The token is printed exactly
## once to stdout and stored only as a SHA-256 hash; it never reaches a log
## line. Rotation updates the existing row because `ops_app.name` is UNIQUE.

import ../auth/tokens
import ../config
import ../db
import repository

type
  TokenOutcome* = object
    code*: int
    token*: string  ## printed once for issue/rotate, empty otherwise
    message*: string

proc appNameValid(name: string): bool =
  ## Lower-case names in logs and env keys: keep them boring.
  if name.len == 0 or name.len > 64:
    return false
  for c in name:
    if c notin {'a' .. 'z', '0' .. '9', '.', '_', '-'}:
      return false
  true

proc opsTokenRun*(db: Db, verb, appName: string): TokenOutcome =
  if not appNameValid(appName):
    return TokenOutcome(code: 2,
      message: "nama app harus [a-z0-9._-]{1,64}, dapat: " & appName)
  case verb
  of "issue":
    let token = generateToken()
    if not createApp(db, appName, tokenHash(token)):
      return TokenOutcome(code: 1,
        message: "app '" & appName & "' sudah ada: pakai rotate")
    TokenOutcome(code: 0, token: token)
  of "rotate":
    let token = generateToken()
    if not rotateAppToken(db, appName, tokenHash(token)):
      return TokenOutcome(code: 1, message: "app tidak dikenal: " & appName)
    TokenOutcome(code: 0, token: token)
  of "revoke":
    if not revokeApp(db, appName):
      return TokenOutcome(code: 1, message: "app tidak dikenal: " & appName)
    TokenOutcome(code: 0)
  else:
    TokenOutcome(code: 2, message: "verb tidak dikenal: " & verb)

proc runOpsTokenCommand*(cfg: Config, args: seq[string]): int =
  ## Exit codes: 0 ok, 1 app missing/already present, 2 usage.
  if args.len < 2:
    stderr.writeLine("usage: fond ops-token issue|rotate|revoke <app>")
    return 2
  let conn = openDb(cfg)
  defer: conn.close()
  let outcome = opsTokenRun(conn, args[0], args[1])
  if outcome.code == 0:
    if outcome.token.len > 0:
      # stdout only: the token is the machine-readable output of this command.
      stdout.writeLine(outcome.token)
  else:
    stderr.writeLine("ops-token: " & outcome.message)
  outcome.code
