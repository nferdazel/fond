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
    closeStream = serverApi.openStream(
      (m) => {
        services = m.services;
        applyMetrics(m.host);
        live = true;
      },
      () => (live = false)
    );
    return () => closeStream?.();
  });

  function gb(bytes: number): string {
    return (bytes / 1024 / 1024 / 1024).toFixed(1) + ' GB';
  }
  function mb(kb: number): string {
    return Math.round(kb / 1024) + ' MB';
  }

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
      <span class="stamp">
        <span class="dot" class:live class:dead={!live} aria-hidden="true"></span>
        {live ? t('server.live') : t('server.disconnected')} · {lastRefresh}
      </span>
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
        <h2>{t('server.monitorsTitle')}</h2>
        <ul class="services">
          {#each monitors as m (m.id)}
            <li class:down={m.up === false} class:unknown={m.up === null}>
              <span
                class="badge"
                class:ok={m.up === true}
                class:unk={m.up === null}
                aria-hidden="true"
              >
                {m.up === true ? '✓' : m.up === false ? '✕' : '·'}
              </span>
              <span class="svc-name">{m.name}</span>
              <span class="svc-status">
                {m.up === true
                  ? t('server.up')
                  : m.up === false
                    ? t('server.down')
                    : t('server.pending')}
                {#if m.kind === 'push' && m.pushToken && m.up !== true}
                  <button
                    class="tiny"
                    title={t('server.copyToken')}
                    onclick={() => navigator.clipboard?.writeText(m.pushToken ?? '')}>token</button
                  >
                {/if}
              </span>
              <span class="svc-uptime" title={t('server.uptime24hTitle')}>
                {m.uptime24h < 0 ? t('server.noData') : m.uptime24h.toFixed(1) + '%'}
              </span>
              <a class="svc-link" href={m.url} target="_blank" rel="noopener">{t('common.open')}</a>
            </li>
          {/each}
        </ul>

        {#if incidents.length > 0}
          <h2>{t('server.incidentsTitle')}</h2>
          <ul class="incidents">
            {#each incidents.slice(0, 6) as inc (inc.id)}
              <li>
                <span class="inc-name">{inc.monitorName}</span>
                <span class="inc-time">{formatIncident(inc)}</span>
              </li>
            {/each}
          </ul>
        {/if}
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
    margin: var(--space-2) 0 0;
    padding: 0;
    color: var(--text-muted);
    font-size: 0.8rem;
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
    gap: 0.4rem;
    color: var(--text-muted);
    font-size: 0.85rem;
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
    gap: var(--space-4);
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
    }
    .left :global(.scene) {
      flex: 1 1 auto;
      min-height: 0;
      max-height: none;
      aspect-ratio: auto;
    }
    .right {
      display: flex;
      flex-direction: column;
      min-height: 0;
      max-height: 100%;
    }
    .right .services {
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
    gap: var(--space-3);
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
    border-radius: var(--radius-md);
    padding: var(--space-3);
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
  }
  .m-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
  }
  .m-head strong {
    font-size: 1.4rem;
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
  }
  .m-head strong.bad {
    color: var(--danger);
  }
  .m-sub {
    color: var(--text-muted);
    font-size: 0.78rem;
    font-variant-numeric: tabular-nums;
  }

  h2 {
    font-size: var(--fs-h2);
    margin: 0 0 var(--space-3);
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
    padding: 0.5rem 0.7rem;
  }
  .svc-uptime {
    margin-left: auto;
    font-variant-numeric: tabular-nums;
    color: var(--text-muted);
    font-size: 0.82rem;
  }
  .badge.unk {
    background: var(--text-muted);
  }
  .tiny {
    min-height: 20px;
    padding: 0 0.35rem;
    font-size: 0.72rem;
    margin-left: 0.3rem;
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
  .badge {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 1.2rem;
    height: 1.2rem;
    border-radius: 50%;
    font-size: 0.72rem;
    font-weight: 700;
    background: var(--danger);
    color: #fff;
    flex: none;
  }
  .badge.ok {
    background: var(--ok);
  }
  .svc-name {
    font-weight: 600;
  }
  .svc-status {
    color: var(--text-muted);
    font-size: 0.82rem;
  }
  .svc-link {
    margin-left: auto;
    font-size: 0.8rem;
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
