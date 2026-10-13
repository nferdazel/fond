## Format waktu untuk JSON — satu tempat, dipakai billing, freelance, dan monitor.
##
## Bentuk yang dituju: `OffsetDateTime.toString()` Java (parity Jackson), yaitu
## ISO-8601 UTC dengan pecahan detik hanya bila bermakna: 0, 3, atau 6 digit.
## Baris dengan pecahan berakhiran nol (±10%) dulu ditulis 6 digit oleh modul
## freelance/monitor sementara billing sudah memangkasnya — satu API, dua bentuk
## (audit A-09), dan harness tidak menangkapnya karena `createdAt` dinormalisasi.

proc tsSql*(kolom: string): string =
  ## Ekspresi SQL untuk kolom waktu: konversi ke UTC TANPA `Z` dan tanpa
  ## pemangkasan, supaya `formatTimestamp` yang menentukan pecahannya.
  ## `AT TIME ZONE 'UTC'` dipakai supaya bentuknya tidak bergantung pada TimeZone
  ## sesi Postgres (dev Asia/Jakarta, produksi UTC).
  "to_char(" & kolom & " AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US')"

proc formatTimestamp*(ts: string): string =
  ## Ubah keluaran `tsSql` ke bentuk ISO-8601 ala `OffsetDateTime.toString()`:
  ## pecahan hanya 0/3/6 digit (kelompok yang bermakna), sisanya dipangkas.
  let dot = ts.find('.')
  if dot < 0:
    return ts & "Z"
  var frac = ts[dot + 1 .. ^1]
  var n = frac.len
  while n > 0 and frac[n - 1] == '0':
    dec n
  frac.setLen(n)
  if frac.len == 0:
    return ts[0 ..< dot] & "Z"
  let width = if frac.len <= 3: 3 else: 6
  while frac.len < width:
    frac.add '0'
  ts[0 ..< dot] & "." & frac & "Z"
