# Native image build untuk fond-api.
# Build ini BERAT (GraalVM) — jalankan di CI, JANGAN di VPS.
# Hasil: image kecil, startup cepat, RAM rendah.

# ── Stage 1: build native ──
# Pakai gradle image untuk copy binary gradle (tanpa wrapper, agar repo rapi).
FROM gradle:8.10-jdk21 AS gradle-dist
FROM quay.io/quarkus/ubi-quarkus-mandrel-builder-image:jdk-21 AS build
USER root
COPY --from=gradle-dist /opt/gradle /opt/gradle
ENV PATH="/opt/gradle/bin:${PATH}"
WORKDIR /project

# Cache dependensi dulu (layer lebih stabil)
COPY --chown=quarkus:quarkus settings.gradle.kts build.gradle.kts gradle.properties ./
USER quarkus
RUN gradle dependencies --no-daemon || true

# Source
COPY --chown=quarkus:quarkus src/ src/
RUN gradle build -Dquarkus.native.enabled=true -DskipTests --no-daemon

# ── Stage 2: runtime minimal ──
FROM quay.io/quarkus/quarkus-micro-image:2.0
WORKDIR /work/
COPY --from=build /project/build/*-runner /work/application
RUN chmod 775 /work/application
EXPOSE 8099
USER 1001
ENTRYPOINT ["/work/application", "-Dquarkus.http.host=0.0.0.0"]
