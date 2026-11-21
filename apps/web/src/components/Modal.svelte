<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '$lib/i18n.svelte';
  import { createFocusTrap } from '$lib/focus-trap';

  /** Generic modal: overlay + panel, Escape, focus trap, focus returned on close. */
  let {
    open = false,
    title = '',
    onClose,
    children
  }: { open?: boolean; title?: string; onClose: () => void; children: Snippet } = $props();

  let panelEl: HTMLDivElement | undefined = $state();

  const trap = createFocusTrap(() => panelEl, onClose);

  $effect(() => {
    if (open) {
      trap.activate();
    } else {
      trap.deactivate();
    }
  });
</script>

<svelte:window onkeydown={open ? trap.onkeydown : undefined} />

{#if open}
  <!-- svelte-ignore a11y_click_events_have_key_events -->
  <div
    class="backdrop"
    role="presentation"
    onclick={(e) => {
      if (e.target === e.currentTarget) onClose();
    }}
  >
    <div
      bind:this={panelEl}
      class="modal"
      role="dialog"
      aria-modal="true"
      aria-label={title}
      tabindex="-1"
    >
      <div class="modal-header">
        {#if title}
          <h2>{title}</h2>
        {/if}
        <button type="button" class="modal-close" onclick={onClose} aria-label={t('common.close')}
          >×</button
        >
      </div>
      {@render children()}
    </div>
  </div>
{/if}

<style>
  .backdrop {
    position: fixed;
    inset: 0;
    background: color-mix(in srgb, #0b0e12 48%, transparent);
    display: flex;
    align-items: center;
    justify-content: center;
    padding: var(--space-4);
    z-index: 50;
  }

  .modal {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--control-line);
    border-radius: var(--radius-lg);
    padding: var(--space-5);
    max-width: 30rem;
    width: 100%;
    max-height: 90dvh;
    overflow-y: auto;
    box-shadow: 0 24px 64px rgba(0, 0, 0, 0.24);
  }

  .modal-header {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
    margin: 0 0 var(--space-4);
    padding-bottom: var(--space-3);
    border-bottom: 1px solid var(--line);
  }

  .modal-header h2 {
    font-size: var(--fs-body);
    font-weight: 600;
    margin: 0;
    letter-spacing: var(--tracking-data);
  }

  .modal-close {
    background: none;
    border: 1px solid transparent;
    color: var(--text-muted);
    font-size: var(--fs-h3);
    line-height: 1;
    min-width: 32px;
    min-height: 32px;
    padding: 0;
    border-radius: var(--radius-sm);
  }

  .modal-close:hover {
    color: var(--text);
    border-color: var(--text);
  }

  /* A 32px close button is a miss on a phone; the sheet has no other way out
     except the backdrop. */
  @media (pointer: coarse) {
    .modal-close {
      min-width: 44px;
      min-height: 44px;
    }
  }

  @media (max-width: 640px) {
    .backdrop {
      align-items: flex-end;
      padding: 0;
    }

    .modal {
      max-width: 100%;
      border-radius: var(--radius-lg) var(--radius-lg) 0 0;
      border-left: none;
      border-right: none;
      border-bottom: none;
      padding: var(--space-4) var(--space-4) calc(var(--space-5) + env(safe-area-inset-bottom));
      max-height: 88dvh;
      animation: sheetSlideUp 200ms cubic-bezier(0.16, 1, 0.3, 1);
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .modal {
      animation: none;
    }
  }

  @keyframes sheetSlideUp {
    from {
      transform: translateY(100%);
    }
    to {
      transform: translateY(0);
    }
  }
</style>
