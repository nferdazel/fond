<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { t, i18n } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, Project } from '$lib/types';
  import { amount, dateTime } from '$lib/format';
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
  // So does the first read while it is still in flight: "0 projects" would be a
  // fact the page does not have yet.
  const projectsKnown = $derived(cachedProjects !== undefined || (!loading && !projectsFailed));
  const clientsKnown = $derived(cachedClients !== undefined || (!loading && !clientsFailed));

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

  function derivedRate(p: Project): string {
    const price = Number(p.price) || 0;
    const hours = Number(p.hours) || 0;
    if (price <= 0 || hours <= 0) return '';
    return `${Math.round(price / hours).toLocaleString(i18n.intlLocale())}/${t('projects.hourShort')}`;
  }

  /**
   * The frame writes dates as a phrase, not as an interval: "since 2 Nov" while
   * the work runs, "from 20 Nov" when the start is planned, and both ends once
   * the project has finished. An arrow would make the reader decode the row.
   */
  function dateRange(p: Project): string {
    if (!p.startedAt && !p.endedAt) return '';
    if (p.startedAt && p.endedAt) {
      return t('work.dateTo', { from: dateTime(p.startedAt), to: dateTime(p.endedAt) });
    }
    if (p.startedAt) {
      const verb = p.status === 'planned' ? 'work.dateFrom' : 'work.dateSince';
      return t(verb, { date: dateTime(p.startedAt) });
    }
    return t('work.dateUntil', { date: dateTime(p.endedAt) });
  }
</script>

<svelte:head>
  <title>{t('work.title')} · fond</title>
</svelte:head>

<h1 class="sr">{t('work.title')}</h1>

