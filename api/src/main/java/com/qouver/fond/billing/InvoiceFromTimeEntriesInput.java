package com.qouver.fond.billing;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/**
 * Masukan pembuatan invoice dari catatan waktu terpilih.
 */
public record InvoiceFromTimeEntriesInput(
        @NotNull Long clientId,
        @NotNull @Size(min = 1) List<Long> timeEntryIds,
        LocalDate issuedAt,
        Integer dueDays,
        BigDecimal taxRate,
        @Size(max = 1000) String notes) {
}
