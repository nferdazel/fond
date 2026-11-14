<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { serverApi } from '$lib/server';
  import { monitorApi } from '$lib/monitors';
  import type { MonitorStatus, Incident } from '$lib/monitors';
  import { t, i18n } from '$lib/i18n.svelte';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ServerScene from '$components/ServerScene.svelte';
  import Sparkline from '$components/Sparkline.svelte';

  const HISTORY = 40; // buffer data points for sparkline oscilloscope

  const cachedStatus = serverApi.getCached();
  const cachedMonitors = monitorApi.getCached();
  const cachedIncidents = monitorApi.getCachedIncidents();

  let host = $state<HostMetrics | null>(cachedStatus?.host ?? null);
  let services = $state<ServiceHealth[]>(cachedStatus?.services ?? []);
  let monitors = $state<MonitorStatus[]>(cachedMonitors ?? []);
  let incidents = $state<Incident[]>(cachedIncidents ?? []);
  let loading = $state(!cachedStatus && !cachedMonitors);
  let error = $state('');
  let live = $state(false);
  let lastRefresh = $state<string>('');
  let clientRtt = $state<number | null>(null);
  let copiedTokenId = $state<number | null>(null);

  async function measureClientRtt() {
    const t0 = performance.now();
    try {
      const res = await fetch('/api/ping', { cache: 'no-store' });
      if (res.ok) {
        clientRtt = Math.round(performance.now() - t0);
      }
    } catch {
      // Offline fallback
    }
  }

  // Realtime metric history buffers
  let loads = $state<number[]>(cachedStatus?.host ? [cachedStatus.host.load1] : []);
  let memPct = $state<number[]>(
    cachedStatus?.host && cachedStatus.host.memTotalKb
      ? [
          ((cachedStatus.host.memTotalKb - cachedStatus.host.memAvailableKb) /
            cachedStatus.host.memTotalKb) *
            100
        ]
      : []
  );
  let diskPct = $state<number[]>(
    cachedStatus?.host && cachedStatus.host.diskTotalBytes
      ? [
          ((cachedStatus.host.diskTotalBytes - cachedStatus.host.diskFreeBytes) /
            cachedStatus.host.diskTotalBytes) *
            100
        ]
      : []
  );

  function push(buf: number[], v: number): number[] {
    const next = buf.concat(v);
    return next.length > HISTORY ? next.slice(next.length - HISTORY) : next;
  }

  function applyMetrics(h: HostMetrics) {
    host = h;
    loads = push(loads, h.load1);
    memPct = push(
      memPct,
      h.memTotalKb ? ((h.memTotalKb - h.memAvailableKb) / h.memTotalKb) * 100 : 0
    );
    diskPct = push(
      diskPct,
      h.diskTotalBytes ? ((h.diskTotalBytes - h.diskFreeBytes) / h.diskTotalBytes) * 100 : 0
    );
    lastRefresh = new Date().toLocaleTimeString([], {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit'
    });
  }

  async function load(quiet = false) {
    if (!quiet && !host && monitors.length === 0) {
      loading = true;
    }
    error = '';
    try {
      const [st, mons, incs] = await Promise.all([
        serverApi.status(),
        monitorApi.list(),
        monitorApi.incidents()
      ]);
      services = st.services;
      applyMetrics(st.host);
      monitors = mons;
      incidents = incs;
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  let closeStream: (() => void) | null = null;

  onMount(() => {
    load(cachedStatus !== undefined || cachedMonitors !== undefined);
    measureClientRtt();
    const rttTimer = setInterval(measureClientRtt, 12000);

    closeStream = serverApi.openStream(
      (m) => {
        services = m.services;
        applyMetrics(m.host);
        live = true;
      },
      () => (live = false)
    );
    return () => {
      clearInterval(rttTimer);
      closeStream?.();
    };
  });

  function gb(bytes: number): string {
    return (bytes / 1024 / 1024 / 1024).toFixed(1) + ' GB';
  }
  function mb(kb: number): string {
    return Math.round(kb / 1024) + ' MB';
  }

  function copyPushToken(id: number, token: string | null) {
    if (!token) return;
    navigator.clipboard?.writeText(token);
    copiedTokenId = id;
    setTimeout(() => {
      if (copiedTokenId === id) copiedTokenId = null;
    }, 2000);
  }

  function formatCheckedTime(iso: string | null): string {
    if (!iso) return '—';
    try {
      const d = new Date(iso);
      const now = Date.now();
      const diffSec = Math.max(0, Math.round((now - d.getTime()) / 1000));
      if (diffSec < 60) return `${diffSec}s ago`;
      if (diffSec < 3600) return `${Math.floor(diffSec / 60)}m ago`;
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    } catch {
      return '—';
    }
  }

  type MonitorCategory = 'api' | 'web';
  let activeFilter = $state<'all' | MonitorCategory>('all');

  function categorizeMonitor(m: MonitorStatus): MonitorCategory | 'infra' {
    const name = m.name.toLowerCase();
    if (name.endsWith(' api') || name.includes(' api')) return 'api';
    if (name.endsWith(' web') || name.includes(' web')) return 'web';
    return 'infra';
  }

  const apiMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'api'));
  const webMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'web'));
  const appMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) !== 'infra'));

  const sections = $derived(
    [
      { id: 'api' as const, title: t('server.secApi'), items: apiMonitors },
      { id: 'web' as const, title: t('server.secWeb'), items: webMonitors }
    ].filter((s) => (activeFilter === 'all' || s.id === activeFilter) && s.items.length > 0)
  );

  const dbMonitor = $derived(
    monitors.find(
      (m) => m.name.toLowerCase().includes('database') || m.name.toLowerCase().includes('postgres')
    ) ?? null
  );
  const backupMonitor = $derived(
    monitors.find((m) => m.name.toLowerCase().includes('backup')) ?? null
  );

  // A monitor that was never checked has up === null: unknown, not down.
  const checkedMonitors = $derived(appMonitors.filter((m) => m.up !== null));
  const upCount = $derived(checkedMonitors.filter((m) => m.up === true).length);
  const faultCount = $derived(checkedMonitors.length - upCount);

  function formatIncident(inc: { startedAt: string; resolvedAt: string | null }): string {
    const start = new Date(inc.startedAt);
    const dur = inc.resolvedAt
      ? Math.round((new Date(inc.resolvedAt).getTime() - start.getTime()) / 60000)
      : null;
    const when = start.toLocaleString(i18n.intlLocale(), {
      day: '2-digit',
      month: 'short',
      hour: '2-digit',
      minute: '2-digit'
    });
    return dur === null ? `${when} · ${t('server.ongoing')}` : `${when} · ${dur}m`;
  }

  // A metric that was never sampled must read as unknown, not as zero-and-healthy.
  // memTotalKb is the reliable "the host was actually sampled" signal.
  const hasHost = $derived(!!host && host.memTotalKb > 0);
  const hasMem = hasHost;
  const hasDisk = $derived(!!host && host.diskTotalBytes > 0);
  const memUsedPct = $derived(
    host && host.memTotalKb ? (host.memTotalKb - host.memAvailableKb) / host.memTotalKb : 0
  );
  const diskUsedPct = $derived(
    host && host.diskTotalBytes
      ? (host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes
      : 0
  );
  const loadPct = $derived(host ? Math.min(100, Math.round((host.load1 / 2) * 100)) : 0);
</script>

<svelte:head>
  <title>{t('server.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('server.eyebrow')} title={t('server.title')}>
  <button onclick={() => load()} disabled={loading}>{t('common.reload')}</button>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <p class="muted">{t('app.loading')}</p>
{:else if host}
  <div class="page">
    <!-- Telemetry Header Banner -->
    <div class="telemetry-bar" role="region" aria-label={t('server.telemetryRegion')}>
      <div class="telemetry-left">
        <!-- Live SSE Pulsing Beacon -->
        <div class="telemetry-badge" class:live class:dead={!live}>
          <span class="beacon" aria-hidden="true">
            <span class="beacon-core"></span>
            <span class="beacon-ring"></span>
          </span>
          <span class="beacon-label">
            {live ? 'STREAM: LIVE SSE' : 'STREAM: OFFLINE'}
          </span>
        </div>

        <!-- Client RTT Latency Instrument -->
        <div class="telemetry-item">
          <span class="item-label">RTT LATENCY</span>
          {#if clientRtt !== null}
            <span
              class="rtt-pill"
              class:fast={clientRtt < 120}
              class:medium={clientRtt >= 120 && clientRtt <= 350}
              class:slow={clientRtt > 350}
              title="Actual Round Trip Time from browser to Fond Server"
            >
              <span class="rtt-dot"></span>
              <strong>{clientRtt}</strong><span class="unit">ms</span>
            </span>
          {:else}
            <span class="item-muted">—</span>
          {/if}
        </div>

        <!-- Precision Clock Timestamp -->
        <div class="telemetry-item clock-item">
          <span class="item-label">SYNC TIME</span>
          <span class="item-val">{lastRefresh || '—'}</span>
        </div>
      </div>

      <div class="telemetry-right">
        <div
          class="telemetry-summary"
          class:all-up={checkedMonitors.length > 0 && faultCount === 0}
          class:has-down={faultCount > 0}
        >
          <span class="summary-icon">{faultCount > 0 ? '▲' : '●'}</span>
          <span class="summary-text">
            {checkedMonitors.length === 0
              ? `${appMonitors.length} monitors · awaiting first check`
              : t('server.servicesUp', { up: upCount, total: appMonitors.length })}
          </span>
          <span class="summary-pill">
            {checkedMonitors.length === 0
              ? 'NO DATA'
              : faultCount === 0
                ? 'NOMINAL'
                : `${faultCount} FAULT`}
          </span>
        </div>
      </div>
    </div>

    <!-- Main Grid: Left Topology Canvas & Instruments, Right Monitor Rack -->
    <div class="grid">
      <section class="left">
        <ServerScene
          {services}
          {host}
          {dbMonitor}
          {backupMonitor}
          gateway={{ up: live, millis: clientRtt }}
        />

        <!-- Industrial Telemetry Instruments (Analog/Digital Gauges) -->
        <div class="metrics">
          <!-- 1. CPU Load Average Instrument -->
          <div class="meter-card">
            <div class="meter-header">
              <div class="meter-id">
                <span class="meter-tag">M-01</span>
                <span class="meter-label">{t('server.load')}</span>
              </div>
              <span
                class="meter-status"
                class:elevated={hasHost && host.load1 >= 1.2 && host.load1 < 1.8}
                class:critical={hasHost && host.load1 >= 1.8}
              >
                {!hasHost
                  ? 'NO DATA'
                  : host.load1 >= 1.8
                    ? 'OVERLOAD'
                    : host.load1 >= 1.2
                      ? 'ELEVATED'
                      : 'NOMINAL'}
              </span>
            </div>

            <div class="meter-readout">
              <div class="meter-val-group">
                <strong class="meter-hero-val">{hasHost ? host.load1.toFixed(2) : 'n/a'}</strong>
                {#if hasHost}<span class="meter-unit">/ 2.00 MAX</span>{/if}
              </div>
              <span class="meter-pct-badge">{hasHost ? `${loadPct}%` : 'n/a'}</span>
            </div>

            <!-- Precision Segmented LED Gauge -->
            <div class="meter-led-bar" aria-hidden="true">
              {#each Array(10) as _, i}
                <span
                  class="led-seg"
                  class:active={loadPct >= (i + 1) * 10}
                  class:warn={i >= 6}
                  class:crit={i >= 8}
                ></span>
              {/each}
            </div>

            <!-- Integrated Oscilloscope Sparkline -->
            <div class="meter-scope">
              <Sparkline values={loads} max={2} color="var(--accent)" height={34} />
            </div>

            <!-- Tabular Sub-Metrics -->
            <div class="meter-telemetry-table">
              <div class="telemetry-cell">
                <span class="cell-label">1 MIN</span>
                <span class="cell-val">{hasHost ? host.load1.toFixed(2) : 'n/a'}</span>
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">5 MIN</span>
                <span class="cell-val">{hasHost ? host.load5.toFixed(2) : 'n/a'}</span>
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">15 MIN</span>
                <span class="cell-val">{hasHost ? host.load15.toFixed(2) : 'n/a'}</span>
              </div>
            </div>
          </div>

          <!-- 2. Memory Allocation Instrument -->
          <div class="meter-card">
            <div class="meter-header">
              <div class="meter-id">
                <span class="meter-tag">M-02</span>
                <span class="meter-label">{t('server.memory')}</span>
              </div>
              <span
                class="meter-status"
                class:elevated={hasMem && memUsedPct >= 0.8 && memUsedPct < 0.9}
                class:critical={hasMem && memUsedPct >= 0.9}
              >
                {!hasMem
                  ? 'NO DATA'
                  : memUsedPct >= 0.9
                    ? 'PRESSURE'
                    : memUsedPct >= 0.8
                      ? 'ELEVATED'
                      : 'HEALTHY'}
              </span>
            </div>

            <div class="meter-readout">
              <div class="meter-val-group">
                <strong class="meter-hero-val"
                  >{hasMem ? `${(memUsedPct * 100).toFixed(0)}%` : 'n/a'}</strong
                >
                {#if hasMem}<span class="meter-unit">USED</span>{/if}
              </div>
              <span class="meter-sub-val"
                >{hasMem ? mb(host.memTotalKb - host.memAvailableKb) : ''}</span
              >
            </div>

            <!-- Precision Segmented LED Gauge -->
            <div class="meter-led-bar" aria-hidden="true">
              {#each Array(10) as _, i}
                <span
                  class="led-seg ok-mode"
                  class:active={memUsedPct * 100 >= (i + 1) * 10}
                  class:warn={i >= 7}
                  class:crit={i >= 9}
                ></span>
              {/each}
            </div>

            <!-- Integrated Oscilloscope Sparkline -->
            <div class="meter-scope">
              <Sparkline values={memPct} max={100} color="var(--ok)" height={34} />
            </div>

            <!-- Tabular Sub-Metrics -->
            <div class="meter-telemetry-table">
              <div class="telemetry-cell">
                <span class="cell-label">FREE</span>
                <span class="cell-val">{hasMem ? mb(host.memAvailableKb) : 'n/a'}</span>
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">USED</span>
                <span class="cell-val"
                  >{hasMem ? mb(host.memTotalKb - host.memAvailableKb) : 'n/a'}</span
                >
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">TOTAL</span>
                <span class="cell-val">{hasMem ? mb(host.memTotalKb) : 'n/a'}</span>
              </div>
            </div>
          </div>

          <!-- 3. Disk Storage Volume Instrument -->
          <div class="meter-card">
            <div class="meter-header">
              <div class="meter-id">
                <span class="meter-tag">M-03</span>
                <span class="meter-label">{t('server.disk')}</span>
              </div>
              <span
                class="meter-status"
                class:elevated={hasDisk && diskUsedPct >= 0.75 && diskUsedPct < 0.85}
                class:critical={hasDisk && diskUsedPct >= 0.85}
              >
                {!hasDisk
                  ? 'NO DATA'
                  : diskUsedPct >= 0.85
                    ? 'CRITICAL'
                    : diskUsedPct >= 0.75
                      ? 'WARNING'
                      : 'NORMAL'}
              </span>
            </div>

            <div class="meter-readout">
              <div class="meter-val-group">
                <strong class="meter-hero-val" class:bad={hasDisk && diskUsedPct > 0.85}>
                  {hasDisk ? `${(diskUsedPct * 100).toFixed(0)}%` : 'n/a'}
                </strong>
                {#if hasDisk}<span class="meter-unit">USED</span>{/if}
              </div>
              <span class="meter-sub-val"
                >{hasDisk ? gb(host.diskTotalBytes - host.diskFreeBytes) : ''}</span
              >
            </div>

            <!-- Precision Segmented LED Gauge -->
            <div class="meter-led-bar" aria-hidden="true">
              {#each Array(10) as _, i}
                <span
                  class="led-seg"
                  class:active={diskUsedPct * 100 >= (i + 1) * 10}
                  class:warn={i >= 7}
                  class:crit={i >= 8}
                ></span>
              {/each}
            </div>

            <!-- Integrated Oscilloscope Sparkline -->
            <div class="meter-scope">
              <Sparkline
                values={diskPct}
                max={100}
                color={diskUsedPct > 0.85 ? 'var(--danger)' : 'var(--text-muted)'}
                height={34}
              />
            </div>

            <!-- Tabular Sub-Metrics -->
            <div class="meter-telemetry-table">
              <div class="telemetry-cell">
                <span class="cell-label">FREE</span>
                <span class="cell-val">{hasDisk ? gb(host.diskFreeBytes) : 'n/a'}</span>
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">USED</span>
                <span class="cell-val"
                  >{hasDisk ? gb(host.diskTotalBytes - host.diskFreeBytes) : 'n/a'}</span
                >
              </div>
              <div class="telemetry-cell">
                <span class="cell-label">TOTAL</span>
                <span class="cell-val">{hasDisk ? gb(host.diskTotalBytes) : 'n/a'}</span>
              </div>
            </div>
          </div>
        </div>
      </section>

      <!-- Right Column: High-Density Monitor Rack -->
      <section class="right">
        <div class="right-header">
          <div class="header-title-group">
            <span class="rack-tag">{t('server.monitorRack')}</span>
            <h2>{t('server.monitorsTitle')}</h2>
          </div>
          <span class="monitors-total">
            {upCount} / {appMonitors.length}
            {t('server.up').toUpperCase()}
          </span>
        </div>

        <!-- Precision Segment Filter Tabs -->
        <div class="filter-tabs" role="tablist" aria-label="Filter monitor category">
          <button
            type="button"
            role="tab"
            aria-selected={activeFilter === 'all'}
            class:active={activeFilter === 'all'}
            onclick={() => (activeFilter = 'all')}
          >
            <span>{t('server.filterAll')}</span>
            <span class="count">{appMonitors.length}</span>
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeFilter === 'api'}
            class:active={activeFilter === 'api'}
            onclick={() => (activeFilter = 'api')}
          >
            <span>{t('server.filterApi')}</span>
            <span class="count">{apiMonitors.length}</span>
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeFilter === 'web'}
            class:active={activeFilter === 'web'}
            onclick={() => (activeFilter = 'web')}
          >
            <span>{t('server.filterWeb')}</span>
            <span class="count">{webMonitors.length}</span>
          </button>
        </div>

        <!-- High-Density Streamlined Service Monitor Cards -->
        {#if appMonitors.length === 0}
          <p class="rack-empty muted">{t('server.emptyServices')}</p>
        {/if}
        <div class="monitor-sections">
          {#each sections as sec (sec.id)}
            <div class="section-group">
              <div class="sec-head">
                <span class="sec-title">{sec.title}</span>
                <span class="sec-count">
                  {sec.items.filter((m) => m.up === true).length}/{sec.items.length} ACTIVE
                </span>
              </div>
              <ul class="services">
                {#each sec.items as m (m.id)}
                  <li class:down={m.up === false} class:unknown={m.up === null}>
                    <!-- Precision Industrial LED Indicator -->
                    <div class="svc-status-wrapper">
                      <span
                        class="led-beacon"
                        class:ok={m.up === true}
                        class:down={m.up === false}
                        class:unk={m.up === null}
                        title={m.up === true
                          ? t('server.up')
                          : m.up === false
                            ? t('server.down')
                            : t('server.pending')}
                        aria-hidden="true"
                      >
                        <span class="led-core"></span>
                        <span class="led-halo"></span>
                      </span>
                    </div>

                    <!-- Service Identification & Category Tag -->
                    <div class="svc-info">
                      <div class="svc-title-row">
                        <span class="svc-name" title={m.name}>{m.name}</span>
                        <span class="svc-type-pill">{m.kind.toUpperCase()}</span>
                      </div>
                      <div class="svc-sub-row">
                        <span class="svc-checked" title="Last checked">
                          {formatCheckedTime(m.checkedAt)}
                        </span>
                        {#if m.statusCode}
                          <span
                            class="http-pill"
                            class:http-ok={m.statusCode >= 200 && m.statusCode < 300}
                            class:http-err={m.statusCode >= 400}
                          >
                            HTTP {m.statusCode}
                          </span>
                        {/if}
                      </div>
                    </div>

                    <!-- Telemetry: Realtime Latency & Uptime -->
                    <div class="svc-telemetry">
                      <div class="svc-rtt" title="Round Trip Time / Latency">
                        {#if m.latencyMs !== null}
                          <span
                            class="rtt-val"
                            class:fast={m.latencyMs < 120}
                            class:slow={m.latencyMs >= 120 && m.latencyMs <= 400}
                            class:crit={m.latencyMs > 400}
                          >
                            <strong>{m.latencyMs}</strong><span class="unit">ms</span>
                          </span>
                        {:else if m.kind === 'push'}
                          <span class="rtt-tag">HEARTBEAT</span>
                        {:else if m.kind === 'tcp'}
                          <span class="rtt-tag">TCP SOCKET</span>
                        {:else}
                          <span class="rtt-muted">—</span>
                        {/if}
                      </div>

                      <div class="svc-uptime" title={t('server.uptime24hTitle')}>
                        {#if m.uptime24h < 0}
                          <span class="uptime-muted">{t('server.noData')}</span>
                        {:else}
                          <span class="uptime-val" class:bad={m.uptime24h < 95}>
                            {m.uptime24h.toFixed(1)}%
                          </span>
                        {/if}
                      </div>
                    </div>

                    <!-- Action Button / Push Token -->
                    <div class="svc-action">
                      {#if m.kind === 'push' && m.pushToken}
                        <button
                          type="button"
                          class="action-btn token-btn"
                          class:copied={copiedTokenId === m.id}
                          title={t('server.copyToken')}
                          onclick={() => copyPushToken(m.id, m.pushToken)}
                        >
                          {copiedTokenId === m.id ? 'COPIED' : 'TOKEN'}
                        </button>
                      {:else if m.url.startsWith('http://') || m.url.startsWith('https://')}
                        <a
                          class="action-link"
                          href={m.url}
                          target="_blank"
                          rel="noopener"
                          title="Open Endpoint"
                        >
                          OPEN ↗
                        </a>
                      {/if}
                    </div>
                  </li>
                {/each}
              </ul>
            </div>
          {/each}

          <!-- Incident Stream Log -->
          {#if incidents.length > 0}
            <div class="incidents-group">
              <div class="sec-head">
                <span class="sec-title">{t('server.incidentsTitle')}</span>
                <span class="incident-alert-pill">{incidents.length} EVENTS</span>
              </div>
              <ul class="incidents">
                {#each incidents.slice(0, 6) as inc (inc.id)}
                  <li>
                    <span class="inc-status-dot" class:active={!inc.resolvedAt}></span>
                    <span class="inc-name">{inc.monitorName}</span>
                    <span class="inc-time">{formatIncident(inc)}</span>
                  </li>
                {/each}
              </ul>
            </div>
          {/if}
        </div>
      </section>
    </div>
  </div>
{:else}
  <p class="muted">{t('app.loading')}</p>
{/if}

<style>
  .muted {
    color: var(--text-muted);
  }

  .page {
    display: flex;
    flex-direction: column;
    flex: 1 1 auto;
    min-height: 0;
    gap: var(--space-3);
  }

  /* =========================================================================
     1. Telemetry Console Header Bar
     ========================================================================= */
  .telemetry-bar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: var(--space-3);
    padding: 0.55rem 0.85rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    flex-wrap: wrap;
    flex: none;
  }

  .telemetry-left {
    display: flex;
    align-items: center;
    gap: var(--space-4);
    flex-wrap: wrap;
  }

  .telemetry-badge {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    padding: 3px 8px;
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    font-size: 0.72rem;
    font-family: var(--font-mono);
    font-weight: 700;
    letter-spacing: 0.04em;
  }

  .telemetry-badge.live {
    border-color: var(--ok);
    color: var(--ok);
    background: var(--ok-soft, rgba(31, 122, 77, 0.12));
  }

  .telemetry-badge.dead {
    border-color: var(--danger);
    color: var(--danger);
    background: var(--danger-soft, rgba(165, 39, 31, 0.12));
  }

  /* Pulsing LED Beacon */
  .beacon {
    position: relative;
    width: 8px;
    height: 8px;
    display: inline-block;
  }

  .beacon-core {
    position: absolute;
    inset: 0;
    border-radius: 50%;
    background: currentColor;
  }

  .beacon-ring {
    position: absolute;
    inset: -3px;
    border-radius: 50%;
    border: 1.5px solid currentColor;
    opacity: 0;
  }

  .telemetry-badge.live .beacon-ring {
    animation: beaconPulse 2s cubic-bezier(0.24, 0, 0.38, 1) infinite;
  }

  @keyframes beaconPulse {
    0% {
      transform: scale(0.6);
      opacity: 0.9;
    }
    60% {
      transform: scale(1.8);
      opacity: 0;
    }
    100% {
      transform: scale(1.8);
      opacity: 0;
    }
  }

  .telemetry-item {
    display: flex;
    align-items: center;
    gap: 6px;
    font-family: var(--font-mono);
    font-size: 0.75rem;
  }

  .item-label {
    font-size: 0.66rem;
    font-weight: 700;
    letter-spacing: 0.06em;
    color: var(--text-muted);
  }

  .item-val {
    font-weight: 700;
    color: var(--text);
  }

  .rtt-pill {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    padding: 1px 7px;
    border-radius: 2px;
    border: 1px solid var(--line);
    background: var(--surface-2);
    font-size: 0.73rem;
  }

  .rtt-dot {
    width: 5px;
    height: 5px;
    border-radius: 50%;
    background: currentColor;
  }

  .rtt-pill.fast {
    color: var(--ok);
    border-color: var(--ok);
  }

  .rtt-pill.medium {
    color: var(--accent);
    border-color: var(--accent);
  }

  .rtt-pill.slow {
    color: var(--danger);
    border-color: var(--danger);
  }

  .rtt-pill strong {
    font-weight: 700;
  }

  .rtt-pill .unit {
    font-size: 0.65rem;
    opacity: 0.8;
  }

  .item-muted {
    color: var(--text-muted);
  }

  .telemetry-right {
    display: flex;
    align-items: center;
    gap: var(--space-3);
  }

  .telemetry-summary {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    padding: 3px 8px;
    border-radius: var(--radius-sm);
    font-size: 0.74rem;
    font-family: var(--font-mono);
    border: 1px solid var(--line);
    background: var(--surface-2);
  }

  .telemetry-summary.all-up {
    color: var(--ok);
    border-color: var(--ok);
    background: var(--ok-soft, rgba(31, 122, 77, 0.12));
  }

  .telemetry-summary.has-down {
    color: var(--danger);
    border-color: var(--danger);
    background: var(--danger-soft, rgba(165, 39, 31, 0.12));
  }

  .summary-icon {
    font-size: 0.6rem;
  }

  .summary-text {
    font-weight: 600;
  }

  .summary-pill {
    font-size: 0.66rem;
    font-weight: 800;
    letter-spacing: 0.06em;
    padding: 1px 4px;
    border-radius: 2px;
    background: var(--surface);
    border: 1px solid currentColor;
  }

  /* =========================================================================
     2. Layout Grid: Canvas + Instruments (Left), Monitor Rack (Right)
     ========================================================================= */
  .grid {
    display: grid;
    grid-template-columns: 1fr 22.5rem;
    gap: var(--space-4);
    align-items: stretch;
  }

  @media (max-width: 960px) {
    .grid {
      grid-template-columns: 1fr;
    }
  }

  .left {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    min-width: 0;
  }

  @media (min-width: 961px) {
    .grid {
      flex: 1 1 auto;
      min-height: 0;
    }
    .left {
      min-height: 0;
      height: 100%;
    }
    .left :global(.scene-container) {
      flex: 1 1 auto;
      min-height: 380px;
      height: 100%;
      max-height: none;
    }
    .right {
      display: flex;
      flex-direction: column;
      min-height: 0;
      max-height: 100%;
    }
    .right .monitor-sections {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
    }
  }

  .right {
    min-width: 0;
  }

  /* =========================================================================
     3. Industrial Analog/Digital Host Instruments
     ========================================================================= */
  .metrics {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: var(--space-3);
    flex: none;
  }

  @media (max-width: 680px) {
    .metrics {
      grid-template-columns: 1fr;
    }
  }

  .meter-card {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0.75rem 0.85rem;
    display: flex;
    flex-direction: column;
    gap: 7px;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.04);
    transition: border-color var(--motion);
  }

  .meter-card:hover {
    border-color: var(--accent);
  }

  .meter-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
  }

  .meter-id {
    display: flex;
    align-items: center;
    gap: 5px;
  }

  .meter-tag {
    font-family: var(--font-mono);
    font-size: 0.65rem;
    font-weight: 700;
    color: var(--accent);
    background: var(--surface-2);
    padding: 1px 4px;
    border-radius: 2px;
    border: 1px solid var(--line);
  }

  .meter-label {
    font-size: var(--fs-label);
    text-transform: uppercase;
    letter-spacing: 0.08em;
    font-weight: 700;
    color: var(--text-muted);
  }

  .meter-status {
    font-family: var(--font-mono);
    font-size: 0.65rem;
    font-weight: 700;
    letter-spacing: 0.04em;
    color: var(--ok);
  }

  .meter-status.elevated {
    color: var(--accent);
  }

  .meter-status.critical {
    color: var(--danger);
  }

  .meter-readout {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
  }

  .meter-val-group {
    display: flex;
    align-items: baseline;
    gap: 5px;
  }

  .meter-hero-val {
    font-size: 1.45rem;
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
    font-family: var(--font-mono);
    color: var(--text);
    line-height: 1;
  }

  .meter-hero-val.bad {
    color: var(--danger);
  }

  .meter-unit {
    font-family: var(--font-mono);
    font-size: 0.68rem;
    font-weight: 600;
    color: var(--text-muted);
  }

  .meter-pct-badge {
    font-family: var(--font-mono);
    font-size: 0.76rem;
    font-weight: 700;
    color: var(--accent);
  }

  .meter-sub-val {
    font-family: var(--font-mono);
    font-size: 0.72rem;
    font-weight: 600;
    color: var(--text-muted);
  }

  /* Segmented LED Gauge Bar */
  .meter-led-bar {
    display: flex;
    gap: 3px;
    height: 7px;
    background: var(--surface-2);
    padding: 2px;
    border: 1px solid var(--line);
    border-radius: 2px;
  }

  .led-seg {
    flex: 1;
    background: rgba(0, 0, 0, 0.08);
    border-radius: 1px;
    transition: background 0.15s ease;
  }

  :global([data-theme='dark']) .led-seg {
    background: rgba(255, 255, 255, 0.08);
  }

  .led-seg.active {
    background: var(--accent);
  }

  .led-seg.ok-mode.active {
    background: var(--ok);
  }

  .led-seg.active.warn {
    background: var(--accent);
  }

  .led-seg.active.crit {
    background: var(--danger);
  }

  /* Oscilloscope Viewport */
  .meter-scope {
    border: 1px solid var(--line);
    border-radius: 2px;
    background: var(--canvas);
    padding: 2px;
    overflow: hidden;
  }

  /* Tabular Sub-Metrics Strip */
  .meter-telemetry-table {
    display: flex;
    justify-content: space-between;
    align-items: center;
    border-top: 1px dashed var(--line);
    padding-top: 5px;
    margin-top: 2px;
    font-family: var(--font-mono);
    font-size: 0.7rem;
  }

  .telemetry-cell {
    display: flex;
    flex-direction: column;
    gap: 1px;
  }

  .cell-label {
    font-size: 0.62rem;
    font-weight: 600;
    color: var(--text-muted);
    letter-spacing: 0.04em;
  }

  .cell-val {
    font-weight: 700;
    color: var(--text);
  }

  /* =========================================================================
     4. Streamlined Monitor List (Right Column)
     ========================================================================= */
  .right-header {
    display: flex;
    justify-content: space-between;
    align-items: flex-end;
    margin-bottom: var(--space-2);
  }

  .header-title-group {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .rack-tag {
    font-family: var(--font-mono);
    font-size: 0.65rem;
    font-weight: 700;
    color: var(--accent);
    letter-spacing: 0.06em;
  }

  .right-header h2 {
    font-size: var(--fs-h2);
    margin: 0;
  }

  .monitors-total {
    font-family: var(--font-mono);
    font-size: 0.74rem;
    font-weight: 700;
    color: var(--text-muted);
    letter-spacing: 0.04em;
  }

  /* Precision Filter Tabs */
  .filter-tabs {
    display: flex;
    gap: 3px;
    background: var(--surface-2);
    padding: 3px;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    margin-bottom: var(--space-3);
    flex: none;
  }

  .filter-tabs button {
    flex: 1;
    min-height: 32px;
    padding: 0.25rem 0.45rem;
    font-size: 0.74rem;
    font-weight: 600;
    font-family: var(--font-sans);
    border: 1px solid transparent;
    background: transparent;
    border-radius: calc(var(--radius-sm) - 1px);
    color: var(--text-muted);
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 0.35rem;
    transition: all var(--motion);
  }

  .filter-tabs button:hover {
    color: var(--text);
    background: var(--surface);
  }

  .filter-tabs button.active {
    background: var(--surface);
    color: var(--text);
    font-weight: 700;
    border-color: var(--line);
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.06);
    border-bottom: 2px solid var(--accent);
  }

  .count {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
    font-size: 0.68rem;
    padding: 0 0.3rem;
    border-radius: 2px;
    background: var(--surface-2);
    color: var(--text-muted);
    min-width: 1.1rem;
    line-height: 1.2;
    border: 1px solid var(--line);
  }

  .filter-tabs button.active .count {
    background: var(--surface-2);
    color: var(--accent);
    font-weight: 700;
    border-color: var(--accent);
  }

  .rack-empty {
    margin: var(--space-3) 0 0;
    font-size: var(--fs-small);
  }

  .monitor-sections {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
    padding-right: 2px;
  }

  .section-group {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .sec-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    padding: 0 0.15rem;
  }

  .sec-title {
    font-size: var(--fs-label);
    text-transform: uppercase;
    letter-spacing: 0.08em;
    font-weight: 700;
    color: var(--text-muted);
  }

  .sec-count {
    font-family: var(--font-mono);
    font-size: 0.68rem;
    color: var(--text-muted);
    font-weight: 600;
  }

  .services {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .services li {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0.5rem 0.65rem;
    box-shadow: 0 1px 2px rgba(0, 0, 0, 0.03);
    transition:
      background var(--motion),
      border-color var(--motion);
  }

  .services li:hover {
    background: var(--surface-2);
    border-color: var(--accent);
  }

  .services li.down {
    border-color: var(--danger);
    background: var(--danger-soft, rgba(165, 39, 31, 0.1));
  }

  /* LED Status Beacon */
  .svc-status-wrapper {
    flex: none;
    display: flex;
    align-items: center;
    justify-content: center;
    width: 1.1rem;
  }

  .led-beacon {
    position: relative;
    width: 9px;
    height: 9px;
    display: inline-block;
  }

  .led-core {
    position: absolute;
    inset: 0;
    border-radius: 50%;
    background: var(--text-muted);
  }

  .led-halo {
    position: absolute;
    inset: -2px;
    border-radius: 50%;
    border: 1px solid currentColor;
    opacity: 0.4;
  }

  .led-beacon.ok .led-core {
    background: var(--ok);
    box-shadow: 0 0 6px var(--ok);
  }

  .led-beacon.ok .led-halo {
    border-color: var(--ok);
  }

  .led-beacon.down .led-core {
    background: var(--danger);
    box-shadow: 0 0 6px var(--danger);
    animation: ledBlink 1.4s ease-in-out infinite;
  }

  .led-beacon.down .led-halo {
    border-color: var(--danger);
  }

  .led-beacon.unk .led-core {
    background: var(--text-muted);
  }

  @keyframes ledBlink {
    0%,
    100% {
      opacity: 1;
    }
    50% {
      opacity: 0.3;
    }
  }

  .svc-info {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .svc-title-row {
    display: flex;
    align-items: center;
    gap: 6px;
    min-width: 0;
  }

  .svc-name {
    font-weight: 700;
    font-size: 0.82rem;
    color: var(--text);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .svc-type-pill {
    font-family: var(--font-mono);
    font-size: 0.62rem;
    font-weight: 700;
    letter-spacing: 0.04em;
    color: var(--text-muted);
    background: var(--surface-2);
    border: 1px solid var(--line);
    padding: 0 4px;
    border-radius: 2px;
    line-height: 1.3;
    flex: none;
  }

  .svc-sub-row {
    display: flex;
    align-items: center;
    gap: 6px;
  }

  .svc-checked {
    font-family: var(--font-mono);
    font-size: 0.68rem;
    color: var(--text-muted);
  }

  .http-pill {
    font-family: var(--font-mono);
    font-size: 0.64rem;
    font-weight: 700;
    padding: 0 4px;
    border-radius: 2px;
    background: var(--surface-2);
    border: 1px solid var(--line);
    color: var(--text);
  }

  .http-pill.http-ok {
    color: var(--ok);
    border-color: var(--ok);
  }

  .http-pill.http-err {
    color: var(--danger);
    border-color: var(--danger);
  }

  /* Telemetry Group: RTT & Uptime */
  .svc-telemetry {
    display: flex;
    flex-direction: column;
    align-items: flex-end;
    gap: 2px;
    flex: none;
    min-width: 4rem;
  }

  .svc-rtt {
    font-family: var(--font-mono);
    font-size: 0.74rem;
    font-variant-numeric: tabular-nums;
    text-align: right;
  }

  .rtt-val strong {
    font-weight: 700;
  }

  .rtt-val.fast {
    color: var(--ok);
  }

  .rtt-val.slow {
    color: var(--accent);
  }

  .rtt-val.crit {
    color: var(--danger);
  }

  .rtt-val .unit {
    font-size: 0.62rem;
    color: var(--text-muted);
    margin-left: 1px;
  }

  .rtt-tag {
    font-size: 0.62rem;
    font-weight: 700;
    letter-spacing: 0.04em;
    color: var(--text-muted);
    background: var(--surface-2);
    padding: 0 4px;
    border-radius: 2px;
    border: 1px solid var(--line);
  }

  .rtt-muted {
    color: var(--text-muted);
  }

  .svc-uptime {
    font-family: var(--font-mono);
    font-size: 0.7rem;
    font-variant-numeric: tabular-nums;
    text-align: right;
  }

  .uptime-val {
    color: var(--ok);
    font-weight: 600;
  }

  .uptime-val.bad {
    color: var(--danger);
    font-weight: 700;
  }

  .uptime-muted {
    color: var(--text-muted);
    font-size: 0.66rem;
  }

  /* Action Buttons */
  .svc-action {
    flex: none;
    min-width: 2.8rem;
    text-align: right;
  }

  .action-btn {
    min-height: 24px;
    padding: 0 0.45rem;
    font-size: 0.68rem;
    font-family: var(--font-mono);
    font-weight: 700;
    letter-spacing: 0.04em;
    border-radius: var(--radius-sm);
    border: 1px solid var(--line);
    background: var(--surface-2);
    color: var(--text);
    cursor: pointer;
    transition: all var(--motion);
  }

  .action-btn:hover {
    border-color: var(--accent);
    color: var(--accent);
    background: var(--surface);
  }

  .token-btn.copied {
    border-color: var(--ok);
    color: var(--ok);
    background: var(--ok-soft, rgba(31, 122, 77, 0.12));
  }

  .action-link {
    font-family: var(--font-mono);
    font-size: 0.68rem;
    font-weight: 700;
    color: var(--accent);
    text-decoration: none;
    padding: 2px 4px;
    border-radius: var(--radius-sm);
    transition: opacity var(--motion);
  }

  .action-link:hover {
    text-decoration: underline;
    opacity: 0.85;
  }

  /* Incidents Log */
  .incidents-group {
    margin-top: var(--space-2);
    padding-top: var(--space-3);
    border-top: 1px solid var(--line);
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .incident-alert-pill {
    font-family: var(--font-mono);
    font-size: 0.66rem;
    font-weight: 700;
    padding: 1px 5px;
    border-radius: 2px;
    background: var(--danger-soft, rgba(165, 39, 31, 0.15));
    color: var(--danger);
    border: 1px solid var(--danger);
  }

  .incidents {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .incidents li {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-2);
    font-size: 0.78rem;
    padding: 0.35rem 0.5rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    color: var(--text-muted);
  }

  .inc-status-dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--text-muted);
    flex: none;
  }

  .inc-status-dot.active {
    background: var(--danger);
    box-shadow: 0 0 5px var(--danger);
  }

  .inc-name {
    color: var(--text);
    font-weight: 600;
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .inc-time {
    font-family: var(--font-mono);
    font-size: 0.72rem;
    font-variant-numeric: tabular-nums;
    flex: none;
  }

  @media (prefers-reduced-motion: reduce) {
    .telemetry-badge.live .beacon-ring {
      animation: none;
      display: none;
    }
    .led-beacon.down .led-core {
      animation: none;
    }
  }

  /* Mobile responsiveness */
  @media (max-width: 640px) {
    .telemetry-bar {
      flex-direction: column;
      align-items: stretch;
      gap: var(--space-2);
    }
    .telemetry-left {
      justify-content: space-between;
      gap: var(--space-2);
    }
    .telemetry-right {
      justify-content: flex-start;
    }
    .clock-item {
      display: none;
    }
    .services li {
      flex-wrap: wrap;
      gap: 6px;
      padding: 0.6rem;
    }
    .svc-telemetry {
      flex-direction: row;
      align-items: center;
      gap: 8px;
    }
    .svc-action {
      margin-left: auto;
    }
    .action-btn {
      min-height: 32px;
      padding: 0 0.65rem;
    }
  }

  /* Touch: the desktop 32 px boxes above must not survive on a phone. */
  @media (pointer: coarse) {
    .filter-tabs button,
    .action-btn {
      min-height: 44px;
    }
  }
</style>
