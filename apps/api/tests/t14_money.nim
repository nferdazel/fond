## t14_money.nim — vektor uji `src/money.nim` (N14).
##
## Setiap test diberi nama fungsi Java asalnya. Sumber vektor:
##   apps/api/src/test/java/com/qouver/fond/money/MoneyMathTest.java
##   apps/api/src/test/java/com/qouver/fond/billing/InvoiceMathTest.java
## Nilai harapan disalin apa adanya dari `assertEquals` versi Java.
## offline: no database, no network

import std/unittest

import ../src/money

proc p(s: string): Money =
  parseMoney(s)

suite "MoneyMath.toIdr — vektor MoneyMathTest":

  test "convertsWithRate":
    check $toIdr(p("1000"), p("15000")) == "15000000.00"

  test "nullRateIsOne":
    # Java mengirim null; di sini null diwakili zero (signum 0 -> kurs 1).
    check $toIdr(p("100"), zero(0)) == "100.00"

  test "zeroRateFallsBackToOne":
    check $toIdr(p("100"), zero(2)) == "100.00"

  test "roundsHalfUp":
    check $toIdr(p("100"), p("1.02345")) == "102.35"

suite "InvoiceMath.lineAmount — vektor InvoiceMathTest":

  test "lineAmountMultiplies":
    check $lineAmount(p("2"), p("150")) == "300.00"

  test "lineAmountRoundsHalfUp":
    check $lineAmount(p("3"), p("3.335")) == "10.01" # 10.005 -> HALF_UP

  test "fractionalQuantityRoundsHalfUp":
    check $lineAmount(p("1.5"), p("133333")) == "199999.50"

  test "fractionalQuantityRoundsUpAtHalfCent":
    check $lineAmount(p("2.5"), p("3.333")) == "8.33" # 8.3325

  test "fractionalHoursTimesDerivedRate":
    check $lineAmount(p("3"), p("666666.67")) == "2000000.01"

  test "zeroQuantityGivesZero":
    check $lineAmount(zero(0), p("100")) == "0.00"

  test "largeAmountNoOverflow":
    check $lineAmount(p("1000000000"), p("1000000")) == "1000000000000000.00"

suite "InvoiceMath.subtotal/tax/total — vektor InvoiceMathTest":

  test "subtotalSumsItems":
    check $subtotal([lineAmount(p("1"), p("100")), lineAmount(p("2"), p("50"))]) == "200.00"

  test "subtotalOfManyFractionalLines":
    check $subtotal([
      lineAmount(p("1.5"), p("100000")), # 150000.00
      lineAmount(p("0.25"), p("100000")), # 25000.00
      lineAmount(p("0.1"), p("33333")) # 3333.30
    ]) == "178333.30"

  test "subtotalOfNoItemsIsZero":
    check $subtotal(newSeq[Money]()) == "0.00"

  test "taxZeroWhenNoRate":
    check $tax(p("200"), zero(0)) == "0.00"

  test "taxElevenPercent":
    check $tax(p("200"), p("0.11")) == "22.00"

  test "totalIsSubtotalPlusTax":
    check $total(p("200.00"), p("22.00")) == "222.00"

suite "pembulatan batas (setScale eksplisit)":

  test "x.005 dibulatkan HALF_UP menjauhi nol":
    check $p("1.005").setScale(2) == "1.01"
    check $p("1.004").setScale(2) == "1.00"
    check $p("0.005").setScale(2) == "0.01"

  test "batas HALF_UP pada angka negatif":
    check $p("-1.005").setScale(2) == "-1.01"
    check $p("-1.004").setScale(2) == "-1.00"
    check $p("-0.005").setScale(2) == "-0.01"

  test "nol & skala yang diminta berbeda dari skala alami":
    check $p("0").setScale(2) == "0.00"
    check $p("1.5").setScale(0) == "2"
    check $p("1.5").setScale(4) == "1.5000"
    check $p("-2.5").setScale(0) == "-3"

  test "mode HALF_EVEN":
    check $p("2.5").setScale(0, rmHalfEven) == "2"
    check $p("3.5").setScale(0, rmHalfEven) == "4"
    check $p("2.675").setScale(2, rmHalfEven) == "2.68"
    check $p("2.665").setScale(2, rmHalfEven) == "2.66"

  test "mode UP/DOWN/CEILING/FLOOR":
    check $p("2.5").setScale(0, rmUp) == "3"
    check $p("2.5").setScale(0, rmDown) == "2"
    check $p("-2.5").setScale(0, rmUp) == "-3"
    check $p("-2.5").setScale(0, rmDown) == "-2"
    check $p("-2.5").setScale(0, rmCeiling) == "-2"
    check $p("-2.5").setScale(0, rmFloor) == "-3"

