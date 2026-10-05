<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Modal generik: overlay + panel, tutup dengan Escape. */
  let {
    open = false,
    title = '',
    onClose,
    children
  }: { open?: boolean; title?: string; onClose: () => void; children: Snippet } = $props();

  let panelEl: HTMLDivElement | undefined = $state();

  function onKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') onClose();
  }

  $effect(() => {
    if (open && panelEl) panelEl.focus();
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
    background: color-mix(in srgb, #000 40%, transparent);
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
  }
  h2 {
    font-size: 1.05rem;
    margin: 0 0 var(--space-4);
  }
</style>
