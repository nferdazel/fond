package com.qouver.fond.billing;

import jakarta.enterprise.context.ApplicationScoped;
import org.eclipse.microprofile.config.inject.ConfigProperty;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * Identitas penerbit invoice (untuk PDF), dari konfigurasi/env.
 *
 * Bila kosong/tidak diset, PDF menampilkan penanda jelas (bukan nama karangan).
 * Memakai Optional agar properti boleh tidak diset (Quarkus menolak default
 * string kosong).
 */
@ApplicationScoped
public class IssuerConfig {

    @ConfigProperty(name = "fond.issuer.name")
    Optional<String> name;

    @ConfigProperty(name = "fond.issuer.address")
    Optional<String> address;

    @ConfigProperty(name = "fond.issuer.email")
    Optional<String> email;

    /** Baris identitas penerbit. Kosong -> penanda jujur. */
    public List<String> lines() {
        List<String> out = new ArrayList<>();
        if (name.isEmpty() || name.get().isBlank()) {
            out.add("[Nama penerbit belum diisi]");
        } else {
            out.add(name.get());
        }
        address.filter(a -> !a.isBlank()).ifPresent(a -> {
            for (String line : a.split("\\n")) {
                if (!line.isBlank()) {
                    out.add(line.trim());
                }
            }
        });
        email.filter(e -> !e.isBlank()).ifPresent(out::add);
        return out;
    }
}
