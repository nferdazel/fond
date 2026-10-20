<script lang="ts">
  /**
   * Fond 3D Infrastructure Map — "Grand Metropolitan Beltway & Hyperrealistic Multi-District Diorama".
   *
   * Architectural & Simulation Design:
   * - Grand Metropolitan Ring Expressway (Curved beltway loop wrapping around the central datacenter island).
   * - Indonesian Left-Hand Traffic (Drive on the left):
   *   * Right Lane (Inner): Fast Express Overtake Beltway.
   *   * Left Lane (Outer): Deceleration, slip roads, and building drop-off porticos.
   * - 6 Scattered Distinct Landmarks across the Metropolitan District:
   *   1. Central Core: Central Gateway HQ Twin Spire (Datacenter Hub, Router, Visitor Ingress).
   *   2. Financial District: Stepped glass skyscraper with digital ticker (Qouver API / Billing).
   *   3. Data Fortress: Brutalist high-security server campus with rooftop chillers (SDS Data Systems).
   *   4. Cloud Spire: Ultra-tall cylindrical communications tower with observation ring (KRAN Cloud).
   *   5. Media Quarter: Cantilevered modern glass tower with rooftop helipad (Skyward Innovation).
   *   6. Intermodal Tech Pavilion: Folded-plate pavilion with passenger transit hub (Majadu Microservices).
   * - Hyperrealistic Architectural Elements:
   *   * Facade window mullions, setback roof terraces, elevator mechanical penthouses, rooftop HVAC chillers,
   *     aviation beacon strobes, entrance porticos with bollards, curved highway slip roads, and Jersey barriers.
   * - Aerodynamic Fleet:
   *   * Streamlined EV Trans Bus, modern hybrid city taxis, executive sedans, and agile courier scooters.
   * - Dynamic Chaos & Busyness Visualization:
   *   * Latency & status dynamically drive passenger crowd sizes, drop-off traffic queues, HVAC steam plumes,
   *     and digital marquee alerts.
   * - English-First i18n & Intuitive Camera (Default panoramic distance, click-to-zoom building/vehicle).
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
  let isNightOps = $state(false);

  // Camera Track Targets
  type TrackTarget =
    { type: 'building'; id: string; name: string } | { type: 'vehicle'; id: string } | null;

  let activeTrack = $state<TrackTarget>(null);

  // HUD Dynamic State
  let hudBuilding = $state<{
    name: string;
    category: string;
    status: number;
    up: boolean;
    millis: number;
    url: string;
    busynessText: string;
    busynessColor: string;
    queueCount: number;
    hostInfo?: { load: string; mem: string; disk: string };
  } | null>(null);

  let hudVehicle = $state<{
    id: string;
    typeLabel: string;
    route: string;
    laneLabel: string;
    passengers: number;
    speedKmh: number;
    requestStatus: string;
  } | null>(null);

  let hudCoords = $state<{ x: number; y: number } | null>(null);

  let renderer: THREE.WebGLRenderer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let raf = 0;
  let running = false;

  // Camera: Grand Panoramic Perspective
  const PANORAMA_POS = new THREE.Vector3(0, 52, 64);
  const PANORAMA_LOOK = new THREE.Vector3(0, 0, 0);

  let camCurrentPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camTargetPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camCurrentLook = new THREE.Vector3().copy(PANORAMA_LOOK);
  let camTargetLook = new THREE.Vector3().copy(PANORAMA_LOOK);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitAngleY = 0;
  let orbitAngleX = 0.68;
  let orbitDistance = 82;

  // Key Lighting
  let sunLight: THREE.DirectionalLight | null = null;
  let skyFillLight: THREE.DirectionalLight | null = null;
  let ambientLight: THREE.AmbientLight | null = null;
  let streetlightPools: THREE.Mesh[] = [];

  // Interaction & Textures
  let interactiveObjects: THREE.Object3D[] = [];
  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2(-999, -999);
  let generatedTextures: THREE.Texture[] = [];

  // Theme Palettes
  let COLOR_OK = new THREE.Color('#1f7a4d');
  let COLOR_ACCENT = new THREE.Color('#b23a1a');
  let COLOR_DANGER = new THREE.Color('#a5271f');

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
        ? new THREE.Color('#0a0c10')
        : cssColor('--canvas', isDocDark ? '#111317' : '#e6ebf2'),
      ground: isNightOps ? 0x0f1216 : isDocDark ? 0x15181e : 0xd2d8e2,
      roadAsphalt: isNightOps ? 0x121418 : isDocDark ? 0x181a20 : 0x2b2e35,
      roadMarking: 0xf4f1ea,
      safetyYellow: 0xf59e0b,
      concreteBarrier: isNightOps ? 0x22262e : 0x8c94a0,
      buildingWall: isNightOps ? 0x16181f : isDocDark ? 0x1f232b : 0xedf0f5,
      buildingGlass: isNightOps ? 0x1e3a5f : 0x38bdf8
    };
  }

  // =========================================================================
  // Beltway Ring Road Mathematical Curve & Coordinates
  // =========================================================================
  //
  // Grand Stadium Oval:
  // Rx = 36.0, Rz = 25.0
  // Parametric equation: x(t) = Rx * cos(t), z(t) = Rz * sin(t) for t in [0, 2*PI]

  const RING_RX = 36.0;
  const RING_RZ = 25.0;

  function getRingPoint(t: number, radiusOffset = 0): THREE.Vector3 {
    const rx = RING_RX + radiusOffset;
    const rz = RING_RZ + radiusOffset;
    return new THREE.Vector3(rx * Math.cos(t), 0, rz * Math.sin(t));
  }

  function getRingTangent(t: number): THREE.Vector3 {
    // dx/dt = -Rx * sin(t), dz/dt = Rz * cos(t)
    const tx = -RING_RX * Math.sin(t);
    const tz = RING_RZ * Math.cos(t);
    return new THREE.Vector3(tx, 0, tz).normalize();
  }

  function getRingNormal(t: number): THREE.Vector3 {
    const tan = getRingTangent(t);
    return new THREE.Vector3(-tan.z, 0, tan.x);
  }

  // =========================================================================
  // Building Landmarks & Scattered Districts
  // =========================================================================

  type DistrictSpec = {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra';
    url: string;
    angle: number; // position around beltway ring
    pos: THREE.Vector3;
    dropoffPos: THREE.Vector3;
    style:
      | 'central_spire'
      | 'stepped_finance'
      | 'brutalist_data'
      | 'cylindrical_cloud'
      | 'media_cantilever'
      | 'tech_pavilion';
  };

  type BuildingNode = {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra';
    url: string;
    up: boolean;
    millis: number;
    status: number;
    pos: THREE.Vector3;
    dropoffPos: THREE.Vector3;
    group: THREE.Group;
    busynessScore: number;
    crowdGroup: THREE.Group;
    steamMeshes: THREE.Mesh[];
    fanMesh?: THREE.Mesh;
    statusLed: THREE.Mesh;
  };

  let buildings: BuildingNode[] = [];

  // =========================================================================
  // Vehicles Fleet (Aerodynamic EV Bus, Modern Taxi, Sedan, Courier Scooter)
  // =========================================================================

  type VehicleType = 'bus' | 'taxi' | 'car' | 'bike';

  type VehicleEntity = {
    id: string;
    type: VehicleType;
    typeLabel: string;
    group: THREE.Group;
    bodyMesh: THREE.Mesh;
    wheels: THREE.Mesh[];
    turnLeftLights: THREE.Mesh[];
    turnRightLights: THREE.Mesh[];
    state: 'cruising_express' | 'merging_exit' | 'at_dropoff' | 'merging_entry';
    t: number; // beltway parametric progress (0 to 2*PI)
    laneOffset: number; // current radial offset
    targetLaneOffset: number;
    targetDistrictIdx: number;
    speed: number;
    baseSpeed: number;
    timer: number;
    passengers: number;
    yaw: number;
  };

  let vehicles: VehicleEntity[] = [];

  // =========================================================================
  // Scene Building
  // =========================================================================

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 65 : 90, isNightOps ? 210 : 260);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 480;

    camera = new THREE.PerspectiveCamera(34, w / h, 0.1, 450);
    resetToPanorama();

    renderer = new THREE.WebGLRenderer({
      canvas: canvasEl,
      antialias: true,
      powerPreference: 'high-performance'
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.5));
    renderer.setSize(w, h, false);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;

    // Architectural Key Sunlight
    sunLight = new THREE.DirectionalLight(0xfffaed, 2.4);
    sunLight.position.set(45, 65, 45);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 10;
    sunLight.shadow.camera.far = 180;
    sunLight.shadow.camera.left = -55;
    sunLight.shadow.camera.right = 55;
    sunLight.shadow.camera.top = 55;
    sunLight.shadow.camera.bottom = -55;
    sunLight.shadow.bias = -0.0004;
    scene.add(sunLight);

    skyFillLight = new THREE.DirectionalLight(0xdce7f5, 0.75);
    skyFillLight.position.set(-35, 35, -30);
    scene.add(skyFillLight);

    ambientLight = new THREE.AmbientLight(0xffffff, 0.45);
    scene.add(ambientLight);

    buildMetropolitanLandscape();
    buildGrandCurvedBeltway();
    buildScatteredArchitecturalDistricts();
    spawnAerodynamicTransitFleet();

    applyLightingMode();
  }

  /**
   * Expansive Metropolitan Terrain Ground & Water Canal.
   */
  function buildMetropolitanLandscape() {
    if (!scene) return;
    const { ground } = themeInfo();

    // 1. Grand Ground Plane (110 x 90)
    const groundGeo = new THREE.PlaneGeometry(120, 100);
    const groundMat = new THREE.MeshStandardMaterial({
      color: ground,
      roughness: 0.9,
      metalness: 0.1
    });
    const groundMesh = new THREE.Mesh(groundGeo, groundMat);
    groundMesh.rotation.x = -Math.PI / 2;
    groundMesh.position.y = -0.02;
    groundMesh.receiveShadow = true;
    scene.add(groundMesh);

    // 2. Scenic Urban Waterway / Reflection Canal running south of the central island
    const waterGeo = new THREE.PlaneGeometry(105, 8.5);
    const waterMat = new THREE.MeshStandardMaterial({
      color: isNightOps ? 0x051329 : 0x0f2b48,
      roughness: 0.1,
      metalness: 0.9
    });
    const waterMesh = new THREE.Mesh(waterGeo, waterMat);
    waterMesh.rotation.x = -Math.PI / 2;
    waterMesh.position.set(0, -0.015, 34);
    waterMesh.receiveShadow = true;
    scene.add(waterMesh);
  }

  /**
   * Continuous Curving Ring Beltway with Dual-Carriageway Asphalt & Guardrails.
   */
  function buildGrandCurvedBeltway() {
    if (!scene) return;
    streetlightPools = [];
    const { roadAsphalt, concreteBarrier, roadMarking, safetyYellow } = themeInfo();

    const roadMat = new THREE.MeshStandardMaterial({
      color: roadAsphalt,
      roughness: 0.82,
      metalness: 0.18
    });
    const barrierMat = new THREE.MeshStandardMaterial({
      color: concreteBarrier,
      roughness: 0.75,
      metalness: 0.25
    });
    const markMat = new THREE.MeshBasicMaterial({ color: roadMarking });
    const yellowMat = new THREE.MeshBasicMaterial({ color: safetyYellow });

    // Generate Curving Asphalt Strip (64 segments around loop)
    const segments = 72;
    const roadWidth = 9.2; // 4 full lanes (2 inner express, 2 outer drop-off)
    const halfW = roadWidth / 2;

    const vertices: number[] = [];
    const uvs: number[] = [];
    const indices: number[] = [];

    for (let i = 0; i <= segments; i++) {
      const t = (i / segments) * Math.PI * 2;
      const center = getRingPoint(t);
      const norm = getRingNormal(t);

      const inner = center.clone().addScaledVector(norm, -halfW);
      const outer = center.clone().addScaledVector(norm, halfW);

      vertices.push(inner.x, 0.01, inner.z);
      vertices.push(outer.x, 0.01, outer.z);

      const u = i / segments;
      uvs.push(0, u * 20);
      uvs.push(1, u * 20);

      if (i < segments) {
        const idx = i * 2;
        indices.push(idx, idx + 1, idx + 2);
        indices.push(idx + 1, idx + 3, idx + 2);
      }
    }

    const roadGeo = new THREE.BufferGeometry();
    roadGeo.setAttribute('position', new THREE.Float32BufferAttribute(vertices, 3));
    roadGeo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
    roadGeo.setIndex(indices);
    roadGeo.computeVertexNormals();

    const ringRoadMesh = new THREE.Mesh(roadGeo, roadMat);
    ringRoadMesh.receiveShadow = true;
    scene.add(ringRoadMesh);

    // Concrete Jersey Barrier along inner median
    const barrierPts: THREE.Vector3[] = [];
    for (let i = 0; i <= segments; i++) {
      const t = (i / segments) * Math.PI * 2;
      barrierPts.push(getRingPoint(t, 0));
    }
    const barrierCurve = new THREE.CatmullRomCurve3(barrierPts, true);
    const barrierGeo = new THREE.TubeGeometry(barrierCurve, segments, 0.18, 6, true);
    const barrierMesh = new THREE.Mesh(barrierGeo, barrierMat);
    barrierMesh.position.y = 0.18;
    barrierMesh.castShadow = true;
    scene.add(barrierMesh);

    // Curved Lane Markings & Highway Gantries
    for (let i = 0; i < segments; i += 2) {
      const t = (i / segments) * Math.PI * 2;
      const norm = getRingNormal(t);

      // Dash white lane divider between express & slow lane (radius offset +2.2)
      const dashPt = getRingPoint(t, 2.2);
      const dash = new THREE.Mesh(new THREE.PlaneGeometry(1.6, 0.14), markMat);
      dash.rotation.x = -Math.PI / 2;
      dash.rotation.z = Math.atan2(norm.z, norm.x) + Math.PI / 2;
      dash.position.set(dashPt.x, 0.016, dashPt.z);
      scene.add(dash);

      // Solid yellow edge line (radius offset +4.4)
      const yellowPt = getRingPoint(t, 4.4);
      const edgeLine = new THREE.Mesh(new THREE.PlaneGeometry(1.8, 0.12), yellowMat);
      edgeLine.rotation.x = -Math.PI / 2;
      edgeLine.rotation.z = Math.atan2(norm.z, norm.x) + Math.PI / 2;
      edgeLine.position.set(yellowPt.x, 0.016, yellowPt.z);
      scene.add(edgeLine);
    }

    // Modern Curved Highway Light Masts spaced along beltway
    const poleMat = new THREE.MeshStandardMaterial({
      color: 0x333842,
      metalness: 0.85,
      roughness: 0.3
    });
    const lampMat = new THREE.MeshBasicMaterial({ color: 0xfffaed });

    for (let i = 0; i < segments; i += 6) {
      const t = (i / segments) * Math.PI * 2;
      const mastPos = getRingPoint(t, 0);
      const norm = getRingNormal(t);

      const mastGroup = new THREE.Group();
      mastGroup.position.set(mastPos.x, 0, mastPos.z);

      const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.1, 5.2, 8), poleMat);
      pole.position.y = 2.6;
      mastGroup.add(pole);

      // Double cantilever curved arms
      [-1, 1].forEach((dir) => {
        const arm = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.06, 1.4), poleMat);
        arm.position.set(norm.x * dir * 0.7, 5.1, norm.z * dir * 0.7);
        arm.rotation.y = Math.atan2(norm.x, norm.z);
        mastGroup.add(arm);

        const fixture = new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.06, 0.18), poleMat);
        fixture.position.set(norm.x * dir * 1.35, 5.05, norm.z * dir * 1.35);
        mastGroup.add(fixture);

        const lens = new THREE.Mesh(new THREE.PlaneGeometry(0.24, 0.14), lampMat);
        lens.rotation.x = Math.PI / 2;
        lens.position.set(norm.x * dir * 1.35, 5.01, norm.z * dir * 1.35);
        mastGroup.add(lens);

        const pool = new THREE.Mesh(
          new THREE.CircleGeometry(3.2, 16),
          new THREE.MeshBasicMaterial({
            color: 0xfffaed,
            transparent: true,
            opacity: isNightOps ? 0.22 : 0.05,
            depthWrite: false
          })
        );
        pool.rotation.x = -Math.PI / 2;
        pool.position.set(norm.x * dir * 2.8, 0.015, norm.z * dir * 2.8);
        mastGroup.add(pool);
        streetlightPools.push(pool);
      });

      scene.add(mastGroup);
    }
  }

  // =========================================================================
  // Hyperrealistic Architectural Districts (6 Scattered Landmarks)
  // =========================================================================

  function buildScatteredArchitecturalDistricts() {
    if (!scene) return;
    buildings = [];
    interactiveObjects = [];

    // District Specifications scattered around the beltway
    const districtSpecs: DistrictSpec[] = [
      {
        id: 'b-hq',
        name: 'CENTRAL GATEWAY HQ',
        category: 'hq',
        url: 'https://fond.internal/gateway',
        angle: 0,
        pos: new THREE.Vector3(0, 0, 0),
        dropoffPos: new THREE.Vector3(0, 0, 8.5),
        style: 'central_spire'
      },
      {
        id: 'b-fin',
        name: services[0]?.name || 'QOUVER FINANCIAL CORE',
        category: 'api',
        url: services[0]?.url || 'https://qouver.com',
        angle: Math.PI * 0.35,
        pos: new THREE.Vector3(26, 0, 24),
        dropoffPos: new THREE.Vector3(22, 0, 18),
        style: 'stepped_finance'
      },
      {
        id: 'b-data',
        name: services[1]?.name || 'SDS SECURE DATA BUNKERS',
        category: 'api',
        url: services[1]?.url || 'https://api.qouver.com/sds',
        angle: Math.PI * 0.72,
        pos: new THREE.Vector3(-28, 0, 20),
        dropoffPos: new THREE.Vector3(-23, 0, 16),
        style: 'brutalist_data'
      },
      {
        id: 'b-cloud',
        name: services[2]?.name || 'KRAN CLOUD SPIRE',
        category: 'web',
        url: services[2]?.url || 'https://kran.qouver.com',
        angle: Math.PI * 1.05,
        pos: new THREE.Vector3(-32, 0, -8),
        dropoffPos: new THREE.Vector3(-26, 0, -6),
        style: 'cylindrical_cloud'
      },
      {
        id: 'b-media',
        name: services[3]?.name || 'SKYWARD CREATIVE LAB',
        category: 'api',
        url: services[3]?.url || 'https://api.qouver.com/skyward',
        angle: Math.PI * 1.48,
        pos: new THREE.Vector3(-4, 0, -32),
        dropoffPos: new THREE.Vector3(-3, 0, -25),
        style: 'media_cantilever'
      },
      {
        id: 'b-micro',
        name: services[4]?.name || 'MAJADU INTERMODAL DEPOT',
        category: 'infra',
        url: services[4]?.url || 'https://api.qouver.com/majadu',
        angle: Math.PI * 1.82,
        pos: new THREE.Vector3(28, 0, -18),
        dropoffPos: new THREE.Vector3(24, 0, -14),
        style: 'tech_pavilion'
      }
    ];

    districtSpecs.forEach((spec, idx) => {
      buildDistrictLandmark(spec, idx);
    });
  }

  /**
   * Landmark Builder: Generates distinct architectural skyscrapers per district.
   */
  function buildDistrictLandmark(spec: DistrictSpec, idx: number) {
    const group = new THREE.Group();
    group.position.copy(spec.pos);

    const sService = services[idx - 1]; // idx 0 is HQ
    const isUp = idx === 0 ? true : sService ? sService.up !== false : true;
    const millis = idx === 0 ? Math.round((host?.load1 || 0.4) * 25) : sService?.millis || 60;
    const busynessScore = !isUp ? 1.0 : Math.min(1.0, Math.max(0.15, millis / 240));

    const { dark } = themeInfo();
    const glassColor = isUp ? (dark ? 0x38bdf8 : 0x0284c7) : 0xef4444;
    const glassMat = new THREE.MeshStandardMaterial({
      color: glassColor,
      roughness: 0.12,
      metalness: 0.88
    });
    const steelMat = new THREE.MeshStandardMaterial({
      color: dark ? 0x242831 : 0xd8dde4,
      metalness: 0.8,
      roughness: 0.3
    });
    const stoneMat = new THREE.MeshStandardMaterial({
      color: dark ? 0x181a20 : 0xe8ecf2,
      roughness: 0.5,
      metalness: 0.4
    });

    let mainHeroMesh: THREE.Mesh;
    let bHeight = 12.0;
    const steamMeshes: THREE.Mesh[] = [];
    let fanMesh: THREE.Mesh | undefined;

    if (spec.style === 'central_spire') {
      // 1. CENTRAL GATEWAY HQ: Twin-Tower with Skybridge & Telecom Spire
      bHeight = 16.5;
      const tower1 = new THREE.Mesh(new THREE.BoxGeometry(4.8, 16.0, 3.8), stoneMat);
      tower1.position.set(-2.8, 8.0, 0);
      tower1.castShadow = true;
      tower1.receiveShadow = true;
      group.add(tower1);

      const tower2 = new THREE.Mesh(new THREE.BoxGeometry(4.2, 13.5, 3.8), stoneMat);
      tower2.position.set(2.8, 6.75, 0);
      tower2.castShadow = true;
      tower2.receiveShadow = true;
      group.add(tower2);

      // Glass Curtain Facade Wall
      const facadeGlass = new THREE.Mesh(new THREE.PlaneGeometry(4.2, 14.5), glassMat);
      facadeGlass.position.set(-2.8, 8.0, 1.92);
      group.add(facadeGlass);

      // Skybridge at Floor 14 connecting twin towers
      const skybridge = new THREE.Mesh(new THREE.BoxGeometry(2.4, 1.8, 2.2), glassMat);
      skybridge.position.set(0, 10.5, 0);
      group.add(skybridge);

      // Telecom Communications Spire
      const spire = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.18, 5.8, 8), steelMat);
      spire.position.set(-2.8, 18.9, 0);
      group.add(spire);

      mainHeroMesh = tower1;
    } else if (spec.style === 'stepped_finance') {
      // 2. FINANCIAL CORE: Stepped Skyscraper with Bronze Glass & Digital Ticker
      bHeight = 14.0;
      const basePodium = new THREE.Mesh(new THREE.BoxGeometry(6.4, 4.0, 5.4), stoneMat);
      basePodium.position.y = 2.0;
      basePodium.castShadow = true;
      group.add(basePodium);

      const midTier = new THREE.Mesh(new THREE.BoxGeometry(4.8, 5.5, 4.2), glassMat);
      midTier.position.y = 6.75;
      midTier.castShadow = true;
      group.add(midTier);

      const topCrown = new THREE.Mesh(new THREE.BoxGeometry(3.4, 4.5, 3.2), glassMat);
      topCrown.position.y = 11.75;
      topCrown.castShadow = true;
      group.add(topCrown);

      mainHeroMesh = basePodium;
    } else if (spec.style === 'brutalist_data') {
      // 3. SECURE DATA BUNKERS: Brutalist Granite Fortress with 4 Rooftop Chillers
      bHeight = 9.5;
      const bunker = new THREE.Mesh(new THREE.BoxGeometry(7.2, 9.0, 6.4), stoneMat);
      bunker.position.y = 4.5;
      bunker.castShadow = true;
      group.add(bunker);

      // Vertical security louvers
      for (let lx = -2.8; lx <= 2.8; lx += 1.4) {
        const louver = new THREE.Mesh(new THREE.BoxGeometry(0.12, 8.5, 0.45), steelMat);
        louver.position.set(lx, 4.5, 3.25);
        group.add(louver);
      }

      // Rooftop Cooling Banks
      const fanHousing = new THREE.Mesh(new THREE.CylinderGeometry(0.65, 0.65, 0.4, 12), steelMat);
      fanHousing.position.set(-1.8, 9.2, -1.2);
      group.add(fanHousing);

      fanMesh = new THREE.Mesh(new THREE.BoxGeometry(1.05, 0.05, 0.2), steelMat);
      fanMesh.position.set(-1.8, 9.45, -1.2);
      group.add(fanMesh);

      mainHeroMesh = bunker;
    } else if (spec.style === 'cylindrical_cloud') {
      // 4. CLOUD SPIRE: Cylindrical Neo-Futuristic Tower with Observation Ring
      bHeight = 15.5;
      const cylinderTower = new THREE.Mesh(
        new THREE.CylinderGeometry(2.4, 2.8, 14.0, 24),
        glassMat
      );
      cylinderTower.position.y = 7.0;
      cylinderTower.castShadow = true;
      group.add(cylinderTower);

      // Double-height observation ring
      const obsRing = new THREE.Mesh(new THREE.TorusGeometry(3.2, 0.45, 8, 24), steelMat);
      obsRing.rotation.x = Math.PI / 2;
      obsRing.position.y = 11.5;
      group.add(obsRing);

      mainHeroMesh = cylinderTower;
    } else if (spec.style === 'media_cantilever') {
      // 5. MEDIA LAB: Cantilevered Angular Tower with Helipad
      bHeight = 11.5;
      const baseBlock = new THREE.Mesh(new THREE.BoxGeometry(4.8, 6.0, 4.8), stoneMat);
      baseBlock.position.y = 3.0;
      baseBlock.castShadow = true;
      group.add(baseBlock);

      const cantilever = new THREE.Mesh(new THREE.BoxGeometry(5.8, 5.0, 5.2), glassMat);
      cantilever.position.set(0.8, 8.5, 0);
      cantilever.castShadow = true;
      group.add(cantilever);

      // Helipad on roof with 'H' marking
      const helipad = new THREE.Mesh(new THREE.BoxGeometry(3.6, 0.12, 3.6), steelMat);
      helipad.position.set(0.8, 11.06, 0);
      group.add(helipad);

      mainHeroMesh = baseBlock;
    } else {
      // 6. TECH PAVILION: Modern Folded-Plate Atrium Campus
      bHeight = 8.5;
      const pavilion = new THREE.Mesh(new THREE.BoxGeometry(6.8, 4.2, 5.8), glassMat);
      pavilion.position.y = 2.1;
      pavilion.castShadow = true;
      group.add(pavilion);

      const roofCanopy = new THREE.Mesh(new THREE.ConeGeometry(4.8, 2.2, 4), steelMat);
      roofCanopy.rotation.y = Math.PI / 4;
      roofCanopy.position.y = 5.2;
      group.add(roofCanopy);

      mainHeroMesh = pavilion;
    }

    mainHeroMesh.userData = { isBuilding: true, id: spec.id, name: spec.name };
    interactiveObjects.push(mainHeroMesh);

    // Aviation Alert Strobe on Spire/Roof
    const beaconColor = isUp ? (busynessScore > 0.7 ? 0xf59e0b : 0x22c55e) : 0xef4444;
    const statusLed = new THREE.Mesh(
      new THREE.SphereGeometry(0.18, 8, 8),
      new THREE.MeshStandardMaterial({
        color: beaconColor,
        emissive: beaconColor,
        emissiveIntensity: 1.8
      })
    );
    statusLed.position.set(0, bHeight + 0.6, 0);
    group.add(statusLed);

    // Glowing Digital Billboard with Service Name & Real-Time Status
    const subLabel = isUp
      ? `${millis}ms • ${busynessScore > 0.7 ? 'HEAVY LOAD' : 'NORMAL'}`
      : 'OFFLINE';
    const billboard = makeArchitecturalBillboard(
      spec.name.toUpperCase(),
      isUp ? (busynessScore > 0.7 ? '#f59e0b' : '#22c55e') : '#ef4444',
      subLabel
    );
    billboard.position.set(0, bHeight + 1.2, 1.8);
    group.add(billboard);

    // Entrance Portico / Drop-Off Canopy with Bollards
    const portico = new THREE.Mesh(new THREE.BoxGeometry(5.2, 0.22, 2.6), steelMat);
    portico.position.set(0, 1.6, 3.4);
    group.add(portico);

    // HVAC Data Steam Exhaust (billows dynamically based on busyness / chaos)
    const steamMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.12 + busynessScore * 0.18,
      depthWrite: false
    });
    const steamCount = Math.round(2 + busynessScore * 4);
    for (let st = 0; st < steamCount; st++) {
      const sMesh = new THREE.Mesh(new THREE.SphereGeometry(0.45 + st * 0.1, 8, 6), steamMat);
      sMesh.position.set(-1.2 + (Math.random() - 0.5) * 1.2, bHeight + 0.6 + st * 0.45, -0.8);
      group.add(sMesh);
      steamMeshes.push(sMesh);
    }

    // Pedestrian Passenger Crowd at Lobby (grows larger during high-load traffic)
    const crowdGroup = new THREE.Group();
    crowdGroup.position.set(0, 0.14, 3.8);
    const crowdCount = Math.round(3 + busynessScore * 12);
    populateArchitecturalPedestrians(crowdGroup, crowdCount);
    group.add(crowdGroup);

    scene?.add(group);

    buildings.push({
      id: spec.id,
      name: spec.name,
      category: spec.category,
      url: spec.url,
      up: isUp,
      millis,
      status: idx === 0 ? 200 : sService?.status || 200,
      pos: spec.pos,
      dropoffPos: spec.dropoffPos,
      group,
      busynessScore,
      crowdGroup,
      steamMeshes,
      fanMesh,
      statusLed
    });
  }

  /**
   * Procedural Canvas Texture for Glowing District Billboards.
   */
  function makeArchitecturalBillboard(title: string, colorHex: string, sub: string): THREE.Mesh {
    const cv = document.createElement('canvas');
    cv.width = 512;
    cv.height = 128;
    const ctx = cv.getContext('2d')!;

    ctx.fillStyle = '#0a0e17';
    ctx.fillRect(0, 0, 512, 128);

    ctx.lineWidth = 6;
    ctx.strokeStyle = colorHex;
    ctx.strokeRect(4, 4, 504, 120);

    ctx.fillStyle = colorHex;
    ctx.font = 'bold 32px monospace';
    ctx.textAlign = 'center';
    ctx.fillText(title, 256, 50);

    ctx.fillStyle = '#f1f5f9';
    ctx.font = '20px sans-serif';
    ctx.fillText(sub, 256, 96);

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);

    const geo = new THREE.PlaneGeometry(4.2, 1.05);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.DoubleSide });
    return new THREE.Mesh(geo, mat);
  }

  function populateArchitecturalPedestrians(group: THREE.Group, count: number) {
    const colors = [0x38bdf8, 0xf59e0b, 0x10b981, 0xef4444, 0x8b5cf6, 0xec4899];
    for (let i = 0; i < count; i++) {
      const pMat = new THREE.MeshStandardMaterial({
        color: colors[i % colors.length],
        roughness: 0.5
      });
      const ped = new THREE.Group();
      const body = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.08, 0.45, 6), pMat);
      body.position.y = 0.25;
      ped.add(body);
      const head = new THREE.Mesh(
        new THREE.SphereGeometry(0.08, 6, 6),
        new THREE.MeshStandardMaterial({ color: 0xffdbac, roughness: 0.8 })
      );
      head.position.y = 0.55;
      ped.add(head);

      ped.position.set((Math.random() - 0.5) * 3.6, 0, (Math.random() - 0.5) * 1.4);
      group.add(ped);
    }
  }

  // =========================================================================
  // Aerodynamic Vehicle Fleet (EV Bus, Taxis, Sedans, Scooters)
  // =========================================================================

  function spawnAerodynamicTransitFleet() {
    if (!scene) return;
    vehicles = [];

    const fleetRoster: { type: VehicleType; baseSpeed: number; count: number }[] = [
      { type: 'bus', baseSpeed: 0.38, count: 2 },
      { type: 'taxi', baseSpeed: 0.62, count: 3 },
      { type: 'car', baseSpeed: 0.55, count: 3 },
      { type: 'bike', baseSpeed: 0.72, count: 3 }
    ];

    let vehIdx = 0;
    fleetRoster.forEach((spec) => {
      for (let i = 0; i < spec.count; i++) {
        const startT = (vehIdx / 11) * Math.PI * 2;
        const targetDistIdx = (vehIdx % 5) + 1; // 1 to 5 (outer districts)
        const veh = createAerodynamicVehicle(
          spec.type,
          `VEH-${vehIdx + 1}`,
          spec.baseSpeed,
          targetDistIdx,
          startT
        );
        vehicles.push(veh);
        vehIdx++;
      }
    });
  }

  function createAerodynamicVehicle(
    type: VehicleType,
    id: string,
    baseSpeed: number,
    targetDistrictIdx: number,
    startT: number
  ): VehicleEntity {
    const group = new THREE.Group();
    const wheels: THREE.Mesh[] = [];
    const turnLeftLights: THREE.Mesh[] = [];
    const turnRightLights: THREE.Mesh[] = [];

    let typeLabel = '';
    let passengers = 1;
    let bodyMesh: THREE.Mesh;

    const tireMat = new THREE.MeshStandardMaterial({ color: 0x14161a, roughness: 0.9 });
    const alloyMat = new THREE.MeshStandardMaterial({
      color: 0xd4d4d8,
      metalness: 0.9,
      roughness: 0.2
    });
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x38bdf8,
      roughness: 0.1,
      metalness: 0.9
    });
    const hlMat = new THREE.MeshStandardMaterial({
      color: 0xfffaed,
      emissive: 0xfffaed,
      emissiveIntensity: 1.5
    });
    const tlMat = new THREE.MeshStandardMaterial({
      color: 0xef4444,
      emissive: 0xef4444,
      emissiveIntensity: 1.4
    });
    const turnMat = new THREE.MeshStandardMaterial({
      color: 0xf59e0b,
      emissive: 0xf59e0b,
      emissiveIntensity: 0.2
    });

    function makeWheel(radius: number, width: number): THREE.Mesh {
      const tire = new THREE.Mesh(new THREE.CylinderGeometry(radius, radius, width, 12), tireMat);
      tire.rotation.z = Math.PI / 2;
      const rim = new THREE.Mesh(
        new THREE.CylinderGeometry(radius * 0.55, radius * 0.55, width + 0.01, 8),
        alloyMat
      );
      rim.rotation.z = Math.PI / 2;
      tire.add(rim);
      return tire;
    }

    if (type === 'bus') {
      typeLabel = 'AERODYNAMIC EV TRANSIT BUS';
      passengers = Math.round(22 + Math.random() * 20);

      const busMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7,
        metalness: 0.5,
        roughness: 0.3
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.4, 1.35, 4.8), busMat);
      bodyMesh.position.y = 0.82;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      // Panoramic tinted glass windows
      const windows = new THREE.Mesh(new THREE.BoxGeometry(1.42, 0.42, 4.2), glassMat);
      windows.position.y = 1.1;
      group.add(windows);

      // Roof battery shroud
      const roofPod = new THREE.Mesh(new THREE.BoxGeometry(1.1, 0.22, 2.6), alloyMat);
      roofPod.position.y = 1.6;
      group.add(roofPod);

      // 4 Heavy alloy wheels
      [
        { x: -0.65, z: 1.4 },
        { x: 0.65, z: 1.4 },
        { x: -0.65, z: -1.4 },
        { x: 0.65, z: -1.4 }
      ].forEach((wp) => {
        const w = makeWheel(0.32, 0.18);
        w.position.set(wp.x, 0.32, wp.z);
        group.add(w);
        wheels.push(w);
      });

      // LED Headlights & Taillights
      [-0.45, 0.45].forEach((hx) => {
        const hl = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.08, 0.04), hlMat);
        hl.position.set(hx, 0.48, -2.42);
        group.add(hl);
        const tl = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.1, 0.04), tlMat);
        tl.position.set(hx, 0.62, 2.42);
        group.add(tl);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.04), turnMat);
      slL.position.set(-0.62, 0.48, -2.42);
      group.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.04), turnMat);
      slR.position.set(0.62, 0.48, -2.42);
      group.add(slR);
      turnRightLights.push(slR);
    } else if (type === 'taxi') {
      typeLabel = 'METROPOLITAN HYBRID TAXI';
      passengers = Math.round(1 + Math.random() * 3);

      const taxiMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7,
        metalness: 0.6,
        roughness: 0.25
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.1, 0.52, 2.4), taxiMat);
      bodyMesh.position.y = 0.42;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      const cabin = new THREE.Mesh(new THREE.BoxGeometry(0.95, 0.38, 1.2), glassMat);
      cabin.position.set(0, 0.78, -0.1);
      group.add(cabin);

      const taxiSign = new THREE.Mesh(
        new THREE.BoxGeometry(0.35, 0.1, 0.12),
        new THREE.MeshBasicMaterial({ color: 0xf59e0b })
      );
      taxiSign.position.set(0, 1.05, -0.1);
      group.add(taxiSign);

      [
        { x: -0.52, z: 0.75 },
        { x: 0.52, z: 0.75 },
        { x: -0.52, z: -0.75 },
        { x: 0.52, z: -0.75 }
      ].forEach((wp) => {
        const w = makeWheel(0.22, 0.12);
        w.position.set(wp.x, 0.22, wp.z);
        group.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slL.position.set(-0.48, 0.38, -1.22);
      group.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slR.position.set(0.48, 0.38, -1.22);
      group.add(slR);
      turnRightLights.push(slR);
    } else if (type === 'car') {
      typeLabel = 'EXECUTIVE SEDAN';
      passengers = Math.round(1 + Math.random() * 4);

      const colors = [0x111317, 0xf1f5f9, 0xb23a1a, 0x334155];
      const carMat = new THREE.MeshStandardMaterial({
        color: colors[Math.floor(Math.random() * colors.length)],
        metalness: 0.75,
        roughness: 0.22
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.15, 0.52, 2.5), carMat);
      bodyMesh.position.y = 0.42;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      const cabin = new THREE.Mesh(new THREE.BoxGeometry(1.0, 0.42, 1.3), glassMat);
      cabin.position.set(0, 0.8, -0.15);
      group.add(cabin);

      [
        { x: -0.54, z: 0.78 },
        { x: 0.54, z: 0.78 },
        { x: -0.54, z: -0.78 },
        { x: 0.54, z: -0.78 }
      ].forEach((wp) => {
        const w = makeWheel(0.24, 0.12);
        w.position.set(wp.x, 0.24, wp.z);
        group.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slL.position.set(-0.5, 0.38, -1.27);
      group.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slR.position.set(0.5, 0.38, -1.27);
      group.add(slR);
      turnRightLights.push(slR);
    } else {
      typeLabel = 'URBAN COURIER SCOOTER';
      passengers = 1;

      bodyMesh = new THREE.Mesh(
        new THREE.BoxGeometry(0.32, 0.35, 1.25),
        new THREE.MeshStandardMaterial({ color: 0x14161a, roughness: 0.4 })
      );
      bodyMesh.position.y = 0.35;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      // Courier Rider in Green Safety Gear
      const rider = new THREE.Mesh(
        new THREE.BoxGeometry(0.32, 0.38, 0.28),
        new THREE.MeshStandardMaterial({ color: 0x16a34a })
      );
      rider.position.set(0, 0.65, 0.1);
      group.add(rider);

      const helmet = new THREE.Mesh(
        new THREE.SphereGeometry(0.14, 8, 8),
        new THREE.MeshStandardMaterial({ color: 0x22c55e, roughness: 0.3 })
      );
      helmet.position.set(0, 0.95, 0.1);
      group.add(helmet);

      [-0.45, 0.45].forEach((wz) => {
        const w = makeWheel(0.24, 0.08);
        w.position.set(0, 0.24, wz);
        group.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.04), turnMat);
      slL.position.set(-0.16, 0.55, -0.58);
      group.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.04), turnMat);
      slR.position.set(0.16, 0.55, -0.58);
      group.add(slR);
      turnRightLights.push(slR);
    }

    interactiveObjects.push(bodyMesh);

    // Initial beltway coordinates
    const initialPos = getRingPoint(startT, 1.4); // starting in express passing lane
    group.position.copy(initialPos);
    scene!.add(group);

    return {
      id,
      type,
      typeLabel,
      group,
      bodyMesh,
      wheels,
      turnLeftLights,
      turnRightLights,
      state: 'cruising_express',
      t: startT,
      laneOffset: 1.4,
      targetLaneOffset: 1.4,
      targetDistrictIdx,
      speed: baseSpeed,
      baseSpeed,
      timer: 0,
      passengers,
      yaw: 0
    };
  }

  // =========================================================================
  // Game & Traffic Loop (Curving Beltway Physics & Dynamic Queuing)
  // =========================================================================

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;
    const dt = 0.016;

    // 1. Camera Chase / Focus
    if (activeTrack && activeTrack.type === 'vehicle') {
      const v = vehicles.find((x) => x.id === activeTrack?.id);
      if (v) {
        camTargetLook.copy(v.group.position).add(new THREE.Vector3(0, 1.2, 0));
        camTargetPos.set(
          v.group.position.x - Math.sin(v.yaw) * 8.5,
          v.group.position.y + 5.5,
          v.group.position.z - Math.cos(v.yaw) * 8.5
        );
      }
    }

    const camLerp = isDragging ? 0.35 : 0.07;
    camCurrentPos.lerp(camTargetPos, camLerp);
    camCurrentLook.lerp(camTargetLook, camLerp);
    camera.position.copy(camCurrentPos);
    camera.lookAt(camCurrentLook);

    // 2. District Animations: Fans, Steam, Beacons
    buildings.forEach((b) => {
      if (b.fanMesh) b.fanMesh.rotation.y += 0.08 + b.busynessScore * 0.3;
      b.steamMeshes.forEach((st, i) => {
        const pulse = Math.sin(now * (2.5 + b.busynessScore * 3.0) + i) * 0.16;
        st.scale.set(1.0 + pulse, 1.0 + pulse, 1.0 + pulse);
      });
      if (b.statusLed) {
        const rate = b.busynessScore > 0.8 ? 12.0 : 3.0;
        const ledInt = Math.sin(now * rate) > 0 ? 2.0 : 0.4;
        (b.statusLed.material as THREE.MeshStandardMaterial).emissiveIntensity = ledInt;
      }
    });

    // 3. Curved Beltway Traffic Physics
    vehicles.forEach((veh) => {
      updateCurvedVehicle(veh, dt, now);
    });

    // 4. Update HUD Screen Projection
    updateHudProjection();

    renderer.render(scene, camera);
  }

  function updateCurvedVehicle(v: VehicleEntity, dt: number, now: number) {
    const targetBld = buildings[v.targetDistrictIdx] || buildings[1];
    let blinkLeft = false;
    let blinkRight = false;

    // Calculate angular distance to target building
    const targetAngle = Math.atan2(targetBld.pos.z, targetBld.pos.x);
    let angleDiff = targetAngle - v.t;
    while (angleDiff < -Math.PI) angleDiff += Math.PI * 2;
    while (angleDiff > Math.PI) angleDiff -= Math.PI * 2;

    if (v.state === 'cruising_express') {
      // In inner express lane (+1.4 offset from median)
      v.t = (v.t + v.speed * dt * 0.45) % (Math.PI * 2);
      v.targetLaneOffset = 1.4;
      v.laneOffset = THREE.MathUtils.lerp(v.laneOffset, v.targetLaneOffset, 0.05);

      // When within exit window (~0.35 rad before building), signal left and take exit slip road
      if (angleDiff > 0.05 && angleDiff < 0.38) {
        v.state = 'merging_exit';
      }
    } else if (v.state === 'merging_exit') {
      blinkLeft = true;
      v.t = (v.t + v.speed * dt * 0.32) % (Math.PI * 2);
      v.targetLaneOffset = 4.2; // merge into outer drop-off laybay
      v.laneOffset = THREE.MathUtils.lerp(v.laneOffset, v.targetLaneOffset, 0.06);

      // Reached building's radial alignment
      if (Math.abs(angleDiff) < 0.08) {
        v.state = 'at_dropoff';
        v.timer = 0;
      }
    } else if (v.state === 'at_dropoff') {
      v.timer += dt;
      blinkLeft = true;
      blinkRight = true; // hazard lights during dropoff

      // Service turnaround time proportional to latency/busyness
      const turnaround = Math.max(1.8, (targetBld?.millis || 60) / 45);
      if (v.timer >= turnaround) {
        v.state = 'merging_entry';
        v.timer = 0;
        // Dynamically cycle passenger/payload count for new request
        v.passengers = Math.round(
          v.type === 'bus' ? 22 + Math.random() * 20 : 1 + Math.random() * 3
        );
      }
    } else if (v.state === 'merging_entry') {
      blinkRight = true;
      v.t = (v.t + v.speed * dt * 0.48) % (Math.PI * 2);
      v.targetLaneOffset = 1.4; // accelerate back to inner express lane
      v.laneOffset = THREE.MathUtils.lerp(v.laneOffset, v.targetLaneOffset, 0.07);

      if (Math.abs(v.laneOffset - 1.4) < 0.25) {
        v.state = 'cruising_express';
        // Pick next random district target
        v.targetDistrictIdx = (v.targetDistrictIdx % 5) + 1;
      }
    }

    // Compute 3D Coordinates along the Curved Stadium Loop
    const pos = getRingPoint(v.t, v.laneOffset);
    v.group.position.copy(pos);

    // Compute Natural Tangential Heading along the curve
    const tan = getRingTangent(v.t);
    v.yaw = Math.atan2(tan.x, tan.z);
    v.group.rotation.y = v.yaw;

    // Wheel Rotation
    const wheelRot = v.state === 'at_dropoff' ? 0 : dt * v.speed * 30.0;
    v.wheels.forEach((w) => {
      w.rotation.x += wheelRot;
    });

    // Blinker Flashing
    const flash = Math.sin(now * 10) > 0;
    v.turnLeftLights.forEach((l) => {
      (l.material as THREE.MeshStandardMaterial).emissiveIntensity = blinkLeft && flash ? 1.6 : 0.1;
    });
    v.turnRightLights.forEach((l) => {
      (l.material as THREE.MeshStandardMaterial).emissiveIntensity =
        blinkRight && flash ? 1.6 : 0.1;
    });
  }

  // =========================================================================
  // Interactions: Click & Focus Controls
  // =========================================================================

  function handleClick(e: MouseEvent) {
    if (!canvasEl || !camera) return;
    const rect = canvasEl.getBoundingClientRect();
    pointer.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
    pointer.y = -(((e.clientY - rect.top) / rect.height) * 2 - 1);

    raycaster.setFromCamera(pointer, camera);
    const intersects = raycaster.intersectObjects(interactiveObjects, true);

    if (intersects.length > 0) {
      let hit: THREE.Object3D | null = intersects[0].object;
      while (hit && !hit.userData.isBuilding && !hit.userData.isVehicle && hit.parent) {
        hit = hit.parent;
      }

      if (!hit) return;

      if (hit.userData.isBuilding) {
        const bId = hit.userData.id as string;
        const b = buildings.find((x) => x.id === bId);
        if (b) {
          activeTrack = { type: 'building', id: bId, name: b.name };
          hudVehicle = null;

          // Hero architectural camera focus
          camTargetLook.copy(b.pos).add(new THREE.Vector3(0, 4.5, 0));
          camTargetPos.set(b.pos.x + 12, b.pos.y + 16, b.pos.z + 18);

          const busynessLabel =
            b.busynessScore > 0.75
              ? t('server.scene.chaosHigh')
              : b.busynessScore > 0.45
                ? t('server.scene.chaosMed')
                : t('server.scene.chaosLow');

          const busynessCol =
            b.busynessScore > 0.75 ? '#ef4444' : b.busynessScore > 0.45 ? '#f59e0b' : '#22c55e';

          hudBuilding = {
            name: b.name,
            category: b.category,
            status: b.status,
            up: b.up,
            millis: b.millis,
            url: b.url,
            busynessText: busynessLabel,
            busynessColor: busynessCol,
            queueCount: Math.round(b.busynessScore * 32),
            hostInfo:
              b.category === 'hq' && host
                ? {
                    load: host.load1.toFixed(2),
                    mem: `${Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%`,
                    disk: `${Math.round(((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100)}%`
                  }
                : undefined
          };
        }
        return;
      }

      if (hit.userData.isVehicle) {
        const vId = hit.userData.id as string;
        const v = vehicles.find((x) => x.id === vId);
        if (v) {
          activeTrack = { type: 'vehicle', id: vId };
          hudBuilding = null;

          const targetBld = buildings[v.targetDistrictIdx]?.name || 'CENTRAL GATEWAY HQ';
          const laneDesc =
            v.state === 'at_dropoff'
              ? t('server.scene.dropoffAt')
              : v.state === 'merging_exit'
                ? t('server.scene.mergingDropoff')
                : t('server.scene.expressOvertake');

          hudVehicle = {
            id: v.id,
            typeLabel: v.typeLabel,
            route: `CENTRAL GATEWAY ➔ ${targetBld}`,
            laneLabel: laneDesc,
            passengers: v.passengers,
            speedKmh: Math.round(v.speed * 72),
            requestStatus: v.state === 'at_dropoff' ? 'INGRESS DISPATCH' : 'EXPRESS TRANSIT'
          };
        }
        return;
      }
    }

    resetToPanorama();
  }

  function resetToPanorama() {
    activeTrack = null;
    hudBuilding = null;
    hudVehicle = null;
    hudCoords = null;
    camTargetPos.copy(PANORAMA_POS);
    camTargetLook.copy(PANORAMA_LOOK);
  }

  function updateHudProjection() {
    if (!canvasEl || !camera || (!hudBuilding && !hudVehicle)) {
      hudCoords = null;
      return;
    }

    const targetPos = new THREE.Vector3();
    if (hudBuilding) {
      const b = buildings.find((x) => x.name === hudBuilding?.name);
      if (b) targetPos.copy(b.pos).add(new THREE.Vector3(0, 7.5, 0));
    } else if (hudVehicle) {
      const v = vehicles.find((x) => x.id === hudVehicle?.id);
      if (v) targetPos.copy(v.group.position).add(new THREE.Vector3(0, 2.0, 0));
    }

    const projected = targetPos.project(camera);
    const rect = canvasEl.getBoundingClientRect();
    const sx = ((projected.x + 1) / 2) * rect.width;
    const sy = ((-projected.y + 1) / 2) * rect.height;
    hudCoords = { x: sx, y: sy };
  }

  function handlePointerDown(e: MouseEvent) {
    if (e.button !== 0) return;
    isDragging = true;
    previousMousePosition = { x: e.clientX, y: e.clientY };
  }

  function handlePointerMove(e: MouseEvent) {
    if (!canvasEl || !camera) return;
    if (isDragging && !activeTrack) {
      const deltaX = e.clientX - previousMousePosition.x;
      const deltaY = e.clientY - previousMousePosition.y;

      orbitAngleY -= deltaX * 0.005;
      orbitAngleX = Math.max(0.22, Math.min(Math.PI / 2.15, orbitAngleX - deltaY * 0.005));

      camTargetPos.set(
        Math.sin(orbitAngleY) * Math.cos(orbitAngleX) * orbitDistance,
        Math.sin(orbitAngleX) * orbitDistance,
        Math.cos(orbitAngleY) * Math.cos(orbitAngleX) * orbitDistance
      );

      previousMousePosition = { x: e.clientX, y: e.clientY };
    }
  }

  function handlePointerUp() {
    isDragging = false;
  }

  function handleKeyDown(e: KeyboardEvent) {
    if (e.key === 'Escape') resetToPanorama();
  }

  function toggleLightingMode() {
    isNightOps = !isNightOps;
    applyLightingMode();
  }

  function applyLightingMode() {
    if (!scene || !renderer) return;
    const { bg } = themeInfo();

    scene.background = bg;
    if (scene.fog instanceof THREE.Fog) {
      scene.fog.color.copy(bg);
      scene.fog.near = isNightOps ? 65 : 90;
      scene.fog.far = isNightOps ? 210 : 260;
    }

    if (sunLight && skyFillLight && ambientLight) {
      if (isNightOps) {
        sunLight.color.setHex(0x38bdf8);
        sunLight.intensity = 0.45;
        skyFillLight.color.setHex(0x1e293b);
        skyFillLight.intensity = 0.35;
        ambientLight.color.setHex(0x0f172a);
        ambientLight.intensity = 0.3;
      } else {
        sunLight.color.setHex(0xfffaed);
        sunLight.intensity = 2.4;
        skyFillLight.color.setHex(0xdce7f5);
        skyFillLight.intensity = 0.75;
        ambientLight.color.setHex(0xffffff);
        ambientLight.intensity = 0.45;
      }
    }

    streetlightPools.forEach((pool) => {
      (pool.material as THREE.MeshBasicMaterial).opacity = isNightOps ? 0.22 : 0.05;
    });
  }

  function resize() {
    if (!canvasEl || !renderer || !camera) return;
    const w = canvasEl.clientWidth;
    const h = canvasEl.clientHeight;
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
    renderer.setSize(w, h, false);
  }

  function syncServicesTelemetry(list: ServiceHealth[]) {
    if (!buildings.length) return;
    list.slice(0, 5).forEach((s, idx) => {
      const b = buildings[idx + 1];
      if (!b) return;
      b.millis = s.millis || 60;
      b.up = s.up !== false;
      b.status = s.status || 200;
      b.busynessScore = !b.up ? 1.0 : Math.min(1.0, Math.max(0.15, b.millis / 240));

      if (b.statusLed) {
        const beaconColor = b.up ? (b.busynessScore > 0.7 ? 0xf59e0b : 0x22c55e) : 0xef4444;
        (b.statusLed.material as THREE.MeshStandardMaterial).color.setHex(beaconColor);
        (b.statusLed.material as THREE.MeshStandardMaterial).emissive.setHex(beaconColor);
      }
    });

    if (activeTrack && activeTrack.type === 'building') {
      const current = buildings.find((x) => x.id === activeTrack?.id);
      if (current && hudBuilding) {
        hudBuilding.millis = current.millis;
        hudBuilding.up = current.up;
        hudBuilding.status = current.status;
        hudBuilding.busynessText =
          current.busynessScore > 0.75
            ? t('server.scene.chaosHigh')
            : current.busynessScore > 0.45
              ? t('server.scene.chaosMed')
              : t('server.scene.chaosLow');
        hudBuilding.busynessColor =
          current.busynessScore > 0.75
            ? '#ef4444'
            : current.busynessScore > 0.45
              ? '#f59e0b'
              : '#22c55e';
      }
    }
  }

  $effect(() => {
    const list = services;
    if (scene) syncServicesTelemetry(list);
  });

  onMount(() => {
    reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const isDocDark = document.documentElement.dataset.theme === 'dark';
    isNightOps = isDocDark;

    try {
      buildScene();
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
      themeObs.disconnect();
    };
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    generatedTextures.forEach((t) => t.dispose());
    generatedTextures = [];
    if (scene) {
      scene.traverse((o: THREE.Object3D) => {
        const m = o as THREE.Mesh;
        m.geometry?.dispose();
        const mat = m.material as THREE.Material | THREE.Material[] | undefined;
        if (Array.isArray(mat)) mat.forEach((x) => x.dispose());
        else mat?.dispose();
      });
    }
    renderer?.dispose();
  });
