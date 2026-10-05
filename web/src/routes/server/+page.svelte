<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { serverApi } from '$lib/server';
  import { summaryApi } from '$lib/summary';
  import type { ServerStatus, Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import Modal from '$components/Modal.svelte';
  import FlowMap from '$components/FlowMap.svelte';

  let status = $state<ServerStatus | null>(null);
  let summary = $state<Summary | null>(null);
  let loading = $state(true);
  let error = $state('');
  let lastRefresh = $state<string>('');

  const flow = $derived(
    summary
      ? [
          { key: 'clients', label: 'Klien', value: summary.clients },
          { key: 'projects', label: 'Project', value: summary.projects },
          { key: 'time', label: 'Catatan waktu', value: summary.timeEntries },
          { key: 'billed', label: 'Sudah ditagih', value: summary.timeEntries - summary.unbilledEntries },
          { key: 'paid', label: 'Invoice lunas', value: summary.invoicesPaid }
        ]
      : []
  );

  // log viewer
  let logProject = $state<string | null>(null);
  let logText = $state('');
  let logLoading = $state(false);

  async function load(silent = false) {
    if (!silent) loading = true;
    error = '';
    try {
      const [st, sm] = await Promise.all([serverApi.status(), summaryApi.get()]);
      status = st;
      summary = sm;
      lastRefresh = new Date().toLocaleTimeString('id-ID');
    } catch (e) {
      if (!silent) error = e instanceof ApiError ? e.message : 'Gagal memuat status';
    } finally {
      if (!silent) loading = false;
    }
  }

  onMount(() => {
    load();
    // Auto-refresh status (server memang berubah). Diamkan saat tab tidak aktif.
    const timer = setInterval(() => {
      if (document.visibilityState === 'visible') load(true);
    }, 30000);
    return () => clearInterval(timer);
  });

  async function openLog(project: string) {
    logProject = project;
    logText = '';
    logLoading = true;
    try {
      const r = await serverApi.logs(project, 200);
      logText = r.log;
    } catch (e) {
      logText = e instanceof ApiError ? `Gagal memuat log: ${e.message}` : 'Gagal memuat log';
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
  <title>Server · fond</title>
</svelte:head>

<PageHeader title="Server">
  <button onclick={() => load()} disabled={loading}>Muat ulang</button>
</PageHeader>

<ErrorBanner message={error} />

{#if lastRefresh}
  <p class="stamp">Terakhir diperbarui {lastRefresh}. Menyegarkan otomatis tiap 30 detik.</p>
{/if}

{#if loading}
  <p class="loading">Memuat…</p>
{:else if status}
  {@const svc = status.services}
  {@const host = status.host}
  <dl class="metrics">
    <div>
      <dt>Beban (1m / 5m / 15m)</dt>
      <dd>{host.load1.toFixed(2)} / {host.load5.toFixed(2)} / {host.load15.toFixed(2)}</dd>
    </div>
    <div>
      <dt>Memori tersedia</dt>
      <dd>{mbFromKb(host.memAvailableKb)} / {mbFromKb(host.memTotalKb)}</dd>
    </div>
    <div>
      <dt>Disk terpakai</dt>
      <dd>{pct(host.diskFreeBytes, host.diskTotalBytes)}% ({gb(host.diskFreeBytes)} bebas)</dd>
    </div>
  </dl>

  <h2>Alur kerja</h2>
  <FlowMap nodes={flow} />

  <h2>Layanan</h2>
  <DataTable empty={svc.length === 0} emptyText="Tidak ada target layanan.">
    {#snippet head()}
      <tr>
        <th>Nama</th>
        <th>Status</th>
        <th>HTTP</th>
        <th>Waktu</th>
        <th></th>
      </tr>
    {/snippet}
    {#snippet body()}
      {#each svc as s (s.name)}
        <tr>
          <td>{s.name}</td>
          <td>
            <span class:up={s.up} class:down={!s.up}>
              {s.up ? 'Hidup' : 'Mati'}
            </span>
          </td>
          <td>{s.status || '-'}</td>
          <td>{s.millis} ms</td>
          <td class="table-actions">
            <a class="btn-link" href={s.url} target="_blank" rel="noopener">Buka</a>
          </td>
        </tr>
      {/each}
    {/snippet}
  </DataTable>

  <h2>Log deploy</h2>
  <div class="projects">
    {#each knownProjects as p (p)}
      <button onclick={() => openLog(p)}>{p}</button>
    {/each}
  </div>
{:else}
  <p class="loading">Status tidak tersedia.</p>
{/if}

<Modal open={logProject !== null} title={`Log deploy: ${logProject ?? ''}`} onClose={() => (logProject = null)}>
  {#if logLoading}
    <p class="loading">Memuat…</p>
  {:else}
    <pre>{logText || '(kosong)'}</pre>
  {/if}
</Modal>

<style>
  .loading {
    color: var(--text-muted);
  }
  .metrics {
    margin: 0 0 var(--space-5);
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(11rem, 1fr));
    gap: var(--space-3);
  }
  .metrics > div {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
  }
  dt {
    color: var(--text-muted);
    font-size: var(--fs-label);
    margin-bottom: var(--space-1);
  }
  dd {
    margin: 0;
    font-weight: 650;
    font-variant-numeric: tabular-nums;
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
    animation: pulse 2s ease-in-out infinite;
  }
  @keyframes pulse {
    0%,
    100% {
      opacity: 1;
    }
    50% {
      opacity: 0.35;
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .up::before {
      animation: none;
    }
  }
  .stamp {
    color: var(--text-muted);
    font-size: 0.85rem;
    margin: 0 0 var(--space-4);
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
