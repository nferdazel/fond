<script lang="ts">
  /**
   * Dialog konfirmasi sederhana. Kontrol lewat prop `open`.
   * Tutup via tombol Batal/Escape. Fokus pindah ke dialog saat terbuka.
   */
  let {
    open = false,
    title = 'Konfirmasi',
    message = '',
    confirmLabel = 'Ya',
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

  function onKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') onCancel();
  }

  $effect(() => {
    if (open && dialogEl) dialogEl.focus();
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
        <button class="ghost" onclick={onCancel}>Batal</button>
        <button class="danger" onclick={onConfirm}>{confirmLabel}</button>
      </div>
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
  .dialog {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-5);
    max-width: 24rem;
    width: 100%;
  }
  h2 {
    font-size: var(--fs-h2);
    margin: 0 0 var(--space-2);
  }
  p {
    margin: 0 0 var(--space-4);
    color: var(--text-muted);
  }
  .actions {
    display: flex;
    justify-content: flex-end;
    gap: var(--space-2);
  }
  .ghost {
    background: none;
  }
</style>
