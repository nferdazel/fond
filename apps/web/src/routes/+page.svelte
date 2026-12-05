<script lang="ts">
  import { onMount } from 'svelte';
  import { resolve } from '$app/paths';
  import { ApiError } from '$lib/api';
  import { summaryApi } from '$lib/summary';
  import { monitorApi } from '$lib/monitors';
  import type { MonitorStatus, Incident } from '$lib/monitors';
  import { projectApi } from '$lib/projects';
  import { t } from '$lib/i18n.svelte';
  import type { Summary, InvoiceRow, Project } from '$lib/types';
  import { amount, money, dayMonth, dateTime, longDate, percent, hours } from '$lib/format';

  const cachedSummary = summaryApi.getCached();
  const cachedMonitors = monitorApi.getCached();
  const cachedIncidents = monitorApi.getCachedIncidents();
  const cachedProjects = projectApi.getCached();

  let summary = $state<Summary | null>(cachedSummary ?? null);
  let monitors = $state<MonitorStatus[] | null>(cachedMonitors ?? null);
  let incidents = $state<Incident[] | null>(cachedIncidents ?? null);
  let projects = $state<Project[] | null>(cachedProjects ?? null);
  let loading = $state(!cachedSummary);
  let summaryError = $state('');
  let monitorsFailed = $state(false);
  let incidentsFailed = $state(false);
  let projectsFailed = $state(false);

  /**
   * One request per thing the page reads, each owning its own failure: a 500 on
   * the check register must not blank the money, and a missing register must
   * never be printed as "0 of 0".
   */
  async function load() {
    summaryError = '';
    const [s, m, i, p] = await Promise.allSettled([
      summaryApi.get(),
      monitorApi.list(),
      monitorApi.incidents(),
      projectApi.list()
    ]);

    if (s.status === 'fulfilled') summary = s.value;
    else summaryError = s.reason instanceof ApiError ? s.reason.message : t('overview.unavailable');

    monitorsFailed = m.status === 'rejected';
    if (m.status === 'fulfilled') monitors = m.value;

    incidentsFailed = i.status === 'rejected';
    if (i.status === 'fulfilled') incidents = i.value;

    projectsFailed = p.status === 'rejected';
    if (p.status === 'fulfilled') projects = p.value;

    loading = false;
  }

  onMount(load);

  /* ── the contract blocks, guarded against an older cached payload ────────── */
  const openInvoices = $derived(summary?.openInvoices ?? []);
  const outstanding = $derived(summary?.outstanding ?? []);
  const checks = $derived(summary?.checks ?? null);
  const activeProjects = $derived(summary?.activeProjects ?? []);

  /* ── overdue: what is late now, per currency, never across them ──────────── */
  const overdueRows = $derived(openInvoices.filter((inv) => inv.overdue));

  const overdueByCurrency = $derived.by(() => {
    const totals: Record<string, number> = {};
    for (const inv of overdueRows) {
      totals[inv.currency] = (totals[inv.currency] ?? 0) + (Number(inv.remaining) || 0);
    }
    return Object.entries(totals)
      .map(([currency, remaining]) => ({ currency, remaining }))
      .sort((a, b) => b.remaining - a.remaining);
  });

  const heroOverdue = $derived(overdueByCurrency[0] ?? null);
  const otherOverdue = $derived(overdueByCurrency.slice(1));

  const overdueLateDays = $derived.by(() => {
    const days = overdueRows.map((inv) => inv.lateDays).filter((n) => n > 0);
    const unique = [...new Set(days)].sort((a, b) => a - b).map(String);
    return new Intl.ListFormat('en', { type: 'conjunction' }).format(unique);
  });

  /** The one overdue invoice that was part paid, for the sentence under the figure. */
  const partPaid = $derived(overdueRows.find((inv) => (Number(inv.paid) || 0) > 0) ?? null);

  const nextDue = $derived.by(() => {
    const dates = openInvoices.map((inv) => inv.dueAt).sort();
    return dates[0] ?? null;
  });

  /* ── position: still owed, collected, checks, work ───────────────────────── */
  const owedByCurrency = $derived(
    outstanding
      .filter((row) => Number(row.remaining) > 0)
      .map((row) => ({ currency: row.currency, remaining: Number(row.remaining) }))
      .sort((a, b) => b.remaining - a.remaining)
  );
  const heroOwed = $derived(owedByCurrency[0] ?? null);
  const otherOwed = $derived(owedByCurrency.slice(1));

  const checksObserved = $derived(
    checks && Number(checks.monitors) > 0
      ? percent(Number(checks.observedHours), Number(checks.windowHours))
      : null
  );

  const clientsWithWork = $derived(new Set(activeProjects.map((p) => p.clientName)).size);

  /* ── open invoices: one ledger per currency, its own stated scale ────────── */
  const ledgers = $derived.by(() => {
    const order = [
      ...outstanding.map((row) => row.currency),
      ...openInvoices.map((inv) => inv.currency)
    ].filter((currency, index, all) => all.indexOf(currency) === index);

    return order
      .map((currency) => {
        const rows = openInvoices
          .filter((inv) => inv.currency === currency)
          .sort((a, b) => (Number(b.remaining) || 0) - (Number(a.remaining) || 0))
          .map((inv) => ({ inv, when: dayMonth(inv.issuedAt) }));
        const max = Math.max(1, ...rows.map((row) => Number(row.inv.remaining) || 0));
        return { currency, rows, max };
      })
      .filter((group) => group.rows.length > 0);
  });

  const openCount = $derived(openInvoices.length);
  const draftCount = $derived(openInvoices.filter((inv) => inv.status === 'draft').length);

  function barWidth(inv: InvoiceRow, max: number): string {
    const share = ((Number(inv.remaining) || 0) / max) * 100;
    return `${Math.max(0, Math.min(100, share)).toFixed(1)}%`;
  }

  function rowMeta(inv: InvoiceRow): string {
    const parts = [inv.number, t(`invstatus.${inv.status}`)];
    if (inv.overdue && inv.lateDays > 0) parts.push(t('overview.daysLate', { days: inv.lateDays }));
    else if (inv.status === 'draft' && inv.lateDays > 0)
      parts.push(t('overview.neverSent', { days: inv.lateDays }));
    else parts.push(t('overview.dueOn', { date: dateTime(inv.dueAt) }));
    return parts.join(' · ');
  }

  function paidNote(inv: InvoiceRow): string {
    const paid = Number(inv.paid) || 0;
    if ((Number(inv.remaining) || 0) === 0) return t('overview.paidInFull');
    if (paid <= 0) return t('overview.nothingPaid');
    return t('overview.paidNote', { amount: amount(paid, inv.currency) });
  }

  /* ── the check register, short: open incidents first, then slowest ───────── */
  const openIncidents = $derived(
    (incidents ?? [])
      .filter((inc) => inc.resolvedAt === null)
      .sort((a, b) => a.startedAt.localeCompare(b.startedAt))
  );

  /** The one incident the filled row points at: the oldest still open. */
  const leadIncident = $derived(openIncidents[0] ?? null);

  function incidentFor(monitorId: number): Incident | null {
    return (
      (incidents ?? []).find((inc) => inc.monitorId === monitorId && inc.resolvedAt === null) ??
      null
    );
  }

  // Same order as the full register on /server: the incident the page names first, then
  // the slowest reading, then the targets with no reading. The panel shows a bounded
  // slice and states how many of how many it shows; the register link carries the rest.
  const CHECK_ROWS = 8;

  function checkRank(m: MonitorStatus): number {
    if (m.id === leadIncident?.monitorId) return 0;
    return m.latencyMs !== null ? 1 : 2;
  }

  const checkRows = $derived.by(() => {
    const sorted = [...(monitors ?? [])].sort((a, b) => {
      const byRank = checkRank(a) - checkRank(b);
      if (byRank !== 0) return byRank;
      return (b.latencyMs ?? 0) - (a.latencyMs ?? 0);
    });
    // A dashboard lists what needs attention, and the sort already puts an
    // incident first. The full register is one link away, and the panel head
    // states how many of how many are shown, so the cut is never silent.
    return sorted.slice(0, CHECK_ROWS);
  });

  const slowestId = $derived(
    (monitors ?? [])
      .filter((m) => m.latencyMs !== null)
      .reduce<MonitorStatus | null>(
        (best, m) => (best === null || (m.latencyMs ?? 0) > (best.latencyMs ?? 0) ? m : best),
        null
      )?.id ?? null
  );

  // The slot carries the reading, not a verdict. A host that answers 404 still has an
  // answer time, and the meta line beside it says what the answer was.
  function stateWord(m: MonitorStatus): string {
    return m.latencyMs !== null ? `${m.latencyMs} ms` : t('server.noReadingWord');
  }

  function checkMeta(m: MonitorStatus): string {
    const incident = incidentFor(m.id);
    if (incident) {
      const cause = incident.cause || t('server.noIncidentCause');
      return `${cause} · ${t('overview.openSince', { time: dateTime(incident.startedAt) })}`;
    }
    if (m.statusCode !== null) {
      const slowest = m.id === slowestId ? ` · ${t('server.slowest')}` : '';
      return `HTTP ${m.statusCode}${slowest}`;
    }
    return t('overview.checkedAt', { time: dateTime(m.checkedAt) });
  }

  // A target with no latency is unmeasured, whatever the `up` flag says: the checker
  // never got an answer, so the flag records a refusal, not a health verdict.
  const unmeasured = $derived((monitors ?? []).filter((m) => m.latencyMs === null).length);
  const refusedByGuard = $derived(
    openIncidents.filter((inc) => (inc.cause ?? '').toLowerCase().includes('target not allowed'))
      .length
  );

  /* ── work in flight: the summary's set, priced by the projects endpoint ──── */
  const projectById = $derived(
    Object.fromEntries((projects ?? []).map((p) => [p.id, p])) as Record<number, Project>
  );
  const workRows = $derived(activeProjects);

  function workMeta(id: number, clientName: string): string {
    const project = projectById[id];
    if (!project) return clientName;
    const parts = [clientName];
    if (project.hours !== null && Number(project.hours) > 0)
      parts.push(`${Number(project.hours)} h`);
    if (project.startedAt) parts.push(t('overview.since', { date: dateTime(project.startedAt) }));
    return parts.join(' · ');
  }

  function workAmount(id: number): string {
    const project = projectById[id];
    if (!project || project.price === null) return t('overview.noPrice');
    return money(Number(project.price), project.currency);
  }

  const lastRun = $derived(
    dateTime(checks?.lastRunAt ?? monitors?.find((m) => m.checkedAt)?.checkedAt ?? null)
  );

  const todayLabel = longDate();
  const pageMeta = $derived(
    t('overview.pageMeta', {
      open: summary ? openCount : '—',
      work: summary ? activeProjects.length : '—',
      checks: checks ? checks.monitors : '—'
    })
  );
