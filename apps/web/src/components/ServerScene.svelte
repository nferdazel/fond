<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "Living Datacenter Campus & Logistics Diorama".
   *
   * Fitur Arsitektur & Mekanikal:
   * - Multi-level Elevation: Ground yard level + elevated high-security mezzanine platform dengan tangga industri & railing.
   * - Overhead Gantry Crane: Truss gantry raksasa melintang di lapangan dengan trolley & hoist otomatis bergerak.
   * - High-Density Server Racks: Casing rak aluminium anodized dengan pintu kaca smoked transparan,
   *   memperlihatkan interior 6U server blades bertumpuk dengan micro-LED telemetry berkedip,
   *   serta kipas pendingin HVAC berputar di atap pod.
   * - Pressurized Cryogenic Database Silo: Tangki silinder ganda dengan tangga spiral darurat, manifold pipa,
   *   pressure gauge, dan cincin uap pendingin.
   * - Electrical Power Substation: Transformator daya beradiator pendingin & insulator tegangan tinggi keramik.
   * - Articulated AGV Logistics Trucks: Kendaraan 4 roda karet yang berputar & berbelok (steering kinematics),
   *   lengkap dengan scissor-lift hidrolik pengangkat cargo muatan telemetry di bay pod.
   * - Pencahayaan Ganda (Daylight / Night Ops): Pengalihan instan suasana siang arsitektural atau malam industri gelap
   *   dengan sorotan lampu jalan, lampu depan truk, dan rack glow interior.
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

  // Mode Kamera & Toolbar
  type ViewPreset = 'diorama' | 'yard' | 'street' | 'crane';
  let activePreset = $state<ViewPreset>('diorama');
  let isNightOps = $state<boolean>(false);
  let selectedPodId = $state<string | null>(null);
  let trackedBotId = $state<string | null>(null);

  // State HUD & Interaktivitas
  type InspectTarget =
    | { type: 'hub'; name: string; load: string; mem: string; disk: string }
    | {
        type: 'pod';
        name: string;
        bay: string;
        category: string;
        up: boolean;
        millis: number;
        url: string;
        status: number;
        botState: string;
      }
    | null;

  let inspection = $state<InspectTarget>(null);
  let hudCoords = $state<{ x: number; y: number } | null>(null);

  let renderer: THREE.WebGLRenderer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let pmrem: THREE.PMREMGenerator | null = null;
  let envRT: THREE.WebGLRenderTarget | null = null;
  let raf = 0;
  let running = false;

  // Kamera Dinamis & Drag Orbit
  const CAM_PRESETS: Record<ViewPreset, { pos: THREE.Vector3; target: THREE.Vector3 }> = {
    diorama: { pos: new THREE.Vector3(13.5, 12.0, 15.0), target: new THREE.Vector3(0, 0.6, 0.5) },
    yard: { pos: new THREE.Vector3(0.1, 18.0, 9.0), target: new THREE.Vector3(0, 0.5, 1.0) },
    street: { pos: new THREE.Vector3(7.5, 3.8, 8.5), target: new THREE.Vector3(-0.5, 0.8, -0.5) },
    crane: { pos: new THREE.Vector3(-1.0, 11.5, 3.5), target: new THREE.Vector3(0, 0.3, 0) }
  };

  let camCurrentPos = new THREE.Vector3(13.5, 12.0, 15.0);
  let camTargetPos = new THREE.Vector3(13.5, 12.0, 15.0);
  let camCurrentLook = new THREE.Vector3(0, 0.6, 0.5);
  let camTargetLook = new THREE.Vector3(0, 0.6, 0.5);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitSpherical = new THREE.Spherical(22, Math.PI / 3.2, Math.PI / 4);

  // Pencahayaan Utama (Dinamis Daylight / Night Ops)
  let sunLight: THREE.DirectionalLight | null = null;
  let skyFillLight: THREE.DirectionalLight | null = null;
  let ambientLight: THREE.AmbientLight | null = null;
  let inspectionSpotlight: THREE.SpotLight | null = null;
  let streetlights: THREE.PointLight[] = [];

  // Elemen Dinamis Kampus Datacenter
  let hubGroup: THREE.Group | null = null;
  let radarAntenna: THREE.Group | null = null;
  let hvacFans: THREE.Mesh[] = [];
  let gantryTrolley: THREE.Group | null = null;
  let gantryHoistRope: THREE.Line | null = null;
  let gantryCargoBox: THREE.Mesh | null = null;
  let microLeds: { mesh: THREE.Mesh; rate: number; offset: number }[] = [];

  let cpuSegments: THREE.Mesh[] = [];
  let memSegments: THREE.Mesh[] = [];
  let diskSegments: THREE.Mesh[] = [];

  // Data Pod & Articulated AGV Trucks
  type PodBay = {
    name: string;
    url: string;
    up: boolean;
    millis: number;
    status: number;
    category: 'api' | 'web' | 'infra';
    bayCode: string;
    podGroup: THREE.Group;
    dockPosition: THREE.Vector3;
    beaconMesh: THREE.Mesh;
    beaconLight: THREE.PointLight | null;
    hazardMesh: THREE.Mesh | null;
    interiorGroup?: THREE.Group;
  };

  type WheelSet = {
    fl: THREE.Mesh;
    fr: THREE.Mesh;
    rl: THREE.Mesh;
    rr: THREE.Mesh;
  };

  type CarrierBot = {
    id: string;
    targetPodName: string;
    group: THREE.Group;
    cargoGroup: THREE.Group;
    cargoMesh: THREE.Mesh;
    scissorBed: THREE.Group;
    wheels: WheelSet;
    frontSteerGroup: THREE.Group;
    headlight: THREE.SpotLight;
    roofBeacon: THREE.Mesh;
    state: 'to_pod' | 'lifting' | 'unloading' | 'lowering' | 'to_hub' | 'idle';
    progress: number;
    speed: number;
    timer: number;
    liftHeight: number;
    startPos: THREE.Vector3;
    endPos: THREE.Vector3;
    lastPos: THREE.Vector3;
  };

  let podBays = $state<PodBay[]>([]);
  let carrierBots = $state<CarrierBot[]>([]);
  let interactiveObjects: THREE.Object3D[] = [];

  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2(-999, -999);

  // Palet Warna Standar
  let COLOR_OK = new THREE.Color('#1f7a4d');
  let COLOR_ACCENT = new THREE.Color('#b23a1a');
  let COLOR_DANGER = new THREE.Color('#a5271f');
  const COLOR_INACTIVE = new THREE.Color('#22201d');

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
    const isDocDark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    const dark = isNightOps || isDocDark;
    return {
      dark,
      bg: isNightOps
        ? new THREE.Color('#0c0b0a')
        : cssColor('--canvas', isDocDark ? '#141311' : '#f4f1ea'),
      slabBase: isNightOps ? 0x141210 : isDocDark ? 0x1a1815 : 0xded8cb,
      slabEdge: isNightOps ? 0x090807 : isDocDark ? 0x11100e : 0xc7c0b2,
      tierSlab: isNightOps ? 0x191714 : isDocDark ? 0x221f1b : 0xe8e2d5,
      roadAsphalt: isNightOps ? 0x131210 : isDocDark ? 0x1b1916 : 0xeee9dd,
      roadMarking: isNightOps ? 0x3d3830 : isDocDark ? 0x4a453d : 0xc4bcac,
      podWall: isNightOps ? 0x1e1c19 : isDocDark ? 0x26231e : 0xe4dfd4,
      podRoof: isNightOps ? 0x141210 : isDocDark ? 0x171513 : 0xd2cbbd,
      cableTray: isNightOps ? 0x4a3a18 : isDocDark ? 0x423418 : 0xb8924b,
      metalSteel: isNightOps ? 0x2b2722 : isDocDark ? 0x3d3831 : 0x7a7469,
      safetyYellow: 0xeab308,
      hazardBlack: 0x1c1917
    };
  }

  function setPreset(preset: ViewPreset) {
    activePreset = preset;
    trackedBotId = null;
    selectedPodId = null;
    inspection = null;
    hudCoords = null;
    if (inspectionSpotlight) inspectionSpotlight.intensity = 0;

    const target = CAM_PRESETS[preset];
    camTargetPos.copy(target.pos);
    camTargetLook.copy(target.target);

    const offset = target.pos.clone().sub(target.target);
    orbitSpherical.setFromVector3(offset);
  }

  function toggleLightingMode() {
    isNightOps = !isNightOps;
    applyLightingMode();
  }

  function applyLightingMode() {
    if (!scene || !renderer) return;
    const { dark, bg } = themeInfo();

    scene.background = bg;
    if (scene.fog instanceof THREE.Fog) {
      scene.fog.color.copy(bg);
      scene.fog.near = isNightOps ? 18 : 24;
      scene.fog.far = isNightOps ? 54 : 60;
    }

    if (sunLight && skyFillLight && ambientLight) {
      if (isNightOps) {
        sunLight.color.setHex(0x5577aa);
        sunLight.intensity = 0.65;
        skyFillLight.color.setHex(0x223355);
        skyFillLight.intensity = 0.25;
        ambientLight.color.setHex(0x161820);
        ambientLight.intensity = 0.3;
      } else {
        sunLight.color.setHex(0xfffaed);
        sunLight.intensity = 2.4;
        skyFillLight.color.setHex(0xdbe3ed);
        skyFillLight.intensity = 0.7;
        ambientLight.color.setHex(0xffffff);
        ambientLight.intensity = 0.45;
      }
    }

    streetlights.forEach((l) => {
      l.intensity = isNightOps ? 2.5 : 0.6;
    });

    carrierBots.forEach((bot) => {
      bot.headlight.intensity = isNightOps ? 3.0 : 1.2;
    });
  }

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 18 : 24, isNightOps ? 54 : 60);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    camera = new THREE.PerspectiveCamera(35, w / h, 0.1, 100);
    setPreset('diorama');
    camera.position.copy(camTargetPos);
    camera.lookAt(camTargetLook);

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

    // IBL sintetis
    const envScene = new THREE.Scene();
    {
      const top = new THREE.Color(dark ? 0x3d372f : 0xffffff);
      const bottom = new THREE.Color(dark ? 0x100f0d : 0xd8d1c2);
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

    // Sumber Cahaya Utama
    sunLight = new THREE.DirectionalLight(0xfffaed, 2.4);
    sunLight.position.set(14, 20, 14);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 2;
    sunLight.shadow.camera.far = 50;
    sunLight.shadow.camera.left = -16;
    sunLight.shadow.camera.right = 16;
    sunLight.shadow.camera.top = 16;
    sunLight.shadow.camera.bottom = -16;
    sunLight.shadow.bias = -0.0004;
    scene.add(sunLight);

    skyFillLight = new THREE.DirectionalLight(0xdbe3ed, 0.7);
    skyFillLight.position.set(-12, 10, -8);
    scene.add(skyFillLight);

    ambientLight = new THREE.AmbientLight(0xffffff, 0.45);
    scene.add(ambientLight);

    // Spotlight inspeksi interaktif yang menyorot pod/hub terpilih
    inspectionSpotlight = new THREE.SpotLight(0xffffff, 0, 26, Math.PI / 5.5, 0.35, 1.2);
    inspectionSpotlight.position.set(0, 10, 0);
    inspectionSpotlight.castShadow = true;
    scene.add(inspectionSpotlight);
    scene.add(inspectionSpotlight.target);

    // Bangun elemen kampus
    buildCampusPlatform();
    buildCentralCommandHQ();
    buildOverheadGantryCrane();
    buildIndustrialStreetlights();
    buildTransformerSubstation();

    applyLightingMode();
  }

  /**
   * Platform Kampus Bertingkat (Multi-Level Concrete Slabs, Retaining Walls & Roads).
   */
  function buildCampusPlatform() {
    if (!scene) return;
    const { slabBase, slabEdge, tierSlab, roadAsphalt, roadMarking, safetyYellow, dark } =
      themeInfo();

    // 1. Slab Dasar Utama (Level 0 - Ground Logistics Yard)
    const slabW = 24;
    const slabL = 18;
    const slabH = 0.6;

    const slabGeo = new THREE.BoxGeometry(slabW, slabH, slabL);
    const slabMat = new THREE.MeshStandardMaterial({
      color: slabBase,
      roughness: 0.88,
      metalness: 0.12
    });
    const slab = new THREE.Mesh(slabGeo, slabMat);
    slab.position.y = -slabH / 2;
    slab.receiveShadow = true;
    scene.add(slab);

    const slabEdges = new THREE.LineSegments(
      new THREE.EdgesGeometry(slabGeo),
      new THREE.LineBasicMaterial({ color: slabEdge, opacity: 0.5, transparent: true })
    );
    slabEdges.position.copy(slab.position);
    scene.add(slabEdges);

    // 2. Elevated Mezzanine Platform (Level 1: High Security Tier di South-West, Y = 0.75)
    // Tempat Silo Database Cryogenic & Vault ditempatkan
    const tierW = 10.5;
    const tierL = 4.8;
    const tierH = 0.75;
    const tierGeo = new THREE.BoxGeometry(tierW, tierH, tierL);
    const tierMat = new THREE.MeshStandardMaterial({
      color: tierSlab,
      roughness: 0.82,
      metalness: 0.15
    });
    const tierMesh = new THREE.Mesh(tierGeo, tierMat);
    tierMesh.position.set(-3.2, tierH / 2, 5.4);
    tierMesh.receiveShadow = true;
    tierMesh.castShadow = true;
    scene.add(tierMesh);

    // Dinding penahan beton dengan sambungan ekspansi (Retaining Wall line)
    const tierEdgeLine = new THREE.LineSegments(
      new THREE.EdgesGeometry(tierGeo),
      new THREE.LineBasicMaterial({ color: slabEdge, opacity: 0.7, transparent: true })
    );
    tierEdgeLine.position.copy(tierMesh.position);
    scene.add(tierEdgeLine);

    // Safety yellow handrails di tepi platform atas
    buildPlatformHandrails(tierW, tierL, tierH, tierMesh.position);

    // Tangga Industri Baja (Industrial Steel Stairs) dari Ground Yard ke Elevated Mezzanine
    buildSteelStairs(new THREE.Vector3(2.35, 0, 3.0), tierH, Math.PI);

    // 3. Jaringan Jalanan Aspal (Circulation Road Network)
    const roadMat = new THREE.MeshStandardMaterial({
      color: roadAsphalt,
      roughness: 0.92,
      metalness: 0.08
    });

    // Avenue Tengah (North - South Arterial)
    const mainAvenue = new THREE.Mesh(new THREE.PlaneGeometry(3.6, 12), roadMat);
    mainAvenue.rotation.x = -Math.PI / 2;
    mainAvenue.position.set(0, 0.003, 1.0);
    mainAvenue.receiveShadow = true;
    scene.add(mainAvenue);

    // Jalan Sayap Barat (West Wing Access ke API Pods)
    const westStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.5, 2.8), roadMat);
    westStreet.rotation.x = -Math.PI / 2;
    westStreet.position.set(-5.5, 0.003, 0.8);
    westStreet.receiveShadow = true;
    scene.add(westStreet);

    // Jalan Sayap Timur (East Wing Access ke Web Pods)
    const eastStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.5, 2.8), roadMat);
    eastStreet.rotation.x = -Math.PI / 2;
    eastStreet.position.set(5.5, 0.003, 0.8);
    eastStreet.receiveShadow = true;
    scene.add(eastStreet);

    // Loop Jalan Selatan Bawah (South Lower Yard)
    const southStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.0, 2.8), roadMat);
    southStreet.rotation.x = -Math.PI / 2;
    southStreet.position.set(4.5, 0.003, 5.5);
    southStreet.receiveShadow = true;
    scene.add(southStreet);

    // 4. Marka Jalan Magnetik & Garis Pandu AGV
    const lineMat = new THREE.LineDashedMaterial({
      color: roadMarking,
      dashSize: 0.45,
      gapSize: 0.35,
      linewidth: 1
    });

    const centerLineGeo = new THREE.BufferGeometry().setFromPoints([
      new THREE.Vector3(0, 0.008, -3.2),
      new THREE.Vector3(0, 0.008, 5.5)
    ]);
    const centerLine = new THREE.Line(centerLineGeo, lineMat);
    centerLine.computeLineDistances();
    scene.add(centerLine);

    // Marka penyeberangan zebra & batas lintasan
    buildRoadHatchingLines();
  }

  /**
   * Pagar pengaman kuning (Safety Handrails) di sekeliling mezanin atas.
   */
  function buildPlatformHandrails(w: number, l: number, h: number, centerPos: THREE.Vector3) {
    if (!scene) return;
    const railMat = new THREE.MeshStandardMaterial({
      color: 0xeab308,
      metalness: 0.6,
      roughness: 0.4
    });

    // Pagar sisi depan mezanin (Z = centerPos.z - l/2)
    const frontRailZ = centerPos.z - l / 2 + 0.05;
    const railLength = w - 1.2; // sisa celah untuk tangga
    const railGeo = new THREE.CylinderGeometry(0.02, 0.02, railLength, 6);

    // Top rail
    const topRail = new THREE.Mesh(railGeo, railMat);
    topRail.rotation.z = Math.PI / 2;
    topRail.position.set(centerPos.x - 0.6, h + 0.38, frontRailZ);
    scene.add(topRail);

    // Mid rail
    const midRail = new THREE.Mesh(railGeo, railMat);
    midRail.rotation.z = Math.PI / 2;
    midRail.position.set(centerPos.x - 0.6, h + 0.2, frontRailZ);
    scene.add(midRail);

    // Tiang tiang vertikal (posts)
    const postCount = 6;
    for (let i = 0; i < postCount; i++) {
      const px = centerPos.x - railLength / 2 - 0.6 + (i * railLength) / (postCount - 1);
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.025, 0.42, 6), railMat);
      post.position.set(px, h + 0.21, frontRailZ);
      scene.add(post);
    }
  }

  /**
   * Tangga baja industri (Steel Stairs) bertingkat dengan bordes.
   */
  function buildSteelStairs(basePos: THREE.Vector3, height: number, rotY: number) {
    if (!scene) return;
    const stairGroup = new THREE.Group();
    stairGroup.position.copy(basePos);
    stairGroup.rotation.y = rotY;

    const steps = 7;
    const stepDepth = 0.25;
    const stepHeight = height / steps;
    const stepWidth = 1.0;

    const stepMat = new THREE.MeshStandardMaterial({
      color: 0x3d3831,
      metalness: 0.8,
      roughness: 0.3
    });

    for (let i = 0; i < steps; i++) {
      const stepMesh = new THREE.Mesh(
        new THREE.BoxGeometry(stepWidth, stepHeight, stepDepth),
        stepMat
      );
      stepMesh.position.set(0, (i + 0.5) * stepHeight, (i + 0.5) * stepDepth);
      stepMesh.castShadow = true;
      stepMesh.receiveShadow = true;
      stairGroup.add(stepMesh);
    }

    // Railing samping tangga
    const stringerMat = new THREE.MeshStandardMaterial({ color: 0xeab308, metalness: 0.5 });
    [-stepWidth / 2, stepWidth / 2].forEach((sx) => {
      const railMesh = new THREE.Mesh(
        new THREE.CylinderGeometry(0.02, 0.02, steps * stepDepth * 1.35, 6),
        stringerMat
      );
      railMesh.rotation.x = Math.atan2(height, steps * stepDepth);
      railMesh.position.set(sx, height / 2 + 0.35, (steps * stepDepth) / 2);
      stairGroup.add(railMesh);
    });

    scene.add(stairGroup);
  }

  function buildRoadHatchingLines() {
    if (!scene) return;
    // Garis chevron batas perempatan
    const lineMat = new THREE.MeshBasicMaterial({ color: 0x4a4338 });
    for (let i = -3; i <= 3; i++) {
      const hStrip = new THREE.Mesh(new THREE.PlaneGeometry(0.12, 1.8), lineMat);
      hStrip.rotation.x = -Math.PI / 2;
      hStrip.rotation.z = Math.PI / 4;
      hStrip.position.set(i * 0.45, 0.007, 3.2);
      scene.add(hStrip);
    }
  }

  /**
   * Overhead Gantry Crane melintang di lapangan tengah dengan trolley bergerak.
   */
  function buildOverheadGantryCrane() {
    if (!scene) return;
    const { safetyYellow, metalSteel } = themeInfo();

    const gantryGroup = new THREE.Group();
    gantryGroup.position.set(0, 0, 2.5);

    const spanW = 16.5;
    const heightY = 4.5;

    const steelMat = new THREE.MeshStandardMaterial({
      color: metalSteel,
      metalness: 0.85,
      roughness: 0.25
    });
    const craneYellowMat = new THREE.MeshStandardMaterial({
      color: safetyYellow,
      metalness: 0.5,
      roughness: 0.3
    });

    // Tiang Penyangga Kiri & Kanan (A-Frame Vertical Gantry Legs)
    [-spanW / 2, spanW / 2].forEach((lx) => {
      const leg1 = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.1, heightY, 8), steelMat);
      leg1.position.set(lx, heightY / 2, -0.6);
      leg1.rotation.z = lx > 0 ? 0.05 : -0.05;
      leg1.castShadow = true;
      gantryGroup.add(leg1);

      const leg2 = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.1, heightY, 8), steelMat);
      leg2.position.set(lx, heightY / 2, 0.6);
      leg2.rotation.z = lx > 0 ? 0.05 : -0.05;
      leg2.castShadow = true;
      gantryGroup.add(leg2);

      // Kaki dasar dengan roda rel
      const bogie = new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.3, 1.8), craneYellowMat);
      bogie.position.set(lx, 0.15, 0);
      gantryGroup.add(bogie);
    });

    // Balok Rangka Utama Crane (Main Double Truss Girder)
    [-0.3, 0.3].forEach((gz) => {
      const girder = new THREE.Mesh(new THREE.BoxGeometry(spanW + 1.2, 0.28, 0.18), craneYellowMat);
      girder.position.set(0, heightY, gz);
      girder.castShadow = true;
      gantryGroup.add(girder);
    });

    // Cross-brace truss lines antar girder
    const trussPts: THREE.Vector3[] = [];
    const divisions = 18;
    for (let i = 0; i < divisions; i++) {
      const x1 = -spanW / 2 + (i * spanW) / divisions;
      const x2 = -spanW / 2 + ((i + 1) * spanW) / divisions;
      trussPts.push(new THREE.Vector3(x1, heightY - 0.1, -0.3));
      trussPts.push(new THREE.Vector3(x2, heightY + 0.1, 0.3));
      trussPts.push(new THREE.Vector3(x2, heightY - 0.1, 0.3));
      trussPts.push(new THREE.Vector3(x1, heightY + 0.1, -0.3));
    }
    const trussGeo = new THREE.BufferGeometry().setFromPoints(trussPts);
    const trussLine = new THREE.LineSegments(
      trussGeo,
      new THREE.LineBasicMaterial({ color: 0x1f1c19, opacity: 0.7, transparent: true })
    );
    gantryGroup.add(trussLine);

    // Trolley Crane Bergerak & Kabel Hoist
    gantryTrolley = new THREE.Group();
    gantryTrolley.position.set(0, heightY, 0);

    const trolleyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.35, 1.1), steelMat);
    trolleyMesh.position.y = 0.2;
    gantryTrolley.add(trolleyMesh);

    // Warning strobe light di trolley
    const strobe = new THREE.Mesh(
      new THREE.CylinderGeometry(0.06, 0.06, 0.1, 8),
      new THREE.MeshStandardMaterial({
        color: 0xef4444,
        emissive: 0xef4444,
        emissiveIntensity: 1.5
      })
    );
    strobe.position.set(0, 0.42, 0);
    gantryTrolley.add(strobe);

    // Kabel Hoist penggantung muatan
    const ropeGeo = new THREE.BufferGeometry().setFromPoints([
      new THREE.Vector3(0, 0, 0),
      new THREE.Vector3(0, -2.2, 0)
    ]);
    gantryHoistRope = new THREE.Line(ropeGeo, new THREE.LineBasicMaterial({ color: 0x11100e }));
    gantryTrolley.add(gantryHoistRope);

    // Kontainer Telemetry / Spreader Bar yang digantung
    gantryCargoBox = new THREE.Mesh(
      new THREE.BoxGeometry(1.4, 0.75, 0.8),
      new THREE.MeshStandardMaterial({
        color: 0x1f7a4d,
        emissive: 0x1f7a4d,
        emissiveIntensity: 0.4,
        roughness: 0.3
      })
    );
    gantryCargoBox.position.set(0, -2.4, 0);
    gantryCargoBox.castShadow = true;
    gantryTrolley.add(gantryCargoBox);

    gantryGroup.add(gantryTrolley);
    scene.add(gantryGroup);
  }

  /**
   * Lampu Jalan Industri (Streetlights) dengan kerucut cahaya ground.
   */
  function buildIndustrialStreetlights() {
    if (!scene) return;
    const { dark } = themeInfo();
    streetlights = [];

    const lightPositions = [
      new THREE.Vector3(-8.8, 0, -2.5),
      new THREE.Vector3(-8.8, 0, 3.8),
      new THREE.Vector3(8.8, 0, -2.5),
      new THREE.Vector3(8.8, 0, 3.8),
      new THREE.Vector3(0.0, 0, 7.2)
    ];

    lightPositions.forEach((pos) => {
      const poleGroup = new THREE.Group();
      poleGroup.position.copy(pos);

      // Tiang melengkung
      const pole = new THREE.Mesh(
        new THREE.CylinderGeometry(0.05, 0.06, 3.6, 8),
        new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.8 })
      );
      pole.position.y = 1.8;
      poleGroup.add(pole);

      // Lengan arm lampu
      const arm = new THREE.Mesh(
        new THREE.BoxGeometry(0.8, 0.06, 0.06),
        new THREE.MeshStandardMaterial({ color: 0x3d3831 })
      );
      arm.position.set(pos.x < 0 ? 0.35 : pos.x > 0 ? -0.35 : 0, 3.55, 0);
      poleGroup.add(arm);

      // Kap lampu
      const lampHead = new THREE.Mesh(
        new THREE.BoxGeometry(0.35, 0.08, 0.2),
        new THREE.MeshStandardMaterial({ color: 0x1a1815 })
      );
      lampHead.position.set(pos.x < 0 ? 0.7 : pos.x > 0 ? -0.7 : 0, 3.5, 0);
      poleGroup.add(lampHead);

      // Sumber cahaya lampu jalan
      const light = new THREE.PointLight(0xffecd1, isNightOps ? 2.5 : 0.6, 7.5, 1.4);
      light.position.set(pos.x < 0 ? 0.7 : pos.x > 0 ? -0.7 : 0, 3.3, 0);
      poleGroup.add(light);
      streetlights.push(light);

      // Lingkaran pool cahaya di aspal
      const pool = new THREE.Mesh(
        new THREE.CircleGeometry(1.6, 16),
        new THREE.MeshBasicMaterial({
          color: 0xffecd1,
          transparent: true,
          opacity: isNightOps ? 0.18 : 0.05,
          depthWrite: false
        })
      );
      pool.rotation.x = -Math.PI / 2;
      pool.position.set(pos.x < 0 ? 0.7 : pos.x > 0 ? -0.7 : 0, 0.005, 0);
      poleGroup.add(pool);

      scene?.add(poleGroup);
    });
  }

  /**
   * Substation Listrik Gardu Transformator (Transformer Yard).
   */
  function buildTransformerSubstation() {
    if (!scene) return;
    const subGroup = new THREE.Group();
    subGroup.position.set(8.2, 0, 5.8);

    const metalMat = new THREE.MeshStandardMaterial({
      color: 0x2e2b26,
      metalness: 0.8,
      roughness: 0.3
    });

    // Tangki utama transformator
    const mainBody = new THREE.Mesh(new THREE.BoxGeometry(1.6, 1.4, 1.2), metalMat);
    mainBody.position.y = 0.7;
    mainBody.castShadow = true;
    subGroup.add(mainBody);

    // Sirip pendingin radiator (cooling fins)
    for (let f = 0; f < 6; f++) {
      const fin = new THREE.Mesh(
        new THREE.BoxGeometry(0.04, 1.1, 1.4),
        new THREE.MeshStandardMaterial({ color: 0x1f1d19 })
      );
      fin.position.set(-0.85 - f * 0.12, 0.65, 0);
      subGroup.add(fin);
    }

    // Insulator tegangan tinggi keramik (Porcelain Bushings)
    for (let b = 0; b < 3; b++) {
      const bushing = new THREE.Mesh(
        new THREE.CylinderGeometry(0.06, 0.08, 0.45, 8),
        new THREE.MeshStandardMaterial({ color: 0x994422, roughness: 0.2 })
      );
      bushing.position.set(-0.4 + b * 0.4, 1.6, 0);
      subGroup.add(bushing);
    }

    scene.add(subGroup);
  }

  /**
   * Gedung Pusat Komando Operasi (Central Command HQ & Gateway Hub).
   */
  function buildCentralCommandHQ() {
    if (!scene) return;
    const { podWall, podRoof, dark } = themeInfo();

    hubGroup = new THREE.Group();
    hubGroup.position.set(0, 0, -4.6);

    // 1. Gedung Utama Fasilitas
    const bldGeo = new THREE.BoxGeometry(6.6, 1.9, 3.4);
    const bldMat = new THREE.MeshStandardMaterial({
      color: podWall,
      metalness: 0.45,
      roughness: 0.45
    });
    const building = new THREE.Mesh(bldGeo, bldMat);
    building.position.y = 0.95;
    building.castShadow = true;
    building.receiveShadow = true;
    building.userData = { isHub: true };
    hubGroup.add(building);
    interactiveObjects.push(building);

    // Lis atap arsitektur
    const roof = new THREE.Mesh(
      new THREE.BoxGeometry(6.8, 0.16, 3.6),
      new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.6 })
    );
    roof.position.y = 1.98;
    hubGroup.add(roof);

    // 2. Kaca Observasi Ruang Kontrol
    const glass = new THREE.Mesh(
      new THREE.BoxGeometry(5.2, 0.75, 0.08),
      new THREE.MeshStandardMaterial({
        color: 0x090b0e,
        metalness: 0.95,
        roughness: 0.08,
        transparent: true,
        opacity: 0.92
      })
    );
    glass.position.set(0, 1.3, 1.72);
    hubGroup.add(glass);

    // 3. Meter LED Fisik Host (CPU, RAM, DISK) Terintegrasi
    cpuSegments = [];
    memSegments = [];
    diskSegments = [];

    const meterConfigs = [
      { name: 'cpu', x: -1.5, segments: cpuSegments },
      { name: 'mem', x: 0.0, segments: memSegments },
      { name: 'disk', x: 1.5, segments: diskSegments }
    ];

    meterConfigs.forEach((m) => {
      for (let s = 0; s < 5; s++) {
        const segGeo = new THREE.BoxGeometry(0.28, 0.08, 0.02);
        const segMat = new THREE.MeshStandardMaterial({
          color: COLOR_INACTIVE,
          emissive: COLOR_INACTIVE,
          emissiveIntensity: 0.1
        });
        const seg = new THREE.Mesh(segGeo, segMat);
        seg.position.set(m.x, 1.08 + s * 0.11, 1.74);
        hubGroup?.add(seg);
        m.segments.push(seg);
      }
    });

    // 4. Loading Bay Dock Pintu Gerbang Bot AGV (Departure Gate)
    const gate = new THREE.Mesh(
      new THREE.BoxGeometry(1.8, 0.9, 0.08),
      new THREE.MeshBasicMaterial({ color: 0x070605 })
    );
    gate.position.set(0, 0.45, 1.72);
    hubGroup.add(gate);

    // Hazard stripes di atas gate
    const hazardBar = new THREE.Mesh(
      new THREE.BoxGeometry(1.9, 0.1, 0.04),
      new THREE.MeshBasicMaterial({ color: 0xeab308 })
    );
    hazardBar.position.set(0, 0.95, 1.74);
    hubGroup.add(hazardBar);

    // 5. Menara Radar Komunikasi & Dish Antena Berputar
    radarAntenna = new THREE.Group();
    radarAntenna.position.set(2.2, 2.06, -0.6);

    const mast = new THREE.Mesh(
      new THREE.CylinderGeometry(0.04, 0.07, 1.1, 8),
      new THREE.MeshStandardMaterial({ color: 0x555148 })
    );
    mast.position.y = 0.55;
    radarAntenna.add(mast);

    const dish = new THREE.Mesh(
      new THREE.CylinderGeometry(0.42, 0.06, 0.14, 14, 1, true),
      new THREE.MeshStandardMaterial({
        color: COLOR_ACCENT,
        metalness: 0.6,
        roughness: 0.25,
        side: THREE.DoubleSide
      })
    );
    dish.rotation.x = Math.PI / 3.2;
    dish.position.y = 1.05;
    radarAntenna.add(dish);

    hubGroup.add(radarAntenna);

    // 6. Plang Nama Fasilitas
    const hubSign = makeDioramaSign('GATEWAY // CENTRAL HQ', '#e4683f');
    hubSign.position.set(0, 2.45, 1.7);
    hubGroup.add(hubSign);

    scene.add(hubGroup);
  }

  function makeDioramaSign(text: string, color = '#edeae2'): THREE.Sprite {
    const dpr = 2;
    const fs = 28 * dpr;
    const pad = 10 * dpr;
    const cv = document.createElement('canvas');
    const ctx = cv.getContext('2d')!;
    ctx.font = `700 ${fs}px "Archivo", system-ui, sans-serif`;
    const w = Math.ceil(ctx.measureText(text).width) + pad * 2;
    const h = fs + pad * 2;
    cv.width = w;
    cv.height = h;

    const c2 = cv.getContext('2d')!;
    c2.font = `700 ${fs}px "Archivo", system-ui, sans-serif`;
    c2.textBaseline = 'middle';

    c2.fillStyle = 'rgba(12, 10, 8, 0.9)';
    c2.beginPath();
    c2.roundRect(0, 0, w, h, 4 * dpr);
    c2.fill();

    c2.strokeStyle = 'rgba(255, 255, 255, 0.18)';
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
    sprite.scale.set((w / dpr) * 0.0035, (h / dpr) * 0.0035, 1);
    return sprite;
  }

  function categorize(name: string): 'api' | 'web' | 'infra' {
    const low = name.toLowerCase();
    if (low.includes('api')) return 'api';
    if (low.includes('web')) return 'web';
    return 'infra';
  }

  function clearFacility() {
    if (!scene) return;

    for (const p of podBays) {
      scene.remove(p.podGroup);
      p.podGroup.traverse((o: THREE.Object3D) => {
        if ((o as THREE.Sprite).isSprite) {
          (o as THREE.Sprite).material.map?.dispose();
          (o as THREE.Sprite).material.dispose();
          return;
        }
        const m = o as THREE.Mesh;
        m.geometry?.dispose();
        const mat = m.material as THREE.Material | THREE.Material[] | undefined;
        if (Array.isArray(mat)) mat.forEach((x) => x.dispose());
        else mat?.dispose();
      });
    }

    for (const b of carrierBots) {
      scene.remove(b.group);
      b.group.traverse((o: THREE.Object3D) => {
        const m = o as THREE.Mesh;
        m.geometry?.dispose();
        (m.material as THREE.Material)?.dispose();
      });
    }

    podBays = [];
    carrierBots = [];
    hvacFans = [];
    microLeds = [];
    interactiveObjects = hubGroup ? [hubGroup.children[0]] : [];
  }

  /**
   * Membangun Pod Racks dan Armada Articulated AGV Logistics Trucks.
   */
  function buildFacilityUnits(list: ServiceHealth[]) {
    if (!scene) return;
    clearFacility();

    const apiList = list.filter((s) => categorize(s.name) === 'api');
    const webList = list.filter((s) => categorize(s.name) === 'web');
    const infraList = list.filter((s) => categorize(s.name) === 'infra');

    // Sayap Barat: API Pods (X: -6.2, Z tersebar)
    apiList.forEach((s, idx) => {
      const bayCode = `API-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.6 + idx * 1.45;
      const xPos = -6.2;
      createHighDetailPod(s, 'api', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI / 2);
    });

    // Sayap Timur: Web Pods (X: 6.2, Z tersebar)
    webList.forEach((s, idx) => {
      const bayCode = `WEB-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.6 + idx * 1.45;
      const xPos = 6.2;
      createHighDetailPod(s, 'web', bayCode, new THREE.Vector3(xPos, 0, zPos), -Math.PI / 2);
    });

    // Area Selatan: Mezanin Atas (Database Silo & Vaults) & Yard Bawah
    infraList.forEach((s, idx) => {
      const bayCode = `INF-${String(idx + 1).padStart(2, '0')}`;
      if (s.name.toLowerCase().includes('database') || s.name.toLowerCase().includes('postgres')) {
        // Silo Cryogenic di atas platform mezanin (Y = 0.75, X: -4.5 + idx * 2.8, Z: 5.4)
        const xPos = -5.0 + idx * 3.4;
        const zPos = 5.4;
        createCryogenicDbSilo(s, bayCode, new THREE.Vector3(xPos, 0.75, zPos));
      } else {
        // Pod Infra Standar di Lower South Yard
        const xPos = 3.6 + idx * 1.8;
        const zPos = 5.5;
        createHighDetailPod(s, 'infra', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI);
      }
    });

    // Buat Articulated AGV Truck untuk setiap unit
    podBays.forEach((pod, bIdx) => {
      createArticulatedAGVTruck(pod, bIdx);
    });
  }

  /**
   * Server Pod Racks dengan smoked-glass front door, interior blades, micro-LEDs & rooftop HVAC fan.
   */
  function createHighDetailPod(
    s: ServiceHealth,
    cat: 'api' | 'web' | 'infra',
    bayCode: string,
    pos: THREE.Vector3,
    rotY: number
  ) {
    const { podWall, podRoof, dark, safetyYellow } = themeInfo();
    const color = s.up ? COLOR_OK : COLOR_DANGER;

    const group = new THREE.Group();
    group.position.copy(pos);
    group.rotation.y = rotY;

    const pW = 1.4;
    const pH = 1.5;
    const pD = 1.1;

    // 1. Sasis Outer Rack (Anodized Dark Metal Frame)
    const outerGeo = new THREE.BoxGeometry(pW, pH, pD);
    const outerMat = new THREE.MeshStandardMaterial({
      color: podWall,
      metalness: 0.65,
      roughness: 0.35
    });
    const podBody = new THREE.Mesh(outerGeo, outerMat);
    podBody.position.y = pH / 2;
    podBody.castShadow = true;
    podBody.receiveShadow = true;
    podBody.userData = { isPod: true, name: s.name, bayCode };
    group.add(podBody);
    interactiveObjects.push(podBody);

    // Atap Rack dengan beveled trim
    const roof = new THREE.Mesh(
      new THREE.BoxGeometry(pW + 0.1, 0.12, pD + 0.1),
      new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.55 })
    );
    roof.position.y = pH + 0.06;
    group.add(roof);

    // 2. Interior Server Blades & Glass Front Door
    // Rongga interior
    const cavity = new THREE.Mesh(
      new THREE.BoxGeometry(pW * 0.8, pH * 0.75, 0.2),
      new THREE.MeshBasicMaterial({ color: 0x080706 })
    );
    cavity.position.set(0, pH * 0.48, pD / 2 - 0.08);
    group.add(cavity);

    // 5 unit server rack blade bertumpuk di dalam rongga
    const bladeCount = 5;
    for (let b = 0; b < bladeCount; b++) {
      const by = 0.3 + b * 0.18;
      const blade = new THREE.Mesh(
        new THREE.BoxGeometry(pW * 0.74, 0.14, 0.15),
        new THREE.MeshStandardMaterial({ color: 0x1a1816, metalness: 0.8, roughness: 0.2 })
      );
      blade.position.set(0, by, pD / 2 - 0.06);
      group.add(blade);

      // Micro LED telemetry di tiap blade
      for (let ledIdx = 0; ledIdx < 3; ledIdx++) {
        const ledGeo = new THREE.BoxGeometry(0.03, 0.03, 0.01);
        const ledMat = new THREE.MeshStandardMaterial({
          color,
          emissive: color,
          emissiveIntensity: s.up ? 0.9 : 0.2
        });
        const led = new THREE.Mesh(ledGeo, ledMat);
        led.position.set(-0.35 + ledIdx * 0.12, by, pD / 2 + 0.015);
        group.add(led);
        microLeds.push({ mesh: led, rate: 2 + ledIdx * 1.5 + b, offset: b * 0.3 });
      }
    }

    // Pintu Kaca Smoked Transparan di Depan Rack
    const glassDoor = new THREE.Mesh(
      new THREE.BoxGeometry(pW * 0.82, pH * 0.78, 0.03),
      new THREE.MeshStandardMaterial({
        color: 0x081014,
        roughness: 0.1,
        metalness: 0.9,
        transparent: true,
        opacity: 0.78
      })
    );
    glassDoor.position.set(0, pH * 0.48, pD / 2 + 0.02);
    group.add(glassDoor);

    // 3. Rooftop Industrial HVAC Chiller Fan
    const hvacBox = new THREE.Mesh(
      new THREE.BoxGeometry(0.65, 0.25, 0.65),
      new THREE.MeshStandardMaterial({ color: 0x2e2b26, metalness: 0.7 })
    );
    hvacBox.position.set(0, pH + 0.24, 0);
    group.add(hvacBox);

    const fanMesh = new THREE.Mesh(
      new THREE.CylinderGeometry(0.24, 0.24, 0.04, 8),
      new THREE.MeshStandardMaterial({ color: 0x0c0b0a, metalness: 0.9 })
    );
    fanMesh.position.set(0, pH + 0.38, 0);
    group.add(fanMesh);
    hvacFans.push(fanMesh);

    // 4. Optical Telemetry Status Beacon
    const beaconGeo = new THREE.CylinderGeometry(0.08, 0.08, 0.2, 12);
    const beaconMat = new THREE.MeshStandardMaterial({
      color,
      emissive: color,
      emissiveIntensity: s.up ? 1.2 : 0.4,
      roughness: 0.1
    });
    const beacon = new THREE.Mesh(beaconGeo, beaconMat);
    beacon.position.set(0.4, pH + 0.22, -0.3);
    group.add(beacon);

    let beaconLight: THREE.PointLight | null = null;
    if (s.up) {
      beaconLight = new THREE.PointLight(color.getHex(), 0.8, 3.0);
      beaconLight.position.set(0.4, pH + 0.35, -0.3);
      group.add(beaconLight);
    }

    // Hazard barikade merah jika pod DOWN
    let hazardMesh: THREE.Mesh | null = null;
    if (!s.up) {
      hazardMesh = new THREE.Mesh(
        new THREE.BoxGeometry(1.3, 0.4, 0.06),
        new THREE.MeshBasicMaterial({ color: 0xef4444 })
      );
      hazardMesh.position.set(0, 0.25, pD / 2 + 0.4);
      group.add(hazardMesh);
    }

    // Plang kode bay (API-01, WEB-01)
    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, pH + 0.7, 0);
    group.add(sign);

    // Safety bollards kuning flanking docking bay
    [-0.8, 0.8].forEach((bx) => {
      const bollard = new THREE.Mesh(
        new THREE.CylinderGeometry(0.05, 0.05, 0.45, 8),
        new THREE.MeshStandardMaterial({ color: safetyYellow, roughness: 0.3 })
      );
      bollard.position.set(bx, 0.225, pD / 2 + 0.45);
      group.add(bollard);
    });

    // Docking Pad Marking di Lantai dengan Diagonal Striping
    const pad = new THREE.Mesh(
      new THREE.PlaneGeometry(1.5, 1.2),
      new THREE.MeshBasicMaterial({ color: 0x221f1a })
    );
    pad.rotation.x = -Math.PI / 2;
    pad.position.set(0, 0.005, pD / 2 + 0.6);
    group.add(pad);

    // Titik parkir bot tepat di depan pod
    const forwardOffset = new THREE.Vector3(0, 0, pD / 2 + 0.85).applyAxisAngle(
      new THREE.Vector3(0, 1, 0),
      rotY
    );
    const dockPos = pos.clone().add(forwardOffset);

    scene!.add(group);

    podBays.push({
      name: s.name,
      url: s.url,
      up: s.up,
      millis: s.millis,
      status: s.status,
      category: cat,
      bayCode,
      podGroup: group,
      dockPosition: dockPos,
      beaconMesh: beacon,
      beaconLight,
      hazardMesh
    });
  }

  /**
   * Silo Database Bertekanan Cryogenic (High-Security Pressure Vault) dengan tangga spiral.
   */
  function createCryogenicDbSilo(s: ServiceHealth, bayCode: string, pos: THREE.Vector3) {
    const { podWall, safetyYellow } = themeInfo();
    const color = s.up ? COLOR_OK : COLOR_DANGER;

    const group = new THREE.Group();
    group.position.copy(pos);

    // Silo Silinder Ganda
    const mainSilo = new THREE.Mesh(
      new THREE.CylinderGeometry(0.85, 0.85, 1.7, 24),
      new THREE.MeshStandardMaterial({
        color: podWall,
        metalness: 0.85,
        roughness: 0.2
      })
    );
    mainSilo.position.y = 0.85;
    mainSilo.castShadow = true;
    mainSilo.userData = { isPod: true, name: s.name, bayCode };
    group.add(mainSilo);
    interactiveObjects.push(mainSilo);

    // Dome cap di atas silo
    const domeCap = new THREE.Mesh(
      new THREE.SphereGeometry(0.85, 20, 10, 0, Math.PI * 2, 0, Math.PI / 2),
      new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.9 })
    );
    domeCap.position.y = 1.7;
    group.add(domeCap);

    // Cincin data magnetik bersinar di badan silo
    for (let r = 0; r < 3; r++) {
      const ring = new THREE.Mesh(
        new THREE.TorusGeometry(0.87, 0.035, 8, 28),
        new THREE.MeshBasicMaterial({ color })
      );
      ring.rotation.x = Math.PI / 2;
      ring.position.y = 0.45 + r * 0.42;
      group.add(ring);
    }

    // Tangga spiral darurat mengitari silo
    const stairSteps = 10;
    const spiralMat = new THREE.MeshStandardMaterial({ color: safetyYellow, metalness: 0.5 });
    for (let i = 0; i < stairSteps; i++) {
      const angle = (i / stairSteps) * Math.PI * 1.35;
      const stepMesh = new THREE.Mesh(new THREE.BoxGeometry(0.35, 0.03, 0.16), spiralMat);
      stepMesh.position.set(
        Math.cos(angle) * 0.98,
        0.2 + (i / stairSteps) * 1.5,
        Math.sin(angle) * 0.98
      );
      stepMesh.rotation.y = -angle;
      group.add(stepMesh);
    }

    // Plang Identifikasi
    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, 2.5, 0);
    group.add(sign);

    // Titik docking di depan platform mezanin (pada level ground yard Y=0)
    const dockPos = new THREE.Vector3(pos.x, 0, pos.z - 2.8);

    scene!.add(group);

    podBays.push({
      name: s.name,
      url: s.url,
      up: s.up,
      millis: s.millis,
      status: s.status,
      category: 'infra',
      bayCode,
      podGroup: group,
      dockPosition: dockPos,
      beaconMesh: mainSilo,
      beaconLight: null,
      hazardMesh: null
    });
  }

  /**
   * Articulated AGV Logistics Truck (4 Roda Berputar, Kemudi Belok, & Scissor-Lift Muatan).
   */
  function createArticulatedAGVTruck(pod: PodBay, idx: number) {
    const group = new THREE.Group();
    const botColor = pod.up ? 0xe4683f : 0x777166;
    const { safetyYellow } = themeInfo();

    // 1. Sasis Truk Industri Rendah (Heavy Duty AGV Chassis)
    const chassis = new THREE.Mesh(
      new THREE.BoxGeometry(0.56, 0.16, 0.85),
      new THREE.MeshStandardMaterial({ color: 0x181614, metalness: 0.8, roughness: 0.25 })
    );
    chassis.position.y = 0.14;
    chassis.castShadow = true;
    chassis.userData = { isBot: true, botId: `TRUCK-${pod.bayCode}` };
    group.add(chassis);
    interactiveObjects.push(chassis);

    // Bumper Depan & Belakang dengan hazard stripes
    const frontBumper = new THREE.Mesh(
      new THREE.BoxGeometry(0.58, 0.08, 0.08),
      new THREE.MeshBasicMaterial({ color: safetyYellow })
    );
    frontBumper.position.set(0, 0.13, 0.45);
    group.add(frontBumper);

    // Cab / Sensor Pod Depan dengan LiDAR Scanner
    const cab = new THREE.Mesh(
      new THREE.BoxGeometry(0.42, 0.14, 0.24),
      new THREE.MeshStandardMaterial({ color: botColor, roughness: 0.3 })
    );
    cab.position.set(0, 0.26, 0.26);
    group.add(cab);

    // 2. Empat Roda Karet (4 Physical Rubber Wheels dengan Rims)
    const wheelMat = new THREE.MeshStandardMaterial({
      color: 0x11100e,
      roughness: 0.85,
      metalness: 0.1
    });
    const rimMat = new THREE.MeshStandardMaterial({
      color: 0x888377,
      metalness: 0.9,
      roughness: 0.2
    });

    function makeWheel(): THREE.Mesh {
      const wGeo = new THREE.CylinderGeometry(0.09, 0.09, 0.07, 12);
      const wMesh = new THREE.Mesh(wGeo, wheelMat);
      wMesh.rotation.z = Math.PI / 2;
      const rim = new THREE.Mesh(new THREE.CylinderGeometry(0.05, 0.05, 0.072, 8), rimMat);
      wMesh.add(rim);
      return wMesh;
    }

    const frontSteerGroup = new THREE.Group();
    frontSteerGroup.position.set(0, 0.09, 0.26);
    group.add(frontSteerGroup);

    const flWheel = makeWheel();
    flWheel.position.set(-0.29, 0, 0);
    frontSteerGroup.add(flWheel);

    const frWheel = makeWheel();
    frWheel.position.set(0.29, 0, 0);
    frontSteerGroup.add(frWheel);

    const rlWheel = makeWheel();
    rlWheel.position.set(-0.29, 0.09, -0.26);
    group.add(rlWheel);

    const rrWheel = makeWheel();
    rrWheel.position.set(0.29, 0.09, -0.26);
    group.add(rrWheel);

    // 3. Mekanisme Scissor-Lift & Cargo Bed Muatan Telemetry
    const scissorBed = new THREE.Group();
    scissorBed.position.set(0, 0.22, -0.12);

    // Dudukan bed
    const bedPlate = new THREE.Mesh(
      new THREE.BoxGeometry(0.44, 0.04, 0.44),
      new THREE.MeshStandardMaterial({ color: 0x2e2b26, metalness: 0.8 })
    );
    bedPlate.position.y = 0.02;
    scissorBed.add(bedPlate);

    // Telemetry Cargo Container (Kubus data berpendar)
    const cargoGroup = new THREE.Group();
    cargoGroup.position.set(0, 0.16, 0);

    const cargoGeo = new THREE.BoxGeometry(0.36, 0.26, 0.36);
    const cargoMat = new THREE.MeshStandardMaterial({
      color: pod.up ? COLOR_OK : COLOR_DANGER,
      emissive: pod.up ? COLOR_OK : COLOR_DANGER,
      emissiveIntensity: 0.9,
      roughness: 0.2
    });
    const cargoMesh = new THREE.Mesh(cargoGeo, cargoMat);
    cargoGroup.add(cargoMesh);
    scissorBed.add(cargoGroup);
    group.add(scissorBed);

    // 4. Lampu Depan (Headlights) & Hazard Beacon di Atap
    const headlight = new THREE.SpotLight(0xfff6dd, isNightOps ? 3.0 : 1.2, 5.5, Math.PI / 4, 0.5);
    headlight.position.set(0, 0.2, 0.46);
    headlight.target.position.set(0, 0, 2.5);
    group.add(headlight);
    group.add(headlight.target);

    const roofBeacon = new THREE.Mesh(
      new THREE.CylinderGeometry(0.04, 0.04, 0.06, 8),
      new THREE.MeshBasicMaterial({ color: 0xf59e0b })
    );
    roofBeacon.position.set(0, 0.36, 0.26);
    group.add(roofBeacon);

    // Posisi awal keluar dari Hub
    const startPos = new THREE.Vector3(0, 0, -2.8);
    const endPos = pod.dockPosition.clone();
    group.position.copy(startPos);

    scene!.add(group);

    const initialProgress = (idx * 0.18) % 1.0;
    const initialSpeed = 0.14 / Math.max(0.4, (pod.millis || 150) / 200);

    carrierBots.push({
      id: `TRUCK-${pod.bayCode}`,
      targetPodName: pod.name,
      group,
      cargoGroup,
      cargoMesh,
      scissorBed,
      wheels: { fl: flWheel, fr: frWheel, rl: rlWheel, rr: rrWheel },
      frontSteerGroup,
      headlight,
      roofBeacon,
      state: 'to_pod',
      progress: initialProgress,
      speed: initialSpeed,
      timer: 0,
      liftHeight: 0,
      startPos,
      endPos,
      lastPos: startPos.clone()
    });
  }

  function syncFacility(list: ServiceHealth[]) {
    const same =
      list.length === podBays.length &&
      list.every((s, i) => podBays[i] && podBays[i].name === s.name);
    if (!same) {
      buildFacilityUnits(list);
      return;
    }

    list.forEach((s, i) => {
      const p = podBays[i];
      p.up = s.up;
      p.millis = s.millis;
      p.status = s.status;
      const color = s.up ? COLOR_OK : COLOR_DANGER;

      const bmat = p.beaconMesh.material as THREE.MeshStandardMaterial;
      if (bmat && bmat.color) {
        bmat.color.copy(color);
        if (bmat.emissive) {
          bmat.emissive.copy(color);
          bmat.emissiveIntensity = s.up ? 1.2 : 0.4;
        }
      }

      if (p.beaconLight) {
        p.beaconLight.color.copy(color);
        p.beaconLight.visible = s.up;
      }

      if (p.hazardMesh) {
        p.hazardMesh.visible = !s.up;
      }

      const bot = carrierBots.find((b) => b.targetPodName === p.name);
      if (bot) {
        const cmat = bot.cargoMesh.material as THREE.MeshStandardMaterial;
        cmat.color.copy(color);
        cmat.emissive.copy(color);
      }
    });
  }

  function updateHostMetrics(h: HostMetrics | null) {
    if (!h) return;

    // CPU (0 - 2.0+)
    const cpuRatio = Math.min(1.0, h.load1 / 2.0);
    const cpuCount = Math.round(cpuRatio * cpuSegments.length);
    cpuSegments.forEach((seg, i) => {
      const active = i < cpuCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = cpuRatio > 0.85 ? COLOR_DANGER : COLOR_ACCENT;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.95;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });

    // RAM (0 - 100%)
    const memRatio = h.memTotalKb ? (h.memTotalKb - h.memAvailableKb) / h.memTotalKb : 0;
    const memCount = Math.round(memRatio * memSegments.length);
    memSegments.forEach((seg, i) => {
      const active = i < memCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = memRatio > 0.88 ? COLOR_DANGER : COLOR_OK;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.9;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });

    // Disk (0 - 100%)
    const diskRatio = h.diskTotalBytes
      ? (h.diskTotalBytes - h.diskFreeBytes) / h.diskTotalBytes
      : 0;
    const diskCount = Math.round(diskRatio * diskSegments.length);
    diskSegments.forEach((seg, i) => {
      const active = i < diskCount;
      const mat = seg.material as THREE.MeshStandardMaterial;
      if (active) {
        const col = diskRatio > 0.85 ? COLOR_DANGER : COLOR_OK;
        mat.color.copy(col);
        mat.emissive.copy(col);
        mat.emissiveIntensity = 0.9;
      } else {
        mat.color.copy(COLOR_INACTIVE);
        mat.emissive.copy(COLOR_INACTIVE);
        mat.emissiveIntensity = 0.05;
      }
    });
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;
    const dt = 0.016;

    // 1. Interpolasi Kamera Halus
    camCurrentPos.lerp(camTargetPos, 0.06);
    camCurrentLook.lerp(camTargetLook, 0.06);
    camera.position.copy(camCurrentPos);
    camera.lookAt(camCurrentLook);

    // 2. Putaran Radar & Kipas HVAC
    if (radarAntenna) {
      radarAntenna.rotation.y += 0.024;
    }
    hvacFans.forEach((fan) => {
      fan.rotation.y += 0.08;
    });

    // 3. Animasi Trolley Gantry Crane Meluncur di Atas Lapangan
    if (gantryTrolley) {
      const craneX = Math.sin(now * 0.4) * 6.5;
      gantryTrolley.position.x = craneX;
      if (gantryCargoBox) {
        gantryCargoBox.position.y = -2.4 + Math.sin(now * 0.8) * 0.2;
      }
    }

    // 4. Micro-LED Telemetry Berkedip
    microLeds.forEach((led) => {
      const pulse = Math.sin(now * led.rate + led.offset);
      const intensity = pulse > 0.2 ? 1.0 : 0.15;
      (led.mesh.material as THREE.MeshStandardMaterial).emissiveIntensity = intensity;
    });

    // 5. Kinematika Armada Truk AGV (Roda Berputar, Steer, Scissor-Lift)
    carrierBots.forEach((bot) => {
      const targetPod = podBays.find((p) => p.name === bot.targetPodName);
      const prevPos = bot.group.position.clone();

      if (bot.state === 'to_pod') {
        bot.progress += dt * bot.speed;
        if (bot.progress >= 1.0) {
          bot.progress = 1.0;
          bot.state = 'lifting';
          bot.timer = 0;
        }

        const midZ = bot.endPos.z;
        const current = new THREE.Vector3();
        let targetRotY = 0;
        let steerAngle = 0;

        if (bot.progress < 0.5) {
          const subT = bot.progress / 0.5;
          current.lerpVectors(bot.startPos, new THREE.Vector3(0, 0, midZ), subT);
          targetRotY = bot.endPos.z > bot.startPos.z ? 0 : Math.PI;
          steerAngle = 0;
        } else {
          const subT = (bot.progress - 0.5) / 0.5;
          current.lerpVectors(new THREE.Vector3(0, 0, midZ), bot.endPos, subT);
          targetRotY = bot.endPos.x > 0 ? Math.PI / 2 : -Math.PI / 2;
          steerAngle = bot.endPos.x > 0 ? 0.35 : -0.35;
        }

        bot.group.position.copy(current);
        bot.group.rotation.y = THREE.MathUtils.lerp(bot.group.rotation.y, targetRotY, 0.2);
        bot.frontSteerGroup.rotation.y = steerAngle;
        bot.cargoMesh.visible = true;
      } else if (bot.state === 'lifting') {
        // Scissor-lift naik ke level docking bay
        bot.timer += dt;
        bot.liftHeight = Math.min(0.45, bot.liftHeight + dt * 0.6);
        bot.scissorBed.position.y = 0.22 + bot.liftHeight;

        if (bot.timer > 0.8) {
          bot.state = 'unloading';
          bot.timer = 0;
        }
      } else if (bot.state === 'unloading') {
        // Bongkar muat / sync telemetry data
        bot.timer += dt;
        bot.cargoMesh.position.y = Math.sin(bot.timer * 6) * 0.08;

        if (bot.timer > 1.2) {
          bot.state = 'lowering';
          bot.timer = 0;
        }
      } else if (bot.state === 'lowering') {
        // Scissor-lift turun kembali ke sasis sebelum jalan
        bot.timer += dt;
        bot.liftHeight = Math.max(0, bot.liftHeight - dt * 0.6);
        bot.scissorBed.position.y = 0.22 + bot.liftHeight;

        if (bot.liftHeight <= 0.02) {
          bot.state = 'to_hub';
          bot.progress = 0;
        }
      } else if (bot.state === 'to_hub') {
        bot.progress += dt * bot.speed;
        if (bot.progress >= 1.0) {
          bot.progress = 1.0;
          bot.state = 'idle';
          bot.timer = 0;
        }

        const midZ = bot.endPos.z;
        const current = new THREE.Vector3();
        let targetRotY = 0;
        let steerAngle = 0;

        if (bot.progress < 0.5) {
          const subT = bot.progress / 0.5;
          current.lerpVectors(bot.endPos, new THREE.Vector3(0, 0, midZ), subT);
          targetRotY = bot.endPos.x > 0 ? -Math.PI / 2 : Math.PI / 2;
          steerAngle = bot.endPos.x > 0 ? -0.35 : 0.35;
        } else {
          const subT = (bot.progress - 0.5) / 0.5;
          current.lerpVectors(new THREE.Vector3(0, 0, midZ), bot.startPos, subT);
          targetRotY = Math.PI;
          steerAngle = 0;
        }

        bot.group.position.copy(current);
        bot.group.rotation.y = THREE.MathUtils.lerp(bot.group.rotation.y, targetRotY, 0.2);
        bot.frontSteerGroup.rotation.y = steerAngle;
        bot.cargoMesh.visible = false;
      } else if (bot.state === 'idle') {
        bot.timer += dt;
        if (bot.timer > 0.8 && targetPod?.up) {
          bot.state = 'to_pod';
          bot.progress = 0;
        }
      }

      // Hitung perputaran fisik roda berdasarkan jarak tempuh
      const dist = bot.group.position.distanceTo(prevPos);
      if (dist > 0.0001) {
        const roll = dist / 0.09;
        bot.wheels.fl.rotation.x += roll;
        bot.wheels.fr.rotation.x += roll;
        bot.wheels.rl.rotation.x += roll;
        bot.wheels.rr.rotation.x += roll;
      }

      // Blinking roof beacon hazard
      const beaconFlash = Math.sin(now * 8) > 0 ? 1 : 0.2;
      (bot.roofBeacon.material as THREE.MeshBasicMaterial).color.setHex(
        beaconFlash > 0.5 ? 0xf59e0b : 0x553508
      );

      // Jika bot ini sedang ditracking kamera
      if (trackedBotId === bot.id) {
        camTargetLook.copy(bot.group.position).add(new THREE.Vector3(0, 0.5, 0));
        camTargetPos.copy(bot.group.position).add(new THREE.Vector3(3.8, 3.4, 3.8));
      }
    });

    // 6. Proyeksi DOM Telemetry HUD
    if (inspection && canvasEl) {
      const targetPos = new THREE.Vector3();
      if (inspection.type === 'hub') {
        targetPos.set(0, 2.2, -4.6);
      } else {
        const found = podBays.find((x) => x.name === (inspection as { name: string }).name);
        if (found) targetPos.copy(found.podGroup.position).add(new THREE.Vector3(0, 2.0, 0));
      }
      const projected = targetPos.project(camera);
      const rect = canvasEl.getBoundingClientRect();
      const sx = ((projected.x + 1) / 2) * rect.width;
      const sy = ((-projected.y + 1) / 2) * rect.height;
      hudCoords = { x: sx, y: sy };
    }

    renderer.render(scene, camera);
  }

  function handlePointerDown(e: MouseEvent) {
    if (e.button !== 0) return;
    isDragging = true;
    previousMousePosition = { x: e.clientX, y: e.clientY };
  }

  function handlePointerMove(e: MouseEvent) {
    if (!canvasEl || !camera) return;

    if (isDragging && !reduced) {
      const deltaX = e.clientX - previousMousePosition.x;
      const deltaY = e.clientY - previousMousePosition.y;

      orbitSpherical.theta -= deltaX * 0.0055;
      orbitSpherical.phi = Math.max(
        0.25,
        Math.min(Math.PI / 2.15, orbitSpherical.phi - deltaY * 0.0055)
      );

      const newOffset = new THREE.Vector3().setFromSpherical(orbitSpherical);
      camTargetPos.copy(camTargetLook).add(newOffset);

      previousMousePosition = { x: e.clientX, y: e.clientY };
      return;
    }

    const rect = canvasEl.getBoundingClientRect();
    pointer.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
    pointer.y = -(((e.clientY - rect.top) / rect.height) * 2 - 1);
  }

  function handlePointerUp() {
    isDragging = false;
  }

  function handleClick(e: MouseEvent) {
    if (!canvasEl || !camera) return;
    raycaster.setFromCamera(pointer, camera);
    const intersects = raycaster.intersectObjects(interactiveObjects, true);

    if (intersects.length > 0) {
      let hit: THREE.Object3D | null = intersects[0].object;
      while (
        hit &&
        !hit.userData.isPod &&
        !hit.userData.isHub &&
        !hit.userData.isBot &&
        hit.parent
      ) {
        hit = hit.parent;
      }

      if (!hit) return;

      if (hit.userData.isHub) {
        selectedPodId = null;
        trackedBotId = null;
        camTargetLook.set(0, 1.1, -4.6);
        camTargetPos.set(0, 4.6, 0.4);

        if (inspectionSpotlight) {
          inspectionSpotlight.position.set(0, 7, -4.6);
          inspectionSpotlight.target.position.set(0, 1.0, -4.6);
          inspectionSpotlight.intensity = 3.5;
        }

        const memText = host?.memTotalKb
          ? `${Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%`
          : 'N/A';
        const diskText = host?.diskTotalBytes
          ? `${Math.round(((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100)}%`
          : 'N/A';

        inspection = {
          type: 'hub',
          name: 'CENTRAL COMMAND HQ',
          load: host?.load1.toFixed(2) ?? '0.00',
          mem: memText,
          disk: diskText
        };
        return;
      }

      if (hit.userData.isPod) {
        const podName = hit.userData.name as string;
        selectedPodId = podName;
        trackedBotId = null;
        const p = podBays.find((x) => x.name === podName);
        if (p) {
          if (inspectionSpotlight) {
            inspectionSpotlight.position.copy(p.podGroup.position).add(new THREE.Vector3(0, 6, 0));
            inspectionSpotlight.target.position.copy(p.podGroup.position);
            inspectionSpotlight.intensity = 3.8;
          }

          camTargetLook.copy(p.podGroup.position).add(new THREE.Vector3(0, 0.8, 0));
          camTargetPos.copy(p.podGroup.position).add(new THREE.Vector3(3.4, 3.4, 3.4));

          const bot = carrierBots.find((b) => b.targetPodName === p.name);
          const botStateText =
            bot?.state === 'to_pod'
              ? 'AGV TRANSIT'
              : bot?.state === 'lifting' || bot?.state === 'unloading'
                ? 'DOCKING // SYNCING'
                : bot?.state === 'to_hub'
                  ? 'RETURNING TO HQ'
                  : 'STANDBY';

          inspection = {
            type: 'pod',
            name: p.name,
            bay: p.bayCode,
            category: p.category.toUpperCase(),
            up: p.up,
            millis: p.millis,
            url: p.url,
            status: p.status,
            botState: botStateText
          };
        }
        return;
      }

      if (hit.userData.isBot) {
        const botId = hit.userData.botId as string;
        trackedBotId = botId;
        return;
      }
    } else {
      selectedPodId = null;
      trackedBotId = null;
      inspection = null;
      hudCoords = null;
      if (inspectionSpotlight) inspectionSpotlight.intensity = 0;
      setPreset(activePreset);
    }
  }

  function handleKeyDown(e: KeyboardEvent) {
    if (e.key === '1') setPreset('diorama');
    if (e.key === '2') setPreset('yard');
    if (e.key === '3') setPreset('street');
    if (e.key === '4') setPreset('crane');
    if (e.key === 'n' || e.key === 'N') toggleLightingMode();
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

    // Sinkronkan default mode dengan theme sistem
    const isDocDark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    isNightOps = isDocDark;

    try {
      buildScene();
      syncFacility(services);
      updateHostMetrics(host);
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
    window.addEventListener('pointerup', handlePointerUp);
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
        const docDark = document.documentElement.dataset.theme === 'dark';
        isNightOps = docDark;
        applyLightingMode();
        buildScene();
        buildFacilityUnits(services);
        updateHostMetrics(host);
      }
    });
    themeObs.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme']
    });

    return () => {
      window.removeEventListener('resize', onWindowResize);
      window.removeEventListener('pointerup', handlePointerUp);
      document.removeEventListener('visibilitychange', onVis);
      ro.disconnect();
      themeObs.disconnect();
    };
  });

  $effect(() => {
    const list = services;
    if (scene) syncFacility(list);
  });

  $effect(() => {
    const h = host;
    if (scene) updateHostMetrics(h);
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    clearFacility();
    if (scene) {
      scene.traverse((o: THREE.Object3D) => {
        if ((o as THREE.Sprite).isSprite) {
          (o as THREE.Sprite).material.map?.dispose();
          (o as THREE.Sprite).material.dispose();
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

<!-- svelte-ignore a11y_no_noninteractive_element_interactions a11y_click_events_have_key_events -->
<div
  class="scene-container scene"
  bind:this={containerEl}
  role="region"
  tabindex="0"
  aria-label={t('server.title')}
  onpointerdown={handlePointerDown}
  onpointermove={handlePointerMove}
  onclick={handleClick}
  onkeydown={handleKeyDown}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

  <!-- Diorama View Angle & Lighting Mode Toolbar -->
  <div class="scene-toolbar" role="toolbar" aria-label="Sudut Pandang & Suasana Diorama">
    <div class="preset-group">
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'diorama'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('diorama');
        }}
        title="Sudut Pandang Isometrik Diorama (1)"
      >
        DIORAMA ISO
      </button>
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'yard'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('yard');
        }}
        title="Tampak Atas Lapangan Fasilitas (2)"
      >
        YARD TOP
      </button>
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'street'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('street');
        }}
        title="Sudut Pandang Jalanan Truk AGV (3)"
      >
        STREET VIEW
      </button>
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'crane'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('crane');
        }}
        title="Sudut Pandang Gantry Crane Overhead (4)"
      >
        CRANE CAM
      </button>
    </div>

    <!-- Lighting Atmosphere Mode Toggle (Daylight vs Night Ops) -->
    <button
      type="button"
      class="tb-btn mode-btn"
      class:night={isNightOps}
      onclick={(e) => {
        e.stopPropagation();
        toggleLightingMode();
      }}
      title="Ubah Suasana Pencahayaan (N)"
    >
      {isNightOps ? '🌙 NIGHT OPS' : '☀️ DAYLIGHT'}
    </button>

    {#if selectedPodId || trackedBotId}
      <button
        type="button"
        class="tb-btn reset-btn"
        onclick={(e) => {
          e.stopPropagation();
          setPreset(activePreset);
        }}
        title="Lepaskan sorotan dan kembalikan kamera"
      >
        RESET FOCUS ✕
      </button>
    {/if}
  </div>

  <!-- Telemetry Coordinate & Activity Stamp -->
  <div class="scene-telemetry-stamp" aria-hidden="true">
    <span class="coord-tag">CAMPUS // LOGISTICS_DIORAMA_01</span>
    <span class="coord-sub">
      FLEET: {carrierBots.length} AGV TRUCKS · BAYS: {podBays.length} ACTIVE · CRANE: DYNAMIC
    </span>
  </div>

  <!-- Interactive Bay Inspection HUD (Crisp Projected Telemetry Callout) -->
  {#if inspection && hudCoords}
    <div
      class="telemetry-hud"
      style="left: {hudCoords.x}px; top: {hudCoords.y}px;"
      role="tooltip"
      aria-live="polite"
    >
      <div class="hud-frame">
        {#if inspection.type === 'hub'}
          <div class="hud-header">
            <span class="hud-badge accent">COMMAND // HQ</span>
            <span class="hud-name">{inspection.name}</span>
          </div>
          <div class="hud-grid">
            <div class="hud-col">
              <span class="hud-label">CPU LOAD</span>
              <span class="hud-val">{inspection.load}</span>
            </div>
            <div class="hud-col">
              <span class="hud-label">RAM POOL</span>
              <span class="hud-val">{inspection.mem}</span>
            </div>
            <div class="hud-col">
              <span class="hud-label">DISK POOL</span>
              <span class="hud-val">{inspection.disk}</span>
            </div>
          </div>
        {:else}
          <div class="hud-header">
            <span class="hud-badge" class:ok={inspection.up} class:danger={!inspection.up}>
              {inspection.up ? 'ONLINE // 200' : 'ALERT // DOWN'}
            </span>
            <span class="hud-name">{inspection.name}</span>
            <span class="bay-tag">{inspection.bay}</span>
          </div>
          <div class="hud-metrics">
            <div class="hud-row">
              <span class="hud-label">LOGISTICS TRUCK</span>
              <span class="bot-state-tag">{inspection.botState}</span>
            </div>
            <div class="hud-row">
              <span class="hud-label">LATENCY RTT</span>
              <span class="hud-val" class:ok={inspection.up} class:danger={!inspection.up}>
                {inspection.millis ? `${inspection.millis} ms` : '—'}
              </span>
            </div>
            <div class="hud-col url-col">
              <span class="hud-label">SERVICE ENDPOINT</span>
              <span class="hud-url" title={inspection.url}>{inspection.url}</span>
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
    aspect-ratio: 16 / 10;
    min-height: 440px;
    background: var(--canvas);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
    cursor: grab;
    user-select: none;
  }
  .scene-container:active {
    cursor: grabbing;
  }

  canvas {
    position: absolute;
    inset: 0;
    display: block;
    width: 100%;
    height: 100%;
  }

  /* Toolbar Kontrol Diorama */
  .scene-toolbar {
    position: absolute;
    top: 10px;
    right: 10px;
    z-index: 15;
    display: flex;
    align-items: center;
    gap: 6px;
    flex-wrap: wrap;
    justify-content: flex-end;
  }

  .preset-group {
    display: flex;
    background: rgba(18, 16, 14, 0.88);
    backdrop-filter: blur(8px);
    border: 1px solid var(--line-strong, #36322b);
    border-radius: var(--radius-sm, 4px);
    padding: 2px;
  }

  .tb-btn {
    background: transparent;
    border: none;
    color: #9c9588;
    font-size: 0.64rem;
    font-weight: 700;
    font-family: var(--font-mono, monospace);
    letter-spacing: 0.05em;
    padding: 0.24rem 0.55rem;
    border-radius: 2px;
    cursor: pointer;
    min-height: 22px;
    transition:
      color 0.15s ease,
      background 0.15s ease;
  }
  .tb-btn:hover {
    color: #edeae2;
    background: rgba(255, 255, 255, 0.08);
  }
  .tb-btn.active {
    color: #fff;
    background: var(--accent, #b23a1a);
  }

  .mode-btn {
    background: rgba(18, 16, 14, 0.88);
    backdrop-filter: blur(8px);
    border: 1px solid var(--line-strong, #36322b);
    border-radius: var(--radius-sm, 4px);
    color: #d1c7b8;
  }
  .mode-btn.night {
    border-color: #3b82f6;
    color: #93c5fd;
  }
  .mode-btn:hover {
    background: rgba(255, 255, 255, 0.12);
  }

  .reset-btn {
    background: rgba(18, 16, 14, 0.88);
    backdrop-filter: blur(8px);
    border: 1px solid var(--accent, #b23a1a);
    border-radius: var(--radius-sm, 4px);
    color: #e4683f;
  }
  .reset-btn:hover {
    background: var(--accent, #b23a1a);
    color: #fff;
  }

  /* Telemetry Coordinate Stamp */
  .scene-telemetry-stamp {
    position: absolute;
    bottom: 8px;
    left: 10px;
    display: flex;
    flex-direction: column;
    gap: 1px;
    pointer-events: none;
    z-index: 5;
  }
  .coord-tag {
    font-family: var(--font-mono, monospace);
    font-size: 0.62rem;
    letter-spacing: 0.08em;
    font-weight: 700;
    color: var(--text-muted);
    opacity: 0.85;
  }
  .coord-sub {
    font-family: var(--font-mono, monospace);
    font-size: 0.55rem;
    letter-spacing: 0.06em;
    color: var(--text-muted);
    opacity: 0.65;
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
    transform: translate(-50%, -120%);
    pointer-events: none;
    z-index: 20;
    animation: hud-appear 0.15s cubic-bezier(0.16, 1, 0.3, 1) forwards;
  }

  @keyframes hud-appear {
    from {
      opacity: 0;
      transform: translate(-50%, -110%) scale(0.96);
    }
    to {
      opacity: 1;
      transform: translate(-50%, -120%) scale(1);
    }
  }

  .hud-frame {
    background: rgba(18, 16, 14, 0.94);
    backdrop-filter: blur(10px);
    border: 1px solid var(--line-strong, #3a362f);
    border-radius: var(--radius-sm, 4px);
    padding: 0.55rem 0.8rem;
    color: #edeae2;
    min-width: 210px;
    box-shadow: 0 6px 20px rgba(0, 0, 0, 0.45);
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
    padding: 0.1rem 0.35rem;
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

  .bay-tag {
    margin-left: auto;
    font-size: 0.58rem;
    font-family: var(--font-mono, monospace);
    background: #27241f;
    color: #ded9cd;
    padding: 1px 4px;
    border-radius: 2px;
    font-weight: 700;
  }

  .hud-name {
    font-weight: 700;
    font-size: 0.8rem;
    letter-spacing: -0.01em;
    white-space: nowrap;
  }

  .hud-grid {
    display: flex;
    justify-content: space-between;
    gap: 0.65rem;
  }

  .hud-metrics {
    display: flex;
    flex-direction: column;
    gap: 0.3rem;
  }

  .hud-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
  }

  .bot-state-tag {
    font-size: 0.55rem;
    font-family: var(--font-mono, monospace);
    font-weight: 700;
    background: #332d20;
    color: #fbbf24;
    padding: 1px 4px;
    border-radius: 2px;
  }

  .hud-col {
    display: flex;
    flex-direction: column;
  }
  .hud-col.url-col {
    max-width: 240px;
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
