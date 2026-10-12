package com.qouver.fond.monitor;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import org.jooq.DSLContext;
import org.jooq.Record;

/** Akses data monitoring via jOOQ (resultQuery). */
@ApplicationScoped
public class MonitorRepository {

    @Inject
    DSLContext dsl;

    // ── monitor ──

    public List<Monitor> findAll() {
        return dsl.resultQuery(
                        "SELECT id, name, url, kind, interval_sec, active, created_at " + "FROM monitor ORDER BY name")
                .fetch()
                .map(MonitorRepository::mapMonitor);
    }

    public List<Monitor> findActive() {
        return dsl.resultQuery("SELECT id, name, url, kind, interval_sec, active, created_at "
                        + "FROM monitor WHERE active = true ORDER BY name")
                .fetch()
                .map(MonitorRepository::mapMonitor);
    }

    public Optional<Monitor> findById(long id) {
        return dsl.resultQuery(
                        "SELECT id, name, url, kind, interval_sec, active, created_at " + "FROM monitor WHERE id = ?",
                        id)
                .fetchOptional()
                .map(MonitorRepository::mapMonitor);
    }

    public long create(String name, String url, String kind, int intervalSec) {
        Long id = dsl.resultQuery(
                        "INSERT INTO monitor (name, url, kind, interval_sec) VALUES (?, ?, ?, ?) RETURNING id",
                        name,
                        url,
                        kind,
                        intervalSec)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat monitor");
        }
        return id;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM monitor WHERE id = ?", id).execute() > 0;
    }

    public boolean setActive(long id, boolean active) {
        return dsl.resultQuery("UPDATE monitor SET active = ? WHERE id = ?", active, id)
                        .execute()
                > 0;
    }

    // ── hasil cek ──

    public void recordCheck(long monitorId, boolean up, Integer statusCode, Integer latencyMs, String error) {
        dsl.resultQuery(
                        "INSERT INTO check_result (monitor_id, up, status_code, latency_ms, error) "
                                + "VALUES (?, ?, ?, ?, ?)",
                        monitorId,
                        up,
                        statusCode,
                        latencyMs,
                        error)
                .execute();
    }

    /** Status + identitas tiap monitor (untuk halaman), satu query. */
    public record LatestStatus(
            long monitorId,
            String name,
            String url,
            String kind,
            boolean active,
            Boolean up,
            Integer statusCode,
            Integer latencyMs,
            OffsetDateTime checkedAt) {}

    public List<LatestStatus> latestStatuses() {
        return dsl.resultQuery("SELECT m.id AS monitor_id, m.name, m.url, m.kind, m.active, "
                        + "r.up, r.status_code, r.latency_ms, r.checked_at "
                        + "FROM monitor m "
                        + "LEFT JOIN LATERAL (SELECT up, status_code, latency_ms, checked_at "
                        + "  FROM check_result c WHERE c.monitor_id = m.id "
                        + "  ORDER BY checked_at DESC LIMIT 1) r ON true "
                        + "ORDER BY m.name")
                .fetch(r -> new LatestStatus(
                        r.get("monitor_id", Long.class),
                        r.get("name", String.class),
                        r.get("url", String.class),
                        r.get("kind", String.class),
                        Boolean.TRUE.equals(r.get("active", Boolean.class)),
                        r.get("up", Boolean.class),
                        r.get("status_code", Integer.class),
                        r.get("latency_ms", Integer.class),
                        r.get("checked_at", OffsetDateTime.class)));
    }

    /** Apakah N hasil cek terbaru monitor semuanya gagal (untuk histeresis). */
    public boolean recentAllDown(long monitorId, int n) {
        int limit = Math.max(n, 1);
        Boolean allDown = dsl.resultQuery(
                        "SELECT count(*) >= ? AND bool_and(up = false) "
                                + "FROM (SELECT up FROM check_result WHERE monitor_id = ? "
                                + "ORDER BY checked_at DESC, id DESC LIMIT ?) t",
                        limit,
                        monitorId,
                        limit)
                .fetchOne(0, Boolean.class);
        return Boolean.TRUE.equals(allDown);
    }

    /** Waktu hasil cek terbaru (untuk watchdog internal). */
    public OffsetDateTime latestCheckTime() {
        return dsl.resultQuery("SELECT max(checked_at) FROM check_result").fetchOne(0, OffsetDateTime.class);
    }

    /** Uptime persen dalam N jam terakhir; -1.0 bila belum ada data (unknown). */
    public double uptimePercent(long monitorId, int hours) {
        Long total = dsl.resultQuery(
                        "SELECT count(*) FROM check_result WHERE monitor_id = ? AND checked_at > now() - (? || ' hours')::interval",
                        monitorId,
                        hours)
                .fetchOne(0, Long.class);
        if (total == null || total == 0) {
            return -1.0;
        }
        Long up = dsl.resultQuery(
                        "SELECT count(*) FROM check_result WHERE monitor_id = ? AND up = true AND checked_at > now() - (? || ' hours')::interval",
                        monitorId,
                        hours)
                .fetchOne(0, Long.class);
        long u = up == null ? 0 : up;
        return (u * 100.0) / total;
    }

    /** Insiden terbuka (belum resolved) untuk monitor. */
    public Optional<Long> openIncident(long monitorId) {
        Long id = dsl.resultQuery(
                        "SELECT id FROM incident WHERE monitor_id = ? AND resolved_at IS NULL "
                                + "ORDER BY started_at DESC LIMIT 1",
                        monitorId)
                .fetchOne(0, Long.class);
        return Optional.ofNullable(id);
    }

    public void openIncident(long monitorId, String cause) {
        dsl.resultQuery("INSERT INTO incident (monitor_id, cause) VALUES (?, ?)", monitorId, cause)
                .execute();
    }

    public void resolveIncident(long incidentId) {
        dsl.resultQuery("UPDATE incident SET resolved_at = now() WHERE id = ?", incidentId)
                .execute();
    }

    public record IncidentRow(
            long id,
            long monitorId,
            String monitorName,
            OffsetDateTime startedAt,
            OffsetDateTime resolvedAt,
            String cause) {}

    public List<IncidentRow> recentIncidents(int limit) {
        return dsl.resultQuery(
                        "SELECT i.id, i.monitor_id, m.name AS monitor_name, i.started_at, i.resolved_at, i.cause "
                                + "FROM incident i JOIN monitor m ON m.id = i.monitor_id "
                                + "ORDER BY i.started_at DESC LIMIT ?",
                        limit)
                .fetch(r -> new IncidentRow(
                        r.get("id", Long.class),
                        r.get("monitor_id", Long.class),
                        r.get("monitor_name", String.class),
                        r.get("started_at", OffsetDateTime.class),
                        r.get("resolved_at", OffsetDateTime.class),
                        r.get("cause", String.class)));
    }

    // ── push heartbeat ──

    /** Buat token push sekali saat monitor push dibuat. */
    public String createPushToken(long monitorId) {
        String token = java.util.UUID.randomUUID().toString().replace("-", "");
        dsl.resultQuery("INSERT INTO push_heartbeat (monitor_id, token) VALUES (?, ?)", monitorId, token)
                .execute();
        return token;
    }

    /** Token push monitor (baca-saja; LIMIT 1 agar aman walau ada baris duplikat lama). */
    public Optional<String> findPushToken(long monitorId) {
        return Optional.ofNullable(
                dsl.resultQuery("SELECT token FROM push_heartbeat WHERE monitor_id = ? LIMIT 1", monitorId)
                        .fetchOne(0, String.class));
    }

    public Optional<Long> monitorIdByToken(String token) {
        Long id = dsl.resultQuery("SELECT monitor_id FROM push_heartbeat WHERE token = ?", token)
                .fetchOne(0, Long.class);
        return Optional.ofNullable(id);
    }

    public void touchHeartbeat(String token) {
        dsl.resultQuery("UPDATE push_heartbeat SET last_seen_at = now() WHERE token = ?", token)
                .execute();
    }

    public OffsetDateTime lastHeartbeat(long monitorId) {
        return dsl.resultQuery("SELECT last_seen_at FROM push_heartbeat WHERE monitor_id = ? LIMIT 1", monitorId)
                .fetchOne(0, OffsetDateTime.class);
    }

    // ── retensi ──

    public int purgeOldChecks(int days) {
        return dsl.resultQuery("DELETE FROM check_result WHERE checked_at < now() - (? || ' days')::interval", days)
                .execute();
    }

    private static Monitor mapMonitor(Record r) {
        return new Monitor(
                r.get("id", Long.class),
                r.get("name", String.class),
                r.get("url", String.class),
                r.get("kind", String.class),
                r.get("interval_sec", Integer.class),
                Boolean.TRUE.equals(r.get("active", Boolean.class)),
                r.get("created_at", OffsetDateTime.class));
    }
}
