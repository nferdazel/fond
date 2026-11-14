## Ringkasan

<!-- Apa yang berubah dan kenapa. -->

## Checklist

- [ ] CI hijau — API: `./task check:api` + `./task test:api` + `./task build:api`
- [ ] CI hijau — Web: `pnpm install --frozen-lockfile` + `pnpm run check` + `pnpm run format:check` + `pnpm test` + `pnpm run build`
- [ ] Tidak ada secret di diff
- [ ] Perubahan skema lewat file migrasi baru (`apps/api/db/migration/V<n>__...sql`), bukan edit yang lama
- [ ] `BACKLOG.md` diperbarui bila menutup/membuka item
