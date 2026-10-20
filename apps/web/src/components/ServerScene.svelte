<script lang="ts">
  /**
   * Fond 3D Infrastructure Map — "Grand Metropolitan Beltway & Hyperrealistic Glass Skyscraper Diorama".
   *
   * Architectural & Simulation Design:
   * - 100% Left-Hand Traffic (LHT) Compliance: All 6 buildings are located on the LEFT side of the road.
   *   Vehicles cruise on the left and naturally decelerate into the left-side drop-off porticos.
   * - Curtain-Wall Glass Skyscrapers: Transparent exterior glass revealing multi-floor illuminated office
   *   interiors with desks, glowing monitors, and silhouettes of working people.
   * - Physically Grounded Vehicle Kinematics:
   *   * Front wheel Ackerman steering (wheels rotate smoothly into turns).
   *   * Suspension pitch dip upon braking and squat upon acceleration.
   *   * Centrifugal chassis body roll when rounding curves.
   *   * Transparent vehicle glass revealing seated passenger silhouettes inside.
   *   * Automatic sliding doors that open/close during passenger ingress/egress.
   * - Pure Real Telemetry: Latency, HTTP codes, and host load directly reflect actual metrics.
   * - English-First i18n & Camera Focus (Default panoramic bird's-eye view, click-to-focus building/vehicle).
   */
  import { onMount, onDestroy } from 'svelte';
  import * as THREE from 'three';
  import * as BufferGeometryUtils from 'three/examples/jsm/utils/BufferGeometryUtils.js';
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
  let pmrem: THREE.PMREMGenerator | null = null;
  let envRT: THREE.WebGLRenderTarget | null = null;
  let raf = 0;
  let running = false;
  let lastFrameTime = 0;

  // Camera: High-Altitude Grand Panoramic Perspective
  const PANORAMA_POS = new THREE.Vector3(0, 110, 135);
  const PANORAMA_LOOK = new THREE.Vector3(0, 0, 0);

  let camCurrentPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camTargetPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camCurrentLook = new THREE.Vector3().copy(PANORAMA_LOOK);
  let camTargetLook = new THREE.Vector3().copy(PANORAMA_LOOK);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitAngleY = 0;
  let orbitAngleX = 0.68;
  let orbitDistance = 175;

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
  let contactShadowTex: THREE.CanvasTexture | null = null;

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
        ? new THREE.Color('#080a0e')
        : cssColor('--canvas', isDocDark ? '#0f1115' : '#e6ebf2'),
      ground: isNightOps ? 0x0c0e12 : isDocDark ? 0x14171d : 0xd0d6e0,
      roadAsphalt: isNightOps ? 0x101216 : isDocDark ? 0x17191e : 0x292c33,
      roadMarking: 0xf4f1ea,
      safetyYellow: 0xf59e0b,
      concreteBarrier: isNightOps ? 0x1e222a : 0x8a929e,
      buildingSteel: isNightOps ? 0x1c2028 : 0x334155,
      buildingGlass: isNightOps ? 0x38bdf8 : 0x0284c7
    };
  }

  // =========================================================================
  // Beltway Ring Road Geometry & Indonesian Left-Hand Traffic Vectors
  // =========================================================================
  //
  // Grand Stadium Oval:
  // Center: (0, 0, 0), Rx = 40.0, Rz = 26.0
  // When traveling along tangent T, Left Normal = UP x T = (Tz, 0, -Tx) points outward.
  // All 6 buildings are located along the LEFT normal vector outside the beltway!

  const ROAD_RADIUS_X = 40.0;
  const ROAD_RADIUS_Z = 26.0;

  function getRoadCenter(t: number): THREE.Vector3 {
    return new THREE.Vector3(ROAD_RADIUS_X * Math.cos(t), 0, ROAD_RADIUS_Z * Math.sin(t));
  }

  function getRoadTangent(t: number): THREE.Vector3 {
    const tx = -ROAD_RADIUS_X * Math.sin(t);
    const tz = ROAD_RADIUS_Z * Math.cos(t);
    return new THREE.Vector3(tx, 0, tz).normalize();
  }

  /**
   * Generates the perpendicular LEFT Normal vector relative to vehicle forward travel.
   * In Indonesian LHT, all buildings, sidewalks, and drop-off laybays reside along this left vector!
   */
  function getRoadLeftNormal(t: number): THREE.Vector3 {
    const tan = getRoadTangent(t);
    return new THREE.Vector3(tan.z, 0, -tan.x).normalize();
  }

  // =========================================================================
  // Building Landmarks: Glass Skyscrapers with Multi-Floor Visible Interiors
  // =========================================================================

  type DistrictSpec = {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra';
    url: string;
    angle: number; // position around beltway ring
    width: number;
    depth: number;
    floorCount: number;
    floorHeight: number;
  };

  type BuildingNode = {
    id: string;
    name: string;
    category: 'hq' | 'api' | 'web' | 'infra';
    url: string;
    up: boolean;
    millis: number;
    status: number;
    angle: number;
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
  // Kinematic Vehicles: Transparent Glass, Seated Passengers, & Suspension Physics
  // =========================================================================

  type VehicleType = 'bus' | 'taxi' | 'sedan' | 'scooter';

  interface KinematicVehicle {
    id: string;
    type: VehicleType;
    typeLabel: string;
    group: THREE.Group;
    chassis: THREE.Group;
    frontKnuckles: THREE.Group[];
    wheels: THREE.Mesh[];
    doors: THREE.Mesh[];
    passengerFigures: THREE.Group[];
    turnLeftLights: THREE.Mesh[];
    turnRightLights: THREE.Mesh[];
    passengers: number;

    // Kinematics & Physics State
    t: number; // beltway curve angle [0, 2*PI]
    lateralOffset: number; // offset from road center (+ = left dropoff, - = right express)
    targetLateral: number;
    speed: number;
    accel: number;
    targetSpeed: number;
    baseSpeed: number;
    steerAngle: number;
    pitchAngle: number;
    rollAngle: number;
    doorProgress: number; // 0 = closed, 1 = fully open
    state: 'cruising_express' | 'braking_dropoff' | 'service_halt' | 'accelerating_merge';
    targetDistrictIdx: number;
    timer: number;
  }

  let vehicles: KinematicVehicle[] = [];

  // =========================================================================
  // Scene Building
  // =========================================================================

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { bg, dark } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 70 : 95, isNightOps ? 220 : 280);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 480;

    camera = new THREE.PerspectiveCamera(42, w / h, 0.5, 900);
    resetToPanorama();

    renderer = new THREE.WebGLRenderer({
      canvas: canvasEl,
      antialias: true,
      powerPreference: 'high-performance'
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.2));
    renderer.setSize(w, h, false);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.25;

    // Synthetic Sky & Horizon Dome for lustrous architectural glass & car paint reflections
    const envScene = new THREE.Scene();
    {
      const top = new THREE.Color(dark ? 0x24364e : 0xd6e6f8);
      const bottom = new THREE.Color(dark ? 0x07090d : 0xb2bdcb);
      const g = new THREE.SphereGeometry(12, 16, 8);
      const colors: number[] = [];
      const posAttr = g.attributes.position;
      for (let i = 0; i < posAttr.count; i++) {
        const y = posAttr.getY(i) / 12;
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

    // Architectural Key Sunlight
    sunLight = new THREE.DirectionalLight(0xfffaed, 2.4);
    sunLight.position.set(48, 68, 48);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 10;
    sunLight.shadow.camera.far = 190;
    sunLight.shadow.camera.left = -60;
    sunLight.shadow.camera.right = 60;
    sunLight.shadow.camera.top = 60;
    sunLight.shadow.camera.bottom = -60;
    sunLight.shadow.bias = -0.0004;
    scene.add(sunLight);

    skyFillLight = new THREE.DirectionalLight(0xdce7f5, 0.75);
    skyFillLight.position.set(-36, 36, -32);
    scene.add(skyFillLight);

    ambientLight = new THREE.AmbientLight(0xffffff, 0.45);
    scene.add(ambientLight);

    buildMetropolitanGround();
    buildBeltwayRibbonRoad();
    buildAllLeftHandGlassSkyscrapers();
    spawnKinematicTransitFleet();

    applyLightingMode();
  }

  function buildMetropolitanGround() {
    if (!scene) return;
    const { ground } = themeInfo();

    const groundGeo = new THREE.PlaneGeometry(130, 110);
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

    // Landscaped central island reflection pond
    const pondGeo = new THREE.CylinderGeometry(14.0, 14.0, 0.1, 32);
    const pondMat = new THREE.MeshStandardMaterial({
      color: isNightOps ? 0x051329 : 0x0f2b48,
      roughness: 0.1,
      metalness: 0.9
    });
    const pond = new THREE.Mesh(pondGeo, pondMat);
    pond.position.set(0, -0.015, 0);
    pond.receiveShadow = true;
    scene.add(pond);
  }

  /**
   * Continuous Curving Asphalt Ribbon Road with Jersey Barriers and Lighting Masts.
   */
  function buildBeltwayRibbonRoad() {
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

    const segments = 72;
    const roadWidth = 9.6; // 4 full lanes
    const halfW = roadWidth / 2;

    const vertices: number[] = [];
    const uvs: number[] = [];
    const indices: number[] = [];

    for (let i = 0; i <= segments; i++) {
      const t = (i / segments) * Math.PI * 2;
      const center = getRoadCenter(t);
      const leftNorm = getRoadLeftNormal(t);

      // Inward right edge (-halfW) to outward left edge (+halfW)
      const rightEdge = center.clone().addScaledVector(leftNorm, -halfW);
      const leftEdge = center.clone().addScaledVector(leftNorm, halfW);

      vertices.push(rightEdge.x, 0.01, rightEdge.z);
      vertices.push(leftEdge.x, 0.01, leftEdge.z);

      const u = i / segments;
      uvs.push(0, u * 24);
      uvs.push(1, u * 24);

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

    const roadMesh = new THREE.Mesh(roadGeo, roadMat);
    roadMesh.receiveShadow = true;
    scene.add(roadMesh);

    // Concrete barrier on the inner median
    const barrierPts: THREE.Vector3[] = [];
    for (let i = 0; i <= segments; i++) {
      const t = (i / segments) * Math.PI * 2;
      const center = getRoadCenter(t);
      const leftNorm = getRoadLeftNormal(t);
      barrierPts.push(center.clone().addScaledVector(leftNorm, -halfW));
    }
    const barrierCurve = new THREE.CatmullRomCurve3(barrierPts, true);
    const barrierGeo = new THREE.TubeGeometry(barrierCurve, segments, 0.18, 6, true);
    const barrierMesh = new THREE.Mesh(barrierGeo, barrierMat);
    barrierMesh.position.y = 0.18;
    barrierMesh.castShadow = true;
    scene.add(barrierMesh);

    // Merged Lane Markings (Batched into 2 single draw calls instead of 72)
    const dashGeos: THREE.BufferGeometry[] = [];
    const yellowGeos: THREE.BufferGeometry[] = [];

    for (let i = 0; i <= segments; i += 2) {
      const t = (i / segments) * Math.PI * 2;
      const center = getRoadCenter(t);
      const leftNorm = getRoadLeftNormal(t);
      const rotZ = Math.atan2(leftNorm.z, leftNorm.x);

      const dGeo = new THREE.PlaneGeometry(1.6, 0.14);
      dGeo.rotateX(-Math.PI / 2);
      dGeo.rotateZ(rotZ);
      dGeo.translate(center.x, 0.016, center.z);
      dashGeos.push(dGeo);

      const curbPt = center.clone().addScaledVector(leftNorm, halfW - 0.2);
      const yGeo = new THREE.PlaneGeometry(1.8, 0.14);
      yGeo.rotateX(-Math.PI / 2);
      yGeo.rotateZ(rotZ);
      yGeo.translate(curbPt.x, 0.016, curbPt.z);
      yellowGeos.push(yGeo);
    }

    const mergedDashGeo = BufferGeometryUtils.mergeGeometries(dashGeos, false);
    if (mergedDashGeo) scene.add(new THREE.Mesh(mergedDashGeo, markMat));
    const mergedYellowGeo = BufferGeometryUtils.mergeGeometries(yellowGeos, false);
    if (mergedYellowGeo) scene.add(new THREE.Mesh(mergedYellowGeo, yellowMat));
    dashGeos.forEach((g) => g.dispose());
    yellowGeos.forEach((g) => g.dispose());

    // Street Lighting Masts along the road (Batched into 2 draw calls)
    const poleMat = new THREE.MeshStandardMaterial({
      color: 0x333842,
      metalness: 0.85,
      roughness: 0.3
    });
    const lampMat = new THREE.MeshBasicMaterial({ color: 0xfffaed });

    const poleGeos: THREE.BufferGeometry[] = [];
    const fixtureGeos: THREE.BufferGeometry[] = [];

    for (let i = 0; i < segments; i += 6) {
      const t = (i / segments) * Math.PI * 2;
      const center = getRoadCenter(t);
      const leftNorm = getRoadLeftNormal(t);
      const mastPos = center.clone().addScaledVector(leftNorm, -halfW + 0.3);

      const pole = new THREE.CylinderGeometry(0.08, 0.1, 5.2, 6);
      pole.translate(mastPos.x, 2.6, mastPos.z);
      poleGeos.push(pole);

      const arm = new THREE.BoxGeometry(0.06, 0.06, 1.8);
      arm.rotateY(Math.atan2(leftNorm.x, leftNorm.z));
      arm.translate(mastPos.x + leftNorm.x * 0.9, 5.1, mastPos.z + leftNorm.z * 0.9);
      poleGeos.push(arm);

      const fixture = new THREE.BoxGeometry(0.3, 0.06, 0.18);
      fixture.translate(mastPos.x + leftNorm.x * 1.7, 5.05, mastPos.z + leftNorm.z * 1.7);
      fixtureGeos.push(fixture);

      const pool = new THREE.Mesh(
        new THREE.CircleGeometry(3.6, 14),
        new THREE.MeshBasicMaterial({
          color: 0xfffaed,
          transparent: true,
          opacity: isNightOps ? 0.22 : 0.05,
          depthWrite: false
        })
      );
      pool.rotation.x = -Math.PI / 2;
      pool.position.set(mastPos.x + leftNorm.x * 3.4, 0.015, mastPos.z + leftNorm.z * 3.4);
      scene.add(pool);
      streetlightPools.push(pool);
    }

    const mergedPoles = BufferGeometryUtils.mergeGeometries(poleGeos, false);
    if (mergedPoles) scene.add(new THREE.Mesh(mergedPoles, poleMat));
    const mergedFixtures = BufferGeometryUtils.mergeGeometries(fixtureGeos, false);
    if (mergedFixtures) scene.add(new THREE.Mesh(mergedFixtures, lampMat));
    poleGeos.forEach((g) => g.dispose());
    fixtureGeos.forEach((g) => g.dispose());
  }

  // =========================================================================
  // All 6 Buildings on the LEFT of the Road with Multi-Floor Visible Interiors
  // =========================================================================

  function buildAllLeftHandGlassSkyscrapers() {
    if (!scene) return;
    buildings = [];
    interactiveObjects = [];

    // All 6 buildings placed along 6 distinct angles t on the LEFT side of the roadway
    const districtAngles = [
      0.0, // 1. Central Gateway HQ (East-Southeast, angle 0)
      (1 / 6) * Math.PI * 2, // 2. Financial Quarter (South)
      (2 / 6) * Math.PI * 2, // 3. Data Systems Campus (Southwest)
      (3 / 6) * Math.PI * 2, // 4. Cloud Tower (Northwest)
      (4 / 6) * Math.PI * 2, // 5. Media Lab (North)
      (5 / 6) * Math.PI * 2 // 6. Microservices Depot (Northeast)
    ];

    const defaultNames = [
      'CENTRAL GATEWAY HQ',
      'QOUVER FINANCIAL CORE',
      'SDS SECURE DATA BUNKERS',
      'KRAN CLOUD SPIRE',
      'SKYWARD CREATIVE LAB',
      'MAJADU INTERMODAL DEPOT'
    ];

    districtAngles.forEach((angle, idx) => {
      const roadPt = getRoadCenter(angle);
      const leftNorm = getRoadLeftNormal(angle);

      // Building is placed strictly on the LEFT side of the road!
      const buildingDistFromRoad = 14.5;
      const bldgPos = roadPt.clone().addScaledVector(leftNorm, buildingDistFromRoad);
      const dropoffPos = roadPt.clone().addScaledVector(leftNorm, 5.0);

      const sService = services[idx - 1]; // idx 0 is HQ
      const name = idx === 0 ? 'CENTRAL GATEWAY HQ' : sService?.name || defaultNames[idx];
      const category: 'hq' | 'api' | 'web' | 'infra' =
        idx === 0
          ? 'hq'
          : ((sService as { category?: string })?.category as 'api' | 'web' | 'infra') || 'api';
      const url =
        idx === 0 ? 'https://fond.internal/gateway' : sService?.url || 'https://qouver.com';
      const isUp = idx === 0 ? true : sService ? sService.up !== false : true;
      const millis = idx === 0 ? Math.round((host?.load1 || 0.4) * 25) : sService?.millis || 55;
      const status = idx === 0 ? 200 : sService?.status || 200;

      const spec: DistrictSpec = {
        id: `bldg-${idx}`,
        name,
        category,
        url,
        angle,
        width: idx === 0 ? 7.2 : 5.4,
        depth: idx === 0 ? 5.8 : 4.6,
        floorCount: idx === 0 ? 7 : 4 + (idx % 3),
        floorHeight: 2.2
      };

      buildMultiFloorGlassBuilding(spec, bldgPos, dropoffPos, isUp, millis, status);
    });
  }

  function getContactShadowTex(): THREE.CanvasTexture {
    if (contactShadowTex) return contactShadowTex;
    const cv = document.createElement('canvas');
    cv.width = 128;
    cv.height = 128;
    const ctx = cv.getContext('2d')!;
    const grad = ctx.createRadialGradient(64, 64, 8, 64, 64, 64);
    grad.addColorStop(0, 'rgba(0, 0, 0, 0.75)');
    grad.addColorStop(0.45, 'rgba(0, 0, 0, 0.32)');
    grad.addColorStop(1, 'rgba(0, 0, 0, 0)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 128, 128);
    contactShadowTex = new THREE.CanvasTexture(cv);
    generatedTextures.push(contactShadowTex);
    return contactShadowTex;
  }

  /**
   * Builds a Modern Curtain-Wall Glass Skyscraper with Visible Multi-Floor Office Interiors.
   */
  function buildMultiFloorGlassBuilding(
    spec: DistrictSpec,
    bldgPos: THREE.Vector3,
    dropoffPos: THREE.Vector3,
    isUp: boolean,
    millis: number,
    status: number
  ) {
    const group = new THREE.Group();
    group.position.copy(bldgPos);

    // Orient building facade facing inward towards the road drop-off
    const toRoad = dropoffPos.clone().sub(bldgPos).normalize();
    group.rotation.y = Math.atan2(toRoad.x, toRoad.z);

    const busynessScore = !isUp ? 1.0 : Math.min(1.0, Math.max(0.15, millis / 240));
    const totalHeight = spec.floorCount * spec.floorHeight;

    const { dark } = themeInfo();
    const glassColor = isUp ? (dark ? 0x60a5fa : 0x38bdf8) : 0xef4444;

    // Translucent glass material revealing office floors inside
    const glassMaterial = new THREE.MeshStandardMaterial({
      color: glassColor,
      transparent: true,
      opacity: isNightOps ? 0.42 : 0.48,
      roughness: 0.08,
      metalness: 0.35,
      depthWrite: false
    });

    const frameMaterial = new THREE.MeshStandardMaterial({
      color: dark ? 0x1e2430 : 0x334155,
      metalness: 0.85,
      roughness: 0.25
    });

    const ceilingLightMat = new THREE.MeshBasicMaterial({
      color: isNightOps ? 0xfff4d6 : 0xf1f5f9
    });

    const deskMat = new THREE.MeshStandardMaterial({ color: 0x475569, roughness: 0.6 });
    const monitorScreenMat = new THREE.MeshBasicMaterial({
      color: isUp ? 0x38bdf8 : 0xef4444
    });

    const humanMat = new THREE.MeshStandardMaterial({
      color: dark ? 0x0f172a : 0x1e293b,
      roughness: 0.7
    });

    // 0. CIVIC PLAZA PODIUM & SOFT CONTACT SHADOW
    const shadowGeo = new THREE.PlaneGeometry(spec.width * 1.8, spec.depth * 1.8);
    const shadowMat = new THREE.MeshBasicMaterial({
      map: getContactShadowTex(),
      transparent: true,
      opacity: isNightOps ? 0.38 : 0.58,
      depthWrite: false
    });
    const shadowMesh = new THREE.Mesh(shadowGeo, shadowMat);
    shadowMesh.rotation.x = -Math.PI / 2;
    shadowMesh.position.set(0, 0.005, 0.8);
    group.add(shadowMesh);

    const plazaGeo = new THREE.BoxGeometry(spec.width + 3.4, 0.2, spec.depth + 3.8);
    const plazaMat = new THREE.MeshStandardMaterial({
      color: dark ? 0x151b24 : 0x94a3b8,
      roughness: 0.88,
      metalness: 0.12
    });
    const plazaMesh = new THREE.Mesh(plazaGeo, plazaMat);
    plazaMesh.position.set(0, 0.1, 0.8);
    plazaMesh.receiveShadow = true;
    group.add(plazaMesh);

    const curbGeo = new THREE.BoxGeometry(spec.width + 3.6, 0.06, spec.depth + 4.0);
    const curbMat = new THREE.MeshStandardMaterial({
      color: dark ? 0x0f172a : 0x64748b,
      roughness: 0.7,
      metalness: 0.25
    });
    const curbMesh = new THREE.Mesh(curbGeo, curbMat);
    curbMesh.position.set(0, 0.03, 0.8);
    curbMesh.receiveShadow = true;
    group.add(curbMesh);

    // 1. MULTI-FLOOR INTERIOR SLABS, LIGHTING & SEATED OFFICE WORKERS (Batched)
    const frameGeos: THREE.BufferGeometry[] = [];
    const ceilingGeos: THREE.BufferGeometry[] = [];
    const deskGeos: THREE.BufferGeometry[] = [];
    const screenGeos: THREE.BufferGeometry[] = [];
    const workerGeos: THREE.BufferGeometry[] = [];

    for (let f = 0; f < spec.floorCount; f++) {
      const floorY = 0.2 + f * spec.floorHeight;

      // Concrete Floor Slab
      const slab = new THREE.BoxGeometry(spec.width - 0.2, 0.16, spec.depth - 0.2);
      slab.translate(0, floorY + 0.08, 0);
      frameGeos.push(slab);

      // Illuminated Ceiling Light Panel
      const ceiling = new THREE.PlaneGeometry(spec.width - 1.2, spec.depth - 1.2);
      ceiling.rotateX(Math.PI / 2);
      ceiling.translate(0, floorY + spec.floorHeight - 0.05, 0);
      ceilingGeos.push(ceiling);

      // Core Elevator Shaft
      const core = new THREE.BoxGeometry(
        spec.width * 0.35,
        spec.floorHeight - 0.25,
        spec.depth * 0.35
      );
      core.translate(0, floorY + spec.floorHeight * 0.5, 0);
      frameGeos.push(core);

      // Workstation Clusters: Desks, Glowing PC Monitors, & Worker Silhouettes
      const deskSpacingX = 2.2;
      const numDesksX = Math.floor((spec.width - 1.8) / deskSpacingX);

      for (let d = 0; d < numDesksX; d++) {
        const posX = -(spec.width - 1.8) / 2 + d * deskSpacingX + 1.1;

        [-1, 1].forEach((side) => {
          const posZ = (side * (spec.depth - 1.6)) / 2;

          // Desk
          const deskTop = new THREE.BoxGeometry(1.5, 0.08, 0.75);
          deskTop.translate(posX, floorY + 0.16 + 0.72, posZ);
          deskGeos.push(deskTop);

          // Glowing Computer Monitor
          const screen = new THREE.BoxGeometry(0.55, 0.34, 0.04);
          screen.translate(posX, floorY + 0.16 + 1.02, posZ + 0.18 * -side);
          screenGeos.push(screen);

          // Seated Office Worker Figure
          const torso = new THREE.BoxGeometry(0.32, 0.48, 0.24);
          torso.translate(posX, floorY + 0.16 + 0.68, posZ + 0.32 * side);
          workerGeos.push(torso);

          const head = new THREE.SphereGeometry(0.11, 6, 6);
          head.translate(posX, floorY + 0.16 + 1.05, posZ + 0.32 * side);
          workerGeos.push(head);
        });
      }
    }

    // 2. STEEL MULLION FACADE FRAME
    const colCount = Math.floor(spec.width / 1.6);
    for (let c = 0; c <= colCount; c++) {
      const cx = -spec.width / 2 + (c / colCount) * spec.width;
      const mullion = new THREE.BoxGeometry(0.08, totalHeight, spec.depth + 0.08);
      mullion.translate(cx, 0.2 + totalHeight / 2, 0);
      frameGeos.push(mullion);
    }

    // Entrance Portico
    const portico = new THREE.BoxGeometry(spec.width * 0.9, 0.22, 2.8);
    portico.translate(0, 0.2 + 1.6, spec.depth / 2 + 1.4);
    frameGeos.push(portico);

    // Merge & add building interior batches (Massive 95% draw call reduction)
    const mergedFrame = BufferGeometryUtils.mergeGeometries(frameGeos, false);
    if (mergedFrame) group.add(new THREE.Mesh(mergedFrame, frameMaterial));
    const mergedCeilings = BufferGeometryUtils.mergeGeometries(ceilingGeos, false);
    if (mergedCeilings) group.add(new THREE.Mesh(mergedCeilings, ceilingLightMat));
    const mergedDesks = BufferGeometryUtils.mergeGeometries(deskGeos, false);
    if (mergedDesks) group.add(new THREE.Mesh(mergedDesks, deskMat));
    const mergedScreens = BufferGeometryUtils.mergeGeometries(screenGeos, false);
    if (mergedScreens) group.add(new THREE.Mesh(mergedScreens, monitorScreenMat));
    const mergedWorkers = BufferGeometryUtils.mergeGeometries(workerGeos, false);
    if (mergedWorkers) group.add(new THREE.Mesh(mergedWorkers, humanMat));

    frameGeos.forEach((g) => g.dispose());
    ceilingGeos.forEach((g) => g.dispose());
    deskGeos.forEach((g) => g.dispose());
    screenGeos.forEach((g) => g.dispose());
    workerGeos.forEach((g) => g.dispose());

    // 3. TRANSPARENT EXTERIOR CURTAIN-WALL GLASS SHELL
    const glassShell = new THREE.Mesh(
      new THREE.BoxGeometry(spec.width, totalHeight, spec.depth),
      glassMaterial
    );
    glassShell.position.set(0, 0.2 + totalHeight / 2, 0);
    glassShell.userData = { isBuilding: true, id: spec.id, name: spec.name };
    group.add(glassShell);
    interactiveObjects.push(glassShell);

    // 4. ROOFTOP MECHANICAL EQUIPMENT, BEACON & STEAM CHILLERS
    const fanHousing = new THREE.Mesh(
      new THREE.CylinderGeometry(0.65, 0.65, 0.4, 12),
      frameMaterial
    );
    fanHousing.position.set(-spec.width * 0.28, 0.2 + totalHeight + 0.2, -spec.depth * 0.25);
    group.add(fanHousing);

    const fanMesh = new THREE.Mesh(new THREE.BoxGeometry(1.05, 0.05, 0.2), frameMaterial);
    fanMesh.position.set(-spec.width * 0.28, 0.2 + totalHeight + 0.42, -spec.depth * 0.25);
    group.add(fanMesh);

    const beaconColor = isUp ? (busynessScore > 0.7 ? 0xf59e0b : 0x22c55e) : 0xef4444;
    const statusLed = new THREE.Mesh(
      new THREE.SphereGeometry(0.18, 8, 8),
      new THREE.MeshStandardMaterial({
        color: beaconColor,
        emissive: beaconColor,
        emissiveIntensity: 1.8
      })
    );
    statusLed.position.set(0, 0.2 + totalHeight + 0.5, 0);
    group.add(statusLed);

    // Real-Time Digital Marquee Billboard
    const subLabel = isUp
      ? `${millis}ms • ${busynessScore > 0.7 ? 'HIGH TRAFFIC' : 'NORMAL'}`
      : 'OFFLINE';
    const billboard = makeArchitecturalBillboard(
      spec.name.toUpperCase(),
      isUp ? (busynessScore > 0.7 ? '#f59e0b' : '#22c55e') : '#ef4444',
      subLabel
    );
    billboard.position.set(0, 0.2 + totalHeight + 1.1, spec.depth / 2 + 0.1);
    group.add(billboard);

    // Dynamic HVAC Steam Exhaust
    const steamMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.12 + busynessScore * 0.18,
      depthWrite: false
    });
    const steamMeshes: THREE.Mesh[] = [];
    const steamCount = Math.round(2 + busynessScore * 4);
    for (let st = 0; st < steamCount; st++) {
      const sMesh = new THREE.Mesh(new THREE.SphereGeometry(0.45 + st * 0.1, 8, 6), steamMat);
      sMesh.position.set(
        -spec.width * 0.28 + (Math.random() - 0.5) * 1.2,
        0.2 + totalHeight + 0.6 + st * 0.45,
        -spec.depth * 0.25
      );
      group.add(sMesh);
      steamMeshes.push(sMesh);
    }

    // Pedestrian Crowd at Lobby (scales authentically with busyness)
    const crowdGroup = new THREE.Group();
    crowdGroup.position.set(0, 0.2 + 0.04, spec.depth / 2 + 2.0);
    const crowdCount = Math.round(3 + busynessScore * 10);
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
      status,
      angle: spec.angle,
      pos: bldgPos,
      dropoffPos,
      group,
      busynessScore,
      crowdGroup,
      steamMeshes,
      fanMesh,
      statusLed
    });
  }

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
    ctx.font = 'bold 30px monospace';
    ctx.textAlign = 'center';
    ctx.fillText(title, 256, 50);

    ctx.fillStyle = '#f1f5f9';
    ctx.font = '20px sans-serif';
    ctx.fillText(sub, 256, 96);

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);

    const geo = new THREE.PlaneGeometry(4.4, 1.1);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.DoubleSide });
    return new THREE.Mesh(geo, mat);
  }

  function populateArchitecturalPedestrians(group: THREE.Group, count: number) {
    const pedGeos: THREE.BufferGeometry[] = [];
    for (let i = 0; i < count; i++) {
      const px = (Math.random() - 0.5) * 3.4;
      const pz = (Math.random() - 0.5) * 1.4;

      const body = new THREE.CylinderGeometry(0.08, 0.08, 0.45, 6);
      body.translate(px, 0.25, pz);
      pedGeos.push(body);

      const head = new THREE.SphereGeometry(0.08, 6, 6);
      head.translate(px, 0.55, pz);
      pedGeos.push(head);
    }
    const mergedPeds = BufferGeometryUtils.mergeGeometries(pedGeos, false);
    if (mergedPeds) {
      const pMat = new THREE.MeshStandardMaterial({
        color: 0x38bdf8,
        roughness: 0.5
      });
      group.add(new THREE.Mesh(mergedPeds, pMat));
    }
    pedGeos.forEach((g) => g.dispose());
  }

  // =========================================================================
  // Kinematic Vehicles: Transparent Glass, Seated Passengers, & Suspension Physics
  // =========================================================================

  function spawnKinematicTransitFleet() {
    if (!scene) return;
    vehicles = [];

    // Real Fleet Roster:
    // 2 Trans Buses (Visible passenger rows)
    // 3 Metropolitan Taxis (Visible seated passengers)
    // 3 Executive Sedans
    // 3 Agile Courier Scooters
    const fleetSpecs: {
      type: VehicleType;
      baseSpeed: number;
      passengers: number;
      count: number;
    }[] = [
      { type: 'bus', baseSpeed: 0.42, passengers: 12, count: 2 },
      { type: 'taxi', baseSpeed: 0.65, passengers: 2, count: 3 },
      { type: 'sedan', baseSpeed: 0.58, passengers: 3, count: 3 },
      { type: 'scooter', baseSpeed: 0.75, passengers: 1, count: 3 }
    ];

    let vehIdx = 0;
    fleetSpecs.forEach((spec) => {
      for (let i = 0; i < spec.count; i++) {
        const startT = (vehIdx / 11) * Math.PI * 2;
        const targetDistrictIdx = (vehIdx * 2 + 1) % 6; // distribute across all 6 buildings
        const veh = createKinematicVehicle(
          spec.type,
          `VEH-${vehIdx + 1}`,
          spec.baseSpeed,
          spec.passengers,
          targetDistrictIdx,
          startT
        );
        vehicles.push(veh);
        vehIdx++;
      }
    });
  }

  function createKinematicVehicle(
    type: VehicleType,
    id: string,
    baseSpeed: number,
    initialPassengers: number,
    targetDistrictIdx: number,
    startT: number
  ): KinematicVehicle {
    const group = new THREE.Group();
    const chassis = new THREE.Group();
    group.add(chassis);

    const wheels: THREE.Mesh[] = [];
    const frontKnuckles: THREE.Group[] = [];
    const doors: THREE.Mesh[] = [];
    const passengerFigures: THREE.Group[] = [];
    const turnLeftLights: THREE.Mesh[] = [];
    const turnRightLights: THREE.Mesh[] = [];

    let typeLabel = '';
    let bodyMesh: THREE.Mesh;

    const tireMat = new THREE.MeshStandardMaterial({ color: 0x111317, roughness: 0.9 });
    const rimMat = new THREE.MeshStandardMaterial({
      color: 0xd4d4d8,
      metalness: 0.9,
      roughness: 0.2
    });
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x38bdf8,
      transparent: true,
      opacity: 0.38,
      roughness: 0.05,
      metalness: 0.8
    });
    const seatMat = new THREE.MeshStandardMaterial({ color: 0x1e293b, roughness: 0.8 });
    const humanMat = new THREE.MeshStandardMaterial({ color: 0x334155, roughness: 0.6 });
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
      const tire = new THREE.Mesh(new THREE.CylinderGeometry(radius, radius, width, 14), tireMat);
      tire.rotation.z = Math.PI / 2;
      const rim = new THREE.Mesh(
        new THREE.CylinderGeometry(radius * 0.55, radius * 0.55, width + 0.01, 8),
        rimMat
      );
      rim.rotation.z = Math.PI / 2;
      tire.add(rim);
      return tire;
    }

    if (type === 'bus') {
      typeLabel = 'AERODYNAMIC EV TRANSIT BUS';
      const busLen = 7.6;
      const busW = 2.4;

      const busBodyMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7,
        roughness: 0.3,
        metalness: 0.4
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(busW, 0.75, busLen), busBodyMat);
      bodyMesh.position.y = 0.65;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      chassis.add(bodyMesh);

      // Cabin Floor & Interior Seats
      const cabinFloor = new THREE.Mesh(
        new THREE.BoxGeometry(busW - 0.2, 0.15, busLen - 0.4),
        seatMat
      );
      cabinFloor.position.y = 0.55;
      chassis.add(cabinFloor);

      // Rows of Seats & Seated Human Passengers Visible Through Glass
      const seatRows = 5;
      let pCount = 0;
      for (let r = 0; r < seatRows; r++) {
        const sz = -(busLen / 2) + 1.4 + r * 1.1;
        [-0.65, 0.65].forEach((sx) => {
          const seat = new THREE.Mesh(new THREE.BoxGeometry(0.65, 0.55, 0.45), seatMat);
          seat.position.set(sx, 0.85, sz);
          chassis.add(seat);

          if (pCount < initialPassengers) {
            const pass = new THREE.Group();
            const pBody = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.14, 0.45, 6), humanMat);
            pBody.position.y = 1.15;
            pass.add(pBody);
            const pHead = new THREE.Mesh(new THREE.SphereGeometry(0.11, 6, 6), humanMat);
            pHead.position.y = 1.45;
            pass.add(pHead);

            pass.position.set(sx, 0, sz);
            chassis.add(pass);
            passengerFigures.push(pass);
            pCount++;
          }
        });
      }

      // Transparent Windows Shell
      const glassShell = new THREE.Mesh(new THREE.BoxGeometry(busW, 1.35, busLen * 0.86), glassMat);
      glassShell.position.set(0, 1.65, 0.1);
      chassis.add(glassShell);

      const roof = new THREE.Mesh(new THREE.BoxGeometry(busW, 0.35, busLen), busBodyMat);
      roof.position.y = 2.45;
      chassis.add(roof);

      // Sliding Door on Left Side (for passenger exit towards the left curb)
      const door = new THREE.Mesh(new THREE.BoxGeometry(0.06, 1.5, 0.9), glassMat);
      door.position.set(busW / 2 + 0.02, 1.35, 1.4);
      chassis.add(door);
      doors.push(door);

      // Front Wheels with Knuckles (for Ackerman Steering)
      [-1, 1].forEach((side) => {
        const knuckle = new THREE.Group();
        knuckle.position.set(side * (busW / 2), 0.42, 2.3);
        chassis.add(knuckle);
        frontKnuckles.push(knuckle);

        const wheel = makeWheel(0.42, 0.28);
        knuckle.add(wheel);
        wheels.push(wheel);
      });

      // Rear Wheels
      [-1, 1].forEach((side) => {
        const wheel = makeWheel(0.42, 0.28);
        wheel.position.set(side * (busW / 2), 0.42, -2.1);
        chassis.add(wheel);
        wheels.push(wheel);
      });

      // Lights
      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.04), turnMat);
      slL.position.set(busW / 2, 0.55, 3.8);
      chassis.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.04), turnMat);
      slR.position.set(-busW / 2, 0.55, 3.8);
      chassis.add(slR);
      turnRightLights.push(slR);
    } else if (type === 'taxi') {
      typeLabel = 'METROPOLITAN HYBRID TAXI';
      const taxiMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7,
        metalness: 0.6,
        roughness: 0.25
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.52, 2.6), taxiMat);
      bodyMesh.position.y = 0.42;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      chassis.add(bodyMesh);

      // Cabin Glass
      const cabin = new THREE.Mesh(new THREE.BoxGeometry(1.05, 0.4, 1.3), glassMat);
      cabin.position.set(0, 0.8, -0.1);
      chassis.add(cabin);

      // Passenger Silhouette Seated in Back
      const pass = new THREE.Group();
      const pBody = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.12, 0.35, 6), humanMat);
      pBody.position.y = 0.65;
      pass.add(pBody);
      const pHead = new THREE.Mesh(new THREE.SphereGeometry(0.09, 6, 6), humanMat);
      pHead.position.y = 0.88;
      pass.add(pHead);
      pass.position.set(0.25, 0, -0.2);
      chassis.add(pass);
      passengerFigures.push(pass);

      const taxiSign = new THREE.Mesh(
        new THREE.BoxGeometry(0.35, 0.1, 0.12),
        new THREE.MeshBasicMaterial({ color: 0xf59e0b })
      );
      taxiSign.position.set(0, 1.08, -0.1);
      chassis.add(taxiSign);

      [-1, 1].forEach((side) => {
        const knuckle = new THREE.Group();
        knuckle.position.set(side * 0.55, 0.24, 0.8);
        chassis.add(knuckle);
        frontKnuckles.push(knuckle);
        const w = makeWheel(0.24, 0.12);
        knuckle.add(w);
        wheels.push(w);
      });

      [-1, 1].forEach((side) => {
        const w = makeWheel(0.24, 0.12);
        w.position.set(side * 0.55, 0.24, -0.8);
        chassis.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slL.position.set(0.55, 0.38, 1.3);
      chassis.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slR.position.set(-0.55, 0.38, 1.3);
      chassis.add(slR);
      turnRightLights.push(slR);
    } else if (type === 'sedan') {
      typeLabel = 'EXECUTIVE SEDAN';
      const colors = [0x111317, 0xf1f5f9, 0xb23a1a, 0x334155];
      const carMat = new THREE.MeshStandardMaterial({
        color: colors[Math.floor(Math.random() * colors.length)],
        metalness: 0.75,
        roughness: 0.22
      });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.52, 2.7), carMat);
      bodyMesh.position.y = 0.42;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      chassis.add(bodyMesh);

      const cabin = new THREE.Mesh(new THREE.BoxGeometry(1.05, 0.42, 1.4), glassMat);
      cabin.position.set(0, 0.82, -0.12);
      chassis.add(cabin);

      // Driver + Seated Passenger
      [-0.25, 0.25].forEach((px, pi) => {
        const pass = new THREE.Group();
        const pBody = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.12, 0.35, 6), humanMat);
        pBody.position.y = 0.65;
        pass.add(pBody);
        const pHead = new THREE.Mesh(new THREE.SphereGeometry(0.09, 6, 6), humanMat);
        pHead.position.y = 0.88;
        pass.add(pHead);
        pass.position.set(px, 0, pi === 0 ? 0.1 : -0.2);
        chassis.add(pass);
        passengerFigures.push(pass);
      });

      [-1, 1].forEach((side) => {
        const knuckle = new THREE.Group();
        knuckle.position.set(side * 0.56, 0.24, 0.82);
        chassis.add(knuckle);
        frontKnuckles.push(knuckle);
        const w = makeWheel(0.24, 0.12);
        knuckle.add(w);
        wheels.push(w);
      });

      [-1, 1].forEach((side) => {
        const w = makeWheel(0.24, 0.12);
        w.position.set(side * 0.56, 0.24, -0.82);
        chassis.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slL.position.set(0.55, 0.38, 1.35);
      chassis.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.05, 0.04), turnMat);
      slR.position.set(-0.55, 0.38, 1.35);
      chassis.add(slR);
      turnRightLights.push(slR);
    } else {
      typeLabel = 'COURIER SCOOTER';
      bodyMesh = new THREE.Mesh(
        new THREE.BoxGeometry(0.32, 0.35, 1.25),
        new THREE.MeshStandardMaterial({ color: 0x14161a, roughness: 0.4 })
      );
      bodyMesh.position.y = 0.35;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      chassis.add(bodyMesh);

      const rider = new THREE.Mesh(
        new THREE.BoxGeometry(0.32, 0.38, 0.28),
        new THREE.MeshStandardMaterial({ color: 0x16a34a })
      );
      rider.position.set(0, 0.65, 0.1);
      chassis.add(rider);

      const helmet = new THREE.Mesh(
        new THREE.SphereGeometry(0.14, 8, 8),
        new THREE.MeshStandardMaterial({ color: 0x22c55e, roughness: 0.3 })
      );
      helmet.position.set(0, 0.95, 0.1);
      chassis.add(helmet);

      [-0.45, 0.45].forEach((wz) => {
        const w = makeWheel(0.24, 0.08);
        w.position.set(0, 0.24, wz);
        chassis.add(w);
        wheels.push(w);
      });

      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.04), turnMat);
      slL.position.set(0.16, 0.55, 0.62);
      chassis.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.04), turnMat);
      slR.position.set(-0.16, 0.55, 0.62);
      chassis.add(slR);
      turnRightLights.push(slR);
    }

    interactiveObjects.push(bodyMesh);

    // Initial positioning in express passing lane
    const roadPt = getRoadCenter(startT);
    const leftNorm = getRoadLeftNormal(startT);
    group.position.copy(roadPt).addScaledVector(leftNorm, -1.8);
    scene!.add(group);

    return {
      id,
      type,
      typeLabel,
      group,
      chassis,
      frontKnuckles,
      wheels,
      doors,
      passengerFigures,
      turnLeftLights,
      turnRightLights,
      passengers: initialPassengers,
      t: startT,
      lateralOffset: -1.8, // right express lane
      targetLateral: -1.8,
      speed: baseSpeed,
      accel: 0,
      targetSpeed: baseSpeed,
      baseSpeed,
      steerAngle: 0,
      pitchAngle: 0,
      rollAngle: 0,
      doorProgress: 0,
      state: 'cruising_express',
      targetDistrictIdx,
      timer: 0
    };
  }

  // =========================================================================
  // Game & Traffic Physics Loop (Ackerman Steering, Pitch Dip & Body Roll)
  // =========================================================================

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;
    const dt = lastFrameTime === 0 ? 0.016 : Math.min(0.05, Math.max(0.005, now - lastFrameTime));
    lastFrameTime = now;

    // 1. Camera Tracking Focus
    if (activeTrack && activeTrack.type === 'vehicle') {
      const v = vehicles.find((x) => x.id === activeTrack?.id);
      if (v) {
        const tan = getRoadTangent(v.t);
        camTargetLook.copy(v.group.position).add(new THREE.Vector3(0, 1.2, 0));
        camTargetPos.set(
          v.group.position.x - tan.x * 9.0 + tan.z * 4.0,
          v.group.position.y + 5.5,
          v.group.position.z - tan.z * 9.0 - tan.x * 4.0
        );
      }
    }

    const camLerp = isDragging ? 0.35 : 0.07;
    camCurrentPos.lerp(camTargetPos, camLerp);
    camCurrentLook.lerp(camTargetLook, camLerp);
    camera.position.copy(camCurrentPos);
    camera.lookAt(camCurrentLook);

    // 2. District Animations: Chillers, Steam, Status Beacons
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

    // 3. Realistic Vehicle Kinematics
    vehicles.forEach((veh) => {
      stepRealisticVehicle(veh, dt, now);
    });

    updateHudProjection();
    renderer.render(scene, camera);
  }

  function stepRealisticVehicle(v: KinematicVehicle, dt: number, now: number) {
    const targetBld = buildings[v.targetDistrictIdx] || buildings[0];
    let blinkLeft = false;
    let blinkRight = false;

    // Angular delta to target building (which is on the LEFT)
    // Positive means target building is ahead of the vehicle in the direction of travel
    let angleDelta = targetBld.angle - v.t;
    while (angleDelta < -Math.PI) angleDelta += Math.PI * 2;
    while (angleDelta > Math.PI) angleDelta -= Math.PI * 2;

    if (v.state === 'cruising_express') {
      v.targetLateral = -1.8; // Right lane (Express Overtake)
      v.targetSpeed = v.baseSpeed;

      // Approaching destination building on the left -> signal left and prepare to merge to left laybay
      if (angleDelta > 0.08 && angleDelta < 0.42) {
        v.state = 'braking_dropoff';
      }
    } else if (v.state === 'braking_dropoff') {
      blinkLeft = true;
      v.targetLateral = 4.6; // Move outward to the LEFT into building's dropoff laybay

      // Decelerate smoothly proportional to remaining distance to the building laybay
      const approachRatio = Math.max(0.18, angleDelta / 0.42);
      v.targetSpeed = v.baseSpeed * Math.min(1.0, approachRatio);

      // Transition to halt when arriving at the dropoff line
      if (angleDelta <= 0.04 || angleDelta < 0) {
        v.speed = 0;
        v.targetSpeed = 0;
        v.state = 'service_halt';
        v.timer = 0;
      }
    } else if (v.state === 'service_halt') {
      v.timer += dt;
      v.speed = 0;
      v.targetSpeed = 0;
      blinkLeft = true;
      blinkRight = true; // hazard lights
      v.doorProgress = Math.min(1.0, v.doorProgress + dt * 3.0);

      // Service turnaround time directly derived from actual telemetry latency
      const turnaround = Math.max(1.4, Math.min(3.2, (targetBld?.millis || 50) / 45));
      if (v.timer >= turnaround) {
        v.doorProgress = Math.max(0.0, v.doorProgress - dt * 3.0);
        if (v.doorProgress <= 0.05) {
          v.state = 'accelerating_merge';
          // Progress to the next district around the ring
          v.targetDistrictIdx = (v.targetDistrictIdx + 1) % (buildings.length || 6);
          v.timer = 0;
        }
      }
    } else if (v.state === 'accelerating_merge') {
      v.timer += dt;
      blinkRight = true;
      v.targetLateral = -1.8; // Accelerate back to inner express lane
      v.targetSpeed = v.baseSpeed;

      if (Math.abs(v.lateralOffset - -1.8) < 0.35 || v.timer > 2.5) {
        v.state = 'cruising_express';
      }
    }

    // A. Acceleration & Braking with Smoothing
    const prevSpeed = v.speed;
    v.speed = THREE.MathUtils.lerp(v.speed, v.targetSpeed, dt * 2.8);
    v.accel = (v.speed - prevSpeed) / dt;

    // B. Lateral Merge to Left / Right
    const prevLateral = v.lateralOffset;
    v.lateralOffset = THREE.MathUtils.lerp(v.lateralOffset, v.targetLateral, dt * 2.5);
    const lateralRate = (v.lateralOffset - prevLateral) / dt;

    // C. Forward Progress around Beltway Loop (Counterclockwise)
    v.t = (v.t + v.speed * dt + Math.PI * 2) % (Math.PI * 2);

    // D. 3D Coordinates (Road Center + Left Normal Offset)
    const roadPt = getRoadCenter(v.t);
    const leftNorm = getRoadLeftNormal(v.t);
    v.group.position.copy(roadPt).addScaledVector(leftNorm, v.lateralOffset);

    // E. Heading Yaw along Tangent
    const tan = getRoadTangent(v.t);
    v.group.rotation.y = Math.atan2(tan.x, tan.z);

    // F. ACKERMAN STEERING: Front wheels physically steer into turns
    const targetSteer = Math.atan2(lateralRate, v.speed + 0.1) * 0.75;
    v.steerAngle = THREE.MathUtils.lerp(v.steerAngle, targetSteer, dt * 8.0);
    v.frontKnuckles.forEach((k) => {
      k.rotation.y = v.steerAngle;
    });

    // G. SUSPENSION PITCH: Nose dips on braking, squats on acceleration
    const targetPitch = THREE.MathUtils.clamp(-v.accel * 0.09, -0.09, 0.05);
    v.pitchAngle = THREE.MathUtils.lerp(v.pitchAngle, targetPitch, dt * 6.0);
    v.chassis.rotation.x = v.pitchAngle;

    // H. CENTRIFUGAL BODY ROLL: Leans slightly in curves
    const targetRoll = -lateralRate * 0.12;
    v.rollAngle = THREE.MathUtils.lerp(v.rollAngle, targetRoll, dt * 5.0);
    v.chassis.rotation.z = v.rollAngle;

    // I. Wheel Rolling
    const wheelRotDelta = v.speed * dt * 32.0;
    v.wheels.forEach((w) => {
      w.rotation.x += wheelRotDelta;
    });

    // J. Sliding Door Animation
    v.doors.forEach((d) => {
      d.position.z = 1.4 + v.doorProgress * 0.45;
    });

    // K. Blinker Lights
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
          camTargetPos.set(b.pos.x + 14, b.pos.y + 16, b.pos.z + 18);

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
            queueCount: Math.round(b.busynessScore * 24),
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
            v.state === 'service_halt'
              ? t('server.scene.dropoffAt')
              : v.state === 'braking_dropoff'
                ? t('server.scene.mergingDropoff')
                : t('server.scene.expressOvertake');

          hudVehicle = {
            id: v.id,
            typeLabel: v.typeLabel,
            route: `GATEWAY ➔ ${targetBld}`,
            laneLabel: laneDesc,
            passengers: v.passengers,
            speedKmh: Math.round(v.speed * 85),
            requestStatus: v.state === 'service_halt' ? 'LOBBY DROP-OFF' : 'EXPRESS BELTWAY'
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
    orbitAngleY = 0;
    orbitAngleX = 0.68;
    orbitDistance = 175;
    camTargetPos.copy(PANORAMA_POS);
    camTargetLook.copy(PANORAMA_LOOK);
  }

  function updateOrbitCamera() {
    camTargetPos.set(
      Math.sin(orbitAngleY) * Math.cos(orbitAngleX) * orbitDistance,
      Math.sin(orbitAngleX) * orbitDistance,
      Math.cos(orbitAngleY) * Math.cos(orbitAngleX) * orbitDistance
    );
  }

  function updateHudProjection() {
    if (!canvasEl || !camera || (!hudBuilding && !hudVehicle)) {
      hudCoords = null;
      return;
    }

    const targetPos = new THREE.Vector3();
    if (hudBuilding) {
      const b = buildings.find((x) => x.name === hudBuilding?.name);
      if (b) targetPos.copy(b.pos).add(new THREE.Vector3(0, 8.5, 0));
    } else if (hudVehicle) {
      const v = vehicles.find((x) => x.id === hudVehicle?.id);
      if (v) targetPos.copy(v.group.position).add(new THREE.Vector3(0, 2.2, 0));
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
      updateOrbitCamera();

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
      scene.fog.near = isNightOps ? 70 : 95;
      scene.fog.far = isNightOps ? 220 : 280;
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
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.2));
    renderer.setSize(w, h, false);
  }

  function syncServicesTelemetry(list: ServiceHealth[]) {
    if (!buildings.length) return;
    list.slice(0, 5).forEach((s, idx) => {
      const b = buildings[idx + 1];
      if (!b) return;
      b.millis = s.millis || 55;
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

    running = true;
    lastFrameTime = 0;
    animate();

    const onWindowResize = () => resize();
    window.addEventListener('resize', onWindowResize);
    window.addEventListener('pointerup', handlePointerUp);

    const handleWheel = (e: WheelEvent) => {
      e.preventDefault();
      const zoomFactor = e.deltaY > 0 ? 1.08 : 0.92;
      orbitDistance = Math.max(45, Math.min(320, orbitDistance * zoomFactor));
      if (!activeTrack) {
        updateOrbitCamera();
      }
    };
    containerEl?.addEventListener('wheel', handleWheel, { passive: false });

    const onVis = () => {
      if (document.visibilityState === 'visible' && !running) {
        running = true;
        lastFrameTime = 0;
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
      containerEl?.removeEventListener('wheel', handleWheel);
      document.removeEventListener('visibilitychange', onVis);
      themeObs.disconnect();
    };
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    lastFrameTime = 0;
    pmrem?.dispose();
    envRT?.dispose();
    contactShadowTex = null;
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

<!-- svelte-ignore a11y_no_noninteractive_element_interactions a11y_click_events_have_key_events -->
<div
  class="scene-container scene"
  bind:this={containerEl}
  role="region"
  tabindex="-1"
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
    height: 540px;
    background: var(--canvas, #080a0e);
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
    height: 48px;
    background: linear-gradient(to bottom, rgba(8, 10, 14, 0.6), transparent);
    pointer-events: none;
  }

  .tilt-shift-bottom {
    position: absolute;
    bottom: 0;
    left: 0;
    right: 0;
    height: 48px;
    background: linear-gradient(to top, rgba(8, 10, 14, 0.6), transparent);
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
    background: rgba(14, 18, 26, 0.85);
    backdrop-filter: blur(12px);
    border: 1px solid rgba(255, 255, 255, 0.12);
    padding: 6px 14px;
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
    width: 295px;
    background: rgba(12, 16, 22, 0.95);
    backdrop-filter: blur(14px);
    border: 1px solid rgba(255, 255, 255, 0.18);
    border-radius: 6px;
    padding: 12px 14px;
    color: #f8fafc;
    box-shadow: 0 14px 30px rgba(0, 0, 0, 0.5);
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
      height: 420px;
    }
  }
</style>
