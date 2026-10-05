<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Pembungkus tabel seragam: styling, empty state, dan slot header/body.
   * Halaman mengisi `head` (baris <th>) dan `body` (baris <tr>).
   */
  let {
    empty = false,
    emptyText = 'Nothing here yet.',
    head,
    body
  }: {
    empty?: boolean;
    emptyText?: string;
    head: Snippet;
    body: Snippet;
  } = $props();
</script>

{#if empty}
  <p class="empty">{emptyText}</p>
{:else}
  <div class="wrap">
    <table>
      <thead>
        {@render head()}
      </thead>
      <tbody>
        {@render body()}
      </tbody>
    </table>
  </div>
{/if}

<style>
  /* Scroll wadah, bukan halaman (R-03: tanpa overflow horizontal). */
  .wrap {
    overflow-x: auto;
  }
  table {
    width: 100%;
    border-collapse: collapse;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
  }
  :global(table th),
  :global(table td) {
    text-align: left;
    padding: 0.55rem 0.7rem;
    font-size: 0.9rem;
    border-bottom: 1px solid var(--line);
  }
  :global(table th) {
    background: var(--surface-2);
    font-weight: 600;
    font-size: var(--fs-label);
    color: var(--text-muted);
    text-transform: none;
  }
  :global(table tr:last-child td) {
    border-bottom: none;
  }
  .empty {
    color: var(--text-muted);
    background: var(--surface);
    border: 1px dashed var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-5);
    text-align: center;
  }
</style>
