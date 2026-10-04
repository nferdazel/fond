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
    implementation("io.quarkus:quarkus-jooq")
    implementation("io.quarkus:quarkus-jdbc-postgresql")
    implementation("io.quarkus:quarkus-flyway")

    // --- Security (auth multi-user) ---
    implementation("io.quarkus:quarkus-security")
    implementation("io.quarkus:quarkus-elytron-security-properties-file") // sementara; ganti ke DB-backed
    implementation("io.quarkus:quarkus-oidc")                              // opsional: SSO
    implementation("io.quarkus:quarkus-smallrye-jwt")                      // token

    // --- PDF (invoice) ---
    implementation("com.github.librepdf:openpdf:1.3.39")

    // --- Template server-rendered (halaman minimal, bila perlu) ---
    implementation("io.quarkus:quarkus-qute")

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
