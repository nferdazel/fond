package com.qouver.fond.freelance;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/**
 * Data masukan klien (dipakai resource untuk validasi bentuk & service untuk bisnis).
 */
public record ClientInput(
        @NotBlank @Size(max = 200) String name,
        @Email String email,
        String phone,
        String address,
        String taxId,
        @Size(min = 3, max = 3) String defaultCurrency,
        String notes) {
}
