## Pembaca badan JSON datar yang MEMPERTAHANKAN teks angka apa adanya.
##
## `std/json` menyimpan angka sebagai int/float; untuk `project.price`/`hours`
## itu berarti uang melewati float64 — melanggar D-03. Objek JSON datar di sini
## diurai sendiri supaya leksem angka asli (mis. "1234.56") bisa diteruskan ke
## `money.parseMoney` dan ke kolom `numeric` tanpa perantara float.
##
## Batasan: hanya objek datar. Nilai bersarang dikenali batasnya (agar objek
## atau array tidak memotong parsing) tetapi tidak diurai lebih jauh. Itu cukup
## untuk input klien & project; invoice (punya array item) tidak memakainya.

import std/[json, options, tables]

type
  RawObject* = object
    values*: OrderedTable[string, string]
      ## key -> teks nilai APA ADANYA (string menyertakan tanda kutipnya).

proc skipWs(s: string, i: var int) =
  while i < s.len and s[i] in {' ', '\t', '\n', '\r'}:
    inc i

proc readString(s: string, i: var int): Option[string] =
  ## `i` menunjuk tanda kutip pembuka; setelah sukses bergeser melewati penutup.
  ## Isi string dibuka escape-nya lewat `std/json`.
  if i >= s.len or s[i] != '"':
    return none(string)
  inc i
  var j = i
  while j < s.len:
    if s[j] == '\\':
      j += 2
      continue
    if s[j] == '"':
      let raw = s[i ..< j]
      i = j + 1
      try:
        return some(parseJson("\"" & raw & "\"").getStr)
      except CatchableError:
        return none(string)
    inc j
  none(string)

proc isNumberToken(s: string): bool =
  ## Angka sesuai tata bahasa JSON (RFC 8259):
  ## `-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?`.
  if s.len == 0:
    return false
  var i = 0
  if s[i] == '-':
    inc i
  if i >= s.len or s[i] notin {'0' .. '9'}:
    return false
  if s[i] == '0':
    inc i
  else:
    while i < s.len and s[i] in {'0' .. '9'}:
      inc i
  if i < s.len and s[i] == '.':
    inc i
    if i >= s.len or s[i] notin {'0' .. '9'}:
      return false
    while i < s.len and s[i] in {'0' .. '9'}:
      inc i
  if i < s.len and s[i] in {'e', 'E'}:
    inc i
    if i < s.len and s[i] in {'+', '-'}:
      inc i
    if i >= s.len or s[i] notin {'0' .. '9'}:
      return false
    while i < s.len and s[i] in {'0' .. '9'}:
      inc i
  i == s.len

proc skipValue(s: string, i: var int): bool =
  ## Maju melewati tepat satu nilai JSON; `i` berakhir di posisi setelah nilai.
  if i >= s.len:
    return false
  case s[i]
  of '"':
    inc i
    while i < s.len:
      if s[i] == '\\':
        i += 2
        continue
      if s[i] == '"':
        inc i
        return true
      inc i
    false
  of '{', '[':
    var depth = 0
    var inStr = false
    while i < s.len:
      let c = s[i]
      if inStr:
        if c == '\\':
          inc i
        elif c == '"':
          inStr = false
      else:
        case c
        of '"': inStr = true
        of '{', '[': inc depth
        of '}', ']':
          dec depth
          if depth == 0:
            inc i
            return true
        else: discard
      inc i
    false
  else:
    # angka / true / false / null: berhenti di pemisah atau spasi. Wajib
    # memakan minimal satu karakter — nilai kosong bukan JSON yang sah.
    let start = i
    while i < s.len and s[i] notin {',', '}', ']', ' ', '\t', '\n', '\r'}:
      inc i
    if i == start:
      return false
    # Ketat: hanya literal JSON yang sah. Rentetan seperti `truex`/`@#$` dulu
    # lolos dan field-nya jadi default diam-diam, padahal Jackson menjawab 400.
    let token = s[start ..< i]
    token in ["true", "false", "null"] or isNumberToken(token)

proc parseRawObject*(body: string): Option[RawObject] =
  ## Urai objek JSON datar. `none` bila badan bukan objek JSON yang utuh.
  var i = 0
  skipWs(body, i)
  if i >= body.len or body[i] != '{':
    return none(RawObject)
  inc i
  var obj = RawObject(values: initOrderedTable[string, string]())
  skipWs(body, i)
  if i < body.len and body[i] == '}':
    inc i
    skipWs(body, i)
    return if i == body.len: some(obj) else: none(RawObject)
  while true:
    skipWs(body, i)
    let key = readString(body, i)
    if key.isNone:
      return none(RawObject)
    skipWs(body, i)
    if i >= body.len or body[i] != ':':
      return none(RawObject)
    inc i
    skipWs(body, i)
    let vstart = i
    if not skipValue(body, i):
      return none(RawObject)
    obj.values[key.get] = body[vstart ..< i]
    skipWs(body, i)
    if i < body.len and body[i] == ',':
      inc i
      continue
    break
  if i >= body.len or body[i] != '}':
    return none(RawObject)
  inc i
  skipWs(body, i)
  if i != body.len:
    return none(RawObject)
  some(obj)

proc rawValue*(o: RawObject, key: string): Option[string] =
  ## Teks nilai mentah (string menyertakan kutip). `none` bila kunci tak ada.
  if o.values.hasKey(key): some(o.values[key]) else: none(string)

proc strValue*(o: RawObject, key: string): Option[string] =
  ## Nilai string yang sudah dibuka kutipnya. Skalar non-string di-coerce ke
  ## teksnya ala Jackson — `{"name":123}` → "123", `true` → "true" — sedangkan
  ## `null`, objek, dan array → `none` (field dianggap absen). `none` juga bila
  ## kuncinya tak ada.
  ##
  ## Koersi ini TIDAK melonggarkan parser: token JSON tak sah (`truex`, `@#$`,
  ## `12.3.4`) sudah ditolak `parseRawObject` (A-33) sebelum sampai di sini, jadi
  ## teks yang tersimpan pasti angka/`true`/`false`/`null` yang sah.
  if not o.values.hasKey(key):
    return none(string)
  let v = o.values[key]
  if v.len == 0:
    return none(string)
  if v[0] == '"':
    try:
      return some(parseJson(v).getStr)
    except CatchableError:
      return none(string)
  if v == "null" or v[0] == '{' or v[0] == '[':
    return none(string)
  some(v)

proc isNull*(o: RawObject, key: string): bool =
  o.values.hasKey(key) and o.values[key] == "null"
