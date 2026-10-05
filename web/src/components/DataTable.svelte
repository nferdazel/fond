<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Pembungkus tabel seragam: styling, empty state, dan slot header/body.
   * Halaman mengisi `head` (baris <th>) dan `body` (baris <tr>).
   */
  let {
    empty = false,
    emptyText = 'Belum ada data.',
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
  <p class="note">{emptyText}</p>
{:else}
  <table>
    <thead>
      {@render head()}
    </thead>
    <tbody>
      {@render body()}
    </tbody>
  </table>
{/if}

<style>
  table {
    width: 100%;
    border-collapse: collapse;
    background: #fff;
    border: 1px solid #e5e5e5;
    border-radius: 8px;
    overflow: hidden;
  }
  :global(table th),
  :global(table td) {
    text-align: left;
    padding: 0.55rem 0.7rem;
    font-size: 0.92rem;
    border-bottom: 1px solid #eee;
  }
  :global(table th) {
    background: #f7f7f7;
    font-weight: 600;
  }
  :global(table tr:last-child td) {
    border-bottom: none;
  }
  .note {
    color: #777;
  }
</style>
