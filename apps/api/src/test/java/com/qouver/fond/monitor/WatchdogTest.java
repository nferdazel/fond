package com.qouver.fond.monitor;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;

import java.util.Optional;
import org.junit.jupiter.api.Test;

/**
 * Test no-op Watchdog (JUnit murni, tanpa Quarkus/DB/network).
 *
 * Kontrak: bila URL kosong/kosong-spasi, ping harus diam (tidak melempar,
 * tidak mengirim HTTP).
 */
class WatchdogTest {

    @Test
    void pingIsNoOpWhenUrlEmpty() {
        Watchdog w = new Watchdog();
        w.url = Optional.empty();
        assertDoesNotThrow(w::ping);
    }

    @Test
    void pingIsNoOpWhenUrlBlank() {
        Watchdog w = new Watchdog();
        w.url = Optional.of("   ");
        assertDoesNotThrow(w::ping);
    }
}
