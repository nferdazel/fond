<script lang="ts">
  /**
   * Server topology, drawn in the DOM: three bands (edge, services, storage)
   * opened by hairlines, one node per thing the API actually reported.
   *
   * Every colour comes from the token layer, so it follows the theme without a
   * second palette. There is no canvas, no zoom and no instrument chrome: the
   * only interaction is selecting a node to read its endpoint and timing.
   */
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import type { MonitorStatus } from '$lib/monitors';
  import { t } from '$lib/i18n.svelte';

  let {
    services = [],
    host = null,
    dbMonitor = null,
    backupMonitor = null,
    gateway = null
  }: {
    services: ServiceHealth[];
    host: HostMetrics | null;
    dbMonitor?: MonitorStatus | null;
    backupMonitor?: MonitorStatus | null;
    /** The API this screen talks to: live SSE state and the measured browser RTT. */
    gateway?: { up: boolean; millis: number | null } | null;
  } = $props();

  type Status = 'up' | 'down' | 'unknown';

  interface TopoNode {
    id: string;
    name: string;
    role: 'core' | 'service' | 'db' | 'backup';
    /** Null when nothing was measured: the node must not print a number. */
    millis: number | null;
    status: number | null;
    url: string;
    state: Status;
    /** False when the node has no telemetry at all; it reads NO DATA. */
    hasData: boolean;
    category?: string;
    backupState?: Status;
  }

  function stateOf(up: boolean | null | undefined): Status {
    if (up === true) return 'up';
    if (up === false) return 'down';
    return 'unknown';
  }

  const core = $derived<TopoNode>({
    id: 'core',
    name: t('server.topologyGateway'),
    role: 'core',
    millis: gateway?.millis ?? null,
    status: null,
    url: typeof location !== 'undefined' ? location.origin : '',
    state: stateOf(gateway?.up),
    hasData: gateway != null
  });

  const satellites = $derived<TopoNode[]>(
    services.map((s, i) => ({
      id: `svc-${i}`,
      name: s.name,
      role: 'service' as const,
      millis: s.millis ?? null,
      status: s.status ?? null,
      url: s.url,
      state: stateOf(s.up),
      hasData: true,
      category: (s as { category?: string }).category ?? 'api'
    }))
  );

  const db = $derived<TopoNode>({
    id: 'db',
    name: t('server.topologyDb'),
    role: 'db',
    millis: dbMonitor?.latencyMs ?? null,
    status: dbMonitor?.statusCode ?? null,
    url: dbMonitor?.url ?? '',
    state: stateOf(dbMonitor?.up),
    hasData: dbMonitor != null && dbMonitor.up !== null,
    backupState: backupMonitor ? stateOf(backupMonitor.up) : undefined
  });

  const backup = $derived<TopoNode | null>(
    backupMonitor
      ? {
          id: 'backup',
          name: t('server.topologyBackup'),
          role: 'backup',
          millis: backupMonitor.latencyMs ?? null,
          status: backupMonitor.statusCode ?? null,
          url: backupMonitor.url,
          state: stateOf(backupMonitor.up),
          hasData: backupMonitor.up !== null
        }
      : null
  );

  const allNodes = $derived<TopoNode[]>([core, ...satellites, db, ...(backup ? [backup] : [])]);

  let selectedId = $state<string | null>(null);
  const selected = $derived(allNodes.find((n) => n.id === selectedId) ?? null);

  function toggle(id: string) {
    selectedId = selectedId === id ? null : id;
  }

  function stateLabel(state: Status): string {
    if (state === 'up') return t('server.up');
    if (state === 'down') return t('server.down');
    return t('server.noData');
  }

  /** Honest one-line figure: never invents a latency or an HTTP code. */
  function figures(node: TopoNode): string[] {
    if (!node.hasData) return [];
    if (node.state !== 'up') return [];
    const out: string[] = [];
    if (node.millis !== null) out.push(`${node.millis} ms`);
    if (node.status !== null) out.push(`HTTP ${node.status}`);
    return out;
  }
</script>

