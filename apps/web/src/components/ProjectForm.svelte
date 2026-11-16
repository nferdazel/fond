<script lang="ts">
  import { ApiError } from '$lib/api';
  import { projectApi } from '$lib/projects';
  import { t, i18n } from '$lib/i18n.svelte';
  import type { Project, ProjectInput } from '$lib/types';
  import FormField from '$components/FormField.svelte';

  let {
    project = null,
    clientId = null,
    onSaved,
    onError,
    onCancel
  }: {
    project?: Project | null;
    clientId: number | null;
    onSaved: () => void;
    onError: (msg: string) => void;
    onCancel?: () => void;
  } = $props();

  let form = $state<ProjectInput>(empty());
  let saving = $state(false);

  // Tarif per jam dihitung (tidak editable).
  const derivedRate = $derived.by(() => {
    const price = Number(form.price) || 0;
    const hours = Number(form.hours) || 0;
    if (price <= 0 || hours <= 0) return '-';
    const rate = price / hours;
    return `${form.currency} ${rate.toLocaleString(i18n.intlLocale(), { maximumFractionDigits: 2 })} / ${t('projects.hourShort')}`;
  });

  function empty(): ProjectInput {
    return {
      clientId,
      name: '',
      status: 'active',
      price: null,
      hours: null,
      currency: 'IDR',
      startedAt: null,
      endedAt: null
    };
  }

  $effect(() => {
    if (project) {
      form = {
        clientId: project.clientId,
        name: project.name,
        status: project.status,
        price: project.price,
        hours: project.hours,
        currency: project.currency,
        startedAt: project.startedAt,
        endedAt: project.endedAt
      };
    } else {
      form = empty();
    }
  });

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    saving = true;
    try {
      const body: ProjectInput = {
        ...form,
        clientId: form.clientId ?? clientId,
        price: form.price ?? null,
        hours: form.hours ?? null,
        startedAt: form.startedAt || null,
        endedAt: form.endedAt || null
      };
      if (project) await projectApi.update(project.id, body);
      else await projectApi.create(body);
      onSaved();
    } catch (err) {
      onError(err instanceof ApiError ? err.message : t('auth.error'));
    } finally {
      saving = false;
    }
  }
</script>

<form onsubmit={submit}>
  <FormField label={t('projects.name')}>
    <input bind:value={form.name} required maxlength="200" />
  </FormField>
  <div class="row">
    <FormField label={t('projects.status')}>
      <select bind:value={form.status}>
        <option value="active">{t('status.active')}</option>
        <option value="paused">{t('status.paused')}</option>
        <option value="done">{t('status.done')}</option>
      </select>
    </FormField>
    <FormField label={t('projects.currency')}>
      <select bind:value={form.currency}>
        <option value="IDR">IDR</option>
        <option value="USD">USD</option>
      </select>
    </FormField>
  </div>
  <div class="row">
    <FormField label={t('projects.price')}>
      <input type="number" min="0" step="1000" bind:value={form.price} />
    </FormField>
    <FormField label={t('projects.hours')}>
      <input type="number" min="0" step="0.5" bind:value={form.hours} />
    </FormField>
  </div>
  <div class="rate-instrument" aria-live="polite">
    <div class="rate-meta">
      <span class="band-label">{t('projects.rate')}</span>
      <span class="rate-hint">{t('projects.rateDerived')}</span>
    </div>
    <div class="rate-val mono">{derivedRate}</div>
  </div>
  <div class="row">
    <FormField label={t('projects.started')}>
      <input type="date" bind:value={form.startedAt} />
    </FormField>
    <FormField label={t('projects.ended')}>
      <input type="date" bind:value={form.endedAt} />
    </FormField>
  </div>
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
  .rate-instrument {
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: var(--space-3);
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
  }
  .rate-meta {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: var(--space-2);
  }
  .rate-hint {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }
  .rate-val {
    font-size: var(--fs-h3);
    font-weight: 700;
    color: var(--accent);
    letter-spacing: var(--tracking-heading);
  }
  .mono {
    font-family: var(--font-mono);
    font-variant-numeric: tabular-nums;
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
