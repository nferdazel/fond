package com.qouver.fond.auth;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;

class SessionTokensTest {

    @Test
    void generatedTokensDiffer() {
        assertNotEquals(SessionTokens.generate(), SessionTokens.generate());
    }

    @Test
    void hashIsStable() {
        String token = "abc123";
        assertEquals(SessionTokens.hash(token), SessionTokens.hash(token));
    }

    @Test
    void hashDiffersFromToken() {
        String token = SessionTokens.generate();
        assertNotEquals(token, SessionTokens.hash(token));
    }
}