</script>

<!-- svelte-ignore a11y_no_noninteractive_element_interactions a11y_click_events_have_key_events a11y_no_noninteractive_tabindex -->
<div
  class="scene-container scene"
  bind:this={containerEl}
  role="application"
  tabindex="0"
  aria-label={t('server.title')}
  onpointerdown={handlePointerDown}
  onpointermove={handlePointerMove}
  onclick={handleClick}
  onkeydown={handleKeyDown}
>
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>

  <!-- Tilt-Shift Vignette Mask -->
  <div class="tilt-shift-top" aria-hidden="true"></div>
  <div class="tilt-shift-bottom" aria-hidden="true"></div>

  <!-- English-First Scenic Toolbar -->
  <div class="scene-toolbar" role="toolbar" aria-label="City View Controls">
    <button
      type="button"
      class="tb-btn"
      class:active={!activeTrack}
      onclick={(e) => {
        e.stopPropagation();
        resetToPanorama();
      }}
      title={t('server.scene.cityOverview')}
    >
      {t('server.scene.cityOverview').toUpperCase()}
    </button>

    <button
      type="button"
      class="tb-btn"
      class:night={isNightOps}
      onclick={(e) => {
        e.stopPropagation();
        toggleLightingMode();
      }}
      title="Toggle Daylight / Night Ops"
    >
      {isNightOps
        ? `🌙 ${t('server.scene.nightOps').toUpperCase()}`
        : `☀️ ${t('server.scene.daylight').toUpperCase()}`}
    </button>

    <div class="lane-legend" aria-hidden="true">
      <span class="legend-pill left">{t('server.scene.innerLane')}</span>
      <span class="legend-pill right">{t('server.scene.outerLane')}</span>
    </div>
  </div>

  <!-- HUD Telemetry Card: Clicked Building -->
  {#if hudBuilding && hudCoords}
    <div
      class="inspect-hud building-card"
      style="left: {Math.max(
        16,
        Math.min(window.innerWidth - 330, hudCoords.x - 145)
      )}px; top: {Math.max(16, hudCoords.y - 190)}px;"
      role="region"
      aria-label="Building Telemetry"
    >
      <div class="hud-header">
        <span class="hud-badge {hudBuilding.up ? 'ok' : 'err'}">
          {hudBuilding.up ? '200 OK' : 'ERR'}
        </span>
        <strong class="hud-title">{hudBuilding.name}</strong>
        <button
          type="button"
          class="hud-close"
          onclick={(e) => {
            e.stopPropagation();
            resetToPanorama();
          }}
          aria-label={t('common.close')}>×</button
        >
      </div>

      <div class="hud-body">
        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.busyness')}</span>
          <strong class="hud-val" style="color: {hudBuilding.busynessColor}">
            {hudBuilding.busynessText}
          </strong>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.latency')}</span>
          <span class="hud-val">{hudBuilding.millis} ms</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.queue')}</span>
          <span class="hud-val">{hudBuilding.queueCount} {t('server.pending').toLowerCase()}</span>
        </div>

        {#if hudBuilding.hostInfo}
          <div class="hud-divider"></div>
          <div class="hud-stat-row">
            <span class="hud-label">Host Load / Mem</span>
            <span class="hud-val">{hudBuilding.hostInfo.load} / {hudBuilding.hostInfo.mem}</span>
          </div>
        {/if}
      </div>
    </div>
  {/if}

  <!-- HUD Vehicle Card: Clicked Vehicle -->
  {#if hudVehicle && hudCoords}
    <div
      class="inspect-hud vehicle-card"
      style="left: {Math.max(
        16,
        Math.min(window.innerWidth - 310, hudCoords.x - 135)
      )}px; top: {Math.max(16, hudCoords.y - 170)}px;"
      role="region"
      aria-label="Vehicle Telemetry"
    >
      <div class="hud-header">
        <span class="hud-badge veh">
          {hudVehicle.typeLabel}
        </span>
        <strong class="hud-title">{hudVehicle.id}</strong>
        <button
          type="button"
          class="hud-close"
          onclick={(e) => {
            e.stopPropagation();
            resetToPanorama();
          }}
          aria-label={t('common.close')}>×</button
        >
      </div>

      <div class="hud-body">
        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.route')}</span>
          <span class="hud-val route">{hudVehicle.route}</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.lane')}</span>
          <span class="hud-val">{hudVehicle.laneLabel}</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.payload')}</span>
          <span class="hud-val bold">{hudVehicle.passengers} requests</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">{t('server.scene.speed')}</span>
          <span class="hud-val">{hudVehicle.speedKmh} km/h</span>
        </div>
      </div>
    </div>
  {/if}

  {#if sceneError}
    <div class="scene-error" role="alert">
      <span>{sceneError}</span>
    </div>
  {/if}
</div>

<style>
  .scene-container {
    position: relative;
    width: 100%;
    height: 520px;
    background: var(--canvas, #0a0c10);
    overflow: hidden;
    outline: none;
    user-select: none;
    border-radius: 4px;
    border: 1px solid var(--line, rgba(255, 255, 255, 0.08));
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

  .tilt-shift-top {
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 44px;
    background: linear-gradient(to bottom, rgba(10, 12, 16, 0.55), transparent);
    pointer-events: none;
  }

  .tilt-shift-bottom {
    position: absolute;
    bottom: 0;
    left: 0;
    right: 0;
    height: 44px;
    background: linear-gradient(to top, rgba(10, 12, 16, 0.55), transparent);
    pointer-events: none;
  }

  .scene-toolbar {
    position: absolute;
    bottom: 14px;
    left: 14px;
    right: 14px;
    display: flex;
    align-items: center;
    gap: 8px;
    background: rgba(14, 18, 26, 0.82);
    backdrop-filter: blur(10px);
    border: 1px solid rgba(255, 255, 255, 0.12);
    padding: 6px 12px;
    border-radius: 6px;
    pointer-events: auto;
    z-index: 10;
  }

  .tb-btn {
    background: rgba(255, 255, 255, 0.06);
    color: var(--text, #e2e8f0);
    border: 1px solid rgba(255, 255, 255, 0.12);
    font-size: 11px;
    font-weight: 600;
    letter-spacing: 0.04em;
    padding: 5px 12px;
    border-radius: 4px;
    cursor: pointer;
    transition: all 0.15s ease;
  }

  .tb-btn:hover {
    background: rgba(255, 255, 255, 0.14);
  }

  .tb-btn.active {
    background: #0284c7;
    color: #ffffff;
    border-color: #38bdf8;
  }

  .tb-btn.night {
    background: #4338ca;
    color: #e0e7ff;
    border-color: #6366f1;
  }

  .lane-legend {
    margin-left: auto;
    display: flex;
    gap: 6px;
  }

  .legend-pill {
    font-size: 10px;
    font-weight: 600;
    letter-spacing: 0.03em;
    padding: 3px 8px;
    border-radius: 3px;
    text-transform: uppercase;
  }

  .legend-pill.left {
    background: rgba(245, 158, 11, 0.2);
    color: #f59e0b;
    border: 1px solid rgba(245, 158, 11, 0.4);
  }

  .legend-pill.right {
    background: rgba(14, 165, 233, 0.2);
    color: #38bdf8;
    border: 1px solid rgba(14, 165, 233, 0.4);
  }

  /* HUD Cards */
  .inspect-hud {
    position: absolute;
    width: 290px;
    background: rgba(14, 18, 26, 0.94);
    backdrop-filter: blur(12px);
    border: 1px solid rgba(255, 255, 255, 0.16);
    border-radius: 6px;
    padding: 12px 14px;
    color: #f8fafc;
    box-shadow: 0 12px 28px rgba(0, 0, 0, 0.45);
    pointer-events: auto;
    z-index: 20;
    font-family: inherit;
    animation: fadeIn 0.15s ease-out;
  }

  @keyframes fadeIn {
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
    margin-bottom: 10px;
    border-bottom: 1px solid rgba(255, 255, 255, 0.08);
    padding-bottom: 6px;
  }

  .hud-badge {
    font-size: 10px;
    font-weight: 700;
    padding: 2px 6px;
    border-radius: 3px;
    text-transform: uppercase;
  }

  .hud-badge.ok {
    background: rgba(34, 197, 94, 0.2);
    color: #4ade80;
    border: 1px solid rgba(34, 197, 94, 0.4);
  }

  .hud-badge.err {
    background: rgba(239, 68, 68, 0.2);
    color: #f87171;
    border: 1px solid rgba(239, 68, 68, 0.4);
  }

  .hud-badge.veh {
    background: rgba(56, 189, 248, 0.2);
    color: #38bdf8;
    border: 1px solid rgba(56, 189, 248, 0.4);
  }

  .hud-title {
    font-size: 12px;
    font-weight: 700;
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    letter-spacing: 0.02em;
  }

  .hud-close {
    background: none;
    border: none;
    color: #94a3b8;
    font-size: 18px;
    line-height: 1;
    cursor: pointer;
    padding: 0 4px;
  }

  .hud-close:hover {
    color: #f8fafc;
  }

  .hud-body {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  .hud-stat-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 11px;
    gap: 8px;
  }

  .hud-label {
    color: #94a3b8;
  }

  .hud-val {
    color: #f1f5f9;
    font-weight: 600;
    text-align: right;
  }

  .hud-val.bold {
    font-weight: 700;
    color: #38bdf8;
  }

  .hud-val.route {
    font-size: 10px;
    color: #e2e8f0;
  }

  .hud-divider {
    height: 1px;
    background: rgba(255, 255, 255, 0.08);
    margin: 4px 0;
  }

  .scene-error {
    position: absolute;
    top: 12px;
    left: 12px;
    right: 12px;
    background: rgba(185, 28, 28, 0.9);
    color: #fff;
    padding: 8px 12px;
    border-radius: 4px;
    font-size: 12px;
    z-index: 30;
  }

  @media (max-width: 640px) {
    .lane-legend {
      display: none;
    }
    .scene-container {
      height: 400px;
    }
  }
</style>
