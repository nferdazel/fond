<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '$lib/i18n.svelte';

  /**
   * Uniform table shell: no rules, no fills. Rows are separated by padding and
   * the column heads are the app's one uppercase label. Adds scope="col" to
   * every <th> and a hidden <caption> when one is given.
   */
  let {
    empty = false,
    emptyText = '',
    emptyHint = '',
    caption = '',
    head,
    body,
    emptyAction
  }: {
    empty?: boolean;
    emptyText?: string;
    emptyHint?: string;
    caption?: string;
    head: Snippet;
    body: Snippet;
    emptyAction?: Snippet;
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
  <!-- An empty state does a job: what is missing, then the one action. -->
  <div class="empty">
    <p class="empty-title">{emptyText || t('common.empty')}</p>
    {#if emptyHint}
      <p class="empty-hint">{emptyHint}</p>
    {/if}
    {#if emptyAction}
      <div class="empty-action">{@render emptyAction()}</div>
    {/if}
  </div>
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
    padding: 0 var(--space-4) 0 0;
    font-size: var(--fs-body);
    vertical-align: baseline;
  }

  :global(table th:last-child),
  :global(table td:last-child) {
    padding-right: 0;
  }

  /* Column heads: the frame's label size, one rule under them. */
  :global(table th) {
    font-family: var(--font-sans);
    font-weight: 600;
    font-size: var(--fs-data);
    letter-spacing: 0.12em;
    text-transform: uppercase;
    color: var(--text-muted);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line-strong);
    white-space: nowrap;
  }

  :global(table tbody td) {
    padding-block: var(--space-3);
    border-bottom: 1px solid var(--line);
    font-size: var(--fs-body);
    color: var(--text);
  }

  :global(table tbody tr:last-child td) {
    border-bottom: 0;
  }

  /* Hover answers in ink, not in paint: the row's text goes solid. */
  :global(table tbody tr:hover td) {
    color: var(--text);
  }

  :global(table tbody tr:hover .cell-secondary),
  :global(table tbody tr:hover .cell-secondary-line) {
    color: var(--text-muted);
  }

  .empty {
    padding: var(--space-5) 0;
    margin: 0;
  }

  .empty-title,
  .empty-hint,
  .empty-action {
    max-width: 34rem;
  }

  .empty-title {
    margin: 0;
    font-size: var(--fs-body);
    font-weight: 500;
    color: var(--text);
  }

  .empty-hint {
    margin: var(--space-1) 0 0;
    max-width: 52ch;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .empty-action {
    margin-top: var(--space-3);
  }
</style>
