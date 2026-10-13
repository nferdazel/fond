package com.qouver.fond.server;

import io.quarkus.logging.Log;
import jakarta.enterprise.context.ApplicationScoped;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import org.eclipse.microprofile.config.inject.ConfigProperty;

/**
 * Status server: health layanan (via URL publik, cara Uptime Kuma), metrik host
 * (dari /proc yang di-mount read-only), dan ekor log deploy.
 *
 * Tidak memakai podman socket (dihindari: setara root). Tidak menjalankan
 * systemctl (fond-api terisolasi dari host).
 */
@ApplicationScoped
public class ServerService {

    @ConfigProperty(name = "fond.server.proc-dir", defaultValue = "/host/proc")
    String procDir;

    /** Root filesystem host yang di-mount read-only; dipakai untuk metrik disk. */
    @ConfigProperty(name = "fond.server.host-root", defaultValue = "/host")
    String hostRoot;

    /** Batas byte log yang dibaca (dari ekor) untuk mencegah beban. */
    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(3))
            .followRedirects(HttpClient.Redirect.NEVER)
            .build();

    // ── Health ──

    public record ServiceHealth(String name, String url, boolean up, int status, long millis) {}

    /** Cek daftar service (nama|url dipisah ';'), pola: "Nama=url". */
    public List<ServiceHealth> checkServices(List<String> targets) {
        List<ServiceHealth> out = new ArrayList<>();
        for (String t : targets) {
            int eq = t.indexOf('=');
            if (eq <= 0) {
                continue;
            }
            String name = t.substring(0, eq).trim();
            String url = t.substring(eq + 1).trim();
            out.add(check(name, url));
        }
        return out;
    }

    private ServiceHealth check(String name, String url) {
        long start = System.currentTimeMillis();
        try {
            HttpRequest req = HttpRequest.newBuilder(URI.create(url))
                    .timeout(Duration.ofSeconds(5))
                    .GET()
                    .build();
            HttpResponse<Void> res = http.send(req, HttpResponse.BodyHandlers.discarding());
            long ms = System.currentTimeMillis() - start;
            int code = res.statusCode();
            boolean up = code >= 200 && code < 400;
            return new ServiceHealth(name, url, up, code, ms);
        } catch (IOException | InterruptedException e) {
            if (e instanceof InterruptedException) {
                Thread.currentThread().interrupt();
            }
            return new ServiceHealth(name, url, false, 0, System.currentTimeMillis() - start);
        }
    }

    // ── Metrik host (dari /proc) ──

    public record HostMetrics(
            double load1,
            double load5,
            double load15,
            long memTotalKb,
            long memAvailableKb,
            long diskTotalBytes,
            long diskFreeBytes) {}

    public HostMetrics metrics() {
        double l1 = 0, l5 = 0, l15 = 0;
        try {
            String[] parts =
                    Files.readString(Path.of(procDir, "loadavg")).trim().split("\\s+");
            l1 = Double.parseDouble(parts[0]);
            l5 = Double.parseDouble(parts[1]);
            l15 = Double.parseDouble(parts[2]);
        } catch (Exception e) {
            Log.debugf("loadavg tidak terbaca: %s", e.getMessage());
        }

        long memTotal = 0, memAvail = 0;
        try {
            for (String line : Files.readAllLines(Path.of(procDir, "meminfo"))) {
                if (line.startsWith("MemTotal:")) {
                    memTotal = firstKb(line);
                } else if (line.startsWith("MemAvailable:")) {
                    memAvail = firstKb(line);
                }
            }
        } catch (Exception e) {
            Log.debugf("meminfo tidak terbaca: %s", e.getMessage());
        }

        long diskTotal = 0, diskFree = 0;
        try {
            // Disk host: baca root host (mount read-only), fallback "/" bila tak ada (dev).
            Path root = Files.isDirectory(Path.of(hostRoot)) ? Path.of(hostRoot) : Path.of("/");
            var store = Files.getFileStore(root);
            diskTotal = store.getTotalSpace();
            diskFree = store.getUsableSpace();
        } catch (Exception e) {
            Log.debugf("disk tidak terbaca: %s", e.getMessage());
        }

        return new HostMetrics(l1, l5, l15, memTotal, memAvail, diskTotal, diskFree);
    }

    private static long firstKb(String line) {
        try {
            return Long.parseLong(line.replaceAll("[^0-9]", " ").trim().split("\\s+")[0]);
        } catch (Exception e) {
            return 0;
        }
    }
}
