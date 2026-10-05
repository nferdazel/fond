<script lang="ts">
  import { onMount } from 'svelte';
  import { api, ApiError } from '$lib/api';
  import type { Client, Project, ProjectInput } from '$lib/types';

  let projects = $state<Project[]>([]);
  let clients = $state<Client[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<ProjectInput>(emptyForm());
  let saving = $state(false);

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
      [projects, clients] = await Promise.all([
        api<Project[]>('/projects'),
        api<Client[]>('/clients')
      ]);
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
      const body = {
        clientId: form.clientId,
        name: form.name,
        status: form.status,
        hourlyRate: form.hourlyRate === null || form.hourlyRate === undefined ? null : form.hourlyRate,
        currency: form.currency,
        startedAt: form.startedAt || null,
        endedAt: form.endedAt || null
      };
      if (editingId === null) {
        await api('/projects', { method: 'POST', body });
      } else {
        await api(`/projects/${editingId}`, { method: 'PUT', body });
      }
      cancel();
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan';
    } finally {
      saving = false;
    }
  }

  async function remove(p: Project) {
    if (!confirm(`Hapus project "${p.name}"?`)) return;
    error = '';
    try {
      await api(`/projects/${p.id}`, { method: 'DELETE' });
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menghapus';
    }
  }

  const statusLabels: Record<string, string> = {
    active: 'Aktif',
    paused: 'Jeda',
    done: 'Selesai'
  };
</script>

<svelte:head>
  <title>Project · fond</title>
</svelte:head>

<h1>Project</h1>

{#if error}
  <p class="error">{error}</p>
{/if}

<div class="cols">
  <section>
    {#if loading}
      <p class="note">Memuat…</p>
    {:else if projects.length === 0}
      <p class="note">Belum ada project.</p>
    {:else}
      <table>
        <thead>
          <tr>
            <th>Nama</th>
            <th>Klien</th>
            <th>Status</th>
            <th>Tarif/jam</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {#each projects as p (p.id)}
            <tr class:editing={editingId === p.id}>
              <td>{p.name}</td>
              <td>{p.clientName}</td>
              <td>{statusLabels[p.status] ?? p.status}</td>
              <td>
                {#if p.hourlyRate !== null}
                  {p.currency} {p.hourlyRate.toLocaleString('id-ID')}
                {:else}
                  —
                {/if}
              </td>
              <td class="actions">
                <button onclick={() => startEdit(p)}>Ubah</button>
                <button class="danger" onclick={() => remove(p)}>Hapus</button>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    {/if}
  </section>

  <aside>
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Tambah project' : 'Ubah project'}</h2>

      {#if clients.length === 0}
        <p class="note">Buat klien dulu di halaman Freelance.</p>
      {/if}

      <label>
        Klien
        <select bind:value={form.clientId} required>
          <option value={null} disabled>Pilih klien…</option>
          {#each clients as c (c.id)}
            <option value={c.id}>{c.name}</option>
          {/each}
        </select>
      </label>
      <label>
        Nama project
        <input bind:value={form.name} required maxlength="200" />
      </label>
      <label>
        Status
        <select bind:value={form.status}>
          <option value="active">Aktif</option>
          <option value="paused">Jeda</option>
          <option value="done">Selesai</option>
        </select>
      </label>
      <label>
        Tarif per jam
        <input type="number" min="0" step="1000" bind:value={form.hourlyRate} />
      </label>
      <label>
        Mata uang
        <select bind:value={form.currency}>
          <option value="IDR">IDR</option>
          <option value="USD">USD</option>
        </select>
      </label>
      <label>
        Mulai
        <input type="date" bind:value={form.startedAt} />
      </label>
      <label>
        Selesai
        <input type="date" bind:value={form.endedAt} />
      </label>

      <div class="form-actions">
        <button type="submit" disabled={saving || clients.length === 0}>
          {saving ? 'Menyimpan…' : 'Simpan'}
        </button>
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
  select {
    padding: 0.45rem 0.55rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    font-size: 0.92rem;
    font-family: inherit;
  }
  input:focus,
  select:focus {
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
