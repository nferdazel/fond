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

  async function load(quiet = false) {
    if (!quiet && clients.length === 0 && projects.length === 0) {
      loading = true;
    }
    error = '';
    try {
      const [c, p] = await Promise.all([clientApi.list(), projectApi.list()]);
      clients = c;
      projects = p;
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  onMount(() => {
    load(cachedClients !== undefined || cachedProjects !== undefined);
  });

  const shown = $derived(
    filterClientId === null ? projects : projects.filter((p) => p.clientId === filterClientId)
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
    const s = p.startedAt ?? '?';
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
  <p class="muted">{t('app.loading')}</p>
{:else}
  <div class="clients-bar">
    <button class:active={filterClientId === null} onclick={() => (filterClientId = null)}>
      {t('work.all')} <span class="n">{projects.length}</span>
    </button>
    {#each clients as c (c.id)}
      <button
        class:active={filterClientId === c.id}
        onclick={() => (filterClientId = c.id)}
        ondblclick={() => (clientDialog = { open: true, editing: c })}
        title={t('clients.edit')}
      >
        {c.name}
        <span class="n">{projects.filter((p) => p.clientId === c.id).length}</span>
      </button>
    {/each}
  </div>

  <DataTable
    empty={shown.length === 0}
    emptyText={t('projects.empty')}
    caption={t('projects.title')}
  >
    {#snippet head()}
      <tr>
        <th>{t('projects.name')}</th>
        <th>{t('projects.client')}</th>
        <th>{t('projects.status')}</th>
        <th>{t('projects.price')}</th>
        <th>{t('projects.rate')}</th>
        <th>{t('projects.dates')}</th>
        <th></th>
      </tr>
    {/snippet}
    {#snippet body()}
      {#each shown as p (p.id)}
        <tr>
          <td class="r-main">{p.name}</td>
          <td class="r-sub">{p.clientName}</td>
          <td>{statusLabels[p.status] ?? p.status}</td>
          <td class="r-num">
            {#if p.price !== null}{p.currency}
              {p.price.toLocaleString(i18n.intlLocale())}{:else}-{/if}
          </td>
          <td class="r-num">{derivedRate(p)}</td>
          <td class="r-sub">{dateRange(p)}</td>
          <td class="table-actions">
            <button onclick={() => (projectDialog = { open: true, editing: p })}>
              {t('common.edit')}
            </button>
            <button
              class="danger"
              onclick={() => (pendingDelete = { kind: 'project', id: p.id, name: p.name })}
            >
              {t('common.delete')}
            </button>
          </td>
        </tr>
      {/each}
    {/snippet}
  </DataTable>

  <h2>{t('clients.title')}</h2>
  <ul class="client-list">
    {#each clients as c (c.id)}
      <li>
        <span class="c-name">{c.name}</span>
        <span class="c-meta"
          >{c.defaultCurrency}{#if c.email}
            · {c.email}{/if}</span
        >
        <span class="c-actions">
          <button class="tiny" onclick={() => (clientDialog = { open: true, editing: c })}>
            {t('common.edit')}
          </button>
          <button
            class="tiny danger"
            onclick={() => (pendingDelete = { kind: 'client', id: c.id, name: c.name })}
          >
            {t('common.delete')}
          </button>
        </span>
      </li>
    {/each}
  </ul>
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
  .clients-bar {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2);
    margin-bottom: var(--space-4);
  }
  .clients-bar button {
    min-height: 30px;
    padding: 0.25rem 0.6rem;
    font-size: 0.85rem;
    border-radius: var(--radius-sm);
  }
  .clients-bar button.active {
    background: var(--accent);
    color: var(--accent-contrast);
    border-color: var(--accent);
  }
  .clients-bar .n {
    margin-left: 0.35rem;
    font-size: 0.75rem;
    opacity: 0.75;
  }
  .r-main {
    font-weight: 600;
  }
  .r-sub {
    color: var(--text-muted);
  }
  .r-num {
    font-variant-numeric: tabular-nums;
  }
  h2 {
    font-size: var(--fs-h2);
    margin: var(--space-5) 0 var(--space-3);
  }
  .client-list {
    list-style: none;
    margin: 0;
    padding: 0;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
  }
  .client-list li {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    padding: 0.55rem 0.8rem;
    border-bottom: 1px solid var(--line);
  }
  .client-list li:last-child {
    border-bottom: none;
  }
  .c-name {
    font-weight: 600;
  }
  .c-meta {
    color: var(--text-muted);
    font-size: 0.85rem;
  }
  .c-actions {
    margin-left: auto;
    display: flex;
    gap: var(--space-1);
  }
  .tiny {
    min-height: 26px;
    padding: 0.1rem 0.4rem;
    font-size: 0.78rem;
  }
</style>
