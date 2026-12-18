# fond-api (Nim) — image multi-stage, dibangun DI CI (GitHub Actions) dan
# ditandatangani; host hanya menarik `ghcr.io/nferdazel/fond-api:sha-<7>`.
#
# Konteks build = folder ini (CI: `context: apps/api`):
#
#   cd apps/api && podman build -t localhost/fond-api:local .   # build lokal
#
# Kebutuhan runtime yang khas (dan alasannya):
#   libpq5        — `db_connector` memuat libpq lewat dlopen saat runtime.
#   libssl3 + CA  — `config.nims` menyetel `-d:ssl` (probe https + Telegram);
#                   verifikasi sertifikat aktif, jadi CA store wajib ada.

# ── Stage 1: build ──
# Toolchain dari tarball resmi nim-lang.org, bukan image `library/nim`: tag `library/nim:2.4.0`
# belum terbit (terakhir 2.2.12) padahal `fond.nimble` dan CI sudah memakai 2.4.0. sha256
# dipublikasikan nim-lang.org sebagai `<berkas>.sha256`; tanpa pemeriksaan itu unduhan toolchain
# menjadi titik masuk supply chain.
# Base image dikunci tag + digest: tag memberi tahu Debian apa ini, digest
# menentukan byte-nya. Jadi `bookworm-slim` yang di-retag di hulu (atau tag yang
# diambil alih) tidak bisa mengubah build ini tanpa commit di sini. Kedua stage
# memakai digest yang sama dan harus bergerak bersama.
FROM docker.io/library/debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS build

ARG NIM_VERSION=2.4.0
ARG NIM_SHA256=23c1c83d9031c498a2b3ad0bce153b8905710d04eb5922cf8ebd8f9d12125743

# libpq-dev: `db_connector` memakai passL -lpq, jadi linker butuh libpq saat
# membangun biner (runtime-nya cukup libpq5). build-essential/curl/xz: prasyarat tarball Nim.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl xz-utils build-essential libpq-dev git \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL "https://nim-lang.org/download/nim-${NIM_VERSION}-linux_x64.tar.xz" -o /tmp/nim.tar.xz \
 && echo "${NIM_SHA256}  /tmp/nim.tar.xz" | sha256sum -c - \
 && mkdir -p /opt/nim \
 && tar -xJf /tmp/nim.tar.xz -C /opt/nim --strip-components=1 \
 && rm -f /tmp/nim.tar.xz
ENV PATH="/opt/nim/bin:${PATH}"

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
FROM docker.io/library/debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS runtime

# Upgrade dulu, baru pasang: digest mengunci byte image, bukan isi arsip Debian.
# bookworm-slim yang di-pin tanggal 24 Nov 2026 masih membawa libpam, libzstd1
# dan zlib1g sebelum perbaikan HIGH-nya masuk bookworm-security, jadi gerbang
# trivy menolak image karena paket yang tidak pernah muncul di source repo ini.
RUN apt-get update \
 && apt-get upgrade -y \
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
# (Versi lama sempat kena SIGKILL tiap restart karena PID 1 adalah `sh`.)
ENTRYPOINT ["/app/fond"]
