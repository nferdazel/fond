<script lang="ts">
  /**
   * Sparkline from a series of numbers: a hairline curve with a soft fill and a
   * dot on the newest sample. `max` pins the scale; otherwise the peak does.
   */
  let {
    values = [],
    width = 160,
    height = 40,
    max = 0,
    color = 'var(--text)'
  }: {
    values?: number[];
    width?: number;
    height?: number;
    max?: number;
    color?: string;
  } = $props();

  const id = 'sp-' + Math.random().toString(36).slice(2, 8);

  const path = $derived.by(() => {
    if (values.length < 2) return '';
    const hi = max > 0 ? max : Math.max(1, ...values);
    const stepX = width / (values.length - 1);
    return values
      .map((v, i) => {
        const x = i * stepX;
        const y = height - (Math.min(v, hi) / hi) * (height - 2) - 1;
        return `${i === 0 ? 'M' : 'L'}${x.toFixed(1)},${y.toFixed(1)}`;
      })
      .join(' ');
  });

  const last = $derived(values.length > 0 ? values[values.length - 1] : 0);
  const hi = $derived(max > 0 ? max : Math.max(1, ...values));
  const lastY = $derived(height - (Math.min(last, hi) / hi) * (height - 2) - 1);
  const areaPath = $derived(path ? `${path} L${width},${height} L0,${height} Z` : '');
</script>

<svg viewBox="0 0 {width} {height}" preserveAspectRatio="none" aria-hidden="true">
  {#if areaPath}
    <defs>
      <linearGradient {id} x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color={color} stop-opacity="0.18" />
        <stop offset="100%" stop-color={color} stop-opacity="0.01" />
      </linearGradient>
    </defs>

    <line x1="0" y1={height - 1} x2={width} y2={height - 1} class="baseline" />

    <path d={areaPath} fill="url(#{id})" />
    <path
      d={path}
      fill="none"
      stroke={color}
      stroke-width="1.25"
      stroke-linecap="round"
      stroke-linejoin="round"
    />

    <circle cx={width} cy={lastY} r="2" fill={color} />
  {/if}
</svg>

<style>
  svg {
    display: block;
    width: 100%;
    height: auto;
    overflow: visible;
  }

  .baseline {
    stroke: var(--text-muted);
    stroke-width: 0.75;
    opacity: 0.6;
  }
</style>
