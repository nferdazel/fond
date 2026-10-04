package com.qouver.fond.auth;

import at.favre.lib.crypto.bcrypt.BCrypt;

/**
 * Hashing & verifikasi password (bcrypt).
 *
 * Cost 12: kompromi wajar antara keamanan dan waktu verifikasi di VPS kecil.
 */
public final class PasswordHasher {

    private static final int COST = 12;

    private PasswordHasher() {
    }

    public static String hash(String plain) {
        if (plain == null || plain.isBlank()) {
            throw new IllegalArgumentException("password kosong");
        }
        return BCrypt.withDefaults().hashToString(COST, plain.toCharArray());
    }

    public static boolean verify(String plain, String hash) {
        if (plain == null || hash == null) {
            return false;
        }
        return BCrypt.verifyer().verify(plain.toCharArray(), hash).verified;
    }
}