<div class="page">
  <span><b>{t('work.title')}</b></span>
  <div class="page__end">
    {#if clientsKnown || projectsKnown}
      <span>
        {clientsKnown ? clients.length : '—'}
        {t('overview.clients')}
        ·
        {projectsKnown ? shown.length : '—'}
        {t('overview.projects').toLowerCase()}
      </span>
    {/if}<button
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
  <!-- The skeleton has the shape of the answer: index and register, not one bar. -->
  <div class="band work-band" aria-busy="true">
    <section class="panel c4">
      <div class="ph"><span class="lab">{t('clients.title')}</span></div>
      <div class="skeleton tall" aria-hidden="true"></div>
      <div class="skeleton short" aria-hidden="true"></div>
    </section>
    <section class="panel c8">
      <div class="ph"><span class="lab">{t('projects.title')}</span></div>
      <div class="skeleton tall" aria-hidden="true"></div>
      <div class="skeleton short" aria-hidden="true"></div>
    </section>
  </div>
{:else}
  <div class="band work-band">
    <!-- CLIENTS AS AN INDEX: one ruled row per client, the row is the filter -->
    <section class="panel c4 clients-panel" aria-labelledby="clients-heading">
      <div class="ph">
        <span class="lab" id="clients-heading">{t('clients.title')}</span>
        <span class="meta">{loading || !clientsKnown ? '—' : clients.length}</span>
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
          <button type="button" onclick={() => (clientDialog = { open: true, editing: null })}>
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
              <span class="row-name">{t('work.all')}</span>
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
                <span class="row-name">{c.name}</span>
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
                <details class="rowmenu">
                  <summary aria-label="{t('common.more')} {c.name}">⋯</summary>
                  <div class="rowmenu-panel">
                    <button
                      type="button"
                      class="rowmenu-item danger"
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

    <!-- PROJECTS AS A REGISTER: name and its dates, client, state word, money -->
    <section class="panel c8 projects-panel" aria-labelledby="projects-heading">
      <div class="ph">
        <span class="lab" id="projects-heading">{t('projects.title')}</span>
        <span class="meta">
          {#if filterClientId !== null}
            {clients.find((c) => c.id === filterClientId)?.name ?? ''} ·
          {/if}
          {projectsKnown ? shown.length : '—'}
        </span>
      </div>

      {#if projectsFailed}
        <p class="state-line">
          <b>{t('work.projectsFailed')}</b>
          <button type="button" onclick={() => load(true)}>{t('common.reload')}</button>
        </p>
      {/if}

      {#if projectsFailed && shown.length === 0}
        <!-- The error line above is the only message; the empty box would repeat it. -->
      {:else if shown.length === 0}
        <div class="state-line">
          <p><b>{t('projects.empty')}</b></p>
          <p>{t('projects.emptyHint')}</p>
          <button type="button" onclick={startCreateProject} disabled={clients.length === 0}>
            {t('projects.add')}
          </button>
        </div>
      {:else}
        <div class="table-wrap">
          <table>
            <caption class="sr">{t('projects.title')}</caption>
            <thead>
              <tr>
                <th scope="col">{t('projects.name')}</th>
                <th scope="col">{t('projects.client')}</th>
                <th scope="col" class="status-col">{t('projects.status')}</th>
                <th scope="col" class="th-right">{t('projects.price')}</th>
                <th scope="col" class="th-right"><span class="sr">{t('common.more')}</span></th>
              </tr>
            </thead>
            <tbody>
              {#each shown as p (p.id)}
                <tr>
                  <td class="project-cell">
                    <span class="project-title">{p.name}</span>
                    {#if dateRange(p)}
                      <span class="cell-secondary-line">{dateRange(p)}</span>
                    {/if}
                  </td>
                  <td class="cell-secondary">{p.clientName}</td>
                  <td class="status-col"><StatusMark status={p.status} /></td>
                  <td class="price-cell">
                    {#if p.price !== null}
                      <span class="amount-line">
                        <span class="curr-prefix">{p.currency}</span>{amount(
                          Number(p.price),
                          p.currency
                        )}
                      </span>
                    {:else}
                      <span class="muted">—</span>
                    {/if}
                    {#if derivedRate(p)}
                      <span class="cell-secondary-line right">{derivedRate(p)}</span>
                    {/if}
                  </td>
                  <td class="table-actions">
                    <button
                      type="button"
                      class="act"
                      onclick={() => (projectDialog = { open: true, editing: p })}
                      aria-label="{t('common.edit')} {p.name}"
                    >
                      {t('common.edit')}
                    </button>
                    <details class="rowmenu">
                      <summary aria-label="{t('common.more')} {p.name}">⋯</summary>
                      <div class="rowmenu-panel">
                        <button
                          type="button"
                          class="rowmenu-item danger"
                          onclick={() =>
                            (pendingDelete = { kind: 'project', id: p.id, name: p.name })}
                        >
                          {t('common.delete')}
                        </button>
                      </div>
                    </details>
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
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
  /* Clients and projects share one band: the index on the left is the filter,
     the register on the right is the answer. Below 1280 they stack, because an
     eight-column panel can no longer hold a project name on one line. */
  @media (max-width: 1280px) {
    .panel.clients-panel,
    .panel.projects-panel {
      grid-column: span 12;
    }
    .work-band {
      row-gap: var(--fr-s6);
    }
  }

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

  /* The selected row is the screen's state. It takes ink weight, not a second
     filled surface: the frame keeps its one fill for an open incident. */
  .index-row.active .row-name {
    font-weight: 600;
  }

  .index-row.active .row-meta {
    color: var(--fr-ink);
  }

  .row-hit {
    flex: 1 1 auto;
    min-width: 0;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    justify-content: center;
    gap: 1px;
    padding-block: var(--fr-s3);
    text-align: left;
    font-weight: 400;
    color: var(--fr-ink);
  }

  .row-name {
    display: block;
    font-size: var(--fr-t-body);
    line-height: 1.3;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-meta,
  .row-contact {
    display: block;
    font-size: var(--fr-t-label);
    font-variant-numeric: tabular-nums;
    color: var(--fr-muted);
    line-height: 1.35;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .row-actions {
    flex: 0 0 auto;
    display: flex;
    align-items: center;
    gap: var(--fr-s3);
  }

  /* Projects: a register with a money column, not a spreadsheet. The dates and
     the derived rate ride under the name and under the price, so the sheet
     carries five facts in three columns. */
  .table-wrap {
    overflow-x: auto;
    -webkit-overflow-scrolling: touch;
  }

  .projects-panel table {
    width: 100%;
    border-collapse: collapse;
  }

  .projects-panel th,
  .projects-panel td {
    text-align: left;
    padding: 0 var(--fr-s4) 0 0;
    vertical-align: baseline;
  }

  .projects-panel th:last-child,
  .projects-panel td:last-child {
    padding-right: 0;
  }

  .projects-panel th {
    font-size: var(--fr-t-label);
    font-weight: 500;
    color: var(--fr-muted);
    padding-bottom: var(--fr-s2);
    border-bottom: 1px solid var(--fr-ink);
    white-space: nowrap;
  }

  /* The name is the longest string and the one the eye starts on, so it takes
     the first third; the client takes the room that is left. */
  .projects-panel th:first-child {
    width: 34%;
  }

  .projects-panel th:nth-child(2) {
    width: 26%;
  }

  .projects-panel td {
    padding-block: var(--fr-s3);
    border-bottom: 1px solid var(--fr-grey);
    font-size: var(--fr-t-body);
    color: var(--fr-ink);
  }

  .projects-panel tbody tr:last-child td {
    border-bottom: 0;
  }

  .project-title {
    display: block;
    font-weight: 600;
    line-height: 1.3;
  }

  .cell-secondary,
  .cell-secondary-line {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    line-height: 1.35;
  }

  /* The client is a secondary fact on the project row, not a second title. */
  .projects-panel td.cell-secondary {
    font-size: var(--fr-t-label);
  }

  .cell-secondary-line {
    display: block;
    margin-top: 1px;
    font-variant-numeric: tabular-nums;
  }

  .cell-secondary-line.right {
    text-align: right;
  }

  .status-col {
    width: 7.5rem;
    white-space: nowrap;
  }

  .th-right {
    text-align: right;
  }

  .price-cell {
    text-align: right;
    white-space: nowrap;
  }

  .amount-line {
    display: block;
    font-variant-numeric: tabular-nums;
  }

  .curr-prefix {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    margin-right: 0.25em;
  }

  .table-actions {
    text-align: right;
    white-space: nowrap;
  }

  .table-actions .rowmenu {
    display: inline-block;
    vertical-align: middle;
  }

  .table-actions .act + .rowmenu {
    margin-left: var(--fr-s3);
  }

  @media (pointer: coarse) {
    /* The whole client row is the filter control. */
    .row-hit {
      min-height: 44px;
      justify-content: center;
    }
  }

  @media (max-width: 719px) {
    /* Phone: the project row stacks into name, client + status, money,
       timeline, actions. A sideways-scrolling table is the one thing a phone
       must not get. */
    .table-wrap {
      overflow-x: visible;
    }

    .projects-panel table,
    .projects-panel thead,
    .projects-panel tbody {
      display: block;
      width: 100%;
    }

    .projects-panel thead {
      display: none;
    }

    .projects-panel tbody tr {
      display: grid;
      grid-template-columns: minmax(0, 1fr) auto;
      grid-template-areas:
        'name status'
        'client client'
        'price price'
        'actions actions';
      column-gap: var(--fr-s4);
      row-gap: var(--fr-s1);
      padding: var(--fr-s4) 0;
      border-bottom: 1px solid var(--fr-grey);
    }

    .projects-panel tbody tr:last-child {
      border-bottom: 0;
    }

    .projects-panel tbody td {
      display: block;
      padding: 0;
      border: 0;
    }

    .projects-panel td.project-cell {
      grid-area: name;
    }

    .projects-panel td.cell-secondary {
      grid-area: client;
    }

    .projects-panel td.status-col {
      grid-area: status;
      text-align: right;
    }

    .projects-panel td.price-cell {
      grid-area: price;
      text-align: left;
      padding-top: var(--fr-s1);
    }

    .projects-panel td.price-cell .cell-secondary-line.right {
      text-align: left;
    }

    .projects-panel td.table-actions {
      grid-area: actions;
      text-align: left;
      margin-top: var(--fr-s1);
    }
  }
</style>
