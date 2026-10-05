<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { projectApi } from '$lib/projects';
  import { clientApi } from '$lib/clients';
  import { t } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, Project, ProjectInput } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';

  let projects = $state<Project[]>([]);
  let clients = $state<Client[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<ProjectInput>(emptyForm());
  let saving = $state(false);

  let pendingDelete = $state<Project | null>(null);

  function emptyForm(): ProjectInput {
    return {
      clientId: null,
      name: '',
      status: 'active',
      hourlyRate: null,
      currency: 'IDR',
      startedAt: null,
      endedAt: null
    };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      [projects, clients] = await Promise.all([projectApi.list(), clientApi.list()]);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  onMount(load);

  function startCreate() {
    editingId = null;
    form = emptyForm();
  }

  function startEdit(p: Project) {
    editingId = p.id;
    form = {
      clientId: p.clientId,
      name: p.name,
      status: p.status,
      hourlyRate: p.hourlyRate,
      currency: p.currency,
      startedAt: p.startedAt,
      endedAt: p.endedAt
    };
  }

  function cancel() {
    editingId = null;
    form = emptyForm();
  }

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    saving = true;
    error = '';
    try {
      const body: ProjectInput = {
        clientId: form.clientId,
        name: form.name,
        status: form.status,
        hourlyRate:
          form.hourlyRate === null || form.hourlyRate === undefined ? null : form.hourlyRate,
        currency: form.currency,
        startedAt: form.startedAt || null,
        endedAt: form.endedAt || null
      };
      if (editingId === null) {
        await projectApi.create(body);
      } else {
        await projectApi.update(editingId, body);
      }
      cancel();
      toast.show(t('common.created'));
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      saving = false;
    }
  }

  async function confirmDelete() {
    const p = pendingDelete;
    pendingDelete = null;
    if (!p) return;
    error = '';
    try {
      await projectApi.remove(p.id);
      toast.show(t('common.deleted'));
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  const statusLabels = $derived<Record<string, string>>({
    active: t('status.active'),
    paused: t('status.paused'),
    done: t('status.done')
  });
</script>

<svelte:head>
  <title>{t('projects.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('projects.eyebrow')} title={t('projects.title')}>
  <button class="primary" onclick={startCreate} disabled={clients.length === 0}>{t('projects.add')}</button>
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && clients.length === 0}
  <p class="hint">{t('projects.needClient')} <a href="/freelance">{t('nav.clients')}</a>.</p>
{/if}

<div class="crud">
  <section>
    {#if loading}
      <p class="loading">Memuat…</p>
    {:else}
      <DataTable empty={projects.length === 0} emptyText={t('projects.empty')}>
        {#snippet head()}
          <tr>
            <th>{t('projects.name')}</th>
            <th>{t('projects.client')}</th>
            <th>{t('projects.status')}</th>
            <th>{t('projects.rate')}</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each projects as p (p.id)}
            <tr class:editing={editingId === p.id}>
              <td>{p.name}</td>
              <td>{p.clientName}</td>
              <td>{statusLabels[p.status] ?? p.status}</td>
              <td>
                {#if p.hourlyRate !== null}
                  {p.currency} {p.hourlyRate.toLocaleString('id-ID')}
                {:else}
                  -
                {/if}
              </td>
              <td class="table-actions">
                <button onclick={() => startEdit(p)}>{t('common.edit')}</button>
                <button class="danger" onclick={() => (pendingDelete = p)}>{t('common.delete')}</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    <form onsubmit={submit}>
      <h2>{editingId === null ? t('projects.new') : t('projects.edit')}</h2>

      <FormField label={t('projects.client')}>
        <select bind:value={form.clientId} required>
          <option value={null} disabled>{t('projects.selectClient')}</option>
          {#each clients as c (c.id)}
            <option value={c.id}>{c.name}</option>
          {/each}
        </select>
      </FormField>
      <FormField label={t('projects.name')}>
        <input bind:value={form.name} required maxlength="200" />
      </FormField>
      <FormField label={t('projects.status')}>
        <select bind:value={form.status}>
          <option value="active">{t('status.active')}</option>
          <option value="paused">{t('status.paused')}</option>
          <option value="done">{t('status.done')}</option>
        </select>
      </FormField>
      <FormField label={t('projects.rate')}>
        <input type="number" min="0" step="1000" bind:value={form.hourlyRate} />
      </FormField>
      <FormField label={t('projects.currency')}>
        <select bind:value={form.currency}>
          <option value="IDR">IDR</option>
          <option value="USD">USD</option>
        </select>
      </FormField>
      <FormField label={t('projects.started')}>
        <input type="date" bind:value={form.startedAt} />
      </FormField>
      <FormField label={t('projects.ended')}>
        <input type="date" bind:value={form.endedAt} />
      </FormField>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving || clients.length === 0}>
          {saving ? t('common.saving') : t('common.save')}
        </button>
        {#if editingId !== null}
          <button type="button" onclick={cancel}>{t('common.cancel')}</button>
        {/if}
      </div>
    </form>
  </aside>
</div>

<ConfirmDialog
  open={pendingDelete !== null}
  title="Hapus project"
  message={`Hapus project "${pendingDelete?.name ?? ''}"?`}
  confirmLabel="Hapus"
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<style>
  .loading {
    color: var(--text-muted);
  }
  .hint {
    color: var(--text-muted);
    margin-bottom: var(--space-4);
  }
</style>
