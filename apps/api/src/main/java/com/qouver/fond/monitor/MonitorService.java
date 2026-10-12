package com.qouver.fond.monitor;

import com.qouver.fond.common.ApiException;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;

/** Logika bisnis monitoring. */
@ApplicationScoped
public class MonitorService {

    @Inject
    MonitorRepository repository;

    public record MonitorStatus(
            long id,
            String name,
            String url,
            String kind,
            boolean active,
            Boolean up,
            Integer statusCode,
            Integer latencyMs,
            OffsetDateTime checkedAt,
            double uptime24h,
            String pushToken) {}

    @Transactional
    public List<MonitorStatus> statuses() {
        var latest = repository.latestStatuses();
        List<MonitorStatus> out = new ArrayList<>();
        for (var s : latest) {
            String token = "push".equals(s.kind())
                    ? repository.findPushToken(s.monitorId()).orElse(null)
                    : null;
            out.add(new MonitorStatus(
                    s.monitorId(),
                    s.name(),
                    s.url(),
                    s.kind(),
                    s.active(),
                    s.up(),
                    s.statusCode(),
                    s.latencyMs(),
                    s.checkedAt(),
                    repository.uptimePercent(s.monitorId(), 24),
                    token));
        }
        return out;
    }

    public List<Monitor> list() {
        return repository.findAll();
    }

    @Transactional
    public Monitor create(String name, String url, String kind, int intervalSec) {
        if (name == null || name.isBlank()) throw ApiException.badRequest("nama wajib");
        if (url == null || url.isBlank()) throw ApiException.badRequest("url wajib");
        String k = (kind == null || kind.isBlank()) ? "http" : kind;
        if (!k.equals("http") && !k.equals("push")) throw ApiException.badRequest("kind harus http|push");
        int iv = intervalSec <= 0 ? 60 : intervalSec;
        long id = repository.create(name.trim(), url.trim(), k, iv);
        if ("push".equals(k)) {
            repository.createPushToken(id);
        }
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("monitor tidak ditemukan"));
    }

    @Transactional
    public void delete(long id) {
        if (!repository.delete(id)) throw ApiException.notFound("monitor tidak ditemukan");
    }

    @Transactional
    public void setActive(long id, boolean active) {
        if (!repository.setActive(id, active)) throw ApiException.notFound("monitor tidak ditemukan");
    }

    public List<MonitorRepository.IncidentRow> incidents(int limit) {
        return repository.recentIncidents(Math.min(Math.max(limit, 1), 100));
    }

    /** Terima heartbeat push monitor. */
    @Transactional
    public void heartbeat(String token) {
        var monitorId = repository.monitorIdByToken(token);
        if (monitorId.isEmpty()) {
            throw ApiException.notFound("token tidak dikenal");
        }
        repository.touchHeartbeat(token);
    }
}
