package com.qouver.fond.auth;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class PasswordHasherTest {

    @Test
    void hashThenVerifySucceeds() {
        String hash = PasswordHasher.hash("rahasia-kuat");
        assertTrue(PasswordHasher.verify("rahasia-kuat", hash));
    }

    @Test
    void wrongPasswordFails() {
        String hash = PasswordHasher.hash("rahasia-kuat");
        assertFalse(PasswordHasher.verify("salah", hash));
    }

    @Test
    void samePasswordProducesDifferentHashes() {
        // bcrypt memakai salt acak → dua hash berbeda.
        assertNotEquals(PasswordHasher.hash("x"), PasswordHasher.hash("x"));
    }
}
