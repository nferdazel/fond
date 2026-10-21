## Akses data freelance (klien & project). SQL-nya **porting langsung** dari
## `ClientRepository.java` / `ProjectRepository.java` supaya perilakunya sama
## terhadap DB yang sama.
##
## `project.price`/`hours` adalah `numeric`; dibaca sebagai TEKS apa adanya
## (D-03) dan baru lewat `money` di lapisan wire — tidak pernah float.
## `created_at` dibaca lewat `tsSql` + `formatTimestamp` (src/timestamp.nim):
## UTC dan tidak bergantung TimeZone sesi Postgres (dev Asia/Jakarta, produksi
## UTC), dengan pecahan detik dipangkas ala `OffsetDateTime.toString()` Java.

import std/options

import ../db
import ../timestamp

type
  Client* = object
    id*: int64
    name*: string
    email*, phone*, address*, taxId*, notes*: Option[string]
    defaultCurrency*: string
    createdAt*: string

  Project* = object
    id*: int64
    clientId*: int64
    clientName*: string
    name*: string
    status*: string
    price*: Option[string]  ## teks numeric apa adanya
    hours*: Option[string]  ## teks numeric apa adanya
    currency*: string
    startedAt*, endedAt*: Option[string]
    createdAt*: string

const
  clientColumns =
    "id, name, email, phone, address, tax_id, default_currency, notes, " &
      tsSql("created_at") & " AS created_at"
  projectSelect =
    "SELECT p.id, p.client_id, c.name AS client_name, p.name, p.status, " &
      "p.price, p.hours, p.currency, p.started_at, p.ended_at, " &
      tsSql("p.created_at") & " AS created_at " &
      "FROM project p JOIN client c ON c.id = p.client_id "

proc optArg(o: Option[string]): Arg =
  if o.isSome: arg(o.get) else: argNull()

proc toClient(row: Row): Client =
  Client(
    id: int64(row.intv("id")),
    name: row.str("name"),
    email: row.optStr("email"),
    phone: row.optStr("phone"),
    address: row.optStr("address"),
    taxId: row.optStr("tax_id"),
    notes: row.optStr("notes"),
    defaultCurrency: row.str("default_currency"),
    createdAt: formatTimestamp(row.str("created_at")))

proc toProject(row: Row): Project =
  Project(
    id: int64(row.intv("id")),
    clientId: int64(row.intv("client_id")),
    clientName: row.str("client_name"),
    name: row.str("name"),
    status: row.str("status"),
    price: row.optStr("price"),
    hours: row.optStr("hours"),
    currency: row.str("currency"),
    startedAt: row.optStr("started_at"),
    endedAt: row.optStr("ended_at"),
    createdAt: formatTimestamp(row.str("created_at")))

# ── klien ────────────────────────────────────────────────────────────────────

proc findAllClients*(db: Db): seq[Client] =
  for row in db.queryRows("SELECT " & clientColumns & " FROM client ORDER BY name"):
    result.add toClient(row)

proc findClientById*(db: Db, id: int64): Option[Client] =
  let row = db.queryOne("SELECT " & clientColumns & " FROM client WHERE id = ?",
    arg($id))
  if row.isSome: some(toClient(row.get)) else: none(Client)

proc clientExists*(db: Db, id: int64): bool =
  db.queryOne("SELECT 1 AS one FROM client WHERE id = ?", arg($id)).isSome

proc createClient*(db: Db, name: string, email, phone, address, taxId, notes: Option[string],
    defaultCurrency: string): int64 =
  ## `default_currency` sudah diberi default "IDR" di service (parity repository
  ## Java: `defaultCurrency == null ? "IDR" : defaultCurrency`).
  let row = db.queryOne(
    "INSERT INTO client (name, email, phone, address, tax_id, default_currency, notes) " &
      "VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id",
    arg(name), optArg(email), optArg(phone), optArg(address), optArg(taxId),
    arg(defaultCurrency), optArg(notes))
  if row.isNone:
    raise newException(ValueError, "gagal membuat client")
  int64(row.get.intv("id"))

proc updateClient*(db: Db, id: int64, name: string,
    email, phone, address, taxId, notes: Option[string], defaultCurrency: string): bool =
  let rows = db.exec(
    "UPDATE client SET name = ?, email = ?, phone = ?, address = ?, tax_id = ?, " &
      "default_currency = ?, notes = ?, updated_at = now() WHERE id = ?",
    arg(name), optArg(email), optArg(phone), optArg(address), optArg(taxId),
    arg(defaultCurrency), optArg(notes), arg($id))
  rows > 0

proc deleteClient*(db: Db, id: int64): bool =
  db.exec("DELETE FROM client WHERE id = ?", arg($id)) > 0

# ── project ──────────────────────────────────────────────────────────────────

proc findAllProjects*(db: Db): seq[Project] =
  for row in db.queryRows(projectSelect & "ORDER BY p.name"):
    result.add toProject(row)

proc findProjectsByClient*(db: Db, clientId: int64): seq[Project] =
  for row in db.queryRows(projectSelect & "WHERE p.client_id = ? ORDER BY p.name",
      arg($clientId)):
    result.add toProject(row)

proc findProjectById*(db: Db, id: int64): Option[Project] =
  let row = db.queryOne(projectSelect & "WHERE p.id = ?", arg($id))
  if row.isSome: some(toProject(row.get)) else: none(Project)

proc projectExists*(db: Db, id: int64): bool =
  db.queryOne("SELECT 1 AS one FROM project WHERE id = ?", arg($id)).isSome

proc createProject*(db: Db, clientId: int64, name: string, status: Option[string],
    price, hours: Option[string], currency: string, startedAt, endedAt: Option[string]): int64 =
  let row = db.queryOne(
    "INSERT INTO project (client_id, name, status, price, hours, currency, started_at, ended_at) " &
      "VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
    arg($clientId), arg(name), optArg(status), optArg(price), optArg(hours),
    arg(currency), optArg(startedAt), optArg(endedAt))
  if row.isNone:
    raise newException(ValueError, "gagal membuat project")
  int64(row.get.intv("id"))

proc updateProject*(db: Db, id: int64, clientId: int64, name: string,
    status: Option[string], price, hours: Option[string], currency: string,
    startedAt, endedAt: Option[string]): bool =
  let rows = db.exec(
    "UPDATE project SET client_id = ?, name = ?, status = ?, price = ?, hours = ?, " &
      "currency = ?, started_at = ?, ended_at = ? WHERE id = ?",
    arg($clientId), arg(name), optArg(status), optArg(price), optArg(hours),
    arg(currency), optArg(startedAt), optArg(endedAt), arg($id))
  rows > 0

proc deleteProject*(db: Db, id: int64): bool =
  db.exec("DELETE FROM project WHERE id = ?", arg($id)) > 0
