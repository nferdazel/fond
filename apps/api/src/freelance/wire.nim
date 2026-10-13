## Bentuk JSON (wire) untuk klien & project — pengganti peran Jackson di versi
## Java. Ditaruh di paket domain karena kedua resource memakainya dan aturan uang
## (D-03) tidak boleh terduplikasi.
##
## `price`/`hours` ditulis sebagai token angka JSON **apa adanya** dari teks
## `numeric` DB (lewat `money`), bukan dibungkus kutip: kontrak frontend meminta
## `number`, tetapi mengubahnya ke float akan kehilangan presisi.

import std/[json, options, strutils]

import ../money
import repository

proc jstr(s: string): string =
  escapeJson(s)

proc jstrOrNull(s: Option[string]): string =
  if s.isSome: escapeJson(s.get) else: "null"

proc numOrNull(raw: Option[string]): string =
  ## Teks `numeric` → token angka JSON. Lewat `money` supaya skalanya kanonik dan
  ## bentuknya sama dengan `BigDecimal.toPlainString()`.
  if raw.isSome: parseMoney(raw.get).toPlainString()
  else: "null"

proc renderClient*(c: Client): string =
  "{" &
    "\"id\":" & $c.id & "," &
    "\"name\":" & jstr(c.name) & "," &
    "\"email\":" & jstrOrNull(c.email) & "," &
    "\"phone\":" & jstrOrNull(c.phone) & "," &
    "\"address\":" & jstrOrNull(c.address) & "," &
    "\"taxId\":" & jstrOrNull(c.taxId) & "," &
    "\"defaultCurrency\":" & jstr(c.defaultCurrency) & "," &
    "\"notes\":" & jstrOrNull(c.notes) & "," &
    "\"createdAt\":" & jstr(c.createdAt) &
    "}"

proc renderClients*(cs: openArray[Client]): string =
  var parts = newSeq[string](cs.len)
  for i, c in cs:
    parts[i] = renderClient(c)
  "[" & parts.join(",") & "]"

proc renderProject*(p: Project): string =
  "{" &
    "\"id\":" & $p.id & "," &
    "\"clientId\":" & $p.clientId & "," &
    "\"clientName\":" & jstr(p.clientName) & "," &
    "\"name\":" & jstr(p.name) & "," &
    "\"status\":" & jstr(p.status) & "," &
    "\"price\":" & numOrNull(p.price) & "," &
    "\"hours\":" & numOrNull(p.hours) & "," &
    "\"currency\":" & jstr(p.currency) & "," &
    "\"startedAt\":" & jstrOrNull(p.startedAt) & "," &
    "\"endedAt\":" & jstrOrNull(p.endedAt) & "," &
    "\"createdAt\":" & jstr(p.createdAt) &
    "}"

proc renderProjects*(ps: openArray[Project]): string =
  var parts = newSeq[string](ps.len)
  for i, p in ps:
    parts[i] = renderProject(p)
  "[" & parts.join(",") & "]"
