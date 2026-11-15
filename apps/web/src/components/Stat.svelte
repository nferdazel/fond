<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * One figure: a mono label, a tabular value, an optional sub-line. It is a
   * band cell, not a card, so it sits inside whatever grid the page draws.
   */
  let {
    label,
    value,
    sub = '',
    href = '',
    accent = false,
    danger = false,
    alert = false,
    children
  }: {
    label: string;
    value: string;
    sub?: string;
    href?: string;
    accent?: boolean;
    danger?: boolean;
    alert?: boolean;
    children?: Snippet;
  } = $props();
</script>

<svelte:element
  this={href ? 'a' : 'div'}
  {href}
  class="stat"
  class:accent
  class:danger
  class:alert
  class:interactive={Boolean(href)}
>
  <span class="stat-label">{label}</span>
  <strong class="stat-value">{value}</strong>
  {#if sub}
    <span class="stat-sub">{sub}</span>
  {/if}
  {#if children}
    <div class="stat-extra">
      {@render children()}
    </div>
  {/if}
</svelte:element>

<style>
  .stat {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
    padding: var(--space-3) 0 2px;
    text-decoration: none;
    color: inherit;
  }

  .interactive:hover .stat-value {
    color: var(--accent);
  }

  .stat-label {
    font-family: var(--font-mono);
    font-size: 10.5px;
    letter-spacing: 0.09em;
    text-transform: uppercase;
    color: var(--text-muted);
    line-height: 1.2;
  }

  .stat-value {
    font-size: clamp(1.05rem, 1rem + 0.4vw, 1.5rem);
    font-weight: 500;
    font-variant-numeric: tabular-nums;
    letter-spacing: -0.02em;
    line-height: 1.15;
    color: var(--text);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .stat-sub {
    font-size: var(--fs-small);
    color: var(--text-muted);
    line-height: 1.3;
  }

  .stat.accent .stat-value {
    color: var(--accent);
  }

  .stat.danger .stat-value {
    color: var(--danger);
  }

  .stat.alert {
    border-left: 2px solid var(--accent);
    padding-left: var(--space-3);
  }

  .stat-extra {
    margin-top: var(--space-1);
  }
</style>
