<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { timeEntryApi } from '$lib/timeEntries';
  import { projectApi } from '$lib/projects';
  import type { Project, TimeEntry, TimeEntryInput } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';

  let entries = $state<TimeEntry[]>([]);
  let projects = $state<Project[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<TimeEntryInput>(emptyForm());
  let hours = $state<string>('');
  let saving = $state(false);

  let pendingDelete = $state<TimeEntry | null>(null);

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  function emptyForm(): TimeEntryInput {
    return { projectId: null, workDate: today(), minutes: 0, description: '', billable: true };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      [entries, projects] = await Promise.all([timeEntryApi.list(), projectApi.list()]);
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
    hours = String(Math.round((t.minutes / 60) * 100) / 100);
  }

  function cancel() {
    editingId = null;
    form = emptyForm();
    hours = '';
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
      const body: TimeEntryInput = {
        ...form,
        minutes: mins,
        description: form.description || undefined
      };
      if (editingId === null) {
        await timeEntryApi.create(body);
      } else {
        await timeEntryApi.update(editingId, body);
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
    const t = pendingDelete;
    pendingDelete = null;
    if (!t) return;
    error = '';
    try {
      await timeEntryApi.remove(t.id);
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
    return new Date(d + 'T00:00:00').toLocaleDateString('id-ID', {
      day: '2-digit',
      month: 'short',
      year: 'numeric'
    });
  }
</script>

<svelte:head>
  <title>Waktu · fond</title>
</svelte:head>

<PageHeader title="Catatan Waktu">
  <button class="primary" onclick={startCreate} disabled={projects.length === 0}>Tambah catatan</button>
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && projects.length === 0}
  <p class="hint">Buat project dulu di halaman <a href="/project">Project</a>.</p>
{/if}

<div class="crud">
  <section>
    {#if loading}
      <p class="loading">Memuat…</p>
    {:else}
      <DataTable empty={entries.length === 0} emptyText="Belum ada catatan waktu.">
        {#snippet head()}
          <tr>
            <th>Tanggal</th>
            <th>Project</th>
            <th>Durasi</th>
            <th>Keterangan</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each entries as t (t.id)}
            <tr class:editing={editingId === t.id}>
              <td>{fmtDate(t.workDate)}</td>
              <td>{t.projectName}</td>
              <td>
                {fmtDuration(t.minutes)}
                {#if !t.billable}<span class="tag">non-tagihan</span>{/if}
              </td>
              <td class="desc">{t.description ?? '-'}</td>
              <td class="table-actions">
                <button onclick={() => startEdit(t)}>Ubah</button>
                <button class="danger" onclick={() => (pendingDelete = t)}>Hapus</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Tambah catatan' : 'Ubah catatan'}</h2>

      <FormField label="Project">
        <select bind:value={form.projectId} required>
          <option value={null} disabled>Pilih project…</option>
          {#each projects as p (p.id)}
            <option value={p.id}>{p.name}</option>
          {/each}
        </select>
      </FormField>
      <FormField label="Tanggal">
        <input type="date" bind:value={form.workDate} required />
      </FormField>
      <FormField label="Durasi" hint="jam, mis. 1.5">
        <input type="number" min="0" step="0.25" bind:value={hours} required />
      </FormField>
      <FormField label="Keterangan">
        <input bind:value={form.description} maxlength="500" />
      </FormField>
      <FormField label="Ditagihkan">
        <input type="checkbox" bind:checked={form.billable} />
      </FormField>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving || projects.length === 0}>
          {saving ? 'Menyimpan…' : 'Simpan'}
        </button>
        {#if editingId !== null}
          <button type="button" onclick={cancel}>Batal</button>
        {/if}
      </div>
    </form>
  </aside>
</div>

<ConfirmDialog
  open={pendingDelete !== null}
  title="Hapus catatan"
  message="Hapus catatan waktu ini?"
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
  .desc {
    color: var(--text-muted);
  }
  .tag {
    display: inline-block;
    margin-left: var(--space-2);
    font-size: 0.72rem;
    background: var(--surface-2);
    color: var(--text-muted);
    padding: 0.05rem 0.35rem;
    border-radius: var(--radius-sm);
  }
  /* checkbox jangan penuh lebar */
  :global(input[type='checkbox']) {
    width: auto;
    min-height: 0;
  }
</style>
