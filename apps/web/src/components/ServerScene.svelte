<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "Industrial Modular Telemetry Map".
   *
   * Mengikuti prinsip DESIGN.md (Dieter Rams / Teenage Engineering):
   * - Host Core berupa rack mainframe dengan meter LED fisik untuk CPU, RAM, Disk.
   * - Node berupa modular server blade vertikal dengan optical status lens.
   * - Bus koneksi orthogonal (PCB traces 90°) pada calibration grid floor.
   * - Pulsa transmisi data terarah (event-driven telemetry packet stream).
   * - Interaktivitas: raycaster hover dengan elevasi pneumatik & precision DOM HUD.
   * - Tipografi DOM tajam (Archivo & Mono), tanpa cosmic dust atau camera wobble liar.
   */
  import { onMount, onDestroy } from 'svelte';
  import * as THREE from 'three';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import { t } from '$lib/i18n.svelte';

  let { services = [], host = null }: { services: ServiceHealth[]; host: HostMetrics | null } =
    $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let containerEl: HTMLDivElement | undefined = $state();
  let reduced = $state(false);
  let sceneError = $state('');

  // State HUD Interaktif
  type HoverTarget =
    | { type: 'core'; load: string; mem: string; disk: string }
    | { type: 'node'; name: string; up: boolean; millis: number; url: string; status: number }
    | null;

  let hovered = $state<HoverTarget>(null);
  let hudPos = $state<{ x: number; y: number } | null>(null);

  let renderer: THREE.WebGLRenderer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let pmrem: THREE.PMREMGenerator | null = null;
  let envRT: THREE.WebGLRenderTarget | null = null;
  let raf = 0;
  let running = false;

  // Objek Inti Host
  let coreGroup: THREE.Group | null = null;
  let coreMesh: THREE.Mesh | null = null;
  let coreBeacon: THREE.Mesh | null = null;
  let cpuSegments: THREE.Mesh[] = [];
  let memSegments: THREE.Mesh[] = [];
  let diskSegments: THREE.Mesh[] = [];

  // Data Blade & Trace
  type BladeNode = {
    name: string;
    url: string;
    up: boolean;
    millis: number;
    status: number;
    group: THREE.Group;
    body: THREE.Mesh;
    lens: THREE.Mesh;
    edges: THREE.LineSegments;
    targetY: number;
    currentY: number;
    basePos: THREE.Vector3;
    traceWaypoints: THREE.Vector3[];
    packetMeshes: THREE.Mesh[];
    packetProgress: number[];
  };

  let blades: BladeNode[] = [];
  let traceLines: THREE.Line[] = [];
  let interactiveObjects: THREE.Object3D[] = [];

  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2(-999, -999);
  let targetCamOffset = { x: 0, y: 0 };
  let currentCamOffset = { x: 0, y: 0 };

  // Palet Warna Standar DESIGN.md
  let COLOR_OK = new THREE.Color('#1f7a4d');
  let COLOR_ACCENT = new THREE.Color('#b23a1a');
  let COLOR_DANGER = new THREE.Color('#a5271f');
  const COLOR_INACTIVE = new THREE.Color('#2e2b26');

  function cssColor(name: string, fallback: string): THREE.Color {
    if (typeof document === 'undefined') return new THREE.Color(fallback);
    const v = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
    return new THREE.Color(v || fallback);
  }

  function refreshColors() {
    COLOR_OK = cssColor('--ok', '#1f7a4d');
    COLOR_ACCENT = cssColor('--accent', '#b23a1a');
    COLOR_DANGER = cssColor('--danger', '#a5271f');
  }

  function themeInfo() {
    const dark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    return {
      dark,
      bg: cssColor('--canvas', dark ? '#141311' : '#f4f1ea'),
      gridMajor: dark ? 0x2b2721 : 0xd2cbbe,
      gridMinor: dark ? 0x1d1b17 : 0xe4ded3,
      chassis: dark ? 0x181614 : 0x262320,
      traceBase: dark ? 0x24211a : 0xd8d1c2
    };
  }

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg, gridMajor, gridMinor } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), 14, 32);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    // Kamera presisi dengan sudut isometric terkalibrasi
    camera = new THREE.PerspectiveCamera(32, w / h, 0.1, 100);
    camera.position.set(0, 5.8, 11.5);
    camera.lookAt(0, 0.6, 0);

    renderer = new THREE.WebGLRenderer({
      canvas: canvasEl,
      antialias: true,
      powerPreference: 'high-performance'
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(w, h, false);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;

    // IBL sintetis untuk kilau metalik industrial
    const envScene = new THREE.Scene();
    {
      const top = new THREE.Color(dark ? 0x3e3931 : 0xffffff);
      const bottom = new THREE.Color(dark ? 0x14120f : 0xdcd5c7);
      const g = new THREE.SphereGeometry(10, 16, 8);
      const colors: number[] = [];
      const posAttr = g.attributes.position;
      for (let i = 0; i < posAttr.count; i++) {
        const y = posAttr.getY(i) / 10;
        const c = bottom.clone().lerp(top, (y + 1) / 2);
        colors.push(c.r, c.g, c.b);
      }
      g.setAttribute('color', new THREE.Float32BufferAttribute(colors, 3));
      const sphere = new THREE.Mesh(
        g,
        new THREE.MeshBasicMaterial({ vertexColors: true, side: THREE.BackSide })
      );
      envScene.add(sphere);
    }
    pmrem = new THREE.PMREMGenerator(renderer);
    envRT = pmrem.fromScene(envScene, 0.04);
    scene.environment = envRT.texture;
    envScene.traverse((o: THREE.Object3D) => {
      const m = o as THREE.Mesh;
      m.geometry?.dispose();
      (m.material as THREE.Material)?.dispose();
    });

    // Pencahayaan terarah bergaya instrumen studio
    const keyLight = new THREE.DirectionalLight(0xffffff, 2.0);
    keyLight.position.set(6, 11, 7);
    keyLight.castShadow = true;
    keyLight.shadow.mapSize.set(1024, 1024);
    keyLight.shadow.camera.near = 1;
    keyLight.shadow.camera.far = 30;
    keyLight.shadow.camera.left = -9;
    keyLight.shadow.camera.right = 9;
    keyLight.shadow.camera.top = 9;
    keyLight.shadow.camera.bottom = -9;
    keyLight.shadow.bias = -0.0004;
    scene.add(keyLight);

    const fillLight = new THREE.DirectionalLight(0xd4d8e0, 0.6);
    fillLight.position.set(-8, 6, -3);
    scene.add(fillLight);

    const rimLight = new THREE.PointLight(COLOR_ACCENT.getHex(), 2.2, 18);
    rimLight.position.set(0, 3.5, -3.5);
    scene.add(rimLight);

    scene.add(new THREE.AmbientLight(0xffffff, 0.25));

    // Lantai instrumen: Grid primer & sekunder presisi
    const majorGrid = new THREE.GridHelper(24, 24, gridMajor, gridMajor);
    majorGrid.position.y = 0.001;
    scene.add(majorGrid);

    const minorGrid = new THREE.GridHelper(24, 96, gridMinor, gridMinor);
    minorGrid.position.y = 0.0005;
    scene.add(minorGrid);

    // Catcher bayangan lembut di atas kanvas
    const floor = new THREE.Mesh(
      new THREE.PlaneGeometry(50, 50),
      new THREE.ShadowMaterial({ opacity: dark ? 0.45 : 0.16 })
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.y = 0;
    floor.receiveShadow = true;
    scene.add(floor);

    buildHostCore();
  }

  /**
   * Mainframe Core (Gateway Host) dengan indikator meter LED tersegmentasi.
   */
  function buildHostCore() {
    if (!scene) return;
    const { chassis, dark } = themeInfo();

    coreGroup = new THREE.Group();
    coreGroup.position.set(0, 0, 0);

    // 1. Chassis Frame Utama
    const chassisGeo = new THREE.BoxGeometry(1.6, 0.72, 1.1);
    const chassisMat = new THREE.MeshStandardMaterial({
      color: chassis,
      metalness: 0.88,
      roughness: 0.24
    });
    coreMesh = new THREE.Mesh(chassisGeo, chassisMat);
    coreMesh.position.y = 0.36;
    coreMesh.castShadow = true;
    coreMesh.receiveShadow = true;
    coreMesh.userData = { isCore: true };
    coreGroup.add(coreMesh);
    interactiveObjects.push(coreMesh);

    // Garis bevel teknis
    const edges = new THREE.LineSegments(
      new THREE.EdgesGeometry(chassisGeo),
      new THREE.LineBasicMaterial({
        color: COLOR_ACCENT,
        transparent: true,
        opacity: dark ? 0.75 : 0.6
      })
    );
    edges.position.copy(coreMesh.position);
    coreGroup.add(edges);

    // 2. Optical Beacon di atas mainframe (Heartbeat instrumen)
    const beaconGeo = new THREE.BoxGeometry(0.24, 0.06, 0.24);
    const beaconMat = new THREE.MeshStandardMaterial({
      color: COLOR_ACCENT,
      emissive: COLOR_ACCENT,
      emissiveIntensity: 0.9,
      metalness: 0.2,
      roughness: 0.1
    });
    coreBeacon = new THREE.Mesh(beaconGeo, beaconMat);
    coreBeacon.position.set(0, 0.75, 0);
    coreGroup.add(coreBeacon);

    // 3. Panel meter LED fisik di muka chassis (CPU / RAM / Disk)
    cpuSegments = [];
    memSegments = [];
    diskSegments = [];

    const meterTypes = [
      { name: 'cpu', x: -0.42, segments: cpuSegments },
      { name: 'mem', x: 0.0, segments: memSegments },
      { name: 'disk', x: 0.42, segments: diskSegments }
    ];

    const segCount = 5;
    meterTypes.forEach((m) => {
      // Background bezel slot
      const slotBezel = new THREE.Mesh(
        new THREE.BoxGeometry(0.18, 0.38, 0.02),
        new THREE.MeshBasicMaterial({ color: 0x0f0e0c })
      );
      slotBezel.position.set(m.x, 0.36, 0.552);
      coreGroup?.add(slotBezel);

      for (let s = 0; s < segCount; s++) {
        const segGeo = new THREE.BoxGeometry(0.12, 0.045, 0.015);
        const segMat = new THREE.MeshStandardMaterial({
          color: COLOR_INACTIVE,
          metalness: 0.5,
          roughness: 0.4,
          emissive: COLOR_INACTIVE,
          emissiveIntensity: 0.1
        });
        const segMesh = new THREE.Mesh(segGeo, segMat);
        segMesh.position.set(m.x, 0.22 + s * 0.065, 0.56);
        coreGroup?.add(segMesh);
        m.segments.push(segMesh);
      }
    });

    // 4. Label teks mikro instrumen "GATEWAY // HOST"
    const coreLabel = makeLabel('GATEWAY // HOST', '#b23a1a');
    coreLabel.position.set(0, 0.96, 0);
    coreGroup.add(coreLabel);

    scene.add(coreGroup);
  }

  /**
   * Pembuat sprite teks resolusi tinggi (2x crisp) untuk viewport 3D.
   */
  function makeLabel(text: string, color = '#e8e4da'): THREE.Sprite {
    const dpr = 2;
    const fs = 32 * dpr;
    const pad = 12 * dpr;
    const cv = document.createElement('canvas');
    const ctx = cv.getContext('2d')!;
    ctx.font = `600 ${fs}px "Archivo", "Segoe UI", system-ui, sans-serif`;
    const w = Math.ceil(ctx.measureText(text).width) + pad * 2;
    const h = fs + pad * 2;
    cv.width = w;
    cv.height = h;

    const c2 = cv.getContext('2d')!;
    c2.font = `600 ${fs}px "Archivo", "Segoe UI", system-ui, sans-serif`;
    c2.textBaseline = 'middle';

    // Background pill mikro semi-transparan untuk keterbacaan sempurna
    c2.fillStyle = 'rgba(18, 16, 14, 0.75)';
    c2.beginPath();
    c2.roundRect(0, 0, w, h, 6 * dpr);
    c2.fill();

    // Border aksen tipis
    c2.strokeStyle = 'rgba(255, 255, 255, 0.12)';
    c2.lineWidth = 1 * dpr;
    c2.stroke();

    c2.fillStyle = color;
    c2.fillText(text, pad, h / 2);

    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.minFilter = THREE.LinearFilter;
    const sprite = new THREE.Sprite(
      new THREE.SpriteMaterial({ map: tex, transparent: true, depthWrite: false })
    );
    sprite.scale.set((w / dpr) * 0.0038, (h / dpr) * 0.0038, 1);
    return sprite;
  }

  /**
   * Menghitung posisi blade modular secara terorganisir & seimbang.
   */
  function calculateBladePosition(
    i: number,
    total: number
  ): {
    pos: THREE.Vector3;
    rotY: number;
  } {
    const count = Math.max(1, total);
    // Distribusi arc simetris di depan kamera
    const startAngle = Math.PI * 0.18;
    const endAngle = Math.PI * 0.82;
    const t = count === 1 ? 0.5 : i / (count - 1);
    const angle = startAngle + t * (endAngle - startAngle);

    const radiusX = 4.6;
    const radiusZ = 2.8;
    const x = Math.cos(angle) * radiusX;
    const z = Math.sin(angle) * radiusZ + 0.3;

    // Menghadap sedikit ke arah tengah host core
    const rotY = Math.atan2(-x, -z) * 0.45;
    return { pos: new THREE.Vector3(x, 0, z), rotY };
  }

  function clearGraph() {
    if (!scene) return;

    for (const b of blades) {
      scene.remove(b.group);
      b.group.traverse((o: THREE.Object3D) => {
        if ((o as THREE.Sprite).isSprite) {
          const sm = (o as THREE.Sprite).material;
          sm.map?.dispose();
          sm.dispose();
          return;
        }
        const m = o as THREE.Mesh;
        m.geometry?.dispose();
        const mat = m.material as THREE.Material | THREE.Material[] | undefined;
        if (Array.isArray(mat)) mat.forEach((x) => x.dispose());
        else mat?.dispose();
      });
      for (const p of b.packetMeshes) {
        scene.remove(p);
        p.geometry.dispose();
        (p.material as THREE.Material).dispose();
      }
    }

    for (const l of traceLines) {
      scene.remove(l);
      l.geometry.dispose();
      (l.material as THREE.Material).dispose();
    }

    blades = [];
    traceLines = [];
    interactiveObjects = coreMesh ? [coreMesh] : [];
  }

  /**
   * Membangun modular blade nodes & orthogonal PCB circuit traces.
   */
  function buildGraph(list: ServiceHealth[]) {
    if (!scene) return;
    clearGraph();
    const { chassis, traceBase, dark } = themeInfo();
    const total = list.length;

    list.forEach((s, i) => {
      const { pos, rotY } = calculateBladePosition(i, total);
      const color = s.up ? COLOR_OK : COLOR_DANGER;

      const group = new THREE.Group();
      group.position.copy(pos);
      group.rotation.y = rotY;

      // 1. Blade Server Chassis
      const bWidth = 0.52;
      const bHeight = 0.82;
      const bDepth = 0.34;
      const bodyGeo = new THREE.BoxGeometry(bWidth, bHeight, bDepth);
      const bodyMat = new THREE.MeshStandardMaterial({
        color: chassis,
        metalness: 0.85,
        roughness: 0.28,
        emissive: color,
        emissiveIntensity: s.up ? 0.08 : 0.22
      });
      const body = new THREE.Mesh(bodyGeo, bodyMat);
      body.position.y = bHeight / 2;
      body.castShadow = true;
      body.receiveShadow = true;
      body.userData = { bladeIndex: i };
      group.add(body);
      interactiveObjects.push(body);

      // Bevel Edges
      const edges = new THREE.LineSegments(
        new THREE.EdgesGeometry(bodyGeo),
        new THREE.LineBasicMaterial({
          color,
          transparent: true,
          opacity: s.up ? (dark ? 0.8 : 0.55) : 0.85
        })
      );
      edges.position.copy(body.position);
      group.add(edges);

      // 2. Optical Status Indicator Lens (Top)
      const lensGeo = new THREE.BoxGeometry(bWidth * 0.65, 0.07, bDepth * 0.6);
      const lensMat = new THREE.MeshStandardMaterial({
        color,
        emissive: color,
        emissiveIntensity: s.up ? 0.85 : 0.4,
        metalness: 0.3,
        roughness: 0.15
      });
      const lens = new THREE.Mesh(lensGeo, lensMat);
      lens.position.set(0, bHeight + 0.035, 0);
      group.add(lens);

      // 3. Intake Vents (3 horizontal slots)
      for (let v = 0; v < 3; v++) {
        const vent = new THREE.Mesh(
          new THREE.BoxGeometry(bWidth * 0.72, 0.03, 0.01),
          new THREE.MeshBasicMaterial({ color: 0x11100e })
        );
        vent.position.set(0, 0.22 + v * 0.16, bDepth / 2 + 0.006);
        group.add(vent);
      }

      // 4. Contact Base Pad di lantai
      const padGeo = new THREE.BoxGeometry(bWidth + 0.08, 0.015, bDepth + 0.08);
      const padMat = new THREE.MeshBasicMaterial({ color: traceBase });
      const pad = new THREE.Mesh(padGeo, padMat);
      pad.position.y = 0.008;
      group.add(pad);

      // 5. Teks Label Blade
      const label = makeLabel(s.name, s.up ? (dark ? '#e8e4da' : '#22201d') : '#f2b7ae');
      label.position.set(0, bHeight + 0.3, 0);
      group.add(label);

      scene!.add(group);

      // 6. Orthogonal PCB Circuit Trace (90° Manhattan Route)
      const wp0 = new THREE.Vector3(0, 0.008, 0);
      const wp1 = new THREE.Vector3(pos.x * 0.4, 0.008, 0);
      const wp2 = new THREE.Vector3(pos.x, 0.008, pos.z * 0.5);
      const wp3 = new THREE.Vector3(pos.x, 0.008, pos.z);
      const waypoints = [wp0, wp1, wp2, wp3];

      // Garis track tembaga (PCB trace)
      const traceGeo = new THREE.BufferGeometry().setFromPoints(waypoints);
      const traceMat = new THREE.LineBasicMaterial({
        color: s.up ? color : COLOR_DANGER,
        transparent: true,
        opacity: s.up ? (dark ? 0.4 : 0.3) : 0.2
      });
      const traceLine = new THREE.Line(traceGeo, traceMat);
      scene!.add(traceLine);
      traceLines.push(traceLine);

      // 7. Telemetry Transmission Packets (Digital Data Streaks)
      const packetMeshes: THREE.Mesh[] = [];
      const packetProgress: number[] = [];
      const packetCount = s.up ? 2 : 0;

      for (let k = 0; k < packetCount; k++) {
        const pGeo = new THREE.BoxGeometry(0.09, 0.018, 0.04);
        const pMat = new THREE.MeshBasicMaterial({
          color,
          transparent: true,
          opacity: 0.95
        });
        const pMesh = new THREE.Mesh(pGeo, pMat);
        pMesh.position.copy(wp0);
        scene!.add(pMesh);
        packetMeshes.push(pMesh);
        packetProgress.push(k / packetCount);
      }

      blades.push({
        name: s.name,
        url: s.url,
        up: s.up,
        millis: s.millis,
        status: s.status,
        group,
        body,
        lens,
        edges,
        targetY: 0,
        currentY: 0,
        basePos: pos.clone(),
        traceWaypoints: waypoints,
        packetMeshes,
        packetProgress
      });
    });
  }

  function syncGraph(list: ServiceHealth[]) {
    const same =
      list.length === blades.length && list.every((s, i) => blades[i] && blades[i].name === s.name);
    if (!same) {
      buildGraph(list);
      return;
    }

    list.forEach((s, i) => {
      const b = blades[i];
      b.up = s.up;
      b.millis = s.millis;
      b.status = s.status;
      const color = s.up ? COLOR_OK : COLOR_DANGER;

      const bodyMat = b.body.material as THREE.MeshStandardMaterial;
      bodyMat.emissive.copy(color);
      bodyMat.emissiveIntensity = s.up ? 0.08 : 0.22;

      const lensMat = b.lens.material as THREE.MeshStandardMaterial;
      lensMat.color.copy(color);
      lensMat.emissive.copy(color);
      lensMat.emissiveIntensity = s.up ? 0.85 : 0.4;

      const edgeMat = b.edges.material as THREE.LineBasicMaterial;
      edgeMat.color.copy(color);

      // Trace line color
      const trace = traceLines[i];
      if (trace) {
        (trace.material as THREE.LineBasicMaterial).color.copy(color);
      }

      // Update packet visibility
      b.packetMeshes.forEach((p) => {
        p.visible = s.up;
        (p.material as THREE.MeshBasicMaterial).color.copy(color);
      });
    });
  }

  /**
   * Update indikator LED fisik Core berdasarkan metrik Host sesungguhnya.
   */
  function updateHostIndicators(h: HostMetrics | null) {
    if (!h) return;

    // CPU Meter: Skala 0 s/d 2.0+
    const cpuRatio = Math.min(1.0, h.load1 / 2.0);
    const cpuActiveCount = Math.round(cpuRatio * cpuSegments.length);
    cpuSegments.forEach((seg, idx) => {
      const active = idx < cpuActiveCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = cpuRatio > 0.85 ? COLOR_DANGER : COLOR_ACCENT;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.8;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });

    // RAM Meter: 0 s/d 100%
    const memRatio = h.memTotalKb ? (h.memTotalKb - h.memAvailableKb) / h.memTotalKb : 0;
    const memActiveCount = Math.round(memRatio * memSegments.length);
    memSegments.forEach((seg, idx) => {
      const active = idx < memActiveCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = memRatio > 0.88 ? COLOR_DANGER : COLOR_OK;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.75;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });

    // Disk Meter: 0 s/d 100%
    const diskRatio = h.diskTotalBytes
      ? (h.diskTotalBytes - h.diskFreeBytes) / h.diskTotalBytes
      : 0;
    const diskActiveCount = Math.round(diskRatio * diskSegments.length);
    diskSegments.forEach((seg, idx) => {
      const active = idx < diskActiveCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = diskRatio > 0.85 ? COLOR_DANGER : COLOR_OK;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.75;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });
  }

  /**
   * Evaluasi posisi sepanjang polyline orthogonal (trace waypoints).
   */
  function evaluatePolyline(wps: THREE.Vector3[], t: number): THREE.Vector3 {
    if (wps.length < 2) return wps[0].clone();
    const segments = wps.length - 1;
    const scaled = t * segments;
    const index = Math.min(Math.floor(scaled), segments - 1);
    const subT = scaled - index;
    return new THREE.Vector3().lerpVectors(wps[index], wps[index + 1], subT);
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;

    // 1. Kamera Stabil dengan Micro-Parallax Halus (Anti-Mual)
    currentCamOffset.x += (targetCamOffset.x - currentCamOffset.x) * 0.05;
    currentCamOffset.y += (targetCamOffset.y - currentCamOffset.y) * 0.05;

    camera.position.set(currentCamOffset.x, 5.8 + currentCamOffset.y, 11.5);
    camera.lookAt(0, 0.6, 0);

    // 2. Heartbeat Host Beacon (Denyut Terakota Elegan)
    if (coreBeacon) {
      const beat = 0.5 + Math.sin(now * 2.8) * 0.45;
      (coreBeacon.material as THREE.MeshStandardMaterial).emissiveIntensity = beat;
    }

    // 3. Animasi Blades & Aliran Pulsa Data Telemetri
    blades.forEach((b) => {
      // Elevasi pneumatik halus saat node di-hover
      b.currentY += (b.targetY - b.currentY) * 0.15;
      b.group.position.y = b.basePos.y + b.currentY;

      if (!b.up) return;

      // Lens glow micro-pulse
      const pulse = 0.75 + Math.sin(now * 3 + b.basePos.x) * 0.25;
      (b.lens.material as THREE.MeshStandardMaterial).emissiveIntensity = pulse;

      // Perjalanan packet di atas jalur orthogonal
      const speed = 0.38 / Math.max(0.4, (b.millis || 150) / 250);
      b.packetMeshes.forEach((mesh, pIdx) => {
        b.packetProgress[pIdx] = (b.packetProgress[pIdx] + 0.008 * speed) % 1.0;
        const pt = evaluatePolyline(b.traceWaypoints, b.packetProgress[pIdx]);
        mesh.position.copy(pt);
        // Fade in di awal, fade out saat menyentuh blade base
        const p = b.packetProgress[pIdx];
        const alpha = Math.sin(p * Math.PI);
        (mesh.material as THREE.MeshBasicMaterial).opacity = Math.max(0.1, alpha * 0.95);
      });
    });

    // 4. Update HUD Screen Coordinates jika ada elemen aktif
    if (hovered && canvasEl) {
      const targetPos = new THREE.Vector3();
      if (hovered.type === 'core') {
        targetPos.set(0, 0.8, 0);
      } else {
        const found = blades.find((x) => x.name === (hovered as { name: string }).name);
        if (found) targetPos.copy(found.group.position).add(new THREE.Vector3(0, 1.0, 0));
      }
      const projected = targetPos.project(camera);
      const rect = canvasEl.getBoundingClientRect();
      const sx = ((projected.x + 1) / 2) * rect.width;
      const sy = ((-projected.y + 1) / 2) * rect.height;
      hudPos = { x: sx, y: sy };
    }

    renderer.render(scene, camera);
  }

  function handlePointerMove(e: MouseEvent) {
    if (!canvasEl || !camera) return;
    const rect = canvasEl.getBoundingClientRect();
    const nx = ((e.clientX - rect.left) / rect.width) * 2 - 1;
    const ny = -(((e.clientY - rect.top) / rect.height) * 2 - 1);

    pointer.x = nx;
    pointer.y = ny;

    // Damped camera parallax
    if (!reduced) {
      targetCamOffset.x = nx * 0.45;
      targetCamOffset.y = ny * 0.25;
    }

    // Raycast untuk mendeteksi hover pada Core atau Blades
    raycaster.setFromCamera(pointer, camera);
    const intersects = raycaster.intersectObjects(interactiveObjects, false);

    if (intersects.length > 0) {
      const hit = intersects[0].object;
      if (hit.userData.isCore) {
        blades.forEach((b) => (b.targetY = 0));
        const memText = host?.memTotalKb
          ? `${Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%`
          : 'N/A';
        const diskText = host?.diskTotalBytes
          ? `${Math.round(((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100)}%`
          : 'N/A';

        hovered = {
          type: 'core',
          load: host?.load1.toFixed(2) ?? '0.00',
          mem: memText,
          disk: diskText
        };
        return;
      }

      if (hit.userData.bladeIndex !== undefined) {
        const idx = hit.userData.bladeIndex as number;
        blades.forEach((b, i) => {
          b.targetY = i === idx ? 0.08 : 0;
        });
        const b = blades[idx];
        hovered = {
          type: 'node',
          name: b.name,
          up: b.up,
          millis: b.millis,
          url: b.url,
          status: b.status
        };
        return;
      }
    }

    // Unhover jika pointer tidak mengenai apapun
    blades.forEach((b) => (b.targetY = 0));
    hovered = null;
    hudPos = null;
  }

  function handlePointerLeave() {
    targetCamOffset.x = 0;
    targetCamOffset.y = 0;
    blades.forEach((b) => (b.targetY = 0));
    hovered = null;
    hudPos = null;
  }

  function resize() {
    if (!canvasEl || !renderer || !camera) return;
    const parent = canvasEl.parentElement as HTMLElement | null;
    const w = parent?.clientWidth || canvasEl.clientWidth;
    const h = parent?.clientHeight || canvasEl.clientHeight;
    if (w === 0 || h === 0) return;
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
  }

  onMount(() => {
    reduced =
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    try {
      buildScene();
      syncGraph(services);
      updateHostIndicators(host);
      resize();
    } catch (e) {
      sceneError = e instanceof Error ? e.message : String(e);
      return;
    }

    if (!reduced) {
      running = true;
      animate();
    } else if (renderer && scene && camera) {
      renderer.render(scene, camera);
    }

    const onWindowResize = () => resize();
    window.addEventListener('resize', onWindowResize);
    const ro = new ResizeObserver(() => resize());
    if (canvasEl?.parentElement) ro.observe(canvasEl.parentElement);

    const onVis = () => {
      if (reduced) return;
      if (document.visibilityState === 'visible' && !running) {
        running = true;
        animate();
      } else if (document.visibilityState !== 'visible') {
        running = false;
        cancelAnimationFrame(raf);
      }
    };
    document.addEventListener('visibilitychange', onVis);

    const themeObs = new MutationObserver(() => {
      if (scene) {
        refreshColors();
        const { bg } = themeInfo();
        scene.background = bg;
        (scene.fog as THREE.Fog).color.copy(bg);
        buildScene();
        buildGraph(services);
        updateHostIndicators(host);
      }
    });
    themeObs.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme']
    });

    return () => {
      window.removeEventListener('resize', onWindowResize);
      document.removeEventListener('visibilitychange', onVis);
      ro.disconnect();
      themeObs.disconnect();
    };
  });

  $effect(() => {
    const list = services;
    if (scene) syncGraph(list);
  });

  $effect(() => {
    const h = host;
    if (scene) updateHostIndicators(h);
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    clearGraph();
    if (scene) {
      scene.traverse((o: THREE.Object3D) => {
        if ((o as THREE.Sprite).isSprite) {
          const sm = (o as THREE.Sprite).material;
          sm.map?.dispose();
          sm.dispose();
          return;
        }
        const m = o as THREE.Mesh;
        m.geometry?.dispose();
        const mat = m.material as THREE.Material | THREE.Material[] | undefined;
        if (Array.isArray(mat)) mat.forEach((x) => x.dispose());
        else mat?.dispose();
      });
    }
    envRT?.dispose();
    pmrem?.dispose();
    renderer?.dispose();
  });
