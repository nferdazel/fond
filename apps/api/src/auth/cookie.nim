## Cookie sesi. Bentuknya **harus sama** dengan versi Java karena ikut di-diff
## harness golden.
##
## Hasil capture Java (harness, cookie `Secure` dimatikan):
##   `fond_session=<token>;Version=1;Path=/;Max-Age=1209600;HttpOnly;SameSite=Strict`
## Saat logout: nilai kosong dengan `Max-Age=0`.
##
## Belum terverifikasi: posisi atribut `Secure` saat profil prod. Capture harness
## selalu `secure=false`, jadi `Secure` ditaruh setelah `HttpOnly` sebagai tebakan
## terbaik — periksa ulang saat pertama kali dijalankan dengan profil prod.

const
  cookieName* = "fond_session"
  cookieTtlSeconds* = 14 * 24 * 60 * 60
    ## Parity `COOKIE_TTL = Duration.ofDays(14)`.

proc sessionCookie*(value: string, maxAge: int, secure: bool): string =
  result = cookieName & "=" & value & ";Version=1;Path=/;Max-Age=" & $maxAge &
    ";HttpOnly"
  if secure:
    result.add ";Secure"
  result.add ";SameSite=Strict"

proc clearCookie*(secure: bool): string =
  sessionCookie("", 0, secure)
