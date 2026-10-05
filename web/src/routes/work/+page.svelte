<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { timeEntryApi } from '$lib/timeEntries';
  import { t } from '$lib/i18n.svelte';
  import { i18n } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, ClientInput, Project, ProjectInput, TimeEntry, TimeEntryInput } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';
  import Modal from '$components/Modal.svelte';
  import ClientForm from '$components/ClientForm.svelte';
  import ProjectForm from '$components/ProjectForm.svelte';
  import TimeForm from '$components/TimeForm.svelte';

  let clients = $state<Client[]>([]);
  let projects = $state<Project[]>([]);
  let entries = $state<TimeEntry[]>([]);

  let selectedClientId = $state<number | null>(null);
  let selectedProjectId = $state<number | null>(null);

  let loading = $state(true);
  let error = $state('');

  // dialog states
  let clientDialog = $state<{ open: boolean; editing: Client | null }>({ open: false, editing: null });
  let projectDialog = $state<{ open: boolean; editing: Project | null }>({ open: false, editing: null });
  let entryDialog = $state<{ open: boolean; editing: TimeEntry | null }>({ open: false, editing: null });

  let pendingDelete = $state<{ kind: 'client' | 'project' | 'entry'; id: number; name: string } | null>(
    null
  );

  const selectedClient = $derived(clients.find((c) => c.id === selectedClientId) ?? null);
  const selectedProject = $derived(projects.find((p) => p.id === selectedProjectId) ?? null);

  async function loadClients() {
    loading = true;
    error = '';
    try {
      clients = await clientApi.list();
      if (clients.length > 0 && selectedClientId === null) {
        await selectClient(clients[0].id);
      } else if (selectedClientId !== null && !clients.some((c) => c.id === selectedClientId)) {
        selectedClientId = null;
        projects = [];
        entries = [];
      }
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  async function selectClient(id: number) {
    selectedClientId = id;
    selectedProjectId = null;
    entries = [];
    try {
      projects = await projectApi.list(id);
      if (projects.length > 0) await selectProject(projects[0].id);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  async function selectProject(id: number) {
    selectedProjectId = id;
    try {
      entries = await timeEntryApi.list(id);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  onMount(loadClients);

  function fmtDuration(min: number): string {
    const h = Math.floor(min / 60);
    const m = min % 60;
    if (h === 0) return `${m}m`;
    if (m === 0) return `${h}h`;
    return `${h}h ${m}m`;
  }

  function fmtDate(d: string): string {
    return new Date(d + 'T00:00:00').toLocaleDateString(i18n.intlLocale(), {
      day: '2-digit',
      month: 'short',
      year: 'numeric'
    });
  }

  const totalMinutes = $derived(entries.reduce((s, e) => s + e.minutes, 0));

  async function confirmDelete() {
    const d = pendingDelete;
    pendingDelete = null;
    if (!d) return;
    error = '';
    try {
      if (d.kind === 'client') {
        await clientApi.remove(d.id);
        if (selectedClientId === d.id) selectedClientId = null;
        await loadClients();
      } else if (d.kind === 'project') {
        await projectApi.remove(d.id);
        if (selectedProjectId === d.id) selectedProjectId = null;
        if (selectedClientId !== null) await selectClient(selectedClientId);
      } else {
        await timeEntryApi.remove(d.id);
        if (selectedProjectId !== null) await selectProject(selectedProjectId);
      }
      toast.show(t('common.deleted'));
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }
</script>

<svelte:head>
  <title>{t('work.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('work.eyebrow')} title={t('work.title')}>
  <button class="primary" onclick={() => (clientDialog = { open: true, editing: null })}>
    {t('clients.add')}
  </button>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <p class="muted">{t('app.loading')}</p>
{:else}
  <div class="work">
    <!-- Kolom 1: Klien -->
    <aside class="col clients">
      <div class="col-head">
        <span class="eyebrow">{t('clients.title')}</span>
        <span class="count">{clients.length}</span>
      </div>
      {#if clients.length === 0}
        <p class="empty">{t('clients.empty')}</p>
      {:else}
        <ul class="list" role="listbox" aria-label={t('clients.title')}>
          {#each clients as c (c.id)}
            <li>
              <button
                class:active={c.id === selectedClientId}
                aria-selected={c.id === selectedClientId}
                role="option"
                onclick={() => selectClient(c.id)}
              >
                <span class="name">{c.name}</span>
                <span class="meta">{c.defaultCurrency}</span>
              </button>
            </li>
          {/each}
        </ul>
      {/if}
    </aside>

    <!-- Kolom 2: Project -->
    <section class="col projects">
      <div class="col-head">
        <span class="eyebrow">{t('projects.title')}</span>
        {#if selectedClient}
          <span class="who">{selectedClient.name}</span>
        {/if}
      </div>
      {#if !selectedClient}
        <p class="empty">{t('work.pickClient')}</p>
      {:else}
        <div class="col-actions">
          <button class="primary small" onclick={() => (projectDialog = { open: true, editing: null })}>
            {t('projects.add')}
          </button>
          <button class="small ghost" onclick={() => (clientDialog = { open: true, editing: selectedClient })}>
            {t('clients.edit')}
          </button>
          <button
            class="small danger"
            onclick={() =>
              (pendingDelete = { kind: 'client', id: selectedClient.id, name: selectedClient.name })}
          >
            {t('common.delete')}
          </button>
        </div>
        {#if projects.length === 0}
          <p class="empty">{t('projects.empty')}</p>
        {:else}
          <ul class="list" role="listbox" aria-label={t('projects.title')}>
            {#each projects as p (p.id)}
              <li>
                <button
                  class:active={p.id === selectedProjectId}
                  aria-selected={p.id === selectedProjectId}
                  role="option"
                  onclick={() => selectProject(p.id)}
                >
                  <span class="name">{p.name}</span>
                  <span class="meta">{t('status.' + p.status)}</span>
                </button>
              </li>
            {/each}
          </ul>
        {/if}
      {/if}
    </section>

    <!-- Kolom 3: Waktu -->
    <section class="col time">
      <div class="col-head">
        <span class="eyebrow">{t('time.title')}</span>
        {#if selectedProject}
          <span class="who">{selectedProject.name}</span>
        {/if}
      </div>
      {#if !selectedProject}
        <p class="empty">{t('work.pickProject')}</p>
      {:else}
        <div class="col-actions">
          <button class="primary small" onclick={() => (entryDialog = { open: true, editing: null })}>
            {t('time.add')}
          </button>
          <button
            class="small ghost"
            onclick={() => (projectDialog = { open: true, editing: selectedProject })}
          >
            {t('projects.edit')}
          </button>
          <button
            class="small danger"
            onclick={() =>
              (pendingDelete = { kind: 'project', id: selectedProject.id, name: selectedProject.name })}
          >
            {t('common.delete')}
          </button>
          <span class="total">{fmtDuration(totalMinutes)}</span>
        </div>
        {#if entries.length === 0}
          <p class="empty">{t('time.empty')}</p>
        {:else}
          <table class="entries">
            <thead>
              <tr>
                <th>{t('time.date')}</th>
                <th>{t('time.duration')}</th>
                <th>{t('time.description')}</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              {#each entries as e (e.id)}
                <tr>
                  <td>{fmtDate(e.workDate)}</td>
                  <td>
                    {fmtDuration(e.minutes)}
                    {#if !e.billable}<span class="tag">{t('time.notBillable')}</span>{/if}
                  </td>
                  <td class="desc">{e.description ?? '-'}</td>
                  <td class="row-actions">
                    <button class="tiny" onclick={() => (entryDialog = { open: true, editing: e })}>
                      {t('common.edit')}
                    </button>
                    <button
                      class="tiny danger"
                      onclick={() => (pendingDelete = { kind: 'entry', id: e.id, name: '' })}
                    >
                      {t('common.delete')}
                    </button>
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      {/if}
    </section>
  </div>
{/if}

<!-- Dialog: Klien -->
<Modal
  open={clientDialog.open}
  title={clientDialog.editing ? t('clients.edit') : t('clients.new')}
  onClose={() => (clientDialog = { open: false, editing: null })}
>
  <ClientForm
    client={clientDialog.editing}
    onSaved={async () => {
      clientDialog = { open: false, editing: null };
      await loadClients();
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
  />
</Modal>

<!-- Dialog: Project -->
<Modal
  open={projectDialog.open}
  title={projectDialog.editing ? t('projects.edit') : t('projects.new')}
  onClose={() => (projectDialog = { open: false, editing: null })}
>
  <ProjectForm
    project={projectDialog.editing}
    clientId={selectedClientId}
    onSaved={async () => {
      projectDialog = { open: false, editing: null };
      if (selectedClientId !== null) await selectClient(selectedClientId);
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
  />
</Modal>

<!-- Dialog: Waktu -->
<Modal
  open={entryDialog.open}
  title={entryDialog.editing ? t('time.edit') : t('time.new')}
  onClose={() => (entryDialog = { open: false, editing: null })}
>
  <TimeForm
    entry={entryDialog.editing}
    projectId={selectedProjectId}
    onSaved={async () => {
      entryDialog = { open: false, editing: null };
      if (selectedProjectId !== null) await selectProject(selectedProjectId);
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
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
  .work {
    display: grid;
    grid-template-columns: minmax(10rem, 14rem) minmax(10rem, 16rem) 1fr;
    gap: var(--space-3);
    align-items: start;
  }
  @media (max-width: 980px) {
    .work {
      grid-template-columns: 1fr;
    }
  }
  .col {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-3);
    min-height: 12rem;
  }
  .col-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-2);
    margin-bottom: var(--space-3);
  }
  .count,
  .who {
    color: var(--text-muted);
    font-size: 0.8rem;
  }
  .empty {
    color: var(--text-muted);
    font-size: 0.88rem;
  }
  .col-actions {
    display: flex;
    gap: var(--space-2);
    align-items: center;
    margin-bottom: var(--space-3);
    flex-wrap: wrap;
  }
  .total {
    margin-left: auto;
    font-weight: 700;
    font-variant-numeric: tabular-nums;
  }
  .list {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .list button {
    width: 100%;
    justify-content: space-between;
    border: none;
    background: none;
    border-radius: var(--radius-sm);
    padding: 0.5rem 0.6rem;
    text-align: left;
    font-weight: 500;
  }
  .list button:hover {
    background: var(--surface-2);
  }
  .list button.active {
    background: var(--accent);
    color: var(--accent-contrast);
  }
  .list .meta {
    font-size: 0.78rem;
    opacity: 0.7;
  }
  .entries {
    width: 100%;
    border-collapse: collapse;
  }
  .entries th,
  .entries td {
    text-align: left;
    padding: 0.4rem 0.5rem;
    font-size: 0.85rem;
    border-bottom: 1px solid var(--line);
  }
  .entries th {
    font-size: var(--fs-label);
    text-transform: uppercase;
    letter-spacing: 0.05em;
    color: var(--text-muted);
  }
  .desc {
    color: var(--text-muted);
  }
  .row-actions {
    text-align: right;
    white-space: nowrap;
  }
  .tag {
    margin-left: 0.3rem;
    font-size: 0.7rem;
    background: var(--surface-2);
    color: var(--text-muted);
    padding: 0.05rem 0.3rem;
    border-radius: var(--radius-sm);
  }
  .tiny {
    min-height: 26px;
    padding: 0.1rem 0.4rem;
    font-size: 0.78rem;
  }
  .small {
    min-height: 30px;
    padding: 0.2rem 0.55rem;
    font-size: 0.82rem;
  }
  .ghost {
    background: none;
  }
</style>
