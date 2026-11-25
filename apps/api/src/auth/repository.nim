## Akses data auth. SQL-nya **porting langsung** dari `AuthRepository.java`
## (termasuk throttle `last_seen_at` dan bentuk `INSERT ... WHERE NOT EXISTS`
## untuk bootstrap), supaya kedua implementasi berperilaku sama terhadap DB yang
## sama.
##
## Tabel: `app_user`, `user_session` (V2__user_auth.sql).

import std/options

import ../db

type
  AuthUser* = object
    id*: int64
    username*, displayName*, email*, role*: string
    active*: bool

  PasswordRecord* = object
    id*: int64
    passwordHash*, role*: string
    active*: bool

const userColumns = "u.id, u.username, u.display_name, u.email, u.role, u.active"

proc toAuthUser(row: Row): AuthUser =
  AuthUser(
    id: int64(row.intv("id")),
    username: row.str("username"),
    displayName: row.str("display_name"),
    email: row.str("email"),
    role: row.str("role"),
    active: row.boolv("active"))

proc findPasswordByUsername*(db: Db, username: string): Option[PasswordRecord] =
  let row = db.queryOne(
    "SELECT id, password_hash, role, active FROM app_user WHERE username = ?",
    arg(username))
  if row.isNone:
    return none(PasswordRecord)
  let r = row.get
  some(PasswordRecord(
    id: int64(r.intv("id")),
    passwordHash: r.str("password_hash"),
    role: r.str("role"),
    active: r.boolv("active")))

proc findById*(db: Db, id: int64): Option[AuthUser] =
  let row = db.queryOne(
    "SELECT " & userColumns & " FROM app_user u WHERE u.id = ?", arg($id))
  if row.isSome: some(toAuthUser(row.get)) else: none(AuthUser)

proc countUsers*(db: Db): int =
  let row = db.queryOne("SELECT count(*) AS n FROM app_user")
  if row.isSome: row.get.intv("n") else: 0

proc createOwnerIfNone*(db: Db, username, displayName, email, passwordHash,
    role: string): Option[int64] =
  ## Satu pernyataan (bukan cek-lalu-insert), sama seperti versi Java.
  let row = db.queryOne(
    "INSERT INTO app_user (username, display_name, email, password_hash, role) " &
      "SELECT ?, ?, ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM app_user) RETURNING id",
    arg(username), arg(displayName), arg(email), arg(passwordHash), arg(role))
  if row.isSome: some(int64(row.get.intv("id"))) else: none(int64)

proc createSession*(db: Db, userId: int64, tokenHash: string) =
  ## Umur sesi dihitung PostgreSQL; versi Java mengirim `Instant.now()+14 hari`.
  discard db.exec(
    "INSERT INTO user_session (user_id, token_hash, expires_at) " &
      "VALUES (?, ?, now() + interval '14 days')",
    arg($userId), arg(tokenHash))

proc findUserBySession*(db: Db, tokenHash: string): Option[AuthUser] =
  # `u.active = true` adalah penyimpangan SENGAJA dari Java (yang tidak menyaring):
  # kolom `active` ada untuk menonaktifkan akun, dan tanpa filter ini sesi 14 hari
  # tetap hidup sehingga kontrol nonaktif tak berfungsi. Arahnya lebih aman.
  let row = db.queryOne(
    "SELECT " & userColumns & " FROM app_user u " &
      "JOIN user_session s ON s.user_id = u.id " &
      "WHERE s.token_hash = ? AND s.expires_at > now() AND u.active = true",
    arg(tokenHash))
  if row.isSome: some(toAuthUser(row.get)) else: none(AuthUser)

proc touchSession*(db: Db, tokenHash: string) =
  ## Throttle 1 jam, parity versi Java: jangan UPDATE tiap request.
  discard db.exec(
    "UPDATE user_session SET last_seen_at = now() WHERE token_hash = ? " &
      "AND (last_seen_at IS NULL OR last_seen_at < now() - interval '1 hour')",
    arg(tokenHash))

proc deleteSession*(db: Db, tokenHash: string) =
  discard db.exec("DELETE FROM user_session WHERE token_hash = ?", arg(tokenHash))

proc updatePasswordHash*(db: Db, userId: int64, hash: string) =
  ## Dipakai rehash-on-login (F-15). Gagal di sini tidak boleh menggagalkan
  ## login; pemanggil yang menangkap `DbError`.
  discard db.exec("UPDATE app_user SET password_hash = ? WHERE id = ?",
    arg(hash), arg($userId))

proc deleteExpiredSessions*(db: Db): int =
  db.exec("DELETE FROM user_session WHERE expires_at < now()")
