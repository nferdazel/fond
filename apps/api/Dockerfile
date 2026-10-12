# fond-api — build JVM (bukan native).
# Dibangun DI VPS via deploy-vps.sh (pola sama dengan cbs/sds): tanpa registry.
# Satu optimasi diterapkan:
#   1. JVM tuning di runtime — batasi heap & GC kecil (lihat JAVA_OPTS).
# AppCDS sengaja TIDAK dipakai: lihat catatan di blok JAVA_OPTS.

# ── Stage 1: build ──
# Nama image LENGKAP (docker.io/...) agar tidak ambigu saat build tanpa TTY
# (webhook). Tanpa prefix, podman menolak lewat "short-name resolution".
FROM docker.io/library/gradle:8.10-jdk21@sha256:963d59f7f22767da4efbcf46b661361b61af5fb88b0309da1071c4234c647eba AS build
WORKDIR /project
COPY settings.gradle.kts build.gradle.kts gradle.properties ./
# Cache dependency layer
RUN gradle dependencies --no-daemon || true
COPY src/ src/
# `-x test` (Gradle) untuk melewati test — BUKAN `-DskipTests` (itu proyekti
# sistem Maven, diabaikan Gradle). Test dijalankan di CI, bukan saat build image.
# `-PskipSpotless`: lint/format dicek di CI; konteks build tak punya git repo
# (ratchetFrom butuh itu) dan build image tak perlu memformat.
RUN gradle build -x test -PskipSpotless --no-daemon

# ── Stage 2: runtime ──
FROM docker.io/library/eclipse-temurin:21-jre@sha256:cff19e6215689161eb6162c11b86b0c60ddf802164f2eaf48d570f8fb79a36c5
WORKDIR /deployments

# Quarkus fast-jar: quarkus-app/ berisi app + lib.
COPY --from=build /project/build/quarkus-app/ /deployments/

# JVM tuning untuk VPS kecil:
#   -XX:MaxRAMPercentage     : pakai sebagian memori container, bukan seluruh host
#   -XX:+UseSerialGC         : GC ringan, hemat CPU untuk service traffic rendah
#   -XX:TieredStopAtLevel=1  : startup lebih cepat (kurangi JIT agresif)
#
# AppCDS TIDAK DIPAKAI (diputuskan 2026-10-12, setelah diuji). Quarkus bisa
# membuat archive CDS saat build, tetapi di layout Docker ini archive-nya selalu
# ditolak JVM. Tiga mode kegagalan terbukti saat diuji:
#   (1) build JDK 21.0.5 vs runtime Temurin 21.0.12.1
#       -> "The shared archive file was created by a different version or build of HotSpot"
#   (2) JVM disamakan ke 21.0.12.1, runtime pakai image JRE
#       -> "static archive header checksum verification failed" (base archive JDK != JRE)
#   (3) runtime pakai image JDK yang sama
#       -> "quarkus-run.jar timestamp has changed" (mtime jar berubah saat COPY)
# Perbaikan yang benar butuh opsi `use-container` Quarkus (menjalankan container
# saat build = podman di dalam podman, tidak tersedia di VPS) atau menyiasati
# mtime. Untungnya hanya sekitar 0,3-0,4 detik startup, dan service ini jarang
# restart. Kalau nanti mau diaktifkan lagi: ukur untungnya dulu, jangan asal
# nyalakan (flag `-Xshare:auto` membuat kegagalan terlihat "diam").
ENV JAVA_OPTS="-XX:MaxRAMPercentage=50 -XX:+UseSerialGC -XX:TieredStopAtLevel=1 -Djava.util.logging.manager=org.jboss.logmanager.LogManager"

EXPOSE 8099
# `exec`: PID 1 harus Java, bukan `sh`. Tanpa `exec`, shell menjadi PID 1 dan
# TIDAK meneruskan SIGTERM ke JVM, sehingga tiap restart berakhir SIGKILL
# ("StopSignal SIGTERM failed to stop container ... resorting to SIGKILL") dan
# service berstatus Failed dengan restart ~14 detik.
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /deployments/quarkus-run.jar"]
