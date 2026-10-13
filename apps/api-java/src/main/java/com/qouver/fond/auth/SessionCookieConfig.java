package com.qouver.fond.auth;

import jakarta.enterprise.context.ApplicationScoped;
import org.eclipse.microprofile.config.inject.ConfigProperty;

/**
 * Konfigurasi cookie sesi.
 *
 * `secure` harus true di produksi (cookie hanya via HTTPS). Di dev lokal
 * (http) di-set false agar login bisa diuji.
 */
@ApplicationScoped
public class SessionCookieConfig {

    @ConfigProperty(name = "fond.auth.cookie.secure", defaultValue = "true")
    boolean secure;

    public boolean secure() {
        return secure;
    }
}
