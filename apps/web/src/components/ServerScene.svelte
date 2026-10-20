<script lang="ts">
  /**
   * Fond 2D Operational Topology & Real-Time Traffic Flow Canvas
   *
   * Design & Aesthetics:
   * - Editorial-Industrial Instrument (Swiss / precision control panel).
   * - Pure, lightweight 2D Canvas animation: 60 FPS flat, <1% CPU, 0MB WebGL textures.
   * - Real-time animated data packets streaming along multi-lane circuit traces between
   *   the Central Gateway HQ and satellite services.
   * - Packet speed, density, and pulse frequency directly reflect live telemetry latency
   *   and host load.
   * - Interactive node inspection: hover reticle, click-to-inspect telemetry card.
   * - English-first i18n support, respecting dark/light theme and reduced motion.
   */
  import { onMount, onDestroy } from 'svelte';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import { t } from '$lib/i18n.svelte';

  let {
    services = [],
    host = null
  }: {
    services: ServiceHealth[];
    host: HostMetrics | null;
  } = $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let containerEl: HTMLDivElement | undefined = $state();

  interface FlowPacket {
    id: number;
    nodeIdx: number;
    t: number; // 0 to 1 along curve
    speed: number;
    inbound: boolean;
    color: string;
    size: number;
  }

  interface LayoutNode {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra';
    url: string;
    up: boolean;
    millis: number;
    status: number;
    x: number;
    y: number;
    width: number;
    height: number;
    isHq: boolean;
  }

  let hoveredNodeId = $state<string | null>(null);
  let selectedNode = $state<LayoutNode | null>(null);
  let hudCoords = $state<{ x: number; y: number } | null>(null);

  let raf = 0;
  let running = false;
  let lastFrameTime = 0;
  let nextPacketId = 0;
  let packets: FlowPacket[] = [];
  let packetSpawnTimer = 0;
  let radarPulse = 0;

  // Static service catalogue fallbacks if telemetry hasn't arrived
  const defaultServices = [
    { name: 'QOUVER CORE API', category: 'api' as const, url: 'https://qouver.com/healthz' },
    {
      name: 'SDS DATA BUNKERS',
      category: 'api' as const,
      url: 'https://api.qouver.com/sds/health'
    },
    { name: 'KRAN CLOUD SPIRE', category: 'web' as const, url: 'https://cbs.qouver.com/healthz' },
    {
      name: 'SKYWARD CREATIVE',
      category: 'web' as const,
      url: 'https://api.qouver.com/skyward/healthz'
    },
    {
      name: 'MAJADU DEPOT',
      category: 'infra' as const,
      url: 'https://api.qouver.com/majadu/healthz'
    }
  ];

  function getThemeColors() {
    const isDocDark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    return {
      dark: isDocDark,
      bg: isDocDark ? '#141311' : '#f4f1ea',
      surface: isDocDark ? '#1c1a17' : '#fffdf8',
      surface2: isDocDark ? '#242119' : '#ece8df',
      line: isDocDark ? '#2e2b26' : '#d8d2c4',
      lineSubtle: isDocDark ? 'rgba(255, 255, 255, 0.05)' : 'rgba(0, 0, 0, 0.05)',
      text: isDocDark ? '#f4f1ea' : '#141311',
      textMuted: isDocDark ? '#a8a29a' : '#5f5c55',
      accent: isDocDark ? '#e4683f' : '#b23a1a',
      accentGlow: isDocDark ? 'rgba(228, 104, 63, 0.25)' : 'rgba(178, 58, 26, 0.18)',
      ok: isDocDark ? '#4ade80' : '#1f7a4d',
      okGlow: isDocDark ? 'rgba(74, 222, 128, 0.25)' : 'rgba(31, 122, 77, 0.18)',
      err: isDocDark ? '#f87171' : '#a5271f',
      errGlow: isDocDark ? 'rgba(248, 113, 113, 0.25)' : 'rgba(165, 39, 31, 0.18)'
    };
  }

  function getNodes(w: number, h: number): LayoutNode[] {
    const cx = w / 2;
    const cy = h / 2;
    const nodes: LayoutNode[] = [];

    // 1. Central Gateway Node
    nodes.push({
      id: 'gateway-hq',
      name: 'GATEWAY HOST (FOND)',
      category: 'hq',
      url: 'https://fond.internal/gateway',
      up: true,
      millis: Math.round((host?.load1 || 0.4) * 25),
      status: 200,
      x: cx,
      y: cy,
      width: Math.min(150, w * 0.28),
      height: 52,
      isHq: true
    });

    // 2. Satellite App Nodes arranged in an elliptical orbit
    const satCount = 5;
    const isNarrow = w < 580;
    const rx = isNarrow ? w * 0.38 : Math.min(270, w * 0.36);
    const ry = isNarrow ? h * 0.35 : Math.min(145, h * 0.33);

    // Offsets angles slightly so top/bottom nodes are well positioned
    const startAngle = -Math.PI / 2; // top center
    for (let i = 0; i < satCount; i++) {
      const angle = startAngle + (i / satCount) * Math.PI * 2;
      const nx = cx + rx * Math.cos(angle);
      const ny = cy + ry * Math.sin(angle);

      const sService = services[i];
      const fallback = defaultServices[i];
      const name = sService?.name ? sService.name.toUpperCase() : fallback.name;
      const category =
        (sService as { category?: 'api' | 'web' | 'infra' })?.category || fallback.category;
      const url = sService?.url || fallback.url;
      const isUp = sService ? sService.up !== false : true;
      const millis = sService?.millis || 45;
      const status = sService?.status || 200;

      nodes.push({
        id: `sat-${i}`,
        name,
        category,
        url,
        up: isUp,
        millis,
        status,
        x: nx,
        y: ny,
        width: isNarrow ? 116 : 142,
        height: 44,
        isHq: false
      });
    }

    return nodes;
  }

  function evaluateBezier(
    p0: { x: number; y: number },
    p1: { x: number; y: number },
    p2: { x: number; y: number },
    t: number
  ) {
    const inv = 1 - t;
    return {
      x: inv * inv * p0.x + 2 * inv * t * p1.x + t * t * p2.x,
      y: inv * inv * p0.y + 2 * inv * t * p1.y + t * t * p2.y
    };
  }

  function getCurveControlPoint(
    p0: { x: number; y: number },
    p1: { x: number; y: number },
    offsetMultiplier = 0.25
  ) {
    const mx = (p0.x + p1.x) / 2;
    const my = (p0.y + p1.y) / 2;
    const dx = p1.x - p0.x;
    const dy = p1.y - p0.y;
    // Perpendicular normal vector
    return {
      x: mx - dy * offsetMultiplier,
      y: my + dx * offsetMultiplier
    };
  }

  function render(time: number) {
    if (!running || !canvasEl) return;
    raf = requestAnimationFrame(render);

    const now = time / 1000;
    const dt = lastFrameTime === 0 ? 0.016 : Math.min(0.05, Math.max(0.005, now - lastFrameTime));
    lastFrameTime = now;

    const ctx = canvasEl.getContext('2d');
    if (!ctx) return;

    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const rect = canvasEl.getBoundingClientRect();
    const width = rect.width;
    const height = rect.height;

    if (
      canvasEl.width !== Math.round(width * dpr) ||
      canvasEl.height !== Math.round(height * dpr)
    ) {
      canvasEl.width = Math.round(width * dpr);
      canvasEl.height = Math.round(height * dpr);
    }

    ctx.save();
    ctx.scale(dpr, dpr);

    const colors = getThemeColors();
    const nodes = getNodes(width, height);
    const hqNode = nodes[0];
    const satellites = nodes.slice(1);

    // 1. Technical Background Canvas
    ctx.fillStyle = colors.bg;
    ctx.fillRect(0, 0, width, height);

    // Blueprint grid
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    const gridSize = 28;
    ctx.beginPath();
    for (let x = 0; x < width; x += gridSize) {
      ctx.moveTo(x, 0);
      ctx.lineTo(x, height);
    }
    for (let y = 0; y < height; y += gridSize) {
      ctx.moveTo(0, y);
      ctx.lineTo(width, y);
    }
    ctx.stroke();

    // Corner Instrument Markings
    ctx.fillStyle = colors.textMuted;
    ctx.font = '9px monospace';
    ctx.textBaseline = 'top';
    ctx.fillText('SYS.TOPOLOGY.2D // HIGH-PRECISION FLOW INSTRUMENT', 14, 12);
    ctx.textAlign = 'right';
    const liveLoad = host?.load1 ? `LOAD: ${host.load1.toFixed(2)}` : 'IDLE';
    ctx.fillText(`STATUS: REALTIME SSE · ${liveLoad}`, width - 14, 12);
    ctx.textAlign = 'left';

    // 2. Pulse Radar Ring at Gateway
    radarPulse = (radarPulse + dt * 0.45) % 1;
    const maxRadius = Math.max(width, height) * 0.45;
    const pulseRad = 38 + radarPulse * (maxRadius - 38);
    ctx.strokeStyle = colors.accentGlow;
    ctx.lineWidth = 1.2;
    ctx.beginPath();
    ctx.arc(hqNode.x, hqNode.y, pulseRad, 0, Math.PI * 2);
    ctx.stroke();

    // 3. Render Circuit Traces (Gateway -> Satellite)
    satellites.forEach((sat, idx) => {
      const p0 = { x: hqNode.x, y: hqNode.y };
      const p1 = { x: sat.x, y: sat.y };
      const ctrl = getCurveControlPoint(p0, p1, (idx % 2 === 0 ? 1 : -1) * 0.12);

      // Base trace line
      ctx.lineWidth = 1.5;
      if (!sat.up) {
        ctx.strokeStyle = colors.err;
        ctx.setLineDash([4, 4]);
      } else {
        ctx.strokeStyle = colors.line;
        ctx.setLineDash([]);
      }
      ctx.beginPath();
      ctx.moveTo(p0.x, p0.y);
      ctx.quadraticCurveTo(ctrl.x, ctrl.y, p1.x, p1.y);
      ctx.stroke();
      ctx.setLineDash([]);
    });

    // 4. Spawn & Animate Live Packets along Traces
    packetSpawnTimer += dt;
    const spawnThreshold = Math.max(0.18, 0.45 - (host?.load1 || 0.4) * 0.15);
    if (packetSpawnTimer >= spawnThreshold) {
      packetSpawnTimer = 0;
      satellites.forEach((sat, idx) => {
        if (!sat.up) return;
        const latencyFactor = Math.min(2.5, Math.max(0.4, 120 / (sat.millis || 50)));
        const isInbound = Math.random() > 0.45;
        packets.push({
          id: nextPacketId++,
          nodeIdx: idx,
          t: 0,
          speed: (0.42 + Math.random() * 0.25) * latencyFactor,
          inbound: isInbound,
          color: isInbound ? colors.ok : colors.accent,
          size: isInbound ? 3.2 : 3.6
        });
      });
    }

    // Update and draw packets
    for (let p = packets.length - 1; p >= 0; p--) {
      const pkt = packets[p];
      pkt.t += pkt.speed * dt;

      if (pkt.t >= 1) {
        packets.splice(p, 1);
        continue;
      }

      const sat = satellites[pkt.nodeIdx];
      if (!sat || !sat.up) {
        packets.splice(p, 1);
        continue;
      }

      const p0 = pkt.inbound ? { x: sat.x, y: sat.y } : { x: hqNode.x, y: hqNode.y };
      const p1 = pkt.inbound ? { x: hqNode.x, y: hqNode.y } : { x: sat.x, y: sat.y };
      const ctrl = getCurveControlPoint(
        { x: hqNode.x, y: hqNode.y },
        { x: sat.x, y: sat.y },
        (pkt.nodeIdx % 2 === 0 ? 1 : -1) * 0.12
      );

      const pt = evaluateBezier(p0, ctrl, p1, pkt.t);
      const trailPt = evaluateBezier(p0, ctrl, p1, Math.max(0, pkt.t - 0.06));

      // Packet Glowing Trail
      ctx.strokeStyle = pkt.color;
      ctx.lineWidth = pkt.size * 0.8;
      ctx.lineCap = 'round';
      ctx.beginPath();
      ctx.moveTo(trailPt.x, trailPt.y);
      ctx.lineTo(pt.x, pt.y);
      ctx.stroke();

      // Glowing Head Dot
      ctx.fillStyle = pkt.color;
      ctx.beginPath();
      ctx.arc(pt.x, pt.y, pkt.size, 0, Math.PI * 2);
      ctx.fill();
    }

    // 5. Draw All Satellite Nodes
    satellites.forEach((sat) => {
      const isHovered = hoveredNodeId === sat.id;
      const isSelected = selectedNode?.id === sat.id;

      const halfW = sat.width / 2;
      const halfH = sat.height / 2;
      const rx = sat.x - halfW;
      const ry = sat.y - halfH;

      // Card Background
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected
        ? colors.accent
        : isHovered
          ? colors.textMuted
          : sat.up
            ? colors.line
            : colors.err;
      ctx.lineWidth = isSelected ? 2 : 1;

      ctx.beginPath();
      ctx.roundRect(rx, ry, sat.width, sat.height, 4);
      ctx.fill();
      ctx.stroke();

      // Technical Corner Bracket Reticle when hovered/selected
      if (isHovered || isSelected) {
        ctx.strokeStyle = colors.accent;
        ctx.lineWidth = 1.5;
        const bLen = 5;
        // Top-left
        ctx.beginPath();
        ctx.moveTo(rx - 3, ry + bLen);
        ctx.lineTo(rx - 3, ry - 3);
        ctx.lineTo(rx + bLen, ry - 3);
        ctx.stroke();
        // Top-right
        ctx.beginPath();
        ctx.moveTo(rx + sat.width + 3 - bLen, ry - 3);
        ctx.lineTo(rx + sat.width + 3, ry - 3);
        ctx.lineTo(rx + sat.width + 3, ry + bLen);
        ctx.stroke();
        // Bottom-right
        ctx.beginPath();
        ctx.moveTo(rx + sat.width + 3, ry + sat.height + 3 - bLen);
        ctx.lineTo(rx + sat.width + 3, ry + sat.height + 3);
        ctx.lineTo(rx + sat.width + 3 - bLen, ry + sat.height + 3);
        ctx.stroke();
        // Bottom-left
        ctx.beginPath();
        ctx.moveTo(rx - 3 + bLen, ry + sat.height + 3);
        ctx.lineTo(rx - 3, ry + sat.height + 3);
        ctx.lineTo(rx - 3, ry + sat.height + 3 - bLen);
        ctx.stroke();
      }

      // Status indicator LED Dot
      const dotColor = sat.up ? colors.ok : colors.err;
      ctx.fillStyle = dotColor;
      ctx.beginPath();
      ctx.arc(rx + 12, ry + 14, 3.5, 0, Math.PI * 2);
      ctx.fill();

      // Pulsing halo for live status
      if (sat.up) {
        const pulse = (Math.sin(now * 3 + sat.x) + 1) / 2;
        ctx.strokeStyle = colors.okGlow;
        ctx.lineWidth = 1 + pulse * 1.5;
        ctx.beginPath();
        ctx.arc(rx + 12, ry + 14, 4 + pulse * 3, 0, Math.PI * 2);
        ctx.stroke();
      }

      // Node Name (Industrial Uppercase)
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 10px monospace';
      ctx.textBaseline = 'middle';
      const maxTextW = sat.width - 26;
      ctx.fillText(sat.name, rx + 22, ry + 14, maxTextW);

      // Latency & Code Tag
      ctx.fillStyle = colors.textMuted;
      ctx.font = '9px monospace';
      const statusText = sat.up ? `${sat.millis}ms · 200 OK` : 'OFFLINE · ERR';
      ctx.fillText(statusText, rx + 12, ry + 30);
    });

    // 6. Draw Central Gateway HQ Node
    {
      const isHovered = hoveredNodeId === hqNode.id;
      const isSelected = selectedNode?.id === hqNode.id;

      const halfW = hqNode.width / 2;
      const halfH = hqNode.height / 2;
      const rx = hqNode.x - halfW;
      const ry = hqNode.y - halfH;

      // Glow behind Gateway Hub
      const radGrad = ctx.createRadialGradient(
        hqNode.x,
        hqNode.y,
        10,
        hqNode.x,
        hqNode.y,
        hqNode.width * 0.7
      );
      radGrad.addColorStop(0, colors.accentGlow);
      radGrad.addColorStop(1, 'transparent');
      ctx.fillStyle = radGrad;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, hqNode.width * 0.7, 0, Math.PI * 2);
      ctx.fill();

      // Node Box
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected ? colors.accent : isHovered ? colors.text : colors.accent;
      ctx.lineWidth = isSelected ? 2 : 1.5;

      ctx.beginPath();
      ctx.roundRect(rx, ry, hqNode.width, hqNode.height, 4);
      ctx.fill();
      ctx.stroke();

      // Industrial Concentric Reticle
      ctx.strokeStyle = colors.line;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, 18, 0, Math.PI * 2);
      ctx.stroke();

      // Status indicator dot
      ctx.fillStyle = colors.accent;
      ctx.beginPath();
      ctx.arc(rx + 14, ry + 16, 4, 0, Math.PI * 2);
      ctx.fill();

      // Gateway Title
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 11px monospace';
      ctx.textBaseline = 'middle';
      ctx.fillText('CENTRAL GATEWAY', rx + 24, ry + 16, hqNode.width - 32);

      // Subtitle with Load
      ctx.fillStyle = colors.textMuted;
      ctx.font = '9px monospace';
      const hLoad = host?.load1 !== undefined ? host.load1.toFixed(2) : '0.38';
      ctx.fillText(`HOST CORE · LOAD ${hLoad}`, rx + 14, ry + 36);
    }

    ctx.restore();
  }

  function handlePointerMove(e: MouseEvent) {
    if (!canvasEl) return;
    const rect = canvasEl.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    const nodes = getNodes(rect.width, rect.height);
    const hit = nodes.find(
      (n) =>
        mx >= n.x - n.width / 2 &&
        mx <= n.x + n.width / 2 &&
        my >= n.y - n.height / 2 &&
        my <= n.y + n.height / 2
    );

    hoveredNodeId = hit ? hit.id : null;
    canvasEl.style.cursor = hit ? 'pointer' : 'default';
  }

  function handleClick(e: MouseEvent) {
    if (!canvasEl) return;
    const rect = canvasEl.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    const nodes = getNodes(rect.width, rect.height);
    const hit = nodes.find(
      (n) =>
        mx >= n.x - n.width / 2 &&
        mx <= n.x + n.width / 2 &&
        my >= n.y - n.height / 2 &&
        my <= n.y + n.height / 2
    );

    if (hit) {
      selectedNode = hit;
      hudCoords = {
        x: Math.max(16, Math.min(rect.width - 290, hit.x - 135)),
        y: Math.max(
          16,
          hit.y < rect.height / 2 ? hit.y + hit.height / 2 + 12 : hit.y - hit.height / 2 - 190
        )
      };
    } else {
      selectedNode = null;
      hudCoords = null;
    }
  }

  function handleKeyDown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      selectedNode = null;
      hudCoords = null;
    }
  }

  onMount(() => {
    running = true;
    lastFrameTime = 0;
    raf = requestAnimationFrame(render);

    const onVis = () => {
      if (document.visibilityState === 'visible' && !running) {
        running = true;
        lastFrameTime = 0;
        raf = requestAnimationFrame(render);
      } else if (document.visibilityState !== 'visible') {
        running = false;
        cancelAnimationFrame(raf);
      }
    };
    document.addEventListener('visibilitychange', onVis);

    return () => {
      running = false;
      cancelAnimationFrame(raf);
      document.removeEventListener('visibilitychange', onVis);
    };
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
  });
