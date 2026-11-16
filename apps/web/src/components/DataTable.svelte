<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '$lib/i18n.svelte';

  /**
   * Uniform table shell: dense rows, hairline separators, a hover fill and an
   * empty state that is a line of text. Adds scope="col" to every <th> and a
   * hidden <caption> when one is given.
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
    -webkit-overflow-scrolling: touch;
  }

  table {
    width: 100%;
    border-collapse: collapse;
  }

  :global(table th),
  :global(table td) {
    text-align: left;
    padding: 0 0.75rem;
    font-size: var(--fs-data);
    height: 44px;
    border-bottom: 1px solid var(--line);
    vertical-align: middle;
  }

  /* Header: mono micro label over a stronger hairline. No fill. */
  :global(table th) {
    height: 32px;
    font-family: var(--font-mono);
    font-weight: 500;
    font-size: var(--fs-data);
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    border-bottom: 1px solid var(--line-strong);
    white-space: nowrap;
  }

  /* The row answers with a 2px accent edge and a fill. surface-2, not surface:
     the table already sits on surface, so a surface hover is invisible. */
  :global(table tbody tr) {
    position: relative;
  }

  :global(table tbody tr::before) {
    content: '';
    position: absolute;
    inset: 0 auto 0 0;
    width: 2px;
    background: var(--accent);
    transform: scaleY(0);
    transform-origin: center;
    transition: transform 120ms cubic-bezier(0.16, 1, 0.3, 1);
  }

  :global(table tbody tr:hover) {
    background: var(--surface-2);
  }

  :global(table tbody tr:hover::before) {
    transform: scaleY(1);
  }

  :global(table tr:last-child td) {
    border-bottom: none;
  }

  @media (prefers-reduced-motion: reduce) {
    :global(table tbody tr::before) {
      transition: none;
      transform: none;
      opacity: 0;
    }

    :global(table tbody tr:hover::before) {
      opacity: 1;
    }
  }

  .empty {
    color: var(--text-muted);
    border-top: 1px solid var(--line-strong);
    padding: var(--space-4) 0;
    margin: 0;
    font-size: var(--fs-data);
  }
</style>
