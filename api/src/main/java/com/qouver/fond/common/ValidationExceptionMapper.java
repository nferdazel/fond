package com.qouver.fond.common;

import jakarta.validation.ConstraintViolation;
import jakarta.validation.ConstraintViolationException;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;

import java.util.Map;
import java.util.stream.Collectors;

/**
 * Mengubah kegagalan validasi (@Valid) menjadi JSON seragam:
 * {"error": "<pesan>"} dengan status 400.
 *
 * Tanpa ini, Quarkus mengembalikan format validasi default (tidak seragam),
 * sehingga frontend hanya menampilkan "Bad Request".
 */
@Provider
public class ValidationExceptionMapper implements ExceptionMapper<ConstraintViolationException> {

    @Override
    public Response toResponse(ConstraintViolationException e) {
        String message = e.getConstraintViolations().stream()
                .map(this::describe)
                .distinct()
                .collect(Collectors.joining("; "));
        if (message.isBlank()) {
            message = "data tidak valid";
        }
        return Response.status(Response.Status.BAD_REQUEST)
                .entity(Map.of("error", message))
                .type("application/json")
                .build();
    }

    private String describe(ConstraintViolation<?> v) {
        String path = v.getPropertyPath() == null ? "" : v.getPropertyPath().toString();
        // Ambil bagian setelah titik terakhir (nama field), agar ringkas.
        int dot = path.lastIndexOf('.');
        String field = dot >= 0 ? path.substring(dot + 1) : path;
        return field.isBlank() ? v.getMessage() : field + ": " + v.getMessage();
    }
}
