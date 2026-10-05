package com.qouver.fond.common;

import io.quarkus.logging.Log;
import jakarta.ws.rs.WebApplicationException;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;

import java.util.Map;

/**
 * Jaring terakhir: error tak terduga -> JSON seragam 500, tanpa membocorkan
 * detail internal ke klien. Detail dicatat di log server.
 *
 * (WebApplicationException dibiarkan apa adanya agar 404 standar tetap utuh.)
 */
@Provider
public class UncaughtExceptionMapper implements ExceptionMapper<Throwable> {

    @Override
    public Response toResponse(Throwable t) {
        if (t instanceof WebApplicationException wae) {
            return wae.getResponse();
        }
        if (t instanceof ApiException api) {
            return Response.status(api.status())
                    .entity(Map.of("error", api.getMessage() == null ? "kesalahan" : api.getMessage()))
                    .type("application/json")
                    .build();
        }
        Log.error("Kesalahan tak tertangani", t);
        return Response.status(Response.Status.INTERNAL_SERVER_ERROR)
                .entity(Map.of("error", "kesalahan internal"))
                .type("application/json")
                .build();
    }
}
