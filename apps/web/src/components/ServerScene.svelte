<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "Datacenter Facility Environmental Diorama".
   *
   * Konsep:
   * - Miniatur fasilitas datacenter (SimCity / environmental diorama) di atas slab lantai beton arsitektural.
   * - Gedung Pusat Komando (Central Command Hub) dengan menara radar antena berputar & meter LED metrik host.
   * - Pod Racks layanan (API, Web, Infrastruktur Database Silo) dengan docking bay dan plang identifikasi.
   * - Autonomous Carrier Bots (AGV Shuttles) yang mondar-mandir di jalanan fasilitas mengangkut telemetry payload,
   *   parkir di bay pod, melakukan bongkar muat (loading/unloading), dan kembali ke pusat komando.
   * - Sorotan Lampu (Spotlight) sinematik saat pod/bot disorot atau di-klik untuk inspeksi mendalam.
   * - Kamera Isometrik Diorama bebas di-drag / di-orbit, dengan preset sudut pandang (DIORAMA, YARD, STREET).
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
  type ViewPreset = 'diorama' | 'yard' | 'street';
  let activePreset = $state<ViewPreset>('diorama');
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
    diorama: { pos: new THREE.Vector3(12.0, 11.0, 14.0), target: new THREE.Vector3(0, 0.4, 0) },
    yard: { pos: new THREE.Vector3(0.1, 16.0, 8.0), target: new THREE.Vector3(0, 0, 0) },
    street: { pos: new THREE.Vector3(8.5, 4.2, 7.5), target: new THREE.Vector3(0, 0.8, -1.0) }
  };

  let camCurrentPos = new THREE.Vector3(12.0, 11.0, 14.0);
  let camTargetPos = new THREE.Vector3(12.0, 11.0, 14.0);
  let camCurrentLook = new THREE.Vector3(0, 0.4, 0);
  let camTargetLook = new THREE.Vector3(0, 0.4, 0);

  // Drag interaction state
  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitSpherical = new THREE.Spherical(20, Math.PI / 3.2, Math.PI / 4);

  // Elemen Lingkungan Datacenter
  let hubGroup: THREE.Group | null = null;
  let radarAntenna: THREE.Group | null = null;
  let inspectionSpotlight: THREE.SpotLight | null = null;
  let cpuSegments: THREE.Mesh[] = [];
  let memSegments: THREE.Mesh[] = [];
  let diskSegments: THREE.Mesh[] = [];

  // Data Pod & AGV Bots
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
  };

  type CarrierBot = {
    id: string;
    targetPodName: string;
    group: THREE.Group;
    cargoMesh: THREE.Mesh;
    headlight: THREE.PointLight;
    state: 'to_pod' | 'unloading' | 'to_hub' | 'idle';
    progress: number;
    speed: number;
    timer: number;
    startPos: THREE.Vector3;
    endPos: THREE.Vector3;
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
      slabBase: dark ? 0x181614 : 0xded8cb,
      slabEdge: dark ? 0x11100e : 0xc7c0b2,
      roadAsphalt: dark ? 0x1f1c19 : 0xede8dc,
      roadMarking: dark ? 0x4a453d : 0xc4bcac,
      podWall: dark ? 0x221f1b : 0xe4dfd4,
      podRoof: dark ? 0x161412 : 0xd2cbbd,
      cableTray: dark ? 0x3d3016 : 0xb8924b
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

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), 20, 52);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    camera = new THREE.PerspectiveCamera(34, w / h, 0.1, 100);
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
      const top = new THREE.Color(dark ? 0x484239 : 0xffffff);
      const bottom = new THREE.Color(dark ? 0x14120f : 0xd8d1c2);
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

    // Pencahayaan Arsitektural / Studio Matahari Lembut
    const sunLight = new THREE.DirectionalLight(0xfffaed, 2.3);
    sunLight.position.set(12, 18, 12);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 2;
    sunLight.shadow.camera.far = 45;
    sunLight.shadow.camera.left = -15;
    sunLight.shadow.camera.right = 15;
    sunLight.shadow.camera.top = 15;
    sunLight.shadow.camera.bottom = -15;
    sunLight.shadow.bias = -0.0005;
    scene.add(sunLight);

    const skyFill = new THREE.DirectionalLight(0xdbe3ed, 0.65);
    skyFill.position.set(-10, 8, -6);
    scene.add(skyFill);

    scene.add(new THREE.AmbientLight(0xffffff, 0.35));

    // Spotlight inspeksi interaktif yang menyorot bay terpilih
    inspectionSpotlight = new THREE.SpotLight(0xffffff, 0, 22, Math.PI / 6, 0.4, 1);
    inspectionSpotlight.position.set(0, 8, 0);
    scene.add(inspectionSpotlight);
    scene.add(inspectionSpotlight.target);

    buildDioramaFacilityPlatform();
    buildCentralOperationsHub();
  }

  /**
   * Platform dasar miniatur diorama beton arsitektural + jalanan aspal datacenter.
   */
  function buildDioramaFacilityPlatform() {
    if (!scene) return;
    const { slabBase, slabEdge, roadAsphalt, roadMarking, cableTray, dark } = themeInfo();

    // 1. Slab Dasar Miniatur Timbul (Architectural Base Platform)
    const slabWidth = 22;
    const slabLength = 17;
    const slabDepth = 0.5;

    const slabGeo = new THREE.BoxGeometry(slabWidth, slabDepth, slabLength);
    const slabMat = new THREE.MeshStandardMaterial({
      color: slabBase,
      roughness: 0.85,
      metalness: 0.15
    });
    const slab = new THREE.Mesh(slabGeo, slabMat);
    slab.position.y = -slabDepth / 2;
    slab.receiveShadow = true;
    scene.add(slab);

    // Bevel garis bawah slab
    const slabEdges = new THREE.LineSegments(
      new THREE.EdgesGeometry(slabGeo),
      new THREE.LineBasicMaterial({ color: slabEdge, opacity: 0.6, transparent: true })
    );
    slabEdges.position.copy(slab.position);
    scene.add(slabEdges);

    // 2. Jalur Jalanan Aspal untuk AGV Carrier Bots (Main Circulation Loop)
    const roadMat = new THREE.MeshStandardMaterial({
      color: roadAsphalt,
      roughness: 0.9,
      metalness: 0.1
    });

    // Main central arterial road (menghubungkan Central Hub di Utara ke pod-pod)
    const mainAvenue = new THREE.Mesh(new THREE.PlaneGeometry(3.2, 11), roadMat);
    mainAvenue.rotation.x = -Math.PI / 2;
    mainAvenue.position.set(0, 0.002, 1.5);
    mainAvenue.receiveShadow = true;
    scene.add(mainAvenue);

    // West crossroad (Akses ke API Pods)
    const westStreet = new THREE.Mesh(new THREE.PlaneGeometry(8, 2.4), roadMat);
    westStreet.rotation.x = -Math.PI / 2;
    westStreet.position.set(-5.0, 0.002, 1.0);
    westStreet.receiveShadow = true;
    scene.add(westStreet);

    // East crossroad (Akses ke Web Pods)
    const eastStreet = new THREE.Mesh(new THREE.PlaneGeometry(8, 2.4), roadMat);
    eastStreet.rotation.x = -Math.PI / 2;
    eastStreet.position.set(5.0, 0.002, 1.0);
    eastStreet.receiveShadow = true;
    scene.add(eastStreet);

    // South Yard road (Akses ke Infra / Database Silo)
    const southStreet = new THREE.Mesh(new THREE.PlaneGeometry(12, 2.4), roadMat);
    southStreet.rotation.x = -Math.PI / 2;
    southStreet.position.set(0, 0.002, 5.5);
    southStreet.receiveShadow = true;
    scene.add(southStreet);

    // 3. Marka Jalan Garis Pandu Magnetik AGV
    const lineMat = new THREE.LineDashedMaterial({
      color: roadMarking,
      dashSize: 0.4,
      gapSize: 0.3,
      linewidth: 1
    });
    const waypts = [
      new THREE.Vector3(0, 0.006, -3.2),
      new THREE.Vector3(0, 0.006, 5.5),
      new THREE.Vector3(-7, 0.006, 1.0),
      new THREE.Vector3(7, 0.006, 1.0)
    ];
    // Garis marka tengah
    const centerLineGeo = new THREE.BufferGeometry().setFromPoints([
      new THREE.Vector3(0, 0.006, -3.2),
      new THREE.Vector3(0, 0.006, 5.5)
    ]);
    const centerLine = new THREE.Line(centerLineGeo, lineMat);
    centerLine.computeLineDistances();
    scene.add(centerLine);

    // 4. Overhead Suspended Cable Raceways (Jalur Kabel Kuning Menggantung)
    const trayGeo = new THREE.BoxGeometry(0.35, 0.12, 9);
    const trayMat = new THREE.MeshStandardMaterial({
      color: cableTray,
      metalness: 0.6,
      roughness: 0.3
    });
    const trayLeft = new THREE.Mesh(trayGeo, trayMat);
    trayLeft.position.set(-2.4, 2.4, 1.5);
    scene.add(trayLeft);

    const trayRight = new THREE.Mesh(trayGeo, trayMat);
    trayRight.position.set(2.4, 2.4, 1.5);
    scene.add(trayRight);

    // Tiang penyangga overhead cable tray
    [-2.4, 2.4].forEach((tx) => {
      [-2, 1.5, 5].forEach((tz) => {
        const pillar = new THREE.Mesh(
          new THREE.CylinderGeometry(0.04, 0.04, 2.4, 8),
          new THREE.MeshStandardMaterial({ color: dark ? 0x332f28 : 0x888275 })
        );
        pillar.position.set(tx, 1.2, tz);
        scene?.add(pillar);
      });
    });
  }

  /**
   * Gedung Pusat Operasi (Central Operations Command & Gateway Hub).
   */
  function buildCentralOperationsHub() {
    if (!scene) return;
    const { podWall, podRoof, dark } = themeInfo();

    hubGroup = new THREE.Group();
    hubGroup.position.set(0, 0, -4.5);

    // 1. Gedung Utama Fasilitas
    const bldGeo = new THREE.BoxGeometry(6.2, 1.8, 3.2);
    const bldMat = new THREE.MeshStandardMaterial({
      color: podWall,
      metalness: 0.4,
      roughness: 0.5
    });
    const building = new THREE.Mesh(bldGeo, bldMat);
    building.position.y = 0.9;
    building.castShadow = true;
    building.receiveShadow = true;
    building.userData = { isHub: true };
    hubGroup.add(building);
    interactiveObjects.push(building);

    // Lis atap arsitektur
    const roofGeo = new THREE.BoxGeometry(6.4, 0.15, 3.4);
    const roofMat = new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.7 });
    const roof = new THREE.Mesh(roofGeo, roofMat);
    roof.position.y = 1.875;
    hubGroup.add(roof);

    // 2. Kaca Mezzanine Observasi dengan Panel LED Terbaca
    const glassGeo = new THREE.BoxGeometry(4.8, 0.65, 0.06);
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x111315,
      metalness: 0.9,
      roughness: 0.1,
      transparent: true,
      opacity: 0.92
    });
    const glass = new THREE.Mesh(glassGeo, glassMat);
    glass.position.set(0, 1.25, 1.62);
    hubGroup.add(glass);

    // 3. Meter LED Fisik Host Terintegrasi pada Kaca Fasilitas
    cpuSegments = [];
    memSegments = [];
    diskSegments = [];

    const meterConfigs = [
      { name: 'cpu', x: -1.4, segments: cpuSegments },
      { name: 'mem', x: 0.0, segments: memSegments },
      { name: 'disk', x: 1.4, segments: diskSegments }
    ];

    meterConfigs.forEach((m) => {
      for (let s = 0; s < 5; s++) {
        const segGeo = new THREE.BoxGeometry(0.26, 0.07, 0.02);
        const segMat = new THREE.MeshStandardMaterial({
          color: COLOR_INACTIVE,
          emissive: COLOR_INACTIVE,
          emissiveIntensity: 0.1
        });
        const seg = new THREE.Mesh(segGeo, segMat);
        seg.position.set(m.x, 1.05 + s * 0.1, 1.64);
        hubGroup?.add(seg);
        m.segments.push(seg);
      }
    });

    // 4. Loading Bay Dock Pintu Gerbang Bot AGV (Departure Gate)
    const gateGeo = new THREE.BoxGeometry(1.6, 0.8, 0.08);
    const gateMat = new THREE.MeshBasicMaterial({ color: 0x090807 });
    const gate = new THREE.Mesh(gateGeo, gateMat);
    gate.position.set(0, 0.4, 1.62);
    hubGroup.add(gate);

    // Hazard stripes di atas gate
    const hazardBar = new THREE.Mesh(
      new THREE.BoxGeometry(1.7, 0.08, 0.04),
      new THREE.MeshBasicMaterial({ color: 0xeab308 })
    );
    hazardBar.position.set(0, 0.85, 1.64);
    hubGroup.add(hazardBar);

    // 5. Menara Radar Komunikasi Antena Berputar
    radarAntenna = new THREE.Group();
    radarAntenna.position.set(2.0, 1.95, -0.6);

    const mast = new THREE.Mesh(
      new THREE.CylinderGeometry(0.04, 0.06, 0.9, 8),
      new THREE.MeshStandardMaterial({ color: 0x555148 })
    );
    mast.position.y = 0.45;
    radarAntenna.add(mast);

    const dish = new THREE.Mesh(
      new THREE.CylinderGeometry(0.35, 0.05, 0.12, 12, 1, true),
      new THREE.MeshStandardMaterial({
        color: COLOR_ACCENT,
        metalness: 0.5,
        roughness: 0.3,
        side: THREE.DoubleSide
      })
    );
    dish.rotation.x = Math.PI / 3;
    dish.position.y = 0.9;
    radarAntenna.add(dish);

    hubGroup.add(radarAntenna);

    // 6. Plang Nama Fasilitas
    const hubSign = makeDioramaSign('GATEWAY // CENTRAL HUB', '#e4683f');
    hubSign.position.set(0, 2.3, 1.6);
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

    c2.fillStyle = 'rgba(14, 12, 10, 0.88)';
    c2.beginPath();
    c2.roundRect(0, 0, w, h, 4 * dpr);
    c2.fill();

    c2.strokeStyle = 'rgba(255, 255, 255, 0.15)';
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
    interactiveObjects = hubGroup ? [hubGroup.children[0]] : [];
  }

  /**
   * Membangun Pod Racks dan Armada Autonomous Carrier Bots (AGV).
   */
  function buildFacilityUnits(list: ServiceHealth[]) {
    if (!scene) return;
    clearFacility();
    const { podWall, podRoof, dark } = themeInfo();

    // Pisahkan unit berdasarkan zona fasilitas
    const apiList = list.filter((s) => categorize(s.name) === 'api');
    const webList = list.filter((s) => categorize(s.name) === 'web');
    const infraList = list.filter((s) => categorize(s.name) === 'infra');

    // Posisi layout zona
    // West Wing: API Pods (X: -6.5 s/d -3.5, Z: -1.5 s/d 4.0)
    apiList.forEach((s, idx) => {
      const bayCode = `API-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.5 + idx * 1.35;
      const xPos = -5.8;
      createPod(s, 'api', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI / 2);
    });

    // East Wing: Web Pods (X: 3.5 s/d 6.5, Z: -1.5 s/d 4.0)
    webList.forEach((s, idx) => {
      const bayCode = `WEB-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.5 + idx * 1.35;
      const xPos = 5.8;
      createPod(s, 'web', bayCode, new THREE.Vector3(xPos, 0, zPos), -Math.PI / 2);
    });

    // South Yard: Infrastructure Vaults & Silos (X: -4.0 s/d 4.0, Z: 6.2)
    infraList.forEach((s, idx) => {
      const bayCode = `INF-${String(idx + 1).padStart(2, '0')}`;
      const xPos = -3.2 + idx * 3.2;
      const zPos = 6.2;
      createPod(s, 'infra', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI);
    });

    // Buat Carrier Bot AGV untuk tiap layanan
    podBays.forEach((pod, bIdx) => {
      createCarrierBot(pod, bIdx);
    });
  }

  function createPod(
    s: ServiceHealth,
    cat: 'api' | 'web' | 'infra',
    bayCode: string,
    pos: THREE.Vector3,
    rotY: number
  ) {
    const { podWall, podRoof, dark } = themeInfo();
    const color = s.up ? COLOR_OK : COLOR_DANGER;

    const group = new THREE.Group();
    group.position.copy(pos);
    group.rotation.y = rotY;

    let dockPos: THREE.Vector3;

    if (cat === 'infra' && s.name.toLowerCase().includes('database')) {
      // Bentuk Khusus Database: Silo Tabung Magnetic Storage Berputar
      const siloGeo = new THREE.CylinderGeometry(0.85, 0.85, 1.4, 20);
      const siloMat = new THREE.MeshStandardMaterial({
        color: podWall,
        metalness: 0.8,
        roughness: 0.25
      });
      const silo = new THREE.Mesh(siloGeo, siloMat);
      silo.position.y = 0.7;
      silo.castShadow = true;
      silo.userData = { isPod: true, name: s.name, bayCode };
      group.add(silo);
      interactiveObjects.push(silo);

      // Magnetic data rings di badan silo
      for (let r = 0; r < 3; r++) {
        const ring = new THREE.Mesh(
          new THREE.TorusGeometry(0.87, 0.03, 8, 24),
          new THREE.MeshBasicMaterial({ color: s.up ? COLOR_OK : COLOR_DANGER })
        );
        ring.rotation.x = Math.PI / 2;
        ring.position.y = 0.35 + r * 0.35;
        group.add(ring);
      }
      dockPos = pos.clone().add(new THREE.Vector3(0, 0, -1.2));
    } else {
      // Server Pod Rack Modular Standar
      const pWidth = 1.35;
      const pHeight = 1.25;
      const pDepth = 1.0;

      const podBodyGeo = new THREE.BoxGeometry(pWidth, pHeight, pDepth);
      const podBodyMat = new THREE.MeshStandardMaterial({
        color: podWall,
        metalness: 0.6,
        roughness: 0.4
      });
      const podBody = new THREE.Mesh(podBodyGeo, podBodyMat);
      podBody.position.y = pHeight / 2;
      podBody.castShadow = true;
      podBody.receiveShadow = true;
      podBody.userData = { isPod: true, name: s.name, bayCode };
      group.add(podBody);
      interactiveObjects.push(podBody);

      // Atap Rack
      const roof = new THREE.Mesh(
        new THREE.BoxGeometry(pWidth + 0.1, 0.1, pDepth + 0.1),
        new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.6 })
      );
      roof.position.y = pHeight + 0.05;
      group.add(roof);

      // Intake Slot / Ventilasi
      const slotGeo = new THREE.BoxGeometry(pWidth * 0.75, 0.45, 0.02);
      const slotMat = new THREE.MeshBasicMaterial({ color: 0x11100e });
      const slot = new THREE.Mesh(slotGeo, slotMat);
      slot.position.set(0, 0.55, pDepth / 2 + 0.01);
      group.add(slot);

      // Arah dock bot di depan pod (berdasarkan rotasi)
      const forwardOffset = new THREE.Vector3(0, 0, pDepth / 2 + 0.8).applyAxisAngle(
        new THREE.Vector3(0, 1, 0),
        rotY
      );
      dockPos = pos.clone().add(forwardOffset);
    }

    // Optical Status Beacon di atap pod
    const beaconGeo = new THREE.CylinderGeometry(0.08, 0.08, 0.15, 12);
    const beaconMat = new THREE.MeshStandardMaterial({
      color,
      emissive: color,
      emissiveIntensity: s.up ? 1.0 : 0.4,
      roughness: 0.1
    });
    const beacon = new THREE.Mesh(beaconGeo, beaconMat);
    beacon.position.set(0, 1.4, 0);
    group.add(beacon);

    let beaconLight: THREE.PointLight | null = null;
    if (s.up) {
      beaconLight = new THREE.PointLight(color.getHex(), 0.7, 2.5);
      beaconLight.position.set(0, 1.5, 0);
      group.add(beaconLight);
    }

    // Hazard barricade jika pod DOWN
    let hazardMesh: THREE.Mesh | null = null;
    if (!s.up) {
      const hazGeo = new THREE.BoxGeometry(1.2, 0.35, 0.06);
      const hazMat = new THREE.MeshBasicMaterial({ color: 0xef4444 });
      hazardMesh = new THREE.Mesh(hazGeo, hazMat);
      hazardMesh.position.set(0, 0.2, 0.8);
      group.add(hazardMesh);
    }

    // Plang kode bay (A-01, W-01, dll)
    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, 1.75, 0);
    group.add(sign);

    // Parkir docking pad di lantai dengan garis kuning
    const pad = new THREE.Mesh(
      new THREE.PlaneGeometry(1.4, 1.1),
      new THREE.MeshBasicMaterial({ color: 0x2e2a24 })
    );
    pad.rotation.x = -Math.PI / 2;
    pad.position.set(0, 0.004, 0.8);
    group.add(pad);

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
   * Autonomous Guided Vehicle (AGV Carrier Bot).
   */
  function createCarrierBot(pod: PodBay, idx: number) {
    const group = new THREE.Group();
    const botColor = pod.up ? 0xe4683f : 0x888277;

    // Sasis robot AGV rendah
    const chassis = new THREE.Mesh(
      new THREE.BoxGeometry(0.48, 0.14, 0.65),
      new THREE.MeshStandardMaterial({ color: 0x1c1917, metalness: 0.7, roughness: 0.3 })
    );
    chassis.position.y = 0.07;
    chassis.castShadow = true;
    chassis.userData = { isBot: true, botId: `BOT-${pod.bayCode}` };
    group.add(chassis);
    interactiveObjects.push(chassis);

    // Bumper samping aksen
    const bumper = new THREE.Mesh(
      new THREE.BoxGeometry(0.5, 0.06, 0.67),
      new THREE.MeshBasicMaterial({ color: botColor })
    );
    bumper.position.y = 0.06;
    group.add(bumper);

    // Telemetry Cargo Box (Kubus muatan data berkilau)
    const cargoGeo = new THREE.BoxGeometry(0.32, 0.22, 0.32);
    const cargoMat = new THREE.MeshStandardMaterial({
      color: pod.up ? COLOR_OK : COLOR_DANGER,
      emissive: pod.up ? COLOR_OK : COLOR_DANGER,
      emissiveIntensity: 0.85
    });
    const cargo = new THREE.Mesh(cargoGeo, cargoMat);
    cargo.position.y = 0.24;
    group.add(cargo);

    // Lampu depan LED (Headlight)
    const headlight = new THREE.PointLight(0xfff8d6, 0.8, 3);
    headlight.position.set(0, 0.12, 0.35);
    group.add(headlight);

    // Hub departure point
    const startPos = new THREE.Vector3(0, 0, -2.8);
    const endPos = pod.dockPosition.clone();
    group.position.copy(startPos);

    scene!.add(group);

    // Offset progress awal agar bot tersebar merata di jalanan
    const initialProgress = (idx * 0.18) % 1.0;
    const initialSpeed = 0.14 / Math.max(0.4, (pod.millis || 150) / 200);

    carrierBots.push({
      id: `BOT-${pod.bayCode}`,
      targetPodName: pod.name,
      group,
      cargoMesh: cargo,
      headlight,
      state: 'to_pod',
      progress: initialProgress,
      speed: initialSpeed,
      timer: 0,
      startPos,
      endPos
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
      bmat.color.copy(color);
      bmat.emissive.copy(color);
      bmat.emissiveIntensity = s.up ? 1.0 : 0.4;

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
        mat.emissiveIntensity = 0.9;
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
        mat.emissiveIntensity = 0.85;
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
        mat.emissiveIntensity = 0.85;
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

    // 1. Interpolasi Halus Kamera
    camCurrentPos.lerp(camTargetPos, 0.06);
    camCurrentLook.lerp(camTargetLook, 0.06);
    camera.position.copy(camCurrentPos);
    camera.lookAt(camCurrentLook);

    // 2. Putaran Radar Antena di Central Hub
    if (radarAntenna) {
      radarAntenna.rotation.y += 0.025;
    }

    // 3. Simulasi Pergerakan Autonomous Carrier Bots (AGV Shuttles)
    carrierBots.forEach((bot) => {
      const targetPod = podBays.find((p) => p.name === bot.targetPodName);

      if (bot.state === 'to_pod') {
        bot.progress += dt * bot.speed;
        if (bot.progress >= 1.0) {
          bot.progress = 1.0;
          bot.state = 'unloading';
          bot.timer = 0;
        }
        // Jalanan L-shape (North Avenue -> Cross Street -> Dock)
        const midZ = bot.endPos.z;
        const current = new THREE.Vector3();
        if (bot.progress < 0.5) {
          // Fase 1: Keluar dari Hub menyusuri Avenue Z
          const subT = bot.progress / 0.5;
          current.lerpVectors(bot.startPos, new THREE.Vector3(0, 0, midZ), subT);
          bot.group.rotation.y = bot.endPos.z > bot.startPos.z ? 0 : Math.PI;
        } else {
          // Fase 2: Belok ke arah dermaga Pod X
          const subT = (bot.progress - 0.5) / 0.5;
          current.lerpVectors(new THREE.Vector3(0, 0, midZ), bot.endPos, subT);
          bot.group.rotation.y = bot.endPos.x > 0 ? Math.PI / 2 : -Math.PI / 2;
        }
        bot.group.position.copy(current);
        bot.cargoMesh.visible = true;
      } else if (bot.state === 'unloading') {
        // Berhenti di dock bay, loading/unloading cargo
        bot.timer += dt;
        // Animasi bongkar muat: cargo sedikit terangkat ke intake pod
        bot.cargoMesh.position.y = 0.24 + Math.sin(bot.timer * 4) * 0.12;

        if (bot.timer > 1.2) {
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
        // Jalur kembali ke hub
        const midZ = bot.endPos.z;
        const current = new THREE.Vector3();
        if (bot.progress < 0.5) {
          const subT = bot.progress / 0.5;
          current.lerpVectors(bot.endPos, new THREE.Vector3(0, 0, midZ), subT);
          bot.group.rotation.y = bot.endPos.x > 0 ? -Math.PI / 2 : Math.PI / 2;
        } else {
          const subT = (bot.progress - 0.5) / 0.5;
          current.lerpVectors(new THREE.Vector3(0, 0, midZ), bot.startPos, subT);
          bot.group.rotation.y = Math.PI;
        }
        bot.group.position.copy(current);
        // Muatan kosong saat kembali
        bot.cargoMesh.visible = false;
      } else if (bot.state === 'idle') {
        bot.timer += dt;
        if (bot.timer > 0.8 && targetPod?.up) {
          bot.state = 'to_pod';
          bot.progress = 0;
        }
      }

      // Jika bot ini sedang disorot/ditracking kamera
      if (trackedBotId === bot.id) {
        camTargetLook.copy(bot.group.position).add(new THREE.Vector3(0, 0.4, 0));
        camTargetPos.copy(bot.group.position).add(new THREE.Vector3(3.5, 3.0, 3.5));
      }
    });

    // 4. Update HUD Screen Coordinates jika ada target aktif
    if (inspection && canvasEl) {
      const targetPos = new THREE.Vector3();
      if (inspection.type === 'hub') {
        targetPos.set(0, 2.0, -4.5);
      } else {
        const found = podBays.find((x) => x.name === (inspection as { name: string }).name);
        if (found) targetPos.copy(found.podGroup.position).add(new THREE.Vector3(0, 1.8, 0));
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

      orbitSpherical.theta -= deltaX * 0.006;
      orbitSpherical.phi = Math.max(
        0.25,
        Math.min(Math.PI / 2.1, orbitSpherical.phi - deltaY * 0.006)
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
        camTargetLook.set(0, 1.0, -4.5);
        camTargetPos.set(0, 4.5, 0.5);

        if (inspectionSpotlight) {
          inspectionSpotlight.position.set(0, 6, -4.5);
          inspectionSpotlight.target.position.set(0, 0.9, -4.5);
          inspectionSpotlight.intensity = 2.5;
        }

        const memText = host?.memTotalKb
          ? `${Math.round(((host.memTotalKb - host.memAvailableKb) / host.memTotalKb) * 100)}%`
          : 'N/A';
        const diskText = host?.diskTotalBytes
          ? `${Math.round(((host.diskTotalBytes - host.diskFreeBytes) / host.diskTotalBytes) * 100)}%`
          : 'N/A';

        inspection = {
          type: 'hub',
          name: 'CENTRAL COMMAND HUB',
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
          // Sorot lampu spotlight langsung ke pod
          if (inspectionSpotlight) {
            inspectionSpotlight.position.copy(p.podGroup.position).add(new THREE.Vector3(0, 5, 0));
            inspectionSpotlight.target.position.copy(p.podGroup.position);
            inspectionSpotlight.intensity = 3.2;
          }

          // Arahkan kamera sinematik ke pod
          camTargetLook.copy(p.podGroup.position).add(new THREE.Vector3(0, 0.6, 0));
          camTargetPos.copy(p.podGroup.position).add(new THREE.Vector3(3.2, 3.2, 3.2));

          const bot = carrierBots.find((b) => b.targetPodName === p.name);
          const botStateText =
            bot?.state === 'to_pod'
              ? 'AGV EN ROUTE'
              : bot?.state === 'unloading'
                ? 'DOCKING // SYNCING'
                : bot?.state === 'to_hub'
                  ? 'RETURNING TO HUB'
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
      // Klik di luar membatalkan seleksi dan mereset spotlight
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
        const { bg } = themeInfo();
        scene.background = bg;
        (scene.fog as THREE.Fog).color.copy(bg);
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

<!-- svelte-ignore a11y_no_noninteractive_element_interactions a11y_click_events_have_key_events a11y_no_noninteractive_tabindex -->
<div
  class="scene-container"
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

  <!-- Diorama View Angle Selector -->
  <div class="scene-toolbar" role="toolbar" aria-label="Sudut Pandang Diorama">
    <div class="preset-group">
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'diorama'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('diorama');
        }}
        title="Sudut Pandang Isometrik Diorama"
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
        title="Tampak Atas Lapangan Fasilitas"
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
        title="Sudut Pandang Jalanan Bot AGV"
      >
        STREET VIEW
      </button>
    </div>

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
    <span class="coord-tag">FACILITY // DIORAMA_ZONE_01</span>
    <span class="coord-sub">
      FLEET: {carrierBots.length} AGV BOTS · BAYS: {podBays.length} ACTIVE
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
              <span class="hud-label">BOT ACTIVITY</span>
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
    aspect-ratio: 21 / 9;
    max-height: 42vh;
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
  }

  .preset-group {
    display: flex;
    background: rgba(18, 16, 14, 0.85);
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

  .reset-btn {
    background: rgba(18, 16, 14, 0.85);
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
