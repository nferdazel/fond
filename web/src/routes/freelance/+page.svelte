<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { t } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Client, ClientInput } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';

  let clients = $state<Client[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<ClientInput>(emptyForm());
  let saving = $state(false);

  let pendingDelete = $state<Client | null>(null);

  function emptyForm(): ClientInput {
    return { name: '', email: '', phone: '', address: '', taxId: '', defaultCurrency: 'IDR', notes: '' };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      clients = await clientApi.list();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('common.empty');
    } finally {
      loading = false;
    }
  }

  onMount(load);

  function startCreate() {
    editingId = null;
    form = emptyForm();
  }

  function startEdit(c: Client) {
    editingId = c.id;
    form = {
      name: c.name,
      email: c.email ?? '',
      phone: c.phone ?? '',
      address: c.address ?? '',
      taxId: c.taxId ?? '',
      defaultCurrency: c.defaultCurrency,
      notes: c.notes ?? ''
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
      if (editingId === null) {
        await clientApi.create(form);
      } else {
        await clientApi.update(editingId, form);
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
    const c = pendingDelete;
    pendingDelete = null;
    if (!c) return;
    error = '';
    try {
      await clientApi.remove(c.id);
      toast.show(t('common.deleted'));
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }
</script>

<svelte:head>
  <title>{t('clients.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('clients.eyebrow')} title={t('clients.title')}>
  <button class="primary" onclick={startCreate}>{t('clients.add')}</button>
</PageHeader>

<ErrorBanner message={error} />

<div class="crud">
  <section>
    {#if loading}
      <p class="loading">Memuat…</p>
    {:else}
      <DataTable empty={clients.length === 0} emptyText={t('clients.empty')}>
        {#snippet head()}
          <tr>
            <th>{t('clients.name')}</th>
            <th>{t('clients.email')}</th>
            <th>{t('clients.currency')}</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each clients as c (c.id)}
            <tr class:editing={editingId === c.id}>
              <td>{c.name}</td>
              <td>{c.email ?? '-'}</td>
              <td>{c.defaultCurrency}</td>
              <td class="table-actions">
                <button onclick={() => startEdit(c)}>{t('common.edit')}</button>
                <button class="danger" onclick={() => (pendingDelete = c)}>{t('common.delete')}</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    <form onsubmit={submit}>
      <h2>{editingId === null ? t('clients.new') : t('clients.edit')}</h2>

      <FormField label={t('clients.name')}>
        <input bind:value={form.name} required maxlength="200" />
      </FormField>
      <FormField label={t('clients.email')}>
        <input type="email" bind:value={form.email} />
      </FormField>
      <FormField label={t('clients.phone')}>
        <input bind:value={form.phone} />
      </FormField>
      <FormField label={t('clients.taxId')}>
        <input bind:value={form.taxId} />
      </FormField>
      <FormField label={t('clients.currency')}>
        <select bind:value={form.defaultCurrency}>
          <option value="IDR">IDR</option>
          <option value="USD">USD</option>
        </select>
      </FormField>
      <FormField label={t('clients.address')}>
        <textarea bind:value={form.address} rows="2"></textarea>
      </FormField>
      <FormField label={t('clients.notes')}>
        <textarea bind:value={form.notes} rows="2"></textarea>
      </FormField>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving}>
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
  title="Hapus klien"
  message={`Hapus klien "${pendingDelete?.name ?? ''}"?`}
  confirmLabel="Hapus"
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<style>
  .loading {
    color: var(--text-muted);
  }
</style>
