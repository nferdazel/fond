package com.qouver.fond.billing;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

/**
 * Data masukan pengeluaran.
 */
public record ExpenseInput(
        Long projectId,
        @NotNull LocalDate incurredAt,
        @NotBlank @Size(max = 500) String description,
        @NotNull @Positive BigDecimal amount,
        @Size(min = 3, max = 3) String currency,
        @PositiveOrZero BigDecimal exchangeRate) {
}
