<script lang="ts">
  import type { Snippet } from 'svelte';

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
  <div class="backdrop">
    <div
      bind:this={panelEl}
      class="modal"
      role="dialog"
      aria-modal="true"
      aria-label={title}
      tabindex="-1"
    >
      {#if title}
        <h2>{title}</h2>
      {/if}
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
    max-width: 26rem;
    width: 100%;
    max-height: 90dvh;
    overflow-y: auto;
    box-shadow: 0 16px 48px rgba(0, 0, 0, 0.28);
  }
  h2 {
    font-size: var(--fs-h2);
    margin: 0 0 var(--space-4);
  }
</style>
