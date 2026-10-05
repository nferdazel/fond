<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Satu field form: label + kontrol (children) + petunjuk opsional. */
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
    gap: var(--space-1);
    font-size: 0.85rem;
    color: var(--text);
  }
  .label {
    display: flex;
    gap: 0.35rem;
    align-items: baseline;
  }
  .hint {
    color: var(--text-muted);
    font-size: var(--fs-label);
  }
</style>
