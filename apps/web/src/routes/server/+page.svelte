<script lang="ts">
  import { onMount } from 'svelte';
  import { monitorApi } from '$lib/monitors';
  import type { MonitorStatus, Incident } from '$lib/monitors';
  import { summaryApi } from '$lib/summary';
  import { t } from '$lib/i18n.svelte';
  import type { Summary } from '$lib/types';
  import { dateTime, hours, percent } from '$lib/format';

  const cachedMonitors = monitorApi.getCached();
  const cachedIncidents = monitorApi.getCachedIncidents();
  const cachedSummary = summaryApi.getCached();

  let monitors = $state<MonitorStatus[] | null>(cachedMonitors ?? null);
  let incidents = $state<Incident[] | null>(cachedIncidents ?? null);
  let summary = $state<Summary | null>(cachedSummary ?? null);
  let loading = $state(!cachedMonitors && !cachedSummary);
  let monitorsFailed = $state(false);
  let incidentsFailed = $state(false);
  let summaryFailed = $state(false);

  /**
   * Each call owns its failure: the register is the page, but losing the incident
   * list or the coverage counts must not blank it, and a failed call must never be
   * printed as an empty result.
   */
  async function load() {
    const [mons, incs, sum] = await Promise.allSettled([
      monitorApi.list(),
      monitorApi.incidents(),
      summaryApi.get()
    ]);

    monitorsFailed = mons.status === 'rejected';
    if (mons.status === 'fulfilled') monitors = mons.value;

    incidentsFailed = incs.status === 'rejected';
    if (incs.status === 'fulfilled') incidents = incs.value;

    summaryFailed = sum.status === 'rejected';
    if (sum.status === 'fulfilled') summary = sum.value;

    loading = false;
  }

  onMount(load);

  /* ── the register, ordered: open incidents first, then slowest ───────────── */
  const rows = $derived(monitors ?? []);
  const checks = $derived(summary?.checks ?? null);

  const openIncidents = $derived(
    (incidents ?? [])
      .filter((inc) => inc.resolvedAt === null)
      .sort((a, b) => a.startedAt.localeCompare(b.startedAt))
  );

  function incidentFor(monitorId: number): Incident | null {
    return (
      (incidents ?? []).find((inc) => inc.monitorId === monitorId && inc.resolvedAt === null) ??
      null
    );
  }

  // The row the panel above writes about comes first. Then every reading, slowest first,
  // so the axis can be read top to bottom. A target with no reading sits at the end,
  // where an empty track is visibly the absence of a measurement, not a fast answer.
  const rank = (m: MonitorStatus): number => {
    if (m.id === incident?.monitorId) return 0;
    return m.latencyMs !== null ? 1 : 2;
  };

  const ordered = $derived.by(() =>
    [...rows].sort((a, b) => {
      const byRank = rank(a) - rank(b);
      if (byRank !== 0) return byRank;
      return (b.latencyMs ?? 0) - (a.latencyMs ?? 0);
    })
  );

  const measured = $derived(ordered.filter((m) => m.latencyMs !== null && m.up === true));
  const unmeasured = $derived(ordered.filter((m) => m.latencyMs === null || m.up === null));
  const answering = $derived(ordered.filter((m) => m.up === true).length);

  const slowestId = $derived(
    measured.reduce<MonitorStatus | null>(
      (best, m) => (best === null || (m.latencyMs ?? 0) > (best.latencyMs ?? 0) ? m : best),
      null
    )?.id ?? null
  );
  const fastestId = $derived(
    measured.reduce<MonitorStatus | null>(
      (best, m) => (best === null || (m.latencyMs ?? 0) < (best.latencyMs ?? 0) ? m : best),
      null
    )?.id ?? null
  );

  // One fixed scale for the whole register, stated in the panel head. It never
  // starts below the design's 260 ms so the bars stay comparable between runs.
  const axisMax = $derived.by(() => {
    const max = measured.reduce((best, m) => Math.max(best, m.latencyMs ?? 0), 0);
    return Math.max(260, Math.ceil(max / 50) * 50);
  });

  const axisTicks = $derived([0, 0.25, 0.5, 0.75, 1].map((share) => Math.round(axisMax * share)));

  function barWidth(m: MonitorStatus): string {
    const share = ((m.latencyMs ?? 0) / axisMax) * 100;
    return `${Math.max(0, Math.min(100, share)).toFixed(1)}%`;
  }

  function stateWord(m: MonitorStatus): string {
    if (m.up === null || m.latencyMs === null) return t('server.unmeasured');
    return `${m.latencyMs} ms`;
  }

  function rowMeta(m: MonitorStatus): string {
    const incident = incidentFor(m.id);
    if (incident) {
      return t('overview.openSince', { time: dateTime(incident.startedAt) });
    }
    if (m.up === false) {
      return m.statusCode !== null
        ? `HTTP ${m.statusCode} · ${t('server.failingSince', { time: dateTime(m.checkedAt) })}`
        : t('server.noAnswer');
    }
    if (m.statusCode !== null) {
      const notes: string[] = [`HTTP ${m.statusCode}`];
      if (m.id === slowestId) notes.push(t('server.slowest'));
      if (m.id === fastestId && m.id !== slowestId) notes.push(t('server.fastest'));
      return notes.join(' · ');
    }
    return t('overview.checkedAt', { time: dateTime(m.checkedAt) });
  }

  /* ── the incident, written out once as a paragraph ───────────────────────── */
  const incident = $derived(openIncidents[0] ?? null);

  const incidentDays = $derived(
    incident
      ? Math.max(0, Math.floor((Date.now() - new Date(incident.startedAt).getTime()) / 86_400_000))
      : 0
  );

  const incidentMonitor = $derived(
    incident ? (rows.find((m) => m.id === incident.monitorId) ?? null) : null
  );

  const lastRun = $derived(
    dateTime(checks?.lastRunAt ?? rows.find((m) => m.checkedAt)?.checkedAt ?? null)
  );

  const observedPercent = $derived(
    checks && Number(checks.windowHours) > 0
      ? percent(Number(checks.observedHours), Number(checks.windowHours))
      : null
  );

  // The register owns the list, so the header follows it. A failed register read keeps
  // the count out of the header, because the summary count would describe a list the
  // page does not have.
  const hostsMeta = $derived(
    t('server.pageMeta', {
      total: monitors ? rows.length : monitorsFailed ? '—' : checks ? checks.monitors : '—',
      last: summaryFailed ? '—' : lastRun
    })
  );
