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
    gap: var(--space-4);
    margin: 0 0 var(--space-5);
  }
  h1 {
    font-size: var(--fs-title);
  }
  .actions {
    display: flex;
    gap: var(--space-2);
  }
</style>
