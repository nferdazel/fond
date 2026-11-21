<script lang="ts">
  import { onMount } from 'svelte';
  import { serverApi } from '$lib/serverApi';
  import type { StreamState } from '$lib/serverApi';
  import { monitorApi } from '$lib/monitors';
  import type { MonitorStatus, Incident } from '$lib/monitors';
  import { t, i18n } from '$lib/i18n.svelte';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ServerScene from '$components/ServerScene.svelte';
  import Sparkline from '$components/Sparkline.svelte';

  const HISTORY = 40; // buffer data points for sparkline oscilloscope

  // The API exposes host metrics but not the host's own name, so the machine
  // line names the box this panel is deployed to.
  const HOST_LABEL = 'qouver1';
  // The stream emits every ~3s; silence past two intervals means it is gone.
  const STALE_AFTER_MS = 6000;

  const tzLabel = (() => {
    try {
      const parts = new Intl.DateTimeFormat(undefined, { timeZoneName: 'short' }).formatToParts(
        new Date()
      );
      return parts.find((p) => p.type === 'timeZoneName')?.value ?? '';
    } catch {
      return '';
    }
  })();

  const cachedStatus = serverApi.getCached();
  const cachedMonitors = monitorApi.getCached();
  const cachedIncidents = monitorApi.getCachedIncidents();

  let host = $state<HostMetrics | null>(cachedStatus?.host ?? null);
  let services = $state<ServiceHealth[]>(cachedStatus?.services ?? []);
  let monitors = $state<MonitorStatus[]>(cachedMonitors ?? []);
  let incidents = $state<Incident[]>(cachedIncidents ?? []);
  let loading = $state(!cachedStatus && !cachedMonitors);
  let error = $state('');
  let streamState = $state<StreamState>('reconnecting');
  const live = $derived(streamState === 'live');
  let lastRefresh = $state<string>('');
  let clientRtt = $state<number | null>(null);
  let copiedTokenId = $state<number | null>(null);
  let copyFailed = $state(false);
  let lastSampleAt = $state<number | null>(null);
  let nowTick = $state(Date.now());
  // The clock lives here, not in the shared topbar: on this page uptime,
  // incident times and the probe cadence are all read in this timezone.
  let localTime = $state('');
  let localTimeFull = $state('');

  const staleAge = $derived(
    lastSampleAt === null ? 0 : Math.max(0, Math.round((nowTick - lastSampleAt) / 1000))
  );
  const isStale = $derived(lastSampleAt !== null && nowTick - lastSampleAt > STALE_AFTER_MS);

  async function measureClientRtt() {
    const t0 = performance.now();
    try {
      const res = await fetch('/api/ping', { cache: 'no-store' });
      if (res.ok) {
        clientRtt = Math.round(performance.now() - t0);
      }
    } catch {
      // Offline fallback
    }
  }

  // Realtime metric history buffers
  let loads = $state<number[]>(cachedStatus?.host ? [cachedStatus.host.load1] : []);
  let memPct = $state<number[]>(
    cachedStatus?.host && cachedStatus.host.memTotalKb
      ? [
          ((cachedStatus.host.memTotalKb - cachedStatus.host.memAvailableKb) /
            cachedStatus.host.memTotalKb) *
            100
        ]
      : []
  );
  let diskPct = $state<number[]>(
    cachedStatus?.host && cachedStatus.host.diskTotalBytes
      ? [
          ((cachedStatus.host.diskTotalBytes - cachedStatus.host.diskFreeBytes) /
            cachedStatus.host.diskTotalBytes) *
            100
        ]
      : []
  );

  function push(buf: number[], v: number): number[] {
    const next = buf.concat(v);
    return next.length > HISTORY ? next.slice(next.length - HISTORY) : next;
  }

  function applyMetrics(h: HostMetrics) {
    host = h;
    lastSampleAt = Date.now();
    loads = push(loads, h.load1);
    memPct = push(
      memPct,
      h.memTotalKb ? ((h.memTotalKb - h.memAvailableKb) / h.memTotalKb) * 100 : 0
    );
    diskPct = push(
      diskPct,
      h.diskTotalBytes ? ((h.diskTotalBytes - h.diskFreeBytes) / h.diskTotalBytes) * 100 : 0
    );
    lastRefresh = new Date().toLocaleTimeString([], {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hour12: false
    });
  }

  async function load(quiet = false) {
    if (!quiet && !host && monitors.length === 0) {
      loading = true;
    }
    error = '';
    // Each call owns its own failure: one 500 must not blank the other two
    // sections, and it must not leave the page on Loading… either.
    const [st, mons, incs] = await Promise.allSettled([
      serverApi.status(),
      monitorApi.list(),
      monitorApi.incidents()
    ]);
    if (st.status === 'fulfilled') {
      services = st.value.services;
      applyMetrics(st.value.host);
    }
    if (mons.status === 'fulfilled') monitors = mons.value;
    if (incs.status === 'fulfilled') incidents = incs.value;
    error =
      st.status === 'rejected'
        ? t('server.statusFailed')
        : mons.status === 'rejected'
          ? t('server.monitorsFailed')
          : incs.status === 'rejected'
            ? t('server.incidentsFailed')
            : '';
    loading = false;
  }

  let closeStream: (() => void) | null = null;

  onMount(() => {
    load(cachedStatus !== undefined || cachedMonitors !== undefined);
    measureClientRtt();
    const tick = () => {
      const now = new Date();
      localTime = new Intl.DateTimeFormat('en-GB', {
        weekday: 'short',
        day: '2-digit',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false
      })
        .format(now)
        .replace(',', '');
      localTimeFull = new Intl.DateTimeFormat('en-GB', {
        weekday: 'long',
        day: 'numeric',
        month: 'long',
        year: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
        hour12: false
      }).format(now);
    };
    tick();

    // A background tab has no viewer: stop the clock, the probe and the
    // formatter instead of waking the CPU and hitting /api/ping all day.
    let timers: ReturnType<typeof setInterval>[] = [];
    const startTimers = () => {
      if (timers.length > 0) return;
      timers = [
        setInterval(tick, 30_000),
        setInterval(measureClientRtt, 12_000),
        // Keeps the stale age honest without any animation running.
        setInterval(() => (nowTick = Date.now()), 1000)
      ];
    };
    const stopTimers = () => {
      timers.forEach(clearInterval);
      timers = [];
    };
    const onVisibility = () => {
      if (document.hidden) stopTimers();
      else {
        tick();
        nowTick = Date.now();
        measureClientRtt();
        startTimers();
      }
    };
    if (!document.hidden) startTimers();
    document.addEventListener('visibilitychange', onVisibility);

    closeStream = serverApi.openStream(
      (m) => {
        services = m.services;
        applyMetrics(m.host);
      },
      (s) => (streamState = s)
    );
    return () => {
      document.removeEventListener('visibilitychange', onVisibility);
      stopTimers();
      closeStream?.();
      closeStream = null;
    };
  });

  function gb(bytes: number): string {
    return (bytes / 1024 / 1024 / 1024).toFixed(1) + ' GB';
  }
  function mb(kb: number): string {
    return Math.round(kb / 1024) + ' MB';
  }

  async function copyPushToken(id: number, token: string | null) {
    if (!token) return;
    try {
      await navigator.clipboard.writeText(token);
      copiedTokenId = id;
      setTimeout(() => {
        if (copiedTokenId === id) copiedTokenId = null;
      }, 2000);
    } catch {
      // No clipboard on a non-secure origin: the button must not claim COPIED.
      copyFailed = true;
      setTimeout(() => (copyFailed = false), 2000);
    }
  }

  function formatCheckedTime(iso: string | null): string {
    if (!iso) return '—';
    try {
      const d = new Date(iso);
      const now = Date.now();
      const diffSec = Math.max(0, Math.round((now - d.getTime()) / 1000));
      if (diffSec < 60) return `${diffSec}s ago`;
      if (diffSec < 3600) return `${Math.floor(diffSec / 60)}m ago`;
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    } catch {
      return '—';
    }
  }

  type MonitorCategory = 'api' | 'web';
  let activeFilter = $state<'all' | MonitorCategory>('all');

  function categorizeMonitor(m: MonitorStatus): MonitorCategory | 'infra' {
    const name = m.name.toLowerCase();
    if (name.endsWith(' api') || name.includes(' api')) return 'api';
    if (name.endsWith(' web') || name.includes(' web')) return 'web';
    return 'infra';
  }

  const apiMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'api'));
  const webMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) === 'web'));
  const appMonitors = $derived(monitors.filter((m) => categorizeMonitor(m) !== 'infra'));

  const sections = $derived(
    [
      { id: 'api' as const, title: t('server.secApi'), items: apiMonitors },
      { id: 'web' as const, title: t('server.secWeb'), items: webMonitors }
    ].filter((s) => (activeFilter === 'all' || s.id === activeFilter) && s.items.length > 0)
  );

  const dbMonitor = $derived(
    monitors.find(
      (m) => m.name.toLowerCase().includes('database') || m.name.toLowerCase().includes('postgres')
    ) ?? null
  );
  const backupMonitor = $derived(
    monitors.find((m) => m.name.toLowerCase().includes('backup')) ?? null
  );

  // A monitor that was never checked has up === null: unknown, not down.
  const checkedMonitors = $derived(appMonitors.filter((m) => m.up !== null));
  const upCount = $derived(checkedMonitors.filter((m) => m.up === true).length);
  const faultCount = $derived(checkedMonitors.length - upCount);

  function formatIncident(inc: { startedAt: string; resolvedAt: string | null }): string {
    const start = new Date(inc.startedAt);
    const dur = inc.resolvedAt
      ? Math.round((new Date(inc.resolvedAt).getTime() - start.getTime()) / 60000)
      : null;
    const when = start.toLocaleString(i18n.intlLocale(), {
      day: '2-digit',
      month: 'short',
      hour: '2-digit',
      minute: '2-digit'
    });
    return dur === null ? `${when} · ${t('server.ongoing')}` : `${when} · ${dur}m`;
  }

  // A metric that was never sampled must read as unknown, not as zero-and-healthy.
  // memTotalKb is the reliable "the host was actually sampled" signal.
  const hasHost = $derived(!!host && host.memTotalKb > 0);
  // Must stay reactive: a plain copy freezes the first (empty) value.
  const hasMem = $derived(hasHost);
  const hasDisk = $derived(!!host && host.diskTotalBytes > 0);
  const memUsedPct = $derived(
    host && host.memTotalKb ? (host.memTotalKb - host.memAvailableKb) / host.memTotalKb : 0
  );
  const diskUsedPct = $derived(
    host && host.diskTotalBytes
      ? (host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes
      : 0
  );
  const loadPct = $derived(host ? Math.min(100, Math.round((host.load1 / 2) * 100)) : 0);

  // The load average is quoted against the box's two cores, which is what
  // "of 2.00" means; the thresholds below are unchanged.
  const LOAD_MAX = 2;

  type MeterState = 'nominal' | 'elevated' | 'critical' | 'none';

  // One vocabulary for all three instruments. Three cards used to call the same
  // condition NOMINAL, HEALTHY and NORMAL on one screen.
  const STATE_LABELS: Record<MeterState, string> = {
    nominal: t('server.stateNominal'),
    elevated: t('server.stateElevated'),
    critical: t('server.stateCritical'),
    none: t('server.stateNone')
  };

  function meterState(known: boolean, value: number, elevatedAt: number, criticalAt: number) {
    if (!known) return 'none' as MeterState;
    if (value >= criticalAt) return 'critical' as MeterState;
    if (value >= elevatedAt) return 'elevated' as MeterState;
    return 'nominal' as MeterState;
  }

  const meters = $derived([
    {
      key: 'load',
      label: t('server.load'),
      value: hasHost ? host!.load1.toFixed(2) : 'n/a',
      qualifier: hasHost ? `of ${LOAD_MAX.toFixed(2)}` : '',
      title: hasHost
        ? `${t('server.load')} 1 min ${host!.load1.toFixed(2)} · 5 min ${host!.load5.toFixed(
            2
          )} · 15 min ${host!.load15.toFixed(2)}`
        : '',
      pct: loadPct,
      state: meterState(hasHost, host?.load1 ?? 0, 1.2, 1.8),
      history: loads,
      historyMax: LOAD_MAX,
      detailTitle: t('server.detailsLoad'),
      detail: [
        { label: t('server.min1'), value: hasHost ? host!.load1.toFixed(2) : 'n/a' },
        { label: t('server.min5'), value: hasHost ? host!.load5.toFixed(2) : 'n/a' },
        { label: t('server.min15'), value: hasHost ? host!.load15.toFixed(2) : 'n/a' }
      ]
    },
    {
      key: 'memory',
      label: t('server.memory'),
      value: hasMem ? `${(memUsedPct * 100).toFixed(0)}%` : 'n/a',
      qualifier: hasMem ? `of ${mb(host!.memTotalKb)}` : '',
      title: hasMem
        ? `${t('server.memory')} ${t('server.used').toLowerCase()} ${mb(
            host!.memTotalKb - host!.memAvailableKb
          )} · ${t('server.free').toLowerCase()} ${mb(host!.memAvailableKb)}`
        : '',
      pct: Math.round(memUsedPct * 100),
      state: meterState(hasMem, memUsedPct, 0.8, 0.9),
      history: memPct,
      historyMax: 100,
      detailTitle: t('server.detailsMemory'),
      detail: [
        { label: t('server.free'), value: hasMem ? mb(host!.memAvailableKb) : 'n/a' },
        {
          label: t('server.used'),
          value: hasMem ? mb(host!.memTotalKb - host!.memAvailableKb) : 'n/a'
        },
        { label: t('server.total'), value: hasMem ? mb(host!.memTotalKb) : 'n/a' }
      ]
    },
    {
      key: 'disk',
      label: t('server.disk'),
      value: hasDisk ? `${(diskUsedPct * 100).toFixed(0)}%` : 'n/a',
      qualifier: hasDisk ? `of ${gb(host!.diskTotalBytes)}` : '',
      title: hasDisk
        ? `${t('server.disk')} ${t('server.used').toLowerCase()} ${gb(
            host!.diskTotalBytes - host!.diskFreeBytes
          )} · ${t('server.free').toLowerCase()} ${gb(host!.diskFreeBytes)}`
        : '',
      pct: Math.round(diskUsedPct * 100),
      state: meterState(hasDisk, diskUsedPct, 0.75, 0.85),
      history: diskPct,
      historyMax: 100,
      detailTitle: t('server.detailsDisk'),
      detail: [
        { label: t('server.free'), value: hasDisk ? gb(host!.diskFreeBytes) : 'n/a' },
        {
          label: t('server.used'),
          value: hasDisk ? gb(host!.diskTotalBytes - host!.diskFreeBytes) : 'n/a'
        },
        { label: t('server.total'), value: hasDisk ? gb(host!.diskTotalBytes) : 'n/a' }
      ]
    }
  ]);
</script>

<svelte:head>
  <title>{t('server.title')} · fond</title>
</svelte:head>

<PageHeader title={t('server.title')}>
  <button onclick={() => load()} disabled={loading}>{t('common.reload')}</button>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <!-- Same loading shape as /work and /invoice: a rule that draws once, plus the
       busy flag. Bare "Loading…" reads as a frozen page. -->
  <div class="loading-state" aria-busy="true">
    <div class="pulse-bar" aria-hidden="true"></div>
    <p class="muted">{t('app.loading')}</p>
  </div>
{:else if host}
  <div class="page">
    <!-- The machine line: one sentence, read left to right. NOT a live region:
         staleAge ticks once a second and a polite announcement of "STALE 5s",
         "STALE 6s" ... drowns every other message on the page. Only the fact
         that changed is announced, from the hidden line below. -->
    <div class="machine-line" class:stale={isStale}>
      <span class="visually-hidden" role="status" aria-live="polite">
        {#if checkedMonitors.length === 0}
          {t('server.awaitingFirstCheck')}
        {:else}
          {t('server.servicesUp', { up: upCount, total: appMonitors.length })}
        {/if}
        {#if isStale}
          · {t('server.streamLost')}{/if}
        {#if streamState === 'reconnecting'}
          · {t('server.reconnecting')}{/if}
      </span>
      <span class="machine-host">{HOST_LABEL}</span>
      <span class="machine-sep" aria-hidden="true">·</span>
      {#if checkedMonitors.length === 0}
        <span class="machine-group muted">{t('server.awaitingFirstCheck')}</span>
      {:else}
        <span class="machine-group" class:fault={faultCount > 0}
          >{upCount}/{appMonitors.length} up</span
        >
      {/if}
      <span class="machine-divider" aria-hidden="true">|</span>
      <span class="machine-group">load {hasHost ? host.load1.toFixed(2) : 'n/a'}</span>
      <span class="machine-divider" aria-hidden="true">|</span>
      <span class="machine-group">mem {hasMem ? `${Math.round(memUsedPct * 100)}%` : 'n/a'}</span>
      <span class="machine-divider" aria-hidden="true">|</span>
      {#if isStale}
        <span class="machine-stale">STALE {staleAge}s</span>
      {:else}
        <span class="machine-group clock">{lastRefresh || '—'}{tzLabel ? ` ${tzLabel}` : ''}</span>
      {/if}
      {#if streamState === 'reconnecting'}
        <span class="machine-divider" aria-hidden="true">|</span>
        <span class="machine-group reconnecting">{t('server.reconnecting')}</span>
      {/if}
      <span
        class="machine-clock"
        title={localTimeFull}
        aria-label="{t('server.localTime')}: {localTimeFull}">{localTime}</span
      >
    </div>

    <!-- Main grid: topology and host meters on the left, monitor rack on the right -->
    <div class="grid">
      <section class="left">
        <ServerScene
          {services}
          {host}
          {dbMonitor}
          {backupMonitor}
          gateway={{ up: live, millis: clientRtt }}
        />

        <!-- Host meters: one instrument strip, three columns, one baseline -->
        <div class="metrics">
          {#each meters as meter (meter.key)}
            <div class="meter">
              <span class="meter-label">{meter.label}</span>
              <p class="meter-value" title={meter.title || undefined}>
                <span class="meter-figure tabular">{meter.value}</span>
                {#if meter.qualifier}
                  <span class="meter-qualifier">{meter.qualifier}</span>
                {/if}
              </p>
              <span class="meter-status is-{meter.state}">
                <span class="meter-status-dot" aria-hidden="true"></span>{STATE_LABELS[meter.state]}
              </span>

              <!-- One gauge per column: the status word carries severity, the
                   bar only carries how much. -->
              <div class="meter-led-bar" aria-hidden="true">
                {#each Array(10) as _, i}
                  <span class="led-seg" class:active={meter.pct >= (i + 1) * 10}></span>
                {/each}
              </div>

              <!-- Context, not a second chart: the trace sits behind the figure. -->
              <div class="meter-scope" aria-hidden="true">
                <Sparkline
                  values={meter.history}
                  max={meter.historyMax}
                  color="var(--text)"
                  height={24}
                />
              </div>

              <details class="meter-details">
                <summary>{meter.detailTitle}</summary>
                <dl class="meter-detail-cells">
                  {#each meter.detail as cell (cell.label)}
                    <div>
                      <dt>{cell.label}</dt>
                      <dd class="tabular">{cell.value}</dd>
                    </div>
                  {/each}
                </dl>
              </details>
            </div>
          {/each}
        </div>
      </section>

      <!-- Right Column: High-Density Monitor Rack -->
      <section class="right">
        <div class="right-header band-head">
          <h2>{t('server.monitorsTitle')}</h2>
          <span class="band-figure">
            {upCount} / {appMonitors.length}
            {t('server.up')}
          </span>
        </div>

        <!-- Category filter: toggles, not tabs. A tablist would need arrow
             keys, roving tabindex and a tabpanel; these three only filter. -->
        <div class="filter-tabs" role="group" aria-label={t('server.filterLabel')}>
          <button
            type="button"
            aria-pressed={activeFilter === 'all'}
            class:active={activeFilter === 'all'}
            onclick={() => (activeFilter = 'all')}
          >
            <span>{t('server.filterAll')}</span>
            <span class="count">{appMonitors.length}</span>
          </button>
          <button
            type="button"
            aria-pressed={activeFilter === 'api'}
            class:active={activeFilter === 'api'}
            onclick={() => (activeFilter = 'api')}
          >
            <span>{t('server.filterApi')}</span>
            <span class="count">{apiMonitors.length}</span>
          </button>
          <button
            type="button"
            aria-pressed={activeFilter === 'web'}
            class:active={activeFilter === 'web'}
            onclick={() => (activeFilter = 'web')}
          >
            <span>{t('server.filterWeb')}</span>
            <span class="count">{webMonitors.length}</span>
          </button>
        </div>

        <!-- High-Density Streamlined Service Monitor Cards -->
        {#if appMonitors.length === 0}
          <p class="rack-empty muted">{t('server.emptyServices')}</p>
        {/if}
        <div class="monitor-sections">
          {#each sections as sec (sec.id)}
            <div class="section-group">
              <div class="sec-head">
                <span class="sec-title">{sec.title}</span>
                <span class="sec-count">
                  {sec.items.filter((m) => m.up === true).length}/{sec.items.length} up
                </span>
              </div>
              <ul class="services">
                {#each sec.items as m (m.id)}
                  <li class:down={m.up === false} class:unknown={m.up === null}>
                    <!-- Precision Industrial LED Indicator -->
                    <div class="svc-status-wrapper">
                      <span
                        class="led-beacon"
                        class:ok={m.up === true}
                        class:down={m.up === false}
                        class:unk={m.up === null}
                        title={m.up === true
                          ? t('server.up')
                          : m.up === false
                            ? t('server.down')
                            : t('server.pending')}
                        aria-hidden="true"
                      >
                        <span class="led-core"></span>
                        <span class="led-halo"></span>
                      </span>
                    </div>

                    <!-- Service Identification & Category Tag -->
                    <div class="svc-info">
                      <div class="svc-title-row">
                        <span class="svc-name" title={m.name}>{m.name}</span>
                        <span class="svc-type-pill">{m.kind.toUpperCase()}</span>
                      </div>
                      <div class="svc-sub-row">
                        <span class="svc-checked" title="Last checked">
                          {formatCheckedTime(m.checkedAt)}
                        </span>
                        {#if m.statusCode}
                          <span
                            class="http-pill"
                            class:http-ok={m.statusCode >= 200 && m.statusCode < 300}
                            class:http-err={m.statusCode >= 400}
                          >
                            HTTP {m.statusCode}
                          </span>
                        {/if}
                      </div>
                    </div>

                    <!-- Telemetry: Realtime Latency & Uptime -->
                    <div class="svc-telemetry">
                      <div class="svc-rtt" title="Round Trip Time / Latency">
                        {#if m.latencyMs !== null}
                          <span
                            class="rtt-val"
                            class:fast={m.latencyMs < 120}
                            class:slow={m.latencyMs >= 120 && m.latencyMs <= 400}
                            class:crit={m.latencyMs > 400}
                          >
                            <strong>{m.latencyMs}</strong><span class="unit">ms</span>
                          </span>
                        {:else if m.kind === 'push'}
                          <span class="rtt-tag">HEARTBEAT</span>
                        {:else if m.kind === 'tcp'}
                          <span class="rtt-tag">TCP SOCKET</span>
                        {:else}
                          <span class="rtt-muted">—</span>
                        {/if}
                      </div>

                      <div class="svc-uptime" title={t('server.uptime24hTitle')}>
                        {#if m.uptime24h < 0}
                          <span class="uptime-muted">{t('server.noData')}</span>
                        {:else}
                          <span class="uptime-val" class:bad={m.uptime24h < 95}>
                            {m.uptime24h.toFixed(1)}%
                          </span>
                        {/if}
                      </div>
                    </div>

                    <!-- Action Button / Push Token -->
                    <div class="svc-action">
                      {#if m.kind === 'push' && m.pushToken}
                        <button
                          type="button"
                          class="action-btn token-btn"
                          class:copied={copiedTokenId === m.id}
                          class:copy-failed={copyFailed}
                          title={t('server.copyToken')}
                          onclick={() => copyPushToken(m.id, m.pushToken)}
                        >
                          {copiedTokenId === m.id ? 'COPIED' : copyFailed ? 'FAILED' : 'TOKEN'}
                        </button>
                      {:else if m.url.startsWith('http://') || m.url.startsWith('https://')}
                        <a
                          class="action-link"
                          href={m.url}
                          target="_blank"
                          rel="noopener"
                          title="Open Endpoint"
                        >
                          OPEN ↗
                        </a>
                      {/if}
                    </div>
                  </li>
                {/each}
              </ul>
            </div>
          {/each}

          <!-- Incident Stream Log -->
          {#if incidents.length > 0}
            <div class="incidents-group">
              <div class="sec-head">
                <span class="sec-title">{t('server.incidentsTitle')}</span>
                <span class="incident-alert-pill">{incidents.length} EVENTS</span>
              </div>
              <ul class="incidents">
                {#each incidents.slice(0, 6) as inc (inc.id)}
                  <li>
                    <span class="inc-status-dot" class:active={!inc.resolvedAt}></span>
                    <span class="inc-name">{inc.monitorName}</span>
                    <span class="inc-time">{formatIncident(inc)}</span>
                  </li>
                {/each}
              </ul>
            </div>
          {/if}
        </div>
      </section>
    </div>
  </div>
{:else}
  <p class="muted">{error ? t('server.noStatus') : t('app.loading')}</p>
{/if}

<style>
  .muted {
    color: var(--text-muted);
  }

  .page {
    display: flex;
    flex-direction: column;
    flex: 1 1 auto;
    min-height: 0;
    gap: var(--space-3);
  }

  /* Loading: the same draw-once bar as /work and /invoice, not a loop. A screen
     that already streams data does not need a second, repeating animation. */
  .loading-state {
    padding: var(--space-5) 0;
  }

  .pulse-bar {
    height: 3px;
    width: 6rem;
    background: var(--accent);
    margin-bottom: var(--space-2);
    transform-origin: left;
    animation: barDraw var(--motion-slow) both;
  }

  @keyframes barDraw {
    from {
      transform: scaleX(0);
    }
    to {
      transform: scaleX(1);
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .pulse-bar {
      animation: none;
    }
  }

  /* =========================================================================
     1. The machine line: one sentence, read left to right
     ========================================================================= */
  .machine-line {
    display: flex;
    align-items: baseline;
    flex-wrap: wrap;
    gap: 0 var(--space-2);
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    line-height: 1.6;
    padding-bottom: var(--space-2);
    border-bottom: var(--rule-hair);
    flex: none;
    min-width: 0;
  }

  .machine-host {
    font-size: var(--fs-h2);
    font-weight: 600;
    letter-spacing: var(--tracking-data);
    color: var(--text);
  }

  .machine-sep,
  .machine-divider {
    color: var(--text-muted);
    opacity: 0.55;
    font-size: var(--fs-data);
  }

  .machine-group {
    color: var(--text);
    white-space: nowrap;
  }

  .machine-group.muted {
    color: var(--text-muted);
  }

  .machine-group.fault {
    color: var(--danger);
  }

  .machine-group.clock {
    font-variant-numeric: tabular-nums;
  }

  /* Right-aligned on the band: the same characters the topbar used to show,
     now next to the numbers they qualify. */
  .machine-clock {
    margin-left: auto;
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  /* The stream is gone: absence of the live figure is the signal, nothing pulses. */
  .machine-line.stale .machine-host,
  .machine-line.stale .machine-sep,
  .machine-line.stale .machine-divider,
  .machine-line.stale .machine-group {
    color: var(--text-muted);
  }

  .machine-stale {
    color: var(--danger);
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  /* Waiting for the next attempt is not an alarm: muted, no danger colour. */
  .machine-group.reconnecting {
    color: var(--text-muted);
    font-style: italic;
  }

  /* =========================================================================
     2. Layout Grid: Canvas + Instruments (Left), Monitor Rack (Right)
     ========================================================================= */
  .grid {
    display: grid;
    grid-template-columns: 1fr 22.5rem;
    gap: var(--space-4);
    align-items: stretch;
  }

  @media (max-width: 960px) {
    .grid {
      grid-template-columns: 1fr;
    }
  }

  .left {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    min-width: 0;
  }

  @media (min-width: 961px) {
    .grid {
      flex: 1 1 auto;
      min-height: 0;
    }
    .left {
      min-height: 0;
      height: 100%;
    }
    .right {
      display: flex;
      flex-direction: column;
      min-height: 0;
      max-height: 100%;
    }
    .right .monitor-sections {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
    }
  }

  .right {
    min-width: 0;
  }

  /* =========================================================================
     3. Host instrument strip: three columns, one baseline, one gauge each
     ========================================================================= */
  .metrics {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    border-top: 1px solid var(--line-strong);
    border-bottom: 1px solid var(--line);
    flex: none;
  }

  .meter {
    position: relative;
    display: flex;
    flex-direction: column;
    gap: 0;
    min-width: 0;
    padding: var(--space-3) var(--space-4);
    text-align: left;
  }

  .meter + .meter {
    border-left: 1px solid var(--line);
  }

  .meter-label {
    font-size: var(--fs-data);
    color: var(--text-muted);
    line-height: var(--leading-heading);
  }

  /* The trace is context behind the number, not a second chart: one 24px band
     sitting exactly on the value line. */
  .meter-scope {
    position: absolute;
    left: var(--space-4);
    right: var(--space-4);
    top: 22px;
    height: 24px;
    z-index: 0;
    opacity: 0.25;
    pointer-events: none;
    overflow: hidden;
  }

  /* A line, not a filled chart: the area fill and baseline would read as a
     grey block behind the number. Sparkline itself is untouched. */
  .meter-scope :global(svg path[fill]:not([fill='none'])),
  .meter-scope :global(svg .baseline) {
    display: none;
  }

  .meter-value,
  .meter-label,
  .meter-status,
  .meter-led-bar,
  .meter-details {
    position: relative;
    z-index: 1;
  }

  .meter-value {
    display: flex;
    align-items: baseline;
    gap: 4px;
    margin: 2px 0 0;
    font-family: var(--font-sans);
  }

  .meter-figure {
    font-size: var(--fs-h2);
    font-weight: 700;
    letter-spacing: var(--tracking-heading);
    line-height: 1.1;
    color: var(--text);
  }

  .meter-qualifier {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .meter-status {
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
    margin-top: var(--space-1);
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
  }

  .meter-status-dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--text-muted);
  }

  .meter-status.is-nominal {
    color: var(--text);
  }

  .meter-status.is-nominal .meter-status-dot {
    background: var(--ok);
  }

  .meter-status.is-elevated {
    color: var(--text);
  }

  .meter-status.is-elevated .meter-status-dot {
    background: var(--accent);
  }

  .meter-status.is-critical {
    color: var(--danger);
  }

  .meter-status.is-critical .meter-status-dot {
    background: var(--danger);
  }

  /* One gauge, 3px tall, no severity colouring: the word above carries it. */
  .meter-led-bar {
    display: flex;
    gap: 2px;
    height: 3px;
    margin-top: var(--space-3);
  }

  .led-seg {
    flex: 1;
    background: var(--line);
  }

  .led-seg.active {
    background: var(--text);
  }

  .meter-details {
    margin-top: var(--space-2);
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .meter-details summary {
    cursor: pointer;
    color: var(--text-muted);
  }

  .meter-details summary:hover {
    color: var(--text);
  }

  .meter-detail-cells {
    display: flex;
    gap: var(--space-4);
    margin: var(--space-2) 0 0;
    font-family: var(--font-mono);
  }

  .meter-detail-cells dt {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .meter-detail-cells dd {
    margin: 2px 0 0;
    font-size: var(--fs-data);
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  @media (max-width: 680px) {
    .metrics {
      grid-template-columns: minmax(0, 1fr);
    }

    .meter + .meter {
      border-left: 0;
      border-top: 1px solid var(--line);
    }
  }

  /* =========================================================================
     4. Streamlined Monitor List (Right Column)
     ========================================================================= */
  .right-header {
    display: flex;
    justify-content: space-between;
    align-items: flex-end;
    margin-bottom: var(--space-2);
  }

  .right-header h2 {
    font-size: var(--fs-h3);
    margin: 0;
  }

  /* Precision Filter Tabs */
  .filter-tabs {
    display: flex;
    gap: 3px;
    background: var(--surface-2);
    padding: 3px;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    margin-bottom: var(--space-3);
    flex: none;
  }

  .filter-tabs button {
    flex: 1;
    min-height: 32px;
    padding: 0.25rem 0.45rem;
    font-size: var(--fs-data);
    font-weight: 600;
    font-family: var(--font-sans);
    border: 1px solid transparent;
    background: transparent;
    border-radius: calc(var(--radius-sm) - 1px);
    color: var(--text-muted);
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 0.35rem;
    transition: all var(--motion);
  }

  .filter-tabs button:hover {
    color: var(--text);
    background: var(--surface);
  }

  .filter-tabs button.active {
    background: var(--surface);
    color: var(--text);
    font-weight: 500;
    border-color: var(--line-strong);
    border-bottom: 2px solid var(--accent);
  }

  .count {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
    font-size: var(--fs-data);
    padding: 0 0.3rem;
    border-radius: 2px;
    background: var(--surface-2);
    color: var(--text-muted);
    min-width: 1.1rem;
    line-height: 1.2;
    border: 1px solid var(--line);
  }

  .filter-tabs button.active .count {
    background: var(--surface-2);
    color: var(--accent);
    font-weight: 700;
    border-color: var(--accent);
  }

  .rack-empty {
    margin: var(--space-3) 0 0;
    font-size: var(--fs-data);
  }

  .monitor-sections {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
    padding-right: 2px;
  }

  .section-group {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .sec-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    padding: 0 0.15rem;
  }

  .sec-title {
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    font-weight: 700;
    color: var(--text-muted);
  }

  .sec-count {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    color: var(--text-muted);
    font-weight: 600;
  }

  .services {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .services {
    gap: 0;
    border-top: 1px solid var(--line-strong);
    margin-top: 0;
  }

  .services li {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    background: transparent;
    border: 0;
    border-bottom: 1px solid var(--line);
    border-radius: 0;
    padding: 0.4rem 0.15rem;
    transition: background var(--motion);
  }

  .services li:hover {
    background: var(--surface);
  }

  .services li.down {
    background: var(--danger-soft);
  }

  /* LED Status Beacon */
  .svc-status-wrapper {
    flex: none;
    display: flex;
    align-items: center;
    justify-content: center;
    width: 1.1rem;
  }

  .led-beacon {
    position: relative;
    width: 9px;
    height: 9px;
    display: inline-block;
  }

  .led-core {
    position: absolute;
    inset: 0;
    border-radius: 50%;
    background: var(--text-muted);
  }

  .led-halo {
    position: absolute;
    inset: -2px;
    border-radius: 50%;
    border: 1px solid currentColor;
    opacity: 0.4;
  }

  .led-beacon.ok .led-core {
    background: var(--ok);
    box-shadow: 0 0 6px var(--ok);
  }

  .led-beacon.ok .led-halo {
    border-color: var(--ok);
  }

  .led-beacon.down .led-core {
    background: var(--danger);
    box-shadow: 0 0 6px var(--danger);
  }

  .led-beacon.down .led-halo {
    border-color: var(--danger);
  }

  .led-beacon.unk .led-core {
    background: var(--text-muted);
  }

  .svc-info {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .svc-title-row {
    display: flex;
    align-items: center;
    gap: 6px;
    min-width: 0;
  }

  .svc-name {
    font-weight: 700;
    font-size: var(--fs-data);
    color: var(--text);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .svc-type-pill {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-weight: 700;
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    background: var(--surface-2);
    border: 1px solid var(--line);
    padding: 0 4px;
    border-radius: 2px;
    line-height: 1.3;
    flex: none;
  }

  .svc-sub-row {
    display: flex;
    align-items: center;
    gap: 6px;
  }

  .svc-checked {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .http-pill {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-weight: 700;
    padding: 0 4px;
    border-radius: 2px;
    background: var(--surface-2);
    border: 1px solid var(--line);
    color: var(--text);
  }

  .http-pill.http-ok {
    color: var(--ok);
    border-color: var(--ok);
  }

  .http-pill.http-err {
    color: var(--danger);
    border-color: var(--danger);
  }

  /* Telemetry Group: RTT & Uptime */
  .svc-telemetry {
    display: flex;
    flex-direction: column;
    align-items: flex-end;
    gap: 2px;
    flex: none;
    min-width: 4rem;
  }

  .svc-rtt {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-variant-numeric: tabular-nums;
    text-align: right;
  }

  .rtt-val strong {
    font-weight: 700;
  }

  .rtt-val.fast {
    color: var(--ok);
  }

  .rtt-val.slow {
    color: var(--accent);
  }

  .rtt-val.crit {
    color: var(--danger);
  }

  .rtt-val .unit {
    font-size: var(--fs-data);
    color: var(--text-muted);
    margin-left: 1px;
  }

  .rtt-tag {
    font-size: var(--fs-data);
    font-weight: 700;
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    background: var(--surface-2);
    padding: 0 4px;
    border-radius: 2px;
    border: 1px solid var(--line);
  }

  .rtt-muted {
    color: var(--text-muted);
  }

  .svc-uptime {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-variant-numeric: tabular-nums;
    text-align: right;
  }

  .uptime-val {
    color: var(--ok);
    font-weight: 600;
  }

  .uptime-val.bad {
    color: var(--danger);
    font-weight: 700;
  }

  .uptime-muted {
    color: var(--text-muted);
    font-size: var(--fs-data);
  }

  /* Action Buttons */
  .svc-action {
    flex: none;
    min-width: 2.8rem;
    text-align: right;
  }

  .action-btn {
    min-height: 24px;
    padding: 0 0.45rem;
    font-size: var(--fs-data);
    font-family: var(--font-mono);
    font-weight: 700;
    letter-spacing: var(--tracking-data);
    border-radius: var(--radius-sm);
    border: 1px solid var(--line);
    background: var(--surface-2);
    color: var(--text);
    cursor: pointer;
    transition: all var(--motion);
  }

  .action-btn:hover {
    border-color: var(--accent);
    color: var(--accent);
    background: var(--surface);
  }

  .token-btn.copied {
    border-color: var(--ok);
    color: var(--ok);
    background: var(--ok-soft);
  }

  .token-btn.copy-failed {
    border-color: var(--danger);
    color: var(--danger);
  }

  .action-link {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-weight: 700;
    color: var(--accent);
    text-decoration: none;
    padding: 2px 4px;
    border-radius: var(--radius-sm);
    transition: opacity var(--motion);
  }

  .action-link:hover {
    text-decoration: underline;
    opacity: 0.85;
  }

  /* Incidents Log */
  .incidents-group {
    margin-top: var(--space-2);
    padding-top: var(--space-3);
    border-top: 1px solid var(--line);
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .incident-alert-pill {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-weight: 700;
    padding: 1px 5px;
    border-radius: 2px;
    background: var(--danger-soft);
    color: var(--danger);
    border: 1px solid var(--danger);
  }

  .incidents {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .incidents li {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-2);
    font-size: var(--fs-data);
    padding: 0.35rem 0.5rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    color: var(--text-muted);
  }

  .inc-status-dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--text-muted);
    flex: none;
  }

  .inc-status-dot.active {
    background: var(--danger);
    box-shadow: 0 0 5px var(--danger);
  }

  .inc-name {
    color: var(--text);
    font-weight: 600;
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .inc-time {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-variant-numeric: tabular-nums;
    flex: none;
  }

  /* Mobile responsiveness */
  @media (max-width: 640px) {
    .machine-line {
      gap: 0 var(--space-1);
    }
    .services li {
      flex-wrap: wrap;
      gap: 6px;
      padding: 0.6rem;
    }
    .svc-telemetry {
      flex-direction: row;
      align-items: center;
      gap: 8px;
    }
    .svc-action {
      margin-left: auto;
    }
    .action-btn {
      min-height: 32px;
      padding: 0 0.65rem;
    }
  }

  /* Touch: the desktop 32 px boxes above must not survive on a phone. */
  @media (pointer: coarse) {
    .filter-tabs button,
    .action-btn {
      min-height: 44px;
    }
  }
</style>
