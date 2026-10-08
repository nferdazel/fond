<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Kartu statistik seragam: label kecil + nilai besar + isi tambahan (slot).
   * Dipakai di Overview (KPI) dan Server (metrik). Bila `href` diisi, jadi <a>.
   */
  let {
    label,
    value,
    href = '',
    accent = false,
    danger = false,
    alert = false,
    children
  }: {
    label: string;
    value: string;
    href?: string;
    accent?: boolean;
    danger?: boolean;
    alert?: boolean;
    children?: Snippet;
  } = $props();
</script>

<svelte:element this={href ? 'a' : 'div'} {href} class="stat" class:accent class:danger class:alert>
  <span class="eyebrow">{label}</span>
  <strong class="val">{value}</strong>
  {#if children}{@render children()}{/if}
</svelte:element>

<style>
  .stat {
    display: flex;
    flex-direction: column;
    gap: 0.15rem;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
    text-decoration: none;
    color: inherit;
    transition: border-color var(--motion);
  }
  a.stat:hover {
    border-color: var(--accent);
  }
  .stat.alert {
    border-color: var(--accent);
  }
  .val {
    font-size: var(--fs-hero);
    font-weight: 800;
    letter-spacing: -0.03em;
    font-variant-numeric: tabular-nums;
    line-height: 1.1;
  }
  .stat.accent .val {
    color: var(--accent);
  }
  .stat.danger .val {
    color: var(--danger);
  }
</style>
