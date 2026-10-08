<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';

  let summary = $state<Summary | null>(null);
  let loading = $state(true);
  let error = $state('');

  async function load() {
    loading = true;
    error = '';
    try {
      summary = await summaryApi.get();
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

  function money(n: number, currency: string): string {
    const locale = currency === 'USD' ? 'en-US' : 'id-ID';
    return new Intl.NumberFormat(locale, { style: 'currency', currency }).format(n || 0);
  }

  const statusLabels = $derived<Record<string, string>>({
    active: t('status.active'),
    paused: t('status.paused'),
    done: t('status.done'),
    draft: t('invstatus.draft'),
    sent: t('invstatus.sent'),
    paid: t('invstatus.paid'),
    void: t('invstatus.void')
  });

  const openCount = $derived((summary?.invoicesDraft ?? 0) + (summary?.invoicesSent ?? 0));
</script>

<svelte:head>
  <title>{t('overview.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('overview.eyebrow')} title={t('overview.title')}>
  <a class="btn-link" href="/work">{t('nav.work')}</a>
  <a class="btn-link" href="/invoice">{t('nav.billing')}</a>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <p class="muted">{t('app.loading')}</p>
{:else if summary}
  <div class="kpis">
    <a class="kpi" href="/work">
      <span class="eyebrow">{t('overview.clients')}</span>
      <strong>{summary.clients}</strong>
    </a>
    <a class="kpi" href="/work">
      <span class="eyebrow">{t('overview.projects')}</span>
      <strong>{summary.projects}</strong>
    </a>
    <a class="kpi" class:alert={openCount > 0} href="/invoice">
      <span class="eyebrow">{t('overview.openInvoices')}</span>
      <strong>{openCount}</strong>
    </a>
    <a class="kpi" href="/invoice">
      <span class="eyebrow">{t('overview.income')}</span>
      <strong class="pos">{idr(summary.incomeIdr)}</strong>
    </a>
  </div>

  <div class="panels">
    <section class="panel">
      <div class="panel-head">
        <h2>{t('overview.activeProjects')}</h2>
        <a href="/work">{t('common.open')}</a>
      </div>
      {#if summary.activeProjects.length === 0}
        <p class="empty">{t('projects.empty')}</p>
      {:else}
        <ul class="rows">
          {#each summary.activeProjects as p (p.id)}
            <li>
              <span class="r-main">{p.name}</span>
              <span class="r-sub">{p.clientName}</span>
              <span class="r-tag">{statusLabels[p.status] ?? p.status}</span>
            </li>
          {/each}
        </ul>
      {/if}
    </section>

    <section class="panel">
      <div class="panel-head">
        <h2>{t('overview.openInvoices')}</h2>
        <a href="/invoice">{t('common.open')}</a>
      </div>
      {#if summary.openInvoices.length === 0}
        <p class="empty">{t('invoices.empty')}</p>
      {:else}
        <ul class="rows">
          {#each summary.openInvoices as inv (inv.id)}
            <li>
              <span class="r-main mono">{inv.number}</span>
              <span class="r-sub">{inv.clientName}</span>
              <span class="r-tag">{statusLabels[inv.status] ?? inv.status}</span>
              <span class="r-amt">{money(inv.total, inv.currency)}</span>
            </li>
          {/each}
        </ul>
      {/if}
    </section>
  </div>
{:else}
  <p class="muted">{t('overview.unavailable')}</p>
{/if}

<style>
  .muted {
    color: var(--text-muted);
  }
  .kpis {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(11rem, 1fr));
    gap: var(--space-3);
    margin-bottom: var(--space-5);
  }
  .kpi {
    display: flex;
    flex-direction: column;
    gap: 0.15rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
    text-decoration: none;
    color: inherit;
    transition: border-color var(--motion);
  }
  .kpi:hover {
    border-color: var(--accent);
  }
  .kpi.alert {
    border-color: var(--accent);
  }
  .kpi strong {
    font-size: 1.7rem;
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
  }
  .kpi .pos {
    color: var(--accent);
  }
  .panels {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-4);
    align-items: start;
  }
  @media (max-width: 820px) {
    .panels {
      grid-template-columns: 1fr;
    }
  }
  .panel {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
  }
  .panel-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    margin-bottom: var(--space-3);
  }
  .panel-head h2 {
    font-size: var(--fs-h3);
    margin: 0;
  }
  .panel-head a {
    font-size: 0.82rem;
  }
  .rows {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
  }
  .rows li {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    padding: 0.55rem 0;
    border-bottom: 1px solid var(--line);
  }
  .rows li:last-child {
    border-bottom: none;
  }
  .r-main {
    font-weight: 600;
  }
  .mono {
    font-family: var(--font-mono);
    font-size: 0.85rem;
  }
  .r-sub {
    color: var(--text-muted);
    font-size: 0.85rem;
  }
  .r-tag {
    margin-left: auto;
    font-size: 0.72rem;
    color: var(--text-muted);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0.05rem 0.35rem;
    white-space: nowrap;
  }
  .r-amt {
    font-variant-numeric: tabular-nums;
    font-weight: 600;
    white-space: nowrap;
  }
  .empty {
    color: var(--text-muted);
    margin: 0;
  }
</style>
