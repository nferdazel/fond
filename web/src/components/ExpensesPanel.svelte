<script lang="ts">
  /**
   * Panel pengeluaran (dipakai di halaman Invoice).
   * Memuat & mengubah data pengeluaran; memberi tahu parent lewat onChanged()
   * agar ringkasan cashflow ikut menyegarkan.
   */
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { expenseApi } from '$lib/expenses';
  import { projectApi } from '$lib/projects';
  import { i18n, t } from '$lib/i18n.svelte';
  import { toast } from '$lib/toast.svelte';
  import type { Expense, ExpenseInput, Project } from '$lib/types';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';

  let { onChanged }: { onChanged?: () => void } = $props();

  let expenses = $state<Expense[]>([]);
  let projects = $state<Project[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let form = $state<ExpenseInput>(emptyForm());
  let saving = $state(false);
  let pendingDelete = $state<Expense | null>(null);

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  function emptyForm(): ExpenseInput {
    return {
      projectId: null,
      incurredAt: today(),
      description: '',
      amount: 0,
      currency: 'IDR',
      exchangeRate: null
    };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      [expenses, projects] = await Promise.all([expenseApi.list(), projectApi.list()]);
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

  function startEdit(e: Expense) {
    editingId = e.id;
    form = {
      projectId: e.projectId,
      incurredAt: e.incurredAt,
      description: e.description,
      amount: e.amount,
      currency: e.currency,
      exchangeRate: e.exchangeRate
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
      const body: ExpenseInput = {
        ...form,
        exchangeRate: form.currency === 'IDR' ? null : form.exchangeRate || null
      };
      if (editingId === null) {
        await expenseApi.create(body);
      } else {
        await expenseApi.update(editingId, body);
      }
      cancel();
      toast.show(t('common.created'));
      await load();
      onChanged?.();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      saving = false;
    }
  }

  async function confirmDelete() {
    const e = pendingDelete;
    pendingDelete = null;
    if (!e) return;
    error = '';
    try {
      await expenseApi.remove(e.id);
      toast.show(t('common.deleted'));
      await load();
      onChanged?.();
    } catch (e2) {
      error = e2 instanceof ApiError ? e2.message : t('auth.error');
    }
  }

  function idr(n: number): string {
    return new Intl.NumberFormat(i18n.intlLocale(), { style: 'currency', currency: 'IDR' }).format(n || 0);
  }

  function fmtDate(d: string): string {
    return new Date(d + 'T00:00:00').toLocaleDateString(i18n.intlLocale(), {
      day: '2-digit',
      month: 'short',
      year: 'numeric'
    });
  }
</script>

{#if error}
  <p class="error" role="alert">{error}</p>
{/if}

<div class="head">
  <h2>{t('expenses.title')}</h2>
  <button class="primary" onclick={startCreate}>{t('expenses.add')}</button>
</div>

{#if loading}
  <p class="loading">Memuat…</p>
{:else}
  <div class="crud">
    <section>
      <DataTable empty={expenses.length === 0} emptyText={t('expenses.empty')}>
        {#snippet head()}
          <tr>
            <th>{t('expenses.date')}</th>
            <th>{t('expenses.description')}</th>
            <th>{t('expenses.project')}</th>
            <th>{t('expenses.amount')} (IDR)</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each expenses as e (e.id)}
            <tr class:editing={editingId === e.id}>
              <td>{fmtDate(e.incurredAt)}</td>
              <td>{e.description}</td>
              <td>{e.projectName ?? '-'}</td>
              <td>
                {idr(e.amountIdr)}
                {#if e.currency !== 'IDR'}({e.currency} {e.amount}){/if}
              </td>
              <td class="table-actions">
                <button onclick={() => startEdit(e)}>{t('common.edit')}</button>
                <button class="danger" onclick={() => (pendingDelete = e)}>{t('common.delete')}</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    </section>

    <aside class="panel">
      <form onsubmit={submit}>
        <h2>{editingId === null ? t('expenses.new') : t('expenses.edit')}</h2>

        <FormField label={t('expenses.date')}>
          <input type="date" bind:value={form.incurredAt} required />
        </FormField>
        <FormField label={t('expenses.description')}>
          <input bind:value={form.description} required maxlength="500" />
        </FormField>
        <div class="row">
          <FormField label={t('expenses.currency')}>
            <select bind:value={form.currency}>
              <option value="IDR">IDR</option>
              <option value="USD">USD</option>
            </select>
          </FormField>
          <FormField label={t('expenses.amount')}>
            <input type="number" min="0" step="100" bind:value={form.amount} required />
          </FormField>
        </div>
        {#if form.currency !== 'IDR'}
          <FormField label={t('expenses.rate')}>
            <input type="number" min="0" step="0.01" bind:value={form.exchangeRate} required />
          </FormField>
        {/if}
        <FormField label={t('expenses.project')} hint={t('common.optional')}>
          <select bind:value={form.projectId}>
            <option value={null}>{t('expenses.noProject')}</option>
            {#each projects as p (p.id)}
              <option value={p.id}>{p.name}</option>
            {/each}
          </select>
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
{/if}

<ConfirmDialog
  open={pendingDelete !== null}
  title={t('expenses.deleteTitle')}
  message={t('expenses.deleteMessage', { name: pendingDelete?.description ?? '' })}
  confirmLabel={t('common.delete')}
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<style>
  .head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-4);
    margin-bottom: var(--space-4);
  }
  .head h2 {
    margin: 0;
    font-size: 1.05rem;
  }
  .loading {
    color: var(--text-muted);
  }
  .error {
    color: var(--danger);
    background: var(--danger-soft);
    border: 1px solid color-mix(in srgb, var(--danger) 30%, var(--line));
    border-radius: var(--radius-sm);
    padding: var(--space-3) var(--space-4);
    margin: 0 0 var(--space-4);
  }
  .row {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-3);
  }
</style>
