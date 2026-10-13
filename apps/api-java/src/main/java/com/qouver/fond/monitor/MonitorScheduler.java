package com.qouver.fond.monitor;

import io.quarkus.logging.Log;
import io.quarkus.scheduler.Scheduled;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;
import org.eclipse.microprofile.config.inject.ConfigProperty;

/**
 * Pemeriksa health berkala (pengganti peran Uptime Kuma).
 *
 * Prinsip ketahanan (fix bug scheduler mati sendiri):
 *  - TIDAK ada transaksi yang membungkus seluruh putaran; tiap monitor dicek
 *    dalam transaksi pendek terpisah (MonitorCheckService).
 *  - Setiap monitor dibungkus try/catch: satu error (satu target, satu
 *    monitor) tidak boleh menghentikan putaran atau mematikan scheduler.
 *  - Watchdog internal: bila tidak ada hasil cek baru > ambang, tulis peringatan
 *    (scheduler dianggap macet) + kirim notifikasi.
 */
@ApplicationScoped
public class MonitorScheduler {

    /** Jendela retensi riwayat cek (hari). */
    private static final int RETENTION_DAYS = 14;

    @Inject
    MonitorRepository repository;

    @Inject
    MonitorCheckService checkService;

    @Inject
    Notifier notifier;

    @ConfigProperty(name = "fond.monitor.stale-seconds", defaultValue = "300")
    long staleSeconds;

    /** Ambang kegagalan beruntun sebelum insiden DOWN dibuka (anti-flapping). */
    @ConfigProperty(name = "fond.monitor.fail-threshold", defaultValue = "2")
    int failThreshold;

    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(5))
            .followRedirects(HttpClient.Redirect.NEVER)
            .build();

    /** Penanda in-instance kapan putaran terakhir berhasil dijalankan. */
    private volatile long lastRunEpoch = 0;

    /** Cek semua monitor tiap menit. Tidak @Transactional (transaksi per monitor). */
    @Scheduled(every = "60s", identity = "fond-monitor-http")
    void tick() {
        List<Monitor> monitors;
        try {
            monitors = repository.findActive();
        } catch (Exception e) {
            Log.error("monitor: gagal memuat daftar monitor", e);
            return;
        }

        for (Monitor m : monitors) {
            try {
                if (m.isPush()) {
                    dispatch(m, checkService.checkPush(m, failThreshold));
                } else {
                    // Probe jaringan dijalankan di luar transaksi; penulisan hasil
                    // + transisi insiden ada di MonitorCheckService (transaksi pendek).
                    MonitorProbe probe = "tcp".equals(m.kind()) ? this::probeTcp : this::probeHttp;
                    MonitorProbe.Result r = probe.run(m);
                    dispatch(m, checkService.recordResult(m, r, failThreshold));
                }
            } catch (Exception e) {
                // Satu monitor gagal TIDAK menghentikan putaran/scheduler.
                Log.warnf("monitor: cek '%s' gagal: %s", m.name(), e.getMessage());
            }
        }
        lastRunEpoch = System.currentTimeMillis();
    }

    /** Kirim notifikasi setelah transaksi selesai (I/O jaringan di luar transaksi). */
    private void dispatch(Monitor m, MonitorCheckService.Outcome outcome) {
        switch (outcome.verdict()) {
            case DOWN -> notifier.down(m, outcome.cause());
            case UP -> notifier.up(m);
            case NONE -> {}
        }
    }

    private MonitorProbe.Result probeHttp(Monitor m) {
        long start = System.currentTimeMillis();
        Integer status = null;
        String error = null;
        boolean up;
        try {
            HttpRequest req = HttpRequest.newBuilder(URI.create(m.url()))
                    .timeout(Duration.ofSeconds(8))
                    .GET()
                    .build();
            HttpResponse<Void> res = http.send(req, HttpResponse.BodyHandlers.discarding());
            status = res.statusCode();
            up = status >= 200 && status < 400;
            if (!up) error = "HTTP " + status;
        } catch (IOException | InterruptedException e) {
            if (e instanceof InterruptedException) {
                Thread.currentThread().interrupt();
            }
            up = false;
            error = e.getMessage();
        }
        return new MonitorProbe.Result(up, status, (int) (System.currentTimeMillis() - start), error);
    }

    private MonitorProbe.Result probeTcp(Monitor m) {
        long start = System.currentTimeMillis();
        boolean up;
        String error = null;
        try {
            String[] parts = m.url().split(":", 2);
            try (var socket = new java.net.Socket()) {
                socket.connect(new java.net.InetSocketAddress(parts[0], Integer.parseInt(parts[1])), 5000);
                up = true;
            }
        } catch (Exception e) {
            up = false;
            error = e.getMessage();
        }
        return new MonitorProbe.Result(up, null, (int) (System.currentTimeMillis() - start), error);
    }

    /**
     * Watchdog internal: tiap 5 menit, pastikan putaran cek benar-benar berjalan.
     * Bila hasil cek terakhir lebih tua dari ambang, ini tanda scheduler macet.
     */
    @Scheduled(every = "5m", identity = "fond-monitor-selfcheck")
    void selfCheck() {
        try {
            OffsetDateTime latest = repository.latestCheckTime();
            long ageSec = latest == null
                    ? Long.MAX_VALUE
                    : Duration.between(latest, OffsetDateTime.now()).toSeconds();
            long sinceRun = (System.currentTimeMillis() - lastRunEpoch) / 1000;
            // Hanya laporkan bila baik data maupun putaran-saat-ini terlihat macet.
            if (ageSec > staleSeconds && sinceRun > staleSeconds) {
                Log.errorf("monitor: PERINGATAN scheduler macet (cek terakhir %d dtk lalu)", ageSec);
                notifier.schedulerStalled(ageSec);
            }
        } catch (Exception e) {
            Log.warnf("monitor: self-check gagal: %s", e.getMessage());
        }
    }

    /** Bersihkan riwayat lama, sekali sehari. */
    @Scheduled(cron = "0 30 3 * * ?", identity = "fond-monitor-purge")
    @jakarta.transaction.Transactional
    void purge() {
        try {
            int n = repository.purgeOldChecks(RETENTION_DAYS);
            Log.infof("monitor: purge retensi %d hari selesai, %d baris dihapus", RETENTION_DAYS, n);
        } catch (Exception e) {
            Log.warnf("monitor: purge gagal: %s", e.getMessage());
        }
    }
}
