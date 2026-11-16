<script lang="ts">
  /** Uniform error banner: a rule and a message, no filled box. */
  let { message = '' }: { message?: string } = $props();
</script>

{#if message}
  <p class="error" role="alert">{message}</p>
{/if}

<style>
  .error {
    color: var(--danger);
    background: var(--danger-soft);
    border: 1px solid color-mix(in srgb, var(--danger) 30%, var(--line));
    border-left: 3px solid var(--danger);
    border-radius: var(--radius-sm);
    padding: var(--space-2) var(--space-3);
    margin: 0 0 var(--space-4);
    font-size: var(--fs-data);
  }
</style>
