<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Page head: one sentence set as a headline, an optional aside column on the
   * right, and page actions.
   *
   * `title` is the page name and goes to the document title only. `headline` is
   * the sentence the screen opens with (v6 §3.4); when it is absent the page
   * name is set as the headline, so a screen without copy still reads.
   */
  let {
    title,
    headline = '',
    sub = '',
    children
  }: { title: string; headline?: string; sub?: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <div class="titles">
    <h1 class="header-title">{headline || title}</h1>
    {#if sub}
      <p class="header-sub">{sub}</p>
    {/if}
  </div>
  {#if children}
    <div class="actions">
      {@render children()}
    </div>
  {/if}
</header>

<style>
  /* 12 columns on a 24px gutter, the page's one grid. */
  .page-header {
    display: grid;
    grid-template-columns: repeat(12, minmax(0, 1fr));
    column-gap: var(--grid-gutter);
    row-gap: var(--space-4);
    align-items: end;
    margin: 0 0 var(--space-5);
  }

  .titles {
    grid-column: 1 / span 7;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    min-width: 0;
  }

  /* Nothing is empty: if the aside collapses, the headline takes the page. */
  .actions {
    grid-column: 9 / span 4;
    justify-self: end;
    align-self: end;
    display: flex;
    align-items: baseline;
    gap: var(--space-3);
    flex-wrap: wrap;
    font-size: var(--fs-data);
    color: var(--text-muted);
    text-align: right;
  }

  .header-title {
    font-family: var(--font-sans);
    font-weight: 600;
    font-size: var(--fs-h1);
    letter-spacing: var(--tracking-heading);
    line-height: var(--leading-heading);
    color: var(--text);
    text-wrap: balance;
  }

  .header-sub {
    margin: 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  @media (max-width: 959px) {
    .titles {
      grid-column: 1 / -1;
    }

    .actions {
      grid-column: 1 / -1;
      justify-self: start;
      text-align: left;
      margin-top: var(--space-1);
    }
  }
</style>
