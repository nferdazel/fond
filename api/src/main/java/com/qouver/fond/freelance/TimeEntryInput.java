package com.qouver.fond.freelance;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.time.LocalDate;

/**
 * Data masukan catatan waktu.
 */
public record TimeEntryInput(
        @NotNull Long projectId,
        @NotNull LocalDate workDate,
        @Positive int minutes,
        @Size(max = 500) String description,
        Boolean billable) {
}
