plugins {
    java
    id("io.quarkus") version "3.15.1"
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

    // --- Database: jOOQ + PostgreSQL + Flyway ---
    // jOOQ dipakai tanpa codegen: query ditulis via DSL (DSLContext).
    // Codegen dari skema belum disiapkan (API plugin belum divalidasi di CI);
    // lihat BACKLOG A1. Menambahkannya kelak tidak mengubah kode domain.
    implementation("io.quarkus:quarkus-jooq")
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
