<script lang="ts">
  import { toast } from '$lib/toast.svelte';
  import { t } from '$lib/i18n.svelte';
</script>

<!-- aria-live: screen readers announce the notice without moving focus. -->
<div class="toast-region" aria-live="polite" aria-atomic="true">
  {#if toast.message}
    <div class="toast-card" class:err={toast.kind === 'error'}>
      <div class="toast-content">
        <span class="toast-badge mono" aria-hidden="true">
          {toast.kind === 'error' ? 'ERR' : 'OK'}
        </span>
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
    right: var(--space-6);
    bottom: var(--space-5);
    z-index: 70;
    width: min(92vw, 24rem);
    pointer-events: none;
  }

  @media (max-width: 860px) {
    .toast-region {
      right: var(--space-4);
      left: var(--space-4);
      bottom: var(--space-4);
      width: auto;
    }
  }

  .toast-card {
    pointer-events: auto;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--control-line);
    border-left: 2px solid var(--accent);
    border-radius: var(--radius-sm);
    padding: var(--space-2) var(--space-3);
    box-shadow: 0 8px 24px rgba(0, 0, 0, 0.12);
    animation: toastPop 120ms cubic-bezier(0.16, 1, 0.3, 1);
  }

  @media (prefers-reduced-motion: reduce) {
    .toast-card {
      animation: none;
    }
  }

  .toast-card.err {
    border-left-color: var(--danger);
  }

  .toast-content {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-width: 0;
  }

  .toast-badge {
    font-size: var(--fs-data);
    font-weight: 500;
    padding: 1px 4px;
    border-radius: var(--radius-sm);
    background: var(--accent-soft);
    color: var(--accent);
    letter-spacing: var(--tracking-data);
    flex-shrink: 0;
  }

  .toast-card.err .toast-badge {
    background: var(--danger-soft);
    color: var(--danger);
  }

  .toast-text {
    font-size: var(--fs-data);
    font-weight: 500;
    line-height: 1.4;
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .toast-close {
    background: transparent;
    border: 1px solid transparent;
    color: var(--text-muted);
    font-size: var(--fs-data);
    min-height: 28px;
    min-width: 28px;
    padding: 0;
    border-radius: var(--radius-sm);
    flex-shrink: 0;
  }

  .toast-close:hover {
    color: var(--text);
    background: var(--surface-2);
    border-color: var(--line);
  }

  @media (pointer: coarse) {
    .toast-close {
      min-height: 44px;
      min-width: 44px;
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
