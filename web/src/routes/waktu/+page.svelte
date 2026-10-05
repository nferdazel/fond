<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { timeEntryApi } from '$lib/timeEntries';
  import { t } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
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
      error = e instanceof ApiError ? e.message : t('auth.error');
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

  function startEdit(entry: TimeEntry) {
    editingId = entry.id;
    form = {
      projectId: entry.projectId,
      workDate: entry.workDate,
      minutes: entry.minutes,
      description: entry.description ?? '',
      billable: entry.billable
    };
    hours = String(Math.round((entry.minutes / 60) * 100) / 100);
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
      error = t('time.invalidDuration');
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
      toast.show(t('common.created'));
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      saving = false;
    }
  }

  async function confirmDelete() {
    const entry = pendingDelete;
    pendingDelete = null;
    if (!entry) return;
    error = '';
    try {
      await timeEntryApi.remove(entry.id);
      toast.show(t('common.deleted'));
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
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
  <title>{t('time.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('time.eyebrow')} title={t('time.title')}>
  <button class="primary" onclick={startCreate} disabled={projects.length === 0}>{t('time.add')}</button>
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && projects.length === 0}
  <p class="hint">{t('time.needProject')} <a href="/project">{t('nav.projects')}</a>.</p>
{/if}

<div class="crud">
  <section>
    {#if loading}
      <p class="loading">Memuat…</p>
    {:else}
      <DataTable empty={entries.length === 0} emptyText={t('time.empty')}>
        {#snippet head()}
          <tr>
            <th>{t('time.date')}</th>
            <th>{t('time.project')}</th>
            <th>{t('time.duration')}</th>
            <th>{t('time.description')}</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each entries as entry (entry.id)}
            <tr class:editing={editingId === entry.id}>
              <td>{fmtDate(entry.workDate)}</td>
              <td>{entry.projectName}</td>
              <td>
                {fmtDuration(entry.minutes)}
                {#if !entry.billable}<span class="tag">{t('time.notBillable')}</span>{/if}
              </td>
              <td class="desc">{entry.description ?? '-'}</td>
              <td class="table-actions">
                <button onclick={() => startEdit(entry)}>{t('common.edit')}</button>
                <button class="danger" onclick={() => (pendingDelete = entry)}>{t('common.delete')}</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    <form onsubmit={submit}>
      <h2>{editingId === null ? t('time.new') : t('time.edit')}</h2>

      <FormField label={t('time.project')}>
        <select bind:value={form.projectId} required>
          <option value={null} disabled>{t('time.selectProject')}</option>
          {#each projects as p (p.id)}
            <option value={p.id}>{p.name}</option>
          {/each}
        </select>
      </FormField>
      <FormField label={t('time.date')}>
        <input type="date" bind:value={form.workDate} required />
      </FormField>
      <FormField label={t('time.duration')} hint={t('time.durationHint')}>
        <input type="number" min="0" step="0.25" bind:value={hours} required />
      </FormField>
      <FormField label={t('time.description')}>
        <input bind:value={form.description} maxlength="500" />
      </FormField>
      <FormField label={t('time.billable')}>
        <input type="checkbox" bind:checked={form.billable} />
      </FormField>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving || projects.length === 0}>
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
