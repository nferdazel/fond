package com.qouver.fond.monitor;

import jakarta.inject.Inject;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

import java.util.Map;

/**
 * Heartbeat push monitor. Berada di bawah /api tetapi di-whitelist AuthFilter
 * (dipanggil skrip server tanpa sesi) dan dilindungi token acak per monitor.
 * Dipakai path ini (bukan /hooks) karena /hooks* di Caddy = webhook.
 */
@Path("/api/monitor-heartbeat")
@Produces(MediaType.APPLICATION_JSON)
public class HeartbeatResource {

    @Inject
    MonitorService service;

    @POST
    @Path("/{token}")
    public Response heartbeat(@PathParam("token") String token) {
        service.heartbeat(token);
        return Response.ok(Map.of("ok", true)).build();
    }
}
