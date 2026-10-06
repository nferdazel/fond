package com.qouver.fond.monitor;

import io.quarkus.logging.Log;
import io.quarkus.scheduler.Scheduled;
import jakarta.enterprise.context.ApplicationScoped;
import org.eclipse.microprofile.config.inject.ConfigProperty;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Optional;

/**
 * Watchdog eksternal (dead man's switch).
 *
 * fond melapor "hidup" ke layanan luar (mis. Healthchecks.io) tiap beberapa
 * menit. Bila seluruh box mati, laporan berhenti dan layanan luar yang
 * mengirim alarm. Ini menutup lubang "fond tidak bisa alarm saat box mati total".
 *
 * No-op bila FOND_WATCHDOG_URL kosong.
 */
@ApplicationScoped
public class Watchdog {

    @ConfigProperty(name = "fond.watchdog.url")
    Optional<String> url;

    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(5))
            .build();

    @Scheduled(every = "5m", identity = "fond-watchdog")
    void ping() {
        if (url.isEmpty() || url.get().isBlank()) {
            return;
        }
        try {
            HttpRequest req = HttpRequest.newBuilder(URI.create(url.get()))
                    .timeout(Duration.ofSeconds(8))
                    .GET()
                    .build();
            HttpResponse<Void> res = http.send(req, HttpResponse.BodyHandlers.discarding());
            if (res.statusCode() >= 300) {
                Log.warnf("watchdog: respons tak terduga HTTP %d", res.statusCode());
            }
        } catch (Exception e) {
            Log.warnf("watchdog: gagal ping: %s", e.getMessage());
        }
    }
}
