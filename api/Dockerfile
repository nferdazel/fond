# fond-api — build JVM (bukan native).
# Dibangun DI VPS via deploy-vps.sh (pola sama dengan cbs/sds): tanpa registry.
# Dua optimasi diterapkan:
#   1. AppCDS (Class Data Sharing) — diaktifkan di application.properties;
#      Quarkus men-generate archive saat build untuk mempercepat startup.
#   2. JVM tuning di runtime — batasi heap & GC kecil (lihat JAVA_OPTS).

# ── Stage 1: build ──
# Nama image LENGKAP (docker.io/...) agar tidak ambigu saat build tanpa TTY
# (webhook). Tanpa prefix, podman menolak lewat "short-name resolution".
FROM docker.io/library/gradle:8.10-jdk21 AS build
WORKDIR /project
COPY settings.gradle.kts build.gradle.kts gradle.properties ./
# Cache dependency layer
RUN gradle dependencies --no-daemon || true
COPY src/ src/
# `-x test` (Gradle) untuk melewati test — BUKAN `-DskipTests` (itu proyekti
# sistem Maven, diabaikan Gradle). Test dijalankan di CI, bukan saat build image.
RUN gradle build -x test --no-daemon

# ── Stage 2: runtime ──
FROM docker.io/library/eclipse-temurin:21-jre
WORKDIR /deployments

# Quarkus fast-jar: quarkus-app/ berisi app + lib.
COPY --from=build /project/build/quarkus-app/ /deployments/

# JVM tuning untuk VPS kecil:
#   -XX:MaxRAMPercentage     : pakai sebagian memori container, bukan seluruh host
#   -XX:+UseSerialGC         : GC ringan, hemat CPU untuk service traffic rendah
#   -XX:TieredStopAtLevel=1  : startup lebih cepat (kurangi JIT agresif)
#   -Xshare:auto             : pakai CDS archive BILA ADA; jika tidak ada, JVM tetap
#                              jalan (penting: tanpa 'auto', archive yang hilang =
#                              JVM gagal start)
#   -XX:SharedArchiveFile    : lokasi archive CDS hasil build Quarkus
# ⚠️ Nama/letak archive (`app-cds.jsa`) HARUS diverifikasi setelah build pertama:
#    lihat isi /deployments/ di image. Quarkus menaruh CDS di dalam quarkus-app/.
#    Jika nama berbeda, sesuaikan path ini. (Belum bisa diuji di mesin pengembangan.)
ENV JAVA_OPTS="-XX:MaxRAMPercentage=50 -XX:+UseSerialGC -XX:TieredStopAtLevel=1 -Xshare:auto -XX:SharedArchiveFile=/deployments/app-cds.jsa -Djava.util.logging.manager=org.jboss.logmanager.LogManager"

EXPOSE 8099
ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar /deployments/quarkus-run.jar"]