<section class="scene" aria-label={t('server.mapTitle')}>
  <header class="scene-head">
    <span class="band-label">{t('server.mapTitle')}</span>
    <ul class="legend">
      <li><span class="dot up" aria-hidden="true"></span>{t('server.up')}</li>
      <li><span class="dot down" aria-hidden="true"></span>{t('server.down')}</li>
      <li><span class="dot unknown" aria-hidden="true"></span>{t('server.pending')}</li>
    </ul>
  </header>

  <div class="schematic">
    <div class="band">
      <span class="band-label">{t('server.topologyEdge')}</span>
      <div class="nodes">
        <button
          type="button"
          class="node"
          class:active={selectedId === core.id}
          aria-pressed={selectedId === core.id}
          onclick={() => toggle(core.id)}
        >
          <span class="dot {core.state}" aria-hidden="true"></span>
          <span class="node-name">{core.name}</span>
          <span class="node-figs">
            {#each figures(core) as fig (fig)}
              <span class="fig">{fig}</span>
            {:else}
              <span class="fig muted">{stateLabel(core.state)}</span>
            {/each}
          </span>
        </button>
      </div>
    </div>

    <div class="band">
      <span class="band-label">
        {t('server.topologyServices')}<span class="band-count">{satellites.length}</span>
      </span>
      {#if satellites.length === 0}
        <p class="band-empty">{t('server.emptyServices')}</p>
      {:else}
        <div class="nodes">
          {#each satellites as node (node.id)}
            <button
              type="button"
              class="node"
              class:active={selectedId === node.id}
              aria-pressed={selectedId === node.id}
              onclick={() => toggle(node.id)}
            >
              <span class="dot {node.state}" aria-hidden="true"></span>
              <span class="node-name" title={node.name}>{node.name}</span>
              <span class="node-figs">
                {#each figures(node) as fig (fig)}
                  <span class="fig">{fig}</span>
                {:else}
                  <span
                    class="fig"
                    class:muted={node.state === 'unknown'}
                    class:bad={node.state === 'down'}
                  >
                    {stateLabel(node.state)}
                  </span>
                {/each}
              </span>
            </button>
          {/each}
        </div>
      {/if}
    </div>

    <div class="band last">
      <span class="band-label">{t('server.topologyStorage')}</span>
      <div class="nodes">
        <button
          type="button"
          class="node"
          class:active={selectedId === db.id}
          aria-pressed={selectedId === db.id}
          onclick={() => toggle(db.id)}
        >
          <span class="dot {db.state}" aria-hidden="true"></span>
          <span class="node-name">{db.name}</span>
          <span class="node-figs">
            {#each figures(db) as fig (fig)}
              <span class="fig">{fig}</span>
            {:else}
              <span
                class="fig"
                class:muted={db.state === 'unknown'}
                class:bad={db.state === 'down'}
              >
                {stateLabel(db.state)}
              </span>
            {/each}
          </span>
        </button>

        {#if backup}
          <button
            type="button"
            class="node"
            class:active={selectedId === backup.id}
            aria-pressed={selectedId === backup.id}
            onclick={() => toggle(backup.id)}
          >
            <span class="dot {backup.state}" aria-hidden="true"></span>
            <span class="node-name">{backup.name}</span>
            <span class="node-figs">
              {#each figures(backup) as fig (fig)}
                <span class="fig">{fig}</span>
              {:else}
                <span
                  class="fig"
                  class:muted={backup.state === 'unknown'}
                  class:bad={backup.state === 'down'}
                >
                  {stateLabel(backup.state)}
                </span>
              {/each}
            </span>
          </button>
        {/if}
      </div>
    </div>
  </div>

  {#if selected}
    <div class="detail" role="region" aria-label={t('scene.nodeTelemetry')}>
      <div class="detail-head">
        <span class="dot {selected.state}" aria-hidden="true"></span>
        <strong class="detail-name">{selected.name}</strong>
        <span class="detail-state" class:bad={selected.state === 'down'}>
          {selected.hasData ? stateLabel(selected.state) : t('server.noData')}
        </span>
        <button
          type="button"
          class="detail-close"
          onclick={() => (selectedId = null)}
          aria-label={t('common.close')}>×</button
        >
      </div>

      <dl class="facts">
        <div class="fact">
          <dt>{t('server.category')}</dt>
          <dd>{selected.role === 'core' ? 'gateway' : selected.role}</dd>
        </div>
        <div class="fact">
          <dt>{t('server.time')}</dt>
          <dd>{selected.millis !== null ? `${selected.millis} ms` : '—'}</dd>
        </div>
        <div class="fact">
          <dt>{t('server.http')}</dt>
          <dd>{selected.status !== null ? selected.status : '—'}</dd>
        </div>
        <div class="fact wide">
          <dt>{t('server.endpoint')}</dt>
          <dd class="url" title={selected.url}>{selected.url || '—'}</dd>
        </div>

        {#if selected.role === 'db'}
          <div class="fact">
            <dt>{t('server.engine')}</dt>
            <dd>PostgreSQL</dd>
          </div>
          <div class="fact">
            <dt>{t('server.port')}</dt>
            <dd>5432</dd>
          </div>
          <div class="fact">
            <dt>{t('server.backupState')}</dt>
            <dd class:bad={selected.backupState === 'down'}>
              {selected.backupState === undefined
                ? t('server.noData')
                : stateLabel(selected.backupState)}
            </dd>
          </div>
        {/if}

        {#if selected.role === 'core' && host && host.memTotalKb > 0}
          <div class="fact">
            <dt>{t('server.load')}</dt>
            <dd>{host.load1.toFixed(2)}</dd>
          </div>
          <div class="fact">
            <dt>{t('server.memory')}</dt>
            <dd>
              {Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%
            </dd>
          </div>
          <div class="fact">
            <dt>{t('server.disk')}</dt>
            <dd>
              {Math.round(
                ((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100
              )}%
            </dd>
          </div>
        {/if}
      </dl>
    </div>
  {/if}
</section>

<style>
  .scene {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    min-width: 0;
  }

  .scene-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
    flex-wrap: wrap;
  }

  .legend {
    display: flex;
    gap: var(--space-3);
    margin: 0;
    padding: 0;
    list-style: none;
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
  }

  .legend li {
    display: inline-flex;
    align-items: center;
    gap: 5px;
  }

  /* A status is a dot plus a word, never colour alone. */
  .dot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    flex: none;
    background: var(--text-muted);
    border: 1px solid var(--text-muted);
  }

  .dot.up {
    background: var(--ok);
    border-color: var(--ok);
  }

  .dot.down {
    background: var(--danger);
    border-color: var(--danger);
  }

  .dot.unknown {
    background: transparent;
    border-color: var(--control-line);
  }

  .schematic {
    border-top: var(--rule-ink);
    border-bottom: var(--rule-hair);
  }

  .band {
    display: grid;
    grid-template-columns: 8.5rem minmax(0, 1fr);
    gap: var(--space-3);
    align-items: start;
    padding: var(--space-3) 0;
    border-bottom: var(--rule-hair);
  }

  .band.last {
    border-bottom: 0;
  }

  .band-label {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    padding-top: 0.65rem;
    display: inline-flex;
    align-items: center;
    gap: 6px;
  }

  .band-count {
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  .band-empty {
    margin: 0;
    padding-top: 0.65rem;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .nodes {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(13rem, 1fr));
    gap: var(--space-2);
    min-width: 0;
  }

  .node {
    display: grid;
    grid-template-columns: auto minmax(0, 1fr) auto;
    align-items: center;
    gap: var(--space-2);
    min-height: 44px;
    padding: 0.45rem 0.6rem;
    background: var(--surface);
    border: 1px solid var(--control-line);
    border-radius: var(--radius-sm);
    color: var(--text);
    font: inherit;
    text-align: left;
    cursor: pointer;
    transition:
      border-color var(--motion),
      background var(--motion);
  }

  .node:hover {
    border-color: var(--text);
  }

  .node:focus-visible {
    outline: 2px solid var(--focus);
    outline-offset: 1px;
  }

  .node.active {
    border-color: var(--accent);
    box-shadow: inset 2px 0 0 var(--accent);
    background: var(--accent-soft);
  }

  .node-name {
    font-size: var(--fs-data);
    font-weight: 500;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .node-figs {
    display: inline-flex;
    align-items: baseline;
    gap: 6px;
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-variant-numeric: tabular-nums;
    color: var(--text-muted);
    white-space: nowrap;
  }

  .fig.bad {
    color: var(--danger);
  }

  .fig.muted {
    color: var(--text-muted);
  }

  .detail {
    border: 1px solid var(--line);
    border-left: var(--border-accent);
    background: var(--surface);
    border-radius: var(--radius-sm);
    padding: var(--space-3);
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .detail-head {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }

  .detail-name {
    font-size: var(--fs-h3);
    font-weight: 600;
  }

  .detail-state {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--ok);
  }

  .detail-state.bad {
    color: var(--danger);
  }

  .detail-close {
    margin-left: auto;
    min-width: 28px;
    min-height: 28px;
    border: 1px solid var(--control-line);
    background: var(--surface-2);
    color: var(--text-muted);
    border-radius: var(--radius-sm);
    font-size: var(--fs-body);
    line-height: 1;
    cursor: pointer;
  }

  .detail-close:hover {
    color: var(--text);
    border-color: var(--text);
  }

  .facts {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(9rem, 1fr));
    gap: var(--space-2) var(--space-4);
    margin: 0;
  }

  .fact {
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 1px;
  }

  .fact.wide {
    grid-column: 1 / -1;
  }

  .fact dt {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
  }

  .fact dd {
    margin: 0;
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
    font-size: var(--fs-data);
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .fact dd.bad {
    color: var(--danger);
  }

  .fact dd.url {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  @media (max-width: 640px) {
    .band {
      grid-template-columns: minmax(0, 1fr);
      gap: var(--space-2);
    }

    .band-label {
      padding-top: 0;
    }

    .band-empty {
      padding-top: 0;
    }

    .nodes {
      grid-template-columns: minmax(0, 1fr);
    }
  }

  /* The detail panel's close is the only way back on a phone: 28px is a miss. */
  @media (pointer: coarse) {
    .detail-close {
      min-width: 44px;
      min-height: 44px;
    }
  }
</style>
