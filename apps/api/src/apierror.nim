## Satu kesalahan domain fond — padanan `ApiException` versi Java.
##
## Sebelumnya tipe ini didefinisikan tiga kali (`billing/errors.nim`,
## `freelance/service.nim`, `monitor/service.nim`) dengan tipe `status` yang
## berbeda. Sekarang satu definisi di sini; modul lama tinggal me-reekspor-nya
## supaya pemanggil lama (rute, test) tidak perlu diubah.
##
## Versi Java melempar `ApiException(status, message)` dari service dan satu
## `ApiExceptionMapper` global mengubahnya menjadi `{"error": message}` dengan
## content-type `application/json` polos. Di sini hal yang sama: service melempar
## `ApiError`, dan template `apiTry` di rute memetakannya lewat `ctx.error`
## (yang memang memakai bentuk polos itu).
##
## `MoneyError` (money.nim) juga dipetakan ke **400**: nilai uang di luar
## jangkauan int64 / teks uang tak sah adalah kesalahan input, bukan 500.

import std/httpcore

import http
import money

type
  ApiError* = object of CatchableError
    ## Kesalahan yang membawa status HTTP (padanan `ApiException`).
    status*: HttpCode

proc apiError*(status: HttpCode, message: string): ref ApiError =
  result = newException(ApiError, message)
  result.status = status

proc apiError*(status: int, message: string): ref ApiError =
  ## Versi `int`: pemanggil lama (freelance/monitor) memakai literal angka.
  apiError(HttpCode(status), message)

proc raiseApi*(status: HttpCode, message: string) {.noreturn.} =
  raise apiError(status, message)

template apiTry*(ctx: Ctx, body: untyped) =
  ## Jalankan `body`; kesalahan domain dipetakan ke respons error seragam.
  ## `body` boleh memakai `await` karena template diperluas di dalam handler
  ## `{.async.}`.
  try:
    body
  except ApiError as e:
    await ctx.error(e.status, e.msg)
  except MoneyError as e:
    await ctx.error(Http400, e.msg)

func `==`*(a: HttpCode, b: int): bool =
  ## Kompatibilitas sumber: pemanggil lama membandingkan `status` dengan literal
  ## angka (mis. `e.status == 404` di test). Hanya resolusi tipe; arti
  ## kesetaraan tidak berubah.
  int(a) == b
