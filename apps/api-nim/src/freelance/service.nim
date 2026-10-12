## Logika bisnis freelance — porting `ClientService.java` / `ProjectService.java`.
##
## Service adalah satu-satunya lapisan yang membuka transaksi untuk modul ini,
## dan satu-satunya yang melempar `ApiError` (padanan `ApiException` Java).
## Resource memetakannya ke HTTP, jadi tidak ada `Response` di sini.

import std/[options, strutils]

import ../db
import repository

type
  ApiError* = object of CatchableError
    ## Kegagalan bisnis yang dipetakan resource ke `{"error": ...}`.
    status*: int

  ClientInput* = object
    name*: string
    email*, phone*, address*, taxId*, notes*: Option[string]
    defaultCurrency*: Option[string]

  ProjectInput* = object
    clientId*: int64
    name*: string
    status*: Option[string]
    price*, hours*: Option[string] ## teks numeric ternormalisasi
    currency*: Option[string]
    startedAt*, endedAt*: Option[string]

proc apiError(status: int, message: string): ref ApiError =
  result = newException(ApiError, message)
  result.status = status

proc conflictsFromDb(e: ref DbError, message: string): ref ApiError =
  ## Deteksi pelanggaran FK dari pesan libpq (SQLSTATE 23503 tidak diekspos oleh
  ## `db.nim`). Java memakai `IntegrityConstraintViolationException`; jaring
  ## pengaman ini menggantikannya — dan sengaja hanya untuk "foreign key", bukan
  ## semua DbError.
  if e.msg.contains("foreign key"):
    apiError(409, message)
  else:
    nil

# ── klien ────────────────────────────────────────────────────────────────────

proc listClients*(db: Db): seq[Client] =
  repository.findAllClients(db)

proc getClient*(db: Db, id: int64): Client =
  let found = repository.findClientById(db, id)
  if found.isSome: found.get
  else: raise apiError(404, "klien tidak ditemukan")

proc createClient*(db: Db, input: ClientInput): Client =
  let currency = if input.defaultCurrency.isSome: input.defaultCurrency.get
    else: "IDR"
  withTx(db):
    let id = repository.createClient(db, input.name, input.email, input.phone,
      input.address, input.taxId, input.notes, currency)
    result = getClient(db, id)

proc updateClient*(db: Db, id: int64, input: ClientInput): Client =
  let currency = if input.defaultCurrency.isSome: input.defaultCurrency.get
    else: "IDR"
  withTx(db):
    if not repository.updateClient(db, id, input.name, input.email, input.phone,
        input.address, input.taxId, input.notes, currency):
      raise apiError(404, "klien tidak ditemukan")
    result = getClient(db, id)

proc deleteClient*(db: Db, id: int64) =
  try:
    withTx(db):
      if not repository.deleteClient(db, id):
        raise apiError(404, "klien tidak ditemukan")
  except DbError as e:
    let conflict = conflictsFromDb(e, "klien masih dipakai (mis. project)")
    if conflict == nil:
      raise
    raise conflict

# ── project ──────────────────────────────────────────────────────────────────

proc listProjects*(db: Db, clientId: Option[int64]): seq[Project] =
  if clientId.isSome: repository.findProjectsByClient(db, clientId.get)
  else: repository.findAllProjects(db)

proc getProject*(db: Db, id: int64): Project =
  let found = repository.findProjectById(db, id)
  if found.isSome: found.get
  else: raise apiError(404, "project tidak ditemukan")

proc requireClient(db: Db, clientId: int64) =
  if not repository.clientExists(db, clientId):
    raise apiError(400, "klien tidak ditemukan")

proc createProject*(db: Db, input: ProjectInput): Project =
  requireClient(db, input.clientId)
  let status = if input.status.isSome: input.status.get else: "active"
  let currency = if input.currency.isSome: input.currency.get else: "IDR"
  withTx(db):
    let id = repository.createProject(db, input.clientId, input.name, some(status),
      input.price, input.hours, currency, input.startedAt, input.endedAt)
    result = getProject(db, id)

proc updateProject*(db: Db, id: int64, input: ProjectInput): Project =
  requireClient(db, input.clientId)
  # Versi Java TIDAK memberi default `status` saat update (create memakai
  # "active"). Status null di sini akan ditolak kolom NOT NULL — perilaku sama.
  let currency = if input.currency.isSome: input.currency.get else: "IDR"
  withTx(db):
    if not repository.updateProject(db, id, input.clientId, input.name,
        input.status, input.price, input.hours, currency, input.startedAt,
        input.endedAt):
      raise apiError(404, "project tidak ditemukan")
    result = getProject(db, id)

proc deleteProject*(db: Db, id: int64) =
  try:
    withTx(db):
      if not repository.deleteProject(db, id):
        raise apiError(404, "project tidak ditemukan")
  except DbError as e:
    let conflict = conflictsFromDb(e,
      "project tidak bisa dihapus (masih direferensikan)")
    if conflict == nil:
      raise
    raise conflict
