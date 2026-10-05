<script lang="ts">
  /**
   * Peta alur kerja hidup: Klien -> Project -> Waktu -> Invoice -> Dibayar.
   * Paket kecil mengalir di sepanjang jalur; kepadatan mengikuti data nyata.
   * Menghormati prefers-reduced-motion (paket berhenti, tahap tetap terbaca).
   */
  type Node_ = { key: string; label: string; value: number };

  let { nodes }: { nodes: Node_[] } = $props();

  // Lebar/posisi tahap
  const W = 900;
  const H = 160;
  const padX = 70;
  const y = H / 2;

  const step = $derived((W - padX * 2) / Math.max(1, nodes.length - 1));

  function xAt(i: number): number {
    return padX + step * i;
  }

  const maxVal = $derived(Math.max(1, ...nodes.map((n) => n.value)));

  // Jumlah paket per segmen: proporsional dengan nilai tahap tujuan, dibatasi.
  function packets(fromIdx: number): number {
    const v = nodes[fromIdx].value;
    return Math.max(0, Math.min(6, Math.round((v / maxVal) * 6)));
  }
</script>

<div class="wrap">
  <svg
    viewBox="0 0 {W} {H}"
    role="img"
    aria-label="Peta alur kerja: klien, project, waktu, invoice, dibayar"
    preserveAspectRatio="xMidYMid meet"
  >
    <!-- jalur -->
    <line x1={xAt(0)} y1={y} x2={xAt(nodes.length - 1)} y2={y} class="track" />

    <!-- segmen + paket -->
    {#each nodes as n, i (n.key)}
      {#if i > 0}
        {@const cx1 = xAt(i - 1) + 34}
        {@const cx2 = xAt(i) - 34}
        {#each Array(packets(i)) as _, p}
          <circle class="packet" r="4" cx={cx1} cy={y}>
            <animate
              attributeName="cx"
              from={cx1}
              to={cx2}
              dur="{2.2 + (p % 3) * 0.35}s"
              begin="{p * 0.4 + i * 0.2}s"
              repeatCount="indefinite"
            />
            <animate
              attributeName="opacity"
              values="0;1;1;0"
              dur="{2.2 + (p % 3) * 0.35}s"
              begin="{p * 0.4 + i * 0.2}s"
              repeatCount="indefinite"
            />
          </circle>
        {/each}
      {/if}
    {/each}

    <!-- tahap -->
    {#each nodes as n, i (n.key)}
      <g transform="translate({xAt(i)},{y})">
        <circle class="node" r="30" />
        <text class="val" text-anchor="middle" dy="5">{n.value}</text>
        <text class="name" text-anchor="middle" y="58">{n.label}</text>
      </g>
    {/each}
  </svg>
</div>

<style>
  .wrap {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-2);
    overflow-x: auto;
  }
  svg {
    width: 100%;
    min-width: 640px;
    height: auto;
    display: block;
  }
  .track {
    stroke: var(--line);
    stroke-width: 2;
  }
  .node {
    fill: var(--surface-2);
    stroke: var(--line);
    stroke-width: 1.5;
  }
  .val {
    font-family: var(--font-sans);
    font-size: 15px;
    font-weight: 700;
    fill: var(--text);
  }
  .name {
    font-family: var(--font-sans);
    font-size: 11px;
    fill: var(--text-muted);
    font-weight: 600;
  }
  .packet {
    fill: var(--accent);
  }

  @media (prefers-reduced-motion: reduce) {
    .packet {
      display: none;
    }
  }
</style>
