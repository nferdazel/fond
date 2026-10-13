package com.qouver.fond.common;

import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;

import java.util.Map;

/**
 * Mengubah {@link ApiException} menjadi respons JSON seragam:
 * {"error": "<message>"} dengan status yang sesuai.
 *
 * Satu-satunya tempat error domain diformat — resource/service cukup melempar.
 */
@Provider
public class ApiExceptionMapper implements ExceptionMapper<ApiException> {

    @Override
    public Response toResponse(ApiException e) {
        return Response.status(e.status())
                .entity(Map.of("error", e.getMessage() == null ? "kesalahan" : e.getMessage()))
                .type("application/json")
                .build();
    }
}
