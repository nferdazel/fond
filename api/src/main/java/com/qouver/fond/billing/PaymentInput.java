package com.qouver.fond.billing;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

/**
 * Data masukan pembayaran.
 */
public record PaymentInput(
        Long invoiceId,
        @NotNull LocalDate paidAt,
        @NotNull @Positive BigDecimal amount,
        @Size(min = 3, max = 3) String currency,
        @PositiveOrZero BigDecimal exchangeRate,
        @Size(max = 100) String method,
        @Size(max = 500) String note) {
}
