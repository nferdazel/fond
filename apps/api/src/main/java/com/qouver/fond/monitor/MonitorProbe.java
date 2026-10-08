package com.qouver.fond.monitor;

/**
 * Probe jaringan untuk satu monitor (HTTP/TCP). Hasil mentah, tanpa DB.
 */
@FunctionalInterface
public interface MonitorProbe {

    record Result(boolean up, Integer statusCode, Integer latencyMs, String error) {
    }

    Result run(Monitor m);
}
