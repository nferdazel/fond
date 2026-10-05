<script lang="ts">
  import { onMount } from 'svelte';
  import { api, ApiError } from '$lib/api';
  import type { Client, ClientInput } from '$lib/types';

  let clients = $state<Client[]>([]);
  let loading = $state(true);
  let error = $state('');

  // form state
  let editingId = $state<number | null>(null);
  let form = $state<ClientInput>(emptyForm());
  let saving = $state(false);

  function emptyForm(): ClientInput {
    return { name: '', email: '', phone: '', address: '', taxId: '', defaultCurrency: 'IDR', notes: '' };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      clients = await api<Client[]>('/clients');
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
        await api('/clients', { method: 'POST', body: form });
      } else {
        await api(`/clients/${editingId}`, { method: 'PUT', body: form });
      }
      cancel();
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan';
    } finally {
      saving = false;
    }
  }

  async function remove(c: Client) {
    if (!confirm(`Hapus klien "${c.name}"?`)) return;
    error = '';
    try {
      await api(`/clients/${c.id}`, { method: 'DELETE' });
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menghapus';
    }
  }
</script>

<svelte:head>
  <title>Klien · fond</title>
</svelte:head>

<h1>Klien</h1>

{#if error}
  <p class="error">{error}</p>
{/if}

<div class="cols">
  <section>
    {#if loading}
      <p class="note">Memuat…</p>
    {:else if clients.length === 0}
      <p class="note">Belum ada klien.</p>
    {:else}
      <table>
        <thead>
          <tr>
            <th>Nama</th>
            <th>Email</th>
            <th>Mata uang</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {#each clients as c (c.id)}
            <tr class:editing={editingId === c.id}>
              <td>{c.name}</td>
              <td>{c.email ?? '—'}</td>
              <td>{c.defaultCurrency}</td>
              <td class="actions">
                <button onclick={() => startEdit(c)}>Ubah</button>
                <button class="danger" onclick={() => remove(c)}>Hapus</button>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    {/if}
  </section>

  <aside>
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Tambah klien' : 'Ubah klien'}</h2>

      <label>
        Nama
        <input bind:value={form.name} required maxlength="200" />
      </label>
      <label>
        Email
        <input type="email" bind:value={form.email} />
      </label>
      <label>
        Telepon
        <input bind:value={form.phone} />
      </label>
      <label>
        NPWP
        <input bind:value={form.taxId} />
      </label>
      <label>
        Mata uang
        <select bind:value={form.defaultCurrency}>
          <option value="IDR">IDR</option>
          <option value="USD">USD</option>
        </select>
      </label>
      <label>
        Alamat
        <textarea bind:value={form.address} rows="2"></textarea>
      </label>
      <label>
        Catatan
        <textarea bind:value={form.notes} rows="2"></textarea>
      </label>

      <div class="form-actions">
        <button type="submit" disabled={saving}>{saving ? 'Menyimpan…' : 'Simpan'}</button>
        {#if editingId !== null}
          <button type="button" class="ghost" onclick={cancel}>Batal</button>
        {/if}
      </div>
    </form>
  </aside>
</div>

<style>
  h1 {
    font-size: 1.4rem;
    margin: 0 0 1rem;
  }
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
  table {
    width: 100%;
    border-collapse: collapse;
    background: #fff;
    border: 1px solid #e5e5e5;
    border-radius: 8px;
    overflow: hidden;
  }
  th,
  td {
    text-align: left;
    padding: 0.55rem 0.7rem;
    font-size: 0.92rem;
    border-bottom: 1px solid #eee;
  }
  th {
    background: #f7f7f7;
    font-weight: 600;
  }
  tr:last-child td {
    border-bottom: none;
  }
  tr.editing {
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
  label {
    display: flex;
    flex-direction: column;
    gap: 0.25rem;
    font-size: 0.88rem;
    color: #333;
  }
  input,
  select,
  textarea {
    padding: 0.45rem 0.55rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    font-size: 0.92rem;
    font-family: inherit;
  }
  input:focus,
  select:focus,
  textarea:focus {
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
  .error {
    color: #b91c1c;
    background: #fef2f2;
    border: 1px solid #fecaca;
    border-radius: 6px;
    padding: 0.6rem 0.8rem;
  }
</style>
