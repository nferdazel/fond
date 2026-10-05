<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import FlowMap from '$components/FlowMap.svelte';

  let summary = $state<Summary | null>(null);
  let loading = $state(true);
  let error = $state('');

  // Counter animasi: nilai yang ditampilkan merangkak naik ke nilai target.
  let shown = $state({ clients: 0, projects: 0, timeEntries: 0, invoicesPaid: 0 });

  function prefersReduced(): boolean {
    return (
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches
    );
  }

  function animateTo(target: Summary) {
    if (prefersReduced()) {
      shown = {
        clients: target.clients,
        projects: target.projects,
        timeEntries: target.timeEntries,
        invoicesPaid: target.invoicesPaid
      };
      return;
    }
    const start = performance.now();
    const dur = 700;
    const from = { ...shown };
    const keys = ['clients', 'projects', 'timeEntries', 'invoicesPaid'] as const;
    function frame(now: number) {
      const t = Math.min(1, (now - start) / dur);
      const e = 1 - Math.pow(1 - t, 3); // ease-out
      for (const k of keys) {
        shown[k] = Math.round(from[k] + (target[k] - from[k]) * e);
      }
      if (t < 1) requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }

  async function load() {
    loading = true;
    error = '';
    try {
      summary = await summaryApi.get();
      animateTo(summary);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  onMount(load);

  function idr(n: number): string {
    return new Intl.NumberFormat(i18n.intlLocale(), { style: 'currency', currency: 'IDR' }).format(n || 0);
  }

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
</script>

<svelte:head>
  <title>{t('overview.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('overview.eyebrow')} title={t('overview.title')} />

<ErrorBanner message={error} />

{#if loading}
  <p class="muted">Memuat…</p>
{:else if summary}
  <dl class="stats">
    <div>
      <dt>{t('overview.clients')}</dt>
      <dd>{shown.clients}</dd>
    </div>
    <div>
      <dt>{t('overview.projects')}</dt>
      <dd>{shown.projects}</dd>
    </div>
    <div>
      <dt>{t('overview.timeEntries')}</dt>
      <dd>{shown.timeEntries}</dd>
    </div>
    <div>
      <dt>{t('overview.unbilled')}</dt>
      <dd>{summary.unbilledEntries}</dd>
    </div>
    <div>
      <dt>{t('overview.income')}</dt>
      <dd class="pos">{idr(summary.incomeIdr)}</dd>
    </div>
    <div>
      <dt>{t('overview.expenses')}</dt>
      <dd class="neg">{idr(summary.expenseIdr)}</dd>
    </div>
  </dl>

  <h2>{t('overview.flowTitle')}</h2>
  <p class="hint">{t('overview.flowHint')}</p>
  <FlowMap nodes={flow} />
{:else}
  <p class="muted">{t('overview.unavailable')}</p>
{/if}

<style>
  .muted,
  .hint {
    color: var(--text-muted);
  }
  .hint {
    margin: 0 0 var(--space-3);
    font-size: 0.88rem;
  }
  h2 {
    font-size: 1.05rem;
    margin: var(--space-5) 0 var(--space-3);
  }
  .stats {
    margin: 0;
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(11rem, 1fr));
    gap: var(--space-3);
  }
  .stats > div {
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
    font-size: 1.35rem;
    font-weight: 650;
    font-variant-numeric: tabular-nums;
  }
  dd.pos {
    color: var(--accent);
  }
  dd.neg {
    color: var(--danger);
  }
</style>
