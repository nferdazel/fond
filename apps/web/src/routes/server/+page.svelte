<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { serverApi } from '$lib/server';
  import { summaryApi } from '$lib/summary';
  import { t } from '$lib/i18n.svelte';
  import type { HostMetrics, ServerStatus, ServiceHealth, Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import Modal from '$components/Modal.svelte';
  import FlowMap from '$components/FlowMap.svelte';
  import ServerScene from '$components/ServerScene.svelte';

  let summary = $state<Summary | null>(null);
  let host = $state<HostMetrics | null>(null);
  let services = $state<ServiceHealth[]>([]);
  let loading = $state(true);
  let error = $state('');
  let live = $state(false);
  let lastRefresh = $state<string>('');

  const flow = $derived(
    summary
      ? [
          { key: 'clients', label: t('flow.clients'), value: summary.clients },
          { key: 'projects', label: t('flow.projects'), value: summary.projects },
          { key: 'time', label: t('flow.time'), value: summary.timeEntries },
          { key: 'billed', label: t('flow.billed'), value: summary.timeEntries - summary.unbilledEntries },
          { key: 'paid', label: t('flow.paid'), value: summary.invoicesPaid }
        ]
      : []
  );

  // log viewer
  let logProject = $state<string | null>(null);
  let logText = $state('');
  let logLoading = $state(false);

  async function load() {
    loading = true;
    error = '';
    try {
      const [st, sm] = await Promise.all([serverApi.status(), summaryApi.get()]);
      host = st.host;
      services = st.services;
      summary = sm;
      lastRefresh = new Date().toLocaleTimeString('id-ID');
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  let closeStream: (() => void) | null = null;

  onMount(() => {
    load();
    // Stream metrik real-time (SSE). Pembaruan tanpa poll.
    closeStream = serverApi.openStream(
      (m) => {
        host = m.host;
        services = m.services;
        live = true;
        lastRefresh = new Date().toLocaleTimeString('id-ID');
      },
      () => {
        live = false;
      }
    );
    return () => closeStream?.();
  });

  async function openLog(project: string) {
    logProject = project;
    logText = '';
    logLoading = true;
    try {
      const r = await serverApi.logs(project, 200);
      logText = r.log;
    } catch (e) {
      logText = e instanceof ApiError ? `${t('server.logError')}: ${e.message}` : t('server.logError');
    } finally {
      logLoading = false;
    }
  }

  function pct(free: number, total: number): number {
    if (!total) return 0;
    return Math.round(((total - free) / total) * 100);
  }

  function gb(bytes: number): string {
    return (bytes / 1024 / 1024 / 1024).toFixed(1) + ' GB';
  }

  function mbFromKb(kb: number): string {
    return Math.round(kb / 1024) + ' MB';
  }

  const knownProjects = ['fond', 'cbs', 'sds', 'skyward', 'majadu'];
</script>

<svelte:head>
  <title>{t('server.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('server.eyebrow')} title={t('server.title')}>
  <button onclick={() => load()} disabled={loading}>{t('common.reload')}</button>
</PageHeader>

<ErrorBanner message={error} />

{#if lastRefresh}
  <p class="stamp">
    <span class:live class:dead={!live} class="dot" aria-hidden="true"></span>
    {live ? t('server.live') : t('server.disconnected')} · {t('server.updated')} {lastRefresh}
  </p>
{/if}

{#if loading}
  <p class="loading">{t('app.loading')}</p>
{:else if host}
  <h2>{t('server.mapTitle')}</h2>
  <p class="hint">{t('server.mapHint')}</p>
  <ServerScene {services} {host} />

  <h2>{t('server.host')}</h2>
  <div class="gauges">
    <div class="gauge">
      <span class="eyebrow">{t('server.load')}</span>
      <span class="big">{host.load1.toFixed(2)}</span>
      <span class="sub">5m {host.load5.toFixed(2)} · 15m {host.load15.toFixed(2)}</span>
      <div class="track"><i style="width: {Math.min(100, host.load1 * 25)}%"></i></div>
    </div>
    <div class="gauge">
      <span class="eyebrow">{t('server.memory')}</span>
      <span class="big">{mbFromKb(host.memAvailableKb)}</span>
      <span class="sub">{t('server.of')} {mbFromKb(host.memTotalKb)}</span>
      <div class="track">
        <i class="ok" style="width: {100 - (host.memAvailableKb / Math.max(1, host.memTotalKb)) * 100}%"></i>
      </div>
    </div>
    <div class="gauge">
      <span class="eyebrow">{t('server.disk')}</span>
      <span class="big">{pct(host.diskFreeBytes, host.diskTotalBytes)}%</span>
      <span class="sub">{gb(host.diskFreeBytes)} {t('server.free')}</span>
      <div class="track">
        <i class:bad={pct(host.diskFreeBytes, host.diskTotalBytes) > 85}
           style="width: {pct(host.diskFreeBytes, host.diskTotalBytes)}%"></i>
      </div>
    </div>
  </div>

  <h2>{t('server.flowTitle')}</h2>
  <FlowMap nodes={flow} />

  <h2>{t('server.layersTitle')}</h2>
  <DataTable empty={services.length === 0} emptyText={t('server.emptyServices')}>
    {#snippet head()}
      <tr>
        <th>{t('server.name')}</th>
        <th>{t('server.status')}</th>
        <th>{t('server.http')}</th>
        <th>{t('server.time')}</th>
        <th></th>
      </tr>
    {/snippet}
    {#snippet body()}
      {#each services as s (s.name)}
        <tr>
          <td>{s.name}</td>
          <td>
            <span class:up={s.up} class:down={!s.up}>
              {s.up ? t('server.up') : t('server.down')}
            </span>
          </td>
          <td>{s.status || '-'}</td>
          <td>{s.millis} ms</td>
          <td class="table-actions">
            <a class="btn-link" href={s.url} target="_blank" rel="noopener">{t('common.open')}</a>
          </td>
        </tr>
      {/each}
    {/snippet}
  </DataTable>

  <h2>{t('server.logsTitle')}</h2>
  <div class="projects">
    {#each knownProjects as p (p)}
      <button onclick={() => openLog(p)}>{p}</button>
    {/each}
  </div>
{:else}
  <p class="loading">Status tidak tersedia.</p>
{/if}

<Modal open={logProject !== null} title={t('server.logTitle', { project: logProject ?? '' })} onClose={() => (logProject = null)}>
  {#if logLoading}
    <p class="loading">{t('app.loading')}</p>
  {:else}
    <pre>{logText || t('server.logEmpty')}</pre>
  {/if}
</Modal>

<style>
  .loading {
    color: var(--text-muted);
  }
  .gauges {
    margin: 0 0 var(--space-5);
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(12rem, 1fr));
    gap: var(--space-3);
  }
  .gauge {
    display: flex;
    flex-direction: column;
    gap: 0.15rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
  }
  .gauge .big {
    font-size: var(--fs-hero);
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
    line-height: 1;
  }
  .gauge .sub {
    color: var(--text-muted);
    font-size: 0.82rem;
  }
  .track {
    margin-top: var(--space-2);
    height: 6px;
    background: var(--surface-2);
    border-radius: 999px;
    overflow: hidden;
  }
  .track i {
    display: block;
    height: 100%;
    background: var(--accent);
    border-radius: 999px;
    transition: width 500ms ease-out;
  }
  .track i.ok {
    background: var(--text-muted);
  }
  .track i.bad {
    background: var(--danger);
  }
  h2 {
    font-size: 1.05rem;
    margin: var(--space-5) 0 var(--space-3);
  }
  .up {
    color: var(--accent);
    font-weight: 600;
    display: inline-flex;
    align-items: center;
    gap: 0.35rem;
  }
  .up::before {
    content: '';
    width: 0.5rem;
    height: 0.5rem;
    border-radius: 50%;
    background: var(--accent);
    box-shadow: 0 0 0 0 var(--accent);
    animation: pulse 2s ease-in-out infinite;
  }
  @keyframes pulse {
    0%,
    100% {
      opacity: 1;
      box-shadow: 0 0 0 0 color-mix(in srgb, var(--accent) 60%, transparent);
    }
    50% {
      opacity: 0.7;
      box-shadow: 0 0 0 4px transparent;
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .up::before {
      animation: none;
    }
    .track i {
      transition: none;
    }
  }
  .stamp {
    display: flex;
    align-items: center;
    gap: 0.4rem;
    color: var(--text-muted);
    font-size: 0.85rem;
    margin: 0 0 var(--space-4);
  }
  .stamp .dot {
    width: 0.5rem;
    height: 0.5rem;
    border-radius: 50%;
    background: var(--text-muted);
  }
  .stamp .dot.live {
    background: var(--accent);
    animation: pulse 2s ease-in-out infinite;
  }
  .stamp .dot.dead {
    background: var(--danger);
  }
  @media (prefers-reduced-motion: reduce) {
    .stamp .dot.live {
      animation: none;
    }
  }
  .down {
    color: var(--danger);
    font-weight: 600;
  }
  .projects {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2);
  }
  pre {
    margin: 0;
    font-family: var(--font-mono);
    font-size: 0.8rem;
    white-space: pre-wrap;
    word-break: break-word;
    max-height: 24rem;
    overflow-y: auto;
    background: var(--surface-2);
    padding: var(--space-3);
    border-radius: var(--radius-sm);
  }
</style>
