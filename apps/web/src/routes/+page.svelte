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

  let shown = $state({ clients: 0, projects: 0, invoicesPaid: 0 });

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
        invoicesPaid: target.invoicesPaid
      };
      return;
    }
    const start = performance.now();
    const dur = 700;
    const from = { ...shown };
    const keys = ['clients', 'projects', 'invoicesPaid'] as const;
    function frame(now: number) {
      const p = Math.min(1, (now - start) / dur);
      const e = 1 - Math.pow(1 - p, 3);
      for (const k of keys) shown[k] = Math.round(from[k] + (target[k] - from[k]) * e);
      if (p < 1) requestAnimationFrame(frame);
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
    return new Intl.NumberFormat(i18n.intlLocale(), { style: 'currency', currency: 'IDR' }).format(
      n || 0
    );
  }

  const net = $derived((summary?.incomeIdr ?? 0) - (summary?.expenseIdr ?? 0));

  const flow = $derived(
    summary
      ? [
          { key: 'clients', label: t('flow.clients'), value: summary.clients },
          { key: 'projects', label: t('flow.projects'), value: summary.projects },
          { key: 'draft', label: t('flow.draft'), value: summary.invoicesDraft },
          { key: 'sent', label: t('flow.sent'), value: summary.invoicesSent },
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
  <p class="muted">{t('app.loading')}</p>
{:else if summary}
  <div class="stat-grid">
    <div>
      <span class="eyebrow">{t('overview.clients')}</span>
      <strong>{shown.clients}</strong>
    </div>
    <div>
      <span class="eyebrow">{t('overview.projects')}</span>
      <strong>{shown.projects}</strong>
    </div>
    <div>
      <span class="eyebrow">{t('overview.invoicesPaid')}</span>
      <strong>{shown.invoicesPaid}</strong>
    </div>
    <div>
      <span class="eyebrow">{t('overview.income')}</span>
      <strong class="pos">{idr(summary.incomeIdr)}</strong>
    </div>
    <div>
      <span class="eyebrow">{t('overview.expenses')}</span>
      <strong class="neg">{idr(summary.expenseIdr)}</strong>
    </div>
    <div>
      <span class="eyebrow">{t('overview.net')}</span>
      <strong class:neg={net < 0}>{idr(net)}</strong>
    </div>
  </div>

  <h2>{t('overview.flowTitle')}</h2>
  <p class="hint">{t('overview.flowHint')}</p>
  <FlowMap nodes={flow} />
{:else}
  <p class="muted">{t('overview.unavailable')}</p>
{/if}

<style>
  .muted {
    color: var(--text-muted);
  }
  h2 {
    font-size: 1.05rem;
    margin: var(--space-6) 0 var(--space-3);
  }
  .hint {
    color: var(--text-muted);
    font-size: 0.88rem;
    margin: 0 0 var(--space-3);
  }
  .stat-grid strong {
    display: block;
    font-size: 1.6rem;
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
    margin-top: 0.15rem;
  }
  .stat-grid .pos {
    color: var(--accent);
  }
  .stat-grid .neg {
    color: var(--danger);
  }
</style>
