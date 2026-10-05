plugins {
    java
    id("io.quarkus") version "3.15.1"
    // jOOQ codegen: men-generate kelas dari skema SQL (tanpa DB hidup).
    id("nu.studer.jooq") version "10.2.1"
}

group = "com.qouver"
version = "0.1.0"

repositories {
    mavenCentral()
}

val quarkusPlatformGroupId = "io.quarkus.platform"
val quarkusPlatformArtifactId = "quarkus-bom"
val quarkusPlatformVersion = "3.15.1"
val jooqVersion = "3.19.15"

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

    // --- jOOQ codegen (generate dari migration SQL; tanpa DB) ---
    jooqGenerator("org.jooq:jooq-meta:$jooqVersion")
    jooqGenerator("org.jooq:jooq-codegen:$jooqVersion")
    jooqGenerator("org.jooq:jooq-meta-extensions:$jooqVersion")
    jooqGenerator("org.postgresql:postgresql:42.7.4")

    // --- Security ---
    // Untuk Fase 1: session/DB-backed auth ditambahkan saat modul auth dikerjakan.
    // Hanya paket dasar; JANGAN tambah OIDC/JWT sebelum benar-benar dipakai
    // (menambah konfigurasi wajib & membebani native build).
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

// ── jOOQ codegen dari SQL migration (DDLDatabase, tanpa koneksi DB) ──
// DDLDatabase membaca file DDL (Flyway migration) dan men-generate kelas jOOQ.
// Tidak butuh PostgreSQL hidup saat build — aman untuk CI.
jooq {
    version.set(jooqVersion)
    configurations {
        create("main") {
            generateSchemaSourceOnCompilation.set(false)
            generationTool {
                logging.set(org.jooq.meta.jaxb.Logging.WARN)
                // Tak dipakai di mode DDLDatabase, tapi wajib diisi oleh plugin.
                jdbc {
                    driver.set("org.postgresql.Driver")
                    url.set("jdbc:postgresql://localhost:5432/unused")
                    user.set("unused")
                    password.set("unused")
                }
                generator {
                    name.set("org.jooq.codegen.JavaGenerator")
                    database {
                        name.set("org.jooq.meta.extensions.ddl.DDLDatabase")
                        properties {
                            property {
                                key.set("scripts")
                                // Baca SEMUA migration (urutan semantik V1, V2, ...).
                                value.set("src/main/resources/db/migration/*.sql")
                            }
                            property {
                                key.set("dialect")
                                value.set("POSTGRES")
                            }
                            property {
                                key.set("sort")
                                value.set("semantic")
                            }
                        }
                    }
                    target {
                        packageName.set("com.qouver.fond.jooq")
                        directory.set("build/generated-sources/jooq")
                    }
                }
            }
        }
    }
}

// jOOQ codegen menghasilkan sumber; pastikan ikut dikompilasi.
sourceSets {
    main {
        java {
            srcDir("build/generated-sources/jooq")
        }
    }
}


tasks.test {
    systemProperty("java.util.logging.manager", "org.jboss.logmanager.LogManager")
}

