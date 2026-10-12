package com.qouver.fond.billing;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/**
 * Data masukan pembuatan/ubah invoice.
 */
public record InvoiceInput(
        @NotNull Long clientId,
        Long projectId,
        @Size(min = 3, max = 3) String currency,
        @Positive BigDecimal exchangeRate,
        LocalDate issuedAt,
        @PositiveOrZero int dueDays,
        @PositiveOrZero BigDecimal taxRate,
        @Size(max = 1000) String notes,
        @NotNull @Size(min = 1) List<@NotNull @Valid InvoiceItemInput> items) {}
