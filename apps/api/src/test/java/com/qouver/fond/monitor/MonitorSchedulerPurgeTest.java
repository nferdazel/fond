package com.qouver.fond.monitor;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

/**
 * Test perilaku {@link MonitorScheduler#purge()} tanpa Quarkus/DB/network.
 *
 * Memakai subclass {@link MonitorRepository} untuk merekam argumen dan
 * mensimulasikan kegagalan. Tidak menguji teks log (rapuh).
 */
class MonitorSchedulerPurgeTest {

    /** Repository palsu: merekam `days` dan mengembalikan angka tetap. */
    private static final class RecordingRepository extends MonitorRepository {
        int lastDays = -1;
        int purgeResult = 0;
        boolean fail = false;

        @Override
        public int purgeOldChecks(int days) {
            lastDays = days;
            if (fail) {
                throw new IllegalStateException("boom");
            }
            return purgeResult;
        }
    }

    private static MonitorScheduler schedulerWith(MonitorRepository repo) {
        MonitorScheduler scheduler = new MonitorScheduler();
        scheduler.repository = repo;
        return scheduler;
    }

    @Test
    void purgeMemakaiJendelaRetensi14Hari() {
        RecordingRepository repo = new RecordingRepository();
        repo.purgeResult = 3;

        schedulerWith(repo).purge();

        assertEquals(14, repo.lastDays);
    }

    @Test
    void purgeTidakMelemparSaatRepositoryGagal() {
        RecordingRepository repo = new RecordingRepository();
        repo.fail = true;

        assertDoesNotThrow(() -> schedulerWith(repo).purge());
        assertEquals(14, repo.lastDays);
    }
}
