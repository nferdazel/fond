package com.qouver.fond.monitor;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;

import java.time.OffsetDateTime;
import java.util.Optional;
import org.junit.jupiter.api.Test;

/**
 * Test no-op Notifier (JUnit murni, tanpa Quarkus/DB/network).
 *
 * Kontrak: bila bot-token atau chat-id kosong, semua method notifikasi harus
 * diam — tidak melempar exception dan tidak mengirim HTTP.
 */
class NotifierTest {

    private static final Monitor MONITOR =
            new Monitor(1L, "uji", "https://contoh.invalid", "http", 60, true, OffsetDateTime.now());

    private static Notifier unconfigured() {
        Notifier n = new Notifier();
        n.botToken = Optional.empty();
        n.chatId = Optional.empty();
        return n;
    }

    @Test
    void downIsNoOpWhenUnconfigured() {
        assertDoesNotThrow(() -> unconfigured().down(MONITOR, "koneksi ditolak"));
    }

    @Test
    void downIsNoOpWhenCauseNull() {
        assertDoesNotThrow(() -> unconfigured().down(MONITOR, null));
    }

    @Test
    void upIsNoOpWhenUnconfigured() {
        assertDoesNotThrow(() -> unconfigured().up(MONITOR));
    }

    @Test
    void schedulerStalledIsNoOpWhenUnconfigured() {
        assertDoesNotThrow(() -> unconfigured().schedulerStalled(120));
    }

    @Test
    void downIsNoOpWhenOnlyTokenMissing() {
        Notifier n = new Notifier();
        n.botToken = Optional.empty();
        n.chatId = Optional.of("12345");
        assertDoesNotThrow(() -> n.down(MONITOR, "koneksi ditolak"));
    }

    @Test
    void upIsNoOpWhenOnlyChatIdMissing() {
        Notifier n = new Notifier();
        n.botToken = Optional.of("token");
        n.chatId = Optional.empty();
        assertDoesNotThrow(() -> n.up(MONITOR));
    }
}
