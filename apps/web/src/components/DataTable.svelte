<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '$lib/i18n.svelte';

  /**
   * Pembungkus tabel seragam: styling, empty state, dan slot header/body.
   * Menambahkan scope="col" ke setiap <th> secara otomatis (a11y), dan
   * <caption> tersembunyi bila `caption` diisi.
   */
  let {
    empty = false,
    emptyText = '',
    caption = '',
    head,
    body
  }: {
    empty?: boolean;
    emptyText?: string;
    caption?: string;
    head: Snippet;
    body: Snippet;
  } = $props();

  let tableEl: HTMLTableElement | undefined = $state();

  // Set scope="col" pada semua th agar pembaca layar mengaitkan header ke sel.
  $effect(() => {
    if (!tableEl) return;
    tableEl.querySelectorAll('th').forEach((th) => {
      if (!th.getAttribute('scope')) th.setAttribute('scope', 'col');
    });
  });
</script>

{#if empty}
  <p class="empty">{emptyText || t('common.empty')}</p>
{:else}
  <div class="wrap">
    <table bind:this={tableEl}>
      {#if caption}
        <caption class="visually-hidden">{caption}</caption>
      {/if}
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
  .wrap {
    overflow-x: auto;
  }
  /* Not a box (Rule 1): no border, no fill, no radius. The header is opened by
     a 2px ink rule instead. */
  table {
    width: 100%;
    border-collapse: collapse;
  }
  :global(table th),
  :global(table td) {
    text-align: left;
    padding: 0.55rem 0.7rem;
    font-size: 0.9rem;
    border-bottom: 1px solid var(--line);
  }
  :global(table th) {
    border-top: 2px solid var(--text);
    background: var(--surface-2);
    font-weight: 600;
    font-size: var(--fs-label);
    color: var(--text-muted);
    text-transform: uppercase;
    letter-spacing: 0.05em;
  }
  :global(table tr:last-child td) {
    border-bottom: none;
  }
  /* Rule 1: an empty state is a line of text, not a box. A hairline opens it
     where the header rule would be. */
  .empty {
    color: var(--text-muted);
    border-top: var(--rule-hair);
    padding: var(--space-4) 0;
    margin: 0;
  }
</style>
