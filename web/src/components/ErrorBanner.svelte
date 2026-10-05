<script lang="ts">
  /** Banner pesan error seragam. */
  let { message = '' }: { message?: string } = $props();
</script>

{#if message}
  <p class="error" role="alert">{message}</p>
{/if}

<style>
  .error {
    color: #b91c1c;
    background: #fef2f2;
    border: 1px solid #fecaca;
    border-radius: 6px;
    padding: 0.6rem 0.8rem;
    margin: 0 0 1rem;
  }
</style>
