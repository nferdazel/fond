package com.qouver.fond.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.quarkus.test.junit.QuarkusTest;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import org.junit.jupiter.api.Test;

/** Test logika transisi insiden monitor (tanpa HTTP). Butuh DB (CI sediakan postgres). */
@QuarkusTest
class MonitorCheckServiceTest {

    @Inject
    MonitorRepository repository;

    @Inject
    MonitorCheckService checkService;

    @Test
    @Transactional
    void pushMonitorOpensThenResolvesIncident() {
        long id = repository.create("uji-cek-push", "push-check", "push", 60);
        try {
            Monitor m = repository.findById(id).orElseThrow();

            // Belum ada heartbeat -> DOWN + insiden terbuka (ambang 1).
            var down = checkService.checkPush(m, 1);
            assertEquals(MonitorCheckService.Verdict.DOWN, down.verdict());
            assertTrue(repository.openIncident(id).isPresent());

            // Heartbeat baru -> UP + insiden tertutup.
            String token = repository.createPushToken(id);
            repository.touchHeartbeat(token);
            var up = checkService.checkPush(m, 1);
            assertEquals(MonitorCheckService.Verdict.UP, up.verdict());
            assertFalse(repository.openIncident(id).isPresent());
        } finally {
            repository.delete(id);
        }
    }

    @Test
    @Transactional
    void consecutiveFailuresBeforeOpeningIncident() {
        long id = repository.create("uji-cek-histeresis", "push-check-2", "push", 60);
        try {
            Monitor m = repository.findById(id).orElseThrow();

            // Gagal pertama dengan ambang 2 -> belum buka insiden.
            var first = checkService.checkPush(m, 2);
            assertEquals(MonitorCheckService.Verdict.NONE, first.verdict());
            assertFalse(repository.openIncident(id).isPresent());

            // Gagal kedua beruntun -> insiden dibuka.
            var second = checkService.checkPush(m, 2);
            assertEquals(MonitorCheckService.Verdict.DOWN, second.verdict());
            assertTrue(repository.openIncident(id).isPresent());
        } finally {
            repository.delete(id);
        }
    }

    @Test
    @Transactional
    void uptimeUnknownWhenNoChecks() {
        long id = repository.create("uji-uptime-kosong", "push-check-3", "push", 60);
        try {
            // Belum ada hasil cek -> kontrak "belum ada data" = -1.0.
            assertEquals(-1.0, repository.uptimePercent(id, 24));
        } finally {
            repository.delete(id);
        }
    }
}
