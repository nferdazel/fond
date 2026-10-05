package com.qouver.fond.freelance;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;

/**
 * Project milik seorang klien.
 *
 * Harga pakai BigDecimal (kolom NUMERIC) — jangan floating point untuk uang.
 */
public record Project(
        long id,
        long clientId,
        String clientName,       // join untuk tampilan daftar
        String name,
        String status,           // active|paused|done
        BigDecimal hourlyRate,
        String currency,
        LocalDate startedAt,
        LocalDate endedAt,
        OffsetDateTime createdAt
) {
}
