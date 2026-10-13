plugins {
    java
    id("io.quarkus") version "3.15.1"
    id("com.diffplug.spotless") version "8.10.4"
}

group = "com.qouver"
version = "0.1.0"

repositories {
    mavenCentral()
}

val quarkusPlatformGroupId = "io.quarkus.platform"
val quarkusPlatformArtifactId = "quarkus-bom"
val quarkusPlatformVersion = "3.15.1"

dependencies {
    implementation(enforcedPlatform("$quarkusPlatformGroupId:$quarkusPlatformArtifactId:$quarkusPlatformVersion"))

    // --- Core ---
    implementation("io.quarkus:quarkus-rest-jackson")           // REST + JSON
    implementation("io.quarkus:quarkus-hibernate-validator")    // validasi input
    implementation("io.quarkus:quarkus-smallrye-health")        // /q/health
    implementation("io.quarkus:quarkus-smallrye-openapi")       // /q/openapi (dev)
    implementation("io.quarkus:quarkus-scheduler")              // cek monitor berkala

    // --- Database: jOOQ + PostgreSQL + Flyway ---
    // jOOQ ada di Quarkiverse (BUKAN core Quarkus): io.quarkiverse.jooq:quarkus-jooq.
    // Versi 2.x untuk Quarkus 3.x. Jika resolusi gagal, cek versi yang cocok:
    // https://github.com/quarkiverse/quarkus-jooq
    // Dipakai tanpa codegen: query via DSLContext (lihat BACKLOG A1).
    implementation("io.quarkiverse.jooq:quarkus-jooq:2.1.0")
    implementation("io.quarkus:quarkus-jdbc-postgresql")
    implementation("io.quarkus:quarkus-flyway")

    // --- Security ---
    // Untuk Fase 1: session/DB-backed auth ditambahkan saat modul auth dikerjakan.
    // Hanya paket dasar; JANGAN tambah OIDC/JWT sebelum benar-benar dipakai
    // (menambah konfigurasi wajib & membebani build).
    implementation("io.quarkus:quarkus-security")
    // BcryptUtil (hash password) — bagian dari Quarkus, teruji untuk native.
    implementation("io.quarkus:quarkus-elytron-security-common")

    // --- PDF (invoice) ---
    implementation("com.github.librepdf:openpdf:1.3.39")

    // --- Test ---
    testImplementation("io.quarkus:quarkus-junit5")
    testImplementation("io.rest-assured:rest-assured")
}

java {
    toolchain {
        languageVersion.set(JavaLanguageVersion.of(21))
    }
}

tasks.test {
    systemProperty("java.util.logging.manager", "org.jboss.logmanager.LogManager")
}

// Format Java otomatis (F28). Ratchet: hanya file yang berubah vs origin/main
// yang diformat/dicek, sehingga commit lama tidak di-reformat massal.
//
// Build image Docker TIDAK punya git repo (hanya source yang di-COPY) sehingga
// `ratchetFrom` gagal. Lint/format bukan tugas build image (itu tugas CI),
// jadi lewati dengan `-PskipSpotless`.
if (!project.hasProperty("skipSpotless")) {
    spotless {
        ratchetFrom("origin/main")
        java {
            palantirJavaFormat("2.102.0")
            removeUnusedImports()
            trimTrailingWhitespace()
            endWithNewline()
        }
    }
}
