package com.qouver.fond.auth;

import io.quarkus.elytron.security.common.BcryptUtil;

/**
 * Hashing & verifikasi password (bcrypt via BcryptUtil Quarkus).
 *
 * Memakai BcryptUtil bawaan Quarkus (bukan library pihak ketiga) agar
 * teruji untuk GraalVM native image dan tidak menambah dependency eksternal.
 */
public final class PasswordHasher {

    private PasswordHasher() {
    }

    public static String hash(String plain) {
        if (plain == null || plain.isBlank()) {
            throw new IllegalArgumentException("password kosong");
        }
        return BcryptUtil.bcryptHash(plain);
    }

    public static boolean verify(String plain, String hash) {
        if (plain == null || hash == null) {
            return false;
        }
        try {
            return BcryptUtil.matches(plain, hash);
        } catch (RuntimeException e) {
            // Hash tidak valid/korup → anggap gagal, jangan mencrash request.
            return false;
        }
    }
}