</script>

<svelte:head>
  <title>{t('overview.title')} · fond</title>
</svelte:head>

<h1 class="sr">{t('overview.hidden', { date: todayLabel })}</h1>

<div class="page">
  <span><b>{t('overview.title')}</b></span>
  <span>{loading ? t('app.loading') : pageMeta}</span>
</div>

{#if loading}
  <div aria-busy="true">
    <div class="band">
      <section class="panel c7">
        <div class="ph"><span class="lab">{t('overview.overdueNow')}</span></div>
        <div class="skeleton tall" aria-hidden="true"></div>
        <div class="skeleton short" aria-hidden="true"></div>
      </section>
      <section class="panel c5">
        <div class="ph"><span class="lab">{t('overview.position')}</span></div>
        <div class="skeleton" aria-hidden="true"></div>
        <div class="skeleton" aria-hidden="true"></div>
        <div class="skeleton short" aria-hidden="true"></div>
      </section>
    </div>
    <p class="state-line">{t('app.loading')}</p>
  </div>
{:else if !summary}
  <div class="band">
    <section class="panel c12" aria-labelledby="ov-error">
      <div class="ph"><span class="lab" id="ov-error">{t('overview.title')}</span></div>
      <p class="state-line">
        <b>{t('overview.loadFailed')}</b>
        {summaryError}
        <button type="button" onclick={load}>{t('overview.retry')}</button>
      </p>
    </section>
  </div>
  {#if monitors}
    <div class="band">
      <section class="panel c12" aria-labelledby="ov-checks-only">
        <div class="ph">
          <span class="lab" id="ov-checks-only">{t('overview.checksLabel')}</span>
          <span class="meta">{lastRun}</span>
        </div>
        <ol>
          {#each checkRows as m (m.id)}
            <li
              class="regrow"
              class:is-open={m.id === leadIncident?.monitorId}
              class:has-incident={!!incidentFor(m.id) && m.id !== leadIncident?.monitorId}
            >
              <span class="nm">{m.name} <span>{checkMeta(m)}</span></span>
              <span class="state">{stateWord(m)}</span>
            </li>
          {/each}
        </ol>
      </section>
    </div>
  {/if}
{:else}
  <!-- THE STATEMENT + POSITION -->
  <div class="band">
    <section class="panel c7" aria-labelledby="ov-overdue">
      <div class="ph"><span class="lab" id="ov-overdue">{t('overview.overdueNow')}</span></div>
      {#if heroOverdue}
        <p class="big num">
          <span class="cur">{heroOverdue.currency}</span>{amount(
            heroOverdue.remaining,
            heroOverdue.currency
          )}{#if otherOverdue.length > 0}<span class="plus">
              {t('overview.plus')}
              {otherOverdue.map((row) => money(row.remaining, row.currency)).join(' + ')}
            </span>{/if}
        </p>
        <p class="sub">
          {#if overdueRows.length === 1}
            <b>{t('overview.oneInvoice')}</b>
          {:else}
            <b>{t('overview.manyInvoices', { count: overdueRows.length })}</b>
          {/if}
          · {overdueLateDays}
          {t('overview.daysLateShort')}
          {#if partPaid}
            · {t('overview.partPaid', {
              paid: money(partPaid.paid, partPaid.currency),
              total: money(partPaid.totalWithTax, partPaid.currency)
            })}
          {/if}
        </p>
      {:else if openInvoices.length === 0}
        <p class="sub">{t('overview.nothingOverdue')} {t('overview.noOpenInvoices')}</p>
      {:else}
        <p class="sub">
          {t('overview.nothingOverdue')}
          {#if nextDue}{t('overview.nextDue', { date: dateTime(nextDue) })}{/if}
        </p>
      {/if}
    </section>

    <section class="panel c5" aria-labelledby="ov-position">
      <div class="ph"><span class="lab" id="ov-position">{t('overview.position')}</span></div>
      <dl class="facts">
        <div>
          <dt>{t('overview.stillOwed')}</dt>
          <dd>
            {#if heroOwed}
              {amount(heroOwed.remaining, heroOwed.currency)}
              {#if otherOwed.length > 0}<small>
                  + {otherOwed.map((row) => money(row.remaining, row.currency)).join(' + ')}
                </small>{/if}
            {:else}
              {t('overview.nothingOwed')}
            {/if}
          </dd>
        </div>
        <div>
          <dt>{t('overview.collected')}</dt>
          <dd>
            {amount(Number(summary.incomeIdr) || 0, 'IDR')}
            <small>{t('overview.paymentsToDate')}</small>
          </dd>
        </div>
        <div>
          <dt>{t('overview.checksLabel')}</dt>
          <dd>
            {#if checks && Number(checks.monitors) > 0}
              {checks.up}
              {t('overview.of')}
              {checks.monitors}
              <small>{checksObserved}% {t('overview.observed')}</small>
            {:else}
              —
              <small>{t('overview.noChecks')}</small>
            {/if}
          </dd>
        </div>
        <div>
          <dt>{t('overview.work')}</dt>
          <dd>
            {activeProjects.length}
            {t('overview.running')}
            <small>{clientsWithWork} {t('overview.clients')}</small>
          </dd>
        </div>
      </dl>
    </section>
  </div>

  <!-- OPEN INVOICES + CHECKS -->
  <div class="band">
    <section class="panel c8" aria-labelledby="ov-invoices">
      <div class="ph">
        <span class="lab" id="ov-invoices">{t('overview.openInvoices')}</span>
        <span class="meta">{t('overview.openMeta', { open: openCount, draft: draftCount })}</span>
      </div>

      {#if openInvoices.length === 0}
        <p class="state-line">
          {t('overview.noOpenInvoices')}
          <a class="link" href={resolve('/invoice')}>{t('overview.goToBilling')}</a>
        </p>
      {:else}
        {#each ledgers as group (group.currency)}
          <div class="ledger-group">
            <ol class="ledger">
              {#each group.rows as row (row.inv.id)}
                <li class:settled={(Number(row.inv.remaining) || 0) === 0}>
                  <a href={resolve('/invoice')}>
                    <span class="when">{row.when.day}<em>{row.when.month}</em></span>
                    <span class="who">{row.inv.clientName}</span>
                    <span class="meta">{rowMeta(row.inv)}</span>
                    <span class="amt">
                      {amount(row.inv.remaining, row.inv.currency)}<small>
                        {paidNote(row.inv)}
                      </small>
                    </span>
                    <span class="measure" aria-hidden="true">
                      {#if (Number(row.inv.remaining) || 0) > 0}
                        <span class="fill" style="width:{barWidth(row.inv, group.max)}"></span>
                      {/if}
                    </span>
                  </a>
                </li>
              {/each}
            </ol>
            <p class="scale">
              {t('overview.ledgerScale', {
                currency: t(`currency.${group.currency}`),
                max: amount(group.max, group.currency)
              })}
            </p>
          </div>
        {/each}
      {/if}
    </section>

    <section class="panel c4" aria-labelledby="ov-checks">
      <div class="ph">
        <span class="lab" id="ov-checks">{t('overview.checksLabel')}</span>
        {#if monitors && monitors.length > checkRows.length}
          <span class="meta">
            {t('overview.checksShown', { shown: checkRows.length, total: monitors.length })}
          </span>
        {:else if checks || monitors}
          <span class="meta">{lastRun}</span>
        {/if}
      </div>

      {#if monitorsFailed}
        <p class="state-line">{t('overview.checksUnavailable')}</p>
      {:else if !monitors || monitors.length === 0}
        <p class="state-line">{t('overview.noChecks')}</p>
      {:else}
        {#if incidentsFailed}
          <p class="state-line">{t('overview.incidentsUnavailable')}</p>
        {/if}
        <ol>
          {#each checkRows as m (m.id)}
            <li
              class="regrow"
              class:is-open={m.id === leadIncident?.monitorId}
              class:has-incident={!!incidentFor(m.id) && m.id !== leadIncident?.monitorId}
            >
              <span class="nm">{m.name} <span>{checkMeta(m)}</span></span>
              <span class="state">{stateWord(m)}</span>
            </li>
          {/each}
        </ol>
        <p class="sub checks-note">
          {#if refusedByGuard > 0}
            {t('overview.checksRefused', { unmeasured, refused: refusedByGuard })}
          {:else if unmeasured > 0}
            {t('overview.checksUnmeasured', { count: unmeasured })}
          {:else}
            {t('overview.checksAllRead')}
          {/if}
          <a class="link" href={resolve('/server')}>{t('overview.wholeRegister')}</a>
        </p>
      {/if}
    </section>
  </div>

  <!-- WORK IN FLIGHT + COVERAGE -->
  <div class="band">
    <section class="panel c7" aria-labelledby="ov-work">
      <div class="ph">
        <span class="lab" id="ov-work">{t('overview.workInFlight')}</span>
        <span class="meta">
          {activeProjects.length}
          {t('overview.running')} · {clientsWithWork}
          {t('overview.clients')}
        </span>
      </div>
      {#if activeProjects.length === 0}
        <p class="state-line">{t('overview.noActiveProjects')}</p>
      {:else}
        {#if projectsFailed}
          <p class="state-line">{t('overview.workUnavailable')}</p>
        {/if}
        <ol>
          {#each workRows as p (p.id)}
            <li class="regrow money">
              <span class="nm">{p.name} <span>{workMeta(p.id, p.clientName)}</span></span>
              <span class="state num">{workAmount(p.id)}</span>
            </li>
          {/each}
        </ol>
      {/if}
    </section>

    <section class="panel c5 cover" aria-labelledby="ov-coverage">
      <div class="ph"><span class="lab" id="ov-coverage">{t('overview.coverage')}</span></div>
      {#if !checks || Number(checks.windowHours) <= 0}
        <p class="state-line">{t('overview.coverageUnavailable')}</p>
      {:else}
        <p class="lede">
          {checksObserved}% {t('overview.ofHours', { hours: hours(Number(checks.windowHours)) })}
        </p>
        <p>
          {t('overview.coverageBody', {
            window: hours(Number(checks.windowHours)),
            observed: hours(Number(checks.observedHours)),
            monitors: checks.monitors,
            up: checks.up
          })}
        </p>
        <p>{t('overview.coverageDecision')}</p>
      {/if}
    </section>
  </div>

  <div class="foot">
    <span>{t('overview.footAmounts')}</span>
    <span>{t('overview.footScales')}</span>
    <span>
      {lastRun === '—' ? t('overview.footNoRun') : t('overview.footChecks', { date: lastRun })}
    </span>
  </div>
{/if}

<style>
  /* The one addition the port needs: the note under the short register keeps its
     distance from the last row without inventing a new spacing step. */
  .checks-note {
    margin-top: var(--fr-s3);
  }
</style>
