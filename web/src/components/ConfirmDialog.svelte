<script lang="ts">
  /**
   * Dialog konfirmasi sederhana (pengganti window.confirm).
   * Kontrol lewat prop `open`. Tutup via tombol Batal/Escape.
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

  function onKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') onCancel();
  }
</script>

<svelte:window onkeydown={open ? onKeydown : undefined} />

{#if open}
  <div class="backdrop">
    <div class="dialog" role="alertdialog" aria-modal="true" aria-label={title} tabindex="-1">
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
    background: rgba(0, 0, 0, 0.35);
    display: flex;
    align-items: center;
    justify-content: center;
    z-index: 50;
  }
  .dialog {
    background: #fff;
    border-radius: 8px;
    padding: 1.25rem 1.4rem;
    max-width: 24rem;
    width: calc(100% - 2rem);
    box-shadow: 0 10px 30px rgba(0, 0, 0, 0.2);
  }
  h2 {
    margin: 0 0 0.5rem;
    font-size: 1.1rem;
  }
  p {
    margin: 0 0 1rem;
    color: #444;
    font-size: 0.92rem;
  }
  .actions {
    display: flex;
    justify-content: flex-end;
    gap: 0.5rem;
  }
  button {
    padding: 0.4rem 0.8rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    background: #fff;
    font-size: 0.9rem;
    cursor: pointer;
  }
  button.ghost {
    background: none;
  }
  button.danger {
    background: #b91c1c;
    color: #fff;
    border-color: #b91c1c;
  }
</style>
