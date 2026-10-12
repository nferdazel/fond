package com.qouver.fond.auth;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

/**
 * Test perilaku {@link SessionScheduler#purge()} tanpa Quarkus/DB/network.
 *
 * Memakai subclass {@link AuthRepository} untuk merekam pemanggilan dan
 * mensimulasikan kegagalan. Tidak menguji teks log (rapuh).
 */
class SessionSchedulerTest {

    /** Repository palsu: menghitung pemanggilan dan mengembalikan angka tetap. */
    private static final class RecordingRepository extends AuthRepository {
        int calls = 0;
        int result = 0;
        boolean fail = false;

        @Override
        public int deleteExpiredSessions() {
            calls++;
            if (fail) {
                throw new IllegalStateException("boom");
            }
            return result;
        }
    }

    private static SessionScheduler schedulerWith(AuthRepository repo) {
        SessionScheduler scheduler = new SessionScheduler();
        scheduler.repository = repo;
        return scheduler;
    }

    @Test
    void purgeMemanggilRepositorySekali() {
        RecordingRepository repo = new RecordingRepository();
        repo.result = 5;

        schedulerWith(repo).purge();

        assertEquals(1, repo.calls);
    }

    @Test
    void purgeTidakMelemparSaatRepositoryGagal() {
        RecordingRepository repo = new RecordingRepository();
        repo.fail = true;

        assertDoesNotThrow(() -> schedulerWith(repo).purge());
        assertEquals(1, repo.calls);
    }
}
