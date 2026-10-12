## Kesalahan domain billing — padanan `ApiException` versi Java.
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

import ../http
import ../money

type
  ApiError* = object of CatchableError
    ## Kesalahan yang membawa status HTTP (padanan `ApiException`).
    status*: HttpCode

proc apiError*(status: HttpCode, message: string): ref ApiError =
  result = newException(ApiError, message)
  result.status = status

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
