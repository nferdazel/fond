## Test N01: source rules that the compiler cannot check.
##
## `db.withTx` hands ONE transaction connection to whoever asks for it while
## `db.tx != nil` (see apps/api/src/db.nim). That is safe only because no body
## contains an `await`: in a cooperative loop, `await`-free code runs to the end
## without giving control away, so no second task touches the same libpq handle.
## One added `await` (an HTTP call, Telegram, `sleepAsync`) lets two tasks write
## to one connection: corrupt rows or a misleading `DbError`.
##
## The rule was written down in db.nim and in apps/api/AGENTS.md §8 #7 and then
## nothing enforced it (audit A-27). This test is the enforcement: it reads the
## sources, finds every `withTx` block by indentation, and fails on an `await`
## inside one.
##
## Offline: reads files only, no database, no network.
## offline: no database, no network

import std/[os, strutils, unittest]

proc repoRoot(): string =
  ## Works from `apps/api` and from the repository root, like helpers.nim.
  var d = getCurrentDir()
  for _ in 0 ..< 8:
    if dirExists(d / "apps" / "api" / "src"):
      return d / "apps" / "api" / "src"
    if dirExists(d / "src") and fileExists(d / "src" / "db.nim"):
      return d / "src"
    d = parentDir(d)
  quit "could not locate apps/api/src from " & getCurrentDir()

# no std/re here on purpose: that module links PCRE 1, which Ubuntu 24.04 no
# longer ships, so the test binary died with "could not load: libpcre.so" on
# the runner while passing on a laptop that still has it.
proc opensTxBlock(line: string): bool =
  ## `withTx ...:` and `db.withTx ...:`, the two shapes the codebase uses.
  var body = line.strip
  if body.startsWith("db."):
    body = body[3 .. ^1]
  if not body.startsWith("withTx"):
    return false
  # The regex this replaced ended the name at a word boundary, so
  # `withTxFoo` is a different proc and must not open a block.
  if body.len > "withTx".len:
    let next = body["withTx".len]
    if next in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      return false
  body.endsWith(":")

type Violation = object
  file: string
  line: int
  text: string

proc violationsIn(path, rel: string): seq[Violation] =
  let lines = readFile(path).splitLines()
  var i = 0
  while i < lines.len:
    let head = lines[i]
    if head.strip.len > 0 and head.strip[0] != '#' and opensTxBlock(head):
      let baseIndent = head.len - head.strip.len
      var j = i + 1
      while j < lines.len:
        let line = lines[j]
        if line.strip.len == 0:
          inc j
          continue
        let indent = line.len - line.strip.len
        # A dedent ends the block; a `withTx` body is always indented.
        if indent <= baseIndent:
          break
        let body = line.strip
        if body[0] != '#' and body.contains("await"):
          result.add Violation(file: rel, line: j + 1, text: body)
        inc j
      i = j
    else:
      inc i

proc scan(): seq[Violation] =
  let root = repoRoot()
  for f in walkDirRec(root):
    if f.endsWith(".nim"):
      result.add violationsIn(f, f.replace(root & "/", ""))

suite "source rules":
  test "no `await` inside a withTx block":
    let found = scan()
    if found.len > 0:
      var msg = "await inside withTx: " & $found.len & "\n"
      for v in found:
        msg.add "  " & v.file & ":" & $v.line & "  " & v.text & "\n"
      msg.add "Move the I/O outside the transaction (see db.nim and AGENTS §8 #7)."
      check found.len == 0
      echo msg

  test "the scanner sees a planted await (proves the test can fail)":
    # A test that cannot fail is not a test. Feed it a source shaped like a real
    # service and require the violation to be reported at the right line.
    let tmp = getTempDir() / "fond_source_rules_probe.nim"
    writeFile(tmp, """
proc simpan(db: Db) =
  withTx(db):
    discard db.exec("UPDATE t SET a = ?", arg(1))
    let x = await sesuatu()
  echo "selesai"
""")
    let found = violationsIn(tmp, "probe.nim")
    removeFile(tmp)
    check found.len == 1
    check found[0].line == 4
    check found[0].text.contains("await sesuatu")

  test "a clean withTx block is not reported":
    let tmp = getTempDir() / "fond_source_rules_clean.nim"
    writeFile(tmp, """
proc simpan(db: Db) =
  withTx db:
    discard db.exec("UPDATE t SET a = ?", arg(1))
    # I/O asinkron dikerjakan di luar transaksi.
  await kirim()
""")
    let found = violationsIn(tmp, "clean.nim")
    removeFile(tmp)
    check found.len == 0
