<script lang="ts">
  import { t } from '$lib/i18n.svelte';

  /**
   * One status vocabulary for the whole app: the word carries the state.
   * A dot beside the word was a second encoding of the same thing, so it is
   * gone; `Paid`/`Done`/`Completed` take --ok, everything else is ink.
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
  /* A status is a word in the frame, not a pill: the shape carried no
     information that the word does not. Only a failure keeps the mark. */
  .status-mark {
    display: inline-block;
    font-size: var(--fs-body);
    color: var(--text-muted);
    white-space: nowrap;
  }

  .status-mark.is-done,
  .status-mark.is-completed,
  .status-mark.is-paid {
    color: var(--ok);
  }

  .status-mark.is-void {
    color: var(--mark);
    font-weight: 600;
  }
</style>
