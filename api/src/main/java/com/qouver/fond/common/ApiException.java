package com.qouver.fond.common;

/**
 * Exception domain yang dipetakan ke respons HTTP oleh {@link ApiExceptionMapper}.
 *
 * Dipakai oleh service untuk menandakan kegagalan bisnis tanpa menulis
 * Response di lapisan itu.
 */
public class ApiException extends RuntimeException {

    private final int status;

    public ApiException(int status, String message) {
        super(message);
        this.status = status;
    }

    public int status() {
        return status;
    }

    public static ApiException badRequest(String message) {
        return new ApiException(400, message);
    }

    public static ApiException notFound(String message) {
        return new ApiException(404, message);
    }

    public static ApiException conflict(String message) {
        return new ApiException(409, message);
    }
}
