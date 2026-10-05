<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Judul halaman + slot aksi (opsional). */
  let { title, children }: { title: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <h1>{title}</h1>
  {#if children}
    <div class="actions">{@render children()}</div>
  {/if}
</header>

<style>
  .page-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 1rem;
    margin: 0 0 1rem;
  }
  h1 {
    font-size: 1.4rem;
    margin: 0;
  }
  .actions {
    display: flex;
    gap: 0.5rem;
  }
</style>
