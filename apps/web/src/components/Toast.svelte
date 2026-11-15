<script lang="ts">
  import { toast } from '$lib/toast.svelte';
  import { t } from '$lib/i18n.svelte';
</script>

<!-- aria-live: pembaca layar mengumumkan notifikasi tanpa memindahkan fokus. -->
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
    width: min(92vw, 26rem);
    pointer-events: none;
  }

  @media (max-width: 860px) {
    .toast-region {
      right: 50%;
      transform: translateX(50%);
      bottom: calc(64px + env(safe-area-inset-bottom) + var(--space-3));
      width: min(94vw, 24rem);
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
    border: 1px solid var(--line);
    border-left: 3px solid var(--accent);
    border-radius: var(--radius-sm);
    padding: var(--space-3) var(--space-4);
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
    background: var(--surface);
  }

  .toast-content {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-width: 0;
  }

  .toast-badge {
    font-size: var(--fs-micro);
    font-weight: 700;
    padding: 1px 4px;
    border-radius: 2px;
    background: var(--accent-soft);
    color: var(--accent);
    border: 1px solid var(--accent);
    letter-spacing: 0.05em;
    flex-shrink: 0;
  }

  .toast-card.err .toast-badge {
    background: var(--danger-soft);
    color: var(--danger);
    border-color: var(--danger);
  }

  .toast-text {
    font-size: 0.88rem;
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
    font-size: 0.82rem;
    min-height: 32px;
    min-width: 32px;
    padding: 0;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    border-radius: 2px;
    cursor: pointer;
    flex-shrink: 0;
    transition:
      color var(--motion),
      background-color var(--motion);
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
