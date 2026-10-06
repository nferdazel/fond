package com.qouver.fond.freelance;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;

/**
 * Project milik seorang klien.
 *
 * Model harga: harga project (price) + durasi jam (hours) + rentang tanggal.
 * Tarif per jam DIHITUNG di klien (price / hours), tidak disimpan, tidak editable.
 */
public record Project(
        long id,
        long clientId,
        String clientName,       // join untuk tampilan daftar
        String name,
        String status,           // active|paused|done
        BigDecimal price,        // harga project (mata uang `currency`)
        BigDecimal hours,        // durasi jam (mis. 40)
        String currency,
        LocalDate startedAt,
        LocalDate endedAt,
        OffsetDateTime createdAt
) {
}
