<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { expenseApi } from '$lib/expenses';
  import { paymentApi } from '$lib/payments';
  import { projectApi } from '$lib/projects';
  import type { Expense, ExpenseInput, Payment, Project } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';

  let expenses = $state<Expense[]>([]);
  let payments = $state<Payment[]>([]);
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
      [expenses, payments, projects] = await Promise.all([
        expenseApi.list(),
        paymentApi.list(),
        projectApi.list()
      ]);
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal memuat data';
    } finally {
      loading = false;
    }
  }

  onMount(load);

  const incomeIdr = $derived(payments.reduce((s, p) => s + Number(p.amountIdr), 0));
  const expenseIdr = $derived(expenses.reduce((s, e) => s + Number(e.amountIdr), 0));
  const balanceIdr = $derived(incomeIdr - expenseIdr);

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
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan';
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
      await load();
    } catch (e2) {
      error = e2 instanceof ApiError ? e2.message : 'Gagal menghapus';
    }
  }

  function idr(n: number): string {
    return new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR' }).format(n || 0);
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
  <title>Keuangan · fond</title>
</svelte:head>

<PageHeader title="Keuangan">
  <button class="primary" onclick={startCreate}>Tambah pengeluaran</button>
</PageHeader>

<ErrorBanner message={error} />

{#if loading}
  <p class="loading">Memuat…</p>
{:else}
  {@const maxVal = Math.max(1, incomeIdr, expenseIdr)}
  <div class="summary">
    <div class="card">
      <dt>Pemasukan (IDR)</dt>
      <dd class="pos">{idr(incomeIdr)}</dd>
      <div class="bar"><span class="fill income" style="width: {(incomeIdr / maxVal) * 100}%"></span></div>
    </div>
    <div class="card">
      <dt>Pengeluaran (IDR)</dt>
      <dd class="neg">{idr(expenseIdr)}</dd>
      <div class="bar"><span class="fill expense" style="width: {(expenseIdr / maxVal) * 100}%"></span></div>
    </div>
    <div class="card">
      <dt>Selisih (IDR)</dt>
      <dd class:neg={balanceIdr < 0}>{idr(balanceIdr)}</dd>
      <div class="spacer"></div>
    </div>
  </div>

  <div class="crud">
    <section>
      <DataTable empty={expenses.length === 0} emptyText="Belum ada pengeluaran.">
        {#snippet head()}
          <tr>
            <th>Tanggal</th>
            <th>Keterangan</th>
            <th>Project</th>
            <th>Jumlah (IDR)</th>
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
                <button onclick={() => startEdit(e)}>Ubah</button>
                <button class="danger" onclick={() => (pendingDelete = e)}>Hapus</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    </section>

    <aside class="panel">
      <form onsubmit={submit}>
        <h2>{editingId === null ? 'Tambah pengeluaran' : 'Ubah pengeluaran'}</h2>

        <FormField label="Tanggal">
          <input type="date" bind:value={form.incurredAt} required />
        </FormField>
        <FormField label="Keterangan">
          <input bind:value={form.description} required maxlength="500" />
        </FormField>
        <div class="row">
          <FormField label="Mata uang">
            <select bind:value={form.currency}>
              <option value="IDR">IDR</option>
              <option value="USD">USD</option>
            </select>
          </FormField>
          <FormField label="Jumlah">
            <input type="number" min="0" step="100" bind:value={form.amount} required />
          </FormField>
        </div>
        {#if form.currency !== 'IDR'}
          <FormField label="Kurs ke IDR">
            <input type="number" min="0" step="0.01" bind:value={form.exchangeRate} required />
          </FormField>
        {/if}
        <FormField label="Project" hint="opsional">
          <select bind:value={form.projectId}>
            <option value={null}>Tanpa project</option>
            {#each projects as p (p.id)}
              <option value={p.id}>{p.name}</option>
            {/each}
          </select>
        </FormField>

        <div class="form-actions">
          <button class="primary" type="submit" disabled={saving}>
            {saving ? 'Menyimpan…' : 'Simpan'}
          </button>
          {#if editingId !== null}
            <button type="button" onclick={cancel}>Batal</button>
          {/if}
        </div>
      </form>
    </aside>
  </div>
{/if}

<ConfirmDialog
  open={pendingDelete !== null}
  title="Hapus pengeluaran"
  message={`Hapus "${pendingDelete?.description ?? ''}"?`}
  confirmLabel="Hapus"
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<style>
  .loading {
    color: var(--text-muted);
  }
  .summary {
    margin: 0 0 var(--space-5);
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(11rem, 1fr));
    gap: var(--space-3);
  }
  .summary .card {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
  }
  dt {
    color: var(--text-muted);
    font-size: var(--fs-label);
    margin-bottom: var(--space-1);
  }
  dd {
    margin: 0;
    font-size: 1.25rem;
    font-weight: 650;
    font-variant-numeric: tabular-nums;
  }
  dd.pos {
    color: var(--accent);
  }
  dd.neg {
    color: var(--danger);
  }
  /* Bar perbandingan: tumbuh saat dimuat (menjawab 'seberapa besar bedanya'). */
  .bar {
    margin-top: var(--space-2);
    height: 6px;
    background: var(--surface-2);
    border-radius: 999px;
    overflow: hidden;
  }
  .fill {
    display: block;
    height: 100%;
    border-radius: 999px;
    transition: width 700ms ease-out;
  }
  .fill.income {
    background: var(--accent);
  }
  .fill.expense {
    background: var(--danger);
  }
  .spacer {
    height: 14px;
  }
  @media (prefers-reduced-motion: reduce) {
    .fill {
      transition: none;
    }
  }
  .row {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-3);
  }
</style>