</script>

<div
  class="scene-container"
  bind:this={containerEl}
  role="region"
  aria-label={t('server.title')}
  onpointermove={handlePointerMove}
  onpointerleave={handlePointerLeave}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

  <!-- Technical Telemetry HUD Overlay (Crisp DOM Projection) -->
  {#if hovered && hudPos}
    <div
      class="telemetry-hud"
      style="left: {hudPos.x}px; top: {hudPos.y}px;"
      role="tooltip"
      aria-live="polite"
    >
      <div class="hud-frame">
        <div class="hud-reticle"></div>
        {#if hovered.type === 'core'}
          <div class="hud-header">
            <span class="hud-badge accent">SYS // HOST</span>
            <span class="hud-name">CENTRAL GATEWAY</span>
          </div>
          <div class="hud-grid">
            <div class="hud-col">
              <span class="hud-label">CPU LOAD</span>
              <span class="hud-val">{hovered.load}</span>
            </div>
            <div class="hud-col">
              <span class="hud-label">MEM RAM</span>
              <span class="hud-val">{hovered.mem}</span>
            </div>
            <div class="hud-col">
              <span class="hud-label">DISK POOL</span>
              <span class="hud-val">{hovered.disk}</span>
            </div>
          </div>
        {:else}
          <div class="hud-header">
            <span class="hud-badge" class:ok={hovered.up} class:danger={!hovered.up}>
              {hovered.up ? 'ONLINE // 200' : 'ALERT // DOWN'}
            </span>
            <span class="hud-name">{hovered.name}</span>
          </div>
          <div class="hud-metrics">
            <div class="hud-col">
              <span class="hud-label">LATENCY RTT</span>
              <span class="hud-val" class:ok={hovered.up} class:danger={!hovered.up}>
                {hovered.millis ? `${hovered.millis} ms` : '—'}
              </span>
            </div>
            <div class="hud-col url-col">
              <span class="hud-label">TARGET ENDPOINT</span>
              <span class="hud-url" title={hovered.url}>{hovered.url}</span>
            </div>
          </div>
        {/if}
      </div>
    </div>
  {/if}

  <!-- Sudut Reticle Kamera Kalibrasi -->
  <div class="frame-tick top-left" aria-hidden="true"></div>
  <div class="frame-tick top-right" aria-hidden="true"></div>
  <div class="frame-tick bottom-left" aria-hidden="true"></div>
  <div class="frame-tick bottom-right" aria-hidden="true"></div>

  {#if sceneError}
    <p class="scene-error">{t('scene.error')}: {sceneError}</p>
  {/if}
</div>

<style>
  .scene-container {
    position: relative;
    width: 100%;
    aspect-ratio: 21 / 9;
    max-height: 38vh;
    background: var(--canvas);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
    cursor: crosshair;
    user-select: none;
  }

  canvas {
    position: absolute;
    inset: 0;
    display: block;
    width: 100%;
    height: 100%;
  }

  /* Reticle pembatas teknis di pojok scene */
  .frame-tick {
    position: absolute;
    width: 10px;
    height: 10px;
    pointer-events: none;
    border: 1px solid var(--line);
    opacity: 0.65;
  }
  .frame-tick.top-left {
    top: 6px;
    left: 6px;
    border-right: none;
    border-bottom: none;
  }
  .frame-tick.top-right {
    top: 6px;
    right: 6px;
    border-left: none;
    border-bottom: none;
  }
  .frame-tick.bottom-left {
    bottom: 6px;
    left: 6px;
    border-right: none;
    border-top: none;
  }
  .frame-tick.bottom-right {
    bottom: 6px;
    right: 6px;
    border-left: none;
    border-top: none;
  }

  /* Telemetry DOM HUD Overlay */
  .telemetry-hud {
    position: absolute;
    transform: translate(-50%, -115%);
    pointer-events: none;
    z-index: 20;
    animation: hud-appear 0.15s cubic-bezier(0.16, 1, 0.3, 1) forwards;
  }

  @keyframes hud-appear {
    from {
      opacity: 0;
      transform: translate(-50%, -105%) scale(0.96);
    }
    to {
      opacity: 1;
      transform: translate(-50%, -115%) scale(1);
    }
  }

  .hud-frame {
    background: rgba(18, 16, 14, 0.92);
    backdrop-filter: blur(8px);
    border: 1px solid var(--line-strong, #3a362f);
    border-radius: var(--radius-sm, 4px);
    padding: 0.55rem 0.75rem;
    color: #edeae2;
    min-width: 190px;
    box-shadow: 0 4px 16px rgba(0, 0, 0, 0.35);
  }

  .hud-header {
    display: flex;
    align-items: center;
    gap: 0.45rem;
    margin-bottom: 0.4rem;
    border-bottom: 1px solid rgba(255, 255, 255, 0.1);
    padding-bottom: 0.35rem;
  }

  .hud-badge {
    font-size: 0.62rem;
    font-weight: 700;
    letter-spacing: 0.04em;
    padding: 0.1rem 0.3rem;
    border-radius: 2px;
    background: #332f28;
    color: #ded9cd;
  }
  .hud-badge.accent {
    background: var(--accent, #b23a1a);
    color: #fff;
  }
  .hud-badge.ok {
    background: var(--ok, #1f7a4d);
    color: #fff;
  }
  .hud-badge.danger {
    background: var(--danger, #a5271f);
    color: #fff;
  }

  .hud-name {
    font-weight: 700;
    font-size: 0.78rem;
    letter-spacing: -0.01em;
    white-space: nowrap;
  }

  .hud-grid {
    display: flex;
    justify-content: space-between;
    gap: 0.6rem;
  }

  .hud-metrics {
    display: flex;
    flex-direction: column;
    gap: 0.25rem;
  }

  .hud-col {
    display: flex;
    flex-direction: column;
  }
  .hud-col.url-col {
    max-width: 220px;
  }

  .hud-label {
    font-size: 0.58rem;
    letter-spacing: 0.05em;
    color: #8c8578;
    text-transform: uppercase;
    font-weight: 600;
  }

  .hud-val {
    font-family: var(--font-mono, monospace);
    font-size: 0.78rem;
    font-weight: 600;
    color: #f5f2eb;
  }
  .hud-val.ok {
    color: #4ade80;
  }
  .hud-val.danger {
    color: #f87171;
  }

  .hud-url {
    font-family: var(--font-mono, monospace);
    font-size: 0.65rem;
    color: #aaa497;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .scene-error {
    position: absolute;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--danger);
    font-size: 0.85rem;
    padding: var(--space-4);
    text-align: center;
  }
</style>
