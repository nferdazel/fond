package com.qouver.fond.monitor;

import java.time.OffsetDateTime;

/**
 * Target yang dipantau (setara "monitor" Uptime Kuma).
 * kind: "http" (cek URL) atau "push" (menunggu heartbeat).
 */
public record Monitor(
        long id,
        String name,
        String url,
        String kind,
        int intervalSec,
        boolean active,
        OffsetDateTime createdAt) {

    public boolean isPush() {
        return "push".equals(kind);
    }
}
