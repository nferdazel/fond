<script lang="ts">
  import { toast } from '$lib/toast.svelte';
  import { t } from '$lib/i18n.svelte';

  /**
   * aria-live: screen readers announce the notice without moving focus.
   * The notice is a sentence, so the OK/ERR badge is gone: the words say what
   * happened and --mark says it failed.
   */
</script>

<div class="toast-region" aria-live="polite" aria-atomic="true">
  {#if toast.message}
    <div class="toast-card" class:err={toast.kind === 'error'}>
      <div class="toast-content">
        <span class="toast-text">{toast.message}</span>
      </div>
      <button
        type="button"
        class="toast-close"
        onclick={() => toast.clear()}
        aria-label={t('common.close')}
      >
        ✕
      </button>
    </div>
  {/if}
</div>

<style>
  .toast-region {
    position: fixed;
    right: var(--page-pad);
    bottom: var(--space-5);
    z-index: 70;
    width: min(92vw, 24rem);
    pointer-events: none;
  }

  @media (max-width: 719px) {
    .toast-region {
      right: var(--space-4);
      left: var(--space-4);
      bottom: var(--space-4);
      width: auto;
    }
  }

  /* A floating object: the only kind allowed a fill and a shadow. */
  .toast-card {
    pointer-events: auto;
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
    background: var(--surface);
    color: var(--text);
    border-radius: 0;
    padding: var(--space-3) var(--space-4);
    box-shadow: var(--shadow-float);
    animation: toastPop 120ms cubic-bezier(0.16, 1, 0.3, 1);
  }

  @media (prefers-reduced-motion: reduce) {
    .toast-card {
      animation: none;
    }
  }

  .toast-card.err {
    color: var(--mark);
  }

  .toast-content {
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
    min-width: 0;
  }

  .toast-text {
    font-size: var(--fs-data);
    font-weight: 500;
    line-height: 1.4;
    color: inherit;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .toast-close {
    background: transparent;
    border: 0;
    color: var(--text-muted);
    font-size: var(--fs-data);
    min-height: var(--control-sm);
    min-width: var(--control-sm);
    padding: 0;
    flex-shrink: 0;
  }

  .toast-close:hover {
    color: var(--text);
  }

  @media (pointer: coarse) {
    .toast-close {
      min-height: var(--control-touch);
      min-width: var(--control-touch);
    }
  }

  @keyframes toastPop {
    from {
      opacity: 0;
      transform: translateY(6px);
    }
    to {
      opacity: 1;
      transform: translateY(0);
    }
  }
</style>
