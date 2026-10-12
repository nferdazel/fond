package com.qouver.fond.auth;

import io.quarkus.logging.Log;
import io.quarkus.scheduler.Scheduled;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;

/**
 * Pembersih sesi login yang sudah kedaluwarsa, sekali sehari.
 *
 * Sesi mati dibiarkan di tabel {@code user_session} bila tidak dibersihkan;
 * kelas ini menjadwalkan DELETE berkala (lihat {@link AuthRepository#deleteExpiredSessions()}).
 */
@ApplicationScoped
public class SessionScheduler {

    @Inject
    AuthRepository repository;

    /** Bersihkan sesi kedaluwarsa, sekali sehari (03:15, di luar purge monitor 03:30). */
    @Scheduled(cron = "0 15 3 * * ?", identity = "fond-session-purge")
    @jakarta.transaction.Transactional
    void purge() {
        try {
            int n = repository.deleteExpiredSessions();
            Log.infof("auth: purge sesi kedaluwarsa selesai, %d baris dihapus", n);
        } catch (Exception e) {
            Log.warnf("auth: purge sesi gagal: %s", e.getMessage());
        }
    }
}
