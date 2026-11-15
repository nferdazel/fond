<script lang="ts">
  import type { Snippet } from 'svelte';

  /**
   * Kartu metrik instrumen presisi: label kecil + angka hero tabular besar + subteks + slot tambahan.
   * Dipakai di Overview (KPI) dan Server (telemetri). Bila `href` diisi, jadi <a>.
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
  class="stat-instrument"
  class:accent
  class:danger
  class:alert
  class:interactive={Boolean(href)}
>
  <div class="stat-top">
    <span class="eyebrow stat-label">{label}</span>
    {#if accent}
      <span class="stat-pip" aria-hidden="true"></span>
    {/if}
  </div>
  <strong class="stat-value tabular mono">{value}</strong>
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
  .stat-instrument {
    /* The hero number is sized against the card, not the viewport: a fixed
       --fs-hero clipped "IDR 13,320,000" at 1280. */
    container-type: inline-size;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-5);
    text-decoration: none;
    color: inherit;
    position: relative;
    overflow: hidden;
    transition:
      border-color var(--motion),
      background-color var(--motion),
      transform 60ms ease;
  }

  .interactive {
    cursor: pointer;
  }

  .interactive:hover {
    border-color: color-mix(in srgb, var(--accent) 60%, var(--line));
    background: var(--surface-2);
  }

  .interactive:active {
    transform: translateY(1px);
  }

  .stat-top {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-2);
  }

  .stat-label {
    font-size: var(--fs-label);
    color: var(--text-muted);
    font-weight: 700;
  }

  .stat-pip {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--accent);
  }

  .stat-value {
    font-size: clamp(1.05rem, 10.5cqw, var(--fs-hero));
    white-space: nowrap;
    font-weight: 800;
    letter-spacing: -0.035em;
    font-variant-numeric: tabular-nums;
    line-height: 1.05;
    color: var(--text);
  }

  .stat-sub {
    font-size: var(--fs-micro);
    color: var(--text-muted);
    font-weight: 500;
    line-height: 1.3;
  }

  .stat-instrument.accent .stat-value {
    color: var(--accent);
  }

  .stat-instrument.accent {
    border-top: 2px solid var(--accent);
  }

  .stat-instrument.danger .stat-value {
    color: var(--danger);
  }

  .stat-instrument.alert {
    border-color: var(--accent);
    background: var(--accent-soft);
  }

  .stat-extra {
    margin-top: var(--space-1);
  }
</style>
