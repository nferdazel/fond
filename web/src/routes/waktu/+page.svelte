<script lang="ts">
  import { onMount } from 'svelte';
  import { api, ApiError } from '$lib/api';
  import type { Project, TimeEntry, TimeEntryInput } from '$lib/types';

  let entries = $state<TimeEntry[]>([]);
  let projects = $state<Project[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<TimeEntryInput>(emptyForm());
  let hours = $state<string>('');       // input jam (desimal)
  let saving = $state(false);

  function emptyForm(): TimeEntryInput {
    return {
      projectId: null,
      workDate: today(),
      minutes: 0,
      description: '',
      billable: true
    };
  }

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  async function load() {
    loading = true;
    error = '';
    try {
      [entries, projects] = await Promise.all([
        api<TimeEntry[]>('/time-entries'),
        api<Project[]>('/projects')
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
    hours = '';
  }

  function startEdit(t: TimeEntry) {
    editingId = t.id;
    form = {
      projectId: t.projectId,
      workDate: t.workDate,
      minutes: t.minutes,
      description: t.description ?? '',
      billable: t.billable
    };
    hours = minutesToHours(t.minutes);
  }

  function cancel() {
    editingId = null;
    form = emptyForm();
    hours = '';
  }

  function minutesToHours(min: number): string {
    const h = min / 60;
    // buang nol di belakang koma
    return String(Math.round(h * 100) / 100);
  }

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    error = '';

    const mins = Math.round((parseFloat(hours) || 0) * 60);
    if (mins <= 0) {
      error = 'Durasi harus lebih dari 0.';
      return;
    }

    saving = true;
    try {
      const body = { ...form, minutes: mins, description: form.description || undefined };
      if (editingId === null) {
        await api('/time-entries', { method: 'POST', body });
      } else {
        await api(`/time-entries/${editingId}`, { method: 'PUT', body });
      }
      cancel();
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan';
    } finally {
      saving = false;
    }
  }

  async function remove(t: TimeEntry) {
    if (!confirm('Hapus catatan jam ini?')) return;
    error = '';
    try {
      await api(`/time-entries/${t.id}`, { method: 'DELETE' });
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menghapus';
    }
  }

  function fmtDuration(min: number): string {
    const h = Math.floor(min / 60);
    const m = min % 60;
    if (h === 0) return `${m}m`;
    if (m === 0) return `${h}j`;
    return `${h}j ${m}m`;
  }

  function fmtDate(d: string): string {
    const dt = new Date(d + 'T00:00:00');
    return dt.toLocaleDateString('id-ID', { day: '2-digit', month: 'short', year: 'numeric' });
  }
</script>

<svelte:head>
  <title>Waktu · fond</title>
</svelte:head>

<h1>Catatan Waktu</h1>

{#if error}
  <p class="error">{error}</p>
{/if}

<div class="cols">
  <section>
    {#if loading}
      <p class="note">Memuat…</p>
    {:else if entries.length === 0}
      <p class="note">Belum ada catatan waktu.</p>
    {:else}
      <table>
        <thead>
          <tr>
            <th>Tanggal</th>
            <th>Project</th>
            <th>Durasi</th>
            <th>Keterangan</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {#each entries as t (t.id)}
            <tr class:editing={editingId === t.id}>
              <td>{fmtDate(t.workDate)}</td>
              <td>{t.projectName}</td>
              <td>
                {fmtDuration(t.minutes)}
                {#if !t.billable}<span class="tag">non-tagihan</span>{/if}
              </td>
              <td class="desc">{t.description ?? '—'}</td>
              <td class="actions">
                <button onclick={() => startEdit(t)}>Ubah</button>
                <button class="danger" onclick={() => remove(t)}>Hapus</button>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    {/if}
  </section>

  <aside>
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Tambah catatan' : 'Ubah catatan'}</h2>

      {#if projects.length === 0}
        <p class="note">Buat project dulu di halaman Project.</p>
      {/if}

      <label>
        Project
        <select bind:value={form.projectId} required>
          <option value={null} disabled>Pilih project…</option>
          {#each projects as p (p.id)}
            <option value={p.id}>{p.name}</option>
          {/each}
        </select>
      </label>
      <label>
        Tanggal
        <input type="date" bind:value={form.workDate} required />
      </label>
      <label>
        Durasi (jam)
        <input type="number" min="0" step="0.25" bind:value={hours} required />
      </label>
      <label>
        Keterangan
        <input bind:value={form.description} maxlength="500" />
      </label>
      <label class="checkbox">
        <input type="checkbox" bind:checked={form.billable} />
        Ditagihkan
      </label>

      <div class="form-actions">
        <button type="submit" disabled={saving || projects.length === 0}>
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
  .desc {
    color: #555;
  }
  .tag {
    display: inline-block;
    margin-left: 0.4rem;
    font-size: 0.75rem;
    background: #f1f1f1;
    color: #666;
    padding: 0.05rem 0.35rem;
    border-radius: 3px;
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
  label.checkbox {
    flex-direction: row;
    align-items: center;
    gap: 0.4rem;
  }
  input,
  select {
    padding: 0.45rem 0.55rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    font-size: 0.92rem;
    font-family: inherit;
  }
  input[type='checkbox'] {
    width: auto;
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
