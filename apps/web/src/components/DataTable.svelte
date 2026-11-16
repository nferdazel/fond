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
  <!-- An empty state does a job: what is missing, what will appear, the one
       action that fills it. -->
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

  /* The rule spans the band like every other band head; only the text is
     held to a readable measure. */
  .empty {
    border-top: 1px solid var(--line-strong);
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
    font-weight: 600;
    color: var(--text);
  }

  .empty-hint {
    margin: 4px 0 0;
    max-width: 52ch;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .empty-action {
    margin-top: var(--space-3);
  }
</style>
