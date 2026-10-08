package com.qouver.fond.monitor;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;

import java.time.Duration;
import java.time.OffsetDateTime;

/**
 * Satu pemeriksaan monitor dalam satu transaksi pendek.
 *
 * Dipisah dari {@link MonitorScheduler} agar:
 *  - transaksi tidak menahan koneksi DB selama HTTP ke target/Telegram;
 *  - kegagalan satu monitor tidak membatalkan putaran lain (scheduler
 *    menangkap error per monitor).
 */
@ApplicationScoped
public class MonitorCheckService {

    @Inject
    MonitorRepository repository;

    @Inject
    Notifier notifier;

    /** Cek satu monitor sesuai jenisnya, lalu transisi insiden + notifikasi. */
    @Transactional
    public void check(Monitor m, MonitorProbe probe) {
        boolean up;
        Integer status = null;
        Integer latency = null;
        String error = null;

        MonitorProbe.Result r = probe.run(m);
        up = r.up();
        status = r.statusCode();
        latency = r.latencyMs();
        error = r.error();

        repository.recordCheck(m.id(), up, status, latency, error);
        transition(m, up, error);
    }

    /** Push monitor: pakai data heartbeat (bukan probe jaringan). */
    @Transactional
    public void checkPush(Monitor m) {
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
        repository.recordCheck(m.id(), up, null, null, error);
        transition(m, up, error);
    }

    /** Buka/tutup insiden + notifikasi saat status berubah. */
    private void transition(Monitor m, boolean up, String cause) {
        var open = repository.openIncident(m.id());
        if (!up && open.isEmpty()) {
            repository.openIncident(m.id(), cause);
            notifier.down(m, cause);
        } else if (up && open.isPresent()) {
            repository.resolveIncident(open.get());
            notifier.up(m);
        }
    }
}
