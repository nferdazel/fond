<script lang="ts">
  import type { Snippet } from 'svelte';

  /** One field: a micro label above the control, an optional hint beside it. */
  let {
    label,
    hint = '',
    error = '',
    children
  }: { label: string; hint?: string; error?: string; children: Snippet } = $props();
</script>

<label class="field">
  <span class="label">
    {label}
    {#if hint}<span class="hint">{hint}</span>{/if}
  </span>
  {@render children()}
  {#if error}
    <span class="error">{error}</span>
  {/if}
</label>

<style>
  .field {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    color: var(--text);
    min-width: 0;
  }

  .label {
    display: flex;
    gap: var(--space-2);
    align-items: baseline;
    font-size: var(--fs-micro);
    letter-spacing: 0.12em;
    text-transform: uppercase;
    color: var(--text-muted);
  }

  .hint {
    color: var(--text-muted);
    font-size: var(--fs-micro);
    letter-spacing: 0.12em;
    text-transform: uppercase;
  }

  .error {
    font-size: var(--fs-data);
    color: var(--mark);
  }

  /* The field's own line turns late-red only when the field is wrong. */
  .field:has(.error) :global(input),
  .field:has(.error) :global(select),
  .field:has(.error) :global(textarea) {
    border-bottom-color: var(--mark);
  }
</style>
