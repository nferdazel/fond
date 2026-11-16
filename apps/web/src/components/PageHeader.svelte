<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Page head: the title, an optional sub-line, actions right. No label above it. */
  let { title, sub = '', children }: { title: string; sub?: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <div class="titles">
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
    gap: var(--space-1);
    min-width: 0;
  }

  .header-title {
    font-size: var(--fs-h2);
    font-weight: 600;
    letter-spacing: var(--tracking-heading);
    line-height: var(--leading-heading);
    color: var(--text);
  }

  .header-sub {
    margin: 0;
    font-size: var(--fs-data);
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
