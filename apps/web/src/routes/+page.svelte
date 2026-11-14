<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import Stat from '$components/Stat.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';

  const cached = summaryApi.getCached();
  let summary = $state<Summary | null>(cached ?? null);
  let loading = $state(!cached);
  let error = $state('');

  async function load() {
    if (!summary) loading = true;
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
    return new Intl.NumberFormat(i18n.intlLocale(), {
      style: 'currency',
      currency: 'IDR',
      maximumFractionDigits: 0
    }).format(n || 0);
  }

  function money(n: number, currency: string): string {
    return new Intl.NumberFormat(i18n.intlLocale(), {
      style: 'currency',
      currency,
      maximumFractionDigits: 0
    }).format(n || 0);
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
  const totalInvoices = $derived(
    (summary?.invoicesDraft ?? 0) + (summary?.invoicesSent ?? 0) + (summary?.invoicesPaid ?? 0)
  );

  const outstandingIdr = $derived(
    (summary?.openInvoices ?? [])
      .filter((inv) => inv.currency === 'IDR')
      .reduce((sum, inv) => sum + (Number(inv.total) || 0), 0)
  );

  const outstandingUsd = $derived(
    (summary?.openInvoices ?? [])
      .filter((inv) => inv.currency === 'USD')
      .reduce((sum, inv) => sum + (Number(inv.total) || 0), 0)
  );

  const outstandingDisplay = $derived.by(() => {
    if (outstandingIdr > 0 && outstandingUsd > 0) {
      return money(outstandingIdr, 'IDR');
    }
    if (outstandingUsd > 0) {
      return money(outstandingUsd, 'USD');
    }
    return money(outstandingIdr, 'IDR');
  });

  const outstandingSub = $derived.by(() => {
    if (outstandingIdr > 0 && outstandingUsd > 0) {
      return `+ ${money(outstandingUsd, 'USD')} (${openCount} ${t('overview.openInvoices').toLowerCase()})`;
    }
    return `${openCount} ${t('overview.openInvoices').toLowerCase()}`;
  });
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
  <div class="loading-state">
    <div class="pulse-bar" aria-hidden="true"></div>
    <p class="muted">{t('app.loading')}</p>
  </div>
{:else if summary}
  <!-- PITA METRIK HERO: Tabular kontras tinggi, 4 instrumen finansial & operasional -->
  <section class="stat-grid-row" aria-label="Key Performance Indicators">
    <Stat
      label={t('overview.income')}
      value={idr(Number(summary.incomeIdr) || 0)}
      sub={summary.invoicesPaid > 0
        ? `${summary.invoicesPaid} ${t('overview.invoicesPaid').toLowerCase()}`
        : undefined}
      href="/invoice"
      accent
    />
    <Stat
      label={t('overview.outstanding')}
      value={outstandingDisplay}
      sub={outstandingSub}
      href="/invoice"
      alert={openCount > 0}
    />
    <Stat
      label={t('overview.activeProjects')}
      value={String(summary.activeProjects.length)}
      sub={`${summary.projects} ${t('projects.title').toLowerCase()} · ${summary.clients} ${t('clients.title').toLowerCase()}`}
      href="/work"
    />
    <Stat
      label={t('overview.invoicesPaid')}
      value={String(summary.invoicesPaid)}
      sub={totalInvoices > 0
        ? `${Math.round((summary.invoicesPaid / totalInvoices) * 100)}% ${t('overview.stageSettled').toLowerCase()}`
        : undefined}
      href="/invoice"
    />
  </section>

  <!-- LIFECYCLE FLOW INSTRUMENT: Klien -> Project -> Invoice -> Selesai -->
  <section class="pipeline-section" aria-label={t('overview.pipeline')}>
    <div class="pipeline-header">
      <span class="eyebrow">{t('overview.pipeline')}</span>
      <span class="pipeline-legend">
        <span class="pulse-dot" aria-hidden="true"></span>
        <span class="mono-meta"
          >{summary.clients} CL · {summary.activeProjects.length} PRJ · {openCount} INV</span
        >
      </span>
    </div>

    <div class="pipeline-track">
      <!-- 01 CLIENTS -->
      <a class="pipe-node" href="/work">
        <div class="node-head">
          <span class="node-idx mono">01</span>
          <span class="node-tag eyebrow">{t('overview.stageClients')}</span>
        </div>
        <div class="node-body">
          <div class="node-num mono">{summary.clients}</div>
          <div class="node-desc">{t('clients.title')}</div>
        </div>
      </a>

      <div class="pipe-connector" aria-hidden="true">
        <div class="flow-line">
          <span class="flow-dot"></span>
        </div>
      </div>

      <!-- 02 PROJECTS -->
      <a class="pipe-node" href="/work">
        <div class="node-head">
          <span class="node-idx mono">02</span>
          <span class="node-tag eyebrow">{t('overview.stageProjects')}</span>
        </div>
        <div class="node-body">
          <div class="node-num mono">{summary.activeProjects.length}</div>
          <div class="node-desc">{t('status.active')}</div>
        </div>
      </a>

      <div class="pipe-connector" aria-hidden="true">
        <div class="flow-line">
          <span class="flow-dot"></span>
        </div>
      </div>

      <!-- 03 INVOICES -->
      <a class="pipe-node" class:attention={openCount > 0} href="/invoice">
        <div class="node-head">
          <span class="node-idx mono">03</span>
          <span class="node-tag eyebrow">{t('overview.stageInvoices')}</span>
        </div>
        <div class="node-body">
          <div class="node-num mono">{openCount}</div>
          <div class="node-desc">
            {summary.invoicesSent}
            {t('invstatus.sent').toLowerCase()} · {summary.invoicesDraft}
            {t('invstatus.draft').toLowerCase()}
          </div>
        </div>
      </a>

      <div class="pipe-connector" aria-hidden="true">
        <div class="flow-line">
          <span class="flow-dot"></span>
        </div>
      </div>

      <!-- 04 SETTLED -->
      <a class="pipe-node settled" href="/invoice">
        <div class="node-head">
          <span class="node-idx mono">04</span>
          <span class="node-tag eyebrow">{t('overview.stageSettled')}</span>
        </div>
        <div class="node-body">
          <div class="node-num mono">{summary.invoicesPaid}</div>
          <div class="node-desc">{idr(Number(summary.incomeIdr) || 0)}</div>
        </div>
      </a>
    </div>
  </section>

  <!-- DUAL LEDGER PANELS: Proyek Aktif & Jurnal Piutang -->
  <div class="panels">
    <!-- Active Projects Pipeline -->
    <section class="panel ledger-panel">
      <div class="panel-head">
        <div class="head-title">
          <h2>{t('overview.activeProjects')}</h2>
          <span class="count-badge mono">{summary.activeProjects.length}</span>
        </div>
        <a class="ledger-link" href="/work">{t('common.open')} →</a>
      </div>

      {#if summary.activeProjects.length === 0}
        <div class="empty-box">
          <p class="empty">{t('overview.noActiveProjects')}</p>
          <a class="btn-link" href="/work">{t('projects.add')}</a>
        </div>
      {:else}
        <div class="ledger-table-wrap">
          <table class="ledger-table">
            <thead>
              <tr>
                <th scope="col">{t('projects.name')}</th>
                <th scope="col">{t('projects.client')}</th>
                <th scope="col" class="th-right">{t('projects.status')}</th>
              </tr>
            </thead>
            <tbody>
              {#each summary.activeProjects as p (p.id)}
                <tr>
                  <td class="r-main">{p.name}</td>
                  <td class="r-sub">{p.clientName}</td>
                  <td class="td-right">
                    <span class="status-stamp stamp-{p.status}">
                      {statusLabels[p.status] ?? p.status}
                    </span>
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
        <p class="scroll-hint">{t('common.scrollHint')}</p>
      {/if}
    </section>

    <!-- Open Invoices Ledger -->
    <section class="panel ledger-panel">
      <div class="panel-head">
        <div class="head-title">
          <h2>{t('overview.recentLedger')}</h2>
          <span class="count-badge mono">{summary.openInvoices.length}</span>
        </div>
        <a class="ledger-link" href="/invoice">{t('common.open')} →</a>
      </div>

      {#if summary.openInvoices.length === 0}
        <div class="empty-box">
          <p class="empty">{t('overview.noOpenInvoices')}</p>
          <a class="btn-link" href="/invoice">{t('invoices.add')}</a>
        </div>
      {:else}
        <div class="ledger-table-wrap">
          <table class="ledger-table">
            <thead>
              <tr>
                <th scope="col">{t('invoices.number')}</th>
                <th scope="col">{t('invoices.client')}</th>
                <th scope="col">{t('invoices.status')}</th>
                <th scope="col" class="th-right">{t('invoices.total')}</th>
              </tr>
            </thead>
            <tbody>
              {#each summary.openInvoices as inv (inv.id)}
                <tr>
                  <td class="r-main mono inv-no">{inv.number}</td>
                  <td class="r-sub">{inv.clientName}</td>
                  <td>
                    <span class="status-stamp stamp-{inv.status}">
                      {statusLabels[inv.status] ?? inv.status}
                    </span>
                  </td>
                  <td class="td-right r-amt mono">{money(inv.total, inv.currency)}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
        <p class="scroll-hint">{t('common.scrollHint')}</p>
      {/if}
    </section>
  </div>
{:else}
  <p class="muted">{t('overview.unavailable')}</p>
{/if}

<style>
  /* Strip Metrik Hero */
  .stat-grid-row {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(13rem, 1fr));
    gap: var(--space-3);
    margin-bottom: var(--space-5);
  }

  .muted {
    color: var(--text-muted);
  }

  .mono {
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
  }

  .loading-state {
    padding: var(--space-5) 0;
  }

  .pulse-bar {
    height: 3px;
    width: 6rem;
    background: var(--accent);
    margin-bottom: var(--space-2);
    animation: barPulse 1s ease-in-out infinite alternate;
  }

  @keyframes barPulse {
    from {
      opacity: 0.3;
      transform: scaleX(0.7);
    }
    to {
      opacity: 1;
      transform: scaleX(1);
    }
  }

  /* Lifecycle Pipeline Section */
  .pipeline-section {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
    margin-bottom: var(--space-5);
    position: relative;
  }

  .pipeline-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: var(--space-3);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .pipeline-legend {
    display: inline-flex;
    align-items: center;
    gap: 0.45rem;
    font-size: 0.72rem;
    color: var(--text-muted);
  }

  .pulse-dot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--accent);
    box-shadow: 0 0 0 2px var(--accent-soft);
    animation: pulseGlow 1.8s infinite;
  }

  @keyframes pulseGlow {
    0% {
      transform: scale(0.9);
      opacity: 0.7;
    }
    50% {
      transform: scale(1.15);
      opacity: 1;
    }
    100% {
      transform: scale(0.9);
      opacity: 0.7;
    }
  }

  .mono-meta {
    font-family: var(--font-mono);
    letter-spacing: 0.04em;
  }

  .pipeline-track {
    display: flex;
    align-items: stretch;
    gap: var(--space-2);
  }

  .pipe-node {
    flex: 1;
    min-width: 0;
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: var(--space-3);
    text-decoration: none;
    color: inherit;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    transition:
      border-color var(--motion),
      background-color var(--motion),
      transform var(--motion);
  }

  .pipe-node:hover {
    border-color: var(--accent);
    background: var(--surface);
    transform: translateY(-1px);
  }

  .pipe-node.attention {
    border-top: 3px solid var(--accent);
  }

  .pipe-node.settled {
    border-top: 3px solid var(--ok);
  }

  .node-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-1);
  }

  .node-idx {
    font-size: 0.72rem;
    color: var(--text-muted);
    font-weight: 700;
  }

  .node-tag {
    color: var(--text-muted);
    font-size: 0.68rem;
  }

  .node-body {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .node-num {
    font-size: 1.45rem;
    font-weight: 800;
    line-height: 1.1;
    letter-spacing: -0.03em;
  }

  .pipe-node.settled .node-num {
    color: var(--accent);
  }

  .node-desc {
    font-size: 0.75rem;
    color: var(--text-muted);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .pipe-connector {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 2rem;
    flex-shrink: 0;
  }

  .flow-line {
    position: relative;
    width: 100%;
    height: 2px;
    background: var(--line);
    overflow: hidden;
  }

  .flow-dot {
    position: absolute;
    top: 0;
    bottom: 0;
    width: 35%;
    background: var(--accent);
    animation: flowSlide 1.6s ease-in-out infinite;
  }

  @keyframes flowSlide {
    0% {
      left: -35%;
    }
    100% {
      left: 100%;
    }
  }

  /* Dual Ledger Panels */
  .panels {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-4);
    align-items: start;
  }

  .ledger-panel {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
    overflow: hidden;
  }

  .panel-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: var(--space-3);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .head-title {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }

  .panel-head h2 {
    font-size: var(--fs-h3);
    margin: 0;
    font-weight: 700;
  }

  .count-badge {
    font-size: 0.75rem;
    background: var(--surface-2);
    color: var(--text-muted);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0.05rem 0.4rem;
  }

  .ledger-link {
    font-size: 0.8rem;
    font-weight: 600;
    color: var(--accent);
    text-decoration: none;
    transition: opacity var(--motion);
  }

  .ledger-link:hover {
    text-decoration: underline;
  }

  .ledger-table-wrap {
    overflow-x: auto;
    -webkit-overflow-scrolling: touch;
    scrollbar-width: thin;
  }

  .ledger-table {
    width: 100%;
    /* Let the table be wider than the panel and scroll, instead of squeezing
       amounts and invoice numbers until they clip mid-token at 360px. */
    min-width: max-content;
    border-collapse: collapse;
    font-size: 0.88rem;
  }

  .ledger-table .th-right,
  .ledger-table .td-right,
  .ledger-table .inv-no {
    white-space: nowrap;
  }

  .ledger-table th {
    text-align: left;
    padding: 0.45rem 0.5rem;
    font-size: var(--fs-label);
    color: var(--text-muted);
    text-transform: uppercase;
    letter-spacing: 0.05em;
    font-weight: 600;
    border-bottom: 1px solid var(--line);
    background: var(--surface);
  }

  .ledger-table td {
    padding: 0.55rem 0.5rem;
    border-bottom: 1px solid var(--line);
    vertical-align: middle;
  }

  .ledger-table tr:last-child td {
    border-bottom: none;
  }

  .th-right,
  .td-right {
    text-align: right;
  }

  .r-main {
    font-weight: 600;
  }

  .inv-no {
    color: var(--text);
    font-size: 0.82rem;
  }

  .r-sub {
    color: var(--text-muted);
    font-size: 0.82rem;
  }

  .r-amt {
    font-weight: 700;
    white-space: nowrap;
  }

  /* Status Stamps */
  .status-stamp {
    display: inline-block;
    font-family: var(--font-mono);
    font-size: 0.68rem;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    padding: 0.1rem 0.45rem;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    white-space: nowrap;
  }

  .stamp-active {
    border-color: color-mix(in srgb, var(--ok) 40%, var(--line));
    background: var(--ok-soft);
    color: var(--ok);
  }

  .stamp-paused {
    border-color: var(--line);
    background: var(--surface-2);
    color: var(--text-muted);
  }

  .stamp-done,
  .stamp-paid {
    border-color: color-mix(in srgb, var(--ok) 50%, var(--line));
    background: var(--ok-soft);
    color: var(--ok);
  }

  .stamp-draft {
    border-color: var(--line);
    background: var(--surface-2);
    color: var(--text-muted);
  }

  .stamp-sent {
    border-color: color-mix(in srgb, var(--accent) 50%, var(--line));
    background: var(--accent-soft);
    color: var(--accent);
  }

  .stamp-void {
    border-color: color-mix(in srgb, var(--danger) 50%, var(--line));
    background: var(--danger-soft);
    color: var(--danger);
    text-decoration: line-through;
  }

  .empty-box {
    padding: var(--space-4) var(--space-2);
    text-align: center;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: var(--space-3);
  }

  .empty {
    color: var(--text-muted);
    font-size: 0.88rem;
    margin: 0;
  }

  /* Responsiveness: <820px, <640px, <400px */
  @media (max-width: 820px) {
    .panels {
      grid-template-columns: 1fr;
    }
  }

  @media (max-width: 680px) {
    .pipeline-track {
      flex-direction: column;
      gap: var(--space-2);
    }
    .pipe-connector {
      width: 100%;
      height: 0.75rem;
    }
    .flow-line {
      width: 2px;
      height: 100%;
      margin: 0 auto;
    }
    .flow-dot {
      width: 100%;
      height: 40%;
      animation: flowSlideVert 1.6s ease-in-out infinite;
    }
  }

  @keyframes flowSlideVert {
    0% {
      top: -40%;
      left: 0;
    }
    100% {
      top: 100%;
      left: 0;
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .pulse-bar,
    .pulse-dot,
    .flow-dot {
      animation: none;
    }
  }

  @media (max-width: 400px) {
    .stat-grid-row {
      grid-template-columns: 1fr;
    }
    .panel {
      padding: var(--space-3);
    }
    .ledger-table td,
    .ledger-table th {
      padding: 0.45rem 0.35rem;
      font-size: 0.82rem;
    }
  }
  /* The ledgers scroll sideways on a phone; say so instead of letting the
     total look cut off. */
  .scroll-hint {
    display: none;
    margin: var(--space-2) 0 0;
    font-size: var(--fs-label);
    color: var(--text-muted);
  }

  @media (max-width: 720px) {
    .scroll-hint {
      display: block;
    }
  }
</style>