</script>

<svelte:head>
  <title>{t('server.title')} · fond</title>
</svelte:head>

<h1 class="sr">{t('server.hidden', { total: checks ? checks.monitors : rows.length })}</h1>

<div class="page">
  <span><b>{t('server.title')}</b></span>
  <span>{loading ? t('app.loading') : hostsMeta}</span>
</div>

{#if loading}
  <div aria-busy="true">
    <div class="band">
      <section class="panel c5">
        <div class="ph"><span class="lab">{t('server.answering')}</span></div>
        <div class="skeleton tall" aria-hidden="true"></div>
      </section>
      <section class="panel c7">
        <div class="ph"><span class="lab">{t('server.openIncident')}</span></div>
        <div class="skeleton" aria-hidden="true"></div>
        <div class="skeleton short" aria-hidden="true"></div>
      </section>
    </div>
    <p class="state-line">{t('app.loading')}</p>
  </div>
{:else if monitorsFailed && !rows.length}
  <div class="band">
    <section class="panel c12" aria-labelledby="sv-error">
      <div class="ph"><span class="lab" id="sv-error">{t('server.title')}</span></div>
      <p class="state-line">
        <b>{t('server.registerFailed')}</b>
        <button type="button" onclick={load}>{t('common.reload')}</button>
      </p>
    </section>
  </div>
{:else if rows.length === 0}
  <div class="band">
    <section class="panel c12" aria-labelledby="sv-empty">
      <div class="ph"><span class="lab" id="sv-empty">{t('server.register')}</span></div>
      <p class="state-line">{t('server.emptyRegister')}</p>
    </section>
  </div>
{:else}
  <div class="band">
    <section class="panel c5" aria-labelledby="sv-answering">
      <div class="ph"><span class="lab" id="sv-answering">{t('server.answering')}</span></div>
      <p class="big num">{answering}<span class="plus">{t('overview.of')} {rows.length}</span></p>
      <p class="sub">
        {#if unmeasured.length > 0}
          <b>{t('server.unmeasuredCount', { count: unmeasured.length })}</b>
          {t('server.unmeasuredBody')}
        {:else}
          {t('server.allMeasured')}
        {/if}
      </p>
    </section>

    <section class="panel c7" aria-labelledby="sv-incident">
      <div class="ph">
        <span class="lab" id="sv-incident">{t('server.openIncident')}</span>
        {#if incident}
          <span class="meta">
            {incidentDays === 1
              ? t('server.unresolvedDay', { days: incidentDays })
              : t('server.unresolvedDays', { days: incidentDays })}
          </span>
        {/if}
      </div>

      {#if incidentsFailed}
        <p class="state-line">{t('server.incidentsUnavailable')}</p>
      {:else if !incident}
        <p class="state-line">{t('server.noOpenIncident')}</p>
      {:else}
        <div class="inc">
          <dl class="inc__meta">
            <div>
              <dt>{t('server.incidentTarget')}</dt>
              <dd>{incident.monitorName}</dd>
            </div>
            <div>
              <dt>{t('server.incidentCause')}</dt>
              <dd>{incident.cause || t('server.noIncidentCause')}</dd>
            </div>
            <div>
              <dt>{t('server.incidentOpenSince')}</dt>
              <dd>{dateTime(incident.startedAt)}</dd>
            </div>
          </dl>
          <p>
            {t('server.incidentBodyOne', {
              target: incident.monitorName,
              time: dateTime(incident.startedAt),
              cause: incident.cause || t('server.noIncidentCause')
            })}
            {#if openIncidents.length > 1}
              {t('server.incidentOthers', { count: openIncidents.length - 1 })}
            {/if}
          </p>
          <p>
            {#if incidentMonitor}
              {t('server.incidentBodyTwo', {
                time: lastRun,
                word: stateWord(incidentMonitor)
              })}
            {:else}
              {t('server.incidentBodyTwoMissing', { time: lastRun })}
            {/if}
          </p>
        </div>
      {/if}
    </section>
  </div>

  <div class="band">
    <section class="panel c8" aria-labelledby="sv-register">
      <div class="ph">
        <span class="lab" id="sv-register">{t('server.register')}</span>
        <span class="meta">{t('server.registerScale', { max: axisMax, last: lastRun })}</span>
      </div>

      <div class="axis" aria-hidden="true">
        <div class="axis__track">
          {#each axisTicks as tick, i (i)}
            <span style="left:{(i / (axisTicks.length - 1)) * 100}%">{tick}</span>
          {/each}
        </div>
        <span class="axis__unit">ms</span>
      </div>

      <ol>
        {#each ordered as m (m.id)}
          {@const open = incidentFor(m.id)}
          {@const noReading = m.latencyMs === null || m.up === null}
          <li
            class="lat"
            class:is-open={!!open && m.id === incident?.monitorId}
            class:has-incident={!!open && m.id !== incident?.monitorId}
          >
            <span class="nm">{m.name} <span>{rowMeta(m)}</span></span>
            <span class="state">{noReading ? t('server.unmeasured') : stateWord(m)}</span>
            <span class="track" class:empty={noReading}>
              {#if !noReading}
                <span class="bar" style="width:{barWidth(m)}"></span>
              {/if}
            </span>
          </li>
        {/each}
      </ol>
    </section>

    <section class="panel c4" aria-labelledby="sv-counted">
      <div class="ph"><span class="lab" id="sv-counted">{t('server.counted')}</span></div>
      <dl class="facts">
        <div>
          <dt>{t('server.monitorsLabel')}</dt>
          <dd>{checks && Number(checks.monitors) > 0 ? checks.monitors : rows.length}</dd>
        </div>
        <div>
          <dt>{t('server.answeringLabel')}</dt>
          <dd>{answering} <small>{t('overview.of')} {rows.length}</small></dd>
        </div>
        <div>
          <dt>{t('server.unmeasuredLabel')}</dt>
          <dd>{unmeasured.length}</dd>
        </div>
        <div>
          <dt>{t('server.incidentsLabel')}</dt>
          <dd>
            {#if incidentsFailed}
              —
              <small>{t('server.incidentsFailed')}</small>
            {:else if incidents}
              {incidents.length}
              <small>{openIncidents.length} {t('server.stillOpen')}</small>
            {:else}
              —
            {/if}
          </dd>
        </div>
      </dl>
      <p class="sub">
        {#if checks}
          {t('server.countedNote', {
            observed: hours(Number(checks.observedHours)),
            window: hours(Number(checks.windowHours))
          })}
        {:else}
          {t('server.countedNoteMissing')}
        {/if}
      </p>
    </section>
  </div>

  <div class="band">
    <section class="panel c7 cover" aria-labelledby="sv-coverage">
      <div class="ph"><span class="lab" id="sv-coverage">{t('server.coverage')}</span></div>
      {#if !checks || Number(checks.windowHours) <= 0}
        <p class="state-line">{t('overview.coverageUnavailable')}</p>
      {:else}
        <p class="lede">
          {observedPercent}% {t('overview.ofHours', { hours: hours(Number(checks.windowHours)) })}
        </p>
        <p>
          {t('server.coverageBody', {
            window: hours(Number(checks.windowHours)),
            observed: hours(Number(checks.observedHours)),
            monitors: checks.monitors,
            up: checks.up
          })}
        </p>
        <p><b>{t('server.coverageDecisionBold')}</b> {t('server.coverageDecisionBody')}</p>
      {/if}
    </section>

    <section class="panel c5" aria-labelledby="sv-rule">
      <div class="ph"><span class="lab" id="sv-rule">{t('server.plottingRule')}</span></div>
      <dl class="facts">
        <div>
          <dt>{t('server.ruleAnswerTime')}</dt>
          <dd>{t('server.ruleBarLength')}</dd>
        </div>
        <div>
          <dt>{t('server.ruleNoReading')}</dt>
          <dd>{t('server.ruleEmptyTrack')}</dd>
        </div>
        <div>
          <dt>{t('server.ruleStillOwed')}</dt>
          <dd>{t('server.ruleBarLength')}</dd>
        </div>
        <div>
          <dt>{t('server.ruleState')}</dt>
          <dd>{t('server.ruleAWord')}</dd>
        </div>
        <div>
          <dt>{t('server.ruleCurrency')}</dt>
          <dd>{t('server.ruleOneScaleEach')}</dd>
        </div>
      </dl>
      <p class="sub">{t('server.ruleBody')}</p>
    </section>
  </div>

  <div class="foot">
    <span>{t('server.footScale', { max: axisMax })}</span>
    <span>{t('server.footCoverage', { percent: observedPercent ?? '0.0' })}</span>
  </div>
{/if}
