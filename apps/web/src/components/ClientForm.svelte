<script lang="ts">
  import { ApiError } from '$lib/api';
  import { clientApi } from '$lib/clients';
  import { t } from '$lib/i18n.svelte';
  import type { Client, ClientInput } from '$lib/types';
  import FormField from '$components/FormField.svelte';

  let {
    client = null,
    onSaved,
    onError,
    onCancel
  }: {
    client?: Client | null;
    onSaved: () => void;
    onError: (msg: string) => void;
    onCancel?: () => void;
  } = $props();

  let form = $state<ClientInput>(empty());
  let saving = $state(false);

  function empty(): ClientInput {
    return {
      name: '',
      email: '',
      phone: '',
      address: '',
      taxId: '',
      defaultCurrency: 'IDR',
      notes: ''
    };
  }

  // Isi form saat komponen dibuat / client berubah.
  $effect(() => {
    if (client) {
      form = {
        name: client.name,
        email: client.email ?? '',
        phone: client.phone ?? '',
        address: client.address ?? '',
        taxId: client.taxId ?? '',
        defaultCurrency: client.defaultCurrency,
        notes: client.notes ?? ''
      };
    }
  });

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    saving = true;
    try {
      if (client) await clientApi.update(client.id, form);
      else await clientApi.create(form);
      onSaved();
    } catch (err) {
      onError(err instanceof ApiError ? err.message : t('auth.error'));
    } finally {
      saving = false;
    }
  }
</script>

<form onsubmit={submit}>
  <FormField label={t('clients.name')}>
    <input bind:value={form.name} required maxlength="200" />
  </FormField>
  <FormField label={t('clients.email')}>
    <input type="email" bind:value={form.email} />
  </FormField>
  <div class="row">
    <FormField label={t('clients.phone')}>
      <input bind:value={form.phone} />
    </FormField>
    <FormField label={t('clients.taxId')}>
      <input bind:value={form.taxId} />
    </FormField>
  </div>
  <FormField label={t('clients.currency')}>
    <select bind:value={form.defaultCurrency}>
      <option value="IDR">IDR</option>
      <option value="USD">USD</option>
    </select>
  </FormField>
  <FormField label={t('clients.address')}>
    <textarea bind:value={form.address} rows="2"></textarea>
  </FormField>
  <FormField label={t('clients.notes')}>
    <textarea bind:value={form.notes} rows="2"></textarea>
  </FormField>
  <div class="form-actions">
    {#if onCancel}
      <button type="button" class="secondary" onclick={onCancel} disabled={saving}>
        {t('common.cancel')}
      </button>
    {/if}
    <button class="primary" type="submit" disabled={saving}>
      {saving ? t('common.saving') : t('common.save')}
    </button>
  </div>
</form>

<style>
  form {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }
  .row {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: var(--space-3);
  }
  .form-actions {
    display: flex;
    justify-content: flex-end;
    gap: var(--space-2);
    margin-top: var(--space-3);
    padding-top: var(--space-3);
    border-top: 1px solid var(--line);
  }
  .form-actions button {
    min-width: 5.5rem;
  }
  @media (max-width: 540px) {
    .row {
      grid-template-columns: 1fr;
      gap: var(--space-3);
    }
    .form-actions {
      flex-direction: column-reverse;
      gap: var(--space-2);
    }
    .form-actions button {
      width: 100%;
      min-height: 44px;
    }
  }
</style>
