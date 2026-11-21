## money.nim — desimal uang untuk porting `fond` (item N14).
##
## Versi Java memakai `java.math.BigDecimal` di seluruh jalur uang (uang tidak
## pernah lewat float). Modul ini meniru semantik BigDecimal yang **benar-benar
## dipakai**, bukan seluruh permukaannya:
##
##   * nilai = `coeff / 10^scale` (`coeff: int64`, `scale: int`) — persis pasangan
##     (unscaledValue, scale) milik BigDecimal;
##   * `*`, `+`, `-` **eksak**: tidak membulatkan sendiri. Pembulatan hanya
##     terjadi saat `setScale` dipanggil eksplisit, sama seperti Java;
##   * `setScale(mode, skala)` meniru `BigDecimal.setScale`.
##
## Operasi uang versi Java: `multiply`, `add`, `setScale(2, HALF_UP)`,
## `compareTo`, `signum` — **tanpa pembagian**. Karena semua operasi eksak di
## atas bilangan bulat, paritas dengan BigDecimal tercapai tanpa float.
##
## Batas yang diketahui: |coeff| <= int64. Produk eksak yang melewati jangkauan
## int64 (~±9,2e18) memicu `MoneyError`; versi Java memakai BigInt tak terbatas
## tetapi untuk kolom NUMERIC `fond` batas ini jauh di atas nilai nyata.

import std/strutils

type
  RoundingMode* = enum
    ## Mode pembulatan eksplisit (padanan `java.math.RoundingMode`).
    rmUp       ## menjauhi nol
    rmDown     ## menuju nol
    rmCeiling  ## ke arah +tak hingga
    rmFloor    ## ke arah -tak hingga
    rmHalfUp   ## setengah menjauhi nol (satu-satunya yang dipakai fond)
    rmHalfEven ## setengah ke arah genap

  Money* = object
    ## Nilai = `coeff / 10^scale`. Immutable, tanpa float.
    coeff: int64
    scale: int

  MoneyError* = object of ValueError
    ## Teks uang tidak sah, atau hasil hitung melewati jangkauan int64.

proc fail(msg: string) {.noreturn.} =
  raise newException(MoneyError, msg)

# ── aritmetika int64 dengan pemeriksaan jangkauan ───────────────────────────

proc umag(x: int64): uint64 =
  ## Magnitudo |x| sebagai uint64 (aman untuk low(int64)).
  if x < 0: cast[uint64](-(x + 1)) + 1'u64
  else: cast[uint64](x)

