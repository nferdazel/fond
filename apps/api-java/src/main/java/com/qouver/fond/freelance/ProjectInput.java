package com.qouver.fond.freelance;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;

/**
 * Data masukan project.
 */
public record ProjectInput(
        @NotNull Long clientId,
        @NotBlank @Size(max = 200) String name,
        String status,
        @PositiveOrZero BigDecimal price,
        @PositiveOrZero BigDecimal hours,
        @Size(min = 3, max = 3) String currency,
        LocalDate startedAt,
        LocalDate endedAt) {
}
