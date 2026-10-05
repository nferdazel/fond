package com.qouver.fond.server;

import com.qouver.fond.common.ApiException;
import io.quarkus.logging.Log;
import jakarta.enterprise.context.ApplicationScoped;
import org.eclipse.microprofile.config.inject.ConfigProperty;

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

/**
 * Status server: health layanan (via URL publik, cara Uptime Kuma), metrik host
 * (dari /proc yang di-mount read-only), dan ekor log deploy.
 *
 * Tidak memakai podman socket (dihindari: setara root). Tidak menjalankan
 * systemctl (fond-api terisolasi dari host).
 */
@ApplicationScoped
public class ServerService {

    /** Direktori host yang di-mount read-only, berisi subdir <project>/logs. */
    @ConfigProperty(name = "fond.server.apps-dir", defaultValue = "/host/apps")
    String appsDir;

    @ConfigProperty(name = "fond.server.proc-dir", defaultValue = "/host/proc")
    String procDir;

    /** Batas byte log yang dibaca (dari ekor) untuk mencegah beban. */
    private static final int LOG_TAIL_BYTES = 64 * 1024;

    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(3))
            .followRedirects(HttpClient.Redirect.NEVER)
            .build();

    // ── Health ──

    public record ServiceHealth(String name, String url, boolean up, int status, long millis) {
    }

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

    public record HostMetrics(double load1, double load5, double load15,
                              long memTotalKb, long memAvailableKb,
                              long diskTotalBytes, long diskFreeBytes) {
    }

    public HostMetrics metrics() {
        double l1 = 0, l5 = 0, l15 = 0;
        try {
            String[] parts = Files.readString(Path.of(procDir, "loadavg")).trim().split("\\s+");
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
            var store = Files.getFileStore(Path.of("/"));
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

    // ── Log deploy ──

    /** Ekor file deploy.log sebuah project. Project dibatasi ke nama sederhana. */
    public String deployLog(String project, int lines) {
        if (!project.matches("[a-z0-9-]+")) {
            throw ApiException.badRequest("nama project tidak valid");
        }
        Path file = Path.of(appsDir, project, "logs", "deploy.log");
        if (!Files.isRegularFile(file)) {
            throw ApiException.notFound("log deploy tidak ada untuk " + project);
        }
        try {
            long size = Files.size(file);
            long from = Math.max(0, size - LOG_TAIL_BYTES);
            try (var raf = new java.io.RandomAccessFile(file.toFile(), "r")) {
                raf.seek(from);
                byte[] buf = new byte[(int) Math.min(LOG_TAIL_BYTES, size - from)];
                raf.readFully(buf);
                String text = new String(buf, java.nio.charset.StandardCharsets.UTF_8);
                // Buang baris pertama (mungkin terpotong) bila kita memotong di tengah.
                String[] all = text.split("\n", -1);
                int take = Math.max(1, Math.min(lines, all.length));
                StringBuilder sb = new StringBuilder();
                for (int i = all.length - take; i < all.length; i++) {
                    sb.append(all[i]).append('\n');
                }
                return sb.toString();
            }
        } catch (IOException e) {
            throw new ApiException(500, "gagal membaca log: " + e.getMessage());
        }
    }
}
