package com.qouver.fond.freelance;

import java.time.LocalDate;
import java.time.OffsetDateTime;

/**
 * Catatan jam kerja pada sebuah project. Dasar perhitungan invoice.
 */
public record TimeEntry(
        long id,
        long projectId,
        String projectName,     // join untuk tampilan
        LocalDate workDate,
        int minutes,
        String description,
        boolean billable,
        OffsetDateTime createdAt
) {
}
