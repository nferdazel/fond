<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Page head: an optional mono eyebrow, the title, an optional sub-line, actions right. */
  let {
    eyebrow = '',
    title,
    sub = '',
    children
  }: { eyebrow?: string; title: string; sub?: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <div class="titles">
    {#if eyebrow}
      <span class="header-eyebrow">{eyebrow}</span>
    {/if}
    <h1 class="header-title">{title}</h1>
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
  .page-header {
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    gap: var(--space-4);
    margin: 0 0 var(--space-4);
    padding: 0 0 var(--space-4);
    border-bottom: 2px solid var(--text);
  }

  .titles {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
  }

  .header-eyebrow {
    font-family: var(--font-mono);
    font-size: 10.5px;
    letter-spacing: 0.09em;
    text-transform: uppercase;
    color: var(--text-muted);
  }

  .header-title {
    font-size: 26px;
    font-weight: 600;
    letter-spacing: -0.025em;
    line-height: 1.1;
    color: var(--text);
  }

  .header-sub {
    margin: 2px 0 0;
    font-size: 12.5px;
    color: var(--text-muted);
  }

  .actions {
    display: flex;
    gap: var(--space-2);
    flex-wrap: wrap;
    align-items: center;
  }

  @media (max-width: 640px) {
    .page-header {
      flex-direction: column;
      align-items: flex-start;
      gap: var(--space-3);
    }

    .actions {
      width: 100%;
    }
  }
</style>
