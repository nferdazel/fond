package com.qouver.fond.monitor;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.time.Duration;
import java.time.OffsetDateTime;

/**
 * Menulis hasil cek + transisi insiden dalam transaksi pendek (hanya DB).
 *
 * I/O jaringan TIDAK boleh terjadi di dalam transaksi: probe HTTP/TCP dijalankan
 * pemanggil ({@link MonitorScheduler}) di luar transaksi, dan notifikasi Telegram
 * dikirim oleh pemanggil berdasarkan {@link Outcome} yang dikembalikan. Dengan
 * begitu transaksi tidak menahan koneksi DB selama panggilan jaringan (timeout 8s).
 */
@ApplicationScoped
public class MonitorCheckService {

    @Inject
    MonitorRepository repository;

    /** Transisi yang perlu memicu notifikasi (dikirim di luar transaksi). */
    public enum Verdict {
        NONE,
        DOWN,
        UP
    }

    public record Outcome(Verdict verdict, String cause) {
        static Outcome none() {
            return new Outcome(Verdict.NONE, null);
        }
    }

    /** Catat hasil probe (sudah dijalankan di luar transaksi) + transisi insiden. */
    @Transactional
    public Outcome recordResult(Monitor m, MonitorProbe.Result r, int failThreshold) {
        return record(m.id(), r.up(), r.statusCode(), r.latencyMs(), r.error(), failThreshold);
    }

    /** Push monitor: hitung status dari heartbeat, catat + transisi. Tanpa I/O jaringan. */
    @Transactional
    public Outcome checkPush(Monitor m, int failThreshold) {
        OffsetDateTime last = repository.lastHeartbeat(m.id());
        boolean up;
        String error = null;
        if (last == null) {
            up = false;
            error = "belum ada heartbeat";
        } else {
            long ageSec = Duration.between(last, OffsetDateTime.now()).toSeconds();
            up = ageSec <= (long) m.intervalSec() * 2;
            if (!up) {
                error = "heartbeat kedaluwarsa";
            }
        }
        return record(m.id(), up, null, null, error, failThreshold);
    }

    /** Buka/tutup insiden saat status berubah. Murni DB. */
    private Outcome record(
            long monitorId, boolean up, Integer statusCode, Integer latencyMs, String error, int failThreshold) {
        repository.recordCheck(monitorId, up, statusCode, latencyMs, error);
        var open = repository.openIncident(monitorId);
        if (!up && open.isEmpty()) {
            // Histeresis: jangan buka insiden sebelum N hasil cek terbaru
            // semuanya gagal (anti-flapping).
            if (!repository.recentAllDown(monitorId, failThreshold)) {
                return Outcome.none();
            }
            repository.openIncident(monitorId, error);
            return new Outcome(Verdict.DOWN, error);
        } else if (up && open.isPresent()) {
            repository.resolveIncident(open.get());
            return new Outcome(Verdict.UP, null);
        }
        return Outcome.none();
    }
}
