package com.qouver.fond.server;

import jakarta.annotation.PreDestroy;
import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.sse.OutboundSseEvent;
import jakarta.ws.rs.sse.Sse;
import jakarta.ws.rs.sse.SseEventSink;
import org.eclipse.microprofile.config.inject.ConfigProperty;

import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Stream metrik server (SSE): server mendorong metrik host + status layanan
 * tiap beberapa detik. Satu koneksi per klien; hemat untuk VPS kecil.
 *
 * format: event "metrics" dengan data JSON.
 */
@Path("/api/server")
public class ServerStreamResource {

    @Inject
    ServerService service;

    @ConfigProperty(name = "fond.server.services")
    List<String> services;

    @ConfigProperty(name = "fond.server.stream-seconds", defaultValue = "3")
    int intervalSeconds;

    private final ExecutorService executor = Executors.newCachedThreadPool(r -> {
        Thread t = new Thread(r, "fond-sse");
        t.setDaemon(true);
        return t;
    });

    @GET
    @Path("/stream")
    @Produces("text/event-stream")
    public void stream(@Context SseEventSink sink, @Context Sse sse) {
        executor.submit(() -> {
            try (SseEventSink s = sink) {
                while (!s.isClosed()) {
                    var payload = Map.of(
                            "host", service.metrics(),
                            "services", service.checkServices(services),
                            "at", System.currentTimeMillis());
                    OutboundSseEvent event = sse.newEventBuilder()
                            .name("metrics")
                            .mediaType(jakarta.ws.rs.core.MediaType.APPLICATION_JSON_TYPE)
                            .data(payload)
                            .build();
                    s.send(event).toCompletableFuture().join();
                    Thread.sleep(Duration.ofSeconds(intervalSeconds).toMillis());
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            } catch (Exception e) {
                // Klien putus: keluar diam-diam.
            }
        });
    }

    @PreDestroy
    void shutdown() {
        executor.shutdownNow();
    }
}
