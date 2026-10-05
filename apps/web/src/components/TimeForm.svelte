<script lang="ts">
  import { ApiError } from '$lib/api';
  import { timeEntryApi } from '$lib/timeEntries';
  import { t } from '$lib/i18n.svelte';
  import type { TimeEntry, TimeEntryInput } from '$lib/types';
  import FormField from '$components/FormField.svelte';

  let {
    entry = null,
    projectId = null,
    onSaved,
    onError
  }: {
    entry?: TimeEntry | null;
    projectId: number | null;
    onSaved: () => void;
    onError: (msg: string) => void;
  } = $props();

  function today(): string {
    return new Date().toISOString().slice(0, 10);
  }

  let form = $state<TimeEntryInput>(empty());
  let hours = $state('');
  let saving = $state(false);
  let localError = $state('');

  function empty(): TimeEntryInput {
    return { projectId, workDate: today(), minutes: 0, description: '', billable: true };
  }

  $effect(() => {
    if (entry) {
      form = {
        projectId: entry.projectId,
        workDate: entry.workDate,
        minutes: entry.minutes,
        description: entry.description ?? '',
        billable: entry.billable
      };
      hours = String(Math.round((entry.minutes / 60) * 100) / 100);
    } else {
      form = empty();
      hours = '';
    }
  });

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    localError = '';
    const mins = Math.round((parseFloat(hours) || 0) * 60);
    if (mins <= 0) {
      localError = t('time.invalidDuration');
      return;
    }
    saving = true;
    try {
      const body: TimeEntryInput = {
        ...form,
        projectId: form.projectId ?? projectId,
        minutes: mins,
        description: form.description || undefined
      };
      if (entry) await timeEntryApi.update(entry.id, body);
      else await timeEntryApi.create(body);
      onSaved();
    } catch (err) {
      onError(err instanceof ApiError ? err.message : t('auth.error'));
    } finally {
      saving = false;
    }
  }
</script>

<form onsubmit={submit}>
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

  {#if localError}
    <p class="error" role="alert">{localError}</p>
  {/if}

  <div class="form-actions">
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
  :global(input[type='checkbox']) {
    width: auto;
    min-height: 0;
  }
  .error {
    margin: 0;
    color: var(--danger);
  }
</style>
