<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { t, i18n } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, Project } from '$lib/types';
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

<h1 class="sr">{t('work.title')}</h1>

<div class="page">
  <span><b>{t('work.title')}</b></span>
  <div class="page__end">
    <span>
      {clients.length}
      {t('overview.clients')}
      ·
      {projectsKnown ? shown.length : '—'}
      {t('overview.projects').toLowerCase()}
    </span>
    <button
      type="button"
      class="act"
      onclick={() => (clientDialog = { open: true, editing: null })}
    >
      {t('clients.add')}
    </button>
    <button type="button" class="act" onclick={startCreateProject} disabled={clients.length === 0}>
      {t('projects.add')}
    </button>
  </div>
</div>

<ErrorBanner message={error} />

{#if loading}
  <div class="band">
    <section class="panel c12" aria-busy="true">
      <div class="ph"><span class="lab">{t('app.loading')}</span></div>
      <div class="skeleton tall" aria-hidden="true"></div>
      <div class="skeleton short" aria-hidden="true"></div>
    </section>
  </div>
{:else}
  <!-- CLIENTS AS AN INDEX: one ruled row per client, the row is the filter -->
  <div class="band">
    <section class="panel c12" aria-labelledby="clients-heading">
      <div class="ph">
        <span class="lab" id="clients-heading">{t('clients.title')}</span>
        <span class="meta">{clients.length}</span>
      </div>

      {#if clientsFailed}
        <p class="state-line">
          <b>{t('work.clientsFailed')}</b>
          <button type="button" onclick={() => load(true)}>{t('common.reload')}</button>
        </p>
      {:else if clients.length === 0}
        <div class="state-line">
          <p><b>{t('clients.empty')}</b></p>
          <p>{t('clients.emptyHint')}</p>
          <button
            type="button"
            class="act"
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
                  class="act"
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
  </div>

  <!-- PROJECTS TABLE: DataTable keeps the work, the panel loses its box -->
  <div class="band">
    <section class="panel c12 projects-panel" aria-labelledby="projects-heading">
      <div class="ph">
        <span class="lab" id="projects-heading">{t('projects.title')}</span>
        <span class="meta">{projectsKnown ? shown.length : '—'}</span>
      </div>

      {#if projectsFailed}
        <p class="state-line">
          <b>{t('work.projectsFailed')}</b>
          <button type="button" onclick={() => load(true)}>{t('common.reload')}</button>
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
              class="act"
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
              <th class="th-right rate-col">{t('work.effectiveRate')}</th>
              <th>{t('work.timeline')}</th>
              <th class="th-right"></th>
            </tr>
          {/snippet}
          {#snippet body()}
            {#each shown as p (p.id)}
              <tr>
                <td class="project-cell">
                  <span class="project-title cell-primary">{p.name}</span>
                </td>
                <td class="client-cell cell-secondary">{p.clientName}</td>
                <td class="status-col">
                  <StatusMark status={p.status} />
                </td>
                <td class="r-num td-right cell-amount price-cell">
                  {#if p.price !== null}
                    <span class="curr-prefix">{p.currency}</span>
                    {p.price.toLocaleString(i18n.intlLocale())}
                  {:else}
                    <span class="muted">—</span>
                  {/if}
                </td>
                <td class="r-num td-right rate-val rate-cell">{derivedRate(p)}</td>
                <td class="r-sub dates-cell timeline-cell">{dateRange(p)}</td>
                <td class="table-actions">
                  <button
                    type="button"
                    class="act"
                    onclick={() => (projectDialog = { open: true, editing: p })}
                    aria-label="{t('common.edit')} {p.name}"
                  >
                    {t('common.edit')}
                  </button>
                  <button
                    type="button"
                    class="act danger"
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
  </div>

  <div class="foot">
    <span>{t('work.footRate')}</span>
  </div>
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
    color: var(--fr-muted);
  }

  /* The index: clients on ruled rows, no card, no radius, no shadow. */
  .index {
    border-top: 1px solid var(--fr-grey);
  }

  .index-row {
    position: relative;
    display: flex;
    align-items: center;
    gap: var(--fr-s2);
    border-bottom: 1px solid var(--fr-grey);
  }

  .index-row:last-child {
    border-bottom: 0;
  }

  /* The selected row is the screen's state, so it takes a light grey fill. No
     edge rule: at the row's own left edge it would strike the first glyph. */
  .index-row.active {
    background: var(--fr-grey);
  }

  .row-hit {
    flex: 1 1 auto;
    min-width: 0;
    min-height: 44px;
    display: grid;
    grid-template-columns: minmax(0, 1fr) auto;
    align-items: baseline;
    align-content: center;
    gap: 0 var(--fr-s4);
    padding: var(--fr-s2) 0;
    text-align: left;
    font-weight: 400;
    color: var(--fr-ink);
  }

  .row-name-wrap {
    grid-column: 1;
    justify-self: start;
    position: relative;
    display: inline-block;
    max-width: 100%;
  }

  .row-name {
    display: block;
    font-size: var(--fr-t-body);
    font-weight: 600;
    line-height: 1.3;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-meta {
    grid-column: 2;
    font-size: var(--fr-t-label);
    font-variant-numeric: tabular-nums;
    color: var(--fr-muted);
    white-space: nowrap;
  }

  .row-contact {
    grid-column: 1 / -1;
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-actions {
    flex: 0 0 auto;
    display: flex;
    align-items: center;
    gap: var(--fr-s4);
  }

  /* One destructive action per row does not earn a control: it lives behind a
     menu, so the row reads as a name and a figure, not a toolbar. */
  .row-menu {
    position: relative;
  }

  .row-menu > summary {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-width: 28px;
    min-height: 28px;
    padding: 0 var(--fr-s1);
    color: var(--fr-muted);
    font-size: var(--fr-t-body);
    line-height: 1;
    cursor: pointer;
    list-style: none;
  }

  .row-menu > summary::-webkit-details-marker {
    display: none;
  }

  .row-menu[open] > summary,
  .row-menu > summary:hover {
    color: var(--fr-ink);
  }

  .row-menu-panel {
    position: absolute;
    top: calc(100% + 4px);
    right: 0;
    z-index: 20;
    min-width: 9rem;
    padding: var(--fr-s1);
    background: var(--fr-white);
    border: 1px solid var(--fr-ink);
    box-shadow: var(--shadow-float);
  }

  .menu-item {
    width: 100%;
    justify-content: flex-start;
    min-height: 32px;
    padding: var(--fr-s1) var(--fr-s2);
    font-size: var(--fr-t-label);
    font-weight: 500;
    text-align: left;
  }

  .menu-item:hover {
    background: var(--fr-grey);
  }

  .menu-item.danger:hover {
    color: var(--mark);
  }

  .project-title {
    font-weight: 600;
  }

  .r-sub {
    color: var(--fr-muted);
    font-size: var(--fr-t-label);
  }

  .curr-prefix {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    margin-right: 0.2rem;
  }

  .r-num {
    font-variant-numeric: tabular-nums;
  }

  .rate-val {
    color: var(--fr-ink);
  }

  .dates-cell {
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

  .table-actions .act + .act {
    margin-left: var(--fr-s3);
  }

  /* Ink at rest, mark on intent: 15 Delete controls painted red read as a
     warning wall, not as a row action. */
  .act.danger:hover:not(:disabled) {
    color: var(--mark);
  }

  /* The columns hug their content instead of spreading over the full sheet:
     a 1200px table with five short values put 300px between a name and its
     client. The name keeps the loose space, because it is the longest string
     and the one the eye starts on. */
  @media (min-width: 900px) {
    .projects-panel :global(table) {
      table-layout: auto;
    }
    .project-cell {
      width: 100%;
    }
    .client-cell,
    .status-col,
    .price-cell,
    .rate-cell,
    .timeline-cell {
      width: 1%;
      white-space: nowrap;
    }
  }

  /* Between the phone layout and the wide sheet the derived rate is the one
     column that can go: it is price divided by hours, and both numbers are
     still on the row. The frame drops its measure first at the same width. */
  @media (min-width: 720px) and (max-width: 1180px) {
    .projects-panel :global(.rate-col),
    .projects-panel :global(.rate-cell) {
      display: none;
    }
  }

  @media (pointer: coarse) {
    /* The only destructive control on a client row; 28px is a miss. */
    .row-menu > summary {
      min-width: 44px;
      min-height: 44px;
    }
    .row-hit {
      min-height: 44px;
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
      margin-bottom: var(--fr-s2);
    }

    /* Phone: the project row stacks into name, client + status, money, timeline,
       actions. The same rule as the invoice ledger; a sideways-scrolling table
       is the one thing a phone must not get. */
    .projects-panel :global(.wrap) {
      overflow-x: visible;
    }
    .projects-panel :global(table),
    .projects-panel :global(table thead),
    .projects-panel :global(table tbody) {
      display: block;
      width: 100%;
    }
    .projects-panel :global(table thead) {
      display: none;
    }
    .projects-panel :global(table tbody tr) {
      display: grid;
      grid-template-columns: minmax(0, 1fr) auto;
      grid-template-areas:
        'name name'
        'client status'
        'price rate'
        'timeline timeline'
        'actions actions';
      column-gap: var(--fr-s4);
      row-gap: var(--fr-s1);
      padding: var(--fr-s4) 0;
    }
    .projects-panel :global(table tbody td) {
      display: block;
      padding: 0;
      border: 0;
    }
    .projects-panel :global(td.project-cell) {
      grid-area: name;
    }
    .projects-panel :global(td.client-cell) {
      grid-area: client;
    }
    .projects-panel :global(td.status-col) {
      grid-area: status;
      text-align: right;
    }
    .projects-panel :global(td.price-cell) {
      grid-area: price;
      text-align: left;
      padding-top: var(--fr-s2);
    }
    .projects-panel :global(td.rate-cell) {
      grid-area: rate;
      text-align: right;
      padding-top: var(--fr-s2);
    }
    .projects-panel :global(td.timeline-cell) {
      grid-area: timeline;
    }
    .projects-panel :global(td.table-actions) {
      grid-area: actions;
      text-align: left;
      margin-top: var(--fr-s1);
    }
  }
</style>
