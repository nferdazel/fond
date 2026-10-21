<script lang="ts">
  import type { Snippet } from 'svelte';

  /** Judul halaman instrumen: eyebrow + judul besar dramatis + slot aksi. */
  let {
    eyebrow = '',
    title,
    children
  }: { eyebrow?: string; title: string; children?: Snippet } = $props();
</script>

<header class="page-header">
  <div class="titles">
    {#if eyebrow}
      <span class="eyebrow header-eyebrow">{eyebrow}</span>
    {/if}
    <h1 class="header-title">{title}</h1>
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
    margin: 0 0 var(--space-6);
    padding-bottom: var(--space-3);
    border-bottom: 2px solid var(--text);
    position: relative;
  }

  /* Indikator aksen terakota tipis pada sudut pemisah */
  .page-header::after {
    content: '';
    position: absolute;
    left: 0;
    bottom: -2px;
    width: 3rem;
    height: 2px;
    background: var(--accent);
  }

  .titles {
    display: flex;
    flex-direction: column;
    gap: 0.2rem;
    min-width: 0;
  }

  .header-eyebrow {
    font-size: var(--fs-label);
    letter-spacing: 0.09em;
    color: var(--text-muted);
  }

  .header-title {
    font-size: var(--fs-title);
    font-weight: 800;
    letter-spacing: -0.03em;
    line-height: 1.1;
    color: var(--text);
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
      margin-bottom: var(--space-5);
    }

    .actions {
      width: 100%;
    }
  }
</style>
