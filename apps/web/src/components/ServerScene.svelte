<script lang="ts">
  /**
   * Peta Operasi 3D Fond — "Indonesian Urban Transit & Multi-Service Traffic Diorama".
   *
   * Konsep:
   * - Simulasi lalu lintas kota nyata dengan orientasi Indonesia: Mengemudi di sebelah KIRI (Left-Hand Traffic, Setir Kanan).
   * - Jalan raya boulevard dual-carriageway (2 lajur per arah):
   *   * Lajur Kiri: Lajur lambat, merapat ke halte/drop-off gedung untuk loading/unloading penumpang (request payload).
   *   * Lajur Kanan: Lajur cepat / express overtake untuk melesat kencang setelah menyelesaikan request.
   * - 6 Bangunan Utama:
   *   1. Central Gateway HQ Tower (Pusat Router, Datacenter Core, Traffic Origin).
   *   2. Lima Gedung Aplikasi / Services (mis. Qouver API, KRAN Web, SDS, Skyward, Majadu).
   * - Visual Tingkat Kesibukan / Chaos:
   *   * Gedung sibuk (latency tinggi / banyak request) menampilkan antrean kendaraan di laybay drop-off,
   *     kerumunan penumpang di halte, uap server rooftop mengepul kencang, dan lampu indikator amber/merah.
   * - Armada Kendaraan Urban Beragam:
   *   * City Trans Bus (batch request payload), Taksi Kota (direct HTTP), Mobil Pribadi, dan Ojek Online (micro ping / healthz).
   * - Interaktivitas & Kamera:
   *   * Default: Bird's-eye panoramic view yang jauh, menggambarkan bentang kota yang luas.
   *   * Klik Kendaraan: Kamera smooth-zoom & auto-track mengikuti pergerakan kendaraan + info detail.
   *   * Klik Gedung: Kamera smooth-zoom ke gedung tersebut + info metrik & tingkat kesibukan.
   *   * Klik area bebas: Reset kembali ke panorama kota default.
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

  // Target Inspeksi / Tracking Kamera
  type TrackTarget =
    { type: 'building'; id: string; name: string } | { type: 'vehicle'; id: string } | null;

  let activeTrack = $state<TrackTarget>(null);

  // HUD Info Dinamis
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

  // Kamera: Posisi Panorama Jauh (Default)
  const PANORAMA_POS = new THREE.Vector3(0, 36, 44);
  const PANORAMA_LOOK = new THREE.Vector3(0, 1.2, 0);

  let camCurrentPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camTargetPos = new THREE.Vector3().copy(PANORAMA_POS);
  let camCurrentLook = new THREE.Vector3().copy(PANORAMA_LOOK);
  let camTargetLook = new THREE.Vector3().copy(PANORAMA_LOOK);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitAngleY = 0;
  let orbitAngleX = 0.65;
  let orbitDistance = 56;

  // Sumber Cahaya & Decal Pools
  let sunLight: THREE.DirectionalLight | null = null;
  let skyFillLight: THREE.DirectionalLight | null = null;
  let ambientLight: THREE.AmbientLight | null = null;
  let streetlightPools: THREE.Mesh[] = [];

  // Objek Interaktif & Tekstur
  let interactiveObjects: THREE.Object3D[] = [];
  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2(-999, -999);
  let generatedTextures: THREE.Texture[] = [];

  // Palet Warna & Tema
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
        ? new THREE.Color('#0b0c0e')
        : cssColor('--canvas', isDocDark ? '#141518' : '#eef1f5'),
      ground: isNightOps ? 0x121417 : isDocDark ? 0x181a1e : 0xd8dde4,
      roadAsphalt: isNightOps ? 0x141518 : isDocDark ? 0x1c1e22 : 0x2e3238,
      roadMarking: 0xf4f1ea,
      safetyYellow: 0xf59e0b,
      sidewalk: isNightOps ? 0x1e2126 : isDocDark ? 0x282c33 : 0xbfc6cf,
      curb: isNightOps ? 0x2b2f38 : 0x9fa7b2,
      buildingWall: isNightOps ? 0x181b20 : isDocDark ? 0x23272f : 0xf1f3f6,
      buildingGlass: isNightOps ? 0x203248 : 0x7aa5cf
    };
  }

  // =========================================================================
  // Struktur Gedung (Central Gateway HQ + 5 App Services)
  // =========================================================================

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
    busynessScore: number; // 0 (tenang) s/d 1.0 (sangat sibuk / chaos)
    crowdGroup: THREE.Group;
    steamMeshes: THREE.Mesh[];
    fanMesh?: THREE.Mesh;
    statusLed: THREE.Mesh;
    billboardTextCanvas?: HTMLCanvasElement;
    billboardTexture?: THREE.CanvasTexture;
  };

  let buildings: BuildingNode[] = [];

  // =========================================================================
  // Struktur Kendaraan (Bus, Taksi, Mobil Pribadi, Ojek Online)
  // =========================================================================

  type VehicleType = 'bus' | 'taxi' | 'car' | 'bike';

  type VehicleEntity = {
    id: string;
    type: VehicleType;
    typeLabel: string;
    group: THREE.Group;
    bodyMesh: THREE.Mesh;
    wheels: THREE.Mesh[];
    headlights: THREE.Mesh[];
    taillights: THREE.Mesh[];
    turnLeftLights: THREE.Mesh[];
    turnRightLights: THREE.Mesh[];
    state:
      | 'cruising_west' // lajur jalan tol / express
      | 'merging_to_service' // bersiap belok ke lajur drop-off
      | 'at_dropoff' // berhenti di depan lobi/halte gedung
      | 'merging_to_express' // akselerasi kembali ke lajur cepat
      | 'cruising_east' // melesat kembali ke arah HQ
      | 'uturn';
    targetBuildingIdx: number;
    progress: number;
    speed: number;
    baseSpeed: number;
    timer: number;
    passengers: number;
    pos: THREE.Vector3;
    targetPos: THREE.Vector3;
    yaw: number;
    wheelTurn: number;
  };

  let vehicles: VehicleEntity[] = [];

  // =========================================================================
  // Koordinat Geometri Jalan Raya & Lajur (Orientasi Indonesia)
  // =========================================================================
  //
  // Jalan raya membentang sepanjang X (-34 s/d +34).
  // Sisi Selatan (Z > 0): Arah ke Barat (X menurun)
  //   - Lajur Cepat / Kanan: Z = +1.6
  //   - Lajur Lambat / Kiri: Z = +3.6
  //   - Drop-off Laybay Gedung: Z = +5.8
  //
  // Sisi Utara (Z < 0): Arah ke Timur (X naik)
  //   - Lajur Cepat / Kanan: Z = -1.6
  //   - Lajur Lambat / Kiri: Z = -3.6
  //   - Drop-off Laybay HQ: Z = -6.0

  const ROAD_WEST_END = -30.0;
  const ROAD_EAST_END = 30.0;
  const LANE_FAST_SOUTH = 1.7;
  const LANE_SLOW_SOUTH = 3.8;
  const LANE_DROPOFF_SOUTH = 5.9;

  const LANE_FAST_NORTH = -1.7;
  const LANE_SLOW_NORTH = -3.8;
  const LANE_DROPOFF_NORTH = -6.0;

  // =========================================================================
  // Pembangunan Scene Utama
  // =========================================================================

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 45 : 65, isNightOps ? 140 : 180);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 480;

    camera = new THREE.PerspectiveCamera(34, w / h, 0.1, 300);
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

    // Pencahayaan Utama (Optimal 60 FPS)
    sunLight = new THREE.DirectionalLight(0xfffaed, 2.3);
    sunLight.position.set(28, 42, 28);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 5;
    sunLight.shadow.camera.far = 120;
    sunLight.shadow.camera.left = -38;
    sunLight.shadow.camera.right = 38;
    sunLight.shadow.camera.top = 38;
    sunLight.shadow.camera.bottom = -38;
    sunLight.shadow.bias = -0.0005;
    scene.add(sunLight);

    skyFillLight = new THREE.DirectionalLight(0xdce7f5, 0.75);
    skyFillLight.position.set(-24, 22, -18);
    scene.add(skyFillLight);

    ambientLight = new THREE.AmbientLight(0xffffff, 0.45);
    scene.add(ambientLight);

    // Bangun Lingkungan Kota & Jalan Raya
    buildUrbanGroundAndRoadways();
    buildStreetLightingAndTrees();
    buildSixDistrictBuildings();
    spawnUrbanVehicles();

    applyLightingMode();
  }

  /**
   * Pembangunan Dasar Tanah Kota, Aspal Jalan Raya 2 Lajur Tiap Arah, dan Trotoar.
   */
  function buildUrbanGroundAndRoadways() {
    if (!scene) return;
    const { ground, roadAsphalt, sidewalk, roadMarking, curb } = themeInfo();

    // 1. Dasar Lansekap Kota Luas (68x48)
    const groundGeo = new THREE.PlaneGeometry(72, 54);
    const groundMat = new THREE.MeshStandardMaterial({
      color: ground,
      roughness: 0.92,
      metalness: 0.08
    });
    const groundMesh = new THREE.Mesh(groundGeo, groundMat);
    groundMesh.rotation.x = -Math.PI / 2;
    groundMesh.position.y = -0.01;
    groundMesh.receiveShadow = true;
    scene.add(groundMesh);

    // 2. Aspal Jalan Raya Utama (Panjang 66, Lebar 10.4)
    const roadGeo = new THREE.PlaneGeometry(66, 10.8);
    const roadMat = new THREE.MeshStandardMaterial({
      color: roadAsphalt,
      roughness: 0.85,
      metalness: 0.15
    });
    const roadMesh = new THREE.Mesh(roadGeo, roadMat);
    roadMesh.rotation.x = -Math.PI / 2;
    roadMesh.position.set(0, 0.005, 0);
    roadMesh.receiveShadow = true;
    scene.add(roadMesh);

    // 3. Median Jalan Tengah (Separator Jalur Berumput & Pohon Peneduh)
    const medianMat = new THREE.MeshStandardMaterial({ color: 0x2d4a22, roughness: 0.9 });
    const medianCurbMat = new THREE.MeshStandardMaterial({ color: curb, roughness: 0.7 });

    const medianMesh = new THREE.Mesh(new THREE.BoxGeometry(60, 0.12, 1.0), medianMat);
    medianMesh.position.set(0, 0.06, 0);
    medianMesh.receiveShadow = true;
    scene.add(medianMesh);

    const medianBorder = new THREE.Mesh(new THREE.BoxGeometry(60.2, 0.14, 1.12), medianCurbMat);
    medianBorder.position.set(0, 0.05, 0);
    scene.add(medianBorder);

    // 4. Marka Jalan Putih & Kuning (Garis Lajur & Pembatas)
    const markMat = new THREE.MeshBasicMaterial({ color: roadMarking });
    const yellowMat = new THREE.MeshBasicMaterial({ color: 0xf59e0b });

    // Garis putus-putus pembatas lajur cepat & lajur lambat (South: Z = 2.75, North: Z = -2.75)
    [2.75, -2.75].forEach((lz) => {
      for (let x = -28; x <= 28; x += 3.2) {
        const stripe = new THREE.Mesh(new THREE.PlaneGeometry(1.6, 0.12), markMat);
        stripe.rotation.x = -Math.PI / 2;
        stripe.position.set(x, 0.012, lz);
        scene?.add(stripe);
      }
    });

    // Garis kuning ganda tepi jalan & dropoff laybay
    [4.9, -4.9].forEach((lz) => {
      const solidLine = new THREE.Mesh(new THREE.PlaneGeometry(60, 0.14), yellowMat);
      solidLine.rotation.x = -Math.PI / 2;
      solidLine.position.set(0, 0.012, lz);
      scene?.add(solidLine);
    });

    // 5. Trotoar Pejalan Kaki (Sidewalk) di Sisi Utara & Selatan
    const sidewalkMat = new THREE.MeshStandardMaterial({
      color: sidewalk,
      roughness: 0.8,
      metalness: 0.1
    });

    // Trotoar Selatan (depan 5 gedung)
    const swSouth = new THREE.Mesh(new THREE.BoxGeometry(64, 0.14, 4.5), sidewalkMat);
    swSouth.position.set(0, 0.07, 7.8);
    swSouth.receiveShadow = true;
    scene.add(swSouth);

    // Trotoar Utara (depan Central Gateway HQ)
    const swNorth = new THREE.Mesh(new THREE.BoxGeometry(64, 0.14, 4.5), sidewalkMat);
    swNorth.position.set(0, 0.07, -7.8);
    swNorth.receiveShadow = true;
    scene.add(swNorth);

    // 6. Zebra Cross & Garis Penyeberangan di depan tiap gedung
    [-20, -10, 0, 10, 20].forEach((zx) => {
      for (let s = 0; s < 5; s++) {
        const bar = new THREE.Mesh(new THREE.PlaneGeometry(0.45, 1.8), markMat);
        bar.rotation.x = -Math.PI / 2;
        bar.position.set(zx - 1.2 + s * 0.6, 0.015, 3.8);
        scene?.add(bar);
      }
    });
  }

  /**
   * Pembangunan Tiang Lampu Jalan LED Modern dan Deretan Pohon Penghijauan Kota.
   */
  function buildStreetLightingAndTrees() {
    if (!scene) return;
    streetlightPools = [];

    const poleMat = new THREE.MeshStandardMaterial({
      color: 0x333740,
      metalness: 0.8,
      roughness: 0.3
    });
    const lampMat = new THREE.MeshBasicMaterial({ color: 0xfffaed });

    // Tiang Lampu Jalan di Median Tengah (Lampu Ganda Menghadap 2 Sisi Jalan)
    for (let x = -26; x <= 26; x += 6.5) {
      const poleGroup = new THREE.Group();
      poleGroup.position.set(x, 0.1, 0);

      const mast = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.08, 4.2, 8), poleMat);
      mast.position.y = 2.1;
      poleGroup.add(mast);

      // Lengan ganda
      const armL = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.05, 1.2), poleMat);
      armL.position.set(0, 4.1, 0);
      poleGroup.add(armL);

      // Fixture lampu & lens
      [-0.55, 0.55].forEach((lz) => {
        const fixture = new THREE.Mesh(new THREE.BoxGeometry(0.25, 0.06, 0.16), poleMat);
        fixture.position.set(0, 4.05, lz);
        poleGroup.add(fixture);

        const lens = new THREE.Mesh(new THREE.PlaneGeometry(0.22, 0.14), lampMat);
        lens.rotation.x = Math.PI / 2;
        lens.position.set(0, 4.01, lz);
        poleGroup.add(lens);

        // Projected soft ground light decal
        const pool = new THREE.Mesh(
          new THREE.CircleGeometry(2.4, 16),
          new THREE.MeshBasicMaterial({
            color: 0xfffaed,
            transparent: true,
            opacity: isNightOps ? 0.22 : 0.05,
            depthWrite: false
          })
        );
        pool.rotation.x = -Math.PI / 2;
        pool.position.set(0, 0.012, lz * 3.5);
        poleGroup.add(pool);
        streetlightPools.push(pool);
      });

      scene.add(poleGroup);
    }

    // Pohon Peneduh Tropis di Trotoar
    const trunkMat = new THREE.MeshStandardMaterial({ color: 0x4a3728, roughness: 0.9 });
    const leavesMat = new THREE.MeshStandardMaterial({ color: 0x226633, roughness: 0.65 });

    const treeX = [-25, -15, -5, 5, 15, 25];
    treeX.forEach((tx) => {
      // Pohon sisi selatan
      const treeS = new THREE.Group();
      treeS.position.set(tx, 0.14, 6.8);
      const trunkS = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.12, 1.4, 6), trunkMat);
      trunkS.position.y = 0.7;
      treeS.add(trunkS);
      const canopyS = new THREE.Mesh(new THREE.SphereGeometry(0.75, 8, 6), leavesMat);
      canopyS.position.y = 1.6;
      canopyS.scale.set(1.0, 1.25, 1.0);
      treeS.add(canopyS);
      scene?.add(treeS);

      // Pohon sisi utara
      const treeN = new THREE.Group();
      treeN.position.set(tx, 0.14, -6.8);
      const trunkN = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.12, 1.4, 6), trunkMat);
      trunkN.position.y = 0.7;
      treeN.add(trunkN);
      const canopyN = new THREE.Mesh(new THREE.SphereGeometry(0.75, 8, 6), leavesMat);
      canopyN.position.y = 1.6;
      canopyN.scale.set(1.0, 1.25, 1.0);
      treeN.add(canopyN);
      scene?.add(treeN);
    });
  }

  // =========================================================================
  // Pembangunan 6 Bangunan Utama (Central Gateway HQ + 5 App Services)
  // =========================================================================

  function buildSixDistrictBuildings() {
    if (!scene) return;
    buildings = [];
    interactiveObjects = [];

    // 1. CENTRAL GATEWAY HQ (Sisi Utara, Z = -11.5)
    buildCentralGatewayHQ();

    // 2. LIMA SERVICE BUILDINGS (Sisi Selatan, Z = +11.5)
    // Tentukan daftar 5 services dari props
    const defaultApps = [
      { name: 'Qouver API', category: 'api', url: 'https://qouver.com', millis: 48, status: 200 },
      {
        name: 'SDS Data Hub',
        category: 'api',
        url: 'https://api.qouver.com/sds',
        millis: 82,
        status: 200
      },
      {
        name: 'KRAN Cloud',
        category: 'web',
        url: 'https://kran.qouver.com',
        millis: 125,
        status: 200
      },
      {
        name: 'Skyward Core',
        category: 'api',
        url: 'https://api.qouver.com/skyward',
        millis: 64,
        status: 200
      },
      {
        name: 'Majadu Micro',
        category: 'infra',
        url: 'https://api.qouver.com/majadu',
        millis: 95,
        status: 200
      }
    ];

    const activeList = services.length >= 5 ? services.slice(0, 5) : defaultApps;
    const buildingX = [-20.0, -10.0, 0.0, 10.0, 20.0];

    activeList.forEach((s, idx) => {
      const posX = buildingX[idx];
      const posZ = 12.0;
      buildSingleAppBuilding(s, idx, new THREE.Vector3(posX, 0, posZ));
    });
  }

  /**
   * Central Gateway HQ Tower (Server Host, Request Ingress, Data Spire).
   */
  function buildCentralGatewayHQ() {
    const group = new THREE.Group();
    const hqPos = new THREE.Vector3(0, 0, -12.5);
    group.position.copy(hqPos);

    const { dark } = themeInfo();
    const hqWallColor = dark ? 0x181a20 : 0xe4e7ec;
    const glassColor = dark ? 0x38bdf8 : 0x0284c7;

    const wallMat = new THREE.MeshStandardMaterial({
      color: hqWallColor,
      roughness: 0.35,
      metalness: 0.7
    });
    const glassMat = new THREE.MeshStandardMaterial({
      color: glassColor,
      roughness: 0.15,
      metalness: 0.85
    });

    // Menara Utama Bertingkat (Tinggi 11 unit)
    const towerMesh = new THREE.Mesh(new THREE.BoxGeometry(6.4, 10.5, 4.8), wallMat);
    towerMesh.position.y = 5.25;
    towerMesh.castShadow = true;
    towerMesh.receiveShadow = true;
    towerMesh.userData = { isBuilding: true, id: 'b-hq', name: 'CENTRAL GATEWAY HQ' };
    group.add(towerMesh);
    interactiveObjects.push(towerMesh);

    // Kaca Tirai Atrium Depan (Curtain Glass Facade)
    const glassFacade = new THREE.Mesh(new THREE.PlaneGeometry(5.2, 8.8), glassMat);
    glassFacade.position.set(0, 5.0, 2.42);
    group.add(glassFacade);

    // Antenna Data Spire & Beacon di Puncak
    const spireMat = new THREE.MeshStandardMaterial({ color: 0x94a3b8, metalness: 0.9 });
    const spire = new THREE.Mesh(new THREE.CylinderGeometry(0.04, 0.12, 4.2, 8), spireMat);
    spire.position.set(0, 12.6, 0);
    group.add(spire);

    const beaconLed = new THREE.Mesh(
      new THREE.SphereGeometry(0.14, 8, 8),
      new THREE.MeshStandardMaterial({
        color: 0x22c55e,
        emissive: 0x22c55e,
        emissiveIntensity: 1.5
      })
    );
    beaconLed.position.set(0, 14.8, 0);
    group.add(beaconLed);

    // Billboard Neon "FOND GATEWAY HQ"
    const billboard = makeBuildingBillboard('FOND GATEWAY HQ', '#22c55e', 'ROUTER 100% OK');
    billboard.position.set(0, 10.2, 2.5);
    group.add(billboard);

    // Lobi & Drop-off Plaza Gerbang Masuk
    const canopyMat = new THREE.MeshStandardMaterial({ color: 0x334155, metalness: 0.8 });
    const canopy = new THREE.Mesh(new THREE.BoxGeometry(7.2, 0.25, 2.6), canopyMat);
    canopy.position.set(0, 1.4, 3.4);
    group.add(canopy);

    // Uap Datacenter Exhaust
    const steamMeshes: THREE.Mesh[] = [];
    const steamMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.18,
      depthWrite: false
    });
    for (let st = 0; st < 3; st++) {
      const sMesh = new THREE.Mesh(new THREE.SphereGeometry(0.45, 8, 6), steamMat);
      sMesh.position.set(-1.4 + st * 1.4, 10.8, -0.8);
      group.add(sMesh);
      steamMeshes.push(sMesh);
    }

    // Kerumunan Pejalan Kaki di Lobi HQ
    const crowdGroup = new THREE.Group();
    crowdGroup.position.set(0, 0.14, 3.5);
    populatePedestrianCrowd(crowdGroup, 4);
    group.add(crowdGroup);

    scene?.add(group);

    buildings.push({
      id: 'b-hq',
      name: 'CENTRAL GATEWAY HQ',
      category: 'hq',
      url: 'https://fond.internal/gateway',
      up: true,
      millis: Math.round((host?.load1 || 0.4) * 25),
      status: 200,
      pos: hqPos,
      dropoffPos: new THREE.Vector3(0, 0, LANE_DROPOFF_NORTH),
      group,
      busynessScore: 0.35,
      crowdGroup,
      steamMeshes,
      statusLed: beaconLed
    });
  }

  /**
   * Pembangunan 1 Gedung Service / App dengan Karakteristik Arsitektur & Indikator Kesibukan.
   */
  function buildSingleAppBuilding(
    s: { name: string; url?: string; millis?: number; status?: number; up?: boolean },
    idx: number,
    pos: THREE.Vector3
  ) {
    const group = new THREE.Group();
    group.position.copy(pos);

    const isUp = s.up !== false;
    const millis = s.millis || 65;
    // Busyness: skor 0.1 (tenang) s/d 1.0 (sangat sibuk / chaos)
    const busynessScore = !isUp ? 1.0 : Math.min(1.0, Math.max(0.15, millis / 240));

    // Variasi Bentuk Gedung Arsitektur Modern
    const heights = [7.5, 9.2, 8.4, 6.8, 8.8];
    const widths = [4.8, 5.2, 4.6, 5.0, 4.8];
    const bHeight = heights[idx % heights.length];
    const bWidth = widths[idx % widths.length];

    const { dark } = themeInfo();
    const wallColors = [0x1e2430, 0x22262d, 0x1b2824, 0x2b2024, 0x20262e];
    const wallColor = dark ? wallColors[idx % wallColors.length] : 0xecf0f4;

    const wallMat = new THREE.MeshStandardMaterial({
      color: wallColor,
      roughness: 0.4,
      metalness: 0.6
    });

    const bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(bWidth, bHeight, 4.4), wallMat);
    bodyMesh.position.y = bHeight / 2;
    bodyMesh.castShadow = true;
    bodyMesh.receiveShadow = true;
    bodyMesh.userData = { isBuilding: true, id: `b-app-${idx}`, name: s.name };
    group.add(bodyMesh);
    interactiveObjects.push(bodyMesh);

    // Kaca Jendela Grid Facade
    const glassMat = new THREE.MeshStandardMaterial({
      color: isUp ? 0x38bdf8 : 0xef4444,
      roughness: 0.15,
      metalness: 0.8
    });
    const glassPanel = new THREE.Mesh(
      new THREE.PlaneGeometry(bWidth * 0.82, bHeight * 0.75),
      glassMat
    );
    glassPanel.rotation.y = Math.PI;
    glassPanel.position.set(0, bHeight * 0.52, -2.22);
    group.add(glassPanel);

    // LED Status Beacon di Atap
    const beaconColor = isUp ? (busynessScore > 0.7 ? 0xf59e0b : 0x22c55e) : 0xef4444;
    const statusLed = new THREE.Mesh(
      new THREE.SphereGeometry(0.14, 8, 8),
      new THREE.MeshStandardMaterial({
        color: beaconColor,
        emissive: beaconColor,
        emissiveIntensity: 1.6
      })
    );
    statusLed.position.set(bWidth * 0.38, bHeight + 0.35, -1.2);
    group.add(statusLed);

    // Kipas Exhaust / HVAC di Atap
    const fanCasing = new THREE.Mesh(
      new THREE.CylinderGeometry(0.45, 0.45, 0.3, 12),
      new THREE.MeshStandardMaterial({ color: 0x334155, metalness: 0.8 })
    );
    fanCasing.position.set(-bWidth * 0.28, bHeight + 0.15, -1.0);
    group.add(fanCasing);

    const fanMesh = new THREE.Mesh(
      new THREE.BoxGeometry(0.75, 0.04, 0.15),
      new THREE.MeshStandardMaterial({ color: 0x94a3b8 })
    );
    fanMesh.position.set(-bWidth * 0.28, bHeight + 0.32, -1.0);
    group.add(fanMesh);

    // Papan Billboard Nama App & Status
    const billText = `${s.name.toUpperCase()}`;
    const statusText = isUp
      ? `${millis}ms • ${busynessScore > 0.7 ? 'HIGH LOAD' : 'NORMAL'}`
      : 'OFFLINE';
    const billboard = makeBuildingBillboard(
      billText,
      isUp ? (busynessScore > 0.7 ? '#f59e0b' : '#22c55e') : '#ef4444',
      statusText
    );
    billboard.rotation.y = Math.PI;
    billboard.position.set(0, bHeight + 0.8, -2.1);
    group.add(billboard);

    // Kanopi Halte / Drop-Off Bus di Depan Gedung
    const shelterMat = new THREE.MeshStandardMaterial({ color: 0x1e293b, metalness: 0.85 });
    const shelter = new THREE.Mesh(new THREE.BoxGeometry(bWidth * 0.95, 0.18, 2.2), shelterMat);
    shelter.position.set(0, 1.4, -2.8);
    group.add(shelter);

    // Uap Rooftop Data Processing (Kepulan lebih besar jika sedang chaos/sibuk)
    const steamMeshes: THREE.Mesh[] = [];
    const steamCount = Math.round(2 + busynessScore * 4);
    const steamMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.12 + busynessScore * 0.16,
      depthWrite: false
    });
    for (let st = 0; st < steamCount; st++) {
      const sMesh = new THREE.Mesh(new THREE.SphereGeometry(0.35 + st * 0.08, 8, 6), steamMat);
      sMesh.position.set(
        -bWidth * 0.28 + (Math.random() - 0.5) * 0.6,
        bHeight + 0.6 + st * 0.4,
        -1.0
      );
      group.add(sMesh);
      steamMeshes.push(sMesh);
    }

    // Kerumunan Pejalan Kaki di Halte / Lobi (Makin sibuk gedung, makin banyak penumpang mengantre!)
    const crowdGroup = new THREE.Group();
    crowdGroup.position.set(0, 0.14, -3.2);
    const crowdCount = Math.round(3 + busynessScore * 10);
    populatePedestrianCrowd(crowdGroup, crowdCount);
    group.add(crowdGroup);

    scene?.add(group);

    buildings.push({
      id: `b-app-${idx}`,
      name: s.name,
      category: 'api',
      url: s.url || '',
      up: isUp,
      millis,
      status: s.status || 200,
      pos,
      dropoffPos: new THREE.Vector3(pos.x, 0, LANE_DROPOFF_SOUTH),
      group,
      busynessScore,
      crowdGroup,
      steamMeshes,
      fanMesh,
      statusLed
    });
  }

  /**
   * Membuat Billboard LED / Marquee Teks Modern di Atas Gedung.
   */
  function makeBuildingBillboard(title: string, colorHex: string, sub: string): THREE.Mesh {
    const cv = document.createElement('canvas');
    cv.width = 512;
    cv.height = 128;
    const ctx = cv.getContext('2d')!;

    ctx.fillStyle = '#0f172a';
    ctx.fillRect(0, 0, 512, 128);

    ctx.lineWidth = 6;
    ctx.strokeStyle = colorHex;
    ctx.strokeRect(4, 4, 504, 120);

    ctx.fillStyle = colorHex;
    ctx.font = 'bold 36px monospace';
    ctx.textAlign = 'center';
    ctx.fillText(title, 256, 52);

    ctx.fillStyle = '#f8fafc';
    ctx.font = '22px sans-serif';
    ctx.fillText(sub, 256, 96);

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);

    const geo = new THREE.PlaneGeometry(3.6, 0.9);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.DoubleSide });
    return new THREE.Mesh(geo, mat);
  }

  /**
   * Menambahkan siluet kerumunan pejalan kaki / antrean penumpang di halte/lobi.
   */
  function populatePedestrianCrowd(group: THREE.Group, count: number) {
    const pedColors = [0x38bdf8, 0xf59e0b, 0x10b981, 0xef4444, 0x8b5cf6, 0xec4899];
    for (let i = 0; i < count; i++) {
      const pColor = pedColors[i % pedColors.length];
      const pMat = new THREE.MeshStandardMaterial({ color: pColor, roughness: 0.5 });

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

      ped.position.set((Math.random() - 0.5) * 3.2, 0, (Math.random() - 0.5) * 1.2);
      group.add(ped);
    }
  }

  // =========================================================================
  // Pembuatan Armada Kendaraan Urban (Bus, Taksi, Mobil, Ojek Online)
  // =========================================================================

  function spawnUrbanVehicles() {
    if (!scene) return;
    vehicles = [];

    // Spesifikasi Armada:
    // 2 Trans Bus (Batch payload 24-40)
    // 3 Taksi Kota (Standard Direct Requests 1-4)
    // 3 Mobil Pribadi (Authenticated Sessions 1-5)
    // 3 Ojek Online (Micro-Ping / Healthz 1-2)
    const roster: { type: VehicleType; speed: number; count: number }[] = [
      { type: 'bus', speed: 0.42, count: 2 },
      { type: 'taxi', speed: 0.65, count: 3 },
      { type: 'car', speed: 0.58, count: 3 },
      { type: 'bike', speed: 0.78, count: 3 }
    ];

    let vehIndex = 0;
    roster.forEach((cat) => {
      for (let i = 0; i < cat.count; i++) {
        const targetBld = (vehIndex % 5) + 1; // 1 s/d 5 (App Services)
        const startX = ROAD_EAST_END - vehIndex * 4.8;
        const veh = createVehicleEntity(
          cat.type,
          `VEH-${vehIndex + 1}`,
          cat.speed,
          targetBld,
          startX
        );
        vehicles.push(veh);
        vehIndex++;
      }
    });
  }

  /**
   * Membuat Model 3D Kendaraan Lengkap dengan Roda, Lampu Depan, dan Sein.
   */
  function createVehicleEntity(
    type: VehicleType,
    id: string,
    baseSpeed: number,
    targetBuildingIdx: number,
    startX: number
  ): VehicleEntity {
    const group = new THREE.Group();
    const wheels: THREE.Mesh[] = [];
    const headlights: THREE.Mesh[] = [];
    const taillights: THREE.Mesh[] = [];
    const turnLeftLights: THREE.Mesh[] = [];
    const turnRightLights: THREE.Mesh[] = [];

    let typeLabel = '';
    let passengers = 1;
    let bodyMesh: THREE.Mesh;

    const tireMat = new THREE.MeshStandardMaterial({ color: 0x18181b, roughness: 0.9 });
    const rimMat = new THREE.MeshStandardMaterial({ color: 0xd4d4d8, metalness: 0.8 });
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x38bdf8,
      roughness: 0.1,
      metalness: 0.9
    });
    const hlMat = new THREE.MeshStandardMaterial({
      color: 0xfffaed,
      emissive: 0xfffaed,
      emissiveIntensity: 1.4
    });
    const tlMat = new THREE.MeshStandardMaterial({
      color: 0xef4444,
      emissive: 0xef4444,
      emissiveIntensity: 1.2
    });
    const turnMat = new THREE.MeshStandardMaterial({
      color: 0xf59e0b,
      emissive: 0xf59e0b,
      emissiveIntensity: 0.2
    });

    function makeWheel(radius: number, width: number): THREE.Mesh {
      const g = new THREE.Group();
      const tire = new THREE.Mesh(new THREE.CylinderGeometry(radius, radius, width, 12), tireMat);
      tire.rotation.z = Math.PI / 2;
      g.add(tire);
      const rim = new THREE.Mesh(
        new THREE.CylinderGeometry(radius * 0.55, radius * 0.55, width + 0.01, 8),
        rimMat
      );
      rim.rotation.z = Math.PI / 2;
      g.add(rim);
      return tire;
    }

    if (type === 'bus') {
      // 1. CITY TRANS BUS (Panjang 5.8m, Lebar 1.8m, Tinggi 1.8m)
      typeLabel = 'CITY TRANS BUS';
      passengers = Math.round(18 + Math.random() * 22);

      const busPaintMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7, // Biru Trans
        roughness: 0.35,
        metalness: 0.4
      });

      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.4, 1.4, 4.8), busPaintMat);
      bodyMesh.position.y = 0.85;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      // Kaca Jendela Panjang
      const busWindows = new THREE.Mesh(new THREE.BoxGeometry(1.42, 0.45, 4.2), glassMat);
      busWindows.position.y = 1.15;
      group.add(busWindows);

      // 4 Roda Bus
      [
        { x: -0.65, z: 1.4 },
        { x: 0.65, z: 1.4 },
        { x: -0.65, z: -1.4 },
        { x: 0.65, z: -1.4 }
      ].forEach((wPos) => {
        const w = makeWheel(0.32, 0.18);
        w.position.set(wPos.x, 0.32, wPos.z);
        group.add(w);
        wheels.push(w);
      });

      // Lampu Depan & Belakang
      [-0.45, 0.45].forEach((hx) => {
        const hl = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.1, 0.05), hlMat);
        hl.position.set(hx, 0.52, -2.42);
        group.add(hl);
        headlights.push(hl);

        const tl = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.12, 0.05), tlMat);
        tl.position.set(hx, 0.65, 2.42);
        group.add(tl);
        taillights.push(tl);
      });

      // Lampu Sein Kiri & Kanan
      const slL = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.05), turnMat);
      slL.position.set(-0.62, 0.52, -2.42);
      group.add(slL);
      turnLeftLights.push(slL);

      const slR = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.05), turnMat);
      slR.position.set(0.62, 0.52, -2.42);
      group.add(slR);
      turnRightLights.push(slR);
    } else if (type === 'taxi') {
      // 2. TAKSI KOTA (Sedan Biru/Kuning dengan Lampu Taksi di Atap)
      typeLabel = 'CITY TAXI';
      passengers = Math.round(1 + Math.random() * 3);

      const taxiMat = new THREE.MeshStandardMaterial({
        color: 0x0284c7, // Bluebird Blue
        roughness: 0.25,
        metalness: 0.55
      });

      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.1, 0.55, 2.4), taxiMat);
      bodyMesh.position.y = 0.42;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      // Kabin Atas Kaca
      const cabin = new THREE.Mesh(new THREE.BoxGeometry(0.95, 0.4, 1.2), glassMat);
      cabin.position.set(0, 0.82, -0.1);
      group.add(cabin);

      // Mahkota Lampu Taksi
      const taxiSign = new THREE.Mesh(
        new THREE.BoxGeometry(0.35, 0.1, 0.12),
        new THREE.MeshBasicMaterial({ color: 0xf59e0b })
      );
      taxiSign.position.set(0, 1.08, -0.1);
      group.add(taxiSign);

      // 4 Roda
      [
        { x: -0.52, z: 0.75 },
        { x: 0.52, z: 0.75 },
        { x: -0.52, z: -0.75 },
        { x: 0.52, z: -0.75 }
      ].forEach((wPos) => {
        const w = makeWheel(0.22, 0.12);
        w.position.set(wPos.x, 0.22, wPos.z);
        group.add(w);
        wheels.push(w);
      });

      // Lampu
      [-0.38, 0.38].forEach((hx) => {
        const hl = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.08, 0.04), hlMat);
        hl.position.set(hx, 0.38, -1.22);
        group.add(hl);
        headlights.push(hl);

        const tl = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.08, 0.04), tlMat);
        tl.position.set(hx, 0.42, 1.22);
        group.add(tl);
        taillights.push(tl);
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
      // 3. MOBIL PRIBADI / SEDAN HITAM / PUTIH
      typeLabel = 'PRIVATE SEDAN';
      passengers = Math.round(1 + Math.random() * 4);

      const carColors = [0x18181b, 0xf4f4f5, 0xb23a1a, 0x475569];
      const carMat = new THREE.MeshStandardMaterial({
        color: carColors[Math.floor(Math.random() * carColors.length)],
        roughness: 0.2,
        metalness: 0.7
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
      ].forEach((wPos) => {
        const w = makeWheel(0.24, 0.12);
        w.position.set(wPos.x, 0.24, wPos.z);
        group.add(w);
        wheels.push(w);
      });

      [-0.4, 0.4].forEach((hx) => {
        const hl = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.08, 0.04), hlMat);
        hl.position.set(hx, 0.38, -1.27);
        group.add(hl);
        headlights.push(hl);

        const tl = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.08, 0.04), tlMat);
        tl.position.set(hx, 0.42, 1.27);
        group.add(tl);
        taillights.push(tl);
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
      // 4. MOTOR / OJEK ONLINE (Jaket & Helm Hijau Khas Indonesia)
      typeLabel = 'OJEK ONLINE (PING)';
      passengers = 1;

      const bikeMat = new THREE.MeshStandardMaterial({ color: 0x18181b, roughness: 0.4 });
      bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(0.3, 0.35, 1.2), bikeMat);
      bodyMesh.position.y = 0.35;
      bodyMesh.castShadow = true;
      bodyMesh.userData = { isVehicle: true, id };
      group.add(bodyMesh);

      // Driver Berjaket Hijau
      const jacketMat = new THREE.MeshStandardMaterial({ color: 0x16a34a, roughness: 0.5 });
      const driverBody = new THREE.Mesh(new THREE.BoxGeometry(0.32, 0.38, 0.28), jacketMat);
      driverBody.position.set(0, 0.65, 0.1);
      group.add(driverBody);

      // Helm Hijau
      const helmet = new THREE.Mesh(
        new THREE.SphereGeometry(0.14, 8, 8),
        new THREE.MeshStandardMaterial({ color: 0x22c55e, roughness: 0.3 })
      );
      helmet.position.set(0, 0.95, 0.1);
      group.add(helmet);

      // Box Delivery Makanan / Kargo di Jok Belakang
      const boxMat = new THREE.MeshStandardMaterial({ color: 0x15803d, roughness: 0.4 });
      const deliveryBox = new THREE.Mesh(new THREE.BoxGeometry(0.35, 0.32, 0.35), boxMat);
      deliveryBox.position.set(0, 0.65, 0.45);
      group.add(deliveryBox);

      // 2 Roda Motor
      [-0.45, 0.45].forEach((wz) => {
        const w = makeWheel(0.24, 0.08);
        w.position.set(0, 0.24, wz);
        group.add(w);
        wheels.push(w);
      });

      // Lampu Depan Tunggal
      const hl = new THREE.Mesh(new THREE.SphereGeometry(0.09, 8, 8), hlMat);
      hl.position.set(0, 0.55, -0.62);
      group.add(hl);
      headlights.push(hl);

      // Lampu Belakang
      const tl = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.08, 0.04), tlMat);
      tl.position.set(0, 0.52, 0.65);
      group.add(tl);
      taillights.push(tl);

      // Sein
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

    // Posisi Awal: Bergerak di lajur cepat ke arah barat
    group.position.set(startX, 0, LANE_FAST_SOUTH);
    // Heading ke arah Barat (-X): rotasi Y = -Math.PI / 2
    group.rotation.y = -Math.PI / 2;
    scene!.add(group);

    return {
      id,
      type,
      typeLabel,
      group,
      bodyMesh,
      wheels,
      headlights,
      taillights,
      turnLeftLights,
      turnRightLights,
      state: 'cruising_west',
      targetBuildingIdx,
      progress: 0,
      speed: baseSpeed,
      baseSpeed,
      timer: 0,
      passengers,
      pos: group.position,
      targetPos: new THREE.Vector3(),
      yaw: -Math.PI / 2,
      wheelTurn: 0
    };
  }

  // =========================================================================
  // Game & Traffic Loop (Animasi & Simulasi Pergerakan Lalu Lintas)
  // =========================================================================

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;
    const dt = 0.016;

    // 1. Interpolasi Kamera (Snappy saat drag, sinematik saat auto-track)
    if (activeTrack && activeTrack.type === 'vehicle') {
      const v = vehicles.find((x) => x.id === activeTrack?.id);
      if (v) {
        // Chase Cam: Ikuti dari sudut belakang-atas kendaraan
        camTargetLook.copy(v.group.position).add(new THREE.Vector3(0, 0.8, 0));
        camTargetPos.set(
          v.group.position.x + Math.sin(v.yaw) * 6.5,
          v.group.position.y + 4.2,
          v.group.position.z + Math.cos(v.yaw) * 6.5
        );
      }
    }

    const camLerp = isDragging ? 0.35 : 0.07;
    camCurrentPos.lerp(camTargetPos, camLerp);
    camCurrentLook.lerp(camTargetLook, camLerp);
    camera.position.copy(camCurrentPos);
    camera.lookAt(camCurrentLook);

    // 2. Putaran Kipas HVAC & Denyut Uap Data Processing di Gedung
    buildings.forEach((b) => {
      if (b.fanMesh) {
        // Kipas berputar lebih kencang jika gedung sibuk
        b.fanMesh.rotation.y += 0.08 + b.busynessScore * 0.25;
      }
      b.steamMeshes.forEach((st, i) => {
        const pulse = Math.sin(now * (2.5 + b.busynessScore * 3.0) + i) * 0.15;
        st.scale.set(1.0 + pulse, 1.0 + pulse, 1.0 + pulse);
      });
      // LED Status berkedip cepat jika beban tinggi / error
      if (b.statusLed) {
        const flashRate = b.busynessScore > 0.8 ? 10.0 : 3.0;
        const ledIntensity = Math.sin(now * flashRate) > 0 ? 1.8 : 0.4;
        (b.statusLed.material as THREE.MeshStandardMaterial).emissiveIntensity = ledIntensity;
      }
    });

    // 3. Simulasi Lalu Lintas & Aturan Lajur Jalan Raya Indonesia
    vehicles.forEach((veh) => {
      updateVehicleState(veh, dt, now);
    });

    // 4. Proyeksi Koordinat DOM HUD untuk Elemen Terpilih
    updateHudProjection();

    renderer.render(scene, camera);
  }

  /**
   * Logika FSM Pergerakan Kendaraan: Cruising, Merging, Drop-off, Overtake.
   */
  function updateVehicleState(v: VehicleEntity, dt: number, now: number) {
    const targetBld = buildings[v.targetBuildingIdx] || buildings[1];
    const dropoffTargetX = targetBld ? targetBld.pos.x : 0;

    // Reset Sein
    let blinkLeft = false;
    let blinkRight = false;

    if (v.state === 'cruising_west') {
      // Melaju di Lajur Cepat Kanan (Z = LANE_FAST_SOUTH) ke arah Barat (-X)
      v.group.position.x -= v.speed * dt * 18.0;
      v.group.position.z = THREE.MathUtils.lerp(v.group.position.z, LANE_FAST_SOUTH, 0.08);
      v.yaw = -Math.PI / 2;

      // Saat mendekati gedung tujuan (~7 unit sebelumnya), nyalakan sein kiri & bersiap pindah lajur
      if (v.group.position.x < dropoffTargetX + 7.5 && v.group.position.x > dropoffTargetX) {
        v.state = 'merging_to_service';
      }

      // Jika kelewatan tanpa belok, terus sampai ujung barat untuk U-turn
      if (v.group.position.x <= ROAD_WEST_END) {
        v.state = 'uturn';
        v.progress = 0;
      }
    } else if (v.state === 'merging_to_service') {
      // Pindah dari Lajur Cepat (Kanan) ke Lajur Lambat / Drop-Off (Kiri)
      blinkLeft = true;
      v.group.position.x -= v.speed * dt * 12.0;
      v.group.position.z = THREE.MathUtils.lerp(v.group.position.z, LANE_DROPOFF_SOUTH, 0.06);

      // Cek apakah sudah sejajar dengan drop-off halte gedung
      if (Math.abs(v.group.position.x - dropoffTargetX) < 1.0) {
        v.state = 'at_dropoff';
        v.timer = 0;
      }
    } else if (v.state === 'at_dropoff') {
      // Berhenti di Halte / Drop-Off untuk menurunkan/mengangkut penumpang
      // Durasi loading proporsional dengan latency / kesibukan gedung!
      v.timer += dt;
      v.group.position.x = dropoffTargetX;
      v.group.position.z = LANE_DROPOFF_SOUTH;

      // Turn on hazard amber lights
      blinkLeft = true;
      blinkRight = true;

      const turnaround = Math.max(1.8, (targetBld?.millis || 80) / 45);
      if (v.timer >= turnaround) {
        // Selesai loading! Nyalakan sein kanan, bersiap tancap gas ke lajur cepat
        v.state = 'merging_to_express';
        v.timer = 0;
        // Dinamisasi jumlah penumpang sesuai request baru
        v.passengers = Math.round(
          v.type === 'bus' ? 20 + Math.random() * 20 : 1 + Math.random() * 3
        );
      }
    } else if (v.state === 'merging_to_express') {
      // Pindah kembali dari Lajur Kiri ke Lajur Kanan Cepat
      blinkRight = true;
      v.group.position.x -= v.speed * dt * 20.0;
      v.group.position.z = THREE.MathUtils.lerp(v.group.position.z, LANE_FAST_SOUTH, 0.08);

      if (Math.abs(v.group.position.z - LANE_FAST_SOUTH) < 0.2) {
        v.state = 'cruising_west';
      }

      if (v.group.position.x <= ROAD_WEST_END) {
        v.state = 'uturn';
        v.progress = 0;
      }
    } else if (v.state === 'uturn') {
      // Memutar balik di Ujung Barat Jalan Raya menuju Jalur Timur (Arah HQ)
      v.progress += dt * v.speed * 1.5;
      const angle = -Math.PI / 2 - v.progress * Math.PI;
      v.group.position.x = ROAD_WEST_END - Math.sin(v.progress * Math.PI) * 2.5;
      v.group.position.z = THREE.MathUtils.lerp(LANE_FAST_SOUTH, LANE_FAST_NORTH, v.progress);
      v.yaw = angle;

      if (v.progress >= 1.0) {
        v.state = 'cruising_east';
        v.progress = 0;
        v.yaw = Math.PI / 2;
      }
    } else if (v.state === 'cruising_east') {
      // Melesat kencang di jalur utara ke arah Timur (+X) menuju Central Gateway HQ
      v.group.position.x += v.speed * dt * 22.0;
      v.group.position.z = LANE_FAST_NORTH;
      v.yaw = Math.PI / 2;

      // Jika tiba di ujung timur, memutar kembali ke lajur selatan
      if (v.group.position.x >= ROAD_EAST_END) {
        v.group.position.x = ROAD_EAST_END;
        v.group.position.z = LANE_FAST_SOUTH;
        v.yaw = -Math.PI / 2;
        v.state = 'cruising_west';
        // Ganti gedung tujuan acak berikutnya
        v.targetBuildingIdx = Math.floor(Math.random() * 5) + 1;
      }
    }

    v.group.rotation.y = v.yaw;

    // Roda Berputar Sesuai Kecepatan
    const wheelRot = v.state === 'at_dropoff' ? 0 : dt * v.speed * 28.0;
    v.wheels.forEach((w) => {
      w.rotation.x += wheelRot;
    });

    // Kedip Lampu Sein
    const flash = Math.sin(now * 10) > 0;
    v.turnLeftLights.forEach((l) => {
      (l.material as THREE.MeshStandardMaterial).emissiveIntensity = blinkLeft && flash ? 1.5 : 0.1;
    });
    v.turnRightLights.forEach((l) => {
      (l.material as THREE.MeshStandardMaterial).emissiveIntensity =
        blinkRight && flash ? 1.5 : 0.1;
    });
  }

  // =========================================================================
  // Interaktivitas: Klik Kendaraan, Gedung, dan HUD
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
        // Klik Gedung: Kamera zoom ke gedung tersebut
        const bId = hit.userData.id as string;
        const bNode = buildings.find((x) => x.id === bId);
        if (bNode) {
          activeTrack = { type: 'building', id: bId, name: bNode.name };
          hudVehicle = null;

          // Kamera fokus 3/4 isometrik ke gedung
          camTargetLook.copy(bNode.pos).add(new THREE.Vector3(0, 3.5, 0));
          camTargetPos.set(
            bNode.pos.x + 8.5,
            bNode.pos.y + 11.5,
            bNode.pos.z + (bNode.pos.z < 0 ? -12 : 12)
          );

          const busynessLabel =
            bNode.busynessScore > 0.75
              ? 'CHAOS / BEBAN TINGGI (Antrean Padat)'
              : bNode.busynessScore > 0.45
                ? 'SIBUK SEDANG (Arus Mengalir)'
                : 'LANCAR / NORMAL (Optimal)';

          const busynessCol =
            bNode.busynessScore > 0.75
              ? '#ef4444'
              : bNode.busynessScore > 0.45
                ? '#f59e0b'
                : '#22c55e';

          hudBuilding = {
            name: bNode.name,
            category: bNode.category,
            status: bNode.status,
            up: bNode.up,
            millis: bNode.millis,
            url: bNode.url,
            busynessText: busynessLabel,
            busynessColor: busynessCol,
            queueCount: Math.round(bNode.busynessScore * 28),
            hostInfo:
              bNode.category === 'hq' && host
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
        // Klik Kendaraan: Kamera smooth-zoom dan auto-track
        const vId = hit.userData.id as string;
        const v = vehicles.find((x) => x.id === vId);
        if (v) {
          activeTrack = { type: 'vehicle', id: vId };
          hudBuilding = null;

          const targetBld = buildings[v.targetBuildingIdx]?.name || 'CENTRAL GATEWAY HQ';
          const laneDesc =
            v.state === 'at_dropoff'
              ? 'Berhenti di Halte Lobi (Bongkar/Muat Request)'
              : v.state === 'merging_to_service'
                ? 'Lajur Kiri (Merapat ke Drop-off)'
                : 'Lajur Kanan (Express Overtake)';

          hudVehicle = {
            id: v.id,
            typeLabel: v.typeLabel,
            route: `HQ Gateway ➔ ${targetBld}`,
            laneLabel: laneDesc,
            passengers: v.passengers,
            speedKmh: Math.round(v.speed * 65),
            requestStatus: v.state === 'at_dropoff' ? 'PROCESSING INGRESS' : 'TRANSIT FLIGHT'
          };
        }
        return;
      }
    }

    // Klik di area bebas: Reset kembali ke Panorama Kota Luas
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
      if (b) targetPos.copy(b.pos).add(new THREE.Vector3(0, 5.5, 0));
    } else if (hudVehicle) {
      const v = vehicles.find((x) => x.id === hudVehicle?.id);
      if (v) targetPos.copy(v.group.position).add(new THREE.Vector3(0, 1.8, 0));
    }

    const projected = targetPos.project(camera);
    const rect = canvasEl.getBoundingClientRect();
    const sx = ((projected.x + 1) / 2) * rect.width;
    const sy = ((-projected.y + 1) / 2) * rect.height;
    hudCoords = { x: sx, y: sy };
  }

  // Drag Orbit Panorama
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
      orbitAngleX = Math.max(0.25, Math.min(Math.PI / 2.2, orbitAngleX - deltaY * 0.005));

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
      scene.fog.near = isNightOps ? 45 : 65;
      scene.fog.far = isNightOps ? 140 : 180;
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
        sunLight.intensity = 2.3;
        skyFillLight.color.setHex(0xdce7f5);
        skyFillLight.intensity = 0.75;
        ambientLight.color.setHex(0xffffff);
        ambientLight.intensity = 0.45;
      }
    }

    streetlightPools.forEach((pool) => {
      (pool.material as THREE.MeshBasicMaterial).opacity = isNightOps ? 0.24 : 0.05;
    });
  }

  function handleKeyDown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      resetToPanorama();
    }
  }

  function resize() {
    if (!canvasEl || !renderer || !camera) return;
    const w = canvasEl.clientWidth;
    const h = canvasEl.clientHeight;
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
    renderer.setSize(w, h, false);
  }

  // =========================================================================
  // Siklus Hidup Svelte (Mount & Destroy)
  // =========================================================================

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

  function syncServicesTelemetry(list: ServiceHealth[]) {
    if (!buildings.length) return;
    list.slice(0, 5).forEach((s, idx) => {
      const b = buildings[idx + 1];
      if (!b) return;
      b.millis = s.millis || 65;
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
            ? 'CHAOS / BEBAN TINGGI (Antrean Padat)'
            : current.busynessScore > 0.45
              ? 'SIBUK SEDANG (Arus Mengalir)'
              : 'LANCAR / NORMAL (Optimal)';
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

  <!-- Vignette Mask -->
  <div class="tilt-shift-top" aria-hidden="true"></div>
  <div class="tilt-shift-bottom" aria-hidden="true"></div>

  <!-- Toolbar Suasana & Reset View -->
  <div class="scene-toolbar" role="toolbar" aria-label="Toolbar Diorama Kota">
    <button
      type="button"
      class="tb-btn"
      class:active={!activeTrack}
      onclick={(e) => {
        e.stopPropagation();
        resetToPanorama();
      }}
      title="Kembali ke Panorama Kota Luas"
    >
      PANO KOTA (ALL)
    </button>

    <button
      type="button"
      class="tb-btn"
      class:night={isNightOps}
      onclick={(e) => {
        e.stopPropagation();
        toggleLightingMode();
      }}
      title="Ubah Waktu Siang / Operasi Malam"
    >
      {isNightOps ? '🌙 NIGHT OPS' : '☀️ DAYLIGHT'}
    </button>

    <div class="lane-legend" aria-hidden="true">
      <span class="legend-pill left">LAJUR KIRI: DROPOFF</span>
      <span class="legend-pill right">LAJUR KANAN: EXPRESS</span>
    </div>
  </div>

  <!-- HUD Telemetry Card: Saat Gedung Diklik -->
  {#if hudBuilding && hudCoords}
    <div
      class="inspect-hud building-card"
      style="left: {Math.max(
        16,
        Math.min(window.innerWidth - 320, hudCoords.x - 140)
      )}px; top: {Math.max(16, hudCoords.y - 180)}px;"
      role="region"
      aria-label="Detail Gedung"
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
          aria-label="Tutup">×</button
        >
      </div>

      <div class="hud-body">
        <div class="hud-stat-row">
          <span class="hud-label">Tingkat Kesibukan</span>
          <strong class="hud-val" style="color: {hudBuilding.busynessColor}">
            {hudBuilding.busynessText}
          </strong>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Latensi Request</span>
          <span class="hud-val">{hudBuilding.millis} ms</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Antrean di Lobi</span>
          <span class="hud-val">{hudBuilding.queueCount} antrean</span>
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

  <!-- HUD Vehicle Card: Saat Kendaraan Diklik -->
  {#if hudVehicle && hudCoords}
    <div
      class="inspect-hud vehicle-card"
      style="left: {Math.max(
        16,
        Math.min(window.innerWidth - 300, hudCoords.x - 130)
      )}px; top: {Math.max(16, hudCoords.y - 160)}px;"
      role="region"
      aria-label="Detail Kendaraan"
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
          aria-label="Tutup">×</button
        >
      </div>

      <div class="hud-body">
        <div class="hud-stat-row">
          <span class="hud-label">Rute Perjalanan</span>
          <span class="hud-val route">{hudVehicle.route}</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Posisi Lajur</span>
          <span class="hud-val">{hudVehicle.laneLabel}</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Muatan Request / Penumpang</span>
          <span class="hud-val bold">{hudVehicle.passengers} requests</span>
        </div>

        <div class="hud-stat-row">
          <span class="hud-label">Kecepatan Tempuh</span>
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
    height: 480px;
    background: var(--canvas, #0f172a);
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
    height: 38px;
    background: linear-gradient(to bottom, rgba(11, 15, 25, 0.45), transparent);
    pointer-events: none;
  }

  .tilt-shift-bottom {
    position: absolute;
    bottom: 0;
    left: 0;
    right: 0;
    height: 38px;
    background: linear-gradient(to top, rgba(11, 15, 25, 0.45), transparent);
    pointer-events: none;
  }

  .scene-toolbar {
    position: absolute;
    bottom: 12px;
    left: 12px;
    right: 12px;
    display: flex;
    align-items: center;
    gap: 8px;
    background: rgba(15, 23, 42, 0.78);
    backdrop-filter: blur(8px);
    border: 1px solid rgba(255, 255, 255, 0.12);
    padding: 6px 10px;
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
    letter-spacing: 0.03em;
    padding: 4px 10px;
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
    letter-spacing: 0.02em;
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
    width: 280px;
    background: rgba(15, 23, 42, 0.92);
    backdrop-filter: blur(10px);
    border: 1px solid rgba(255, 255, 255, 0.16);
    border-radius: 6px;
    padding: 12px;
    color: #f8fafc;
    box-shadow: 0 10px 25px rgba(0, 0, 0, 0.4);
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
    font-size: 13px;
    font-weight: 700;
    flex: 1;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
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
    gap: 6px;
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
      height: 380px;
    }
  }
</style>
