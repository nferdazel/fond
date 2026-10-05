<script lang="ts">
  /** Banner pesan error seragam. */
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
    border-radius: var(--radius-sm);
    padding: var(--space-3) var(--space-4);
    margin: 0 0 var(--space-4);
  }
</style>
