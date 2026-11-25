<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { t, i18n } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, Project } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';
  import Modal from '$components/Modal.svelte';
  import ClientForm from '$components/ClientForm.svelte';
  import ProjectForm from '$components/ProjectForm.svelte';
  import StatusMark from '$components/StatusMark.svelte';

  const cachedClients = clientApi.getCached();
  const cachedProjects = projectApi.getCached();

  let clients = $state<Client[]>(cachedClients ?? []);
  let projects = $state<Project[]>(cachedProjects ?? []);
  let loading = $state(!cachedClients && !cachedProjects);
  let error = $state('');

  // filter: null = semua klien
  let filterClientId = $state<number | null>(null);

  let clientDialog = $state<{ open: boolean; editing: Client | null }>({
    open: false,
    editing: null
  });
  let projectDialog = $state<{ open: boolean; editing: Project | null }>({
    open: false,
    editing: null
  });

  let pendingDelete = $state<{ kind: 'client' | 'project'; id: number; name: string } | null>(null);
  let clientsFailed = $state(false);
  let projectsFailed = $state(false);

  async function load(quiet = false) {
    if (!quiet && clients.length === 0 && projects.length === 0) {
      loading = true;
    }
    error = '';
    // Each fetch fails on its own line: a dead clients endpoint must not blank
    // the project table, and vice versa (TOTAL_ART_DIRECTION §5 /work).
    const [c, p] = await Promise.allSettled([clientApi.list(), projectApi.list()]);
    if (c.status === 'fulfilled') clients = c.value;
    if (p.status === 'fulfilled') projects = p.value;
    clientsFailed = c.status === 'rejected';
    projectsFailed = p.status === 'rejected';
    loading = false;
  }

  onMount(() => {
    load(cachedClients !== undefined || cachedProjects !== undefined);
  });

  const shown = $derived(
    filterClientId === null ? projects : projects.filter((p) => p.clientId === filterClientId)
  );

  const selectedClient = $derived(
    filterClientId === null ? null : (clients.find((c) => c.id === filterClientId) ?? null)
  );

  // A failed projects fetch without a cache leaves the count unknown, not zero.
  // Printing "0 projects" there would state a fact the page does not have.
  const projectsKnown = $derived(!(projectsFailed && cachedProjects === undefined));

  function startCreateProject() {
    projectDialog = {
      open: true,
      editing: null
    };
  }

  async function confirmDelete() {
    const d = pendingDelete;
    pendingDelete = null;
    if (!d) return;
    error = '';
    try {
      if (d.kind === 'client') {
        await clientApi.remove(d.id);
        if (filterClientId === d.id) filterClientId = null;
      } else {
        await projectApi.remove(d.id);
      }
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
      return;
    }
    // The row is gone on the server now; a failed reload below must not bring
    // it back as a clickable ghost that answers 404.
    if (d.kind === 'client') {
      clients = clients.filter((c) => c.id !== d.id);
      projects = projects.filter((p) => p.clientId !== d.id);
    } else {
      projects = projects.filter((p) => p.id !== d.id);
    }
    toast.show(t('common.deleted'));
    await load(true);
  }

  // "1 project" / "3 projects": the plural key already existed, only the
  // singular label was missing, so it is the one key this slice adds.
  function clientProjects(count: number): string {
    return count === 1 ? t('work.clientProjectOne') : t('work.clientProjects', { count });
  }

  // A <details> ignores Escape, so the row menu would stay open while every
  // other floating object on the page closes. One window handler, no per-row code.
  function closeRowMenuOnEscape(e: KeyboardEvent) {
    if (e.key !== 'Escape') return;
    const open = document.querySelector<HTMLDetailsElement>('.row-menu[open]');
    if (open) open.open = false;
  }

  function derivedRate(p: Project): string {
    const price = Number(p.price) || 0;
    const hours = Number(p.hours) || 0;
    if (price <= 0 || hours <= 0) return '-';
    return `${p.currency} ${(price / hours).toLocaleString(i18n.intlLocale(), { maximumFractionDigits: 0 })}/${t('projects.hourShort')}`;
  }

  function dateRange(p: Project): string {
    if (!p.startedAt && !p.endedAt) return '-';
    const s = p.startedAt ?? '—';
    const e = p.endedAt ?? '…';
    return `${s} → ${e}`;
  }
</script>

<svelte:head>
  <title>{t('work.title')} · fond</title>
</svelte:head>

<svelte:window onkeydown={closeRowMenuOnEscape} />

