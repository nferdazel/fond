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
  import StatusMark from '$components/StatusMark.svelte';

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
  let paymentsWarning = $state('');

  // Bottom-sheet modal untuk mobile
  let mobileFormOpen = $state(false);

  /**
   * Quantity and unit price are kept as typed. A number input collapses "2."
   * to "2", so the decimal point never survived a keystroke, and a briefly
   * empty field read as 0. These strings are coerced once, at submit.
   */
  type CellText = { quantity: string; unitPrice: string };

  function cellText(it: InvoiceItemInput): CellText {
    return { quantity: String(it.quantity), unitPrice: String(it.unitPrice) };
  }

  function parseCell(raw: string): number {
    const n = Number(raw);
    return Number.isFinite(n) && n >= 0 ? n : 0;
  }

  let form = $state<InvoiceInput>(emptyForm());
  let cellTexts = $state<CellText[]>([cellText({ description: '', quantity: 1, unitPrice: 0 })]);

  function syncCellTexts() {
    cellTexts = form.items.map(cellText);
  }

  /** Replace the form and the raw cell strings together: they are one value. */
  function applyForm(next: InvoiceInput) {
    form = next;
    syncCellTexts();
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
    // Each list keeps what it got; a failure names the section instead of
    // blanking the page (audit H6).
    const [invs, cls, pays] = await Promise.allSettled([
      invoiceApi.list(),
      clientApi.list(),
      paymentApi.list()
    ]);
    if (invs.status === 'fulfilled') invoices = invs.value;
    if (cls.status === 'fulfilled') clients = cls.value;
    const failed = [
      invs.status === 'rejected' ? t('invoices.loadFailed') : null,
      cls.status === 'rejected' ? t('work.clientsFailed') : null
    ].filter(Boolean);
    error = failed.join(' · ');
    paymentsWarning = pays.status === 'rejected' ? t('invoices.paymentsFailed') : '';
    loading = false;
  }

  onMount(() => {
    load(cachedInvoices !== undefined || cachedClients !== undefined);
  });

  function startCreate() {
    editingId = null;
    applyForm(emptyForm());
    openForm();
  }

  async function startEdit(inv: Invoice) {
    error = '';
    try {
      const full = await invoiceApi.get(inv.id);
      editingId = full.id;
      projects = full.clientId ? await projectApi.list(full.clientId).catch(() => []) : [];
      applyForm({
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
      });
      openForm();
    } catch (e) {
      error = e instanceof ApiError ? e.message : t('auth.error');
    }
  }

  function cancel() {
    editingId = null;
    applyForm(emptyForm());
    mobileFormOpen = false;
  }

  function addItem() {
    form.items = [...form.items, blankItem()];
    cellTexts = [...cellTexts, cellText(blankItem())];
  }

  /**
   * The desktop panel is only on screen at 1421px and wider (see the media
   * queries below); elsewhere the same form opens in the modal.
   */
  function desktopFormVisible(): boolean {
    try {
      return window.matchMedia('(min-width: 1421px)').matches;
    } catch {
      return false;
    }
  }

  function openForm() {
    mobileFormOpen = !desktopFormVisible();
  }

  async function onClientChange() {
    form.projectId = null;
    projects = [];
    const clientId = form.clientId;
    if (clientId === null) return;
    try {
      const list = await projectApi.list(clientId);
      // The client may have changed again while this was in flight; that
      // answer belongs to a client the form no longer shows.
      if (form.clientId !== clientId) return;
      projects = list;
    } catch {
      if (form.clientId === clientId) projects = [];
    }
  }

  function onProjectChange() {
    const p = projects.find((x) => x.id === form.projectId);
    if (!p) return;
    const price = Number(p.price) || 0;
    form.currency = p.currency;
    const item = { description: p.name, quantity: 1, unitPrice: price > 0 ? price : 0 };
    form.items = [item];
    cellTexts = [cellText(item)];
  }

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
    cellTexts = cellTexts.filter((_, i) => i !== index);
  }

  function setCell(index: number, field: 'quantity' | 'unitPrice', raw: string) {
    cellTexts = cellTexts.map((c, i) => (i === index ? { ...c, [field]: raw } : c));
    setItem(index, field, parseCell(raw));
  }

  // Kalkulasi total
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
    // The typed strings are the truth; the numbers in `form` are their
    // coerced copy, refreshed here in case a field was left empty.
    const payload: InvoiceInput = {
      ...form,
      items: form.items.map((it, i) => ({
        ...it,
        quantity: parseCell(cellTexts[i]?.quantity ?? ''),
        unitPrice: parseCell(cellTexts[i]?.unitPrice ?? '')
      }))
    };
    try {
      if (editingId === null) {
        await invoiceApi.create(payload);
      } else {
        await invoiceApi.update(editingId, payload);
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
    // No maximumFractionDigits: the currency decides. Forcing 0 showed
    // USD 1000.50 as $1,001 while the API and the invoice PDF kept the cents.
    return new Intl.NumberFormat(locale, { style: 'currency', currency }).format(n || 0);
  }

  /** Digits only: the ledger prints the currency as its own column/label. */
  function amount(n: number, currency: string): string {
    const locale = i18n.intlLocale();
    // Same decimals as the currency itself, minimum and maximum, so a ledger
    // column lines up ($2,220.00 above $1,000.50) instead of mixing 2220 and 1000.5.
    const digits = new Intl.NumberFormat(locale, { style: 'currency', currency }).resolvedOptions()
      .maximumFractionDigits;
    return new Intl.NumberFormat(locale, {
      minimumFractionDigits: digits,
      maximumFractionDigits: digits
    }).format(n || 0);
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

  // A ledger total may only add invoices in one currency. Adding IDR and USD
  // and printing the sum under an "IDR" label is a money bug, not a nicety.
  const ledgerTotals = $derived.by(() => {
    const byCurrency = new Map<string, number>();
    for (const inv of invoices) {
      const n = Number(inv.total) || 0;
      byCurrency.set(inv.currency, (byCurrency.get(inv.currency) ?? 0) + n);
    }
    return [...byCurrency.entries()].sort((a, b) => a[0].localeCompare(b[0]));
  });
</script>

<svelte:head>
  <title>{t('billing.title')} · fond</title>
</svelte:head>

<PageHeader title={t('billing.title')}>
  <button class="primary" onclick={startCreate} disabled={clients.length === 0}>
    + {t('invoices.add')}
  </button>
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && clients.length === 0}
  <p class="hint">{t('invoices.needClient')} <a href="/work">{t('nav.clients')}</a>.</p>
{/if}

<div class="crud-layout">
  <!-- INVOICE ACCOUNTING LEDGER TABLE -->
  <section class="ledger-section">
    {#if loading}
      <div class="loading-state">
        <div class="pulse-bar" aria-hidden="true"></div>
        <p class="muted">{t('app.loading')}</p>
      </div>
    {:else}
      <div class="ledger-header band-head">
        <span class="band-label">{t('invoices.title')}</span>
        <span class="band-figure">{invoices.length}</span>
      </div>

      {#if paymentsWarning}
        <p class="section-warn" role="status">{paymentsWarning}</p>
      {/if}

      <div class="ledger-scroll">
        <DataTable
          empty={invoices.length === 0}
          emptyText={t('invoices.empty')}
          emptyHint={t('invoices.emptyHint')}
          caption={t('invoices.title')}
        >
          {#snippet emptyAction()}
            <button
              type="button"
              class="primary"
              onclick={startCreate}
              disabled={clients.length === 0}
            >
              {t('invoices.add')}
            </button>
          {/snippet}
          {#snippet head()}
            <tr>
              <th>{t('invoices.number')}</th>
              <th>{t('invoices.client')}</th>
              <th class="status-col">{t('invoices.status')}</th>
              <th class="th-right">{t('invoices.total')}</th>
              <th class="th-right"></th>
            </tr>
          {/snippet}
          {#snippet body()}
            {#each invoices as inv (inv.id)}
              <tr class:editing={editingId === inv.id}>
                <td>
                  <span class="inv-number mono cell-primary">{inv.number}</span>
                  {#if inv.projectName}
                    <span class="inv-project-sub cell-secondary-line" title={inv.projectName}
                      >{inv.projectName}</span
                    >
                  {/if}
                </td>
                <td>
                  <span class="client-name cell-primary" title={inv.clientName}
                    >{inv.clientName}</span
                  >
                  <span class="date-sub mono cell-secondary-line"
                    >{t('invoices.issued')} {inv.issuedAt}</span
                  >
                </td>
                <td class="st-cell status-col">
                  <StatusMark status={inv.status} />
                  {#if inv.overdue}
                    <span class="overdue-mark">{t('invoices.overdue')}</span>
                  {/if}
                </td>
                <td class="td-right r-amt cell-amount mono">
                  <span class="curr-tag">{inv.currency}</span>
                  <span class="amt-figure">{inv.total.toLocaleString(i18n.intlLocale())}</span>
                </td>
                <td class="table-actions">
                  <a
                    class="action-btn pdf-btn"
                    href={invoiceApi.pdfUrl(inv.id)}
                    target="_blank"
                    rel="noopener"
                    title="PDF"
                  >
                    {t('invoices.pdf')}
                  </a>

                  {#if inv.status === 'draft'}
                    <button class="action-btn send-btn" onclick={() => setStatus(inv, 'sent')}>
                      {t('invoices.send')}
                    </button>
                  {:else if inv.status === 'sent' || inv.status === 'paid'}
                    <button class="action-btn pay-btn" onclick={() => openPay(inv)}>
                      {t('invoices.pay')}
                    </button>
                  {/if}

                  <button class="action-btn" onclick={() => startEdit(inv)}>
                    {t('common.edit')}
                  </button>
                  <button class="action-btn danger" onclick={() => (pendingDelete = inv)}>
                    {t('common.delete')}
                  </button>
                </td>
              </tr>
            {/each}
          {/snippet}
        </DataTable>
      </div>
      {#if invoices.length > 0}
        <!-- The total closes the ledger: the receipt's last line, on the rule. -->
        <div class="ledger-total">
          <span class="visually-hidden">{t('invoices.ledgerTotal')}</span>
          {#each ledgerTotals as [currency, total] (currency)}
            <span class="total-currency mono">{currency}</span>
            <span class="total-figure mono">{amount(total, currency)}</span>
          {/each}
        </div>
        <p class="scroll-hint">{t('common.scrollHint')}</p>
      {/if}
    {/if}
  </section>

  <!-- DESKTOP FORM PANEL -->
  <aside class="panel desktop-form-panel">
    {@render invoiceFormSnippet()}
  </aside>
</div>

<!-- MOBILE BOTTOM SHEET MODAL UNTUK FORM -->
<Modal
  open={mobileFormOpen}
  title={editingId === null
    ? t('billing.new')
    : `${t('billing.edit')} ${invoices.find((i) => i.id === editingId)?.number ?? ''}`}
  onClose={() => {
    mobileFormOpen = false;
    if (editingId !== null) cancel();
  }}
>
  {@render invoiceFormSnippet(true)}
</Modal>

{#snippet invoiceFormSnippet(inModal = false)}
  <form onsubmit={submit} class="invoice-form">
    <!-- Inside the modal the dialog already names the form; a second identical
         heading stacked under it reads as two forms. The panel has no title of
         its own, so it keeps this one. -->
    {#if !inModal}
      <div class="form-head">
        <h2>
          {editingId === null
            ? t('billing.new')
            : `${t('billing.edit')} ${invoices.find((i) => i.id === editingId)?.number ?? ''}`}
        </h2>
      </div>
    {/if}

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

    <div class="grid-2">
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
          placeholder={form.currency === 'IDR' ? '1.0' : '16000'}
        />
      </FormField>
    </div>

    <div class="grid-2">
      <FormField label={t('invoices.issued')}>
        <input type="date" bind:value={form.issuedAt} required />
      </FormField>
      <FormField label={t('invoices.dueDays')} hint={t('invoices.terms')}>
        <input type="number" min="0" step="1" bind:value={form.dueDays} required />
      </FormField>
    </div>

    <!-- TACTILE LINE ITEMS JOURNAL -->
    <fieldset class="line-items-fieldset">
      <div class="items-header">
        <legend class="band-label">{t('invoices.lineItems')}</legend>
        <span class="mono items-count">{form.items.length}</span>
      </div>

      <div class="items-list">
        {#each form.items as item, i (i)}
          {@const cell = cellTexts[i] ?? cellText(item)}
          {@const rowSubtotal = parseCell(cell.quantity) * parseCell(cell.unitPrice)}
          <div class="item-row">
            <div class="item-main">
              <input
                class="item-desc"
                placeholder={t('invoices.itemDesc')}
                aria-label={t('invoices.itemDesc')}
                value={item.description}
                oninput={(e) => setItem(i, 'description', e.currentTarget.value)}
                required
                maxlength="500"
              />
            </div>
            <div class="item-calc-group">
              <div class="field-compact">
                <span class="mini-label">{t('invoices.qty')}</span>
                <input
                  class="item-qty mono"
                  type="text"
                  inputmode="decimal"
                  value={cell.quantity}
                  oninput={(e) => setCell(i, 'quantity', e.currentTarget.value)}
                  aria-label={t('invoices.qty')}
                  required
                />
              </div>
              <div class="field-compact">
                <span class="mini-label">{t('invoices.unitPrice')}</span>
                <input
                  class="item-price mono"
                  type="text"
                  inputmode="decimal"
                  value={cell.unitPrice}
                  oninput={(e) => setCell(i, 'unitPrice', e.currentTarget.value)}
                  aria-label={t('invoices.unitPrice')}
                  required
                />
              </div>
              <div class="item-total-preview mono">
                <span class="mini-label">{t('invoices.lineTotal')}</span>
                <span class="calc-val">{money(rowSubtotal, form.currency)}</span>
              </div>
              <button
                type="button"
                class="item-remove-btn"
                onclick={() => removeItem(i)}
                disabled={form.items.length <= 1}
                aria-label={t('invoices.removeItem')}
                title={t('invoices.removeItem')}
              >
                ×
              </button>
            </div>
          </div>
        {/each}
      </div>

      <button type="button" class="add-item-btn" onclick={addItem}>
        + {t('invoices.addItem')}
      </button>
    </fieldset>

    <FormField label={t('invoices.tax')} hint={t('invoices.taxHint')}>
      <input
        type="number"
        min="0"
        max="1"
        step="0.01"
        bind:value={form.taxRate}
        placeholder="0.11"
      />
    </FormField>

    <FormField label={t('invoices.notes')}>
      <textarea bind:value={form.notes} rows="2"></textarea>
    </FormField>

    <!-- AUTO-CALCULATING TAX & TOTALS SUMMARY. role="group" because an
         aria-label on a bare div is ignored by every screen reader. -->
    <div class="totals-ledger" role="group" aria-label={t('invoices.summaryTitle')}>
      <div class="summary-line">
        <span class="summary-k">{t('invoices.subtotal')}</span>
        <span class="summary-v mono">{money(previewSubtotal, form.currency)}</span>
      </div>
      {#if (Number(form.taxRate) || 0) > 0}
        <div class="summary-line">
          <span class="summary-k"
            >{t('invoices.tax')} ({(Number(form.taxRate) * 100).toFixed(0)}%)</span
          >
          <span class="summary-v mono">{money(previewTax, form.currency)}</span>
        </div>
      {/if}
      {#if form.currency !== 'IDR' && form.exchangeRate && form.exchangeRate > 0}
        <div class="summary-line fx-line">
          <span class="summary-k"
            >≈ IDR (kurs {form.exchangeRate.toLocaleString(i18n.intlLocale())})</span
          >
          <span class="summary-v mono">{money(previewTotal * form.exchangeRate, 'IDR')}</span>
        </div>
      {/if}
      <div class="summary-line grand-total-line">
        <span class="grand-k">{t('invoices.grand')}</span>
        <span class="grand-v mono">{money(previewTotal, form.currency)}</span>
      </div>
    </div>

    <div class="form-actions">
      {#if editingId !== null}
        <button type="button" class="cancel-btn" onclick={cancel}>
          {t('common.cancel')}
        </button>
      {/if}
      <button class="primary save-btn" type="submit" disabled={saving || clients.length === 0}>
        {saving ? t('common.saving') : t('common.save')}
      </button>
    </div>
  </form>
{/snippet}

<!-- CONFIRM DELETE DIALOG -->
<ConfirmDialog
  open={pendingDelete !== null}
  title={t('invoices.deleteTitle')}
  message={t('invoices.deleteMessage', { number: pendingDelete?.number ?? '' })}
  confirmLabel={t('common.delete')}
  onConfirm={confirmDelete}
  onCancel={() => (pendingDelete = null)}
/>

<!-- PAYMENT REGISTRATION MODAL -->
<Modal
  open={payInvoice !== null}
  title={t('billing.paymentTitle', { number: payInvoice?.number ?? '' })}
  onClose={() => (payInvoice = null)}
>
  {#if payInvoice}
    <div class="payment-modal-head">
      <div class="pay-target-meta">
        <span class="inv-number mono">{payInvoice.number}</span>
        <span class="pay-client">{payInvoice.clientName}</span>
      </div>
      <div class="pay-amount-due mono">
        <span class="mini-label">{t('invoices.total')}</span>
        <strong class="pay-big-amt">{money(payInvoice.total, payInvoice.currency)}</strong>
      </div>
    </div>
  {/if}

  <form onsubmit={submitPay} class="payment-form">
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
    <div class="form-actions pay-actions">
      <button type="button" class="cancel-btn" onclick={() => (payInvoice = null)}>
        {t('common.cancel')}
      </button>
      <button class="primary save-btn" type="submit" disabled={payBusy}>
        {payBusy ? t('common.saving') : t('billing.savePayment')}
      </button>
    </div>
  </form>
</Modal>

<style>
  .hint {
    color: var(--text-muted);
    margin-bottom: var(--space-4);
  }

  .muted {
    color: var(--text-muted);
  }

  .mono {
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
  }

  .loading-state {
    padding: var(--space-5) 0;
  }

  /* Pending request only: composite-only pulse (scaleX + opacity), never width.
     Sits where the ledger renders so the page does not jump. */
  .pulse-bar {
    height: 3px;
    width: 6rem;
    background: var(--accent);
    margin-bottom: var(--space-2);
    transform-origin: left;
    animation: barPulse 1s ease-in-out infinite alternate;
  }

  @keyframes barPulse {
    from {
      opacity: 0.3;
      transform: scaleX(0.7);
    }
    to {
      opacity: 1;
      transform: scaleX(1);
    }
  }

  /* Two Column CRUD Layout */
  .crud-layout {
    display: grid;
    grid-template-columns: 1fr 24rem;
    gap: var(--space-5);
    align-items: start;
  }

  .ledger-section {
    min-width: 0;
  }

  .ledger-header {
    margin-bottom: var(--space-3);
    align-items: baseline;
  }

  /* The cells set the table's min-content, and at 1440 that floor was 737px
     inside a 728px track (S6 audit F3), so 9px of the table sat outside the
     wrapper and the closing rule stopped short of the table edge. Trimming the
     inline padding to 0.5rem lowers the floor to ~705px, so the table fills
     the track exactly. Below 720px the table still needs the wrapper. */
  .ledger-scroll :global(table th),
  .ledger-scroll :global(table td) {
    padding-left: 0.5rem;
    padding-right: 0.5rem;
  }

  /* The ledger's closing line. The 2px ink rule is a pseudo-element, not a
     border, because a border cannot be scaled and this rule has to draw once
     from the left. Rule width == table width at desktop. */
  .ledger-total {
    position: relative;
    margin-top: var(--space-4);
    padding-top: var(--space-3);
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    align-items: baseline;
    gap: var(--space-2);
  }

  .ledger-total::before {
    content: '';
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 2px;
    background: var(--text);
    transform-origin: left;
    animation: totalDraw var(--motion-slow) both;
  }

  @keyframes totalDraw {
    from {
      transform: scaleX(0);
    }
    to {
      transform: scaleX(1);
    }
  }

  /* Must sit after both animated rules: same specificity, so a block placed
     earlier loses the cascade and never cancels anything. */
  @media (prefers-reduced-motion: reduce) {
    .pulse-bar,
    .ledger-total::before {
      animation: none;
    }
  }

  .total-currency {
    font-size: var(--fs-data);
    color: var(--text-muted);
    letter-spacing: var(--tracking-data);
  }

  .total-figure {
    font-size: var(--fs-h2);
    font-weight: 600;
    letter-spacing: var(--tracking-heading);
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  /* One currency per closing line; a second currency wraps to its own line
     instead of sharing one baseline with the first. */
  .total-currency + .total-figure {
    margin-right: var(--space-2);
  }

  /* Invoice Table Cells */
  .inv-number {
    font-size: var(--fs-body);
    font-weight: 700;
    color: var(--text);
    display: block;
    letter-spacing: var(--tracking-heading);
    /* One line: a wrapped invoice number wastes the sticky column on a phone. */
    white-space: nowrap;
  }

  .inv-project-sub {
    font-size: var(--fs-data);
    color: var(--text-muted);
    display: block;
    max-width: 11rem;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  /* One line per row: a five-line client name made every invoice 200px tall. */
  .client-name {
    font-weight: 500;
    display: block;
    max-width: 15rem;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .date-sub {
    font-size: var(--fs-data);
    color: var(--text-muted);
    white-space: nowrap;
  }

  /* §5: the payments-down line is the only explanation, and it is a line, not
     a box: box budget on this screen is zero. */
  .section-warn {
    margin: 0 0 var(--space-2);
    padding: 0 0 var(--space-2);
    border: 0;
    border-bottom: 1px solid color-mix(in srgb, var(--danger) 30%, var(--line));
    border-radius: 0;
    background: none;
    color: var(--danger);
    font-size: var(--fs-data);
  }

  /* Status is a dot plus a word. Only overdue carries terracotta, and it is
     the only terracotta object in tbody. */
  .st-cell {
    white-space: nowrap;
  }

  .overdue-mark {
    display: block;
    width: fit-content;
    margin-top: var(--space-1);
    padding-top: 3px;
    border-top: 2px solid var(--accent);
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    font-weight: 600;
    letter-spacing: var(--tracking-data);
    color: var(--accent);
  }

  .r-amt {
    font-size: var(--fs-body);
    font-weight: 700;
    white-space: nowrap;
  }

  .curr-tag {
    font-size: var(--fs-data);
    color: var(--text-muted);
    margin-right: 0.2rem;
  }

  .amt-figure {
    font-variant-numeric: tabular-nums;
  }

  .th-right,
  .td-right {
    text-align: right;
  }

  .table-actions {
    white-space: nowrap;
    text-align: right;
  }

  .action-btn {
    min-height: 28px;
    padding: 0.15rem 0.5rem;
    font-size: var(--fs-data);
  }

  .pdf-btn {
    font-family: var(--font-mono);
    font-weight: 600;
    /* Rule 3: terracotta is meaning, not paint. Row actions are ink. */
    color: var(--text);
  }

  /* Rule 3: the only colours on this screen are the overdue mark and a paid
     status (§2.4). The global button.danger and a green .pay-btn put eight red
     and seven green controls in tbody, so the action column read as a button
     wall and the accent budget of two was blown. Intent stays on hover. */
  .pay-btn,
  .action-btn.danger {
    border-color: var(--line);
    color: var(--text);
    font-weight: 600;
  }

  .pay-btn:hover {
    border-color: var(--ok);
    color: var(--ok);
  }

  .action-btn.danger:hover {
    border-color: var(--danger);
    color: var(--danger);
  }

  /* Desktop Form Panel: no box, the form head rule is the only separation. */
  .desktop-form-panel {
    padding: 0;
    position: sticky;
    top: var(--space-4);
  }

  .form-head {
    margin-bottom: var(--space-3);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .form-head h2 {
    font-size: var(--fs-h3);
    margin: var(--space-1) 0 0;
  }

  .invoice-form {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }

  .grid-2 {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-3);
  }

  /* Tactile Line Items */
  .line-items-fieldset {
    border: 0;
    border-top: 1px solid var(--line);
    border-radius: 0;
    padding: var(--space-3) 0 0;
    margin: var(--space-2) 0;
    background: none;
  }

  .items-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: var(--space-2);
  }

  .items-header legend {
    font-size: var(--fs-data);
    padding: 0;
  }

  .items-count {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .items-list {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    margin-bottom: var(--space-3);
  }

  .item-row {
    background: none;
    border: 0;
    border-bottom: 1px solid var(--line);
    border-radius: 0;
    padding: var(--space-2) 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .item-desc {
    width: 100%;
    font-size: var(--fs-body);
  }

  .item-calc-group {
    display: grid;
    grid-template-columns: 4.5rem 6.5rem 1fr 2rem;
    gap: var(--space-2);
    align-items: flex-end;
  }

  .field-compact {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .mini-label {
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    font-weight: 600;
  }

  .item-qty,
  .item-price {
    font-size: var(--fs-data);
    padding: 0.35rem 0.45rem;
  }

  .item-total-preview {
    display: flex;
    flex-direction: column;
    gap: 2px;
    padding-bottom: 0.35rem;
    text-align: right;
  }

  .calc-val {
    font-size: var(--fs-data);
    font-weight: 700;
    color: var(--text);
  }

  .item-remove-btn {
    min-height: 32px;
    padding: 0;
    font-size: var(--fs-h3);
    line-height: 1;
    color: var(--danger);
    background: none;
    border: 1px solid transparent;
  }

  .item-remove-btn:hover:not(:disabled) {
    background: var(--danger-soft);
    border-color: color-mix(in srgb, var(--danger) 30%, transparent);
  }

  .add-item-btn {
    align-self: flex-start;
    min-height: 32px;
    padding: 0.2rem 0.6rem;
    font-size: var(--fs-data);
    background: var(--surface);
  }

  /* Totals Ledger Breakdown */
  .totals-ledger {
    background: none;
    border: 0;
    border-top: 2px solid var(--text);
    border-radius: 0;
    padding: var(--space-3) 0 0;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .summary-line {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    font-size: var(--fs-body);
  }

  .summary-k {
    color: var(--text-muted);
  }

  .summary-v {
    font-weight: 600;
  }

  .fx-line {
    font-size: var(--fs-data);
    color: var(--text-muted);
    border-top: 1px dashed var(--line);
    padding-top: var(--space-1);
  }

  .grand-total-line {
    border-top: 1px solid var(--line);
    padding-top: var(--space-2);
    margin-top: var(--space-1);
  }

  .grand-k {
    font-size: var(--fs-h3);
    font-weight: 700;
  }

  .grand-v {
    font-size: var(--fs-h2);
    font-weight: 800;
    color: var(--accent);
  }

  .form-actions {
    display: flex;
    justify-content: flex-end;
    gap: var(--space-2);
    margin-top: var(--space-3);
  }

  .cancel-btn,
  .save-btn {
    min-width: 5.5rem;
  }

  /* Payment Modal Header */
  .payment-modal-head {
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: var(--space-3);
    margin-bottom: var(--space-4);
    display: flex;
    justify-content: space-between;
    align-items: center;
  }

  .pay-target-meta {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .pay-client {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .pay-amount-due {
    text-align: right;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .pay-big-amt {
    font-size: var(--fs-h3);
    color: var(--ok);
  }

  .payment-form {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }

  .pay-actions {
    margin-top: var(--space-3);
    padding-top: var(--space-3);
    border-top: 1px solid var(--line);
  }

  /* Responsive & Touch Screen (<860px, <640px, <400px) */
  /* Below 1420 the ledger needs 705 + 24 gap + 384 form = 1113px of track, so a
     two-column CRUD at 1280 clips the ledger (S7: .wrap 568 against a 705 floor,
     action column cut, total rule 137px short). One column keeps the ledger
     whole and the modal form still creates and edits. */
  @media (min-width: 861px) and (max-width: 1420px) {
    .crud-layout {
      grid-template-columns: 1fr;
    }
    .desktop-form-panel {
      display: none;
    }
  }

  @media (max-width: 860px) {
    .crud-layout {
      grid-template-columns: 1fr;
    }
    .desktop-form-panel {
      display: none;
    }
  }

  @media (pointer: coarse) {
    .action-btn {
      min-height: 44px;
      min-width: 44px;
      padding: 0.4rem 0.75rem;
    }
    .item-remove-btn {
      min-height: 44px;
      min-width: 44px;
    }
    .add-item-btn {
      min-height: 44px;
    }
    .cancel-btn,
    .save-btn {
      min-height: 44px;
    }
  }

  @media (max-width: 640px) {
    .grid-2 {
      grid-template-columns: 1fr;
      gap: var(--space-3);
    }
    .item-calc-group {
      grid-template-columns: 1fr 1fr;
    }
    .item-total-preview {
      grid-column: span 2;
      text-align: left;
    }
    .item-remove-btn {
      grid-column: span 2;
      justify-self: end;
    }
    .form-actions {
      flex-direction: column-reverse;
      gap: var(--space-2);
    }
    .cancel-btn,
    .save-btn {
      width: 100%;
      min-height: 44px;
    }
  }

  @media (max-width: 400px) {
    .ledger-header {
      flex-direction: column;
      align-items: flex-start;
      gap: var(--space-1);
    }
    .payment-modal-head {
      flex-direction: column;
      align-items: flex-start;
      gap: var(--space-2);
    }
    .pay-amount-due {
      text-align: left;
    }
  }
  /* On a phone the ledger scrolls sideways. Keep the invoice number pinned so
     the row still has an identity, and say out loud that it scrolls. */
  .scroll-hint {
    display: none;
    margin: var(--space-2) 0 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  @media (max-width: 720px) {
    .ledger-scroll :global(.wrap) {
      scrollbar-width: thin;
    }
    .ledger-scroll :global(th:first-child),
    .ledger-scroll :global(td:first-child) {
      position: sticky;
      left: 0;
      background: var(--surface);
      z-index: 1;
    }
    .scroll-hint {
      display: block;
    }
  }
</style>
