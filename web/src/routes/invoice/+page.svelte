<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { invoiceApi } from '$lib/invoices';
  import { clientApi } from '$lib/clients';
  import { timeEntryApi } from '$lib/timeEntries';
  import { paymentApi } from '$lib/payments';
  import { expenseApi } from '$lib/expenses';
  import type {
    BillableRow,
    Client,
    Invoice,
    InvoiceInput,
    InvoiceItemInput,
    Payment
  } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';
  import Modal from '$components/Modal.svelte';
  import ExpensesPanel from '$components/ExpensesPanel.svelte';

  let tab = $state<'invoice' | 'pengeluaran'>('invoice');
  let payments = $state<Payment[]>([]);
  let expensesTotalIdr = $state(0);

  const incomeIdr = $derived(payments.reduce((s, p) => s + Number(p.amountIdr), 0));
  const balanceIdr = $derived(incomeIdr - expensesTotalIdr);

  async function loadCashflow() {
    try {
      const [pays, exps] = await Promise.all([paymentApi.list(), expenseApi.list()]);
      payments = pays;
      expensesTotalIdr = exps.reduce((s, e) => s + Number(e.amountIdr), 0);
    } catch {
      // diamkan; tabel tetap tampil
    }
  }

  let invoices = $state<Invoice[]>([]);
  let clients = $state<Client[]>([]);
  let loading = $state(true);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let saving = $state(false);
  let pendingDelete = $state<Invoice | null>(null);

  let form = $state<InvoiceInput>(emptyForm());

  // Mode "tagih dari waktu"
  let billOpen = $state(false);
  let billClientId = $state<number | null>(null);
  let billable = $state<BillableRow[]>([]);
  let billSelected = $state<Set<number>>(new Set());
  let billLoading = $state(false);
  let billBusy = $state(false);

  async function openBill() {
    billOpen = true;
    billClientId = null;
    billable = [];
    billSelected = new Set();
    cancel();
  }

  async function loadBillable() {
    if (billClientId === null) return;
    billLoading = true;
    error = '';
    billSelected = new Set();
    try {
      billable = await timeEntryApi.billableByClient(billClientId);
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal memuat catatan waktu';
      billable = [];
    } finally {
      billLoading = false;
    }
  }

  function toggleBillSelected(id: number) {
    const next = new Set(billSelected);
    if (next.has(id)) next.delete(id);
    else next.add(id);
    billSelected = next;
  }

  async function submitBill() {
    if (billClientId === null || billSelected.size === 0) return;
    billBusy = true;
    error = '';
    try {
      await invoiceApi.fromTimeEntries({
        clientId: billClientId,
        timeEntryIds: [...billSelected]
      });
      billOpen = false;
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menagih';
    } finally {
      billBusy = false;
    }
  }

  function fmtDuration(min: number): string {
    const h = Math.floor(min / 60);
    const m = min % 60;
    if (h === 0) return `${m}m`;
    if (m === 0) return `${h}j`;
    return `${h}j ${m}m`;
  }

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  function blankItem(): InvoiceItemInput {
    return { description: '', quantity: 1, unitPrice: 0 };
  }

  function emptyForm(): InvoiceInput {
    return {
      clientId: null,
      currency: 'IDR',
      exchangeRate: null,
      issuedAt: today(),
      dueDays: 14,
      taxRate: 0,
      notes: '',
      items: [blankItem()]
    };
  }

  async function load() {
    loading = true;
    error = '';
    try {
      [invoices, clients] = await Promise.all([invoiceApi.list(), clientApi.list()]);
      loadCashflow();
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

  function startEdit(inv: Invoice) {
    editingId = inv.id;
    form = {
      clientId: inv.clientId,
      currency: inv.currency,
      exchangeRate: inv.exchangeRate,
      issuedAt: inv.issuedAt,
      dueDays: inv.dueDays,
      taxRate: inv.taxRate,
      notes: inv.notes ?? '',
      items: inv.items.map((i) => ({
        description: i.description,
        quantity: i.quantity,
        unitPrice: i.unitPrice
      }))
    };
  }

  function cancel() {
    editingId = null;
    form = emptyForm();
  }

  function addItem() {
    form.items = [...form.items, blankItem()];
  }

  function removeItem(index: number) {
    if (form.items.length <= 1) return;
    form.items = form.items.filter((_, i) => i !== index);
  }

  // Total pratinjau (mengikuti perhitungan server).
  const previewSubtotal = $derived(
    form.items.reduce((sum, it) => sum + (Number(it.quantity) || 0) * (Number(it.unitPrice) || 0), 0)
  );
  const previewTax = $derived(previewSubtotal * (Number(form.taxRate) || 0));
  const previewTotal = $derived(previewSubtotal + previewTax);

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    saving = true;
    error = '';
    try {
      if (editingId === null) {
        await invoiceApi.create(form);
      } else {
        await invoiceApi.update(editingId, form);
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
    const inv = pendingDelete;
    pendingDelete = null;
    if (!inv) return;
    error = '';
    try {
      await invoiceApi.remove(inv.id);
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menghapus';
    }
  }

  async function setStatus(inv: Invoice, status: string) {
    error = '';
    try {
      await invoiceApi.updateStatus(inv.id, status);
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal mengubah status';
    }
  }

  function money(n: number, currency: string): string {
    const locale = currency === 'USD' ? 'en-US' : 'id-ID';
    return new Intl.NumberFormat(locale, { style: 'currency', currency }).format(n || 0);
  }

  function idr(n: number): string {
    return new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR' }).format(n || 0);
  }

  // ── Dialog pembayaran ──
  let payInvoice = $state<Invoice | null>(null);
  let payForm = $state({ paidAt: today(), amount: 0, method: '', note: '' });
  let payBusy = $state(false);

  async function openPay(inv: Invoice) {
    payInvoice = inv;
    payForm = { paidAt: today(), amount: inv.total, method: '', note: '' };
  }

  async function submitPay(e: SubmitEvent) {
    e.preventDefault();
    if (!payInvoice) return;
    payBusy = true;
    error = '';
    try {
      await paymentApi.create({
        invoiceId: payInvoice.id,
        paidAt: payForm.paidAt,
        amount: payForm.amount,
        currency: payInvoice.currency,
        exchangeRate: payInvoice.exchangeRate,
        method: payForm.method || undefined,
        note: payForm.note || undefined
      });
      payInvoice = null;
      await load();
    } catch (e) {
      error = e instanceof ApiError ? e.message : 'Gagal menyimpan pembayaran';
    } finally {
      payBusy = false;
    }
  }

  const statusLabels: Record<string, string> = {
    draft: 'Draf',
    sent: 'Terkirim',
    paid: 'Dibayar',
    void: 'Batal'
  };
</script>

<svelte:head>
  <title>Invoice · fond</title>
</svelte:head>

<PageHeader title="Invoice">
  {#if tab === 'invoice'}
    <button onclick={openBill} disabled={clients.length === 0}>Tagih dari waktu</button>
    <button class="primary" onclick={startCreate} disabled={clients.length === 0}>Buat invoice</button>
  {/if}
</PageHeader>

<ErrorBanner message={error} />

<div class="tabs" role="tablist">
  <button
    role="tab"
    aria-selected={tab === 'invoice'}
    class:active={tab === 'invoice'}
    onclick={() => (tab = 'invoice')}
  >
    Invoice
  </button>
  <button
    role="tab"
    aria-selected={tab === 'pengeluaran'}
    class:active={tab === 'pengeluaran'}
    onclick={() => (tab = 'pengeluaran')}
  >
    Pengeluaran
  </button>
</div>

{#if tab === 'invoice'}
  {@const maxVal = Math.max(1, incomeIdr, expensesTotalIdr)}
  <div class="summary">
    <div class="card">
      <dt>Pemasukan (IDR)</dt>
      <dd class="pos">{idr(incomeIdr)}</dd>
      <div class="bar"><span class="fill income" style="width: {(incomeIdr / maxVal) * 100}%"></span></div>
    </div>
    <div class="card">
      <dt>Pengeluaran (IDR)</dt>
      <dd class="neg">{idr(expensesTotalIdr)}</dd>
      <div class="bar"><span class="fill expense" style="width: {(expensesTotalIdr / maxVal) * 100}%"></span></div>
    </div>
    <div class="card">
      <dt>Selisih (IDR)</dt>
      <dd class:neg={balanceIdr < 0}>{idr(balanceIdr)}</dd>
      <div class="spacer"></div>
    </div>
  </div>
{/if}

{#if tab === 'pengeluaran'}
  <ExpensesPanel onChanged={loadCashflow} />
{:else}
{#if !loading && clients.length === 0}
  <p class="hint">Buat klien dulu di halaman <a href="/freelance">Klien</a>.</p>
{/if}

<div class="crud">
  <section>
    {#if loading}
      <p class="loading">Memuat…</p>
    {:else}
      <DataTable empty={invoices.length === 0} emptyText="Belum ada invoice.">
        {#snippet head()}
          <tr>
            <th>Nomor</th>
            <th>Klien</th>
            <th>Status</th>
            <th>Total</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each invoices as inv (inv.id)}
            <tr class:editing={editingId === inv.id}>
              <td class="mono">{inv.number}</td>
              <td>{inv.clientName}</td>
              <td>{statusLabels[inv.status] ?? inv.status}</td>
              <td>{money(inv.total, inv.currency)}</td>
              <td class="table-actions">
                <button onclick={() => startEdit(inv)}>Ubah</button>
                <a class="btn-link" href={`/api/invoices/${inv.id}/pdf`} target="_blank" rel="noopener">PDF</a>
                {#if inv.status === 'draft'}
                  <button onclick={() => setStatus(inv, 'sent')}>Kirim</button>
                {:else if inv.status === 'sent' || inv.status === 'paid'}
                  <button onclick={() => openPay(inv)}>Bayar</button>
                {/if}
                <button class="danger" onclick={() => (pendingDelete = inv)}>Hapus</button>
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    {#if billOpen}
      <form onsubmit={(e) => { e.preventDefault(); submitBill(); }}>
        <h2>Tagih dari waktu</h2>

        <FormField label="Klien">
          <select bind:value={billClientId} onchange={loadBillable} required>
            <option value={null} disabled>Pilih klien…</option>
            {#each clients as c (c.id)}
              <option value={c.id}>{c.name}</option>
            {/each}
          </select>
        </FormField>

        {#if billLoading}
          <p class="loading">Memuat…</p>
        {:else if billClientId !== null && billable.length === 0}
          <p class="loading">Tidak ada catatan waktu siap tagih untuk klien ini.</p>
        {:else if billable.length > 0}
          <ul class="bill-list">
            {#each billable as b (b.timeEntryId)}
              <li>
                <label>
                  <input
                    type="checkbox"
                    checked={billSelected.has(b.timeEntryId)}
                    onchange={() => toggleBillSelected(b.timeEntryId)}
                  />
                  <span class="bl-proj">{b.projectName}</span>
                  <span class="bl-dur">{fmtDuration(b.minutes)}</span>
                </label>
              </li>
            {/each}
          </ul>
        {/if}

        <div class="form-actions">
          <button class="primary" type="submit" disabled={billBusy || billSelected.size === 0}>
            {billBusy ? 'Membuat…' : `Tagih ${billSelected.size || ''}`.trim()}
          </button>
          <button type="button" onclick={() => (billOpen = false)}>Batal</button>
        </div>
      </form>
    {:else}
    <form onsubmit={submit}>
      <h2>{editingId === null ? 'Invoice baru' : `Ubah ${invoices.find((i) => i.id === editingId)?.number ?? ''}`}</h2>

      <FormField label="Klien">
        <select bind:value={form.clientId} required>
          <option value={null} disabled>Pilih klien…</option>
          {#each clients as c (c.id)}
            <option value={c.id}>{c.name}</option>
          {/each}
        </select>
      </FormField>

      <div class="row">
        <FormField label="Mata uang">
          <select bind:value={form.currency}>
            <option value="IDR">IDR</option>
            <option value="USD">USD</option>
          </select>
        </FormField>
        <FormField label="Kurs ke IDR" hint={form.currency === 'IDR' ? '1' : 'wajib'}>
          <input type="number" min="0" step="0.01" bind:value={form.exchangeRate} disabled={form.currency === 'IDR'} />
        </FormField>
      </div>

      <div class="row">
        <FormField label="Tanggal terbit">
          <input type="date" bind:value={form.issuedAt} required />
        </FormField>
        <FormField label="Jatuh tempo" hint="hari">
          <input type="number" min="0" step="1" bind:value={form.dueDays} required />
        </FormField>
      </div>

      <fieldset>
        <legend>Item</legend>
        {#each form.items as item, i (i)}
          <div class="item">
            <input
              class="item-desc"
              placeholder="Deskripsi"
              bind:value={item.description}
              required
              maxlength="500"
            />
            <input
              class="item-qty"
              type="number"
              min="0"
              step="0.01"
              bind:value={item.quantity}
              aria-label="Kuantitas"
              required
            />
            <input
              class="item-price"
              type="number"
              min="0"
              step="100"
              bind:value={item.unitPrice}
              aria-label="Harga satuan"
              required
            />
            <button
              type="button"
              class="remove"
              onclick={() => removeItem(i)}
              disabled={form.items.length <= 1}
              aria-label="Hapus item"
            >
              ×
            </button>
          </div>
        {/each}
        <button type="button" class="add" onclick={addItem}>Tambah item</button>
      </fieldset>

      <FormField label="Pajak" hint="0 untuk non-PKP, mis. 0.11 untuk 11%">
        <input type="number" min="0" max="1" step="0.01" bind:value={form.taxRate} />
      </FormField>

      <FormField label="Catatan">
        <textarea bind:value={form.notes} rows="2"></textarea>
      </FormField>

      <div class="totals">
        <div><span>Subtotal</span><span>{money(previewSubtotal, form.currency)}</span></div>
        {#if (Number(form.taxRate) || 0) > 0}
          <div><span>Pajak</span><span>{money(previewTax, form.currency)}</span></div>
        {/if}
        <div class="grand"><span>Total</span><span>{money(previewTotal, form.currency)}</span></div>
      </div>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving || clients.length === 0}>
          {saving ? 'Menyimpan…' : 'Simpan'}
        </button>
        {#if editingId !== null}
          <button type="button" onclick={cancel}>Batal</button>
        {/if}
      </div>
    </form>
    {/if}
  </aside>
</div>
{/if}

<ConfirmDialog
  open={pendingDelete !== null}
  title="Hapus invoice"
  message={`Hapus invoice ${pendingDelete?.number ?? ''}?`}
  confirmLabel="Hapus"
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<Modal
  open={payInvoice !== null}
  title={`Pembayaran ${payInvoice?.number ?? ''}`}
  onClose={() => (payInvoice = null)}
>
  <form onsubmit={submitPay}>
    <FormField label="Tanggal bayar">
      <input type="date" bind:value={payForm.paidAt} required />
    </FormField>
    <FormField label={`Jumlah (${payInvoice?.currency ?? 'IDR'})`}>
      <input type="number" min="0" step="100" bind:value={payForm.amount} required />
    </FormField>
    <FormField label="Metode" hint="opsional">
      <input bind:value={payForm.method} maxlength="100" placeholder="Transfer, tunai, ..." />
    </FormField>
    <FormField label="Catatan" hint="opsional">
      <input bind:value={payForm.note} maxlength="500" />
    </FormField>
    <div class="form-actions">
      <button class="primary" type="submit" disabled={payBusy}>
        {payBusy ? 'Menyimpan…' : 'Simpan pembayaran'}
      </button>
      <button type="button" onclick={() => (payInvoice = null)}>Batal</button>
    </div>
  </form>
</Modal>

<style>
  .loading,
  .hint {
    color: var(--text-muted);
  }
  .hint {
    margin-bottom: var(--space-4);
  }
  .mono {
    font-family: var(--font-mono);
    font-size: 0.85rem;
  }
  .row {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-3);
  }
  fieldset {
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: var(--space-3);
    margin: 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }
  legend {
    font-size: var(--fs-label);
    color: var(--text-muted);
    padding: 0 var(--space-1);
  }
  .item {
    display: grid;
    grid-template-columns: 1fr 4.5rem 6rem 2rem;
    gap: var(--space-1);
    align-items: center;
  }
  .remove {
    min-height: 30px;
    padding: 0;
    font-size: 1.1rem;
    line-height: 1;
    color: var(--danger);
  }
  .add {
    align-self: flex-start;
    font-size: 0.82rem;
    min-height: 30px;
  }
  .totals {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    border-top: 1px solid var(--line);
    padding-top: var(--space-3);
    font-variant-numeric: tabular-nums;
  }
  .totals > div {
    display: flex;
    justify-content: space-between;
    font-size: 0.9rem;
  }
  .totals .grand {
    font-weight: 650;
    font-size: 1rem;
  }
  .bill-list {
    list-style: none;
    margin: 0;
    padding: 0;
    max-height: 16rem;
    overflow-y: auto;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
  }
  .bill-list li {
    border-bottom: 1px solid var(--line);
  }
  .bill-list li:last-child {
    border-bottom: none;
  }
  .bill-list label {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    padding: var(--space-2) var(--space-3);
    cursor: pointer;
    font-size: 0.88rem;
  }
  .bill-list input[type='checkbox'] {
    width: auto;
  }
  .bl-proj {
    flex: 1;
  }
  .bl-dur {
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
  }
  :global(.bill-list input[type='checkbox']) {
    width: auto;
    min-height: 0;
  }
  @media (max-width: 720px) {
    .item {
      grid-template-columns: 1fr 1fr;
      grid-template-areas: 'desc desc' 'qty price' 'hint remove';
    }
    .item-desc {
      grid-area: desc;
    }
    .item-qty {
      grid-area: qty;
    }
    .item-price {
      grid-area: price;
    }
    .remove {
      grid-area: remove;
      justify-self: end;
    }
  }

  /* Tab Invoice | Pengeluaran */
  .tabs {
    display: flex;
    gap: var(--space-1);
    border-bottom: 1px solid var(--line);
    margin-bottom: var(--space-4);
  }
  .tabs button {
    border: none;
    background: none;
    border-radius: 0;
    border-bottom: 2px solid transparent;
    padding: 0.5rem 0.75rem;
    color: var(--text-muted);
    font-weight: 600;
  }
  .tabs button:hover {
    background: none;
    color: var(--text);
  }
  .tabs button.active {
    color: var(--text);
    border-bottom-color: var(--accent);
  }

  /* Ringkasan cashflow */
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
  .summary dt {
    color: var(--text-muted);
    font-size: var(--fs-label);
    margin-bottom: var(--space-1);
  }
  .summary dd {
    margin: 0;
    font-size: 1.25rem;
    font-weight: 650;
    font-variant-numeric: tabular-nums;
  }
  .summary dd.pos {
    color: var(--accent);
  }
  .summary dd.neg {
    color: var(--danger);
  }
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
</style>
