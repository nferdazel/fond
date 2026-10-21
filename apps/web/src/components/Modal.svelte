<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '$lib/i18n.svelte';

  /** Modal generik: overlay + panel, Escape, focus trap, kembalikan fokus. */
  let {
    open = false,
    title = '',
    onClose,
    children
  }: { open?: boolean; title?: string; onClose: () => void; children: Snippet } = $props();

  let panelEl: HTMLDivElement | undefined = $state();
  let lastFocused: HTMLElement | null = null;

  const FOCUSABLE =
    'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

  function onKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      onClose();
      return;
    }
    if (e.key === 'Tab' && panelEl) {
      const items = Array.from(panelEl.querySelectorAll<HTMLElement>(FOCUSABLE)).filter(
        (el) => el.offsetParent !== null
      );
      if (items.length === 0) return;
      const first = items[0];
      const last = items[items.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first.focus();
      }
    }
  }

  $effect(() => {
    if (open) {
      lastFocused = document.activeElement as HTMLElement;
      if (panelEl) {
        const items = panelEl.querySelectorAll<HTMLElement>(FOCUSABLE);
        (items[0] ?? panelEl).focus();
      }
    } else if (lastFocused) {
      lastFocused.focus();
      lastFocused = null;
    }
  });
</script>

<svelte:window onkeydown={open ? onKeydown : undefined} />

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
      <div class="sheet-notch" aria-hidden="true"></div>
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
    background: color-mix(in srgb, #000 45%, transparent);
    display: flex;
    align-items: center;
    justify-content: center;
    padding: var(--space-4);
    z-index: 50;
  }
  .modal {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-5);
    max-width: 28rem;
    width: 100%;
    max-height: 90dvh;
    overflow-y: auto;
    box-shadow: 0 16px 48px rgba(0, 0, 0, 0.28);
  }
  .sheet-notch {
    display: none;
  }
  .modal-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    margin: 0 0 var(--space-4);
  }
  .modal-header h2 {
    font-size: var(--fs-h2);
    margin: 0;
  }
  .modal-close {
    background: none;
    border: 1px solid transparent;
    color: var(--text-muted);
    font-size: 1.4rem;
    line-height: 1;
    min-width: 44px;
    min-height: 44px;
    display: flex;
    align-items: center;
    justify-content: center;
    cursor: pointer;
    border-radius: var(--radius-sm);
    padding: 0;
    transition:
      background var(--motion),
      color var(--motion);
  }
  .modal-close:hover {
    color: var(--text);
    background: var(--surface-2);
  }

  @media (max-width: 640px) {
    .backdrop {
      align-items: flex-end;
      padding: 0;
    }
    .modal {
      max-width: 100%;
      border-radius: var(--radius-md) var(--radius-md) 0 0;
      border-left: none;
      border-right: none;
      border-bottom: none;
      padding: var(--space-3) var(--space-4) calc(var(--space-5) + env(safe-area-inset-bottom));
      max-height: 85dvh;
      animation: sheetSlideUp 200ms cubic-bezier(0.16, 1, 0.3, 1);
    }
    .sheet-notch {
      display: block;
      width: 36px;
      height: 4px;
      border-radius: 2px;
      background: var(--line);
      margin: 0 auto var(--space-3);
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
