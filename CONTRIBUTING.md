# Kontribusi: fond

Repo satu orang, tapi standarnya tetap.

## Alur

Repo ini dikerjakan solo: commit langsung ke `main`, lalu push saat diminta.
CI (`.github/workflows/ci.yml`) berjalan pada setiap push dan **hanya menjalankan
test**, bukan build/deploy. Deploy dipicu webhook setelah push.

1. Commit kecil & fokus (micro-commit). Pesan jelas.
2. Verifikasi hijau (lihat bawah) sebelum push.
3. Push ke `main`.

Bila kelak ada kontributor lain: buat branch, PR ke `main`, CI harus hijau.

## Aturan kode

- **API (Nim)**: `nim c src/fond.nim` bersih, lalu `nimble test` hijau (butuh
  PostgreSQL lokal; daftar DB per modul di `apps/api/AGENTS.md` §9). SQL hanya di
  repository.
- **Kontrak HTTP**: `./task diff --fresh` hijau (`54 entri, 0 beda`). Perintah itu
  sendiri yang me-reset DB harness, menyalakan binary, dan mematikannya lagi;
  CI menjalankannya di job `contract` pada setiap push dan pull request, jadi
  regresi kontrak memerahkan `Gate`. Detail env dan cara kerjanya:
  `apps/api/tests/harness/README.md`.
- **Web (Svelte/TS)**: `pnpm install --frozen-lockfile`, lalu `pnpm run check`,
  `pnpm test`, `pnpm run build`, dan `pnpm run format:check` hijau. TypeScript strict.
- **Jangan commit** secret, `.env` asli, atau artefak build.
- **Skema DB**: perubahan lewat file migrasi baru
  (`apps/api/db/migration/V<n>__...sql`), bukan edit migrasi lama.

## Commit

Pesan dalam bahasa Indonesia atau Inggris, konsisten. Contoh:
`feat(billing): tambah generator nomor invoice`
`fix(api): perbaiki urutan margin PDF invoice`