suite "aritmetika eksak (tanpa pembulatan implisit)":

  test "tambah/kurang eksak, skala = max":
    let s = p("0.1") + p("0.2")
    check $s == "0.3"
    check scaleOf(s) == 1
    check $(p("1.50") + p("0.25")) == "1.75"
    check $(p("0.10") - p("0.03")) == "0.07"

  test "kali eksak, skala = jumlah skala":
    let m = p("1.5") * p("2.5")
    check $m == "3.75"
    check scaleOf(m) == 2

  test "nilai negatif & nol":
    check $toIdr(p("-100"), p("1.02345")) == "-102.35"
    check $lineAmount(p("-2"), p("150")) == "-300.00"
    check $(p("0.00") + p("0.00")) == "0.00"
    check $toIdr(p("1000000000"), p("1000000")) == "1000000000000000.00"

suite "bulat-balik teks -> Money -> teks":

  test "skala kanonik dipertahankan":
    for s in ["0.00", "1234.50", "-0.10", "10000000.00", "1", "1.234567",
              "9999999999.99", "-42.00"]:
      check $p(s) == s

  test "skala tidak kanonik tetap apa adanya (toPlainString)":
    check $p("1234.5") == "1234.5"
    check scaleOf(p("1234.5")) == 1
    check scaleOf(p("1234.50")) == 2

  test "perbandingan mengabaikan skala (compareTo)":
    check cmp(p("1234.5"), p("1234.50")) == 0
    check p("1234.5") == p("1234.50")
    check cmp(p("1234.50"), p("1234.51")) == -1
    check p("1234.50") < p("1234.51")
    check p("-1.00") < p("0.00")
    check cmp(zero(2), p("0")) == 0

  test "signum & precision":
    check signum(p("-1.00")) == -1
    check signum(zero(2)) == 0
    check signum(p("0.001")) == 1
    check precision(zero(2)) == 1
    check precision(p("1234.50")) == 6

  test "teks tidak sah -> MoneyError":
    for bad in ["", "abc", "1.2.3", "1,5", "1e3", "-", "."]:
      expect MoneyError:
        discard parseMoney(bad)

suite "fitsNumeric — batas kolom NUMERIC":

  test "nilai muat dan tidak muat":
    # `project.price` NUMERIC(14,2) / `hours` NUMERIC(8,2).
    check fitsNumeric(p("999999999999.99"), 14, 2)
    check not fitsNumeric(p("99999999999999.99"), 14, 2)
    check fitsNumeric(p("999999.99"), 8, 2)
    check not fitsNumeric(p("9999999.99"), 8, 2)
    # Pembulatan ke skala kolom dilakukan dulu, seperti Postgres.
    check fitsNumeric(p("999999999999.994"), 14, 2)

  test "nilai ekstrem menjawab false, bukan MoneyError":
    # Pemanggilnya memvalidasi input. Dulu `setScale(6)` di dalam validasi
    # mengali koefisien 13 digit dengan 10^6, melewati int64, dan rutenya
    # menjawab 500 untuk kurs 9999999999999.
    check not fitsNumeric(p("9999999999999"), 18, 6)
    check fitsNumeric(p("999999999999.999999"), 18, 6)
