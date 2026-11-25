## Logika autentikasi — porting `AuthService.java`.
##
## Aturan yang sengaja dipertahankan sama:
## - Password salah **dan** user tidak ada sama-sama mengembalikan "gagal";
##   untuk user yang tidak ada tetap dilakukan hash-verify terhadap hash dummy
##   supaya waktu respons tidak membocorkan keberadaan user (anti-enumeration).
## - User non-aktif diperiksa **sebelum** hash-verify (short-circuit), sama seperti
##   versi Java. Konsekuensinya user non-aktif dijawab JAUH lebih cepat (tanpa
##   bcrypt) sehingga status akun bisa ditebak dari waktu respons; dibiarkan sama
##   seperti Java karena dampaknya kecil (tidak ada jalan menonaktifkan user dari
##   UI, hanya lewat DB langsung).
## - Sesi 14 hari; token mentah hanya dikirim ke klien, di DB hanya hash-nya.

import std/[asyncdispatch, options, strutils]

import ../db
import ../ops/writer
import bcrypt
import repository
import tokens
import totp

const sessionTtlDays* = 14

let dummyHash = hashPassword("dummy-timing-only")
  ## Dihitung sekali saat modul dimuat, parity `DUMMY_HASH` versi Java.
  ## Bukan rahasia; hanya untuk menyamakan waktu respons.

proc dummyHashValue(): string {.gcsafe.} =
  ## Akses global ber-GC lewat cast — pola yang sama dipakai `http.allRoutes`.
  {.cast(gcsafe).}:
    result = dummyHash

type
  LoginResult* = object
    token*: string
    user*: AuthUser

  LoginDenial* = enum
    ## Kenapa login ditolak; route memetakan ke dua bentuk 401 yang berbeda.
    ## `ldInvalid`: kredensial (atau kode TOTP) salah. `ldTotpRequired`: password
    ## benar tapi FOND_TOTP_SECRET aktif dan klien belum mengirim kode.
    ldNone, ldInvalid, ldTotpRequired

proc rehashIfNeeded(db: Db, userId: int64, plain, stored: string) =
  ## F-15: hash lama (cost < sekarang) dinaikkan saat login berhasil. Kegagalan
  ## update TIDAK menggagalkan login — password-nya sudah terbukti benar.
  if not needsRehash(stored):
    return
  try:
    db.updatePasswordHash(userId, hashPassword(plain))
  except CatchableError:
    discard

proc login*(db: Db, username, password: string): Option[LoginResult] =
  let record = db.findPasswordByUsername(username)
  if record.isNone:
    discard verifyPassword(password, dummyHashValue())
    # AC-2.3: recorded where the decision is made, actor = submitted username.
    authFail(username)
    return none(LoginResult)
  let rec = record.get
  let validPassword = verifyPassword(password, rec.passwordHash)
  if not validPassword or not rec.active:
    authFail(username)
    return none(LoginResult)
  let user = db.findById(rec.id)
  if user.isNone:
    authFail(username)
    return none(LoginResult)
  rehashIfNeeded(db, rec.id, password, rec.passwordHash)
  let token = generateToken()
  db.createSession(user.get.id, tokenHash(token))
  authLogin(user.get.id)
  some(LoginResult(token: token, user: user.get))

proc loginWithTotpAsync*(db: Db, username, password, totpSecret,
    totpCode: string): Future[tuple[result: Option[LoginResult],
    denial: LoginDenial]] {.async.} =
  ## Login lengkap untuk handler HTTP: bcrypt di worker thread, lalu faktor
  ## kedua bila dikonfigurasi. Urutannya penting — kode TOTP diperiksa SETELAH
  ## password terbukti benar dan SEBELUM baris sesi ditulis.
  let record = db.findPasswordByUsername(username)
  if record.isNone:
    discard await verifyPasswordAsync(password, dummyHashValue())
    authFail(username)
    return (none(LoginResult), ldInvalid)
  let rec = record.get
  let validPassword = await verifyPasswordAsync(password, rec.passwordHash)
  if not validPassword or not rec.active:
    authFail(username)
    return (none(LoginResult), ldInvalid)
  if totpSecret.len > 0:
    if totpCode.strip.len == 0:
      # Jangan catat authFail: password benar, ini bukan percobaan gagal.
      return (none(LoginResult), ldTotpRequired)
    if not verifyCode(totpSecret, totpCode):
      authFail(username)
      return (none(LoginResult), ldInvalid)
  let user = db.findById(rec.id)
  if user.isNone:
    authFail(username)
    return (none(LoginResult), ldInvalid)
  if needsRehash(rec.passwordHash):
    try:
      let baru = await hashPasswordAsync(password)
      db.updatePasswordHash(rec.id, baru)
    except CatchableError:
      # Login tetap jalan; hash lama masih sah dan akan dicoba lagi lain kali.
      discard
  let token = generateToken()
  db.createSession(user.get.id, tokenHash(token))
  authLogin(user.get.id)
  (some(LoginResult(token: token, user: user.get)), ldNone)

proc loginAsync*(db: Db, username, password: string): Future[Option[LoginResult]] {.async.} =
  ## `login` untuk handler HTTP: bcrypt dijalankan di worker thread, karena satu
  ## hash ~250 ms di event loop membekukan SSE, scheduler dan request lain.
  ## Urutan dan aturan tetap sama persis dengan versi sinkron.
  let (hasil, _) = await loginWithTotpAsync(db, username, password, "", "")
  hasil

proc authenticate*(db: Db, rawToken: string): Option[AuthUser] =
  ## Verifikasi sesi. Token kosong/blank gagal tanpa menyentuh DB.
  if rawToken.len == 0 or rawToken.strip.len == 0:
    return none(AuthUser)
  let hash = tokenHash(rawToken)
  result = db.findUserBySession(hash)
  if result.isSome:
    db.touchSession(hash)

proc logout*(db: Db, rawToken: string) =
  if rawToken.len > 0 and rawToken.strip.len > 0:
    db.deleteSession(tokenHash(rawToken))

proc bootstrapOwnerAsync*(db: Db, username, displayName, email,
    password: string): Future[Option[AuthUser]] {.async.} =
  ## `bootstrapOwner` untuk handler HTTP; alasan offload sama dengan `loginAsync`.
  if db.countUsers() > 0:
    return none(AuthUser)
  let created = db.createOwnerIfNone(username, displayName, email,
    await hashPasswordAsync(password), "owner")
  if created.isSome:
    authRegister(created.get)
    db.findById(created.get)
  else:
    none(AuthUser)

proc needsBootstrap*(db: Db): bool =
  db.countUsers() == 0

proc bootstrapOwner*(db: Db, username, displayName, email,
    password: string): Option[AuthUser] =
  if db.countUsers() > 0:
    return none(AuthUser)
  let created = db.createOwnerIfNone(username, displayName, email,
    hashPassword(password), "owner")
  if created.isSome:
    authRegister(created.get)
    db.findById(created.get)
  else:
    none(AuthUser)
