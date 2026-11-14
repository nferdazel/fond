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
    // One failed request must not wipe the list that did load (audit H3).
    const [c, p] = await Promise.allSettled([clientApi.list(), projectApi.list()]);
    if (c.status === 'fulfilled') clients = c.value;
    if (p.status === 'fulfilled') projects = p.value;
    const failed = [
      c.status === 'rejected' ? t('work.clientsFailed') : null,
      p.status === 'rejected' ? t('work.projectsFailed') : null
    ].filter(Boolean);
    clientsFailed = c.status === 'rejected';
    projectsFailed = p.status === 'rejected';
    if (failed.length > 0) error = failed.join(' · ');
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
      await load(true);
      toast.show(t('common.deleted'));
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  const statusLabels = $derived<Record<string, string>>({
    active: t('status.active'),
    paused: t('status.paused'),
    done: t('status.done')
  });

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

<PageHeader eyebrow={t('work.eyebrow')} title={t('work.title')}>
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
  <!-- CLIENT SWITCHER BAR: Industrial segmented strip with terracotta active indicator -->
  <section class="switcher-container" aria-label={t('work.clientSwitcher')}>
    <div class="switcher-meta">
      <span class="eyebrow">{t('work.clientSwitcher')}</span>
      {#if selectedClient}
        <div class="selected-client-actions">
          <span class="selected-label">{selectedClient.name}</span>
          <button
            type="button"
            class="mini-btn"
            onclick={() => (clientDialog = { open: true, editing: selectedClient })}
          >
            {t('common.edit')}
          </button>
        </div>
      {/if}
    </div>

    <div class="clients-scroll-wrap">
      <div class="clients-bar" role="tablist">
        <button
          role="tab"
          aria-selected={filterClientId === null}
          class="switcher-tab"
          class:active={filterClientId === null}
          onclick={() => (filterClientId = null)}
        >
          <span class="tab-label">{t('work.all')}</span>
          <span class="tab-count mono">{projects.length}</span>
        </button>

        {#each clients as c (c.id)}
          {@const pCount = projects.filter((p) => p.clientId === c.id).length}
          <button
            role="tab"
            aria-selected={filterClientId === c.id}
            class="switcher-tab"
            class:active={filterClientId === c.id}
            onclick={() => (filterClientId = c.id)}
            ondblclick={() => (clientDialog = { open: true, editing: c })}
            title={`${c.name} (${c.defaultCurrency})`}
          >
            <span class="tab-label">{c.name}</span>
            <span class="tab-curr">{c.defaultCurrency}</span>
            <span class="tab-count mono">{pCount}</span>
          </button>
        {/each}
      </div>
    </div>
  </section>

  <!-- PROJECTS DENSE TABLE -->
  <section class="projects-section">
    <div class="section-header">
      <div class="section-title">
        <h2>{t('projects.title')}</h2>
        <span class="section-count mono">{shown.length}</span>
      </div>
      {#if clients.length > 0}
        <button class="add-project-btn" onclick={startCreateProject}>
          + {t('projects.add')}
        </button>
      {/if}
    </div>

    <DataTable
      empty={shown.length === 0}
      emptyText={projectsFailed ? t('work.projectsFailed') : t('projects.empty')}
      caption={t('projects.title')}
    >
      {#snippet head()}
        <tr>
          <th>{t('projects.name')}</th>
          <th>{t('projects.client')}</th>
          <th>{t('projects.status')}</th>
          <th class="th-right">{t('projects.price')}</th>
          <th class="th-right">{t('work.effectiveRate')}</th>
          <th>{t('work.timeline')}</th>
          <th class="th-right"></th>
        </tr>
      {/snippet}
      {#snippet body()}
        {#each shown as p (p.id)}
          <tr>
            <td class="r-main">
              <span class="project-title">{p.name}</span>
            </td>
            <td class="r-sub">{p.clientName}</td>
            <td>
              <span class="status-stamp stamp-{p.status}">
                {statusLabels[p.status] ?? p.status}
              </span>
            </td>
            <td class="r-num td-right mono">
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
                class="action-btn"
                onclick={() => (projectDialog = { open: true, editing: p })}
                aria-label="{t('common.edit')} {p.name}"
              >
                {t('common.edit')}
              </button>
              <button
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
  </section>

  <!-- CLIENTS DIRECTORY LEDGER -->
  <section class="clients-directory">
    <div class="section-header">
      <div class="section-title">
        <h2>{t('clients.title')}</h2>
        <span class="section-count mono">{clients.length}</span>
      </div>
      <button onclick={() => (clientDialog = { open: true, editing: null })}>
        + {t('clients.add')}
      </button>
    </div>

    {#if clients.length === 0}
      <div class="empty-clients-box">
        <p class="muted">{clientsFailed ? t('work.clientsFailed') : t('clients.empty')}</p>
        {#if !clientsFailed}
          <button class="primary" onclick={() => (clientDialog = { open: true, editing: null })}>
            {t('clients.add')}
          </button>
        {/if}
      </div>
    {:else}
      <div class="client-grid">
        {#each clients as c (c.id)}
          {@const cProjects = projects.filter((p) => p.clientId === c.id)}
          <div class="client-card" class:active-client={filterClientId === c.id}>
            <div class="client-card-top">
              <div class="client-name-group">
                <span class="c-name">{c.name}</span>
                <span class="c-curr-pill">{c.defaultCurrency}</span>
              </div>
              <span class="c-count mono"
                >{cProjects.length} {t('projects.title').toLowerCase()}</span
              >
            </div>

            <div class="client-meta-list">
              {#if c.email}
                <div class="meta-item">
                  <span class="eyebrow meta-k">{t('clients.email')}</span>
                  <span class="meta-v">{c.email}</span>
                </div>
              {/if}
              {#if c.phone}
                <div class="meta-item">
                  <span class="eyebrow meta-k">{t('clients.phone')}</span>
                  <span class="meta-v mono">{c.phone}</span>
                </div>
              {/if}
              {#if c.taxId}
                <div class="meta-item">
                  <span class="eyebrow meta-k">{t('clients.taxId')}</span>
                  <span class="meta-v mono">{c.taxId}</span>
                </div>
              {/if}
            </div>

            <div class="client-card-foot">
              <button
                type="button"
                class="filter-toggle-btn"
                onclick={() => (filterClientId = filterClientId === c.id ? null : c.id)}
              >
                {filterClientId === c.id ? t('work.all') : t('common.open')}
              </button>
              <div class="card-btn-group">
                <button
                  class="action-btn"
                  onclick={() => (clientDialog = { open: true, editing: c })}
                  aria-label="{t('common.edit')} {c.name}"
                >
                  {t('common.edit')}
                </button>
                <button
                  class="action-btn danger"
                  onclick={() => (pendingDelete = { kind: 'client', id: c.id, name: c.name })}
                  aria-label="{t('common.delete')} {c.name}"
                >
                  {t('common.delete')}
                </button>
              </div>
            </div>
          </div>
        {/each}
      </div>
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

  /* Client Switcher Bar */
  .switcher-container {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-3) var(--space-4);
    margin-bottom: var(--space-5);
  }

  .switcher-meta {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: var(--space-2);
  }

  .selected-client-actions {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }

  .selected-label {
    font-size: 0.8rem;
    font-weight: 600;
    color: var(--accent);
  }

  .mini-btn {
    min-height: 26px;
    padding: 0.1rem 0.45rem;
    font-size: 0.72rem;
    background: var(--surface-2);
  }

  .clients-scroll-wrap {
    overflow-x: auto;
    -webkit-overflow-scrolling: touch;
    scrollbar-width: thin;
    padding-bottom: 2px;
  }

  .clients-bar {
    display: flex;
    gap: var(--space-2);
    align-items: center;
    min-width: max-content;
  }

  .switcher-tab {
    display: inline-flex;
    align-items: center;
    gap: 0.45rem;
    min-height: 36px;
    padding: 0.3rem 0.75rem;
    font-size: 0.85rem;
    font-weight: 500;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    background: var(--surface-2);
    color: var(--text);
    cursor: pointer;
    transition:
      border-color var(--motion),
      background-color var(--motion),
      color var(--motion);
  }

  .switcher-tab:hover {
    border-color: var(--accent);
    background: var(--surface);
  }

  .switcher-tab.active {
    background: var(--surface);
    border-color: var(--accent);
    color: var(--accent);
    font-weight: 700;
    box-shadow: 0 0 0 1px var(--accent);
  }

  .tab-curr {
    font-size: 0.68rem;
    font-family: var(--font-mono);
    color: var(--text-muted);
    border: 1px solid var(--line);
    border-radius: 2px;
    padding: 0 0.25rem;
    line-height: 1.2;
  }

  .tab-count {
    font-size: 0.75rem;
    background: color-mix(in srgb, var(--line) 40%, transparent);
    padding: 0.05rem 0.35rem;
    border-radius: var(--radius-sm);
    line-height: 1.2;
  }

  .switcher-tab.active .tab-count {
    background: var(--accent-soft);
    color: var(--accent);
  }

  /* Section Header */
  .section-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin: var(--space-5) 0 var(--space-3);
  }

  .section-title {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }

  .section-title h2 {
    font-size: var(--fs-h2);
    margin: 0;
    font-weight: 700;
  }

  .section-count {
    font-size: 0.75rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0.05rem 0.4rem;
    color: var(--text-muted);
  }

  .add-project-btn {
    min-height: 32px;
    padding: 0.2rem 0.6rem;
    font-size: 0.8rem;
  }

  /* Projects Table Detail */
  .projects-section {
    margin-bottom: var(--space-6);
  }

  .project-title {
    font-weight: 600;
    letter-spacing: -0.01em;
  }

  .r-main {
    font-weight: 600;
  }

  .r-sub {
    color: var(--text-muted);
    font-size: 0.85rem;
  }

  .curr-prefix {
    font-size: 0.72rem;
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
    font-size: 0.8rem;
    white-space: nowrap;
  }

  .th-right,
  .td-right {
    text-align: right;
  }

  /* Status Tags */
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

  .stamp-done {
    border-color: var(--line);
    background: var(--surface-2);
    color: var(--text-muted);
  }

  .table-actions {
    white-space: nowrap;
    text-align: right;
  }

  .action-btn {
    min-height: 28px;
    padding: 0.15rem 0.5rem;
    font-size: 0.78rem;
  }

  /* Client Directory Grid */
  .client-grid {
    display: grid;
    /* minmax(0, 1fr): a long client name must not set the track's min-content
       width, which used to push the whole page to 688px at 360px. */
    grid-template-columns: repeat(auto-fill, minmax(min(18rem, 100%), 1fr));
    gap: var(--space-4);
  }

  .client-card {
    min-width: 0;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    transition:
      border-color var(--motion),
      box-shadow var(--motion);
  }

  .client-card:hover {
    border-color: color-mix(in srgb, var(--accent) 40%, var(--line));
  }

  .client-card.active-client {
    border-color: var(--accent);
    box-shadow: 0 0 0 1px var(--accent);
  }

  .client-card-top {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .client-name-group {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-width: 0;
  }

  .c-name {
    font-weight: 700;
    font-size: 1rem;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .c-curr-pill {
    font-size: 0.68rem;
    font-family: var(--font-mono);
    border: 1px solid var(--line);
    border-radius: 2px;
    padding: 0.05rem 0.3rem;
    color: var(--text-muted);
  }

  .c-count {
    font-size: 0.75rem;
    color: var(--text-muted);
    white-space: nowrap;
  }

  .client-meta-list {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    font-size: 0.85rem;
  }

  .meta-item {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
  }

  .meta-k {
    font-size: 0.68rem;
    color: var(--text-muted);
  }

  .meta-v {
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .client-card-foot {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-top: var(--space-2);
    border-top: 1px solid var(--line);
    margin-top: auto;
  }

  .filter-toggle-btn {
    min-height: 28px;
    padding: 0.15rem 0.5rem;
    font-size: 0.78rem;
    background: var(--surface-2);
  }

  .card-btn-group {
    display: flex;
    gap: var(--space-1);
  }

  .empty-clients-box {
    background: var(--surface);
    border: 1px dashed var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-5);
    text-align: center;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: var(--space-3);
  }

  /* Responsive & Touch Screen (<640px and <400px) */
  @media (pointer: coarse) {
    .switcher-tab {
      min-height: 44px;
      padding: 0.4rem 0.9rem;
    }
    .action-btn,
    .mini-btn,
    .filter-toggle-btn {
      min-height: 44px;
      min-width: 44px;
      padding: 0.4rem 0.75rem;
    }
    .add-project-btn {
      min-height: 44px;
    }
  }

  @media (max-width: 640px) {
    .switcher-container {
      padding: var(--space-3);
    }
    .client-grid {
      grid-template-columns: minmax(0, 1fr);
    }
  }

  @media (max-width: 400px) {
    .section-header {
      flex-direction: column;
      align-items: flex-start;
      gap: var(--space-2);
    }
    .client-card {
      padding: var(--space-3);
    }
  }
</style>
