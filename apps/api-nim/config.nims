switch("outdir", "build")

# TLS untuk probe health layanan (dan nanti notifier Telegram), parity Java yang
# memakai HttpClient dengan verifikasi sertifikat. Tanpa ini `newContext` tidak
# ada sama sekali. Saat runtime butuh libssl + CA store (catatan untuk image).
switch("define", "ssl")
