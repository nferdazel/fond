package com.qouver.fond.billing;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;

/**
 * Pengeluaran. amount_idr dibekukan saat transaksi (kurs saat itu).
 * project_id opsional (pengeluaran bisa tak terkait project).
 */
public record Expense(
        long id,
        Long projectId,
        String projectName,
        LocalDate incurredAt,
        String description,
        BigDecimal amount,
        String currency,
        BigDecimal exchangeRate,
        BigDecimal amountIdr,
        OffsetDateTime createdAt
) {
}
