<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Satu field form: label + kontrol (children) + pesan error opsional.
   */
  let {
    label,
    hint = '',
    children
  }: { label: string; hint?: string; children: Snippet } = $props();
</script>

<label class="field">
  <span class="label">
    {label}
    {#if hint}<span class="hint">{hint}</span>{/if}
  </span>
  {@render children()}
</label>

<style>
  .field {
    display: flex;
    flex-direction: column;
    gap: 0.25rem;
    font-size: 0.88rem;
    color: #333;
  }
  .label {
    display: flex;
    gap: 0.35rem;
    align-items: baseline;
  }
  .hint {
    color: #999;
    font-size: 0.82rem;
  }
</style>
