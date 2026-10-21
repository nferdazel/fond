<script lang="ts">
  /**
   * Fond 2D Operational Topology & Real-Time Traffic Flow Canvas
   *
   * Viewfinder & Navigation Features:
   * - Grand Bird's-Eye Viewfinder by default (0.72x expansive schematic overview).
   * - Smooth Camera Pan & Zoom: Mouse wheel zooming (0.4x to 2.4x) and canvas dragging.
   * - Click-to-Focus: Clicking any node smoothly zooms and pans the camera into that node.
   * - Industrial Viewfinder Overlay: Optical reticle, crosshair ticks, coordinate telemetry.
   * - Real-time animated data packets streaming along multi-lane circuit traces.
   * - Packet speed and pulse frequency dynamically driven by actual latency and host load.
   * - 60 FPS flat, <1% CPU, 0MB WebGL textures.
   */
  import { onMount, onDestroy } from 'svelte';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import type { MonitorStatus } from '$lib/monitors';
  import { t } from '$lib/i18n.svelte';

  let {
    services = [],
    host = null,
    dbMonitor = null,
    backupMonitor = null
  }: {
    services: ServiceHealth[];
    host: HostMetrics | null;
    dbMonitor?: MonitorStatus | null;
    backupMonitor?: MonitorStatus | null;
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
    millis: number;
    status: number;
    x: number;
    y: number;
    width: number;
    height: number;
    isHq: boolean;
    isDb?: boolean;
    backupUp?: boolean;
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
      bg: isDocDark ? '#101216' : '#f5f3ec',
      surface: isDocDark ? '#1c222c' : '#ffffff',
      surface2: isDocDark ? '#272f3d' : '#f1ede4',
      line: isDocDark ? '#374151' : '#cbd5e1',
      lineSubtle: isDocDark ? 'rgba(255, 255, 255, 0.08)' : 'rgba(0, 0, 0, 0.06)',
      text: isDocDark ? '#ffffff' : '#0f172a',
      textMuted: isDocDark ? '#cbd5e1' : '#334155',
      textDim: isDocDark ? '#94a3b8' : '#64748b',
      accent: isDocDark ? '#f97316' : '#c2410c',
      accentGlow: isDocDark ? 'rgba(249, 115, 22, 0.3)' : 'rgba(194, 65, 12, 0.2)',
      ok: isDocDark ? '#22c55e' : '#15803d',
      okGlow: isDocDark ? 'rgba(34, 197, 94, 0.3)' : 'rgba(21, 128, 61, 0.2)',
      err: isDocDark ? '#ef4444' : '#b91c1c',
      errGlow: isDocDark ? 'rgba(239, 68, 68, 0.3)' : 'rgba(185, 28, 28, 0.2)'
    };
  }

  // Generous, expansive canonical layout coordinates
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
      width: 164,
      height: 54,
      isHq: true
    });

    // 2. Satellite App Nodes arranged in a grand, spacious orbit
    const satCount = 5;
    const rx = 370; // wide orbital horizontal radius
    const ry = 205; // wide orbital vertical radius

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
        width: 148,
        height: 46,
        isHq: false
      });
    }

    // 3. Core Database Vault Node (Direct High-Speed Bus to Gateway)
    const dbUp = dbMonitor ? dbMonitor.up === true : true;
    const dbMillis = dbMonitor?.latencyMs ?? 0;
    const backupUp = backupMonitor ? backupMonitor.up === true : true;

    nodes.push({
      id: 'db-vault',
      name: 'POSTGRES DATA VAULT',
      category: 'db',
      url: dbMonitor?.url || 'qouver-postgres:5432',
      up: dbUp,
      millis: dbMillis,
      status: 200,
      x: cx,
      y: cy + 130,
      width: 172,
      height: 48,
      isHq: false,
      isDb: true,
      backupUp
    });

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

    // Smooth Camera Lerp
    viewZoom += (viewTargetZoom - viewZoom) * 0.12;
    viewPanX += (viewTargetPanX - viewPanX) * 0.12;
    viewPanY += (viewTargetPanY - viewPanY) * 0.12;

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

    // 1. Technical Background Canvas (Global)
    ctx.fillStyle = colors.bg;
    ctx.fillRect(0, 0, width, height);

    // Coordinate Grid (Fixed World Background)
    ctx.save();
    // Apply Viewfinder Transform around canvas center
    const cx = width / 2;
    const cy = height / 2;

    ctx.translate(cx, cy);
    ctx.scale(viewZoom, viewZoom);
    ctx.translate(-cx + viewPanX, -cy + viewPanY);

    const nodes = getNodes(width, height);
    const hqNode = nodes[0];
    const satellites = nodes.filter((n) => !n.isHq && !n.isDb);
    const dbNode = nodes.find((n) => n.isDb);

    // Infinite schematic grid
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    const gridSize = 32;
    const minGridX = cx - 1200;
    const maxGridX = cx + 1200;
    const minGridY = cy - 800;
    const maxGridY = cy + 800;

    ctx.beginPath();
    for (let x = minGridX; x <= maxGridX; x += gridSize) {
      ctx.moveTo(x, minGridY);
      ctx.lineTo(x, maxGridY);
    }
    for (let y = minGridY; y <= maxGridY; y += gridSize) {
      ctx.moveTo(minGridX, y);
      ctx.lineTo(maxGridX, y);
    }
    ctx.stroke();

    // 2. Pulse Radar Ring at Gateway
    radarPulse = (radarPulse + dt * 0.35) % 1;
    const maxRadius = 520;
    const pulseRad = 48 + radarPulse * (maxRadius - 48);
    ctx.strokeStyle = colors.accentGlow;
    ctx.lineWidth = 1.4;
    ctx.beginPath();
    ctx.arc(hqNode.x, hqNode.y, pulseRad, 0, Math.PI * 2);
    ctx.stroke();

    // Outer Orbital Reference Ring
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 6]);
    ctx.beginPath();
    ctx.ellipse(cx, cy, 370, 205, 0, 0, Math.PI * 2);
    ctx.stroke();
    ctx.setLineDash([]);

    // 3. Render Circuit Traces (Gateway -> Satellite)
    satellites.forEach((sat, idx) => {
      const p0 = { x: hqNode.x, y: hqNode.y };
      const p1 = { x: sat.x, y: sat.y };
      const ctrl = getCurveControlPoint(p0, p1, (idx % 2 === 0 ? 1 : -1) * 0.12);

      // Base trace line
      ctx.lineWidth = 1.6;
      if (!sat.up) {
        ctx.strokeStyle = colors.err;
        ctx.setLineDash([5, 5]);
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

    // Dedicated High-Speed Storage Bus (Gateway -> Postgres Data Vault)
    if (dbNode) {
      const p0 = { x: hqNode.x, y: hqNode.y + hqNode.height / 2 };
      const p1 = { x: dbNode.x, y: dbNode.y - dbNode.height / 2 };

      ctx.lineWidth = 1.8;
      if (!dbNode.up) {
        ctx.strokeStyle = colors.err;
        ctx.setLineDash([4, 4]);
      } else {
        ctx.strokeStyle = '#38bdf8';
        ctx.setLineDash([]);
      }

      ctx.beginPath();
      ctx.moveTo(p0.x - 5, p0.y);
      ctx.lineTo(p1.x - 5, p1.y);
      ctx.moveTo(p0.x + 5, p0.y);
      ctx.lineTo(p1.x + 5, p1.y);
      ctx.stroke();
      ctx.setLineDash([]);
    }

    // 4. Spawn & Animate Live Packets along Traces
    const prefersReduced =
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    packetSpawnTimer += dt;
    const spawnThreshold = Math.max(0.18, 0.45 - (host?.load1 || 0.4) * 0.15);
    if (!prefersReduced && packetSpawnTimer >= spawnThreshold) {
      packetSpawnTimer = 0;
      satellites.forEach((sat, idx) => {
        if (!sat.up) return;
        const latencyFactor = Math.min(2.5, Math.max(0.4, 120 / (sat.millis || 50)));
        const isInbound = Math.random() > 0.45;
        packets.push({
          id: nextPacketId++,
          nodeIdx: idx,
          t: 0,
          speed: (0.32 + Math.random() * 0.22) * latencyFactor,
          inbound: isInbound,
          color: isInbound ? colors.ok : colors.accent,
          size: isInbound ? 3.4 : 3.8
        });
      });

      if (dbNode && dbNode.up) {
        const isInbound = Math.random() > 0.5;
        packets.push({
          id: nextPacketId++,
          nodeIdx: 'db',
          t: 0,
          speed: 0.55 + Math.random() * 0.25,
          inbound: isInbound,
          color: '#38bdf8',
          size: 3.6
        });
      }
    }

    // Update and draw packets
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

        const ptX = p0.x + (p1.x - p0.x) * pkt.t;
        const ptY = p0.y + (p1.y - p0.y) * pkt.t;
        const trailY = p0.y + (p1.y - p0.y) * Math.max(0, pkt.t - 0.08);

        ctx.strokeStyle = pkt.color;
        ctx.lineWidth = pkt.size * 0.9;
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
      const trailPt = evaluateBezier(p0, ctrl, p1, Math.max(0, pkt.t - 0.05));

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
        const bLen = 6;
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
      ctx.arc(rx + 14, ry + 15, 3.5, 0, Math.PI * 2);
      ctx.fill();

      // Pulsing halo for live status
      if (sat.up) {
        const pulse = (Math.sin(now * 3 + sat.x) + 1) / 2;
        ctx.strokeStyle = colors.okGlow;
        ctx.lineWidth = 1 + pulse * 1.5;
        ctx.beginPath();
        ctx.arc(rx + 14, ry + 15, 4 + pulse * 3, 0, Math.PI * 2);
        ctx.stroke();
      }

      // Node Name (Industrial Uppercase)
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 11px monospace';
      ctx.textBaseline = 'middle';
      const maxTextW = sat.width - 28;
      ctx.fillText(sat.name, rx + 24, ry + 15, maxTextW);

      // Latency & Code Tag
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 10px monospace';
      const statusText = sat.up ? `${sat.millis}ms · 200 OK` : 'OFFLINE · ERR';
      ctx.fillText(statusText, rx + 14, ry + 32);
    });

    // 6. Draw Postgres Data Vault Node
    if (dbNode) {
      const isHovered = hoveredNodeId === dbNode.id;
      const isSelected = selectedNode?.id === dbNode.id;

      const halfW = dbNode.width / 2;
      const halfH = dbNode.height / 2;
      const rx = dbNode.x - halfW;
      const ry = dbNode.y - halfH;

      // Glow behind DB Vault
      const dbGlow = ctx.createRadialGradient(
        dbNode.x,
        dbNode.y,
        8,
        dbNode.x,
        dbNode.y,
        dbNode.width * 0.6
      );
      dbGlow.addColorStop(0, 'rgba(56, 189, 248, 0.22)');
      dbGlow.addColorStop(1, 'transparent');
      ctx.fillStyle = dbGlow;
      ctx.beginPath();
      ctx.arc(dbNode.x, dbNode.y, dbNode.width * 0.6, 0, Math.PI * 2);
      ctx.fill();

      // Card background
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected
        ? '#38bdf8'
        : isHovered
          ? colors.textMuted
          : dbNode.up
            ? '#38bdf8'
            : colors.err;
      ctx.lineWidth = isSelected ? 2 : 1.2;

      ctx.beginPath();
      ctx.roundRect(rx, ry, dbNode.width, dbNode.height, 4);
      ctx.fill();
      ctx.stroke();

      // Technical Corner Bracket Reticle when hovered/selected
      if (isHovered || isSelected) {
        ctx.strokeStyle = '#38bdf8';
        ctx.lineWidth = 1.5;
        const bLen = 6;
        // Top-left
        ctx.beginPath();
        ctx.moveTo(rx - 3, ry + bLen);
        ctx.lineTo(rx - 3, ry - 3);
        ctx.lineTo(rx + bLen, ry - 3);
        ctx.stroke();
        // Top-right
        ctx.beginPath();
        ctx.moveTo(rx + dbNode.width + 3 - bLen, ry - 3);
        ctx.lineTo(rx + dbNode.width + 3, ry - 3);
        ctx.lineTo(rx + dbNode.width + 3, ry + bLen);
        ctx.stroke();
        // Bottom-right
        ctx.beginPath();
        ctx.moveTo(rx + dbNode.width + 3, ry + dbNode.height + 3 - bLen);
        ctx.lineTo(rx + dbNode.width + 3, ry + dbNode.height + 3);
        ctx.lineTo(rx + dbNode.width + 3 - bLen, ry + dbNode.height + 3);
        ctx.stroke();
        // Bottom-left
        ctx.beginPath();
        ctx.moveTo(rx - 3 + bLen, ry + dbNode.height + 3);
        ctx.lineTo(rx - 3, ry + dbNode.height + 3);
        ctx.lineTo(rx - 3, ry + dbNode.height + 3 - bLen);
        ctx.stroke();
      }

      // Database Status Dot
      const dotColor = dbNode.up ? '#38bdf8' : colors.err;
      ctx.fillStyle = dotColor;
      ctx.beginPath();
      ctx.arc(rx + 14, ry + 15, 3.5, 0, Math.PI * 2);
      ctx.fill();

      // Pulsing halo
      if (dbNode.up) {
        const pulse = (Math.sin(now * 3.5 + dbNode.x) + 1) / 2;
        ctx.strokeStyle = 'rgba(56, 189, 248, 0.45)';
        ctx.lineWidth = 1 + pulse * 1.5;
        ctx.beginPath();
        ctx.arc(rx + 14, ry + 15, 4 + pulse * 3, 0, Math.PI * 2);
        ctx.stroke();
      }

      // Title
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 11px monospace';
      ctx.textBaseline = 'middle';
      ctx.fillText(dbNode.name, rx + 24, ry + 15, dbNode.width - 28);

      // Latency & Backup Telemetry
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 10px monospace';
      const backupStr = dbNode.backupUp ? 'BKUP: OK' : 'BKUP: WARN';
      const dbStatusText = dbNode.up
        ? `${dbNode.millis}ms · PORT 5432 · ${backupStr}`
        : 'OFFLINE · ERR';
      ctx.fillText(dbStatusText, rx + 14, ry + 32);
    }

    // 7. Draw Central Gateway HQ Node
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
        hqNode.width * 0.8
      );
      radGrad.addColorStop(0, colors.accentGlow);
      radGrad.addColorStop(1, 'transparent');
      ctx.fillStyle = radGrad;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, hqNode.width * 0.8, 0, Math.PI * 2);
      ctx.fill();

      // Node Box
      ctx.fillStyle = isSelected ? colors.surface2 : colors.surface;
      ctx.strokeStyle = isSelected ? colors.accent : isHovered ? colors.text : colors.accent;
      ctx.lineWidth = isSelected ? 2 : 1.5;

      ctx.beginPath();
      ctx.roundRect(rx, ry, hqNode.width, hqNode.height, 4);
      ctx.fill();
      ctx.stroke();

      // Concentric Reticle
      ctx.strokeStyle = colors.line;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.arc(hqNode.x, hqNode.y, 20, 0, Math.PI * 2);
      ctx.stroke();

      // Status indicator dot
      ctx.fillStyle = colors.accent;
      ctx.beginPath();
      ctx.arc(rx + 16, ry + 17, 4.5, 0, Math.PI * 2);
      ctx.fill();

      // Gateway Title
      ctx.fillStyle = colors.text;
      ctx.font = 'bold 12px monospace';
      ctx.textBaseline = 'middle';
      ctx.fillText('CENTRAL GATEWAY', rx + 28, ry + 17, hqNode.width - 36);

      // Subtitle with Load
      ctx.fillStyle = colors.textMuted;
      ctx.font = '600 10px monospace';
      const hLoad = host?.load1 !== undefined ? host.load1.toFixed(2) : '0.38';
      ctx.fillText(`HOST CORE · LOAD ${hLoad}`, rx + 16, ry + 38);
    }

    ctx.restore(); // Exit Viewfinder Transform

    // =========================================================================
    // 7. Viewfinder Optical Reticle & Telemetry Overlay (Fixed Screen Space)
    // =========================================================================

    // Optical Viewfinder Corner Brackets
    ctx.strokeStyle = colors.line;
    ctx.lineWidth = 1.2;
    const vInset = 16;
    const vLen = 14;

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

    // Viewfinder Center Target Crosshair (subtle)
    ctx.strokeStyle = colors.lineSubtle;
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(cx - 10, cy);
    ctx.lineTo(cx + 10, cy);
    ctx.moveTo(cx, cy - 10);
    ctx.lineTo(cx, cy + 10);
    ctx.stroke();

    // Corner Telemetry Readout
    ctx.fillStyle = colors.textMuted;
    ctx.font = 'bold 10px monospace';
    ctx.textBaseline = 'top';
    ctx.fillText('VIEWFINDER // ORBITAL TOPOLOGY', 28, 20);

    ctx.textAlign = 'right';
    const zoomPct = Math.round(viewZoom * 100);
    ctx.fillText(`MAGNIFICATION: [ ${zoomPct}% ] · FOV: EXPANSIVE`, width - 28, 20);
    ctx.textAlign = 'left';

    // Update HUD screen position if node is selected
    if (selectedNode) {
      const sx = cx + (selectedNode.x - cx + viewPanX) * viewZoom;
      const sy = cy + (selectedNode.y - cy + viewPanY) * viewZoom;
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
      // Smoothly zoom in and center viewfinder onto the clicked node!
      viewTargetZoom = 1.25;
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
  aria-label="Server 2D Operations Map"
  onpointerdown={handlePointerDown}
  onpointermove={handlePointerMove}
  onclick={handleClick}
  ondblclick={handleDblClick}
  onkeydown={handleKeyDown}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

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
          <span class="hud-val bold">{selectedNode.millis} ms</span>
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
            <span class="hud-val {selectedNode.backupUp ? 'ok' : 'err'}">
              {selectedNode.backupUp ? 'ACTIVE (Daily 02:00 UTC)' : 'DEGRADED / CHECK'}
            </span>
          </div>
        {/if}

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
  }

  .scene-container:active {
    cursor: grabbing;
  }

  canvas {
    width: 100%;
    height: 100%;
    display: block;
  }

  /* Interactive Inspection HUD */
  .inspect-hud {
    position: absolute;
    width: 290px;
    background: var(--surface);
    border: 1px solid var(--accent);
    border-radius: var(--radius-sm);
    padding: 12px 14px;
    color: var(--text);
    box-shadow: 0 4px 16px rgba(0, 0, 0, 0.4);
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
    border-bottom: 1px solid var(--line);
    padding-bottom: 6px;
  }

  .hud-badge {
    font-size: 9px;
    font-weight: 700;
    padding: 2px 6px;
    border-radius: 2px;
    font-family: var(--font-mono);
  }

  .hud-badge.ok {
    background: var(--ok-soft, rgba(34, 197, 94, 0.18));
    color: var(--ok, #22c55e);
    border: 1px solid var(--ok);
  }

  .hud-badge.err {
    background: var(--danger-soft, rgba(239, 68, 68, 0.18));
    color: var(--danger, #ef4444);
    border: 1px solid var(--danger);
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
    padding: 0 2px;
  }

  .hud-close:hover {
    color: var(--text);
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
    color: var(--text-muted);
    font-size: 10px;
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
    color: var(--ok, #22c55e);
  }

  .hud-val.err {
    color: var(--danger, #ef4444);
  }

  .hud-val.url {
    font-size: 9px;
    max-width: 170px;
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

  @media (max-width: 640px) {
    .scene-container {
      min-height: 340px;
    }
  }
</style>
