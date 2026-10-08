package com.qouver.fond.monitor;

import io.quarkus.logging.Log;
import jakarta.enterprise.context.ApplicationScoped;
import org.eclipse.microprofile.config.inject.ConfigProperty;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Optional;

/**
 * Notifikasi Telegram (pengganti alarm Uptime Kuma).
 * Bila FOND_TELEGRAM_BOT_TOKEN & FOND_TELEGRAM_CHAT_ID tidak diset, no-op
 * (tetap dicatat di log).
 */
@ApplicationScoped
public class Notifier {

    @ConfigProperty(name = "fond.telegram.bot-token")
    Optional<String> botToken;

    @ConfigProperty(name = "fond.telegram.chat-id")
    Optional<String> chatId;

    private final HttpClient http = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(5))
            .build();

    public void down(Monitor m, String cause) {
        send("🔴 DOWN: " + m.name() + (cause == null ? "" : " (" + cause + ")") + "\n" + m.url());
    }

    public void up(Monitor m) {
        send("🟢 UP: " + m.name() + "\n" + m.url());
    }

    /** Peringatan internal: scheduler monitoring tampak macet. */
    public void schedulerStalled(long ageSec) {
        send("⚠️ fond monitor: scheduler tampak MACET (tidak ada cek baru " + ageSec + " dtk).");
    }

    private void send(String text) {
        Log.infof("monitor event: %s", text.replace("\n", " | "));
        if (botToken.isEmpty() || chatId.isEmpty()) {
            Log.warn("Notifier: Telegram belum dikonfigurasi (FOND_TELEGRAM_BOT_TOKEN / FOND_TELEGRAM_CHAT_ID kosong)");
            return;
        }
        try {
            String url = "https://api.telegram.org/bot" + botToken.get() + "/sendMessage";
            String body = "{\"chat_id\":\"" + chatId.get() + "\",\"text\":"
                    + escapeJson(text) + "}";
            HttpRequest req = HttpRequest.newBuilder(URI.create(url))
                    .timeout(Duration.ofSeconds(8))
                    .header("Content-Type", "application/json")
                    .POST(HttpRequest.BodyPublishers.ofString(body))
                    .build();
            HttpResponse<String> res = http.send(req, HttpResponse.BodyHandlers.ofString());
            if (res.statusCode() >= 200 && res.statusCode() < 300) {
                Log.infof("Notifier: Telegram terkirim (HTTP %d)", res.statusCode());
            } else {
                Log.warnf("Notifier: Telegram gagal (HTTP %d): %s", res.statusCode(), res.body());
            }
        } catch (Exception e) {
            Log.warnf("Notifier: gagal kirim Telegram: %s", e.getMessage());
        }
    }

    private static String escapeJson(String s) {
        StringBuilder b = new StringBuilder("\"");
        for (char c : s.toCharArray()) {
            switch (c) {
                case '"' -> b.append("\\\"");
                case '\\' -> b.append("\\\\");
                case '\n' -> b.append("\\n");
                case '\r' -> b.append("\\r");
                case '\t' -> b.append("\\t");
                default -> b.append(c);
            }
        }
        return b.append('"').toString();
    }
}