proc mulChecked(a, b: int64): int64 =
  if a == 0 or b == 0: return 0
  let negative = (a < 0) xor (b < 0)
  let ma = umag(a)
  let mb = umag(b)
  let limit =
    if negative: uint64(high(int64)) + 1'u64
    else: uint64(high(int64))
  if ma > limit div mb:
    fail("money: perkalian melewati jangkauan int64")
  let prod = ma * mb
  if negative: cast[int64](0'u64 - prod) else: int64(prod)

proc addChecked(a, b: int64): int64 =
  if (b > 0 and a > high(int64) - b) or (b < 0 and a < low(int64) - b):
    fail("money: penjumlahan melewati jangkauan int64")
  a + b

proc subChecked(a, b: int64): int64 =
  if (b > 0 and a < low(int64) + b) or (b < 0 and a > high(int64) + b):
    fail("money: pengurangan melewati jangkauan int64")
  a - b

proc pow10(n: int): int64 =
  ## 10^n. Gagal keras bila n > 18 (di luar jangkauan int64).
  if n < 0: fail("money: pangkat negatif")
  var r = 1'i64
  for _ in 0 ..< n:
    r = mulChecked(r, 10)
  r

proc atScale(a: Money, targetScale: int): int64 =
  ## Koefisien `a` dinaikkan ke `targetScale` (harus >= a.scale).
  if targetScale == a.scale: return a.coeff
  mulChecked(a.coeff, pow10(targetScale - a.scale))

# ── konstruksi & teks ───────────────────────────────────────────────────────

proc moneyFromInt*(i: int64): Money =
  ## Bilangan bulat sebagai uang (skala 0).
  Money(coeff: i, scale: 0)

proc zero*(scale: int = 2): Money =
  ## Nol dengan skala tertentu. `zero(2)` = "0.00" (padanan
  ## `BigDecimal.ZERO.setScale(2, HALF_UP)`).
  Money(coeff: 0, scale: scale)

proc parseMoney*(s: string): Money =
  ## Baca desimal dari teks (mis. numeric Postgres "1234.50"). Skala = jumlah
  ## digit pecahan; "1234.50" != "1234.5" pada skala, tetapi nilainya sama.
  ## Tidak menerima notasi eksponen — DB dan JSON fond tidak memakainya.
  let t = s.strip()
  var i = 0
  if t.len == 0: fail("money: teks kosong")
  var negative = false
  if t[0] == '+' or t[0] == '-':
    negative = t[0] == '-'
    inc i
  var coeff = 0'i64
  var scale = 0
  var seenDigit = false
  var seenDot = false
  while i < t.len:
    let c = t[i]
    if c == '.':
      if seenDot: fail("money: titik desimal ganda")
      seenDot = true
    elif c in {'0' .. '9'}:
      seenDigit = true
      coeff = mulChecked(coeff, 10)
      let d = int64(ord(c) - ord('0'))
      if coeff > high(int64) - d:
        fail("money: angka melewati jangkauan int64")
      coeff = coeff + d
      if seenDot: inc scale
    else:
      fail("money: karakter tak dikenal '" & $c & "'")
    inc i
  if not seenDigit: fail("money: tidak ada digit")
  if negative: coeff = -coeff
  Money(coeff: coeff, scale: scale)

proc toPlainString*(m: Money): string =
  ## Bentuk biasa (bukan notasi ilmiah), skala dipertahankan: "1234.50".
  ## Padanan `BigDecimal.toPlainString()`.
  if m.scale <= 0 and m.coeff == 0:
    return "0"
  let negative = m.coeff < 0
  var digits = $umag(m.coeff)
  if m.scale <= 0:
    return (if negative: "-" else: "") & digits
  while digits.len <= m.scale:
    digits = "0" & digits
  let pointPos = digits.len - m.scale
  (if negative: "-" else: "") & digits[0 ..< pointPos] & "." & digits[pointPos .. ^1]

proc `$`*(m: Money): string =
  m.toPlainString()

proc scaleOf*(m: Money): int =
  ## Jumlah desimal (padanan `BigDecimal.scale()`). Bisa negatif hanya dari input
  ## non-kanonik; operasi fond selalu menghasilkan skala >= 0.
  m.scale

proc precision*(m: Money): int =
  ## Jumlah angka signifikan (padanan `BigDecimal.precision()`; 0 -> 1).
  var u = umag(m.coeff)
  if u == 0: return 1
  result = 0
  while u > 0:
    inc result
    u = u div 10

proc signum*(m: Money): int =
  ## -1 / 0 / 1 (padanan `BigDecimal.signum()`).
  if m.coeff > 0: 1
  elif m.coeff < 0: -1
  else: 0

proc isZero*(m: Money): bool =
  m.coeff == 0

# ── aritmetika eksak ─────────────────────────────────────────────────────────

proc `+`*(a, b: Money): Money =
  ## Eksak; skala hasil = max(skala) (padanan `BigDecimal.add`).
  let sc = max(a.scale, b.scale)
  Money(coeff: addChecked(atScale(a, sc), atScale(b, sc)), scale: sc)

proc `-`*(a, b: Money): Money =
  ## Eksak; skala hasil = max(skala) (padanan `BigDecimal.subtract`).
  let sc = max(a.scale, b.scale)
  Money(coeff: subChecked(atScale(a, sc), atScale(b, sc)), scale: sc)

proc `*`*(a, b: Money): Money =
  ## Eksak; skala hasil = skala(a) + skala(b) (padanan `BigDecimal.multiply`).
  Money(coeff: mulChecked(a.coeff, b.coeff), scale: a.scale + b.scale)

proc setScale*(m: Money, newScale: int, mode: RoundingMode = rmHalfUp): Money =
  ## Bulatkan ke `newScale` dengan mode eksplisit (padanan `BigDecimal.setScale`).
  if newScale >= m.scale:
    if newScale == m.scale: return m
    return Money(coeff: mulChecked(m.coeff, pow10(newScale - m.scale)), scale: newScale)
  let drop = m.scale - newScale
  if drop > 18:
    fail("money: menggeser lebih dari 18 desimal tidak didukung")
  let divisor = pow10(drop)
  let q = m.coeff div divisor
  let r = m.coeff mod divisor
  var outCoeff = q
  if r != 0:
    let sign: int64 = if m.coeff < 0: -1 else: 1
    let twice = 2 * umag(r)
    let roundAway =
      case mode
      of rmUp: true
      of rmDown: false
      of rmCeiling: sign > 0
      of rmFloor: sign < 0
      of rmHalfUp: twice >= uint64(divisor)
      of rmHalfEven: twice > uint64(divisor) or
                     (twice == uint64(divisor) and (abs(q) mod 2 == 1))
    if roundAway:
      outCoeff = addChecked(q, sign)
  Money(coeff: outCoeff, scale: newScale)

proc fitsNumeric*(value: Money, precision, scale: int): bool =
  ## true bila nilai muat kolom NUMERIC(precision, scale) — bulatkan ke `scale`
  ## dulu (seperti Postgres), lalu digit integer tidak boleh melebihi
  ## `precision - scale`. Padanan `InvoiceService.fitsNumeric`.
  ##
  ## Nilai yang terlalu juah untuk dibulatkan (mis. 20 digit) menghasilkan
  ## `false`, bukan `MoneyError`: pemanggilnya sedang memvalidasi input, jadi
  ## jawabannya "tidak muat", bukan proses 500.
  try:
    let rounded = value.setScale(scale, rmHalfUp)
    rounded.precision - scaleOf(rounded) <= precision - scale
  except MoneyError:
    false

# ── perbandingan ─────────────────────────────────────────────────────────────

proc cmp*(a, b: Money): int =
  ## -1 / 0 / 1; mengabaikan skala (padanan `BigDecimal.compareTo`).
  let sc = max(a.scale, b.scale)
  let ca = atScale(a, sc)
  let cb = atScale(b, sc)
  if ca < cb: -1
  elif ca > cb: 1
  else: 0

proc `==`*(a, b: Money): bool = cmp(a, b) == 0
proc `<`*(a, b: Money): bool = cmp(a, b) < 0
proc `<=`*(a, b: Money): bool = cmp(a, b) <= 0
# `>` dan `>=` diturunkan Nim dari `<`/`<=` di atas.

# ── helper tingkat uang (padanan MoneyMath / InvoiceMath, Java) ──────────────

proc toIdr*(amount, exchangeRate: Money): Money =
  ## `MoneyMath.toIdr`: kurs null atau <= 0 dianggap 1 (untuk IDR).
  let rate = if exchangeRate.signum <= 0: moneyFromInt(1) else: exchangeRate
  (amount * rate).setScale(2, rmHalfUp)

proc lineAmount*(quantity, unitPrice: Money): Money =
  ## `InvoiceMath.lineAmount`: quantity * unitPrice, dibulatkan ke 2 desimal.
  (quantity * unitPrice).setScale(2, rmHalfUp)

proc subtotal*(amounts: openArray[Money]): Money =
  ## `InvoiceMath.subtotal`: jumlahkan `amount` lalu bulatkan ke 2 desimal.
  var acc = zero(0) # BigDecimal.ZERO
  for a in amounts:
    acc = acc + a
  acc.setScale(2, rmHalfUp)

proc tax*(subtotal, taxRate: Money): Money =
  ## `InvoiceMath.tax`: 0 bila tarif 0 (non-PKP), selain itu subtotal * tarif.
  if taxRate.signum == 0: return zero(2)
  (subtotal * taxRate).setScale(2, rmHalfUp)

proc total*(subtotal, taxAmount: Money): Money =
  ## `InvoiceMath.total`: subtotal + pajak, dibulatkan ke 2 desimal.
  (subtotal + taxAmount).setScale(2, rmHalfUp)
