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

  const HISTORY = 40; // titik yang disimpan untuk grafik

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

  async function measureClientRtt() {
    const t0 = performance.now();
    try {
      const res = await fetch('/api/ping', { cache: 'no-store' });
      if (res.ok) {
        clientRtt = Math.round(performance.now() - t0);
      }
    } catch {
      // Abaikan bila offline
    }
  }

  // Riwayat metrik (realtime graph).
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
    lastRefresh = new Date().toLocaleTimeString();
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

  type MonitorCategory = 'api' | 'web' | 'infra';
  let activeFilter = $state<'all' | MonitorCategory>('all');

  function categorizeMonitor(m: MonitorStatus): MonitorCategory {
    const name = m.name.toLowerCase();
    if (name.endsWith(' api') || name.includes(' api')) return 'api';
    if (name.endsWith(' web') || name.includes(' web')) return 'web';
    return 'infra';
  }

  const apiMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'api'));
  const webMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'web'));
  const infraMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'infra'));

  const sections = $derived(
    [
      { id: 'api' as const, title: t('server.secApi'), items: apiMonitors },
      { id: 'web' as const, title: t('server.secWeb'), items: webMonitors },
      { id: 'infra' as const, title: t('server.secInfra'), items: infraMonitors }
    ].filter((s) => (activeFilter === 'all' || s.id === activeFilter) && s.items.length > 0)
  );

  const upCount = $derived(monitors.filter((m) => m.up === true).length);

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
  const memUsedPct = $derived(
    host && host.memTotalKb ? (host.memTotalKb - host.memAvailableKb) / host.memTotalKb : 0
  );
  const diskUsedPct = $derived(
    host && host.diskTotalBytes
      ? (host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes
      : 0
  );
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
    <!-- Baris status & ringkas -->
    <div class="bar">
      <div class="stamp">
        <span class="dot" class:live class:dead={!live} aria-hidden="true"></span>
        <span>{live ? t('server.live') : t('server.disconnected')} · {lastRefresh}</span>
        {#if clientRtt !== null}
          <span class="client-rtt-tag" title="Round Trip Time nyata dari browser Anda ke server">
            ⚡ Client RTT: <strong>{clientRtt}ms</strong>
          </span>
        {/if}
      </div>
      <span class="summary-ok">
        {t('server.servicesUp', { up: upCount, total: monitors.length })}
      </span>
    </div>

    <!-- Grid: kiri scene + metrik, kanan daftar layanan -->
    <div class="grid">
      <section class="left">
        <ServerScene {services} {host} />
        <ul class="legend">
          <li><span class="swatch up"></span>{t('server.up')}</li>
          <li><span class="swatch down"></span>{t('server.down')}</li>
          <li><span class="swatch blink"></span>{t('server.legendActivity')}</li>
        </ul>

        <div class="metrics">
          <div class="metric">
            <div class="m-head">
              <span class="eyebrow">{t('server.load')}</span>
              <strong>{host.load1.toFixed(2)}</strong>
            </div>
            <Sparkline values={loads} max={2} />
            <span class="m-sub">5m {host.load5.toFixed(2)} · 15m {host.load15.toFixed(2)}</span>
          </div>
          <div class="metric">
            <div class="m-head">
              <span class="eyebrow">{t('server.memory')}</span>
              <strong>{(memUsedPct * 100).toFixed(0)}%</strong>
            </div>
            <Sparkline values={memPct} max={100} color="var(--ok)" />
            <span class="m-sub"
              >{mb(host.memAvailableKb)} {t('server.free')} / {mb(host.memTotalKb)}</span
            >
          </div>
          <div class="metric">
            <div class="m-head">
              <span class="eyebrow">{t('server.disk')}</span>
              <strong class:bad={diskUsedPct > 0.85}>{(diskUsedPct * 100).toFixed(0)}%</strong>
            </div>
            <Sparkline
              values={diskPct}
              max={100}
              color={diskUsedPct > 0.85 ? 'var(--danger)' : 'var(--text-muted)'}
            />
            <span class="m-sub">{gb(host.diskFreeBytes)} {t('server.free')}</span>
          </div>
        </div>
      </section>

      <section class="right">
        <div class="right-header">
          <h2>{t('server.monitorsTitle')}</h2>
          <span class="monitors-total">
            {upCount}/{monitors.length}
            {t('server.up').toLowerCase()}
          </span>
        </div>

        <div class="filter-tabs" role="tablist" aria-label="Filter monitor">
          <button
            type="button"
            role="tab"
            aria-selected={activeFilter === 'all'}
            class:active={activeFilter === 'all'}
            onclick={() => (activeFilter = 'all')}
          >
            <span>{t('server.filterAll')}</span>
            <span class="count">{monitors.length}</span>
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
          <button
            type="button"
            role="tab"
            aria-selected={activeFilter === 'infra'}
            class:active={activeFilter === 'infra'}
            onclick={() => (activeFilter = 'infra')}
          >
            <span>{t('server.filterInfra')}</span>
            <span class="count">{infraMonitors.length}</span>
          </button>
        </div>

        <div class="monitor-sections">
          {#each sections as sec (sec.id)}
            <div class="section-group">
              <div class="sec-head">
                <span class="sec-title">{sec.title}</span>
                <span class="sec-count">
                  {sec.items.filter((m) => m.up === true).length}/{sec.items.length}
                  {t('server.up').toLowerCase()}
                </span>
              </div>
              <ul class="services">
                {#each sec.items as m (m.id)}
                  <li class:down={m.up === false} class:unknown={m.up === null}>
                    <span
                      class="badge"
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
                      {m.up === true ? '✓' : m.up === false ? '✕' : '·'}
                    </span>
                    <div class="svc-info">
                      <span class="svc-name">{m.name}</span>
                    </div>
                    <div class="svc-rtt" title="Round Trip Time / Latency">
                      {#if m.latencyMs !== null}
                        <span class="rtt-val" class:slow={m.latencyMs > 500}>
                          {m.latencyMs}<span class="unit">ms</span>
                        </span>
                      {:else if m.kind === 'push'}
                        <span class="rtt-tag">push</span>
                      {:else if m.kind === 'tcp'}
                        <span class="rtt-tag">tcp</span>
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
                    <div class="svc-action">
                      {#if m.kind === 'push' && m.pushToken}
                        <button
                          class="tiny"
                          title={t('server.copyToken')}
                          onclick={() => navigator.clipboard?.writeText(m.pushToken ?? '')}
                        >
                          token
                        </button>
                      {:else if m.url.startsWith('http://') || m.url.startsWith('https://')}
                        <a class="svc-link" href={m.url} target="_blank" rel="noopener">
                          {t('common.open')}
                        </a>
                      {/if}
                    </div>
                  </li>
                {/each}
              </ul>
            </div>
          {/each}

          {#if incidents.length > 0}
            <div class="incidents-group">
              <div class="sec-head">
                <span class="sec-title">{t('server.incidentsTitle')}</span>
              </div>
              <ul class="incidents">
                {#each incidents.slice(0, 6) as inc (inc.id)}
                  <li>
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
  .legend {
    list-style: none;
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-4);
    margin: 4px 0 0;
    padding: 0;
    color: var(--text);
    font-size: 0.8rem;
    font-weight: 600;
  }
  .legend li {
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
  }
  .swatch {
    width: 0.7rem;
    height: 0.7rem;
    border-radius: 50%;
    display: inline-block;
  }
  .swatch.up {
    background: var(--ok);
  }
  .swatch.down {
    background: var(--danger);
  }
  .swatch.blink {
    background: var(--accent);
    animation: pulse 1.4s ease-in-out infinite;
  }
  /* Isi tinggi main (layout memberi .content.full tinggi viewport). */
  .page {
    display: flex;
    flex-direction: column;
    flex: 1 1 auto;
    min-height: 0;
  }
  .bar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: var(--space-3);
    margin-bottom: var(--space-3);
    flex-wrap: wrap;
    flex: none;
  }
  .stamp {
    display: flex;
    align-items: center;
    gap: 0.5rem;
    color: var(--text-muted);
    font-size: 0.85rem;
    flex-wrap: wrap;
  }
  .client-rtt-tag {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    padding: 2px 8px;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    font-size: 0.74rem;
    font-family: var(--font-mono);
    color: var(--text);
  }
  .client-rtt-tag strong {
    color: var(--ok);
    font-weight: 700;
  }
  .dot {
    width: 0.5rem;
    height: 0.5rem;
    border-radius: 50%;
    background: var(--text-muted);
  }
  .dot.live {
    background: var(--ok);
    animation: pulse 2s ease-in-out infinite;
  }
  .dot.dead {
    background: var(--danger);
  }
  .summary-ok {
    color: var(--ok);
    font-weight: 600;
    font-size: 0.85rem;
  }

  .grid {
    display: grid;
    grid-template-columns: 1fr 22rem;
    gap: var(--space-5);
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

  /* Desktop: isi tinggi main (yang sudah dibatasi layout), tanpa scroll halaman. */
  @media (min-width: 961px) {
    .grid {
      flex: 1 1 auto;
      min-height: 0;
    }
    .left {
      min-height: 0;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
    }
    .left :global(.scene) {
      flex: 1 1 auto;
      min-height: 480px;
      max-height: none;
      aspect-ratio: auto;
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

  .metrics {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: var(--space-2);
    margin-top: auto;
    flex: none;
  }
  @media (max-width: 560px) {
    .metrics {
      grid-template-columns: 1fr;
    }
  }
  .metric {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: var(--space-2) var(--space-3);
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .m-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
  }
  .m-head strong {
    font-size: 1.15rem;
    font-weight: 800;
    letter-spacing: -0.02em;
    font-variant-numeric: tabular-nums;
  }
  .m-head strong.bad {
    color: var(--danger);
  }
  .m-sub {
    color: var(--text-muted);
    font-size: 0.72rem;
    font-variant-numeric: tabular-nums;
  }

  .right-header {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    margin-bottom: var(--space-2);
  }
  .right-header h2 {
    font-size: var(--fs-h2);
    margin: 0;
  }
  .monitors-total {
    font-size: 0.8rem;
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
  }

  .filter-tabs {
    display: flex;
    gap: 2px;
    background: var(--surface-2);
    padding: 3px;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    margin-bottom: var(--space-3);
    flex: none;
  }
  .filter-tabs button {
    flex: 1;
    min-height: 28px;
    padding: 0.2rem 0.35rem;
    font-size: 0.74rem;
    font-weight: 500;
    border: none;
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
    background: rgba(0, 0, 0, 0.04);
  }
  :global([data-theme='dark']) .filter-tabs button:hover {
    background: rgba(255, 255, 255, 0.04);
  }
  .filter-tabs button.active {
    background: var(--surface);
    color: var(--text);
    font-weight: 700;
    box-shadow: 0 1px 2px rgba(0, 0, 0, 0.06);
    border-bottom: 2px solid var(--accent);
  }
  .count {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    font-variant-numeric: tabular-nums;
    font-size: 0.68rem;
    padding: 0 0.25rem;
    border-radius: 2px;
    background: var(--surface-2);
    color: var(--text-muted);
    min-width: 1rem;
    line-height: 1.2;
  }
  .filter-tabs button.active .count {
    background: var(--surface-2);
    color: var(--text);
    font-weight: 600;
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
    padding: 0 0.1rem;
  }
  .sec-title {
    font-size: var(--fs-label);
    text-transform: uppercase;
    letter-spacing: 0.08em;
    font-weight: 700;
    color: var(--text-muted);
  }
  .sec-count {
    font-size: 0.72rem;
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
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
    padding: 0.45rem 0.65rem;
    transition:
      background var(--motion),
      border-color var(--motion);
  }
  .services li:hover {
    background: var(--surface-2);
  }
  .services li.down {
    border-color: var(--danger);
    background: var(--danger-soft);
  }

  .badge {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 1.15rem;
    height: 1.15rem;
    border-radius: var(--radius-sm);
    font-size: 0.7rem;
    font-weight: 700;
    background: var(--danger);
    color: #fff;
    flex: none;
  }
  .badge.ok {
    background: var(--ok);
  }
  .badge.unk {
    background: var(--text-muted);
  }

  .svc-info {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }
  .svc-name {
    font-weight: 600;
    font-size: 0.85rem;
    color: var(--text);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .svc-rtt {
    font-family: var(--font-mono);
    font-size: 0.75rem;
    font-variant-numeric: tabular-nums;
    flex: none;
    min-width: 3.8rem;
    text-align: right;
  }
  .rtt-val {
    color: var(--text);
  }
  .rtt-val.slow {
    color: var(--accent);
    font-weight: 600;
  }
  .rtt-val .unit {
    font-size: 0.65rem;
    color: var(--text-muted);
    margin-left: 1px;
  }
  .rtt-tag {
    font-size: 0.65rem;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    color: var(--text-muted);
    background: var(--surface-2);
    padding: 1px 4px;
    border-radius: 2px;
  }
  .rtt-muted {
    color: var(--text-muted);
  }

  .svc-uptime {
    font-family: var(--font-mono);
    font-size: 0.78rem;
    font-variant-numeric: tabular-nums;
    flex: none;
    min-width: 3.4rem;
    text-align: right;
  }
  .uptime-val {
    color: var(--ok);
    font-weight: 600;
  }
  .uptime-val.bad {
    color: var(--danger);
    font-weight: 600;
  }
  .uptime-muted {
    color: var(--text-muted);
    font-size: 0.72rem;
  }

  .svc-action {
    flex: none;
    min-width: 2.2rem;
    text-align: right;
  }
  .svc-link {
    font-size: 0.75rem;
    color: var(--accent);
    text-decoration: none;
    font-weight: 500;
  }
  .svc-link:hover {
    text-decoration: underline;
  }

  .tiny {
    min-height: 20px;
    padding: 0 0.35rem;
    font-size: 0.68rem;
  }

  .incidents-group {
    margin-top: var(--space-2);
    padding-top: var(--space-3);
    border-top: 1px solid var(--line);
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }
  .incidents {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    font-size: 0.82rem;
  }
  .incidents li {
    display: flex;
    justify-content: space-between;
    gap: var(--space-2);
    color: var(--text-muted);
  }
  .inc-name {
    color: var(--text);
    font-weight: 500;
  }
  .inc-time {
    font-variant-numeric: tabular-nums;
  }
  @media (prefers-reduced-motion: reduce) {
    .dot.live {
      animation: none;
    }
  }
  @keyframes pulse {
    0%,
    100% {
      opacity: 1;
    }
    50% {
      opacity: 0.5;
    }
  }
</style>
