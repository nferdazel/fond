<script lang="ts">
  import { onMount } from 'svelte';
  import { resolve } from '$app/paths';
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
  import { DESKTOP_PANEL } from '$lib/breakpoints';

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
      return window.matchMedia(DESKTOP_PANEL).matches;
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

  // The only filter this screen has: the late ones. It narrows the view, never
  // the data, so the balance below still closes over every invoice.
  let onlyLate = $state(false);
  const visibleInvoices = $derived(onlyLate ? invoices.filter((inv) => inv.overdue) : invoices);

  const currencyCount = $derived(new Set(invoices.map((inv) => inv.currency)).size);

  // A ledger total may only add invoices in one currency. Adding IDR and USD
  // and printing the sum under an "IDR" label is a money bug, not a nicety.
  const ledgerTotals = $derived.by(() => {
    // A plain record, not a Map: this accumulator never leaves the derivation, and
    // a mutable Map inside reactive code trips svelte/prefer-svelte-reactivity.
    const byCurrency: Record<string, number> = {};
    for (const inv of invoices) {
      const n = Number(inv.total) || 0;
      byCurrency[inv.currency] = (byCurrency[inv.currency] ?? 0) + n;
    }
    return Object.entries(byCurrency).sort((a, b) => a[0].localeCompare(b[0]));
  });
</script>

<svelte:head>
  <title>{t('billing.title')} · fond</title>
</svelte:head>

<PageHeader
  title={t('billing.title')}
  headline={t('page.billing.headline')}
  sub={`${invoices.length} ${t('invoices.title').toLowerCase()} · ${currencyCount} ${t('invoices.currencies')} · ${t('billing.currencyRule')}`}
>
  <button class="primary" type="button" onclick={startCreate} disabled={clients.length === 0}>
    + {t('invoices.add')}
  </button>
</PageHeader>

<ErrorBanner message={error} />