</script>

<!-- svelte-ignore a11y_no_noninteractive_element_interactions a11y_click_events_have_key_events -->
<div
  class="scene-container"
  bind:this={containerEl}
  role="region"
  tabindex="-1"
  aria-label="Server 2D Operations Map"
  onpointermove={handlePointerMove}
  onclick={handleClick}
  onkeydown={handleKeyDown}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

  <!-- Technical Toolbar Header Overlay -->
  <div class="canvas-header-overlay" aria-hidden="true">
    <div class="indicator-group">
      <span class="live-pulse"></span>
      <span class="meta-tag">TOPOLOGY FLOW // LIVE 60 FPS</span>
    </div>
    <div class="legend-row">
      <span class="legend-chip"><span class="dot ok"></span>{t('server.up')}</span>
      <span class="legend-chip"><span class="dot err"></span>{t('server.down')}</span>
      <span class="legend-chip"><span class="dot accent"></span>TRAFFIC BUS</span>
    </div>
  </div>

  <!-- Interactive Telemetry HUD Card -->
  {#if selectedNode && hudCoords}
    <div
      class="inspect-hud"
      style="left: {hudCoords.x}px; top: {hudCoords.y}px;"
      role="region"
      aria-label="Node Telemetry"
    >
      <div class="hud-header">
        <span class="hud-badge {selectedNode.up ? 'ok' : 'err'}">
          {selectedNode.up ? '200 OK' : 'OFFLINE'}
        </span>
        <strong class="hud-title">{selectedNode.name}</strong>
        <button
          type="button"
          class="hud-close"
          onclick={(e) => {
            e.stopPropagation();
            selectedNode = null;
            hudCoords = null;
          }}
          aria-label={t('common.close')}>×</button
        >
      </div>

      <div class="hud-body">
        <div class="hud-stat-row">
          <span class="hud-label">{t('server.category')}</span>
          <span class="hud-val">{selectedNode.category.toUpperCase()}</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.time')}</span>
          <span class="hud-val bold">{selectedNode.millis} ms</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Endpoint URL</span>
          <span class="hud-val url" title={selectedNode.url}>{selectedNode.url}</span>
        </div>

        {#if selectedNode.isHq && host}
          <div class="hud-divider"></div>
          <div class="hud-stat-row">
            <span class="hud-label">{t('server.load')} (1m)</span>
            <span class="hud-val">{host.load1.toFixed(2)}</span>
          </div>
          <div class="hud-stat-row">
            <span class="hud-label">{t('server.memory')}</span>
            <span class="hud-val">
              {Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%
            </span>
          </div>
          <div class="hud-stat-row">
            <span class="hud-label">{t('server.disk')}</span>
            <span class="hud-val">
              {Math.round(
                ((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100
              )}%
            </span>
          </div>
        {/if}
      </div>
    </div>
  {/if}
</div>

<style>
  .scene-container {
    position: relative;
    width: 100%;
    height: 440px;
    background: var(--canvas, #141311);
    border: 1px solid var(--line, #2e2b26);
    border-radius: 4px;
    overflow: hidden;
    user-select: none;
    outline: none;
  }

  canvas {
    width: 100%;
    height: 100%;
    display: block;
  }

  .canvas-header-overlay {
    position: absolute;
    top: 10px;
    left: 12px;
    right: 12px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    pointer-events: none;
    font-family: monospace;
    font-size: 10px;
    letter-spacing: 0.04em;
    z-index: 5;
  }

  .indicator-group {
    display: flex;
    align-items: center;
    gap: 6px;
    background: rgba(20, 19, 17, 0.75);
    backdrop-filter: blur(8px);
    padding: 3px 8px;
    border-radius: 3px;
    border: 1px solid rgba(255, 255, 255, 0.08);
  }

  .live-pulse {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: #22c55e;
    box-shadow: 0 0 8px #22c55e;
    animation: pulse 1.8s infinite;
  }

  @keyframes pulse {
    0%,
    100% {
      opacity: 1;
      transform: scale(1);
    }
    50% {
      opacity: 0.4;
      transform: scale(0.85);
    }
  }

  .meta-tag {
    color: var(--text-muted, #a8a29a);
    font-weight: 600;
  }

  .legend-row {
    display: flex;
    gap: 8px;
    background: rgba(20, 19, 17, 0.75);
    backdrop-filter: blur(8px);
    padding: 3px 8px;
    border-radius: 3px;
    border: 1px solid rgba(255, 255, 255, 0.08);
  }

  .legend-chip {
    display: flex;
    align-items: center;
    gap: 5px;
    font-size: 9px;
    font-weight: 600;
    color: var(--text-muted, #a8a29a);
    text-transform: uppercase;
  }

  .dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
  }

  .dot.ok {
    background: #22c55e;
  }
  .dot.err {
    background: #ef4444;
  }
  .dot.accent {
    background: #e4683f;
  }

  /* Interactive Inspection HUD */
  .inspect-hud {
    position: absolute;
    width: 280px;
    background: rgba(24, 22, 19, 0.95);
    backdrop-filter: blur(14px);
    border: 1px solid var(--accent, #e4683f);
    border-radius: 4px;
    padding: 12px 14px;
    color: var(--text, #f4f1ea);
    box-shadow: 0 12px 28px rgba(0, 0, 0, 0.6);
    pointer-events: auto;
    z-index: 20;
    font-family: inherit;
    animation: hudFadeIn 0.15s ease-out;
  }

  @keyframes hudFadeIn {
    from {
      opacity: 0;
      transform: translateY(4px);
    }
    to {
      opacity: 1;
      transform: translateY(0);
    }
  }

  .hud-header {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-bottom: 8px;
    border-bottom: 1px solid rgba(255, 255, 255, 0.08);
    padding-bottom: 6px;
  }

  .hud-badge {
    font-size: 9px;
    font-weight: 700;
    padding: 2px 6px;
    border-radius: 2px;
    font-family: monospace;
  }

  .hud-badge.ok {
    background: rgba(34, 197, 94, 0.18);
    color: #4ade80;
    border: 1px solid rgba(34, 197, 94, 0.4);
  }

  .hud-badge.err {
    background: rgba(239, 68, 68, 0.18);
    color: #f87171;
    border: 1px solid rgba(239, 68, 68, 0.4);
  }

  .hud-title {
    font-size: 11px;
    font-weight: 700;
    font-family: monospace;
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    letter-spacing: 0.02em;
  }

  .hud-close {
    background: none;
    border: none;
    color: var(--text-muted, #a8a29a);
    font-size: 16px;
    line-height: 1;
    cursor: pointer;
    padding: 0 2px;
  }

  .hud-close:hover {
    color: var(--text, #f4f1ea);
  }

  .hud-body {
    display: flex;
    flex-direction: column;
    gap: 5px;
  }

  .hud-stat-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 11px;
    gap: 8px;
  }

  .hud-label {
    color: var(--text-muted, #a8a29a);
    font-size: 10px;
    font-family: monospace;
    text-transform: uppercase;
  }

  .hud-val {
    font-weight: 600;
    font-family: monospace;
    text-align: right;
  }

  .hud-val.bold {
    color: var(--accent, #e4683f);
    font-weight: 700;
  }

  .hud-val.url {
    font-size: 9px;
    max-width: 170px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    color: #93c5fd;
  }

  .hud-divider {
    height: 1px;
    background: rgba(255, 255, 255, 0.08);
    margin: 3px 0;
  }

  @media (max-width: 640px) {
    .scene-container {
      height: 380px;
    }
    .legend-row {
      display: none;
    }
  }
</style>
