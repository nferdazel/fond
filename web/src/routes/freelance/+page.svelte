<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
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
      error = e instanceof ApiError ? e.message : 'Gagal memuat data';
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
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan';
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
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menghapus';
    }
  }
</script>

<svelte:head>
  <title>Klien · fond</title>
</svelte:head>

<PageHeader title="Klien" />

<ErrorBanner message={error} />

<div class="cols">
  <section>
    {#if loading}
      <p class="note">Memuat…</p>
    {:else}
      <DataTable empty={clients.length === 0} emptyText="Belum ada klien.">
        {#snippet head()}
          <tr>
            <th>Nama</th>
            <th>Email</th>
            <th>Mata uang</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each clients as c (c.id)}
            <tr class:editing={editingId === c.id}>
              <td>{c.name}</td>
              <td>{c.email ?? '—'}</td>
              <td>{c.defaultCurrency}</td>
              <td class="actions">
                <button onclick={() => startEdit(c)}>Ubah</button>
                <button class="danger" onclick={() => (pendingDelete = c)}>Hapus</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside>
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Tambah klien' : 'Ubah klien'}</h2>

      <FormField label="Nama">
        <input bind:value={form.name} required maxlength="200" />
      </FormField>
      <FormField label="Email">
        <input type="email" bind:value={form.email} />
      </FormField>
      <FormField label="Telepon">
        <input bind:value={form.phone} />
      </FormField>
      <FormField label="NPWP">
        <input bind:value={form.taxId} />
      </FormField>
      <FormField label="Mata uang">
        <select bind:value={form.defaultCurrency}>
          <option value="IDR">IDR</option>
          <option value="USD">USD</option>
        </select>
      </FormField>
      <FormField label="Alamat">
        <textarea bind:value={form.address} rows="2"></textarea>
      </FormField>
      <FormField label="Catatan">
        <textarea bind:value={form.notes} rows="2"></textarea>
      </FormField>

      <div class="form-actions">
        <button type="submit" disabled={saving}>{saving ? 'Menyimpan…' : 'Simpan'}</button>
        {#if editingId !== null}
          <button type="button" class="ghost" onclick={cancel}>Batal</button>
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
  .cols {
    display: grid;
    grid-template-columns: 1fr 20rem;
    gap: 1.5rem;
    align-items: start;
  }
  @media (max-width: 800px) {
    .cols {
      grid-template-columns: 1fr;
    }
  }
  :global(.editing) {
    background: #eef4ff;
  }
  .actions {
    white-space: nowrap;
    text-align: right;
  }
  .actions button {
    margin-left: 0.35rem;
  }
  button {
    padding: 0.3rem 0.65rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    background: #fff;
    font-size: 0.88rem;
    cursor: pointer;
  }
  button:hover {
    border-color: #999;
  }
  button[type='submit'] {
    background: #1a1a1a;
    color: #fff;
    border-color: #1a1a1a;
  }
  button[type='submit']:disabled {
    opacity: 0.6;
  }
  button.danger {
    color: #b91c1c;
    border-color: #e6b8b8;
  }
  button.ghost {
    background: none;
  }
  aside form {
    display: flex;
    flex-direction: column;
    gap: 0.6rem;
    background: #fff;
    padding: 1.1rem;
    border: 1px solid #e5e5e5;
    border-radius: 8px;
  }
  h2 {
    margin: 0 0 0.3rem;
    font-size: 1rem;
  }
  :global(input),
  :global(select),
  :global(textarea) {
    padding: 0.45rem 0.55rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    font-size: 0.92rem;
    font-family: inherit;
  }
  :global(input:focus),
  :global(select:focus),
  :global(textarea:focus) {
    outline: 2px solid #2563eb;
    outline-offset: 1px;
    border-color: #2563eb;
  }
  .form-actions {
    display: flex;
    gap: 0.5rem;
    margin-top: 0.3rem;
  }
  .note {
    color: #777;
  }
</style>
