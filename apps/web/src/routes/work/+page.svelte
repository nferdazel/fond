<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { t } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, Project } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';
  import Modal from '$components/Modal.svelte';
  import ClientForm from '$components/ClientForm.svelte';
  import ProjectForm from '$components/ProjectForm.svelte';

  let clients = $state<Client[]>([]);
  let projects = $state<Project[]>([]);
  let selectedClientId = $state<number | null>(null);
  let loading = $state(true);
  let error = $state('');

  let clientDialog = $state<{ open: boolean; editing: Client | null }>({ open: false, editing: null });
  let projectDialog = $state<{ open: boolean; editing: Project | null }>({ open: false, editing: null });

  let pendingDelete = $state<{ kind: 'client' | 'project'; id: number; name: string } | null>(null);

  const selectedClient = $derived(clients.find((c) => c.id === selectedClientId) ?? null);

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
      }
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  async function selectClient(id: number) {
    selectedClientId = id;
    try {
      projects = await projectApi.list(id);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  async function reloadProjects() {
    if (selectedClientId !== null) await selectClient(selectedClientId);
  }

  onMount(loadClients);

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
      } else {
        await projectApi.remove(d.id);
        await reloadProjects();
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

    <section class="col projects">
      <div class="col-head">
        <span class="eyebrow">{t('projects.title')}</span>
        {#if selectedClient}<span class="who">{selectedClient.name}</span>{/if}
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
          <ul class="list">
            {#each projects as p (p.id)}
              <li class="project-row">
                <span class="pname">{p.name}</span>
                <span class="pmeta">
                  {t('status.' + p.status)}
                  {#if p.hourlyRate !== null}
                    · {p.currency} {p.hourlyRate.toLocaleString()}
                  {/if}
                </span>
                <span class="pactions">
                  <button class="tiny" onclick={() => (projectDialog = { open: true, editing: p })}>
                    {t('common.edit')}
                  </button>
                  <button
                    class="tiny danger"
                    onclick={() =>
                      (pendingDelete = { kind: 'project', id: p.id, name: p.name })}
                  >
                    {t('common.delete')}
                  </button>
                </span>
              </li>
            {/each}
          </ul>
        {/if}
      {/if}
    </section>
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
      await loadClients();
      toast.show(t('common.created'));
    }}
    onError={(m) => (error = m)}
  />
</Modal>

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
      await reloadProjects();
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
    grid-template-columns: minmax(12rem, 18rem) 1fr;
    gap: var(--space-3);
    align-items: start;
  }
  @media (max-width: 760px) {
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
  .project-row {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    padding: 0.5rem 0.6rem;
    border-bottom: 1px solid var(--line);
  }
  .project-row:last-child {
    border-bottom: none;
  }
  .pname {
    font-weight: 600;
  }
  .pmeta {
    color: var(--text-muted);
    font-size: 0.82rem;
  }
  .pactions {
    margin-left: auto;
    display: flex;
    gap: var(--space-1);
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
