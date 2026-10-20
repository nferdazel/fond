<script lang="ts">
  /**
   * Sparkline SVG telemetri industrial dari deret angka (realtime).
   * Menampilkan gridline kalibrasi, area gradien vertikal, dan beacon endpoint.
   * `max` opsional (skala tetap); bila tak diberi, pakai nilai tertinggi.
   */
  let {
    values = [],
    width = 160,
    height = 40,
    max = 0,
    color = 'var(--accent)'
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
        <stop offset="0%" stop-color={color} stop-opacity="0.28" />
        <stop offset="100%" stop-color={color} stop-opacity="0.02" />
      </linearGradient>
    </defs>

    <!-- Garis pandu kalibrasi industrial -->
    <line x1="0" y1={height * 0.5} x2={width} y2={height * 0.5} class="gridline" />
    <line x1="0" y1={height - 1} x2={width} y2={height - 1} class="baseline" />

    <!-- Area gradien & garis kurva -->
    <path d={areaPath} fill="url(#{id})" opacity="0.9" />
    <path
      d={path}
      fill="none"
      stroke={color}
      stroke-width="1.5"
      stroke-linecap="round"
      stroke-linejoin="round"
    />

    <!-- Beacon sinyal di titik terbaru -->
    <circle cx={width} cy={lastY} r="5" class="beacon-halo" fill={color} opacity="0.25" />
    <circle cx={width} cy={lastY} r="2.5" fill={color} />
  {/if}
</svg>

<style>
  svg {
    display: block;
    width: 100%;
    height: auto;
    overflow: visible;
  }

  .gridline {
    stroke: var(--border);
    stroke-width: 0.75;
    stroke-dasharray: 2 4;
    opacity: 0.5;
  }

  .baseline {
    stroke: var(--border);
    stroke-width: 0.75;
    opacity: 0.6;
  }

  .beacon-halo {
    animation: ping 2.5s cubic-bezier(0, 0, 0.2, 1) infinite;
    transform-origin: center;
  }

  @keyframes ping {
    0% {
      r: 2.5px;
      opacity: 0.45;
    }
    75%,
    100% {
      r: 6.5px;
      opacity: 0;
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .beacon-halo {
      animation: none;
    }
  }
</style>
