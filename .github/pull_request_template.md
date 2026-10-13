## Ringkasan

<!-- Apa yang berubah dan kenapa. -->

## Checklist

- [ ] CI hijau — API: `./gradlew spotlessCheck` + `./gradlew test`
- [ ] CI hijau — Web: `npm ci` + `npm run check` + `npm run format:check` + `npm test` + `npm run build`
- [ ] Tidak ada secret di diff
- [ ] Perubahan skema lewat file migrasi baru (`apps/api/db/migration/V<n>__...sql`), bukan edit yang lama
- [ ] `BACKLOG.md` diperbarui bila menutup/membuka item
