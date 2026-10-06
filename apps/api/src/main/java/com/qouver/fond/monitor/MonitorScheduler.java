package com.qouver.fond.monitor;

import io.quarkus.logging.Log;
import io.quarkus.scheduler.Scheduled;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;

/**
 * Pemeriksa health berkala (pengganti peran Uptime Kuma).
 *
 * Jalan di dalam fond-api (bukan hanya saat halaman dibuka). Tiap putaran:
 * - HTTP monitor: cek URL, simpan hasil, buka/tutup insiden, kirim notifikasi.
 * - Push monitor: tandai DOWN bila heartbeat terakhir > 2x interval.
 */
@ApplicationScoped
public class MonitorScheduler {

    @Inject
    MonitorRepository repository;

    @Inject
    Notifier notifier;

    /** Retensi riwayat cek (hari). */
    private static final int RETENTION_DAYS = 14;

    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(5))
            .followRedirects(HttpClient.Redirect.NEVER)
            .build();

    /** Cek semua monitor HTTP tiap menit. */
    @Scheduled(every = "60s", identity = "fond-monitor-http")
    @Transactional
    void checkHttpMonitors() {
        List<Monitor> monitors = repository.findActive();
        for (Monitor m : monitors) {
            if (m.isPush()) {
                checkPush(m);
            } else if ("tcp".equals(m.kind())) {
                checkTcp(m);
            } else {
                checkHttp(m);
            }
        }
    }

    /** Cek port TCP terbuka (untuk DB, layanan non-HTTP). url = "host:port". */
    private void checkTcp(Monitor m) {
        long start = System.currentTimeMillis();
        boolean up;
        String error = null;
        try {
            String[] parts = m.url().split(":", 2);
            String host = parts[0];
            int port = Integer.parseInt(parts[1]);
            try (var socket = new java.net.Socket()) {
                socket.connect(new java.net.InetSocketAddress(host, port), 5000);
                up = true;
            }
        } catch (Exception e) {
            up = false;
            error = e.getMessage();
        }
        int latency = (int) (System.currentTimeMillis() - start);
        repository.recordCheck(m.id(), up, null, latency, error);
        transition(m, up, error);
    }

    private void checkHttp(Monitor m) {
        long start = System.currentTimeMillis();
        boolean up;
        Integer status = null;
        String error = null;
        try {
            HttpRequest req = HttpRequest.newBuilder(URI.create(m.url()))
                    .timeout(Duration.ofSeconds(8))
                    .GET()
                    .build();
            HttpResponse<Void> res = http.send(req, HttpResponse.BodyHandlers.discarding());
            int code = res.statusCode();
            status = code;
            // 2xx/3xx dianggap hidup; 4xx/5xx mati.
            up = code >= 200 && code < 400;
            if (!up) error = "HTTP " + code;
        } catch (IOException | InterruptedException e) {
            if (e instanceof InterruptedException) {
                Thread.currentThread().interrupt();
            }
            up = false;
            error = e.getMessage();
        }
        int latency = (int) (System.currentTimeMillis() - start);
        repository.recordCheck(m.id(), up, status, latency, error);
        transition(m, up, error);
    }

    private void checkPush(Monitor m) {
        // Push monitor: down bila heartbeat terakhir > 2x interval.
        OffsetDateTime last = repository.lastHeartbeat(m.id());
        if (last == null) {
            // Belum pernah heartbeat: perlakukan sebagai down setelah grace.
            boolean stale = true;
            repository.recordCheck(m.id(), false, null, null, "belum ada heartbeat");
            transition(m, !stale, "belum ada heartbeat");
            return;
        }
        long ageSec = Duration.between(last, OffsetDateTime.now()).toSeconds();
        boolean up = ageSec <= (long) m.intervalSec() * 2;
        repository.recordCheck(m.id(), up, null, null, up ? null : "heartbeat kedaluwarsa");
        transition(m, up, up ? null : "heartbeat kedaluwarsa");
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

    /** Bersihkan riwayat lama, sekali sehari. */
    @Scheduled(cron = "0 30 3 * * ?", identity = "fond-monitor-purge")
    @Transactional
    void purge() {
        int n = repository.purgeOldChecks(RETENTION_DAYS);
        if (n > 0) {
            Log.infof("monitor: hapus %d hasil cek lama", n);
        }
    }
}
