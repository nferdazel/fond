## Satu `SslContext` untuk seluruh proses — dipakai semua klien HTTPS: probe
## monitor (`monitor/httpx.nim`), halaman Server (`server/probe.nim`), notifikasi
## Telegram, dan ping watchdog.
##
## **Kenapa singleton.** `newContext()` memuat CA store dan di stdlib hanya
## `destroyContext` yang memanggil `SSL_CTX_free`; `SslContext` tidak punya
## `=destroy`, jadi GC tidak membebaskannya. Membuat context per permintaan
## = **bocor ±0,6 MB tiap probe HTTPS** (terukur di produksi: RSS 2,1 GB dalam
## 56 menit, host tinggal 108 MB bebas — lihat `AUDIT_API.local.md` A-01).
##
## Context ini hidup selama proses dan sengaja tidak di-`destroyContext`:
## jumlahnya satu, jadi tidak tumbuh, dan OS membebaskannya saat proses berhenti.
## OpenSSL mengizinkan banyak koneksi berbagi satu `SSL_CTX` (context hanya dibaca
## setelah dibuat), dan proses ini single-thread — tidak ada yang perlu dikunci.

import std/net

var sekali: SslContext

proc tlsContext*(): SslContext =
  ## Context TLS proses, dibuat sekali saat pertama dipakai.
  {.cast(gcsafe).}:
    if sekali.isNil:
      sekali = newContext()
    result = sekali
