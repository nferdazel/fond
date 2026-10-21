<script lang="ts">
  import { onMount } from 'svelte';
  import { ApiError } from '$lib/api';
  import { invoiceApi } from '$lib/invoices';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { paymentApi } from '$lib/payments';
  import { i18n, t } from '$lib/i18n.svelte';
  import type { Client, Invoice, InvoiceInput, InvoiceItemInput, Project } from '$lib/types';
  import PageHeader from '$components/PageHeader.svelte';
  import DataTable from '$components/DataTable.svelte';
  import FormField from '$components/FormField.svelte';
  import ErrorBanner from '$components/ErrorBanner.svelte';
  import ConfirmDialog from '$components/ConfirmDialog.svelte';
  import Modal from '$components/Modal.svelte';

  const cachedInvoices = invoiceApi.getCached();
  const cachedClients = clientApi.getCached();

  let invoices = $state<Invoice[]>(cachedInvoices ?? []);
  let clients = $state<Client[]>(cachedClients ?? []);
  let projects = $state<Project[]>([]);
  let loading = $state(!cachedInvoices && !cachedClients);
  let error = $state('');

  let editingId = $state<number | null>(null);
  let saving = $state(false);
  let pendingDelete = $state<Invoice | null>(null);

  let form = $state<InvoiceInput>(emptyForm());

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  function blankItem(): InvoiceItemInput {
    return { description: '', quantity: 1, unitPrice: 0 };
  }

  function emptyForm(): InvoiceInput {
    return {
      clientId: null,
      projectId: null,
      currency: 'IDR',
      exchangeRate: null,
      issuedAt: today(),
      dueDays: 14,
      taxRate: 0,
      notes: '',
      items: [blankItem()]
    };
  }

  async function load(quiet = false) {
    if (!quiet && invoices.length === 0 && clients.length === 0) {
      loading = true;
    }
    error = '';
    try {
      const [invs, cls] = await Promise.all([invoiceApi.list(), clientApi.list()]);
      invoices = invs;
      clients = cls;
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      loading = false;
    }
  }

  onMount(() => {
    load(cachedInvoices !== undefined || cachedClients !== undefined);
  });

  function startCreate() {
    editingId = null;
    form = emptyForm();
  }

  async function startEdit(inv: Invoice) {
    error = '';
    try {
      // Ambil detail (items pasti ada) — jangan bergantung bentuk list.
      const full = await invoiceApi.get(inv.id);
      editingId = full.id;
      projects = full.clientId ? await projectApi.list(full.clientId).catch(() => []) : [];
      form = {
        clientId: full.clientId,
        projectId: full.projectId,
        currency: full.currency,
        exchangeRate: full.exchangeRate,
        issuedAt: full.issuedAt,
        dueDays: full.dueDays,
        taxRate: full.taxRate,
        notes: full.notes ?? '',
        items:
          full.items.length > 0
            ? full.items.map((i) => ({
                description: i.description,
                quantity: i.quantity,
                unitPrice: i.unitPrice
              }))
            : [blankItem()]
      };
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  function cancel() {
    editingId = null;
    form = emptyForm();
  }

  function addItem() {
    form.items = [...form.items, blankItem()];
  }

  /** Saat klien dipilih: muat project-nya, reset project terpilih. */
  async function onClientChange() {
    form.projectId = null;
    projects = [];
    if (form.clientId === null) return;
    try {
      projects = await projectApi.list(form.clientId);
    } catch {
      projects = [];
    }
  }

  /** Saat project dipilih: isi item awal dari harga project (bisa diubah). */
  function onProjectChange() {
    const p = projects.find((x) => x.id === form.projectId);
    if (!p) return;
    const price = Number(p.price) || 0;
    form.currency = p.currency;
    if (price > 0) {
      form.items = [{ description: p.name, quantity: 1, unitPrice: price }];
    } else {
      form.items = [{ description: p.name, quantity: 1, unitPrice: 0 }];
    }
  }

  /** Tulis satu field item secara eksplisit (bind: ke item di each tidak andal). */
  function setItem(
    index: number,
    field: 'description' | 'quantity' | 'unitPrice',
    value: string | number
  ) {
    form.items = form.items.map((it, i) => (i === index ? { ...it, [field]: value } : it));
  }

  function removeItem(index: number) {
    if (form.items.length <= 1) return;
    form.items = form.items.filter((_, i) => i !== index);
  }

  // Total pratinjau (mengikuti perhitungan server).
  const previewSubtotal = $derived(
    form.items.reduce(
      (sum, it) => sum + (Number(it.quantity) || 0) * (Number(it.unitPrice) || 0),
      0
    )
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
      await load(true);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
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
      await load(true);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  async function setStatus(inv: Invoice, status: string) {
    error = '';
    try {
      await invoiceApi.updateStatus(inv.id, status);
      await load(true);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  function money(n: number, currency: string): string {
    const locale = i18n.intlLocale();
    return new Intl.NumberFormat(locale, { style: 'currency', currency }).format(n || 0);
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
      await load(true);
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    } finally {
      payBusy = false;
    }
  }

  const statusLabels = $derived<Record<string, string>>({
    draft: t('invstatus.draft'),
    sent: t('invstatus.sent'),
    paid: t('invstatus.paid'),
    void: t('invstatus.void')
  });
</script>

<svelte:head>
  <title>{t('billing.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('billing.eyebrow')} title={t('billing.title')}>
  <button class="primary" onclick={startCreate} disabled={clients.length === 0}
    >{t('invoices.add')}</button
  >
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && clients.length === 0}
  <p class="hint">{t('invoices.needClient')} <a href="/work">{t('nav.clients')}</a>.</p>
{/if}

<div class="crud">
  <section>
    {#if loading}
      <p class="muted">{t('app.loading')}</p>
    {:else}
      <DataTable
        empty={invoices.length === 0}
        emptyText={t('invoices.empty')}
        caption={t('invoices.title')}
      >
        {#snippet head()}
          <tr>
            <th>{t('invoices.number')}</th>
            <th>{t('invoices.client')}</th>
            <th>{t('invoices.status')}</th>
            <th>{t('invoices.total')}</th>
            <th></th>
          </tr>
        {/snippet}
        {#snippet body()}
          {#each invoices as inv (inv.id)}
            <tr class:editing={editingId === inv.id}>
              <td class="mono">{inv.number}</td>
              <td>{inv.clientName}</td>
              <td
                >{statusLabels[inv.status] ?? inv.status}{#if inv.overdue}
                  · <strong>{t('invoices.overdue')}</strong>{/if}</td
              >
              <td>{money(inv.total, inv.currency)}</td>
              <td class="table-actions">
                <button onclick={() => startEdit(inv)}>{t('common.edit')}</button>
                <a class="btn-link" href={invoiceApi.pdfUrl(inv.id)} target="_blank" rel="noopener"
                  >{t('invoices.pdf')}</a
                >
                {#if inv.status === 'draft'}
                  <button onclick={() => setStatus(inv, 'sent')}>{t('invoices.send')}</button>
                {:else if inv.status === 'sent' || inv.status === 'paid'}
                  <button onclick={() => openPay(inv)}>{t('invoices.pay')}</button>
                {/if}
                <button class="danger" onclick={() => (pendingDelete = inv)}
                  >{t('common.delete')}</button
                >
              </td>
            </tr>
          {/each}
        {/snippet}
      </DataTable>
    {/if}
  </section>

  <aside class="panel">
    <form onsubmit={submit}>
      <h2>
        {editingId === null
          ? t('billing.new')
          : `${t('billing.edit')} ${invoices.find((i) => i.id === editingId)?.number ?? ''}`}
      </h2>

      <FormField label={t('invoices.client')}>
        <select bind:value={form.clientId} onchange={onClientChange} required>
          <option value={null} disabled>{t('billing.selectClient')}</option>
          {#each clients as c (c.id)}
            <option value={c.id}>{c.name}</option>
          {/each}
        </select>
      </FormField>

      <FormField label={t('invoices.project')} hint={t('common.optional')}>
        <select
          bind:value={form.projectId}
          onchange={onProjectChange}
          disabled={projects.length === 0}
        >
          <option value={null}>{t('invoices.noProject')}</option>
          {#each projects as p (p.id)}
            <option value={p.id}>{p.name}</option>
          {/each}
        </select>
      </FormField>

      <div class="row">
        <FormField label={t('invoices.currency')}>
          <select bind:value={form.currency}>
            <option value="IDR">IDR</option>
            <option value="USD">USD</option>
          </select>
        </FormField>
        <FormField
          label={t('invoices.rate')}
          hint={form.currency === 'IDR' ? '1' : t('common.optional')}
        >
          <input
            type="number"
            min="0"
            step="0.01"
            bind:value={form.exchangeRate}
            disabled={form.currency === 'IDR'}
          />
        </FormField>
      </div>

      <div class="row">
        <FormField label={t('invoices.issued')}>
          <input type="date" bind:value={form.issuedAt} required />
        </FormField>
        <FormField label={t('invoices.dueDays')} hint={t('invoices.terms')}>
          <input type="number" min="0" step="1" bind:value={form.dueDays} required />
        </FormField>
      </div>

      <fieldset>
        <legend>{t('invoices.items')}</legend>
        {#each form.items as item, i (i)}
          <div class="item">
            <input
              class="item-desc"
              placeholder={t('invoices.itemDesc')}
              aria-label={t('invoices.itemDesc')}
              value={item.description}
              oninput={(e) => setItem(i, 'description', e.currentTarget.value)}
              required
              maxlength="500"
            />
            <input
              class="item-qty"
              type="number"
              min="0"
              step="0.01"
              value={item.quantity}
              oninput={(e) => setItem(i, 'quantity', Number(e.currentTarget.value))}
              aria-label={t('invoices.qty')}
              required
            />
            <input
              class="item-price"
              type="number"
              min="0"
              step="100"
              value={item.unitPrice}
              oninput={(e) => setItem(i, 'unitPrice', Number(e.currentTarget.value))}
              aria-label={t('invoices.unitPrice')}
              required
            />
            <button
              type="button"
              class="remove"
              onclick={() => removeItem(i)}
              disabled={form.items.length <= 1}
              aria-label={t('invoices.removeItem')}
            >
              ×
            </button>
          </div>
        {/each}
        <button type="button" class="add" onclick={addItem}>{t('invoices.addItem')}</button>
      </fieldset>

      <FormField label={t('invoices.tax')} hint={t('invoices.taxHint')}>
        <input type="number" min="0" max="1" step="0.01" bind:value={form.taxRate} />
      </FormField>

      <FormField label={t('invoices.notes')}>
        <textarea bind:value={form.notes} rows="2"></textarea>
      </FormField>

      <div class="totals">
        <div>
          <span>{t('invoices.subtotal')}</span><span>{money(previewSubtotal, form.currency)}</span>
        </div>
        {#if (Number(form.taxRate) || 0) > 0}
          <div><span>{t('invoices.tax')}</span><span>{money(previewTax, form.currency)}</span></div>
        {/if}
        <div class="grand">
          <span>{t('invoices.grand')}</span><span>{money(previewTotal, form.currency)}</span>
        </div>
      </div>

      <div class="form-actions">
        <button class="primary" type="submit" disabled={saving || clients.length === 0}>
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
  title={t('invoices.deleteTitle')}
  message={t('invoices.deleteMessage', { number: pendingDelete?.number ?? '' })}
  confirmLabel={t('common.delete')}
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<Modal
  open={payInvoice !== null}
  title={t('billing.paymentTitle', { number: payInvoice?.number ?? '' })}
  onClose={() => (payInvoice = null)}
>
  <form onsubmit={submitPay}>
    <FormField label={t('billing.paidAt')}>
      <input type="date" bind:value={payForm.paidAt} required />
    </FormField>
    <FormField label={t('billing.amount')}>
      <input type="number" min="0" step="100" bind:value={payForm.amount} required />
    </FormField>
    <FormField label={t('billing.method')} hint={t('common.optional')}>
      <input
        bind:value={payForm.method}
        maxlength="100"
        placeholder={t('billing.methodPlaceholder')}
      />
    </FormField>
    <FormField label={t('billing.note')} hint={t('common.optional')}>
      <input bind:value={payForm.note} maxlength="500" />
    </FormField>
    <div class="form-actions">
      <button class="primary" type="submit" disabled={payBusy}>
        {payBusy ? t('common.saving') : t('billing.savePayment')}
      </button>
      <button type="button" onclick={() => (payInvoice = null)}>{t('common.cancel')}</button>
    </div>
  </form>
</Modal>

<style>
  .hint {
    color: var(--text-muted);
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
    font-size: var(--fs-h3);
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
</style>
