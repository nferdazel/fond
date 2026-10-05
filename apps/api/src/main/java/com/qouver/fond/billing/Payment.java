package com.qouver.fond.billing;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;

/**
 * Pembayaran untuk sebuah invoice (atau tanpa invoice).
 * amount_idr dibekukan saat transaksi (kurs saat itu).
 */
public record Payment(
        long id,
        Long invoiceId,
        String invoiceNumber,
        LocalDate paidAt,
        BigDecimal amount,
        String currency,
        BigDecimal exchangeRate,
        BigDecimal amountIdr,
        String method,
        String note,
        OffsetDateTime createdAt
) {
}
