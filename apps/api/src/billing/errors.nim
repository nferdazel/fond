## Kesalahan domain billing.
##
## Sejak audit A-28 ini hanya me-reekspor `ApiError`/`apiError`/`raiseApi`/
## `apiTry` dari `src/apierror.nim` (satu definisi bersama untuk billing,
## freelance, dan monitor). Nama yang dulu diekspor di sini tetap sama, jadi
## pemanggil lama tidak perlu diubah.

import ../apierror
export apierror
