## Utilitas teks kecil yang dipakai lebih dari satu modul.

import std/unicode

proc javaLen*(s: string): int =
  ## Panjang ala `String.length()` Java = jumlah satuan kode **UTF-16**.
  ##
  ## Dipakai batas `@Size` Hibernate Validator supaya perilakunya sama: 200 huruf
  ## non-ASCII (mis. 'é', 2 byte di UTF-8) tetap diterima, sedangkan emoji
  ## dihitung 2 (surrogate pair) — sama seperti Java, dan berbeda dari
  ## `runeLen` (code point) maupun `.len` (byte UTF-8).
  for r in s.runes:
    result += (if int(r) > 0xFFFF: 2 else: 1)
