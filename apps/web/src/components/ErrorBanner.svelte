<script lang="ts">
  /** One line: the reason in --mark. No fill, no box, no left stripe. */
  let { message = '' }: { message?: string } = $props();
</script>

{#if message}
  <p class="error" role="alert">{message}</p>
{/if}

<style>
  .error {
    color: var(--mark);
    background: none;
    border: 0;
    padding: 0;
    margin: 0 0 var(--space-5);
    font-size: var(--fs-data);
  }
</style>