<PageHeader title={t('work.title')}>
  <button onclick={() => (clientDialog = { open: true, editing: null })}>{t('clients.add')}</button>
  <button class="primary" onclick={startCreateProject} disabled={clients.length === 0}>
    {t('projects.add')}
  </button>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <div class="loading-state">
    <div class="pulse-bar" aria-hidden="true"></div>
    <p class="muted">{t('app.loading')}</p>
  </div>
{:else}
  <!-- CLIENTS AS AN INDEX: one ruled row per client, the row is the filter -->
  <section class="clients-index" aria-labelledby="clients-heading">
    <div class="section-header band-head">
      <h2 id="clients-heading">{t('clients.title')}</h2>
      <span class="band-figure">{clients.length}</span>
    </div>

    {#if clientsFailed}
      <p class="fetch-error">
        {t('work.clientsFailed')}
        <button type="button" class="inline-retry" onclick={() => load(true)}>
          {t('common.reload')}
        </button>
      </p>
    {:else if clients.length === 0}
      <div class="index-empty">
        <p class="empty-title">{t('clients.empty')}</p>
        <p class="empty-hint">{t('clients.emptyHint')}</p>
        <button
          type="button"
          class="primary"
          onclick={() => (clientDialog = { open: true, editing: null })}
        >
          {t('clients.add')}
        </button>
      </div>
    {:else}
      <ul class="index">
        <li class="index-row" class:active={filterClientId === null}>
          <button
            type="button"
            class="row-hit"
            aria-pressed={filterClientId === null}
            onclick={() => (filterClientId = null)}
          >
            <span class="row-name-wrap">
              <span class="row-name">{t('work.all')}</span>
              <span class="row-name-rule" aria-hidden="true"></span>
            </span>
            <span class="row-meta">
              {projectsKnown ? clientProjects(projects.length) : '—'}
            </span>
          </button>
        </li>
        {#each clients as c (c.id)}
          {@const pCount = projects.filter((p) => p.clientId === c.id).length}
          <li class="index-row" class:active={filterClientId === c.id}>
            <button
              type="button"
              class="row-hit"
              aria-pressed={filterClientId === c.id}
              onclick={() => (filterClientId = c.id)}
            >
              <span class="row-name-wrap">
                <span class="row-name">{c.name}</span>
                <span class="row-name-rule" aria-hidden="true"></span>
              </span>
              <span class="row-meta">
                {#if projectsKnown}
                  {clientProjects(pCount)} · {c.defaultCurrency}
                {:else}
                  {c.defaultCurrency}
                {/if}
              </span>
              {#if c.email}
                <span class="row-contact">{c.email}</span>
              {/if}
            </button>
            <div class="row-actions">
              <button
                type="button"
                class="action-btn"
                onclick={() => (clientDialog = { open: true, editing: c })}
                aria-label="{t('common.edit')} {c.name}"
              >
                {t('common.edit')}
              </button>
              <details class="row-menu">
                <summary aria-label="{t('common.more')} {c.name}">⋯</summary>
                <div class="row-menu-panel">
                  <button
                    type="button"
                    class="menu-item danger"
                    onclick={() => (pendingDelete = { kind: 'client', id: c.id, name: c.name })}
                  >
                    {t('common.delete')}
                  </button>
                </div>
              </details>
            </div>
          </li>
        {/each}
      </ul>
    {/if}
  </section>

  <!-- PROJECTS TABLE: DataTable keeps the work, the section loses its box -->
  <section class="projects-section">
    <div class="section-header band-head">
      <h2>{t('projects.title')}</h2>
      <span class="band-figure">{projectsKnown ? shown.length : '—'}</span>
    </div>

    {#if projectsFailed}
      <p class="fetch-error">
        {t('work.projectsFailed')}
        <button type="button" class="inline-retry" onclick={() => load(true)}>
          {t('common.reload')}
        </button>
      </p>
    {/if}

    {#if projectsFailed && shown.length === 0}
      <!-- The error line above is the only message; the empty box would repeat it. -->
    {:else}
      <DataTable
        empty={shown.length === 0}
        emptyText={t('projects.empty')}
        emptyHint={t('projects.emptyHint')}
        caption={t('projects.title')}
      >
        {#snippet emptyAction()}
          <button
            type="button"
            class="primary"
            onclick={startCreateProject}
            disabled={clients.length === 0}
          >
            {t('projects.add')}
          </button>
        {/snippet}
        {#snippet head()}
          <tr>
            <th>{t('projects.name')}</th>
            <th>{t('projects.client')}</th>
            <th class="status-col">{t('projects.status')}</th>
            <th class="th-right">{t('projects.price')}</th>
            <th class="th-right">{t('work.effectiveRate')}</th>
            <th>{t('work.timeline')}</th>
            <th class="th-right"></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each shown as p (p.id)}
            <tr>
              <td>
                <span class="project-title cell-primary">{p.name}</span>
              </td>
              <td class="cell-secondary">{p.clientName}</td>
              <td class="status-col">
                <StatusMark status={p.status} />
              </td>
              <td class="r-num td-right mono cell-amount">
                {#if p.price !== null}
                  <span class="curr-prefix">{p.currency}</span>
                  {p.price.toLocaleString(i18n.intlLocale())}
                {:else}
                  <span class="muted">—</span>
                {/if}
              </td>
              <td class="r-num td-right mono rate-val">{derivedRate(p)}</td>
              <td class="r-sub mono dates-cell">{dateRange(p)}</td>
              <td class="table-actions">
                <button
                  type="button"
                  class="action-btn"
                  onclick={() => (projectDialog = { open: true, editing: p })}
                  aria-label="{t('common.edit')} {p.name}"
                >
                  {t('common.edit')}
                </button>
                <button
                  type="button"
                  class="action-btn danger"
                  onclick={() => (pendingDelete = { kind: 'project', id: p.id, name: p.name })}
                  aria-label="{t('common.delete')} {p.name}"
                >
                  {t('common.delete')}
                </button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>
{/if}

<Modal
  open={clientDialog.open}
  title={clientDialog.editing ? t('clients.edit') : t('clients.new')}
  onClose={() => (clientDialog = { open: false, editing: null })}
>
  <ClientForm
    client={clientDialog.editing}
    onSaved={async () => {
      clientDialog = { open: false, editing: null };
      await load(true);
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
    onCancel={() => (clientDialog = { open: false, editing: null })}
  />
</Modal>

<Modal
  open={projectDialog.open}
  title={projectDialog.editing ? t('projects.edit') : t('projects.new')}
  onClose={() => (projectDialog = { open: false, editing: null })}
>
  <ProjectForm
    project={projectDialog.editing}
    clientId={filterClientId}
    onSaved={async () => {
      projectDialog = { open: false, editing: null };
      await load(true);
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
    onCancel={() => (projectDialog = { open: false, editing: null })}
  />
</Modal>

<ConfirmDialog
  open={pendingDelete !== null}
  title={t('common.delete')}
  message={pendingDelete ? t('work.confirmDelete', { name: pendingDelete.name }) : ''}
  confirmLabel={t('common.delete')}
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<style>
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

  /* Pending mark: draws once from the left, composite only, no loop. The
     loading line carries the fact; a repeating bar would be the screen's
     second animation on top of the index rule. */
  .pulse-bar {
    height: 1px;
    width: 6rem;
    background: var(--text);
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
    .row-name-rule {
      transition: none;
    }
  }

  /* Section header: a rule, the name, the count on the right. */
  .section-header {
    margin: var(--space-5) 0 var(--space-3);
  }

  .section-header h2 {
    font-size: var(--fs-body);
    margin: 0;
    font-weight: 600;
  }

  .clients-index {
    margin-bottom: var(--space-6);
  }

  /* A fetch that failed says so on its own line, next to the thing it broke. */
  .fetch-error,
  /* Same three-line empty block as DataTable, built from the shared classes:
     a list cannot host the table component. */
  .index-empty {
    margin: 0 0 var(--space-3);
    padding: var(--space-5);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-card);
  }

  .index-empty .empty-title,
  .index-empty .empty-hint {
    max-width: 34rem;
  }

  .index-empty .empty-title {
    margin: 0;
    font-size: var(--fs-body);
    font-weight: 600;
    color: var(--text);
  }

  .index-empty .empty-hint {
    margin: 4px 0 var(--space-3);
    max-width: 52ch;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .inline-retry {
    min-height: 0;
    padding: 0 0 1px;
    margin-left: var(--space-2);
    background: none;
    border: 0;
    border-bottom: 1px solid currentColor;
    border-radius: 0;
    font-size: inherit;
    font-weight: 600;
    color: var(--text);
  }

  .inline-retry:hover {
    background: none;
    border-color: var(--text);
  }

  /* The index: clients sit in one card, one 44px row each. */
  .index {
    list-style: none;
    margin: 0;
    padding: 0 var(--space-5);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-card);
  }

  .index-row {
    position: relative;
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-height: 44px;
    border-bottom: 1px solid var(--line);
  }

  .index-row:last-child {
    border-bottom: 0;
  }

  .index-row.active {
    margin: 0 calc(-1 * var(--space-5));
    padding: 0 var(--space-5);
    background: var(--surface-2);
  }

  .row-hit {
    flex: 1 1 auto;
    min-width: 0;
    min-height: 44px;
    display: grid;
    grid-template-columns: minmax(0, 1fr) auto;
    align-items: baseline;
    gap: 0 var(--space-3);
    padding: var(--space-3) 0;
    text-align: left;
    background: none;
    border: 0;
    border-radius: 0;
    font-weight: 400;
    color: var(--text);
  }

  .row-hit:hover {
    background: none;
    border-color: transparent;
  }

  .row-hit:active {
    transform: none;
  }

  /* Grid placement lives on the wrapper: the rule must not sit inside the
     element that clips the ellipsis. */
  .row-name-wrap {
    grid-column: 1;
    justify-self: start;
    position: relative;
    display: inline-block;
    max-width: 100%;
    /* room for the rule that hangs below: it must not strike the line under it */
    margin-bottom: var(--space-2);
  }

  .row-name {
    display: block;
    font-family: var(--font-sans);
    font-size: var(--fs-body);
    font-weight: 600;
    letter-spacing: var(--tracking-data);
    line-height: var(--leading-heading);
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-hit:hover .row-name,
  .row-hit:focus-visible .row-name,
  .index-row.active .row-name {
    color: var(--text);
  }

  /* The selected row is a neutral fill; the v6 ink rule is gone. */
  .row-name-rule {
    display: none;
  }

  .row-meta {
    grid-column: 2;
    font-weight: 500;
    font-variant-numeric: tabular-nums;
    font-size: var(--fs-data);
    color: var(--text-muted);
    white-space: nowrap;
  }

  .row-contact {
    grid-column: 1 / -1;
    font-size: var(--fs-data);
    color: var(--text-muted);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-actions {
    flex: 0 0 auto;
    display: flex;
    gap: var(--space-1);
  }

  /* One destructive action per row does not earn a button: it lives behind a
     menu, so the row reads as a name and a figure, not a toolbar. */
  .row-menu {
    position: relative;
  }

  .row-menu > summary {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-width: var(--control-sm);
    min-height: var(--control-sm);
    padding: 0 0.35rem;
    border: 1px solid var(--control-line);
    border-radius: var(--radius-sm);
    color: var(--text-muted);
    font-size: var(--fs-body);
    line-height: 1;
    cursor: pointer;
    list-style: none;
  }

  .row-menu > summary::-webkit-details-marker {
    display: none;
  }

  .row-menu[open] > summary {
    color: var(--text);
    border-color: var(--text);
  }

  .row-menu-panel {
    position: absolute;
    top: calc(100% + 4px);
    right: 0;
    z-index: 20;
    min-width: 8rem;
    padding: var(--space-1);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    box-shadow: var(--shadow-float);
  }

  .menu-item {
    width: 100%;
    justify-content: flex-start;
    min-height: var(--control-sm);
    padding: 0.25rem 0.5rem;
    border: 0;
    background: none;
    font-size: var(--fs-data);
    font-weight: 500;
    text-align: left;
  }

  .menu-item:hover {
    background: var(--surface-2);
  }

  .menu-item.danger:hover {
    color: var(--mark);
  }

  .projects-section {
    margin-bottom: var(--space-4);
    padding: 0 var(--space-5) var(--space-3);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-card);
  }

  .project-title {
    font-weight: 600;
    letter-spacing: var(--tracking-data);
  }

  .r-sub {
    color: var(--text-muted);
    font-size: var(--fs-data);
  }

  .curr-prefix {
    font-size: var(--fs-data);
    color: var(--text-muted);
    margin-right: 0.2rem;
  }

  .r-num {
    font-variant-numeric: tabular-nums;
  }

  .rate-val {
    color: var(--text);
  }

  .dates-cell {
    font-size: var(--fs-data);
    white-space: nowrap;
  }

  .th-right,
  .td-right {
    text-align: right;
  }

  .table-actions {
    white-space: nowrap;
    text-align: right;
  }

  .action-btn {
    min-height: var(--control-sm);
    padding: 0.15rem 0.5rem;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  /* Rule 3: the screen's one accent mark is the active index rule. The global
     button.danger painted 15 Delete controls red, so they read as a warning
     wall. Ink at rest, mark on intent. */
  .action-btn.danger {
    color: var(--text-muted);
  }

  .action-btn.danger:hover {
    color: var(--mark);
    background: none;
  }

  @media (pointer: coarse) {
    .row-hit {
      min-height: 44px;
    }
    /* The only destructive control on a client row; 28px is a miss. */
    .row-menu > summary {
      min-width: 44px;
      min-height: 44px;
    }
    .action-btn,
    .inline-retry {
      min-height: 44px;
      min-width: 44px;
      padding: 0.4rem 0.7rem;
    }
  }

  @media (max-width: 719px) {
    /* Narrow: the meta drops under the name so the name keeps its width. */
    .row-hit {
      grid-template-columns: minmax(0, 1fr);
    }
    .row-meta {
      grid-column: 1;
    }
    /* The actions leave the name's line and sit under the hit area, so neither
       the name nor the row menu can be squeezed off a 390 screen. */
    .index-row {
      flex-wrap: wrap;
    }
    .row-hit {
      flex-basis: 100%;
      padding-bottom: 0;
    }
    .row-actions {
      justify-content: flex-start;
      margin-top: var(--space-2);
      margin-bottom: var(--space-2);
    }
  }
</style>
