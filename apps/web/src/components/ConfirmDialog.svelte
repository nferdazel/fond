<script lang="ts">
  import { t } from '$lib/i18n.svelte';

  /**
   * Simple confirm dialog, driven by `open`. Escape or Cancel closes; focus is
   * trapped inside and returned to the previous element on close.
   */
  let {
    open = false,
    title = t('common.confirm'),
    message = '',
    confirmLabel = t('common.yes'),
    onConfirm,
    onCancel
  }: {
    open?: boolean;
    title?: string;
    message?: string;
    confirmLabel?: string;
    onConfirm: () => void;
    onCancel: () => void;
  } = $props();

  let dialogEl: HTMLDivElement | undefined = $state();
  let lastFocused: HTMLElement | null = null;

  const FOCUSABLE =
    'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

  function onKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      onCancel();
      return;
    }
    if (e.key === 'Tab' && dialogEl) {
      const items = Array.from(dialogEl.querySelectorAll<HTMLElement>(FOCUSABLE)).filter(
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
      if (dialogEl) {
        const items = dialogEl.querySelectorAll<HTMLElement>(FOCUSABLE);
        (items[0] ?? dialogEl).focus();
      }
    } else if (lastFocused) {
      lastFocused.focus();
      lastFocused = null;
    }
  });
</script>

<svelte:window onkeydown={open ? onKeydown : undefined} />

{#if open}
  <div class="backdrop">
    <div
      bind:this={dialogEl}
      class="dialog"
      role="alertdialog"
      aria-modal="true"
      aria-label={title}
      tabindex="-1"
    >
      <h2>{title}</h2>
      <p>{message}</p>
      <div class="actions">
        <button class="ghost" onclick={onCancel}>{t('common.cancel')}</button>
        <button class="danger" onclick={onConfirm}>{confirmLabel}</button>
      </div>
    </div>
  </div>
{/if}

<style>
  .backdrop {
    position: fixed;
    inset: 0;
    background: color-mix(in srgb, #0b0e12 44%, transparent);
    display: flex;
    align-items: center;
    justify-content: center;
    padding: var(--space-4);
    z-index: 50;
  }

  .dialog {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--control-line);
    border-radius: var(--radius-lg);
    padding: var(--space-5);
    max-width: 25rem;
    width: 100%;
    box-shadow: 0 24px 64px rgba(0, 0, 0, 0.24);
  }

  h2 {
    font-size: var(--fs-body);
    font-weight: 600;
    margin: 0 0 var(--space-2);
  }

  p {
    margin: 0 0 var(--space-4);
    color: var(--text-muted);
    font-size: var(--fs-data);
    line-height: 1.5;
  }

  .actions {
    display: flex;
    justify-content: flex-end;
    gap: var(--space-2);
  }

  .ghost {
    background: none;
  }

  @media (max-width: 640px) {
    .backdrop {
      align-items: flex-end;
      padding: 0;
    }

    .dialog {
      max-width: 100%;
      border-radius: var(--radius-lg) var(--radius-lg) 0 0;
      border-left: none;
      border-right: none;
      border-bottom: none;
      padding: var(--space-4) var(--space-4) calc(var(--space-5) + env(safe-area-inset-bottom));
      animation: sheetSlideUp 200ms cubic-bezier(0.16, 1, 0.3, 1);
    }

    .actions {
      flex-direction: column-reverse;
      gap: var(--space-2);
    }

    .actions button {
      min-height: 44px;
      width: 100%;
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .dialog {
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
