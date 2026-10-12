package com.qouver.fond.server;

import io.quarkus.logging.Log;
import jakarta.annotation.PostConstruct;
import jakarta.annotation.PreDestroy;
import jakarta.inject.Inject;
import jakarta.inject.Singleton;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.sse.OutboundSseEvent;
import jakarta.ws.rs.sse.Sse;
import jakarta.ws.rs.sse.SseEventSink;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import org.eclipse.microprofile.config.inject.ConfigProperty;

/**
 * Stream metrik server (SSE) dengan SATU publisher.
 *
 * Metrik host + status layanan dihitung SEKALI per interval lalu disiarkan ke
 * semua klien (bukan dihitung ulang per klien). Ini mencegah beban cek layanan
 * (HTTP) berlipat mengikuti jumlah klien. Satu thread scheduler saja.
 */
@Path("/api/server")
@Singleton
public class ServerStreamResource {

    @Inject
    ServerService service;

    @ConfigProperty(name = "fond.server.services")
    List<String> services;

    @ConfigProperty(name = "fond.server.stream-seconds", defaultValue = "3")
    int intervalSeconds;

    /** Batas tunggu kirim satu event sebelum klien dianggap macet. */
    private static final long SEND_TIMEOUT_SECONDS = 5;

    // package-private (bukan private) agar logika siaran bisa diuji dari test.
    record Subscriber(SseEventSink sink, Sse sse) {}

    final Set<Subscriber> subscribers = ConcurrentHashMap.newKeySet();
    private ScheduledExecutorService ticker;

    @PostConstruct
    void start() {
        ticker = Executors.newSingleThreadScheduledExecutor(r -> {
            Thread t = new Thread(r, "fond-sse");
            t.setDaemon(true);
            return t;
        });
        ticker.scheduleWithFixedDelay(this::broadcast, 0, Math.max(1, intervalSeconds), TimeUnit.SECONDS);
    }

    @GET
    @Path("/stream")
    @Produces("text/event-stream")
    public void stream(@Context SseEventSink sink, @Context Sse sse) {
        // Hanya mendaftar; event pertama datang pada putaran broadcast berikutnya.
        subscribers.add(new Subscriber(sink, sse));
    }

    /** Bungkus putaran agar exception tak membatalkan jadwal scheduler. */
    private void broadcast() {
        try {
            broadcastOnce();
        } catch (Exception e) {
            Log.warnf("fond-sse: putaran broadcast gagal: %s", e.getMessage());
        }
    }

    /** Hitung payload sekali, kirim ke semua; buang klien yang sudah putus/macet. */
    void broadcastOnce() {
        if (subscribers.isEmpty()) {
            return;
        }
        Map<String, Object> payload;
        try {
            payload = Map.of(
                    "host", service.metrics(),
                    "services", service.checkServices(services),
                    "at", System.currentTimeMillis());
        } catch (Exception e) {
            Log.warnf("fond-sse: hitung metrik gagal; lewati putaran: %s", e.getMessage());
            return;
        }
        for (Subscriber sub : subscribers) {
            if (sub.sink().isClosed()) {
                subscribers.remove(sub);
                continue;
            }
            try {
                OutboundSseEvent event = sub.sse()
                        .newEventBuilder()
                        .name("metrics")
                        .mediaType(MediaType.APPLICATION_JSON_TYPE)
                        .data(payload)
                        .build();
                // Timeout: klien macet jangan menahan thread (dan semua klien lain).
                sub.sink()
                        .send(event)
                        .toCompletableFuture()
                        .orTimeout(SEND_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                        .join();
            } catch (Exception e) {
                // Klien putus/macet di tengah kirim: buang.
                subscribers.remove(sub);
                try {
                    sub.sink().close();
                } catch (Exception ignored) {
                    // sudah putus
                }
            }
        }
    }

    @PreDestroy
    void shutdown() {
        subscribers.clear();
        if (ticker != null) {
            ticker.shutdownNow();
        }
    }
}
