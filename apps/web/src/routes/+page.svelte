<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { monitorApi, type MonitorStatus } from '$lib/monitors';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import StatusMark from '$components/StatusMark.svelte';

  const cached = summaryApi.getCached();
  let summary = $state<Summary | null>(cached ?? null);
  let monitors = $state<MonitorStatus[] | null>(monitorApi.getCached() ?? null);
  let loading = $state(!cached);
  let error = $state('');
  let readAt = $state<Date | null>(null);

  async function load() {
    if (!summary) loading = true;
    error = '';
    try {
      summary = await summaryApi.get();
      readAt = new Date();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
    // The server row is a courtesy, not the point of the screen: a failure here
    // leaves the row muted, never red and never a page-level error.
    try {
      monitors = await monitorApi.list();
    } catch {
      monitors = null;
    }
  }

  onMount(load);

  function money(n: number, currency: string): string {
    // The currency decides the decimals (USD 2, IDR 0); forcing 0 showed
    // USD 1000.50 as $1,001 next to a PDF that kept the cents.
    return new Intl.NumberFormat(i18n.intlLocale(), { style: 'currency', currency }).format(n || 0);
  }

  /** Digits only: the ledger prints the currency as its own small mark. */
  function amount(n: number, currency: string): string {
    const digits = new Intl.NumberFormat(i18n.intlLocale(), {
      style: 'currency',
      currency
    }).resolvedOptions().maximumFractionDigits;
    return new Intl.NumberFormat(i18n.intlLocale(), {
      minimumFractionDigits: digits,
      maximumFractionDigits: digits
    }).format(n || 0);
  }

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

  // The statement speaks one currency. The other one is a sentence under it,
  // never a second figure on the same baseline.
  const heroCurrency = $derived(
    (outstandingIdr > 0 && outstandingUsd > 0) || outstandingUsd === 0 ? 'IDR' : 'USD'
  );

  const heroParts = $derived.by(() => {
    const amount = heroCurrency === 'IDR' ? outstandingIdr : outstandingUsd;
    const parts = new Intl.NumberFormat(i18n.intlLocale(), {
      style: 'currency',
      currency: heroCurrency,
      maximumFractionDigits: heroCurrency === 'IDR' ? 0 : 2
    }).formatToParts(amount || 0);
    return {
      cur: parts
        .filter((p) => p.type === 'currency')
        .map((p) => p.value)
        .join(''),
      digits: parts
        .filter((p) => p.type !== 'currency' && p.type !== 'literal')
        .map((p) => p.value)
        .join('')
    };
  });

  const heroAlt = $derived.by(() => {
    if (outstandingIdr > 0 && outstandingUsd > 0) {
      return `${t('overview.plus')} ${money(outstandingUsd, 'USD')}`;
    }
    return '';
  });

  const heroBreakdown = $derived.by(() => {
    const s = summary;
    if (!s) return '';
    return [
      `${s.invoicesSent} ${t('invstatus.sent').toLowerCase()}`,
      `${s.invoicesDraft} ${t('invstatus.draft').toLowerCase()}`
    ].join(' · ');
  });

  const clientsWithWork = $derived(
    new Set((summary?.activeProjects ?? []).map((p) => p.clientName)).size
  );

  const projectNote = $derived(
    (summary?.activeProjects ?? [])
      .map((p) => `${p.name} ${t('overview.for')} ${p.clientName}`)
      .join(', ')
  );

  const totalMonitorCount = $derived(monitors?.length ?? 0);
  const downMonitors = $derived((monitors ?? []).filter((m) => m.up === false));
  const serverNote = $derived.by(() => {
    if (monitors === null) return t('overview.serverUnknown');
    if (downMonitors.length === 0) return t('overview.serverGreen');
    return downMonitors.map((m) => m.name).join(', ');
  });

  const today = $derived(
    new Intl.DateTimeFormat(i18n.intlLocale(), {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
      year: 'numeric'
    }).format(readAt ?? new Date())
  );

  const readLine = $derived(
    readAt
      ? `${t('overview.readFrom')} · ${new Intl.DateTimeFormat(i18n.intlLocale(), {
          hour: '2-digit',
          minute: '2-digit'
        }).format(readAt)}`
      : t('overview.readFrom')
  );
</script>

<svelte:head>
  <title>{t('overview.title')} · fond</title>
</svelte:head>

<PageHeader title={t('overview.title')} headline={t('page.overview.headline')}>
  <div class="aside">
    <span class="date mono">{today}</span>
    {#if summary}
      <span>
        {summary.clients}
        {t('clients.title').toLowerCase()}, {summary.activeProjects.length}
        {t('overview.activeProjects').toLowerCase()}, {openCount}
        {t('overview.openInvoices').toLowerCase()}.
      </span>
    {:else if loading}
      <span class="muted">{t('app.loading')}</span>
    {:else}
      <span class="muted">{t('overview.unavailable')}</span>
    {/if}
  </div>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <section class="statement" aria-busy="true">
    <span class="band-label">{t('overview.outstanding')}</span>
    <div class="statement-body">
      <div class="figure-skeleton" aria-hidden="true"></div>
      <p class="note muted">{t('app.loading')}</p>
    </div>
  </section>
{:else if error}
  <section class="statement" aria-label={t('overview.outstanding')}>
    <span class="band-label">{t('overview.outstanding')}</span>
    <div class="statement-body">
      <p class="figure figure-dash">-</p>
      <p class="note">
        <span class="muted">{t('overview.unavailable')}</span>
        <button type="button" onclick={load}>{t('overview.retry')}</button>
      </p>
    </div>
  </section>
{:else if summary}
  <!-- THE STATEMENT: one figure holds the fold -->
  <section class="statement" aria-label={t('overview.outstanding')}>
    <span class="band-label">{t('overview.outstanding')}</span>
    <div class="statement-body">
      <p class="figure" style="--digits: {heroParts.digits.length}">
        <span class="figure-cur">{heroParts.cur}</span>{heroParts.digits}
      </p>
      <p class="note">
        <span>{heroAlt || heroBreakdown}</span>
        {#if heroAlt && heroBreakdown}
          <span>{heroBreakdown}</span>
        {/if}
      </p>
      {#if totalInvoices === 0}
        <p class="note"><a href="/invoice">{t('invoices.add')}</a></p>
      {/if}
    </div>
  </section>

  <!-- FOUR ROWS: label, value, note. No rule between them. -->
  <dl class="rows">
    <div class="row">
      <dt>{t('overview.income')}</dt>
      <dd class="row-value">{money(Number(summary.incomeIdr) || 0, 'IDR')}</dd>
      <dd class="row-note">
        {summary.invoicesPaid}
        {t('overview.ofPaid')}
        {totalInvoices}
        {t('invoices.title').toLowerCase()}.
      </dd>
    </div>
    <div class="row">
      <dt>{t('overview.activeProjects')}</dt>
      <dd class="row-value">{summary.activeProjects.length}</dd>
      <dd class="row-note">{projectNote}</dd>
    </div>
    <div class="row">
      <dt>{t('clients.title')}</dt>
      <dd class="row-value">{summary.clients}</dd>
      <dd class="row-note">
        {clientsWithWork}
        {t('overview.withWork')}.
      </dd>
    </div>
    <div class="row">
      <dt>{t('nav.server')}</dt>
      <dd class="row-value" class:late={downMonitors.length > 0}>
        {#if monitors === null}
          -
        {:else if downMonitors.length > 0}
          {downMonitors.length} {t('overview.down')}
        {:else}
          {t('overview.allUp')}
        {/if}
      </dd>
      <dd class="row-note">
        {#if monitors === null}
          {serverNote}
        {:else}
          {serverNote} · {totalMonitorCount} {t('server.monitorsTitle').toLowerCase()}
        {/if}
      </dd>
    </div>
  </dl>

  <!-- PAIRS: projects in flight, open invoices -->
  <div class="pairs">
    <section class="pair">
      <div class="pair-head">
        <h2>{t('overview.projectsInFlight')}</h2>
        <a href="/work">{t('overview.allProjects')}</a>
      </div>

      {#if summary.activeProjects.length === 0}
        <p class="empty">{t('overview.noActiveProjects')}</p>
        <p class="empty-action"><a href="/work">{t('projects.add')}</a></p>
      {:else}
        <table>
          <thead>
            <tr>
              <th scope="col">{t('projects.name')}</th>
              <th scope="col">{t('projects.client')}</th>
              <th scope="col">{t('projects.status')}</th>
            </tr>
          </thead>
          <tbody>
            {#each summary.activeProjects as p (p.id)}
              <tr>
                <td>
                  {p.name}
                  <span class="client-line muted">{p.clientName}</span>
                </td>
                <td class="muted client-col">{p.clientName}</td>
                <td><StatusMark status={p.status} /></td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
    </section>

    <section class="pair">
      <div class="pair-head">
        <h2>{t('overview.openInvoices')}</h2>
        <a href="/invoice">{t('overview.goToBilling')}</a>
      </div>

      {#if summary.openInvoices.length === 0}
        <p class="empty">{t('overview.noOpenInvoices')}</p>
        <p class="empty-action"><a href="/invoice">{t('invoices.add')}</a></p>
      {:else}
        <table>
          <thead>
            <tr>
              <th scope="col">{t('invoices.number')}</th>
              <th scope="col">{t('invoices.status')}</th>
              <th scope="col" class="r">{t('invoices.total')}</th>
            </tr>
          </thead>
          <tbody>
            {#each summary.openInvoices as inv (inv.id)}
              <tr>
                <td class="mono">{inv.number}</td>
                <td><StatusMark status={inv.status} /></td>
                <td class="r money">
                  <span class="cur">{inv.currency}</span>{amount(inv.total, inv.currency)}
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
    </section>
  </div>

  <p class="foot">{readLine}</p>
{:else}
  <p class="muted">{t('overview.unavailable')}</p>
{/if}

<style>
  /* Assistant pages: the page-header grid supplies the headline and the aside;
     the body below is the same 12 columns. */
  .aside {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    line-height: 1.5;
  }

  .date {
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  /* Statement: label in 1/4, the figure from 4/13. */
  .statement {
    display: grid;
    grid-template-columns: repeat(12, minmax(0, 1fr));
    column-gap: var(--grid-gutter);
    align-items: baseline;
    margin: 0 0 var(--space-7);
  }

  .statement > .band-label {
    grid-column: 1 / span 3;
  }

  .statement-body {
    grid-column: 4 / span 9;
    min-width: 0;
    /* the figure is fitted to its own column, never the viewport */
    container-type: inline-size;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .figure {
    margin: 0;
    font-family: var(--font-serif-display);
    font-weight: 300;
    /* 10 digits at 1184 resolve to about 4.5rem; a longer amount simply gets
       a smaller figure instead of overflowing the column. */
    font-size: clamp(2.25rem, calc(126cqw / var(--digits, 10)), var(--fs-figure));
    line-height: 0.96;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums lining-nums;
    color: var(--text);
    white-space: nowrap;
  }

  .figure-cur {
    font-size: 0.34em;
    letter-spacing: 0;
    vertical-align: 0.85em;
    color: var(--text-muted);
    margin-right: 0.35em;
  }

  .figure-dash {
    font-size: var(--fs-figure);
    color: var(--text-muted);
    letter-spacing: 0;
  }

  .note {
    margin: 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
    max-width: 34rem;
    display: flex;
    gap: var(--space-3);
    flex-wrap: wrap;
    align-items: baseline;
  }

  .figure-skeleton {
    height: clamp(2.25rem, 15cqw, var(--fs-figure));
    max-width: 24rem;
    background: var(--surface-2);
  }

  /* Four rows: label 1/4, value 4/7, note 7/13. */
  .rows {
    margin: 0 0 var(--space-8);
    display: flex;
    flex-direction: column;
  }

  .row {
    display: grid;
    grid-template-columns: repeat(12, minmax(0, 1fr));
    column-gap: var(--grid-gutter);
    align-items: baseline;
    padding: var(--space-5) 0;
  }

  .row dt {
    grid-column: 1 / span 3;
    font-size: var(--fs-micro);
    letter-spacing: 0.12em;
    text-transform: uppercase;
    color: var(--text-muted);
  }

  .row-value {
    grid-column: 4 / span 3;
    margin: 0;
    font-size: 1.5rem;
    font-variant-numeric: tabular-nums;
    letter-spacing: var(--tracking-heading);
    color: var(--text);
  }

  .row-value.late {
    color: var(--mark);
  }

  .row-note {
    grid-column: 7 / span 6;
    margin: 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  /* Pairs: projects, invoices. Side by side from 960. */
  .pairs {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    column-gap: var(--space-7);
    row-gap: var(--space-8);
  }

  .pair {
    min-width: 0;
  }

  .pair-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-4);
    margin-bottom: var(--space-4);
  }

  .pair-head h2 {
    font-family: var(--font-serif);
    font-weight: 400;
    font-size: var(--fs-h2);
    letter-spacing: var(--tracking-heading);
  }

  .pair-head a {
    font-size: var(--fs-data);
    color: var(--text-muted);
    text-decoration: none;
    white-space: nowrap;
  }

  .pair-head a:hover {
    color: var(--text);
    text-decoration: underline;
  }

  table {
    width: 100%;
    border-collapse: collapse;
    table-layout: auto;
  }

  th {
    font-size: var(--fs-micro);
    letter-spacing: 0.12em;
    text-transform: uppercase;
    font-weight: 500;
    color: var(--text-muted);
    text-align: left;
    padding: 0 var(--space-3) var(--space-3) 0;
    white-space: nowrap;
  }

  td {
    font-size: var(--fs-body);
    padding: var(--space-3) var(--space-3) var(--space-3) 0;
    padding-left: 0;
    vertical-align: baseline;
    color: var(--text);
  }

  th:last-child,
  td:last-child {
    padding-right: 0;
  }

  .r {
    text-align: right;
  }

  .money {
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  .cur {
    font-size: var(--fs-micro);
    letter-spacing: 0.08em;
    color: var(--text-muted);
    margin-right: 0.45em;
  }

  .empty {
    margin: 0;
    font-size: var(--fs-body);
    color: var(--text-muted);
  }

  .empty-action {
    margin: var(--space-3) 0 0;
    font-size: var(--fs-body);
  }

  .foot {
    margin: var(--space-8) 0 0;
    font-size: var(--fs-micro);
    letter-spacing: 0.06em;
    color: var(--text-muted);
  }

  .client-line {
    display: none;
    margin-top: 2px;
  }

  .muted {
    color: var(--text-muted);
  }

  @media (max-width: 959px) {
    .statement > .band-label {
      grid-column: 1 / -1;
      margin-bottom: var(--space-2);
    }

    .statement-body {
      grid-column: 1 / -1;
    }

    /* Label and value share a line on a phone; the note drops below. */
    .row {
      grid-template-columns: minmax(0, 1fr) auto;
      column-gap: var(--space-4);
      padding: var(--space-4) 0;
    }

    .row dt {
      grid-column: 1;
    }

    .row-value {
      grid-column: 2;
      text-align: right;
      grid-row: 1;
      font-size: 1.25rem;
    }

    .row-note {
      grid-column: 1 / -1;
      margin-top: var(--space-1);
    }

    .pairs {
      grid-template-columns: minmax(0, 1fr);
    }
  }

  @media (max-width: 559px) {
    .figure {
      /* The column is the phone now; let it decide the size. */
      font-size: clamp(1.875rem, calc(118cqw / var(--digits, 10)), var(--fs-figure));
    }

    /* The client column folds into the name cell: the table keeps its
       semantics and no cell is wider than the phone. */
    .client-col,
    .pair th:nth-child(2) {
      display: none;
    }

    .client-line {
      display: block;
      font-size: var(--fs-data);
    }
  }
</style>
