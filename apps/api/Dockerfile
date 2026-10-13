# fond-api (Nim) — build multi-stage, dibangun DI VPS seperti project lain
# (tanpa registry), dipanggil `deploy/deploy-vps.sh`.
#
# Konteks build = folder ini:
#
#   cd apps/api && podman build -t localhost/fond-api:local .
#
# Kebutuhan runtime yang khas (dan alasannya):
#   libpq5        — `db_connector` memuat libpq lewat dlopen saat runtime.
#   libssl3 + CA  — `config.nims` menyetel `-d:ssl` (probe https + Telegram);
#                   verifikasi sertifikat aktif, jadi CA store wajib ada.

# ── Stage 1: build ──
FROM docker.io/library/nim:2.2.12 AS build

# libpq-dev: `db_connector` memakai passL -lpq, jadi linker butuh libpq saat
# membangun biner (runtime-nya cukup libpq5).
RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq-dev \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /project
COPY fond.nimble config.nims nim.cfg ./

# Dependensi Nim (nimcrypto, db_connector, ...) dipasang dari fond.nimble.
# `-d` = dependencies only; paketnya sendiri tidak perlu dipasang.
RUN nimble install -d -y

COPY src/ src/
COPY vendor/ vendor/

# `-d:release` + `-d:ssl` (yang terakhir dari config.nims, ikut di-COPY di atas).
# Keluarannya ke build/ sesuai config.nims.
RUN nim c -d:release --hints:off src/fond.nim

# ── Stage 2: runtime ──
FROM docker.io/library/debian:bookworm-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq5 libssl3 ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# User 1001 disamakan dengan unit quadlet (NoNewPrivileges + DropCapability=ALL).
RUN useradd --uid 1001 --create-home --shell /usr/sbin/nologin fond

WORKDIR /app
COPY --from=build /project/build/fond /app/fond

# Migrasi dibakar ke image (parity `quarkus.flyway.migrate-at-start=true`): app
# menjalankan migrasi yang belum tercatat saat start, jadi tidak ada langkah
# manual di deploy. `FOND_MIGRATIONS_DIR` kosong akan MELEWATI migrasi dan
# mencatatnya di log — jangan sampai kosong di image.
COPY db/migration/ /migrations/

ENV FOND_PROFILE=prod \
    PORT=8099 \
    FOND_MIGRATIONS_DIR=/migrations

EXPOSE 8099
USER 1001

# Bentuk exec: PID 1 langsung proses Nim-nya, jadi SIGTERM sampai ke aplikasi.
# (Dockerfile versi Java sempat kena SIGKILL tiap restart karena PID 1 `sh`.)
ENTRYPOINT ["/app/fond"]
