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
  import { amount, currencyDigits, money, dayMonth } from '$lib/format';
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

  /** What has arrived per invoice, in that invoice's own currency. */
  let paidByInvoice = $state<Record<number, number>>({});
  let paymentsKnown = $state(true);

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

  let invoicesFailed = $state(false);
  let clientsFailed = $state(false);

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
    invoicesFailed = invs.status === 'rejected';
    clientsFailed = cls.status === 'rejected';
    // The payment list is the only source of what is still owed per invoice.
    // Without it the remaining amount is unknown, so the dialog must not open
    // with a guessed number.
    paymentsKnown = pays.status === 'fulfilled';
    const payments = pays.status === 'fulfilled' ? pays.value : [];
    const invoiceById = new Map(invoices.map((inv) => [inv.id, inv]));
    const byInvoice: Record<number, number> = {};
    for (const p of payments) {
      if (p.invoiceId === null) continue;
      const inv = invoiceById.get(p.invoiceId);
      if (!inv) continue;
      // Same rule as the server (`summary/repository.nim`): a payment in the
      // invoice currency counts its face amount; a payment in another currency
      // is converted at the invoice rate.
      const inInvoiceCurrency =
        p.currency === inv.currency
          ? Number(p.amount) || 0
          : (Number(p.amountIdr) || 0) / (Number(inv.exchangeRate) || 1);
      byInvoice[inv.id] = (byInvoice[inv.id] ?? 0) + inInvoiceCurrency;
    }
    paidByInvoice = byInvoice;
    // A list that failed names itself in its own panel. `error` stays for an
    // action that failed, so the two never print the same sentence twice.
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

  // ── Dialog pembayaran ──
  let payInvoice = $state<Invoice | null>(null);
  let payForm = $state({ paidAt: today(), amount: 0, method: '', note: '' });
  let payBusy = $state(false);

  /**
   * What is still owed on one invoice, in that invoice's currency.
   *
   * Never negative: an overpayment leaves nothing to collect.
   */
  function remainingOf(inv: Invoice): number {
    const total = Number(inv.total) || 0;
    const paid = paidByInvoice[inv.id] ?? 0;
    const digits = currencyDigits(inv.currency);
    const factor = 10 ** digits;
    // Round to the currency's own decimals so the dialog never offers a
    // fraction the currency cannot express.
    return Math.max(0, Math.round((total - paid) * factor) / factor);
  }

  /** Paid to date, in the invoice's currency, for the dialog's second figure. */
  function paidOf(inv: Invoice): number {
    const digits = currencyDigits(inv.currency);
    const factor = 10 ** digits;
    return Math.round((paidByInvoice[inv.id] ?? 0) * factor) / factor;
  }

  function openPay(inv: Invoice) {
    payInvoice = inv;
    // Never offer more than is still owed. When the payment list could not be
    // read, the remaining amount is unknown, so the field starts empty instead
    // of carrying a guessed total.
    payForm = {
      paidAt: today(),
      amount: paymentsKnown ? remainingOf(inv) : 0,
      method: '',
      note: ''
    };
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

  // A failed invoice read leaves the count unknown, not zero: "0 invoices" is a
  // fact the page does not have. The first read in flight is unknown for the
  // same reason, so the page strip prints an em dash until an answer lands.
  const invoicesKnown = $derived(cachedInvoices !== undefined || (!loading && !invoicesFailed));

  // Two figures per currency, never one sum: what is still owed, and what has
  // already come in. Both are derived from payments, not from all invoice
  // totals, because a paid invoice is neither owed nor outstanding.
  type CurrencyBalance = { currency: string; outstanding: number; paid: number };

  const ledgerBalances = $derived.by(() => {
    const byCurrency: Record<string, CurrencyBalance> = {};
    for (const inv of invoices) {
      const row = (byCurrency[inv.currency] ??= {
        currency: inv.currency,
        outstanding: 0,
        paid: 0
      });
      // Money that arrived on a later-voided invoice still arrived, so the paid
      // figure keeps it. Nothing is owed on a cancelled invoice, so outstanding
      // skips it.
      row.paid += paidOf(inv);
      if (inv.status === 'void') continue;
      row.outstanding += remainingOf(inv);
    }
    return Object.values(byCurrency).sort((a, b) => a.currency.localeCompare(b.currency));
  });
</script>

<svelte:head>
  <title>{t('billing.title')} · fond</title>
</svelte:head>

<h1 class="sr">{t('billing.title')}</h1>

<div class="page">
  <span><b>{t('billing.title')}</b></span>
  <div class="page__end">
    {#if invoicesKnown}
      <span>
        {invoices.length}
        {t('invoices.title').toLowerCase()} ·
        {currencyCount}
        {t('invoices.currencies')}
      </span>
    {/if}
    <button type="button" class="act" onclick={startCreate} disabled={clients.length === 0}>
      + {t('invoices.add')}
    </button>
  </div>
</div>

<ErrorBanner message={error} />

{#if !loading && !clientsFailed && clients.length === 0}
  <p class="state-line">
    <a class="link" href={resolve('/work')}>{t('invoices.needClient')}</a>
  </p>
{/if}

<div class="band content-band">
  <!-- THE LEDGER: one ruled invoice per row, money on its own currency -->
  <section class="panel ledger-section" aria-labelledby="inv-ledger">
    <div class="ph">
      <span class="lab" id="inv-ledger">{t('invoices.title')}</span>
      <div class="ledger-controls">
        <span class="meta">{loading || !invoicesKnown ? '—' : invoices.length}</span>
        <button
          type="button"
          class="act"
          aria-pressed={onlyLate}
          onclick={() => (onlyLate = !onlyLate)}
        >
          {onlyLate ? t('invoices.showAll') : t('invoices.onlyLate')}
        </button>
      </div>
    </div>

    {#if loading}
      <div aria-busy="true">
        <div class="skeleton tall" aria-hidden="true"></div>
        <div class="skeleton short" aria-hidden="true"></div>
      </div>
    {:else}
      {#if invoicesFailed}
        <p class="state-line">
          <b>{t('invoices.loadFailed')}</b>
          <button type="button" onclick={() => load(true)}>{t('common.reload')}</button>
        </p>
      {/if}
      {#if clientsFailed}
        <p class="state-line">
          <b>{t('work.clientsFailed')}</b>
          <button type="button" onclick={() => load(true)}>{t('common.reload')}</button>
        </p>
      {/if}

      {#if paymentsWarning}
        <p class="state-line" role="status">{paymentsWarning}</p>
      {/if}

      {#if invoicesFailed && invoices.length === 0}
        <!-- The line above already says what failed and offers the reload. -->
      {:else if visibleInvoices.length === 0}
        <div class="state-line">
          <p><b>{onlyLate ? t('invoices.noLate') : t('invoices.empty')}</b></p>
          <p>{onlyLate ? t('invoices.noLateHint') : t('invoices.emptyHint')}</p>
          {#if !onlyLate}
            <button type="button" onclick={startCreate} disabled={clients.length === 0}>
              {t('invoices.add')}
            </button>
          {/if}
        </div>
      {:else}
        <ol class="invoices">
          {#each visibleInvoices as inv (inv.id)}
            {@const when = dayMonth(inv.issuedAt)}
            <li class="inv" class:editing={editingId === inv.id}>
              <span class="when">{when.day}<em>{when.month}</em></span>
              <span class="who">{inv.clientName}</span>
              <span class="meta">
                <span class="inv-number">{inv.number}</span>
                {#if inv.projectName}
                  · {inv.projectName}{/if}
                {#if inv.overdue}<span class="late"> · {t('invoices.overdue')}</span>{/if}
              </span>
              <span class="state"><StatusMark status={inv.status} /></span>
              <span class="amt">
                <span class="curr-tag">{inv.currency}</span>{amount(inv.total, inv.currency)}
              </span>
              <div class="verbs">
                {#if inv.status === 'draft'}
                  <button type="button" class="act" onclick={() => setStatus(inv, 'sent')}>
                    {t('invoices.send')}
                  </button>
                {:else if inv.status === 'sent' && (!paymentsKnown || remainingOf(inv) > 0)}
                  <!-- A paid invoice has nothing left to pay; offering the verb
                       there recorded a second full payment in one click. -->
                  <button type="button" class="act" onclick={() => openPay(inv)}>
                    {t('invoices.pay')}
                  </button>
                {/if}
                <details class="rowmenu">
                  <summary aria-label="{t('common.more')} {inv.number}">⋯</summary>
                  <div class="rowmenu-panel">
                    <!-- eslint-disable svelte/no-navigation-without-resolve -- API path, not a route -->
                    <a
                      class="rowmenu-item"
                      href={invoiceApi.pdfUrl(inv.id)}
                      target="_blank"
                      rel="noopener"
                    >
                      {t('invoices.pdf')}
                    </a>
                    <!-- eslint-enable svelte/no-navigation-without-resolve -->
                    <button type="button" class="rowmenu-item" onclick={() => startEdit(inv)}>
                      {t('common.edit')}
                    </button>
                    <button
                      type="button"
                      class="rowmenu-item danger"
                      onclick={() => (pendingDelete = inv)}
                    >
                      {t('common.delete')}
                    </button>
                  </div>
                </details>
              </div>
            </li>
          {/each}
        </ol>

        <!-- Two figures per currency, each labelled: what is still owed and what
             has arrived. Never one sum, and never across currencies. Without the
             payment list both figures are unknown, so the warning above stands in
             for the table instead of printing a zero that is not true. -->
        {#if paymentsKnown}
          <table class="ledger-total">
            <caption class="visually-hidden">{t('invoices.ledgerTotal')}</caption>
            <thead>
              <tr>
                <th scope="col"><span class="visually-hidden">{t('invoices.currency')}</span></th>
                <th scope="col">{t('invoices.outstanding')}</th>
                <th scope="col">{t('invoices.paidToDate')}</th>
              </tr>
            </thead>
            <tbody>
              {#each ledgerBalances as row (row.currency)}
                <tr>
                  <th scope="row" class="total-currency">{row.currency}</th>
                  <td class="total-figure outstanding-figure">
                    {amount(row.outstanding, row.currency)}
                  </td>
                  <td class="total-figure">{amount(row.paid, row.currency)}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      {/if}
    {/if}
  </section>

  <!-- THE FORM: beside the ledger when the sheet has room, in the dialog when it does not -->
  <aside class="panel form-panel">
    {@render invoiceFormSnippet()}
  </aside>
</div>

<div class="foot">
  <span>{t('billing.currencyRule')}</span>
  <span>{t('billing.footLate')}</span>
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
      <div class="ph">
        <span class="lab">
          {editingId === null
            ? t('billing.new')
            : `${t('billing.edit')} ${invoices.find((i) => i.id === editingId)?.number ?? ''}`}
        </span>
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

    <!-- The amount is prefilled with what is still owed, and the two figures
         that produced it are written out. Without this line the dialog asked for
         the full total on an invoice that was already part paid. -->
    <dl class="pay-breakdown">
      <div>
        <dt>{t('invoices.remainingDue')}</dt>
        <dd class="mono">{money(remainingOf(payInvoice), payInvoice.currency)}</dd>
      </div>
      <div>
        <dt>{t('invoices.paidSoFar')}</dt>
        <dd class="mono">{money(paidOf(payInvoice), payInvoice.currency)}</dd>
      </div>
    </dl>
    {#if !paymentsKnown}
      <p class="state-line" role="status">{t('invoices.paymentsFailed')}</p>
    {/if}
  {/if}

  <form onsubmit={submitPay} class="payment-form">
    <FormField label={t('billing.paidAt')}>
      <input type="date" bind:value={payForm.paidAt} required />
    </FormField>
    <FormField label={t('billing.amount')}>
      <!-- 0.01, not 100: an IDR amount such as 2220 and any USD amount with
           cents is a valid payment, and the browser refused both. -->
      <input type="number" min="0" step="0.01" bind:value={payForm.amount} required />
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
  /* The ledger takes the sheet. The form stands beside it only where 22rem
     costs the rows nothing; below that the same form opens in the dialog. */
  .band.content-band {
    grid-template-columns: minmax(0, 1fr) 22rem;
  }

  @media (max-width: 1420px) {
    .band.content-band {
      grid-template-columns: minmax(0, 1fr);
    }

    /* Below the wide breakpoint the same form opens in the dialog. */
    .form-panel {
      display: none;
    }
  }

  .ledger-section {
    min-width: 0;
  }

  .ledger-controls {
    display: flex;
    align-items: baseline;
    gap: var(--fr-s4);
    flex-wrap: wrap;
  }

  /* A ledger of invoices: the day, the client with its facts, the state word,
     the money, and at the row's end the one verb the row offers. */
  .invoices {
    border-top: 1px solid var(--fr-grey);
  }

  .inv {
    display: grid;
    grid-template-columns: 52px minmax(0, 1fr) 88px auto;
    grid-template-areas:
      'd n s a'
      'd m s v';
    column-gap: var(--fr-s4);
    align-items: baseline;
    padding-block: var(--fr-s2);
    border-bottom: 1px solid var(--fr-grey);
  }

  .inv:last-child {
    border-bottom: 0;
  }

  .inv:hover {
    background: var(--fr-grey);
  }

  /* The row being edited stays marked after the pointer leaves it. */
  .inv.editing .who {
    text-decoration: underline;
    text-decoration-thickness: 2px;
    text-underline-offset: 4px;
  }

  .inv .state {
    grid-area: s;
    text-align: right;
    white-space: nowrap;
  }

  .inv .verbs {
    grid-area: v;
    display: flex;
    justify-content: flex-end;
    align-items: center;
    gap: var(--fr-s3);
    font-size: var(--fr-t-label);
  }

  .inv .amt {
    white-space: nowrap;
  }

  .inv-number {
    font-variant-numeric: tabular-nums;
    color: var(--fr-ink);
  }

  .late {
    color: var(--mark);
    font-weight: 600;
  }

  .curr-tag {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    margin-right: 0.45em;
  }

  /* The balance: two labelled figures per currency, right-aligned under the
     money column. A table, because the labels are column heads and each row is
     one currency. */
  .ledger-total {
    width: 100%;
    margin-top: var(--fr-s5);
    border-top: 2px solid var(--fr-ink);
    border-collapse: collapse;
    table-layout: fixed;
  }

  .ledger-total th,
  .ledger-total td {
    padding: var(--fr-s2) 0;
    text-align: right;
    white-space: nowrap;
  }

  .ledger-total thead th {
    font-size: var(--fr-t-label);
    font-weight: 500;
    color: var(--fr-muted);
    border-bottom: 0;
    padding-bottom: 0;
  }

  /* The frame rules every table header, but a row label is not a column head;
     the row separator below is the only line a currency row needs. */
  .ledger-total tbody th {
    border-bottom: 0;
  }

  .ledger-total thead th:first-child {
    width: 5rem;
    text-align: left;
  }

  .ledger-total tbody tr + tr th,
  .ledger-total tbody tr + tr td {
    border-top: 1px solid var(--fr-grey);
  }

  .ledger-total .total-currency {
    text-align: left;
    font-size: var(--fr-t-label);
    font-weight: 500;
    color: var(--fr-muted);
  }

  .ledger-total .total-figure {
    min-width: 9ch;
    font-size: var(--fr-t-lede);
    font-weight: 600;
    font-variant-numeric: tabular-nums;
    color: var(--fr-ink);
  }

  /* What is still owed is the one figure that moves the decision, so it keeps
     full ink while the collected figure reads one step quieter. */
  .ledger-total .outstanding-figure {
    font-weight: 700;
  }

  /* The dialog repeats the two figures the prefilled amount came from. */
  .pay-breakdown {
    display: flex;
    gap: var(--fr-s6);
    margin: 0 0 var(--fr-s4);
    padding-top: var(--fr-s2);
    border-top: 1px solid var(--fr-grey);
  }

  .pay-breakdown div {
    min-width: 0;
  }

  .pay-breakdown dt {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
  }

  .pay-breakdown dd {
    margin: 0;
    font-size: var(--fr-t-body);
    font-weight: 600;
    font-variant-numeric: tabular-nums;
  }

  /* ── the form: the fields, ruled from the panel's own top line ── */
  .form-panel {
    padding-top: var(--fr-s3);
    position: sticky;
    top: var(--fr-s5);
  }

  .invoice-form {
    display: flex;
    flex-direction: column;
    gap: var(--fr-s4);
  }

  .grid-2 {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: var(--fr-s4);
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
    margin-bottom: var(--fr-s2);
  }

  .items-header legend {
    font-size: var(--fr-t-label);
    font-weight: 600;
    color: var(--fr-muted);
    padding: 0;
  }

  .items-count {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
  }

  .items-list {
    display: flex;
    flex-direction: column;
    gap: var(--fr-s3);
    margin-bottom: var(--fr-s3);
  }

  .item-row {
    display: flex;
    flex-direction: column;
    gap: var(--fr-s2);
  }

  .item-desc {
    width: 100%;
    font-size: var(--fr-t-body);
  }

  .item-calc-group {
    display: grid;
    grid-template-columns: 4rem 6rem minmax(0, 1fr) 2rem;
    gap: var(--fr-s3);
    align-items: end;
  }

  .field-compact {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .mini-label {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
    white-space: nowrap;
  }

  .item-qty,
  .item-price {
    font-family: var(--font-mono);
    font-size: var(--fr-t-label);
  }

  .item-total-preview {
    display: flex;
    flex-direction: column;
    gap: 2px;
    text-align: right;
    padding-bottom: var(--fr-s2);
  }

  .calc-val {
    font-size: var(--fr-t-label);
    color: var(--fr-ink);
    font-variant-numeric: tabular-nums;
  }

  .item-remove-btn {
    min-height: var(--control-sm);
    padding: 0;
    font-size: var(--fr-t-body);
    line-height: 1;
    color: var(--fr-muted);
  }

  .item-remove-btn:hover:not(:disabled) {
    color: var(--mark);
  }

  .add-item-btn {
    align-self: flex-start;
    font-size: var(--fr-t-label);
    color: var(--fr-ink);
  }

  /* Totals: label left, figure right, a rule between the rows. */
  .totals-ledger {
    display: flex;
    flex-direction: column;
    padding: 0;
    border-top: 1px solid var(--fr-grey);
  }

  .summary-line {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--fr-s4);
    padding-block: var(--fr-s1);
    border-bottom: 1px solid var(--fr-grey);
    font-size: var(--fr-t-label);
  }

  .summary-k {
    color: var(--fr-muted);
  }

  .summary-v {
    color: var(--fr-ink);
    font-variant-numeric: tabular-nums;
  }

  .fx-line {
    color: var(--fr-muted);
  }

  .grand-total-line {
    margin-top: var(--fr-s1);
    border-bottom: 2px solid var(--fr-ink);
  }

  .grand-k {
    font-size: var(--fr-t-label);
    color: var(--fr-ink);
  }

  .grand-v {
    font-size: var(--fr-t-lede);
    color: var(--fr-ink);
    font-variant-numeric: tabular-nums;
  }

  .form-actions {
    display: flex;
    justify-content: flex-end;
    align-items: baseline;
    gap: var(--fr-s4);
    margin-top: var(--fr-s2);
  }

  /* ── payment modal ── */
  .payment-modal-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--fr-s4);
    margin-bottom: var(--fr-s5);
    padding-bottom: var(--fr-s3);
    border-bottom: 1px solid var(--fr-grey);
  }

  .pay-target-meta {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .pay-client {
    font-size: var(--fr-t-label);
    color: var(--fr-muted);
  }

  .pay-amount-due {
    text-align: right;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .pay-big-amt {
    font-size: var(--fr-t-lede);
    font-weight: 400;
    color: var(--fr-ink);
    font-variant-numeric: tabular-nums;
  }

  .payment-form {
    display: flex;
    flex-direction: column;
    gap: var(--fr-s4);
  }

  .pay-actions {
    margin-top: var(--fr-s3);
  }

  @media (pointer: coarse) {
    .item-remove-btn,
    .add-item-btn {
      min-height: 44px;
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

    /* Phone: the row keeps the day on the left and stacks the rest beside it.
       No card, no rule beyond the one under the row. */
    .inv {
      grid-template-columns: 48px minmax(0, 1fr) auto;
      grid-template-areas:
        'd n s'
        'd m s'
        'd a a'
        'd v v';
      column-gap: var(--fr-s3);
      row-gap: 2px;
      padding-block: var(--fr-s3);
    }

    .inv .meta {
      white-space: normal;
    }

    .inv .amt {
      grid-area: a;
      text-align: left;
      margin-top: var(--fr-s1);
    }

    .inv .verbs {
      grid-area: v;
      justify-content: flex-start;
      margin-top: var(--fr-s2);
    }

    /* Here the verbs sit at the left edge, so the panel must open to the right
       of the button. Anchored right, it would leave the viewport. */
    .inv .rowmenu-panel {
      left: 0;
      right: auto;
    }

    /* The balance is a table at every width. On a phone the currency label
       takes only its own width, and the figures keep the tabular face. */
    .ledger-total thead th:first-child {
      width: 4rem;
    }

    .ledger-total .total-figure {
      font-size: var(--fr-t-body);
    }
  }
</style>
