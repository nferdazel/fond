package com.qouver.fond.billing;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;

/**
 * Data masukan satu baris invoice.
 */
public record InvoiceItemInput(
        @NotBlank @Size(max = 500) String description,
        @NotNull @PositiveOrZero BigDecimal quantity,
        @NotNull @PositiveOrZero BigDecimal unitPrice) {
}
