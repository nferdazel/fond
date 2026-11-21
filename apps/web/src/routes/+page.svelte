<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import StatusMark from '$components/StatusMark.svelte';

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
    // The currency decides the decimals (USD 2, IDR 0); forcing 0 showed
    // USD 1000.50 as $1,001 next to a PDF that kept the cents.
    return new Intl.NumberFormat(i18n.intlLocale(), { style: 'currency', currency }).format(n || 0);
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

  // Hero speaks one currency. The other one is a small second line, never a
  // second figure on the same baseline. The currency mark is set small next to
  // the digits so the digits themselves can be as large as the column allows.
  const heroCurrency = $derived(
    (outstandingIdr > 0 && outstandingUsd > 0) || outstandingUsd === 0 ? 'IDR' : 'USD'
  );

  const heroParts = $derived.by(() => {
    const amount = heroCurrency === 'IDR' ? outstandingIdr : outstandingUsd;
    const parts = new Intl.NumberFormat(i18n.intlLocale(), {
      style: 'currency',
      currency: heroCurrency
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
      return `+ ${money(outstandingUsd, 'USD')}`;
    }
    return '';
  });

  const heroBreakdown = $derived.by(() => {
    const s = summary;
    if (!s) return '';
    return [
      `${openCount} ${t('overview.openInvoices').toLowerCase()}`,
      `${s.invoicesSent} ${t('invstatus.sent').toLowerCase()}`,
      `${s.invoicesDraft} ${t('invstatus.draft').toLowerCase()}`
    ].join(' · ');
  });

  const settledShare = $derived(
    totalInvoices > 0 ? Math.round(((summary?.invoicesPaid ?? 0) / totalInvoices) * 100) : 0
  );

  // The rail's dot carries real volume by area, not diameter: 10px at zero,
  // 34px at the busiest stage, so the eye reads area the way it reads a number.
  const AREA_MIN = 100; // 10px diameter
  const AREA_MAX = 1156; // 34px diameter
  const railNodes = $derived.by(() => {
    const s = summary;
    if (!s) return [];
    const values = [s.clients, s.activeProjects.length, openCount, s.invoicesPaid];
    const max = Math.max(...values, 1);
    return [
      {
        key: 'clients',
        label: t('overview.stageClients'),
        value: s.clients,
        href: '/work',
        note: '',
        attention: false
      },
      {
        key: 'projects',
        label: t('overview.stageProjects'),
        value: s.activeProjects.length,
        href: '/work',
        note: '',
        attention: false
      },
      {
        key: 'invoices',
        label: t('overview.stageInvoices'),
        value: openCount,
        href: '/invoice',
        note: `${s.invoicesSent} ${t('invstatus.sent').toLowerCase()} · ${s.invoicesDraft} ${t(
          'invstatus.draft'
        ).toLowerCase()}`,
        attention: openCount > 0
      },
      {
        key: 'settled',
        label: t('overview.stageSettled'),
        value: s.invoicesPaid,
        href: '/invoice',
        note: '',
        attention: false
      }
    ].map((node) => ({
      ...node,
      dot: Math.round(Math.sqrt(AREA_MIN + (node.value / max) * (AREA_MAX - AREA_MIN)))
    }));
  });
</script>

<svelte:head>
  <title>{t('overview.title')} · fond</title>
</svelte:head>

<PageHeader title={t('overview.title')}>
  <a class="btn-link" href="/work">{t('nav.work')}</a>
  <a class="btn-link" href="/invoice">{t('nav.billing')}</a>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <section class="hero" aria-busy="true">
    <div class="hero-main">
      <span class="band-label">{t('overview.outstanding')}</span>
      <div class="hero-skeleton" aria-hidden="true"></div>
      <p class="hero-note muted">{t('app.loading')}</p>
    </div>
  </section>
{:else if error}
  <section class="hero" aria-label={t('overview.outstanding')}>
    <div class="hero-main">
      <span class="band-label">{t('overview.outstanding')}</span>
      <p class="hero-figure hero-dash mono tabular">—</p>
      <div class="hero-retry">
        <span class="muted">{t('overview.unavailable')}</span>
        <button type="button" class="retry-btn" onclick={load}>{t('overview.retry')}</button>
      </div>
    </div>
  </section>
{:else if summary}
  <!-- HERO: one number owns the fold, the other KPIs are a scale around it -->
  <section class="hero" aria-label={t('overview.outstanding')}>
    <div class="hero-main">
      <span class="band-label">{t('overview.outstanding')}</span>
      <p
        class="hero-figure mono tabular"
        class:hero-live={openCount > 0}
        style="--digits: {heroParts.digits.length}"
      >
        <span class="hero-cur">{heroParts.cur}</span>
        {heroParts.digits}
      </p>
      {#if heroAlt}
        <p class="hero-alt mono tabular">{heroAlt}</p>
      {/if}
      <p class="hero-note">{heroBreakdown}</p>
      {#if totalInvoices === 0}
        <p class="hero-note">
          <a href="/invoice">{t('invoices.add')}</a>
        </p>
      {/if}
    </div>

    <dl class="ledger">
      <div class="ledger-cell">
        <dt class="band-label">{t('overview.income')}</dt>
        <dd class="ledger-val mono tabular">{idr(Number(summary.incomeIdr) || 0)}</dd>
      </div>
      <div class="ledger-cell">
        <dt class="band-label">{t('overview.invoicesPaid')}</dt>
        <dd class="ledger-val mono tabular">
          {summary.invoicesPaid}
          {#if totalInvoices > 0}
            <span class="ledger-sub"
              >{settledShare}% {t('overview.stageSettled').toLowerCase()}</span
            >
          {/if}
        </dd>
      </div>
      <div class="ledger-cell">
        <dt class="band-label">{t('overview.activeProjects')}</dt>
        <dd class="ledger-val mono tabular">{summary.activeProjects.length}</dd>
      </div>
      <div class="ledger-cell">
        <dt class="band-label">{t('overview.projects')}</dt>
        <dd class="ledger-val mono tabular">
          {summary.projects}
          <span class="ledger-sub">{summary.clients} {t('clients.title').toLowerCase()}</span>
        </dd>
      </div>
    </dl>
  </section>

  <!-- RAIL: one typographic line, node size carries volume, drawn once -->
  <section class="pipeline" aria-label={t('overview.pipeline')}>
    <div class="rail">
      <div class="rail-line" aria-hidden="true"></div>
      {#each railNodes as node, i (node.key)}
        <a
          class="rail-stop"
          class:attention={node.attention}
          class:settled={node.key === 'settled'}
          href={node.href}
        >
          <span class="stop-label">{node.label}</span>
          <span class="rail-dot" style="--dot: {node.dot}px; --i: {i}" aria-hidden="true"></span>
          <span class="stop-num tabular">{node.value}</span>
          {#if node.note}
            <span class="stop-note">{node.note}</span>
          {/if}
        </a>
      {/each}
    </div>
  </section>

  <!-- LEDGERS: no boxes, a heavy top rule and whitespace do the separating -->
  <div class="panels">
    <section class="ledger-panel">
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
                <th scope="col" class="status-col">{t('projects.status')}</th>
              </tr>
            </thead>
            <tbody>
              {#each summary.activeProjects as p (p.id)}
                <tr>
                  <td class="cell-primary">{p.name}</td>
                  <td class="cell-secondary">{p.clientName}</td>
                  <td class="status-col">
                    <StatusMark status={p.status} />
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
        <p class="scroll-hint">{t('common.scrollHint')}</p>
      {/if}
    </section>

    <section class="ledger-panel">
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
                <th scope="col" class="status-col">{t('invoices.status')}</th>
                <th scope="col" class="th-right">{t('invoices.total')}</th>
              </tr>
            </thead>
            <tbody>
              {#each summary.openInvoices as inv (inv.id)}
                <tr>
                  <td class="cell-primary mono inv-no">{inv.number}</td>
                  <td class="cell-secondary">{inv.clientName}</td>
                  <td class="status-col">
                    <StatusMark status={inv.status} />
                  </td>
                  <td class="td-right r-amt cell-amount mono">{money(inv.total, inv.currency)}</td>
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
  .muted {
    color: var(--text-muted);
  }

  .mono {
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
  }

  /* Hero: the figure is measured against its own column, so it can never be
     wider than the space it owns (the viewport clamp overflows at 1280). */
  .hero {
    display: grid;
    grid-template-columns: minmax(0, 1.62fr) minmax(0, 1fr);
    gap: var(--space-6);
    align-items: start;
    margin-bottom: var(--space-6);
  }

  .hero-main {
    container-type: inline-size;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    min-width: 0;
  }

  .hero-figure {
    margin: 0;
    /* Fit the digits to the column they own: 10 digits at 1280 resolve to
       ~5.4rem, and a longer amount simply gets a smaller figure. */
    font-size: clamp(3rem, calc(148cqw / var(--digits, 10)), var(--fs-figure));
    font-weight: 800;
    letter-spacing: var(--tracking-display);
    line-height: 0.92;
    color: var(--text);
    white-space: nowrap;
  }

  .hero-cur {
    font-size: 0.28em;
    font-weight: 700;
    letter-spacing: var(--tracking-data);
    vertical-align: 0.72em;
  }

  /* No figure to show: a dash, not a full-width rule. */
  .hero-dash {
    font-size: var(--fs-figure);
    letter-spacing: 0;
    color: var(--text-muted);
  }

  /* One of the three accent marks on this screen. */
  .hero-live {
    color: var(--accent);
  }

  .hero-alt {
    margin: 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
    letter-spacing: var(--tracking-data);
  }

  .hero-note {
    margin: 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
    max-width: 30rem;
  }

  .hero-retry {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    flex-wrap: wrap;
    font-size: var(--fs-data);
  }

  .retry-btn {
    min-height: 38px;
  }

  /* A placeholder at hero height: the layout does not jump when data lands. */
  .hero-skeleton {
    height: clamp(3rem, 16cqw, var(--fs-figure));
    max-width: 26rem;
    background: var(--surface-2);
    border-radius: 2px;
  }

  .ledger {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-4) var(--space-5);
    margin: 0;
    padding-left: var(--space-5);
    border-left: 1px solid var(--line);
  }

  .ledger-cell {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
  }

  .ledger-cell dt {
    margin: 0;
  }

  .ledger-val {
    margin: 0;
    font-size: var(--fs-h2);
    font-weight: 700;
    letter-spacing: var(--tracking-heading);
    color: var(--text);
  }

  .ledger-sub {
    display: block;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    letter-spacing: 0;
  }

  /* Pipeline: no cards, one rail, dot size = real volume. */
  .pipeline {
    border-top: 1px solid var(--line-strong);
    padding-top: var(--space-4);
    margin-bottom: var(--space-6);
  }

  .rail {
    position: relative;
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: var(--space-5);
    padding-top: var(--space-5);
  }

  /* The rule is drawn once, at the dot row's centre: the label row above it is
     a fixed 16px and the dot row 40px, so the centre is predictable. */
  .rail-line {
    position: absolute;
    left: 0;
    right: 0;
    top: calc(var(--space-5) + 36px);
    height: 2px;
    background: var(--line);
    transform-origin: left center;
    animation: rail-draw 240ms cubic-bezier(0.16, 1, 0.3, 1) both;
  }

  .rail-stop {
    display: flex;
    flex-direction: column;
    gap: 0;
    min-height: 44px;
    text-decoration: none;
    color: inherit;
    position: relative;
    transition: color var(--motion);
  }

  .rail-stop:hover .stop-num {
    text-decoration: underline;
    text-underline-offset: 3px;
  }

  .stop-label {
    display: block;
    min-height: 16px;
    font-size: var(--fs-data);
    line-height: 16px;
    color: var(--text-muted);
  }

  /* The dot row is a fixed 40px band, so a 10px and a 34px dot share one axis. */
  .rail-dot {
    display: flex;
    align-items: center;
    min-height: 40px;
  }

  .rail-dot::before {
    content: '';
    box-sizing: border-box;
    width: var(--dot, 10px);
    height: var(--dot, 10px);
    border: 2px solid var(--text);
    border-radius: 50%;
    /* canvas-filled, so the rule neither crosses the ring nor shows inside it */
    background: var(--canvas);
    box-shadow: 0 0 0 3px var(--canvas);
    animation: rail-dot-in 180ms ease-out both;
    animation-delay: calc(120ms + var(--i, 0) * 40ms);
  }

  /* Open work is a ring, the stage that needs attention takes the accent,
     settled work is filled. One vocabulary, no new colour. */
  .rail-stop.attention .rail-dot::before {
    border-color: var(--accent);
  }

  .rail-stop.settled .rail-dot::before {
    border-color: var(--text);
    background: var(--text);
  }

  .stop-num {
    margin-top: 8px;
    font-size: var(--fs-h2);
    font-weight: 700;
    line-height: 1.1;
    letter-spacing: var(--tracking-heading);
    font-variant-numeric: tabular-nums;
  }

  .stop-note {
    margin-top: 2px;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  @keyframes rail-draw {
    from {
      transform: scaleX(0);
    }
    to {
      transform: scaleX(1);
    }
  }

  @keyframes rail-dot-in {
    from {
      opacity: 0;
    }
    to {
      opacity: 1;
    }
  }

  /* Ledgers: heavy top rule instead of a bordered card. */
  .panels {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-6);
    align-items: start;
  }

  .ledger-panel {
    border-top: 2px solid var(--text);
    padding-top: var(--space-3);
    min-width: 0;
  }

  .panel-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-3);
    margin-bottom: var(--space-3);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .head-title {
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
  }

  .panel-head h2 {
    font-size: var(--fs-h3);
    margin: 0;
    font-weight: 700;
  }

  .count-badge {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
  }

  .ledger-link {
    font-size: var(--fs-data);
    font-weight: 600;
    color: var(--text-muted);
    text-decoration: none;
    transition: color var(--motion);
  }

  .ledger-link:hover {
    color: var(--text);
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
    font-size: var(--fs-body);
  }

  .ledger-table .th-right,
  .ledger-table .td-right,
  .ledger-table .inv-no {
    white-space: nowrap;
  }

  .ledger-table th {
    text-align: left;
    padding: 0.45rem 0.5rem;
    font-size: var(--fs-data);
    color: var(--text-muted);
    letter-spacing: var(--tracking-data);
    font-weight: 600;
    border-bottom: 1px solid var(--line);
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

  .inv-no {
    color: var(--text);
    font-size: var(--fs-data);
  }

  .r-amt {
    font-weight: 700;
    white-space: nowrap;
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
    font-size: var(--fs-body);
    margin: 0;
  }

  /* Responsiveness: <900px stack, <560px the rail turns vertical */
  @media (max-width: 900px) {
    .hero {
      grid-template-columns: minmax(0, 1fr);
      gap: var(--space-5);
    }

    .ledger {
      grid-template-columns: 1fr 1fr;
      padding-left: 0;
      border-left: none;
      border-top: 1px solid var(--line);
      padding-top: var(--space-4);
    }

    .panels {
      grid-template-columns: 1fr;
      gap: var(--space-5);
    }
  }

  @media (max-width: 560px) {
    .hero-figure {
      /* Below the hero column the figure is bound by the phone width. The 3rem
         floor of the base clamp is wider than the column once the amount runs
         past ten characters, and a min that beats the max wins, so the fit
         formula never applied on a phone. Lower the floor here and let the
         column decide; the coefficient leaves a few px for the currency mark. */
      font-size: clamp(1.75rem, calc(140cqw / var(--digits, 10)), var(--fs-figure));
      letter-spacing: var(--tracking-display);
    }

    /* Two half-width cells cannot hold an IDR figure at heading size. */
    .ledger {
      grid-template-columns: minmax(0, 1fr);
    }

    .ledger-val {
      font-size: var(--fs-h3);
    }

    .hero-skeleton {
      height: 3rem;
    }

    .rail {
      grid-template-columns: minmax(0, 1fr);
      gap: var(--space-4);
      padding-top: 0;
    }

    .rail-line {
      left: 7px;
      right: auto;
      top: 0;
      bottom: 0;
      width: 2px;
      height: auto;
      transform-origin: center top;
      animation-name: rail-draw-y;
    }

    .rail-stop {
      padding-left: var(--space-5);
    }

    /* One vertical axis at 7px; every dot is centred on it whatever its size. */
    .rail-dot {
      min-height: 24px;
      margin-left: calc(7px - var(--space-5));
    }

    .rail-dot::before {
      width: clamp(10px, calc(var(--dot, 10px) * 0.7), 24px);
      height: clamp(10px, calc(var(--dot, 10px) * 0.7), 24px);
      transform: translateX(-50%);
    }

    .stop-note {
      overflow-wrap: anywhere;
    }
  }

  @keyframes rail-draw-y {
    from {
      transform: scaleY(0);
    }
    to {
      transform: scaleY(1);
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .rail-line,
    .rail-dot {
      animation: none;
      transform: none;
      opacity: 1;
    }
  }

  /* The ledgers scroll sideways on a phone; say so instead of letting the
     total look cut off. */
  .scroll-hint {
    display: none;
    margin: var(--space-2) 0 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  @media (max-width: 720px) {
    .scroll-hint {
      display: block;
    }
  }
</style>
