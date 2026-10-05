<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Judul halaman: eyebrow + judul besar + slot aksi. */
  let {
    eyebrow = '',
    title,
    children
  }: { eyebrow?: string; title: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <div class="titles">
    {#if eyebrow}<span class="eyebrow">{eyebrow}</span>{/if}
    <h1>{title}</h1>
  </div>
  {#if children}
    <div class="actions">{@render children()}</div>
  {/if}
</header>

<style>
  .page-header {
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    gap: var(--space-4);
    margin: 0 0 var(--space-5);
    padding-bottom: var(--space-3);
    border-bottom: 2px solid var(--text);
  }
  .titles {
    display: flex;
    flex-direction: column;
    gap: 0.15rem;
  }
  h1 {
    font-size: var(--fs-title);
  }
  .actions {
    display: flex;
    gap: var(--space-2);
    flex-wrap: wrap;
  }
</style>
