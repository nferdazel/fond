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
 * Heartbeat push monitor. Sengaja DI LUAR /api agar tidak melewati AuthFilter
 * (dipanggil skrip server tanpa sesi). Dilindungi token acak per monitor.
 */
@Path("/hooks/monitor")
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
