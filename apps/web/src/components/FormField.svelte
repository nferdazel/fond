<script lang="ts">
  import type { Snippet } from 'svelte';

  /** One field: label above the control, an optional hint beside the label. */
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
    gap: 5px;
    font-size: var(--fs-data);
    color: var(--text);
    min-width: 0;
  }

  .label {
    display: flex;
    gap: 0.35rem;
    align-items: baseline;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .hint {
    color: var(--text-muted);
    font-size: var(--fs-data);
  }
</style>
