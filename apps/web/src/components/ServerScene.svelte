<script lang="ts">
  /**
   * Fond 2D Operational Topology & Real-Time Traffic Flow Canvas
   * Precision Industrial / Aerospace Telemetry Console
   *
   * Features:
   * - 100% harmonized with fond tokens (terracotta accent, paper-canvas/dark-canvas, industrial lines).
   * - Central Gateway HQ, Satellite APIs, and Postgres Data Vault with corner reticles and industrial typography.
   * - Dedicated dual-conduit bus to Postgres Data Vault with distinct cyan vault telemetry.
   * - Smooth data packet flows driven by actual latency and host load.
   * - Strict `prefers-reduced-motion` compliance (static schematic state with no moving particles).
   * - Tactile Viewfinder controls (drag, mouse wheel, tap-to-focus, zoom toolbar, double-click/ESC reset).
   * - Precision Inspection HUD with tabular stats and mobile-safe bounds.
   */
  import { onMount, onDestroy } from 'svelte';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import type { MonitorStatus } from '$lib/monitors';
  import { t } from '$lib/i18n.svelte';

  let {
    services = [],
    host = null,
    dbMonitor = null,
    backupMonitor = null,
    gateway = null
  }: {
    services: ServiceHealth[];
    host: HostMetrics | null;
    dbMonitor?: MonitorStatus | null;
    backupMonitor?: MonitorStatus | null;
    /** The API this screen talks to: live SSE state and the measured browser RTT. */
    gateway?: { up: boolean; millis: number | null } | null;
  } = $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let containerEl: HTMLDivElement | undefined = $state();

  interface FlowPacket {
    id: number;
    nodeIdx: number | 'db';
    t: number;
    speed: number;
    inbound: boolean;
    color: string;
    size: number;
  }

  interface LayoutNode {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra' | 'db';
    url: string;
    up: boolean;
    /** Null when nothing was measured: the node must not print a number. */
    millis: number | null;
    status: number | null;
    /** False when the node has no telemetry at all; it reads NO DATA, not a status. */
    hasData: boolean;
    x: number;
    y: number;
    width: number;
    height: number;
    isHq: boolean;
    isDb?: boolean;
    backupUp?: boolean | null;
  }

  // Viewfinder Camera State
  const DEFAULT_ZOOM = 0.74;
  let viewZoom = $state(DEFAULT_ZOOM);
  let viewTargetZoom = DEFAULT_ZOOM;
  let viewPanX = $state(0);
  let viewPanY = $state(0);
  let viewTargetPanX = 0;
  let viewTargetPanY = 0;

  let isDragging = false;
  let dragStart = { x: 0, y: 0 };
  let panStart = { x: 0, y: 0 };
  let hasDragged = false;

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

  // No invented service catalogue: the orbit draws only services the API actually
  // returned. A placeholder node used to claim "200 OK" for services never probed.

  function getThemeColors() {
    const isDocDark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    return {
      dark: isDocDark,
      bg: isDocDark ? '#141311' : '#f4f1ea',
      surface: isDocDark ? '#1c1a17' : '#fffdf8',
      surface2: isDocDark ? '#242119' : '#ece8df',
      line: isDocDark ? '#2e2b26' : '#d8d2c4',
      lineSubtle: isDocDark ? 'rgba(255, 255, 255, 0.06)' : 'rgba(0, 0, 0, 0.06)',
      lineGridMajor: isDocDark ? 'rgba(255, 255, 255, 0.12)' : 'rgba(0, 0, 0, 0.11)',
      text: isDocDark ? '#f4f1ea' : '#141311',
      textMuted: isDocDark ? '#a8a29a' : '#5f5c55',
      textDim: isDocDark ? '#736d64' : '#8c867a',
      accent: isDocDark ? '#e4683f' : '#b23a1a', // fond terracotta
      accentSoft: isDocDark ? '#2a1d16' : '#f3e2da',
      accentGlow: isDocDark ? 'rgba(228, 104, 63, 0.28)' : 'rgba(178, 58, 26, 0.2)',
      ok: isDocDark ? '#5fbf8a' : '#1f7a4d', // fond ok
      okSoft: isDocDark ? '#17271e' : '#e2f0e8',
      okGlow: isDocDark ? 'rgba(95, 191, 138, 0.3)' : 'rgba(31, 122, 77, 0.22)',
      err: isDocDark ? '#f0827a' : '#a5271f', // fond danger
      errSoft: isDocDark ? '#2a1a18' : '#f7e2df',
      errGlow: isDocDark ? 'rgba(240, 130, 122, 0.3)' : 'rgba(165, 39, 31, 0.22)',
      dbCyan: isDocDark ? '#38bdf8' : '#0284c7', // Postgres vault cyan
      dbCyanGlow: isDocDark ? 'rgba(56, 189, 248, 0.28)' : 'rgba(2, 132, 199, 0.2)'
    };
  }

  function getNodes(w: number, h: number): LayoutNode[] {
    const cx = w / 2;
    const cy = h / 2;
    const nodes: LayoutNode[] = [];

    // 1. Central Gateway Node (Terracotta Core)
    nodes.push({
      id: 'gateway-hq',
      name: 'CENTRAL GATEWAY',
      category: 'hq',
      url: typeof location !== 'undefined' ? location.origin : '',
      up: gateway?.up === true,
      millis: gateway?.millis ?? null,
      status: null,
      hasData: gateway !== null,
      x: cx,
      y: cy,
      width: 172,
      height: 56,
      isHq: true
    });

    // 2. Satellite App Nodes arranged in a spacious orbit.
    // One node per real service; an empty service list means no orbit, not a
    // fake fleet. A hardcoded count here used to crash the render loop when
    // skyward was removed from the service list.
    const satCount = services.length;
    const rx = 360;
    const ry = 195;
    const startAngle = -Math.PI / 2;

    for (let i = 0; i < satCount; i++) {
      const angle = startAngle + (i / satCount) * Math.PI * 2;
      const nx = cx + rx * Math.cos(angle);
      const ny = cy + ry * Math.sin(angle);

      const sService = services[i];

      nodes.push({
        id: `sat-${i}`,
        name: sService.name.toUpperCase(),
        category: (sService as { category?: 'api' | 'web' | 'infra' }).category || 'api',
        url: sService.url,
        up: sService.up === true,
        millis: sService.millis ?? null,
        status: sService.status ?? null,
        hasData: true,
        x: nx,
        y: ny,
        width: 154,
        height: 48,
        isHq: false
      });
    }

    // 3. Postgres Data Vault Node (Dual-bus to Gateway)
    nodes.push({
      id: 'db-vault',
      name: 'POSTGRES DATA VAULT',
      category: 'db',
      url: dbMonitor?.url || '',
      up: dbMonitor?.up === true,
      millis: dbMonitor?.latencyMs ?? null,
      status: dbMonitor?.statusCode ?? null,
      // A monitor that exists but has never been checked (up === null) is unknown,
      // not offline: it must read NO DATA like a missing monitor.
      hasData: dbMonitor !== null && dbMonitor.up !== null,
      x: cx,
      y: cy + 132,
      width: 180,
      height: 50,
      isHq: false,
      isDb: true,
      backupUp: backupMonitor ? backupMonitor.up === true : null
    });

    return nodes;
  }

  /** Honest one-line telemetry: never invents a latency or an HTTP code. */
  function telemetryLine(node: LayoutNode): string {
    if (!node.hasData) return 'NO DATA';
    if (!node.up) return 'OFFLINE · FAULT';
    const parts: string[] = [];
    if (node.millis !== null) parts.push(`${node.millis}ms`);
    if (node.status !== null) parts.push(`HTTP ${node.status}`);
    return parts.length > 0 ? parts.join(' · ') : 'UP';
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
    offsetMultiplier = 0.22
  ) {
    const mx = (p0.x + p1.x) / 2;
    const my = (p0.y + p1.y) / 2;
    const dx = p1.x - p0.x;
    const dy = p1.y - p0.y;
    return {
      x: mx - dy * offsetMultiplier,
      y: my + dx * offsetMultiplier
    };
  }

  function drawReticleCorners(
    ctx: CanvasRenderingContext2D,
    rx: number,
    ry: number,
    rw: number,
    rh: number,
    color: string,
    len = 6,
    offset = 3
  ) {
    ctx.strokeStyle = color;
    ctx.lineWidth = 1.3;
    // top-left
    ctx.beginPath();
    ctx.moveTo(rx - offset, ry - offset + len);
    ctx.lineTo(rx - offset, ry - offset);
    ctx.lineTo(rx - offset + len, ry - offset);
    ctx.stroke();
    // top-right
    ctx.beginPath();
    ctx.moveTo(rx + rw + offset - len, ry - offset);
    ctx.lineTo(rx + rw + offset, ry - offset);
    ctx.lineTo(rx + rw + offset, ry - offset + len);
    ctx.stroke();
    // bottom-right
    ctx.beginPath();
    ctx.moveTo(rx + rw + offset, ry + rh + offset - len);
    ctx.lineTo(rx + rw + offset, ry + rh + offset);
    ctx.lineTo(rx + rw + offset - len, ry + rh + offset);
    ctx.stroke();
    // bottom-left
    ctx.beginPath();
    ctx.moveTo(rx - offset + len, ry + rh + offset);
    ctx.lineTo(rx - offset, ry + rh + offset);
    ctx.lineTo(rx - offset, ry + rh + offset - len);
    ctx.stroke();
  }

  function render(time: number) {
    if (!running || !canvasEl) return;
    raf = requestAnimationFrame(render);

    const now = time / 1000;
    const dt = lastFrameTime === 0 ? 0.016 : Math.min(0.05, Math.max(0.005, now - lastFrameTime));
    lastFrameTime = now;

    // Smooth Camera Lerp
    viewZoom += (viewTargetZoom - viewZoom) * 0.14;
    viewPanX += (viewTargetPanX - viewPanX) * 0.14;
    viewPanY += (viewTargetPanY - viewPanY) * 0.14;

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

    // 1. Technical Background Canvas
    ctx.fillStyle = colors.bg;
    ctx.fillRect(0, 0, width, height);

    // Coordinate Grid & Schematic Space
    ctx.save();
    const cx = width / 2;
    const cy = height / 2;

    ctx.translate(cx, cy);
    ctx.scale(viewZoom, viewZoom);
    ctx.translate(-cx + viewPanX, -cy + viewPanY);

    const nodes = getNodes(width, height);
    const hqNode = nodes[0];
    const satellites = nodes.filter((n) => !n.isHq && !n.isDb);
    const dbNode = nodes.find((n) => n.isDb);

    // Dual-density schematic grid
    const minGridX = cx - 1400;
    const maxGridX = cx + 1400;
    const minGridY = cy - 900;
    const maxGridY = cy + 900;

    // Minor grid lines
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (let x = minGridX; x <= maxGridX; x += 32) {
      ctx.moveTo(x, minGridY);
      ctx.lineTo(x, maxGridY);
    }
    for (let y = minGridY; y <= maxGridY; y += 32) {
      ctx.moveTo(minGridX, y);
      ctx.lineTo(maxGridX, y);
    }
    ctx.stroke();

    // Major grid ticks & crosshairs
    ctx.strokeStyle = colors.lineGridMajor;
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (let x = minGridX; x <= maxGridX; x += 128) {
      ctx.moveTo(x, minGridY);
      ctx.lineTo(x, maxGridY);
    }
    for (let y = minGridY; y <= maxGridY; y += 128) {
      ctx.moveTo(minGridX, y);
      ctx.lineTo(maxGridX, y);
    }
    ctx.stroke();

    // Subtle intersection marks
    ctx.fillStyle = colors.textDim;
    for (let x = minGridX + 64; x <= maxGridX; x += 128) {
      for (let y = minGridY + 64; y <= maxGridY; y += 128) {
        ctx.fillRect(x - 1, y - 1, 2, 2);
      }
    }

    const prefersReduced =
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    // 2. Pulse Radar Ring at Gateway (disabled on reduced motion)
    if (!prefersReduced) {
      radarPulse = (radarPulse + dt * 0.3) % 1;
      const maxRadius = 480;
      const pulseRad = 48 + radarPulse * (maxRadius - 48);
      ctx.strokeStyle = colors.accentGlow;
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, pulseRad, 0, Math.PI * 2);
      ctx.stroke();
    }

    // Outer Orbital Reference Ring
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 6]);
    ctx.beginPath();
    ctx.ellipse(cx, cy, 360, 195, 0, 0, Math.PI * 2);
    ctx.stroke();
    ctx.setLineDash([]);

    // 3. Render Circuit Traces (Gateway -> Satellite)
    satellites.forEach((sat, idx) => {
      const p0 = { x: hqNode.x, y: hqNode.y };
      const p1 = { x: sat.x, y: sat.y };
      const ctrl = getCurveControlPoint(p0, p1, (idx % 2 === 0 ? 1 : -1) * 0.12);

      // Base trace line
      ctx.lineWidth = 1.4;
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

      // Terminal solder pad at satellite
      ctx.fillStyle = sat.up ? colors.ok : colors.err;
      ctx.beginPath();
      ctx.arc(sat.x, sat.y, 2.5, 0, Math.PI * 2);
      ctx.fill();

      // Static indicator pips if reduced motion
      if (prefersReduced && sat.up) {
        const midPt = evaluateBezier(p0, ctrl, p1, 0.5);
        ctx.fillStyle = colors.accent;
        ctx.beginPath();
        ctx.arc(midPt.x, midPt.y, 2.8, 0, Math.PI * 2);
        ctx.fill();
      }
    });

    // Dedicated High-Speed Storage Bus (Gateway -> Postgres Data Vault)
    if (dbNode) {
      const p0 = { x: hqNode.x, y: hqNode.y + hqNode.height / 2 };
      const p1 = { x: dbNode.x, y: dbNode.y - dbNode.height / 2 };

      ctx.lineWidth = 1.6;
      ctx.strokeStyle = dbNode.up ? colors.dbCyan : colors.err;
      if (!dbNode.up) ctx.setLineDash([4, 4]);

      // Dual-track bus
      ctx.beginPath();
      ctx.moveTo(p0.x - 6, p0.y);
      ctx.lineTo(p1.x - 6, p1.y);
      ctx.moveTo(p0.x + 6, p0.y);
      ctx.lineTo(p1.x + 6, p1.y);
      ctx.stroke();
      ctx.setLineDash([]);

      // Bus cross rungs
      ctx.strokeStyle = colors.lineSubtle;
      ctx.lineWidth = 1;
      const rungCount = 4;
      for (let r = 1; r <= rungCount; r++) {
        const ry = p0.y + ((p1.y - p0.y) / (rungCount + 1)) * r;
        ctx.beginPath();
        ctx.moveTo(p0.x - 6, ry);
        ctx.lineTo(p0.x + 6, ry);
        ctx.stroke();
      }

      if (prefersReduced && dbNode.up) {
        ctx.fillStyle = colors.dbCyan;
        ctx.beginPath();
        ctx.arc(p0.x, (p0.y + p1.y) / 2, 3, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    // 4. Spawn & Animate Live Traffic Packets
    packetSpawnTimer += dt;
    const spawnThreshold = Math.max(0.18, 0.42 - (host?.load1 || 0.4) * 0.14);
    if (!prefersReduced && packetSpawnTimer >= spawnThreshold) {
      packetSpawnTimer = 0;
      satellites.forEach((sat, idx) => {
        if (!sat.up) return;
        const latencyFactor = Math.min(2.4, Math.max(0.4, 110 / (sat.millis ?? 110)));
        const isInbound = Math.random() > 0.45;
        packets.push({
          id: nextPacketId++,
          nodeIdx: idx,
          t: 0,
          speed: (0.34 + Math.random() * 0.2) * latencyFactor,
          inbound: isInbound,
          color: isInbound ? colors.ok : colors.accent,
          size: isInbound ? 3.2 : 3.6
        });
      });

      if (dbNode && dbNode.up) {
        const isInbound = Math.random() > 0.5;
        packets.push({
          id: nextPacketId++,
          nodeIdx: 'db',
          t: 0,
          speed: 0.58 + Math.random() * 0.22,
          inbound: isInbound,
          color: colors.dbCyan,
          size: 3.5
        });
      }
    }

    // Update and draw packets (only if motion allowed)
    if (!prefersReduced) {
      for (let p = packets.length - 1; p >= 0; p--) {
        const pkt = packets[p];
        pkt.t += pkt.speed * dt;

        if (pkt.t >= 1) {
          packets.splice(p, 1);
          continue;
        }

        if (pkt.nodeIdx === 'db') {
          if (!dbNode || !dbNode.up) {
            packets.splice(p, 1);
            continue;
          }
          const p0 = pkt.inbound
            ? { x: dbNode.x, y: dbNode.y - dbNode.height / 2 }
            : { x: hqNode.x, y: hqNode.y + hqNode.height / 2 };
          const p1 = pkt.inbound
            ? { x: hqNode.x, y: hqNode.y + hqNode.height / 2 }
            : { x: dbNode.x, y: dbNode.y - dbNode.height / 2 };

          const trackOffset = pkt.inbound ? -6 : 6;
          const ptX = p0.x + trackOffset;
          const ptY = p0.y + (p1.y - p0.y) * pkt.t;
          const trailY = p0.y + (p1.y - p0.y) * Math.max(0, pkt.t - 0.08);

          ctx.strokeStyle = pkt.color;
          ctx.lineWidth = pkt.size * 0.85;
          ctx.lineCap = 'round';
          ctx.beginPath();
          ctx.moveTo(ptX, trailY);
          ctx.lineTo(ptX, ptY);
          ctx.stroke();

          ctx.fillStyle = pkt.color;
          ctx.beginPath();
          ctx.arc(ptX, ptY, pkt.size, 0, Math.PI * 2);
          ctx.fill();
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

        // Packet Trail
        ctx.strokeStyle = pkt.color;
        ctx.lineWidth = pkt.size * 0.8;
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.moveTo(trailPt.x, trailPt.y);
        ctx.lineTo(pt.x, pt.y);
        ctx.stroke();

        // Packet Head
        ctx.fillStyle = pkt.color;
        ctx.beginPath();
        ctx.arc(pt.x, pt.y, pkt.size, 0, Math.PI * 2);
        ctx.fill();
      }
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

      // Top Status Stripe (2px hairline)
      ctx.fillStyle = sat.up ? colors.ok : colors.err;
      ctx.beginPath();
      ctx.roundRect(rx, ry, sat.width, 2.5, [4, 4, 0, 0]);
      ctx.fill();

      // Technical Corner Reticle Brackets
      drawReticleCorners(
        ctx,
        rx,
        ry,
        sat.width,
        sat.height,
        isSelected ? colors.accent : isHovered ? colors.textMuted : colors.lineSubtle,
        isSelected || isHovered ? 7 : 4,
        3
      );

      // Status LED Dot
      const dotColor = sat.up ? colors.ok : colors.err;
      ctx.fillStyle = dotColor;
      ctx.beginPath();
      ctx.arc(rx + 14, ry + 16, 3.5, 0, Math.PI * 2);
      ctx.fill();

      // Pulsing Halo if live and motion allowed
      if (sat.up && !prefersReduced) {
        const pulse = (Math.sin(now * 3 + sat.x) + 1) / 2;
        ctx.strokeStyle = colors.okGlow;
        ctx.lineWidth = 1 + pulse * 1.5;
        ctx.beginPath();
        ctx.arc(rx + 14, ry + 16, 4 + pulse * 2.8, 0, Math.PI * 2);
        ctx.stroke();
      }

      // Category Tag (e.g. [API] / [WEB])
      ctx.fillStyle = colors.textDim;
      ctx.font = '600 9px monospace';
      ctx.textBaseline = 'middle';
      const catTag = `[${sat.category.toUpperCase()}]`;
      ctx.fillText(catTag, rx + 24, ry + 16);

      // Node Name
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 10.5px monospace';
      ctx.fillText(sat.name, rx + 14, ry + 32, sat.width - 24);

      // Latency & Code Tag
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 9.5px monospace';
      const statusText = telemetryLine(sat);
      ctx.fillText(statusText, rx + 14, ry + 42);
    });

    // 6. Draw Postgres Data Vault Node
    if (dbNode) {
      const isHovered = hoveredNodeId === dbNode.id;
      const isSelected = selectedNode?.id === dbNode.id;

      const halfW = dbNode.width / 2;
      const halfH = dbNode.height / 2;
      const rx = dbNode.x - halfW;
      const ry = dbNode.y - halfH;

      // Glow behind Data Vault
      const dbGlow = ctx.createRadialGradient(
        dbNode.x,
        dbNode.y,
        8,
        dbNode.x,
        dbNode.y,
        dbNode.width * 0.58
      );
      dbGlow.addColorStop(0, colors.dbCyanGlow);
      dbGlow.addColorStop(1, 'transparent');
      ctx.fillStyle = dbGlow;
      ctx.beginPath();
      ctx.arc(dbNode.x, dbNode.y, dbNode.width * 0.58, 0, Math.PI * 2);
      ctx.fill();

      // Card Background
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected
        ? colors.dbCyan
        : isHovered
          ? colors.textMuted
          : dbNode.up
            ? colors.dbCyan
            : colors.err;
      ctx.lineWidth = isSelected ? 2 : 1.2;

      ctx.beginPath();
      ctx.roundRect(rx, ry, dbNode.width, dbNode.height, 4);
      ctx.fill();
      ctx.stroke();

      // Top Status Stripe
      ctx.fillStyle = dbNode.up ? colors.dbCyan : colors.err;
      ctx.beginPath();
      ctx.roundRect(rx, ry, dbNode.width, 2.5, [4, 4, 0, 0]);
      ctx.fill();

      // Corner Reticles
      drawReticleCorners(
        ctx,
        rx,
        ry,
        dbNode.width,
        dbNode.height,
        isSelected ? colors.dbCyan : isHovered ? colors.textMuted : colors.lineSubtle,
        isSelected || isHovered ? 7 : 4,
        3
      );

      // Status Dot
      ctx.fillStyle = dbNode.up ? colors.dbCyan : colors.err;
      ctx.beginPath();
      ctx.arc(rx + 14, ry + 16, 3.5, 0, Math.PI * 2);
      ctx.fill();

      if (dbNode.up && !prefersReduced) {
        const pulse = (Math.sin(now * 3.5 + dbNode.x) + 1) / 2;
        ctx.strokeStyle = colors.dbCyanGlow;
        ctx.lineWidth = 1 + pulse * 1.5;
        ctx.beginPath();
        ctx.arc(rx + 14, ry + 16, 4 + pulse * 2.8, 0, Math.PI * 2);
        ctx.stroke();
      }

      // Title
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 11px monospace';
      ctx.textBaseline = 'middle';
      ctx.fillText(dbNode.name, rx + 24, ry + 16, dbNode.width - 28);

      // Latency & Backup Telemetry
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 9.5px monospace';
      const backupStr =
        dbNode.backupUp === null ? 'BKUP: NO DATA' : dbNode.backupUp ? 'BKUP: OK' : 'BKUP: WARN';
      const dbStatusText =
        dbNode.hasData && dbNode.up
          ? `${telemetryLine(dbNode)} · ${backupStr}`
          : telemetryLine(dbNode);
      ctx.fillText(dbStatusText, rx + 14, ry + 34);
    }

    // 7. Draw Central Gateway HQ Node (Terracotta Anchor)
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
        hqNode.width * 0.75
      );
      radGrad.addColorStop(0, colors.accentGlow);
      radGrad.addColorStop(1, 'transparent');
      ctx.fillStyle = radGrad;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, hqNode.width * 0.75, 0, Math.PI * 2);
      ctx.fill();

      // Node Box
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected ? colors.accent : isHovered ? colors.text : colors.accent;
      ctx.lineWidth = isSelected ? 2 : 1.4;

      ctx.beginPath();
      ctx.roundRect(rx, ry, hqNode.width, hqNode.height, 4);
      ctx.fill();
      ctx.stroke();

      // Top Terracotta Stripe
      ctx.fillStyle = colors.accent;
      ctx.beginPath();
      ctx.roundRect(rx, ry, hqNode.width, 3, [4, 4, 0, 0]);
      ctx.fill();

      // Corner Reticles
      drawReticleCorners(
        ctx,
        rx,
        ry,
        hqNode.width,
        hqNode.height,
        colors.accent,
        isSelected || isHovered ? 8 : 5,
        3
      );

      // Concentric Reticle in Center
      ctx.strokeStyle = colors.line;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, 22, 0, Math.PI * 2);
      ctx.stroke();

      // Status indicator dot
      ctx.fillStyle = colors.accent;
      ctx.beginPath();
      ctx.arc(rx + 16, ry + 18, 4.5, 0, Math.PI * 2);
      ctx.fill();

      // Gateway Title
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 11px monospace';
      ctx.textBaseline = 'middle';
      ctx.fillText('CENTRAL GATEWAY [CORE]', rx + 26, ry + 18, hqNode.width - 32);

      // Subtitle with Load
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 10px monospace';
      const hLoad =
        host && host.memTotalKb > 0 ? `HOST LOAD ${host.load1.toFixed(2)}` : 'HOST LOAD NO DATA';
      ctx.fillText(hLoad, rx + 16, ry + 38);
    }

    ctx.restore(); // Exit Viewfinder Transform

    // =========================================================================
    // 8. Viewfinder Optical Reticle & Telemetry Overlay (Screen Space)
    // =========================================================================

    // Optical Viewfinder Corner Brackets
    ctx.strokeStyle = colors.line;
    ctx.lineWidth = 1.2;
    const vInset = 14;
    const vLen = 12;

    // Top-left
    ctx.beginPath();
    ctx.moveTo(vInset, vInset + vLen);
    ctx.lineTo(vInset, vInset);
    ctx.lineTo(vInset + vLen, vInset);
    ctx.stroke();

    // Top-right
    ctx.beginPath();
    ctx.moveTo(width - vInset - vLen, vInset);
    ctx.lineTo(width - vInset, vInset);
    ctx.lineTo(width - vInset, vInset + vLen);
    ctx.stroke();

    // Bottom-right
    ctx.beginPath();
    ctx.moveTo(width - vInset, height - vInset - vLen);
    ctx.lineTo(width - vInset, height - vInset);
    ctx.lineTo(width - vInset - vLen, height - vInset);
    ctx.stroke();

    // Bottom-left
    ctx.beginPath();
    ctx.moveTo(vInset + vLen, height - vInset);
    ctx.lineTo(vInset, height - vInset);
    ctx.lineTo(vInset, height - vInset - vLen);
    ctx.stroke();

    // Telemetry Monospace Readouts
    ctx.fillStyle = colors.textMuted;
    ctx.font = '600 9.5px monospace';
    ctx.textBaseline = 'top';
    ctx.fillText('VIEWFINDER // TOPOLOGY RETICLE [CH-01]', 26, 18);

    ctx.textAlign = 'right';
    const zoomPct = Math.round(viewZoom * 100);
    ctx.fillText(`MAGNIFICATION: [ ${zoomPct}% ]`, width - 26, 18);
    ctx.textAlign = 'left';

    // Update HUD screen position if node is selected
    if (selectedNode) {
      const sx = cx + (selectedNode.x - cx + viewPanX) * viewZoom;
      const sy = cy + (selectedNode.y - cy + viewPanY) * viewZoom;
      if (width < 520) {
        hudCoords = {
          x: Math.max(12, Math.min(width - 292, (width - 280) / 2)),
          y: Math.max(14, Math.min(height - 230, sy > height / 2 ? sy - 210 : sy + 30))
        };
      } else {
        hudCoords = {
          x: Math.max(16, Math.min(width - 300, sx - 140)),
          y: Math.max(
            16,
            sy < height / 2
              ? sy + (selectedNode.height / 2) * viewZoom + 14
              : sy - (selectedNode.height / 2) * viewZoom - 200
          )
        };
      }
    }

    ctx.restore();
  }

  function screenToWorld(sx: number, sy: number) {
    if (!canvasEl) return { x: sx, y: sy };
    const rect = canvasEl.getBoundingClientRect();
    const cx = rect.width / 2;
    const cy = rect.height / 2;
    return {
      x: (sx - cx) / viewZoom + cx - viewPanX,
      y: (sy - cy) / viewZoom + cy - viewPanY
    };
  }

  function handlePointerDown(e: MouseEvent) {
    if (e.button !== 0) return;
    isDragging = true;
    hasDragged = false;
    dragStart = { x: e.clientX, y: e.clientY };
    panStart = { x: viewTargetPanX, y: viewTargetPanY };
  }

  function handlePointerMove(e: MouseEvent) {
    if (!canvasEl) return;
    const rect = canvasEl.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    if (isDragging) {
      const dx = (e.clientX - dragStart.x) / viewZoom;
      const dy = (e.clientY - dragStart.y) / viewZoom;
      if (Math.abs(dx) > 3 || Math.abs(dy) > 3) {
        hasDragged = true;
      }
      viewTargetPanX = panStart.x + dx;
      viewTargetPanY = panStart.y + dy;
      canvasEl.style.cursor = 'grabbing';
      return;
    }

    // World Hit-Testing
    const worldPt = screenToWorld(mx, my);
    const nodes = getNodes(rect.width, rect.height);
    const hit = nodes.find(
      (n) =>
        worldPt.x >= n.x - n.width / 2 &&
        worldPt.x <= n.x + n.width / 2 &&
        worldPt.y >= n.y - n.height / 2 &&
        worldPt.y <= n.y + n.height / 2
    );

    hoveredNodeId = hit ? hit.id : null;
    canvasEl.style.cursor = hit ? 'pointer' : 'grab';
  }

  function handlePointerUp() {
    isDragging = false;
    if (canvasEl) {
      canvasEl.style.cursor = hoveredNodeId ? 'pointer' : 'grab';
    }
  }

  function handleClick(e: MouseEvent) {
    if (hasDragged || !canvasEl) return;
    const rect = canvasEl.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    const worldPt = screenToWorld(mx, my);
    const nodes = getNodes(rect.width, rect.height);
    const hit = nodes.find(
      (n) =>
        worldPt.x >= n.x - n.width / 2 &&
        worldPt.x <= n.x + n.width / 2 &&
        worldPt.y >= n.y - n.height / 2 &&
        worldPt.y <= n.y + n.height / 2
    );

    if (hit) {
      selectedNode = hit;
      viewTargetZoom = 1.2;
      viewTargetPanX = rect.width / 2 - hit.x;
      viewTargetPanY = rect.height / 2 - hit.y;
    } else {
      selectedNode = null;
      hudCoords = null;
    }
  }

  function handleWheel(e: WheelEvent) {
    e.preventDefault();
    const factor = e.deltaY > 0 ? 0.9 : 1.1;
    viewTargetZoom = Math.max(0.42, Math.min(2.4, viewTargetZoom * factor));
  }

  function resetViewfinder() {
    selectedNode = null;
    hudCoords = null;
    viewTargetZoom = DEFAULT_ZOOM;
    viewTargetPanX = 0;
    viewTargetPanY = 0;
  }

  function zoomIn() {
    viewTargetZoom = Math.min(2.4, viewTargetZoom * 1.25);
  }

  function zoomOut() {
    viewTargetZoom = Math.max(0.42, viewTargetZoom * 0.8);
  }

  function handleDblClick() {
    resetViewfinder();
  }

  function handleKeyDown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      resetViewfinder();
    }
  }

  onMount(() => {
    running = true;
    lastFrameTime = 0;
    raf = requestAnimationFrame(render);

    containerEl?.addEventListener('wheel', handleWheel, { passive: false });
    window.addEventListener('pointerup', handlePointerUp);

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
      containerEl?.removeEventListener('wheel', handleWheel);
      window.removeEventListener('pointerup', handlePointerUp);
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
  aria-label={t('scene.map')}
  onpointerdown={handlePointerDown}
  onpointermove={handlePointerMove}
  onclick={handleClick}
  ondblclick={handleDblClick}
  onkeydown={handleKeyDown}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

  <!-- Precision Viewfinder Floating Toolbar -->
  <div class="viewfinder-toolbar" role="toolbar" aria-label={t('scene.zoomControls')}>
    <button
      type="button"
      class="toolbar-btn"
      onclick={(e) => {
        e.stopPropagation();
        zoomIn();
      }}
      title={t('scene.zoomIn')}
      aria-label={t('scene.zoomIn')}
    >
      +
    </button>
    <button
      type="button"
      class="toolbar-btn"
      onclick={(e) => {
        e.stopPropagation();
        zoomOut();
      }}
      title={t('scene.zoomOut')}
      aria-label={t('scene.zoomOut')}
    >
      −
    </button>
    <button
      type="button"
      class="toolbar-btn reset-btn"
      onclick={(e) => {
        e.stopPropagation();
        resetViewfinder();
      }}
      title={t('scene.resetView')}
      aria-label={t('scene.resetView')}
    >
      RESET
    </button>
  </div>

  <!-- Interactive Telemetry HUD Card -->
  {#if selectedNode && hudCoords}
    <div
      class="inspect-hud"
      style="left: {hudCoords.x}px; top: {hudCoords.y}px;"
      role="region"
      aria-label={t('scene.nodeTelemetry')}
    >
      <div class="hud-header">
        <span
          class="hud-badge {selectedNode.hasData ? (selectedNode.up ? 'ok' : 'err') : 'nodata'}"
        >
          {telemetryLine(selectedNode)}
        </span>
        <strong class="hud-title">{selectedNode.name}</strong>
        <button
          type="button"
          class="hud-close"
          onclick={(e) => {
            e.stopPropagation();
            resetViewfinder();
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
          <span class="hud-val bold"
            >{selectedNode.millis !== null ? `${selectedNode.millis} ms` : 'n/a'}</span
          >
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Endpoint URL</span>
          <span class="hud-val url" title={selectedNode.url}>{selectedNode.url}</span>
        </div>

        {#if selectedNode.isDb}
          <div class="hud-divider"></div>
          <div class="hud-stat-row">
            <span class="hud-label">Engine</span>
            <span class="hud-val">PostgreSQL 18</span>
          </div>
          <div class="hud-stat-row">
            <span class="hud-label">Port</span>
            <span class="hud-val">5432 (Internal TCP)</span>
          </div>
          <div class="hud-stat-row">
            <span class="hud-label">Automated Backup</span>
            <span
              class="hud-val {selectedNode.backupUp === null
                ? ''
                : selectedNode.backupUp
                  ? 'ok'
                  : 'err'}"
            >
              {selectedNode.backupUp === null
                ? 'n/a'
                : selectedNode.backupUp
                  ? 'ACTIVE'
                  : 'DEGRADED / CHECK'}
            </span>
          </div>
        {/if}

        {#if selectedNode.isHq && host && host.memTotalKb > 0}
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

      <div class="hud-footer">
        <span class="hud-esc-hint">[ESC] TO RESET VIEW</span>
      </div>
    </div>
  {/if}
</div>

<style>
  .scene-container {
    position: relative;
    width: 100%;
    height: 100%;
    min-height: 400px;
    flex: 1 1 auto;
    background: var(--canvas, #141311);
    border: 1px solid var(--line, #2e2b26);
    border-radius: var(--radius-sm);
    overflow: hidden;
    user-select: none;
    outline: none;
    cursor: grab;
    touch-action: none;
  }

  .scene-container:active {
    cursor: grabbing;
  }

  canvas {
    width: 100%;
    height: 100%;
    display: block;
  }

  /* Viewfinder Floating Toolbar */
  .viewfinder-toolbar {
    position: absolute;
    bottom: 14px;
    right: 14px;
    display: flex;
    gap: 3px;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 3px;
    z-index: 10;
    box-shadow: 0 2px 8px rgba(0, 0, 0, 0.12);
  }

  .toolbar-btn {
    min-width: 28px;
    height: 26px;
    padding: 0 6px;
    font-size: 0.76rem;
    font-family: var(--font-mono);
    font-weight: 700;
    color: var(--text-muted);
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: calc(var(--radius-sm) - 1px);
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    transition: all var(--motion);
  }

  .toolbar-btn:hover {
    color: var(--text);
    border-color: var(--accent);
    background: var(--surface);
  }

  .toolbar-btn.reset-btn {
    font-size: 0.68rem;
    letter-spacing: 0.04em;
    padding: 0 8px;
  }

  /* Interactive Inspection HUD */
  .inspect-hud {
    position: absolute;
    width: 284px;
    background: var(--surface);
    border: 1px solid var(--accent);
    border-radius: var(--radius-sm);
    padding: 10px 12px;
    color: var(--text);
    box-shadow: 0 4px 20px rgba(0, 0, 0, 0.35);
    pointer-events: auto;
    z-index: 20;
    font-family: inherit;
    animation: hudFadeIn 0.14s ease-out;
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
    border-bottom: 1px solid var(--line);
    padding-bottom: 6px;
  }

  .hud-badge {
    font-size: 9px;
    font-weight: 700;
    padding: 2px 5px;
    border-radius: 2px;
    font-family: var(--font-mono);
  }

  .hud-badge.ok {
    background: var(--ok-soft, rgba(31, 122, 77, 0.16));
    color: var(--ok);
    border: 1px solid var(--ok);
  }

  .hud-badge.err {
    background: var(--danger-soft, rgba(165, 39, 31, 0.16));
    color: var(--danger);
    border: 1px solid var(--danger);
  }

  .hud-badge.nodata {
    background: var(--surface-2, #242119);
    color: var(--text-muted);
    border: 1px solid var(--line);
  }

  .hud-title {
    font-size: 11px;
    font-weight: 700;
    font-family: var(--font-mono);
    color: var(--text);
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    letter-spacing: 0.02em;
  }

  .hud-close {
    background: none;
    border: none;
    color: var(--text-muted);
    font-size: 16px;
    line-height: 1;
    cursor: pointer;
    padding: 0 4px;
    border-radius: 2px;
  }

  .hud-close:hover {
    color: var(--text);
    background: var(--surface-2);
  }

  .hud-body {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }

  .hud-stat-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 10.5px;
    gap: 8px;
  }

  .hud-label {
    color: var(--text-muted);
    font-size: 9.5px;
    font-family: var(--font-mono);
    text-transform: uppercase;
    font-weight: 600;
  }

  .hud-val {
    font-weight: 700;
    font-family: var(--font-mono);
    color: var(--text);
    text-align: right;
  }

  .hud-val.bold {
    color: var(--accent);
    font-weight: 700;
  }

  .hud-val.ok {
    color: var(--ok);
  }

  .hud-val.err {
    color: var(--danger);
  }

  .hud-val.url {
    font-size: 9px;
    max-width: 165px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    color: var(--accent);
  }

  .hud-divider {
    height: 1px;
    background: var(--line);
    margin: 3px 0;
  }

  .hud-footer {
    margin-top: 6px;
    padding-top: 5px;
    border-top: 1px dashed var(--line);
    text-align: right;
  }

  .hud-esc-hint {
    font-size: 8.5px;
    font-family: var(--font-mono);
    color: var(--text-muted);
    letter-spacing: 0.06em;
  }

  @media (max-width: 640px) {
    .scene-container {
      min-height: 340px;
    }
    .viewfinder-toolbar {
      bottom: 8px;
      right: 8px;
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .inspect-hud {
      animation: none;
    }
  }
</style>
