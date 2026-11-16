<script lang="ts">
  import { t } from '$lib/i18n.svelte';

  /**
   * One status vocabulary for the whole app: a 6px dot, then the word in
   * sentence case. The dot carries the state, the word says it again.
   */
  let { status }: { status: string } = $props();

  const labels = $derived<Record<string, string>>({
    active: t('status.active'),
    paused: t('status.paused'),
    done: t('status.done'),
    in_progress: t('status.inProgress'),
    completed: t('status.completed'),
    planned: t('status.planned'),
    draft: t('invstatus.draft'),
    sent: t('invstatus.sent'),
    paid: t('invstatus.paid'),
    void: t('invstatus.void')
  });
</script>

<span class="status-mark is-{status}">{labels[status] ?? status}</span>

<style>
  .status-mark {
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
    width: 100%;
    font-size: var(--fs-data);
    color: var(--text);
    white-space: nowrap;
  }

  .status-mark::before {
    content: '';
    flex: none;
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--text-muted);
  }

  .status-mark.is-active::before,
  .status-mark.is-in_progress::before,
  .status-mark.is-sent::before {
    background: var(--accent);
  }

  .status-mark.is-done::before,
  .status-mark.is-completed::before,
  .status-mark.is-paid::before {
    background: var(--ok);
  }

  .status-mark.is-void::before {
    background: var(--danger);
  }
</style>