{#if !loading && clients.length === 0}
  <p class="hint">{t('invoices.needClient')} <a href={resolve('/work')}>{t('nav.clients')}</a>.</p>
{/if}

<div class="crud-layout">
  <!-- INVOICE ACCOUNTING LEDGER TABLE -->
  <section class="ledger-section">
    {#if loading}
      <div class="loading-state" aria-busy="true">
        <div class="draw-line" aria-hidden="true"></div>
        <p class="muted">{t('app.loading')}</p>
      </div>
    {:else}
      <div class="ledger-header band-head">
        <h2>{t('invoices.title')}</h2>
        <div class="ledger-controls">
          <button
            type="button"
            class="filter-btn"
            aria-pressed={onlyLate}
            onclick={() => (onlyLate = !onlyLate)}
          >
            {onlyLate ? t('invoices.showAll') : t('invoices.onlyLate')}
          </button>
        </div>
      </div>

      {#if paymentsWarning}
        <p class="section-warn" role="status">{paymentsWarning}</p>
      {/if}

      <div class="ledger-card">
        <div class="ledger-scroll">
          <DataTable
            empty={visibleInvoices.length === 0}
            emptyText={onlyLate ? t('invoices.noLate') : t('invoices.empty')}
            emptyHint={onlyLate ? t('invoices.noLateHint') : t('invoices.emptyHint')}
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
                <th class="th-right"><span class="visually-hidden">{t('common.more')}</span></th>
              </tr>
            {/snippet}
            {#snippet body()}
              {#each visibleInvoices as inv (inv.id)}
                <tr class:editing={editingId === inv.id}>
                  <td class="cell-number">
                    <span class="inv-number mono">{inv.number}</span>
                  </td>
                  <td class="cell-client">
                    <span class="client-name" title={inv.clientName}>{inv.clientName}</span>
                    <span class="client-sub">
                      {#if inv.projectName}
                        {inv.projectName} ·
                      {/if}
                      {t('invoices.issued')}
                      {inv.issuedAt}
                    </span>
                  </td>
                  <td class="st-cell status-col">
                    <StatusMark status={inv.status} />
                    {#if inv.overdue}
                      <span class="overdue-mark">{t('invoices.overdue')}</span>
                    {/if}
                  </td>
                  <td class="td-right r-amt">
                    <span class="curr-tag">{inv.currency}</span>
                    <span class="amt-figure">{amount(inv.total, inv.currency)}</span>
                  </td>
                  <td class="table-actions">
                    <!-- eslint-disable svelte/no-navigation-without-resolve -- API path, not a route -->
                    <a
                      class="action-btn pdf-btn"
                      href={invoiceApi.pdfUrl(inv.id)}
                      target="_blank"
                      rel="noopener"
                      title="PDF"
                    >
                      {t('invoices.pdf')}
                    </a>
                    <!-- eslint-enable svelte/no-navigation-without-resolve -->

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
      </div>
      {#if visibleInvoices.length > 0}
        <!-- The balance closes the ledger: one line per currency, never a sum. -->
        <div class="ledger-total">
          <span class="visually-hidden">{t('invoices.ledgerTotal')}</span>
          {#each ledgerTotals as [currency, total] (currency)}
            <div class="total-line">
              <span class="total-currency">{currency}</span>
              <span class="total-figure">{amount(total, currency)}</span>
            </div>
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
          <span class="summary-k">
            {t('invoices.tax')} ({(Number(form.taxRate) * 100).toFixed(0)}%)
          </span>
          <span class="summary-v mono">{money(previewTax, form.currency)}</span>
        </div>
      {/if}
      {#if form.currency !== 'IDR' && form.exchangeRate && form.exchangeRate > 0}
        <div class="summary-line fx-line">
          <span class="summary-k">
            ≈ IDR (kurs {form.exchangeRate.toLocaleString(i18n.intlLocale())})
          </span>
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
    font-size: var(--fs-data);
    margin: 0 0 var(--space-5);
  }

  .muted {
    color: var(--text-muted);
  }

  /* One hairline draws once while the band loads. No shimmer, no skeleton. */
  .loading-state {
    padding: var(--space-5) 0;
  }

  .draw-line {
    height: 1px;
    width: 100%;
    background: var(--text);
    transform-origin: left;
    animation: drawOnce var(--motion-slow) ease-out both;
    margin-bottom: var(--space-3);
  }

  @keyframes drawOnce {
    from {
      transform: scaleX(0.05);
    }
    to {
      transform: scaleX(1);
    }
  }

  /* Table on the left, the form on its own column when there is room. */
  .crud-layout {
    display: grid;
    grid-template-columns: 1fr 22rem;
    gap: var(--space-7);
    align-items: start;
  }

  @media (max-width: 1420px) {
    .crud-layout {
      grid-template-columns: minmax(0, 1fr);
    }

    /* Below the wide breakpoint the same form opens in the dialog. */
    .desktop-form-panel {
      display: none;
    }
  }

  .ledger-section {
    min-width: 0;
  }

  /* The ledger is one card, the same box as the client index on /work. */
  .ledger-card {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-card);
    padding: 0 var(--space-5) var(--space-3);
  }

  /* flex-end, not baseline: a baseline sits where the font's ascent puts it,
     so the fallback face moved this heading 1px against the controls. */
  .ledger-header {
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    gap: var(--space-4);
    flex-wrap: wrap;
    margin-bottom: var(--space-3);
  }

  .ledger-header h2 {
    font-family: var(--font-sans);
    font-weight: 600;
    font-size: var(--fs-body);
    letter-spacing: var(--tracking-heading);
  }

  .ledger-controls {
    display: flex;
    align-items: flex-end;
    gap: var(--space-5);
    flex-wrap: wrap;
  }

  .filter-btn {
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
  }

  .filter-btn[aria-pressed='true'] {
    color: var(--text);
    text-decoration: underline;
    text-underline-offset: 5px;
  }

  /* The table only scrolls on a phone; at 720 and up it fits. */
  .ledger-scroll {
    min-width: 0;
  }

  .inv-number {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    color: var(--text);
    white-space: nowrap;
  }

  .cell-client {
    min-width: 0;
  }

  .client-name {
    display: block;
    max-width: 16rem;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    font-size: var(--fs-body);
    color: var(--text);
  }

  .client-sub {
    display: block;
    margin-top: 2px;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  /* A date is one token: it wraps as a unit or not at all. */
  .sub-date {
    white-space: nowrap;
  }

  .st-cell {
    white-space: nowrap;
  }

  /* The one red string on the screen, and it says the word. Own line under the
     status so a pill never widens the column for every row. */
  .overdue-mark {
    display: block;
    width: fit-content;
    margin-top: 4px;
    padding: 1px 8px;
    border-radius: 999px;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--mark);
    background: var(--danger-soft);
    border: 1px solid var(--danger-line);
  }

  .r-amt {
    white-space: nowrap;
    font-variant-numeric: tabular-nums;
  }

  .curr-tag {
    font-size: var(--fs-data);
    color: var(--text-muted);
    margin-right: 0.45em;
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
    font-size: var(--fs-data);
  }

  /* Row actions stay text: C puts buttons in the page head and the card head,
     never a wall of boxes inside a table. */
  .table-actions .action-btn,
  .table-actions .pdf-btn {
    margin-left: var(--space-3);
    min-height: var(--control-sm);
    padding: 0;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    background: none;
    border: 0;
  }

  .table-actions .action-btn:hover,
  .table-actions .pdf-btn:hover {
    color: var(--text);
    background: var(--surface-2);
    text-decoration: none;
  }

  .table-actions .action-btn.danger:hover {
    color: var(--mark);
  }

  /* The balance: label left of the figure, right-aligned under the money column. */
  .ledger-total {
    margin-top: var(--space-5);
    display: flex;
    flex-direction: column;
    align-items: flex-end;
    gap: var(--space-2);
  }

  .total-line {
    display: flex;
    align-items: baseline;
    gap: var(--space-4);
  }

  .total-currency {
    font-size: var(--fs-data);
    letter-spacing: 0.02em;
    text-transform: uppercase;
    color: var(--text-muted);
  }

  .total-figure {
    min-width: 9ch;
    text-align: right;
    font-size: var(--fs-figure);
    font-weight: 600;
    font-variant-numeric: tabular-nums;
    letter-spacing: var(--tracking-heading);
    color: var(--text);
  }

  .section-warn {
    margin: 0 0 var(--space-3);
    color: var(--mark);
    font-size: var(--fs-data);
  }

  /* ── the form: the same fields, on a line instead of in a box ── */
  .desktop-form-panel {
    padding: var(--space-5);
    position: sticky;
    top: var(--space-5);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-card);
  }

  .form-head {
    margin-bottom: var(--space-4);
  }

  .form-head h2 {
    font-family: var(--font-sans);
    font-weight: 600;
    font-size: var(--fs-body);
    letter-spacing: var(--tracking-heading);
  }

  .invoice-form {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
  }

  .grid-2 {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: var(--space-4);
  }

  .line-items-fieldset {
    border: 0;
    padding: 0;
    margin: 0;
  }

  .items-header {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    margin-bottom: var(--space-2);
  }

  .items-header legend {
    font-size: var(--fs-data);
    font-weight: 600;
    color: var(--text-muted);
    padding: 0;
  }

  .items-count {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .items-list {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    margin-bottom: var(--space-3);
  }

  .item-row {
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
    grid-template-columns: 4rem 6rem minmax(0, 1fr) 2rem;
    gap: var(--space-3);
    align-items: end;
  }

  .field-compact {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .mini-label {
    font-size: var(--fs-data);
    color: var(--text-muted);
    white-space: nowrap;
  }

  .item-qty,
  .item-price {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
  }

  .item-total-preview {
    display: flex;
    flex-direction: column;
    gap: 2px;
    text-align: right;
    padding-bottom: var(--space-2);
  }

  .calc-val {
    font-size: var(--fs-data);
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  .item-remove-btn {
    min-height: var(--control-sm);
    padding: 0;
    font-size: var(--fs-h3);
    line-height: 1;
    color: var(--text-muted);
  }

  .item-remove-btn:hover:not(:disabled) {
    color: var(--mark);
  }

  .add-item-btn {
    align-self: flex-start;
    font-size: var(--fs-data);
    color: var(--text);
  }

  /* Totals: label left, figure right, no rule above them. */
  .totals-ledger {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    padding: 0;
  }

  .summary-line {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-4);
    font-size: var(--fs-data);
  }

  .summary-k {
    color: var(--text-muted);
  }

  .summary-v {
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  .fx-line {
    font-size: var(--fs-micro);
    color: var(--text-muted);
  }

  .grand-total-line {
    margin-top: var(--space-1);
  }

  .grand-k {
    font-size: var(--fs-data);
    color: var(--text);
  }

  .grand-v {
    font-size: var(--fs-h3);
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  .form-actions {
    display: flex;
    justify-content: flex-end;
    align-items: baseline;
    gap: var(--space-4);
    margin-top: var(--space-2);
  }

  /* ── payment modal ── */
  .payment-modal-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-4);
    margin-bottom: var(--space-5);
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
    font-weight: 400;
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  .payment-form {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
  }

  .pay-actions {
    margin-top: var(--space-3);
  }

  @media (pointer: coarse) {
    .action-btn,
    .pdf-btn,
    .filter-btn,
    .item-remove-btn,
    .add-item-btn {
      min-height: var(--control-touch);
    }
  }

  @media (max-width: 719px) {
    .grid-2 {
      grid-template-columns: minmax(0, 1fr);
    }

    .item-calc-group {
      grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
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
      align-items: stretch;
      gap: var(--space-2);
    }

    .form-actions button {
      width: 100%;
      min-height: var(--control-touch);
    }

    /* Phone: the row reflows into number + client + status left, total top
       right, actions bottom right. No card, no rule. */
    .ledger-scroll :global(table),
    .ledger-scroll :global(table thead),
    .ledger-scroll :global(table tbody) {
      display: block;
      width: 100%;
    }

    .ledger-scroll :global(table thead) {
      display: none;
    }

    .ledger-scroll :global(table tbody tr) {
      display: grid;
      grid-template-columns: minmax(0, 1fr) auto;
      grid-template-areas:
        'number total'
        'client status'
        'actions actions';
      column-gap: var(--space-4);
      row-gap: var(--space-1);
      padding: var(--space-4) 0;
    }

    .ledger-scroll :global(table tbody td) {
      display: block;
      padding: 0;
      border: 0;
    }

    .ledger-scroll :global(td.cell-number) {
      grid-area: number;
    }

    .ledger-scroll :global(td.cell-client) {
      grid-area: client;
    }

    .ledger-scroll :global(td.st-cell) {
      grid-area: status;
      text-align: right;
    }

    .ledger-scroll :global(td.r-amt) {
      grid-area: total;
    }

    .ledger-scroll :global(td.table-actions) {
      grid-area: actions;
      text-align: left;
      margin-top: var(--space-2);
    }

    .ledger-scroll :global(td.table-actions .action-btn),
    .ledger-scroll :global(td.table-actions .pdf-btn) {
      margin-left: 0;
      margin-right: var(--space-4);
    }

    .ledger-total {
      align-items: flex-start;
    }
  }

  .scroll-hint {
    display: none;
    margin: var(--space-2) 0 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }
</style>
