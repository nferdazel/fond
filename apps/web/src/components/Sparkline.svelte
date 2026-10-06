<script lang="ts">
  /**
   * Sparkline SVG dari deret angka (realtime). Ringan, tanpa library.
   * `max` opsional (skala tetap); bila tak diberi, pakai nilai tertinggi.
   */
  let {
    values = [],
    width = 160,
    height = 40,
    max = 0,
    color = 'var(--accent)'
  }: { values?: number[]; width?: number; height?: number; max?: number; color?: string } = $props();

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
  const areaPath = $derived(
    path ? `${path} L${width},${height} L0,${height} Z` : ''
  );
</script>

<svg viewBox="0 0 {width} {height}" preserveAspectRatio="none" aria-hidden="true">
  {#if areaPath}
    <path d={areaPath} fill={color} opacity="0.1" />
    <path d={path} fill="none" stroke={color} stroke-width="1.5" />
    <circle cx={width} cy={height - (Math.min(last, hi) / hi) * (height - 2) - 1} r="2.5" fill={color} />
  {/if}
</svg>

<style>
  svg {
    display: block;
    width: 100%;
    height: auto;
  }
</style>
