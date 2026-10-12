<script lang="ts">
  import { toast } from '$lib/toast.svelte';
  import { t } from '$lib/i18n.svelte';
</script>

<!-- aria-live: pembaca layar mengumumkan tanpa memindahkan fokus. -->
<div class="region" aria-live="polite" aria-atomic="true">
  {#if toast.message}
    <div class="toast" class:err={toast.kind === 'error'}>
      {toast.message}
      <button class="close" onclick={() => toast.clear()} aria-label={t('common.close')}>×</button>
    </div>
  {/if}
</div>

<style>
  .region {
    position: fixed;
    left: 50%;
    bottom: calc(72px + env(safe-area-inset-bottom));
    transform: translateX(-50%);
    z-index: 60;
    width: min(92vw, 28rem);
    pointer-events: none;
  }
  @media (min-width: 721px) {
    .region {
      bottom: var(--space-5);
    }
  }
  .toast {
    pointer-events: auto;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    background: var(--text);
    color: var(--canvas);
    border-radius: var(--radius-md);
    padding: var(--space-3) var(--space-4);
    font-size: 0.9rem;
    box-shadow: 0 8px 24px rgba(0, 0, 0, 0.25);
  }
  .toast.err {
    background: var(--danger);
    color: #fff;
  }
  .close {
    background: none;
    border: none;
    color: inherit;
    font-size: 1.1rem;
    min-height: 0;
    padding: 0 0.2rem;
    cursor: pointer;
  }
</style>
