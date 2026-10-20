<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "Hyper-Realistic Truck Freight Logistics Terminal & Intermodal Depot Diorama".
   *
   * Fitur Arsitektur & Realisme Fotorealistik (GTA V / SnowRunner / ETS2 Fidelity):
   * - Articulated Semi-Trailer Trucks (18-Wheelers): Traktor sasis I-beam ganda, bemper baja, grill radiator krom,
   *   kaca depan aerodinamis bertabir visor & wiper ganda, spion ganda bertangkai baja, tangki solar silinder krom ganda,
   *   knalpot vertikal krom, 5 lampu clearance amber atap kabin, dan gandengan kontainer intermodal bergelombang (corrugated).
   * - Dermaga Muat Gudang Logistik (Cross-Dock Freight Terminal): Bukaan bay struktural dengan pintu gulung sectional berpanel kaca,
   *   balok karet tebal penahan benturan (rubber dock bumpers), dock leveler hidrolik bordes baja, kanopi kantilever dengan downlight,
   *   dan lampu sinyal lalu lintas dermaga (Merah = kargo sedang bongkar muat, Hijau = dermaga siap menerima armada).
   * - Kinematika Artikulasi & Suspensi Realistis: Gandengan trailer berbelok natural mengikuti traktor (angular lag lerp),
   *   suspensi menunduk (pitch dip) saat pengereman di dock, lampu mundur putih menyala terang + hazard amber berkedip saat docking.
   * - Pavement Dressing: Aspal kasar terminal dengan jejak karet ban hitam (tire skid marks) melengkung di depan dermaga dan tikungan apron.
   * - Kontrol Kamera & Zoom Halus: Mouse wheel zoom, tombol Zoom (+) / (-), orbit 360°, dan preset sudut pandang (DIORAMA, YARD, STREET, DOCK).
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
  type ViewPreset = 'diorama' | 'yard' | 'street' | 'dock' | 'stackyard';
  let activePreset = $state<ViewPreset>('diorama');
  let isNightOps = $state<boolean>(false);
  let selectedPodId = $state<string | null>(null);
  let trackedBotId = $state<string | null>(null);
  let zoomLevel = $state<number>(100);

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
  const CAM_PRESETS: Record<
    ViewPreset,
    { pos: THREE.Vector3; target: THREE.Vector3; radius: number }
  > = {
    diorama: {
      pos: new THREE.Vector3(26, 22, 28),
      target: new THREE.Vector3(0, 1.0, 0),
      radius: 44
    },
    yard: {
      pos: new THREE.Vector3(0.1, 38.0, 18.0),
      target: new THREE.Vector3(0, 0.5, 0),
      radius: 42
    },
    street: {
      pos: new THREE.Vector3(8.5, 4.2, 12.5),
      target: new THREE.Vector3(-0.5, 1.0, -1.0),
      radius: 16
    },
    dock: {
      pos: new THREE.Vector3(-6.2, 4.2, 8.5),
      target: new THREE.Vector3(-5.2, 1.2, 0.0),
      radius: 12
    },
    stackyard: {
      pos: new THREE.Vector3(-26, 14, 10),
      target: new THREE.Vector3(-17, 2.5, -3),
      radius: 28
    }
  };

  let camCurrentPos = new THREE.Vector3(26, 22, 28);
  let camTargetPos = new THREE.Vector3(26, 22, 28);
  let camCurrentLook = new THREE.Vector3(0, 1.0, 0);
  let camTargetLook = new THREE.Vector3(0, 1.0, 0);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitSpherical = new THREE.Spherical(22, Math.PI / 3.2, Math.PI / 4);

  // Sumber Cahaya Utama
  let sunLight: THREE.DirectionalLight | null = null;
  let skyFillLight: THREE.DirectionalLight | null = null;
  let ambientLight: THREE.AmbientLight | null = null;
  let inspectionSpotlight: THREE.SpotLight | null = null;
  let streetlights: THREE.PointLight[] = [];
  let towerFloodlights: THREE.SpotLight[] = [];

  // Material Dinamis (Dipengaruhi Night Ops / Day)
  let mainRoadMesh: THREE.Mesh | null = null;
  let wetPuddleMeshes: THREE.Mesh[] = [];

  // Elemen Dinamis Kampus Datacenter
  let hubGroup: THREE.Group | null = null;
  let radarAntenna: THREE.Group | null = null;
  let hvacFans: THREE.Mesh[] = [];
  let microLeds: { mesh: THREE.Mesh; rate: number; offset: number }[] = [];
  let coolingVapors: THREE.Mesh[] = [];
  let cctvCameras: THREE.Group[] = [];
  let dustParticles: THREE.Points | null = null;

  // Forklift AGV Dinamis
  let forkliftGroup: THREE.Group | null = null;
  let forkliftMastCarriage: THREE.Group | null = null;
  let forkliftPallet: THREE.Group | null = null;
  let forkliftState: 'moving_to_load' | 'lifting' | 'moving_to_drop' | 'lowering' =
    'moving_to_load';
  let forkliftProgress = 0;
  let forkliftTimer = 0;

  let cpuSegments: THREE.Mesh[] = [];
  let memSegments: THREE.Mesh[] = [];
  let diskSegments: THREE.Mesh[] = [];

  // Data Loading Bays & Articulated Semi-Rig Trucks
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
    stagingPosition: THREE.Vector3;
    dockHeading: number;
    inboundP0: THREE.Vector3;
    inboundP1: THREE.Vector3;
    inboundP2: THREE.Vector3;
    outboundP0: THREE.Vector3;
    outboundP1: THREE.Vector3;
    outboundP2: THREE.Vector3;
    beaconMesh: THREE.Mesh;
    beaconLight: THREE.PointLight | null;
    beaconHalo: THREE.Sprite | null;
    hazardMesh: THREE.Mesh | null;
    dockLightRed?: THREE.Mesh | null;
    dockLightGreen?: THREE.Mesh | null;
    rollupDoor?: THREE.Group | null;
  };

  type WheelSet = {
    fl: THREE.Mesh;
    fr: THREE.Mesh;
    tractorDuals: THREE.Mesh[];
    trailerDuals: THREE.Mesh[];
  };

  type CarrierBot = {
    id: string;
    targetPodName: string;
    group: THREE.Group;
    tractorGroup: THREE.Group;
    trailerGroup: THREE.Group;
    frontSteerGroup: THREE.Group;
    steerPivots: { fl: THREE.Group; fr: THREE.Group };
    wheels: WheelSet;
    headlight: THREE.SpotLight;
    headlightHalo: THREE.Sprite;
    reverseLight: THREE.SpotLight;
    reverseLenses: THREE.Mesh[];
    hazardLenses: THREE.Mesh[];
    roofClearanceLights: THREE.Mesh[];
    exhaustPipe: THREE.Mesh;
    state: 'transit_to_dock' | 'docked_loading' | 'dispatch' | 'idle';
    progress: number;
    speed: number;
    timer: number;
    pitchAngle: number;
    trailerWorldYaw: number;
    dockHeading: number;
    stagingPos: THREE.Vector3;
    dockPos: THREE.Vector3;
    inboundP0: THREE.Vector3;
    inboundP1: THREE.Vector3;
    inboundP2: THREE.Vector3;
    outboundP0: THREE.Vector3;
    outboundP1: THREE.Vector3;
    outboundP2: THREE.Vector3;
    lastPos: THREE.Vector3;
  };

  let podBays = $state<PodBay[]>([]);
  let carrierBots = $state<CarrierBot[]>([]);
  let interactiveObjects: THREE.Object3D[] = [];

  const raycaster = new THREE.Raycaster();
  const pointer = new THREE.Vector2(-999, -999);

  let generatedTextures: THREE.Texture[] = [];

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
      roadAsphalt: isNightOps ? 0x11100e : isDocDark ? 0x181613 : 0xeee9dd,
      roadMarking: isNightOps ? 0x3d3830 : isDocDark ? 0x4a453d : 0xc4bcac,
      podWall: isNightOps ? 0x1e1c19 : isDocDark ? 0x26231e : 0xe4dfd4,
      podRoof: isNightOps ? 0x141210 : isDocDark ? 0x171513 : 0xd2cbbd,
      metalSteel: isNightOps ? 0x2b2722 : isDocDark ? 0x3d3831 : 0x7a7469,
      pipeCoolant: 0x0284c7,
      pipeReturn: 0xe07a24,
      safetyYellow: 0xeab308,
      hazardBlack: 0x181614
    };
  }

  // =========================================================================
  // Kontrol Zoom & Preset Kamera
  // =========================================================================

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
    orbitSpherical.radius = target.radius;
    updateZoomDisplay();
  }

  function zoomIn() {
    orbitSpherical.radius = Math.max(7.5, orbitSpherical.radius - 3.2);
    applySphericalToCamTarget();
    updateZoomDisplay();
  }

  function zoomOut() {
    orbitSpherical.radius = Math.min(38.0, orbitSpherical.radius + 3.2);
    applySphericalToCamTarget();
    updateZoomDisplay();
  }

  function handleWheel(e: WheelEvent) {
    if (reduced) return;
    e.preventDefault();
    const zoomDelta = e.deltaY * 0.018;
    orbitSpherical.radius = THREE.MathUtils.clamp(orbitSpherical.radius + zoomDelta, 7.5, 38.0);
    applySphericalToCamTarget();
    updateZoomDisplay();
  }

  function applySphericalToCamTarget() {
    const newOffset = new THREE.Vector3().setFromSpherical(orbitSpherical);
    camTargetPos.copy(camTargetLook).add(newOffset);
  }

  function updateZoomDisplay() {
    zoomLevel = Math.round((22 / orbitSpherical.radius) * 100);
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
      scene.fog.near = isNightOps ? 36 : 48;
      scene.fog.far = isNightOps ? 105 : 125;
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

    towerFloodlights.forEach((spot) => {
      spot.intensity = isNightOps ? 3.6 : 0.8;
    });

    // Efek aspal basah di malam hari (Wet Pavement Shading)
    if (mainRoadMesh) {
      const mat = mainRoadMesh.material as THREE.MeshStandardMaterial;
      mat.roughness = isNightOps ? 0.24 : 0.85;
      mat.metalness = isNightOps ? 0.38 : 0.1;
      mat.needsUpdate = true;
    }

    wetPuddleMeshes.forEach((p) => {
      p.visible = isNightOps;
    });

    streetlights.forEach((l) => {
      l.intensity = isNightOps ? 2.6 : 0.6;
    });

    carrierBots.forEach((bot) => {
      bot.headlight.intensity = isNightOps ? 3.4 : 1.2;
      bot.headlightHalo.material.opacity = isNightOps ? 0.85 : 0.35;
    });

    podBays.forEach((pod) => {
      if (pod.beaconHalo) {
        pod.beaconHalo.material.opacity = isNightOps ? 0.9 : 0.4;
      }
    });
  }

  // =========================================================================
  // Generator PBR Normal Maps & Procedural Textures
  // =========================================================================

  /**
   * Membuat PBR Normal Map untuk permukaan aspal mikro (Pebble Asphalt Bump).
   */
  function createAsphaltNormalMap(): THREE.CanvasTexture {
    const size = 512;
    const cv = document.createElement('canvas');
    cv.width = size;
    cv.height = size;
    const ctx = cv.getContext('2d')!;

    // 1. Buat height map berbasis pseudo-perlin noise
    const hData = new Float32Array(size * size);
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const n1 = Math.sin(x * 0.15) * Math.cos(y * 0.15) * 0.4;
        const n2 = (Math.random() - 0.5) * 0.6;
        hData[y * size + x] = n1 + n2;
      }
    }

    // 2. Sobel filter untuk mengonversi height map menjadi Normal Map RGB
    const imgData = ctx.createImageData(size, size);
    const data = imgData.data;
    const strength = 2.4;

    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const left = hData[y * size + Math.max(0, x - 1)];
        const right = hData[y * size + Math.min(size - 1, x + 1)];
        const up = hData[Math.max(0, y - 1) * size + x];
        const down = hData[Math.min(size - 1, y + 1) * size + x];

        const dx = (right - left) * strength;
        const dy = (down - up) * strength;
        const dz = 1.0;

        const len = Math.sqrt(dx * dx + dy * dy + dz * dz);
        const nx = dx / len;
        const ny = dy / len;
        const nz = dz / len;

        const idx = (y * size + x) * 4;
        data[idx] = Math.round((nx * 0.5 + 0.5) * 255);
        data[idx + 1] = Math.round((ny * 0.5 + 0.5) * 255);
        data[idx + 2] = Math.round((nz * 0.5 + 0.5) * 255);
        data[idx + 3] = 255;
      }
    }
    ctx.putImageData(imgData, 0, 0);

    const tex = new THREE.CanvasTexture(cv);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(4, 8);
    generatedTextures.push(tex);
    return tex;
  }

  /**
   * PBR Normal Map untuk seng seng bergelombang (Corrugated Metal Siding).
   */
  function createCorrugatedMetalNormalMap(): THREE.CanvasTexture {
    const size = 256;
    const cv = document.createElement('canvas');
    cv.width = size;
    cv.height = size;
    const ctx = cv.getContext('2d')!;
    const imgData = ctx.createImageData(size, size);
    const data = imgData.data;

    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const slope = Math.cos(x * 0.25) * 0.8;
        const len = Math.sqrt(slope * slope + 1.0);
        const nx = slope / len;
        const nz = 1.0 / len;

        const idx = (y * size + x) * 4;
        data[idx] = Math.round((nx * 0.5 + 0.5) * 255);
        data[idx + 1] = 128;
        data[idx + 2] = Math.round((nz * 0.5 + 0.5) * 255);
        data[idx + 3] = 255;
      }
    }
    ctx.putImageData(imgData, 0, 0);

    const tex = new THREE.CanvasTexture(cv);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(3, 1);
    generatedTextures.push(tex);
    return tex;
  }

  /**
   * PBR Normal Map khusus dinding peti kemas kontainer (Intermodal Shipping Container Ribs).
   */
  function createCorrugatedContainerNormalMap(): THREE.CanvasTexture {
    const size = 256;
    const cv = document.createElement('canvas');
    cv.width = size;
    cv.height = size;
    const ctx = cv.getContext('2d')!;
    const imgData = ctx.createImageData(size, size);
    const data = imgData.data;

    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const phase = (x % 16) / 16;
        let slope = 0;
        if (phase < 0.25) slope = 1.0;
        else if (phase < 0.5) slope = 0;
        else if (phase < 0.75) slope = -1.0;
        else slope = 0;

        const len = Math.sqrt(slope * slope + 1.0);
        const nx = slope / len;
        const nz = 1.0 / len;

        const idx = (y * size + x) * 4;
        data[idx] = Math.round((nx * 0.5 + 0.5) * 255);
        data[idx + 1] = 128;
        data[idx + 2] = Math.round((nz * 0.5 + 0.5) * 255);
        data[idx + 3] = 255;
      }
    }
    ctx.putImageData(imgData, 0, 0);

    const tex = new THREE.CanvasTexture(cv);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(8, 2);
    generatedTextures.push(tex);
    return tex;
  }

  /**
   * Decal Jejak Karet Ban Hitam (Tire Skid Marks & Wear Decal) di Area Manuver Apron.
   */
  function createTireSkidDecalTexture(): THREE.CanvasTexture {
    const cv = document.createElement('canvas');
    cv.width = 256;
    cv.height = 256;
    const ctx = cv.getContext('2d')!;
    ctx.clearRect(0, 0, 256, 256);

    ctx.strokeStyle = 'rgba(12, 10, 8, 0.42)';
    ctx.lineWidth = 14;
    ctx.lineCap = 'round';

    [-18, 18].forEach((offset) => {
      ctx.beginPath();
      ctx.arc(128 + offset, 128, 76, 0.2, Math.PI * 0.95);
      ctx.stroke();
    });

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);
    return tex;
  }

  /**
   * Halo Bloom Luminous Billboard Texture untuk lampu sorot & status beacons.
   */
  function createHaloGlowTexture(colorHex: string): THREE.CanvasTexture {
    const cv = document.createElement('canvas');
    cv.width = 128;
    cv.height = 128;
    const ctx = cv.getContext('2d')!;

    const grad = ctx.createRadialGradient(64, 64, 4, 64, 64, 64);
    grad.addColorStop(0, colorHex);
    grad.addColorStop(0.35, colorHex.replace(')', ', 0.6)').replace('rgb', 'rgba'));
    grad.addColorStop(0.7, colorHex.replace(')', ', 0.15)').replace('rgb', 'rgba'));
    grad.addColorStop(1, 'rgba(0, 0, 0, 0)');

    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 128, 128);

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);
    return tex;
  }

  function makeHaloSprite(colorRgb = 'rgb(255, 240, 200)', scale = 0.85): THREE.Sprite {
    const tex = createHaloGlowTexture(colorRgb);
    const mat = new THREE.SpriteMaterial({
      map: tex,
      transparent: true,
      blending: THREE.AdditiveBlending,
      depthWrite: false
    });
    const sprite = new THREE.Sprite(mat);
    sprite.scale.set(scale, scale, 1);
    return sprite;
  }

  function createProceduralRoadTexture(): THREE.CanvasTexture {
    const cv = document.createElement('canvas');
    cv.width = 1024;
    cv.height = 1024;
    const ctx = cv.getContext('2d')!;

    ctx.fillStyle = isNightOps ? '#141311' : '#22201d';
    ctx.fillRect(0, 0, 1024, 1024);

    const imgData = ctx.getImageData(0, 0, 1024, 1024);
    const data = imgData.data;
    for (let i = 0; i < data.length; i += 4) {
      const noise = (Math.random() - 0.5) * 16;
      data[i] = Math.max(0, Math.min(255, data[i] + noise));
      data[i + 1] = Math.max(0, Math.min(255, data[i + 1] + noise));
      data[i + 2] = Math.max(0, Math.min(255, data[i + 2] + noise));
    }
    ctx.putImageData(imgData, 0, 0);

    ctx.strokeStyle = 'rgba(235, 230, 218, 0.75)';
    ctx.lineWidth = 14;
    ctx.setLineDash([40, 30]);
    ctx.beginPath();
    ctx.moveTo(512, 0);
    ctx.lineTo(512, 1024);
    ctx.stroke();

    ctx.setLineDash([]);
    ctx.strokeStyle = 'rgba(234, 179, 8, 0.75)';
    ctx.lineWidth = 12;
    ctx.beginPath();
    ctx.moveTo(60, 0);
    ctx.lineTo(60, 1024);
    ctx.moveTo(964, 0);
    ctx.lineTo(964, 1024);
    ctx.stroke();

    ctx.fillStyle = 'rgba(235, 230, 218, 0.8)';
    drawRoadArrow(ctx, 380, 280, -Math.PI / 2);
    drawRoadArrow(ctx, 640, 740, Math.PI / 2);

    drawManhole(ctx, 430, 520, 48);

    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    generatedTextures.push(tex);
    return tex;
  }

  function drawRoadArrow(ctx: CanvasRenderingContext2D, x: number, y: number, rot: number) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(rot);
    ctx.beginPath();
    ctx.moveTo(0, -45);
    ctx.lineTo(30, -10);
    ctx.lineTo(12, -10);
    ctx.lineTo(12, 45);
    ctx.lineTo(-12, 45);
    ctx.lineTo(-12, -10);
    ctx.lineTo(-30, -10);
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  }

  function drawManhole(ctx: CanvasRenderingContext2D, x: number, y: number, r: number) {
    ctx.save();
    ctx.translate(x, y);
    ctx.fillStyle = '#0f0e0c';
    ctx.beginPath();
    ctx.arc(0, 0, r + 4, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#262420';
    ctx.beginPath();
    ctx.arc(0, 0, r, 0, Math.PI * 2);
    ctx.fill();

    ctx.strokeStyle = '#383530';
    ctx.lineWidth = 3;
    for (let i = 0; i < 8; i++) {
      const a = (i * Math.PI) / 4;
      ctx.beginPath();
      ctx.moveTo(Math.cos(a) * 8, Math.sin(a) * 8);
      ctx.lineTo(Math.cos(a) * (r - 6), Math.sin(a) * (r - 6));
      ctx.stroke();
    }
    ctx.restore();
  }

  function createHazardChevronTexture(): THREE.CanvasTexture {
    const cv = document.createElement('canvas');
    cv.width = 256;
    cv.height = 256;
    const ctx = cv.getContext('2d')!;

    ctx.fillStyle = '#eab308';
    ctx.fillRect(0, 0, 256, 256);

    ctx.fillStyle = '#181614';
    const stripeW = 32;
    for (let x = -256; x < 512; x += stripeW * 2) {
      ctx.beginPath();
      ctx.moveTo(x, 0);
      ctx.lineTo(x + stripeW, 0);
      ctx.lineTo(x + stripeW + 256, 256);
      ctx.lineTo(x + 256, 256);
      ctx.closePath();
      ctx.fill();
    }

    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    generatedTextures.push(tex);
    return tex;
  }

  function makeContactShadow(w: number, d: number, opacity = 0.38): THREE.Mesh {
    const cv = document.createElement('canvas');
    cv.width = 128;
    cv.height = 128;
    const ctx = cv.getContext('2d')!;
    const grad = ctx.createRadialGradient(64, 64, 10, 64, 64, 64);
    grad.addColorStop(0, `rgba(0, 0, 0, ${opacity})`);
    grad.addColorStop(0.6, `rgba(0, 0, 0, ${opacity * 0.5})`);
    grad.addColorStop(1, 'rgba(0, 0, 0, 0)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 128, 128);

    const tex = new THREE.CanvasTexture(cv);
    generatedTextures.push(tex);

    const geo = new THREE.PlaneGeometry(w, d);
    const mat = new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      depthWrite: false
    });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.rotation.x = -Math.PI / 2;
    mesh.position.y = 0.003;
    return mesh;
  }

  /**
   * Evaluasi Kurva Bézier Kuadratik 3D untuk Manuver Halus Kendaraan Berat.
   */
  function getBezierPoint(
    p0: THREE.Vector3,
    p1: THREE.Vector3,
    p2: THREE.Vector3,
    t: number
  ): THREE.Vector3 {
    const invT = 1 - t;
    return new THREE.Vector3(
      invT * invT * p0.x + 2 * invT * t * p1.x + t * t * p2.x,
      0,
      invT * invT * p0.z + 2 * invT * t * p1.z + t * t * p2.z
    );
  }

  function getBezierTangent(
    p0: THREE.Vector3,
    p1: THREE.Vector3,
    p2: THREE.Vector3,
    t: number
  ): THREE.Vector3 {
    const invT = 1 - t;
    return new THREE.Vector3(
      2 * invT * (p1.x - p0.x) + 2 * t * (p2.x - p1.x),
      0,
      2 * invT * (p1.z - p0.z) + 2 * t * (p2.z - p1.z)
    );
  }

  // =========================================================================
  // Pembangunan Scene Utama & Infrastruktur Kampus
  // =========================================================================

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 36 : 48, isNightOps ? 105 : 125);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 480;

    camera = new THREE.PerspectiveCamera(35, w / h, 0.1, 250);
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
    sunLight.position.set(24, 32, 24);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(2048, 2048);
    sunLight.shadow.camera.near = 2;
    sunLight.shadow.camera.far = 100;
    sunLight.shadow.camera.left = -32;
    sunLight.shadow.camera.right = 32;
    sunLight.shadow.camera.top = 32;
    sunLight.shadow.camera.bottom = -32;
    sunLight.shadow.bias = -0.0003;
    scene.add(sunLight);

    skyFillLight = new THREE.DirectionalLight(0xdbe3ed, 0.7);
    skyFillLight.position.set(-18, 16, -14);
    scene.add(skyFillLight);

    ambientLight = new THREE.AmbientLight(0xffffff, 0.45);
    scene.add(ambientLight);

    // Spotlight inspeksi interaktif yang menyorot pod/hub terpilih
    inspectionSpotlight = new THREE.SpotLight(0xffffff, 0, 36, Math.PI / 5.5, 0.35, 1.2);
    inspectionSpotlight.position.set(0, 14, 0);
    inspectionSpotlight.castShadow = true;
    scene.add(inspectionSpotlight);
    scene.add(inspectionSpotlight.target);

    // Bangun elemen kampus mega-terminal logistik lengkap
    buildCampusPlatform();
    buildCentralCommandHQ();
    buildIndustrialStreetlights();
    buildHighMastLatticeFloodlights();
    buildContainerStackingYard();
    buildWeighStationAndCheckpoint();
    buildYardLivingPropsAndClutter();
    buildTransformerSubstation();
    buildCoolingTowers();
    buildBackupGensetStation();
    buildOverheadChilledWaterPipeGantry();
    buildPerimeterFenceAndCheckpoint();
    buildHydraulicForkliftAGV();
    buildAtmosphericDust();

    applyLightingMode();
  }

  /**
   * Platform Kampus Bertingkat dengan Tekstur Aspal PBR & Genangan Air Realistis.
   */
  function buildCampusPlatform() {
    if (!scene) return;
    const { slabBase, slabEdge, tierSlab } = themeInfo();

    // 1. Slab Dasar Utama (Level 0 - Ground Mega Logistics Yard 56x44)
    const slabW = 56;
    const slabL = 44;
    const slabH = 0.8;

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
    const tierW = 12.0;
    const tierL = 7.5;
    const tierH = 0.75;
    const tierGeo = new THREE.BoxGeometry(tierW, tierH, tierL);
    const tierMat = new THREE.MeshStandardMaterial({
      color: tierSlab,
      roughness: 0.82,
      metalness: 0.15
    });
    const tierMesh = new THREE.Mesh(tierGeo, tierMat);
    tierMesh.position.set(-6.8, tierH / 2, 8.8);
    tierMesh.receiveShadow = true;
    tierMesh.castShadow = true;
    scene.add(tierMesh);

    const tierEdgeLine = new THREE.LineSegments(
      new THREE.EdgesGeometry(tierGeo),
      new THREE.LineBasicMaterial({ color: slabEdge, opacity: 0.7, transparent: true })
    );
    tierEdgeLine.position.copy(tierMesh.position);
    scene.add(tierEdgeLine);

    buildPlatformHandrails(tierW, tierL, tierH, tierMesh.position);
    buildSteelStairs(new THREE.Vector3(-0.6, 0, 5.0), tierH, Math.PI);

    // 3. Jaringan Jalanan Aspal Prosedural PBR dengan Peta Normal Bump
    const roadTex = createProceduralRoadTexture();
    const roadNorm = createAsphaltNormalMap();

    const roadMat = new THREE.MeshStandardMaterial({
      map: roadTex,
      normalMap: roadNorm,
      normalScale: new THREE.Vector2(0.8, 0.8),
      roughness: isNightOps ? 0.24 : 0.85,
      metalness: isNightOps ? 0.38 : 0.1
    });

    // Avenue Tengah Utama (North - South Arterial Boulevard)
    mainRoadMesh = new THREE.Mesh(new THREE.PlaneGeometry(5.2, 38), roadMat);
    mainRoadMesh.rotation.x = -Math.PI / 2;
    mainRoadMesh.position.set(0, 0.003, 0);
    mainRoadMesh.receiveShadow = true;
    scene.add(mainRoadMesh);

    // Jalan Lingkar Sayap Barat (West Arterial Loop)
    const westStreet = new THREE.Mesh(new THREE.PlaneGeometry(4.2, 38), roadMat);
    westStreet.rotation.x = -Math.PI / 2;
    westStreet.position.set(-18.5, 0.003, 0);
    westStreet.receiveShadow = true;
    scene.add(westStreet);

    // Jalan Lingkar Sayap Timur (East Arterial Loop)
    const eastStreet = new THREE.Mesh(new THREE.PlaneGeometry(4.2, 38), roadMat);
    eastStreet.rotation.x = -Math.PI / 2;
    eastStreet.position.set(18.5, 0.003, 0);
    eastStreet.receiveShadow = true;
    scene.add(eastStreet);

    // Boulevard Lingkar Utara (North Perimeter Boulevard)
    const northStreet = new THREE.Mesh(new THREE.PlaneGeometry(41, 4.4), roadMat);
    northStreet.rotation.x = -Math.PI / 2;
    northStreet.position.set(0, 0.003, -16);
    northStreet.receiveShadow = true;
    scene.add(northStreet);

    // Boulevard Lingkar Selatan (South Perimeter Boulevard)
    const southStreet = new THREE.Mesh(new THREE.PlaneGeometry(41, 4.4), roadMat);
    southStreet.rotation.x = -Math.PI / 2;
    southStreet.position.set(0, 0.003, 16);
    southStreet.receiveShadow = true;
    scene.add(southStreet);

    // Jalan Penghubung Melintang Tengah (Cross Avenue)
    const crossStreet = new THREE.Mesh(new THREE.PlaneGeometry(41, 4.2), roadMat);
    crossStreet.rotation.x = -Math.PI / 2;
    crossStreet.position.set(0, 0.003, 0);
    crossStreet.receiveShadow = true;
    scene.add(crossStreet);

    // Trotoar / Curb Beton Sepanjang Jalan
    const curbMat = new THREE.MeshStandardMaterial({
      color: 0x9e988e,
      roughness: 0.85,
      metalness: 0.1
    });
    [-2.68, 2.68].forEach((cx) => {
      const curb = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.08, 38), curbMat);
      curb.position.set(cx, 0.04, 0);
      curb.receiveShadow = true;
      scene?.add(curb);
    });

    // Tutup Manhole Besi Cor Saluran Drainase (Cast-Iron Stormwater Manholes)
    const manholeMat = new THREE.MeshStandardMaterial({
      color: 0x181614,
      metalness: 0.85,
      roughness: 0.35
    });
    const manholeGeo = new THREE.CylinderGeometry(0.38, 0.38, 0.02, 16);
    [
      new THREE.Vector3(-2.95, 0.01, -8),
      new THREE.Vector3(2.95, 0.01, -8),
      new THREE.Vector3(-2.95, 0.01, 8),
      new THREE.Vector3(2.95, 0.01, 8),
      new THREE.Vector3(-16.2, 0.01, -8),
      new THREE.Vector3(16.2, 0.01, -8),
      new THREE.Vector3(-16.2, 0.01, 8),
      new THREE.Vector3(16.2, 0.01, 8),
      new THREE.Vector3(0, 0.01, 14),
      new THREE.Vector3(0, 0.01, -14)
    ].forEach((mPos) => {
      const mh = new THREE.Mesh(manholeGeo, manholeMat);
      mh.position.copy(mPos);
      mh.receiveShadow = true;
      scene?.add(mh);
    });

    // Genangan Air Aspal Basah di Malam Hari (Wet Pavement Puddles)
    wetPuddleMeshes = [];
    const puddlePositions = [
      new THREE.Vector3(-1.4, 0.005, 2.4),
      new THREE.Vector3(1.2, 0.005, -2.6),
      new THREE.Vector3(6.2, 0.005, 7.2),
      new THREE.Vector3(-17.2, 0.005, -5.2),
      new THREE.Vector3(17.2, 0.005, 4.8),
      new THREE.Vector3(-4.5, 0.005, -15.5)
    ];

    puddlePositions.forEach((ppos) => {
      const pMesh = new THREE.Mesh(
        new THREE.CircleGeometry(0.9, 16),
        new THREE.MeshStandardMaterial({
          color: 0x050608,
          roughness: 0.04,
          metalness: 0.9,
          transparent: true,
          opacity: 0.88,
          depthWrite: false
        })
      );
      pMesh.rotation.x = -Math.PI / 2;
      pMesh.position.copy(ppos);
      pMesh.visible = isNightOps;
      scene?.add(pMesh);
      wetPuddleMeshes.push(pMesh);
    });

    // 4. Jejak Ban Karet Hitam (Tire Skid & Wear Decals) di Apron Dermaga Logistik
    const skidTex = createTireSkidDecalTexture();
    const skidMat = new THREE.MeshBasicMaterial({
      map: skidTex,
      transparent: true,
      depthWrite: false
    });
    const skidPositions = [
      { pos: new THREE.Vector3(-1.8, 0.004, 0.8), rot: 0 },
      { pos: new THREE.Vector3(1.8, 0.004, 0.8), rot: Math.PI },
      { pos: new THREE.Vector3(-4.8, 0.004, 0.5), rot: Math.PI / 2 },
      { pos: new THREE.Vector3(4.8, 0.004, 0.5), rot: -Math.PI / 2 },
      { pos: new THREE.Vector3(0, 0.004, 2.8), rot: 0.8 },
      { pos: new THREE.Vector3(0, 0.004, -8.2), rot: 0 },
      { pos: new THREE.Vector3(-18.5, 0.004, -4.0), rot: Math.PI / 3 },
      { pos: new THREE.Vector3(18.5, 0.004, 5.0), rot: -Math.PI / 3 }
    ];
    skidPositions.forEach((s) => {
      const sm = new THREE.Mesh(new THREE.PlaneGeometry(2.4, 2.4), skidMat);
      sm.rotation.x = -Math.PI / 2;
      sm.rotation.z = s.rot;
      sm.position.copy(s.pos);
      scene?.add(sm);
    });
  }

  function buildPlatformHandrails(w: number, l: number, h: number, centerPos: THREE.Vector3) {
    if (!scene) return;
    const railMat = new THREE.MeshStandardMaterial({
      color: 0xeab308,
      metalness: 0.6,
      roughness: 0.4
    });

    const frontRailZ = centerPos.z - l / 2 + 0.05;
    const railLength = w - 1.2;
    const railGeo = new THREE.CylinderGeometry(0.02, 0.02, railLength, 6);

    const topRail = new THREE.Mesh(railGeo, railMat);
    topRail.rotation.z = Math.PI / 2;
    topRail.position.set(centerPos.x - 0.6, h + 0.38, frontRailZ);
    scene.add(topRail);

    const midRail = new THREE.Mesh(railGeo, railMat);
    midRail.rotation.z = Math.PI / 2;
    midRail.position.set(centerPos.x - 0.6, h + 0.2, frontRailZ);
    scene.add(midRail);

    const postCount = 6;
    for (let i = 0; i < postCount; i++) {
      const px = centerPos.x - railLength / 2 - 0.6 + (i * railLength) / (postCount - 1);
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.025, 0.42, 6), railMat);
      post.position.set(px, h + 0.21, frontRailZ);
      scene.add(post);
    }
  }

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

  /**
   * Container Stacking Yard: Blok tumpukan kontainer intermodal 20ft/40ft bertingkat 2-3 tier
   * dengan gang rute forklift & marka slot kontainer.
   */
  function buildContainerStackingYard() {
    if (!scene) return;
    const yardGroup = new THREE.Group();
    yardGroup.position.set(-16.5, 0, -3.5);

    // Landasan Beton Tebal Heavy-Duty Container Yard
    const padMat = new THREE.MeshStandardMaterial({
      color: 0x2a2824,
      roughness: 0.8,
      metalness: 0.2
    });
    const pad = new THREE.Mesh(new THREE.BoxGeometry(11.5, 0.12, 22), padMat);
    pad.position.y = 0.06;
    pad.receiveShadow = true;
    yardGroup.add(pad);

    // Garis Pandu & Marka Kuning Slot Kontainer
    const yellowLineMat = new THREE.MeshBasicMaterial({ color: 0xeab308 });
    [-4.5, -0.8, 2.8].forEach((lx) => {
      const line = new THREE.Mesh(new THREE.PlaneGeometry(0.12, 21), yellowLineMat);
      line.rotation.x = -Math.PI / 2;
      line.position.set(lx, 0.125, 0);
      yardGroup.add(line);
    });

    const cNorm = createCorrugatedContainerNormalMap();
    const cornerMat = new THREE.MeshStandardMaterial({
      color: 0x161514,
      metalness: 0.9,
      roughness: 0.2
    });

    // Definisi Blok Tumpukan Kontainer (Stack Specs)
    const containerColors = [
      0x008fa8, // Maersk Cyan
      0x1b365d, // Ocean Navy
      0xc2410c, // Hapag Rust Orange
      0x14532d, // Evergreen Dark Green
      0x831843, // ONE Magenta
      0xb45309 // Yang Ming Gold
    ];

    function makeStackContainer(len: number, colorHex: number): THREE.Group {
      const cg = new THREE.Group();
      const w = 1.35;
      const h = 1.35;
      const bodyMat = new THREE.MeshStandardMaterial({
        color: colorHex,
        normalMap: cNorm,
        normalScale: new THREE.Vector2(1.2, 1.2),
        roughness: 0.45,
        metalness: 0.55
      });
      const body = new THREE.Mesh(new THREE.BoxGeometry(w, h, len), bodyMat);
      body.castShadow = true;
      body.receiveShadow = true;
      cg.add(body);

      // 8 ISO Corner Castings
      [-w / 2 + 0.03, w / 2 - 0.03].forEach((cx) => {
        [-h / 2 + 0.03, h / 2 - 0.03].forEach((cy) => {
          [-len / 2 + 0.03, len / 2 - 0.03].forEach((cz) => {
            const cc = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.06, 0.06), cornerMat);
            cc.position.set(cx, cy, cz);
            cg.add(cc);
          });
        });
      });

      // Pintu Belakang Ganda & Batang Pengunci Baja
      const door = new THREE.Mesh(
        new THREE.PlaneGeometry(w * 0.92, h * 0.92),
        new THREE.MeshStandardMaterial({ color: 0x181716, roughness: 0.5, metalness: 0.5 })
      );
      door.position.set(0, 0, -len / 2 - 0.005);
      door.rotation.y = Math.PI;
      cg.add(door);

      const rodMat = new THREE.MeshStandardMaterial({
        color: 0xd4d4d8,
        metalness: 0.9,
        roughness: 0.2
      });
      [-0.32, -0.1, 0.1, 0.32].forEach((rx) => {
        const rod = new THREE.Mesh(new THREE.CylinderGeometry(0.015, 0.015, h * 0.88, 6), rodMat);
        rod.position.set(rx, 0, -len / 2 - 0.015);
        cg.add(rod);
      });

      return cg;
    }

    // Grid Penempatan Tumpukan Kontainer: Row 1, Row 2, Row 3
    const stackLayout = [
      // Row A (X = -3.2): 40ft (len=4.4) bertingkat 3
      { x: -3.2, z: -7.5, tiers: 3, len: 4.4, color: 0 },
      { x: -3.2, z: -2.8, tiers: 3, len: 4.4, color: 1 },
      { x: -3.2, z: 2.0, tiers: 2, len: 4.4, color: 2 },
      { x: -3.2, z: 6.8, tiers: 3, len: 4.4, color: 3 },

      // Row B (X = 0.8): 20ft & 40ft bertingkat 2-3
      { x: 0.8, z: -8.5, tiers: 2, len: 2.3, color: 4 },
      { x: 0.8, z: -5.8, tiers: 2, len: 2.3, color: 5 },
      { x: 0.8, z: -1.5, tiers: 3, len: 4.4, color: 0 },
      { x: 0.8, z: 3.5, tiers: 3, len: 4.4, color: 2 },
      { x: 0.8, z: 7.8, tiers: 2, len: 2.3, color: 1 },

      // Row C (X = 4.2): 40ft bertingkat 2-3
      { x: 4.2, z: -7.0, tiers: 3, len: 4.4, color: 3 },
      { x: 4.2, z: -2.2, tiers: 2, len: 4.4, color: 5 },
      { x: 4.2, z: 2.8, tiers: 3, len: 4.4, color: 4 },
      { x: 4.2, z: 7.5, tiers: 2, len: 4.4, color: 0 }
    ];

    stackLayout.forEach((spec, sIdx) => {
      for (let tier = 0; tier < spec.tiers; tier++) {
        const colIdx = (spec.color + tier * 2 + sIdx) % containerColors.length;
        const cont = makeStackContainer(spec.len, containerColors[colIdx]);
        cont.position.set(spec.x, 0.12 + 0.68 + tier * 1.38, spec.z);
        yardGroup.add(cont);
      }
    });

    scene.add(yardGroup);
  }

  /**
   * Tower Lampu Sorot Industri Tinggi (High-Mast Steel Lattice Towers)
   * di 4 sudut terminal untuk pencahayaan spektakuler.
   */
  function buildHighMastLatticeFloodlights() {
    if (!scene) return;
    towerFloodlights = [];

    const corners = [
      new THREE.Vector3(-22, 0, -18),
      new THREE.Vector3(22, 0, -18),
      new THREE.Vector3(-22, 0, 18),
      new THREE.Vector3(22, 0, 18)
    ];

    const steelMat = new THREE.MeshStandardMaterial({
      color: 0x3d3830,
      metalness: 0.85,
      roughness: 0.3
    });

    corners.forEach((pos, idx) => {
      const tower = new THREE.Group();
      tower.position.copy(pos);

      // Fondasi Beton Persegi
      const baseMesh = new THREE.Mesh(new THREE.BoxGeometry(1.6, 0.5, 1.6), steelMat);
      baseMesh.position.y = 0.25;
      baseMesh.castShadow = true;
      tower.add(baseMesh);

      // Tiang Rangka Baja Kisi-kisi (Lattice Truss Legs)
      const mastHeight = 10.0;
      const bottomW = 0.85;
      const topW = 0.4;

      [-1, 1].forEach((sx) => {
        [-1, 1].forEach((sz) => {
          const legGeo = new THREE.CylinderGeometry(0.035, 0.045, mastHeight, 6);
          const leg = new THREE.Mesh(legGeo, steelMat);
          leg.position.set(
            (bottomW * sx + topW * sx) / 4,
            mastHeight / 2 + 0.5,
            (bottomW * sz + topW * sz) / 4
          );
          leg.castShadow = true;
          tower.add(leg);
        });
      });

      // Bracing Cincin Horisontal setiap 1.8 unit
      for (let h = 2.0; h < mastHeight; h += 1.8) {
        const ringW = THREE.MathUtils.lerp(bottomW, topW, h / mastHeight);
        const ring = new THREE.Mesh(new THREE.BoxGeometry(ringW, 0.05, ringW), steelMat);
        ring.position.y = h + 0.5;
        tower.add(ring);
      }

      // Platform Catwalk Pemeliharaan di Puncak
      const platGeo = new THREE.BoxGeometry(1.8, 0.12, 1.8);
      const plat = new THREE.Mesh(platGeo, steelMat);
      plat.position.y = mastHeight + 0.5;
      tower.add(plat);

      // Handrails Pengaman Kuning Catwalk
      const railGeo = new THREE.BoxGeometry(1.8, 0.45, 1.8);
      const rail = new THREE.Mesh(
        railGeo,
        new THREE.MeshStandardMaterial({ color: 0xeab308, wireframe: true })
      );
      rail.position.y = mastHeight + 0.75;
      tower.add(rail);

      // Rak Lampu Sorot LED Ganda 5 Unit
      const crossbar = new THREE.Mesh(new THREE.BoxGeometry(1.6, 0.08, 0.2), steelMat);
      crossbar.position.set(0, mastHeight + 0.95, pos.z < 0 ? 0.6 : -0.6);
      tower.add(crossbar);

      for (let l = -2; l <= 2; l++) {
        const lamp = new THREE.Mesh(
          new THREE.BoxGeometry(0.24, 0.18, 0.14),
          new THREE.MeshStandardMaterial({ color: 0x161514, metalness: 0.9 })
        );
        lamp.position.set(l * 0.35, mastHeight + 0.95, pos.z < 0 ? 0.72 : -0.72);
        lamp.rotation.x = pos.z < 0 ? Math.PI / 4 : -Math.PI / 4;
        tower.add(lamp);

        const lens = new THREE.Mesh(
          new THREE.PlaneGeometry(0.22, 0.16),
          new THREE.MeshBasicMaterial({ color: 0xfff6e5 })
        );
        lens.position.set(0, 0, 0.075);
        lamp.add(lens);
      }

      // Lampu Sorot Tembus Tiga Dimensi (Three.js SpotLight)
      const spot = new THREE.SpotLight(
        0xfff3db,
        isNightOps ? 3.6 : 0.8,
        48,
        Math.PI / 3.8,
        0.45,
        1.2
      );
      spot.position.set(0, mastHeight + 0.9, 0);
      spot.target.position.set(pos.x < 0 ? 8 : -8, 0, pos.z < 0 ? 6 : -6);
      tower.add(spot);
      tower.add(spot.target);
      towerFloodlights.push(spot);

      // Lampu Indikator Bahaya Penerbangan Merah Berkedip di Titik Tertinggi
      const beaconGeo = new THREE.SphereGeometry(0.08, 8, 8);
      const beaconMat = new THREE.MeshStandardMaterial({
        color: 0xef4444,
        emissive: 0xef4444,
        emissiveIntensity: 1.5
      });
      const aviationBeacon = new THREE.Mesh(beaconGeo, beaconMat);
      aviationBeacon.position.set(0, mastHeight + 1.2, 0);
      tower.add(aviationBeacon);
      microLeds.push({ mesh: aviationBeacon, rate: 4.0, offset: idx * 0.7 });

      scene?.add(tower);
    });
  }

  /**
   * Pos Timbang & Gerbang Barrier: Checkpoint masuk/keluar dengan jembatan timbang,
   * pos satpam kaca, palang otomatis, dan papan digital.
   */
  function buildWeighStationAndCheckpoint() {
    if (!scene) return;
    const gateGroup = new THREE.Group();
    gateGroup.position.set(0, 0, -17.5);

    // Pulau Pembatas Lalu Lintas Beton Kuning
    const islandMat = new THREE.MeshStandardMaterial({ color: 0x26231e, roughness: 0.7 });
    const island = new THREE.Mesh(new THREE.BoxGeometry(0.9, 0.16, 7.5), islandMat);
    island.position.y = 0.08;
    island.receiveShadow = true;
    gateGroup.add(island);

    const curbMat = new THREE.MeshStandardMaterial({ color: 0xeab308, roughness: 0.4 });
    const islandCurb = new THREE.Mesh(new THREE.BoxGeometry(0.96, 0.08, 7.6), curbMat);
    islandCurb.position.y = 0.04;
    gateGroup.add(islandCurb);

    // Jembatan Timbang Kendaraan Berat (Heavy-Duty Truck Scale Platform)
    const scaleMat = new THREE.MeshStandardMaterial({
      color: 0x1f1d1a,
      metalness: 0.85,
      roughness: 0.3
    });
    const scalePlatform = new THREE.Mesh(new THREE.BoxGeometry(3.2, 0.04, 6.2), scaleMat);
    scalePlatform.position.set(2.2, 0.02, 0);
    scalePlatform.receiveShadow = true;
    gateGroup.add(scalePlatform);

    // Border Kuning Plat Timbang
    const scaleBorder = new THREE.Mesh(
      new THREE.BoxGeometry(3.3, 0.02, 6.3),
      new THREE.MeshStandardMaterial({ color: 0xeab308 })
    );
    scaleBorder.position.set(2.2, 0.01, 0);
    gateGroup.add(scaleBorder);

    // Papan Indikator Timbangan Digital LED (Scoreboard Display)
    const postMat = new THREE.MeshStandardMaterial({ color: 0x3d3830, metalness: 0.8 });
    const post = new THREE.Mesh(new THREE.CylinderGeometry(0.04, 0.04, 1.8, 8), postMat);
    post.position.set(4.0, 0.9, -1.5);
    gateGroup.add(post);

    const signBoard = new THREE.Mesh(
      new THREE.BoxGeometry(0.85, 0.45, 0.12),
      new THREE.MeshStandardMaterial({ color: 0x11100e, roughness: 0.5 })
    );
    signBoard.position.set(4.0, 1.8, -1.5);
    gateGroup.add(signBoard);

    const ledScreen = new THREE.Mesh(
      new THREE.PlaneGeometry(0.78, 0.38),
      new THREE.MeshBasicMaterial({ color: 0x22c55e })
    );
    ledScreen.position.set(4.0, 1.8, -1.435);
    gateGroup.add(ledScreen);

    // Pos Keamanan Kaca & Baja Modern
    const boothGroup = new THREE.Group();
    boothGroup.position.set(-0.02, 0, 0.8);

    const boothBody = new THREE.Mesh(
      new THREE.BoxGeometry(0.75, 1.6, 1.8),
      new THREE.MeshStandardMaterial({ color: 0x181614, metalness: 0.7, roughness: 0.3 })
    );
    boothBody.position.y = 0.96;
    boothBody.castShadow = true;
    boothGroup.add(boothBody);

    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x0a141c,
      metalness: 0.9,
      roughness: 0.1,
      transparent: true,
      opacity: 0.85
    });
    const boothGlass = new THREE.Mesh(new THREE.BoxGeometry(0.78, 0.65, 1.4), glassMat);
    boothGlass.position.y = 1.15;
    boothGroup.add(boothGlass);

    const boothRoof = new THREE.Mesh(
      new THREE.BoxGeometry(1.2, 0.1, 2.2),
      new THREE.MeshStandardMaterial({ color: 0x282520, roughness: 0.5 })
    );
    boothRoof.position.y = 1.82;
    boothGroup.add(boothRoof);

    // Lampu Interior Pos
    const boothLight = new THREE.PointLight(0xfff3db, 1.2, 3.5);
    boothLight.position.set(0, 1.6, 0);
    boothGroup.add(boothLight);

    gateGroup.add(boothGroup);

    // Palang Gerbang Barrier Otomatis (Merah-Putih)
    const armMat = new THREE.MeshStandardMaterial({ color: 0xef4444, metalness: 0.2 });
    [-2.2, 2.2].forEach((bx) => {
      const stand = new THREE.Mesh(new THREE.BoxGeometry(0.25, 0.85, 0.25), postMat);
      stand.position.set(bx > 0 ? 0.35 : -0.35, 0.42, bx > 0 ? 2.2 : -2.2);
      gateGroup.add(stand);

      const arm = new THREE.Mesh(new THREE.BoxGeometry(2.2, 0.06, 0.04), armMat);
      arm.position.set(bx > 0 ? 1.45 : -1.45, 0.75, bx > 0 ? 2.2 : -2.2);
      gateGroup.add(arm);
    });

    // Portal Kanopi Rambu Atas Gerbang (Overhead Gantry Sign)
    const gantryBeam = new THREE.Mesh(
      new THREE.BoxGeometry(9.5, 0.25, 0.35),
      new THREE.MeshStandardMaterial({ color: 0x2e2b26, metalness: 0.8 })
    );
    gantryBeam.position.set(0, 3.4, -3.2);
    gateGroup.add(gantryBeam);

    [-4.6, 4.6].forEach((gx) => {
      const gPost = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.08, 3.4, 8), postMat);
      gPost.position.set(gx, 1.7, -3.2);
      gateGroup.add(gPost);
    });

    const gantrySign = makeDioramaSign('GATE 01 // INTERMODAL FREIGHT TERMINAL', '#eab308');
    gantrySign.position.set(0, 3.85, -3.2);
    gateGroup.add(gantrySign);

    scene.add(gateGroup);
  }

  /**
   * Aset Hidup Pelengkap Lapangan: Palet kayu bertumpuk, safety cones, drum minyak,
   * dumpster industri, dan mobil patroli keamanan kargo.
   */
  function buildYardLivingPropsAndClutter() {
    if (!scene) return;
    const clutterGroup = new THREE.Group();

    // Material Bersama untuk Props
    const woodMat = new THREE.MeshStandardMaterial({
      color: 0x856638,
      roughness: 0.9,
      metalness: 0.05
    });
    const drumYellowMat = new THREE.MeshStandardMaterial({
      color: 0xeab308,
      metalness: 0.7,
      roughness: 0.35
    });
    const drumBlueMat = new THREE.MeshStandardMaterial({
      color: 0x0284c7,
      metalness: 0.7,
      roughness: 0.35
    });
    const drumBlackMat = new THREE.MeshStandardMaterial({
      color: 0x181614,
      metalness: 0.85,
      roughness: 0.25
    });
    const coneMat = new THREE.MeshStandardMaterial({ color: 0xf97316, roughness: 0.4 });
    const dumpsterMat = new THREE.MeshStandardMaterial({
      color: 0x1e3a2b,
      metalness: 0.65,
      roughness: 0.45
    });
    const jerseyMat = new THREE.MeshStandardMaterial({ color: 0xb5afa4, roughness: 0.85 });

    // 1. Tumpukan Palet Kayu Euro (Pallet Stacks)
    function makePalletStack(count: number): THREE.Group {
      const pg = new THREE.Group();
      for (let i = 0; i < count; i++) {
        const p = new THREE.Mesh(new THREE.BoxGeometry(0.85, 0.1, 0.65), woodMat);
        p.position.y = 0.05 + i * 0.105;
        p.rotation.y = (Math.random() - 0.5) * 0.08;
        p.castShadow = true;
        p.receiveShadow = true;
        pg.add(p);
      }
      return pg;
    }

    const palletLocations = [
      new THREE.Vector3(-9.2, 0, -1.8),
      new THREE.Vector3(-9.2, 0, 2.2),
      new THREE.Vector3(9.2, 0, -1.8),
      new THREE.Vector3(9.2, 0, 2.2),
      new THREE.Vector3(-12.5, 0, -8.5),
      new THREE.Vector3(12.5, 0, -8.5),
      new THREE.Vector3(-14.0, 0, 6.0)
    ];
    palletLocations.forEach((pos, idx) => {
      const stack = makePalletStack(4 + (idx % 3));
      stack.position.copy(pos);
      clutterGroup.add(stack);
    });

    // 2. Gugus Drum Minyak 55-Gallon (Oil Drum Clusters)
    const drumGeo = new THREE.CylinderGeometry(0.24, 0.24, 0.75, 12);
    const drumBundMat = new THREE.MeshStandardMaterial({ color: 0xd97706, roughness: 0.5 });

    const drumLocations = [
      new THREE.Vector3(7.5, 0, -3.2),
      new THREE.Vector3(7.5, 0, 4.5),
      new THREE.Vector3(-7.5, 0, -3.2),
      new THREE.Vector3(-15.2, 0, 6.5)
    ];

    drumLocations.forEach((pos) => {
      const dg = new THREE.Group();
      dg.position.copy(pos);

      // Spill Containment Bund (Palet Penampung Tumpahan Kuning)
      const bund = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.1, 1.2), drumBundMat);
      bund.position.y = 0.05;
      dg.add(bund);

      const dColors = [drumYellowMat, drumBlueMat, drumBlackMat, drumYellowMat];
      [-0.26, 0.26].forEach((dx, xi) => {
        [-0.26, 0.26].forEach((dz, zi) => {
          const drum = new THREE.Mesh(drumGeo, dColors[(xi * 2 + zi) % dColors.length]);
          drum.position.set(dx, 0.48, dz);
          drum.castShadow = true;
          dg.add(drum);
        });
      });

      clutterGroup.add(dg);
    });

    // 3. Traffic Safety Cones (Kerucut Pembatas Oranye Reflektif)
    const coneGeo = new THREE.ConeGeometry(0.12, 0.42, 10);
    const collarMat = new THREE.MeshBasicMaterial({ color: 0xffffff });

    const coneLocations = [
      new THREE.Vector3(-2.6, 0, -4.5),
      new THREE.Vector3(2.6, 0, -4.5),
      new THREE.Vector3(-2.6, 0, -1.0),
      new THREE.Vector3(2.6, 0, -1.0),
      new THREE.Vector3(-2.6, 0, 3.5),
      new THREE.Vector3(2.6, 0, 3.5),
      new THREE.Vector3(0.5, 0, -12.5),
      new THREE.Vector3(-0.5, 0, -12.5),
      new THREE.Vector3(-11.5, 0, 0),
      new THREE.Vector3(-11.5, 0, 2.5)
    ];

    coneLocations.forEach((cPos) => {
      const cone = new THREE.Group();
      cone.position.copy(cPos);

      const base = new THREE.Mesh(new THREE.BoxGeometry(0.24, 0.025, 0.24), coneMat);
      base.position.y = 0.0125;
      cone.add(base);

      const body = new THREE.Mesh(coneGeo, coneMat);
      body.position.y = 0.22;
      body.castShadow = true;
      cone.add(body);

      const band = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.09, 0.08, 10), collarMat);
      band.position.y = 0.24;
      cone.add(band);

      clutterGroup.add(cone);
    });

    // 4. Commercial Dumpster Bins (Bak Sampah Kontainer Industri)
    const dumpsterLocations = [
      new THREE.Vector3(10.2, 0, -6.5),
      new THREE.Vector3(-10.2, 0, -6.5),
      new THREE.Vector3(10.2, 0, 7.5)
    ];
    dumpsterLocations.forEach((dPos) => {
      const dump = new THREE.Group();
      dump.position.copy(dPos);

      const dBody = new THREE.Mesh(new THREE.BoxGeometry(1.5, 0.95, 1.05), dumpsterMat);
      dBody.position.y = 0.55;
      dBody.castShadow = true;
      dump.add(dBody);

      const lid = new THREE.Mesh(
        new THREE.BoxGeometry(1.54, 0.06, 1.1),
        new THREE.MeshStandardMaterial({ color: 0x11100e, roughness: 0.6 })
      );
      lid.position.y = 1.05;
      dump.add(lid);

      [-0.6, 0.6].forEach((wx) => {
        [-0.4, 0.4].forEach((wz) => {
          const wheel = new THREE.Mesh(
            new THREE.CylinderGeometry(0.06, 0.06, 0.04, 8),
            new THREE.MeshStandardMaterial({ color: 0x090807, metalness: 0.8 })
          );
          wheel.rotation.z = Math.PI / 2;
          wheel.position.set(wx, 0.06, wz);
          dump.add(wheel);
        });
      });

      clutterGroup.add(dump);
    });

    // 5. Pembatas Beton Jalan (Concrete Jersey Barriers)
    const jerseyLocations = [
      { pos: new THREE.Vector3(-3.2, 0, -11.5), rot: 0 },
      { pos: new THREE.Vector3(3.2, 0, -11.5), rot: 0 },
      { pos: new THREE.Vector3(-3.2, 0, 11.5), rot: 0 },
      { pos: new THREE.Vector3(3.2, 0, 11.5), rot: 0 },
      { pos: new THREE.Vector3(-12.0, 0, -13.0), rot: Math.PI / 2 },
      { pos: new THREE.Vector3(12.0, 0, -13.0), rot: Math.PI / 2 }
    ];
    jerseyLocations.forEach((j) => {
      const bar = new THREE.Mesh(new THREE.BoxGeometry(2.0, 0.45, 0.28), jerseyMat);
      bar.position.set(j.pos.x, 0.225, j.pos.z);
      bar.rotation.y = j.rot;
      bar.castShadow = true;
      clutterGroup.add(bar);
    });

    // 6. Mobil Patroli Keamanan Logistik Terparkir (Security Patrol Pickup Truck)
    const patrolGroup = new THREE.Group();
    patrolGroup.position.set(3.2, 0, -14.5);
    patrolGroup.rotation.y = -Math.PI / 5;

    const truckWhiteMat = new THREE.MeshStandardMaterial({
      color: 0xded8ce,
      metalness: 0.5,
      roughness: 0.3
    });
    const truckDarkMat = new THREE.MeshStandardMaterial({
      color: 0x161514,
      metalness: 0.8,
      roughness: 0.3
    });

    // Sasis & Kabin
    const pCab = new THREE.Mesh(new THREE.BoxGeometry(0.85, 0.55, 1.6), truckWhiteMat);
    pCab.position.y = 0.45;
    pCab.castShadow = true;
    patrolGroup.add(pCab);

    const pCabin = new THREE.Mesh(new THREE.BoxGeometry(0.78, 0.4, 0.8), truckWhiteMat);
    pCabin.position.set(0, 0.8, -0.15);
    patrolGroup.add(pCabin);

    const pGlass = new THREE.Mesh(
      new THREE.BoxGeometry(0.8, 0.32, 0.72),
      new THREE.MeshStandardMaterial({
        color: 0x0a141c,
        metalness: 0.95,
        roughness: 0.05,
        transparent: true,
        opacity: 0.85
      })
    );
    pGlass.position.set(0, 0.8, -0.15);
    patrolGroup.add(pGlass);

    // Lampu Strobo Amber di Atap
    const strobeBar = new THREE.Mesh(
      new THREE.BoxGeometry(0.5, 0.06, 0.12),
      new THREE.MeshStandardMaterial({
        color: 0xf59e0b,
        emissive: 0xf59e0b,
        emissiveIntensity: 1.4
      })
    );
    strobeBar.position.set(0, 1.04, -0.15);
    patrolGroup.add(strobeBar);
    microLeds.push({ mesh: strobeBar, rate: 6.0, offset: 0 });

    // Roda
    [-0.42, 0.42].forEach((wx) => {
      [-0.45, 0.45].forEach((wz) => {
        const wheel = new THREE.Mesh(
          new THREE.CylinderGeometry(0.15, 0.15, 0.08, 12),
          truckDarkMat
        );
        wheel.rotation.z = Math.PI / 2;
        wheel.position.set(wx, 0.15, wz);
        patrolGroup.add(wheel);
      });
    });

    clutterGroup.add(patrolGroup);

    scene.add(clutterGroup);
  }

  /**
   * Menara Pendingin Evaporatif Ganda (Twin Industrial Cooling Towers) dengan Uap Kondensasi.
   */
  function buildCoolingTowers() {
    if (!scene) return;
    const towerGroup = new THREE.Group();
    towerGroup.position.set(-6.8, 0.75, 10.5);

    towerGroup.add(makeContactShadow(4.2, 2.5, 0.45));

    [-1.2, 1.2].forEach((tx) => {
      const subTower = new THREE.Group();
      subTower.position.set(tx, 0, 0);

      const towerBody = new THREE.Mesh(
        new THREE.CylinderGeometry(0.9, 1.15, 1.6, 20),
        new THREE.MeshStandardMaterial({ color: 0x3d3b37, roughness: 0.8, metalness: 0.2 })
      );
      towerBody.position.y = 0.8;
      towerBody.castShadow = true;
      towerBody.receiveShadow = true;
      subTower.add(towerBody);

      const louverRing = new THREE.Mesh(
        new THREE.CylinderGeometry(1.18, 1.18, 0.3, 18, 1, true),
        new THREE.MeshStandardMaterial({ color: 0x181614, metalness: 0.8 })
      );
      louverRing.position.y = 0.25;
      subTower.add(louverRing);

      const fanShroud = new THREE.Mesh(
        new THREE.CylinderGeometry(0.85, 0.85, 0.25, 18),
        new THREE.MeshStandardMaterial({ color: 0x22201d, metalness: 0.7 })
      );
      fanShroud.position.y = 1.7;
      subTower.add(fanShroud);

      const fan = new THREE.Mesh(
        new THREE.CylinderGeometry(0.72, 0.72, 0.05, 6),
        new THREE.MeshStandardMaterial({ color: 0x090807, metalness: 0.9 })
      );
      fan.position.y = 1.72;
      subTower.add(fan);
      hvacFans.push(fan);

      const vaporGeo = new THREE.RingGeometry(0.3, 0.75, 16);
      const vaporMat = new THREE.MeshBasicMaterial({
        color: 0xffffff,
        transparent: true,
        opacity: 0.16,
        side: THREE.DoubleSide,
        depthWrite: false
      });
      const vapor = new THREE.Mesh(vaporGeo, vaporMat);
      vapor.rotation.x = -Math.PI / 2;
      vapor.position.y = 2.0;
      subTower.add(vapor);
      coolingVapors.push(vapor);

      towerGroup.add(subTower);
    });

    scene.add(towerGroup);
  }

  /**
   * Containerized Backup Diesel Generator Station dengan PBR Corrugated Metal.
   */
  function buildBackupGensetStation() {
    if (!scene) return;
    const gensetGroup = new THREE.Group();
    gensetGroup.position.set(16.5, 0, -5.5);

    gensetGroup.add(makeContactShadow(3.4, 2.2, 0.45));

    const corrugatedNorm = createCorrugatedMetalNormalMap();
    const genBody = new THREE.Mesh(
      new THREE.BoxGeometry(2.4, 1.4, 1.3),
      new THREE.MeshStandardMaterial({
        color: 0x2e353b,
        metalness: 0.65,
        roughness: 0.35,
        normalMap: corrugatedNorm,
        normalScale: new THREE.Vector2(0.5, 0.5)
      })
    );
    genBody.position.y = 0.7;
    genBody.castShadow = true;
    gensetGroup.add(genBody);

    const louverMat = new THREE.MeshBasicMaterial({ color: 0x111315 });
    const louver1 = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.8, 0.9), louverMat);
    louver1.position.set(-1.21, 0.7, 0);
    gensetGroup.add(louver1);

    const exhaust = new THREE.Mesh(
      new THREE.CylinderGeometry(0.07, 0.07, 1.2, 8),
      new THREE.MeshStandardMaterial({ color: 0x484239, metalness: 0.85 })
    );
    exhaust.position.set(0.6, 1.9, 0.3);
    exhaust.castShadow = true;
    gensetGroup.add(exhaust);

    const rainCap = new THREE.Mesh(
      new THREE.CylinderGeometry(0.09, 0.09, 0.02, 8),
      new THREE.MeshStandardMaterial({ color: 0x22201d })
    );
    rainCap.rotation.z = Math.PI / 6;
    rainCap.position.set(0.64, 2.52, 0.3);
    gensetGroup.add(rainCap);

    const tank = new THREE.Mesh(
      new THREE.CylinderGeometry(0.32, 0.32, 1.1, 14),
      new THREE.MeshStandardMaterial({ color: 0x8a7024, metalness: 0.7, roughness: 0.3 })
    );
    tank.rotation.z = Math.PI / 2;
    tank.position.set(0, 0.35, 0.95);
    gensetGroup.add(tank);

    scene.add(gensetGroup);
  }

  /**
   * Jembatan Pipa Industri Terisolasi (Overhead Chilled Water Pipe Rack Gantry).
   */
  function buildOverheadChilledWaterPipeGantry() {
    if (!scene) return;
    const { pipeCoolant, pipeReturn } = themeInfo();
    const gantry = new THREE.Group();
    gantry.position.set(0, 0, -1.8);

    const spanW = 10.5;
    const clearanceH = 3.2;

    const steelMat = new THREE.MeshStandardMaterial({
      color: 0x3d3831,
      metalness: 0.8,
      roughness: 0.3
    });

    [-spanW / 2, spanW / 2].forEach((px) => {
      const bent = new THREE.Mesh(new THREE.BoxGeometry(0.18, clearanceH, 0.18), steelMat);
      bent.position.set(px, clearanceH / 2, 0);
      bent.castShadow = true;
      gantry.add(bent);
    });

    const crossBeam = new THREE.Mesh(new THREE.BoxGeometry(spanW + 0.4, 0.16, 0.4), steelMat);
    crossBeam.position.set(0, clearanceH, 0);
    gantry.add(crossBeam);

    const supplyPipe = new THREE.Mesh(
      new THREE.CylinderGeometry(0.08, 0.08, spanW + 0.8, 12),
      new THREE.MeshStandardMaterial({ color: pipeCoolant, roughness: 0.25, metalness: 0.6 })
    );
    supplyPipe.rotation.z = Math.PI / 2;
    supplyPipe.position.set(0, clearanceH + 0.16, -0.1);
    gantry.add(supplyPipe);

    const returnPipe = new THREE.Mesh(
      new THREE.CylinderGeometry(0.08, 0.08, spanW + 0.8, 12),
      new THREE.MeshStandardMaterial({ color: pipeReturn, roughness: 0.25, metalness: 0.6 })
    );
    returnPipe.rotation.z = Math.PI / 2;
    returnPipe.position.set(0, clearanceH + 0.16, 0.1);
    gantry.add(returnPipe);

    [-2.2, 2.2].forEach((vx) => {
      const valve = new THREE.Mesh(
        new THREE.TorusGeometry(0.09, 0.02, 6, 12),
        new THREE.MeshStandardMaterial({ color: 0xdc2626, metalness: 0.7 })
      );
      valve.rotation.x = Math.PI / 2;
      valve.position.set(vx, clearanceH + 0.32, -0.1);
      gantry.add(valve);

      const gauge = new THREE.Mesh(
        new THREE.CylinderGeometry(0.06, 0.06, 0.03, 12),
        new THREE.MeshStandardMaterial({ color: 0xded8cc })
      );
      gauge.rotation.x = Math.PI / 2;
      gauge.position.set(vx + 0.3, clearanceH + 0.28, -0.1);
      gantry.add(gauge);
    });

    scene.add(gantry);
  }

  /**
   * Pagar Pengaman Perimeter & Pos Pemeriksaan Gerbang.
   */
  function buildPerimeterFenceAndCheckpoint() {
    if (!scene) return;
    const fenceGroup = new THREE.Group();
    const fenceMat = new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.8 });
    const fencePts: THREE.Vector3[] = [];

    // Pagar Keliling Sisi Selatan (Z = 21.2)
    for (let x = -26.0; x <= 26.0; x += 2.0) {
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.025, 1.4, 6), fenceMat);
      post.position.set(x, 0.7, 21.2);
      fenceGroup.add(post);

      fencePts.push(new THREE.Vector3(x - 1.0, 0.4, 21.2));
      fencePts.push(new THREE.Vector3(x + 1.0, 0.4, 21.2));
      fencePts.push(new THREE.Vector3(x - 1.0, 1.1, 21.2));
      fencePts.push(new THREE.Vector3(x + 1.0, 1.1, 21.2));
    }

    // Pagar Keliling Sisi Utara (Z = -21.2, membuka di pintu gerbang)
    for (let x = -26.0; x <= 26.0; x += 2.0) {
      if (Math.abs(x) < 5.0) continue; // Pintu gerbang utama
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.025, 1.4, 6), fenceMat);
      post.position.set(x, 0.7, -21.2);
      fenceGroup.add(post);

      fencePts.push(new THREE.Vector3(x - 1.0, 0.4, -21.2));
      fencePts.push(new THREE.Vector3(x + 1.0, 0.4, -21.2));
      fencePts.push(new THREE.Vector3(x - 1.0, 1.1, -21.2));
      fencePts.push(new THREE.Vector3(x + 1.0, 1.1, -21.2));
    }

    // Pagar Keliling Sisi Barat (X = -27.0) & Timur (X = 27.0)
    [-27.0, 27.0].forEach((fx) => {
      for (let z = -20.5; z <= 20.5; z += 2.0) {
        const post = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.025, 1.4, 6), fenceMat);
        post.position.set(fx, 0.7, z);
        fenceGroup.add(post);

        fencePts.push(new THREE.Vector3(fx, 0.4, z - 1.0));
        fencePts.push(new THREE.Vector3(fx, 0.4, z + 1.0));
        fencePts.push(new THREE.Vector3(fx, 1.1, z - 1.0));
        fencePts.push(new THREE.Vector3(fx, 1.1, z + 1.0));
      }
    });

    const wireGeo = new THREE.BufferGeometry().setFromPoints(fencePts);
    const wireLines = new THREE.LineSegments(
      wireGeo,
      new THREE.LineBasicMaterial({ color: 0x555045, opacity: 0.65, transparent: true })
    );
    fenceGroup.add(wireLines);

    scene.add(fenceGroup);
  }

  /**
   * Forklift AGV Hidrolik Industri (Articulated Hydraulic Forklift).
   */
  function buildHydraulicForkliftAGV() {
    if (!scene) return;
    forkliftGroup = new THREE.Group();
    forkliftGroup.position.set(4.5, 0, 4.2);

    forkliftGroup.add(makeContactShadow(1.2, 1.6, 0.4));

    const orangeBodyMat = new THREE.MeshStandardMaterial({
      color: 0xea580c,
      metalness: 0.4,
      roughness: 0.3
    });
    const darkChassisMat = new THREE.MeshStandardMaterial({
      color: 0x181614,
      metalness: 0.8,
      roughness: 0.2
    });

    // Bodi sasis counterweight belakang
    const body = new THREE.Mesh(new THREE.BoxGeometry(0.7, 0.35, 0.9), orangeBodyMat);
    body.position.set(0, 0.25, -0.1);
    body.castShadow = true;
    forkliftGroup.add(body);

    // Roll cage pelindung kabin operator (ROPS)
    const cage = new THREE.Mesh(
      new THREE.BoxGeometry(0.6, 0.65, 0.55),
      new THREE.MeshStandardMaterial({
        color: 0x221f1b,
        wireframe: true
      })
    );
    cage.position.set(0, 0.72, -0.05);
    forkliftGroup.add(cage);

    // Tiang Hidrolik Ganda (Twin Vertical Mast)
    [-0.24, 0.24].forEach((mx) => {
      const mast = new THREE.Mesh(new THREE.BoxGeometry(0.06, 1.3, 0.06), darkChassisMat);
      mast.position.set(mx, 0.72, 0.42);
      mast.castShadow = true;
      forkliftGroup?.add(mast);
    });

    // Kereta Pengangkat Garpu (Hydraulic Fork Carriage)
    forkliftMastCarriage = new THREE.Group();
    forkliftMastCarriage.position.set(0, 0.15, 0.44);

    const carriagePlate = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.18, 0.04), darkChassisMat);
    forkliftMastCarriage.add(carriagePlate);

    // Dua bilah garpu baja L (Steel Lifting Forks)
    [-0.18, 0.18].forEach((fx) => {
      const fork = new THREE.Mesh(
        new THREE.BoxGeometry(0.06, 0.02, 0.55),
        new THREE.MeshStandardMaterial({ color: 0x888377, metalness: 0.9, roughness: 0.15 })
      );
      fork.position.set(fx, -0.08, 0.28);
      forkliftMastCarriage?.add(fork);
    });

    // Palet kayu + kontainer muatan drive cadangan yang diangkat
    forkliftPallet = new THREE.Group();
    forkliftPallet.position.set(0, -0.04, 0.3);

    const palletWood = new THREE.Mesh(
      new THREE.BoxGeometry(0.5, 0.06, 0.5),
      new THREE.MeshStandardMaterial({ color: 0x8a6d3b, roughness: 0.9 })
    );
    forkliftPallet.add(palletWood);

    const palletCargo = new THREE.Mesh(
      new THREE.BoxGeometry(0.42, 0.3, 0.42),
      new THREE.MeshStandardMaterial({
        color: 0x0284c7,
        emissive: 0x0284c7,
        emissiveIntensity: 0.5,
        roughness: 0.3
      })
    );
    palletCargo.position.y = 0.18;
    forkliftPallet.add(palletCargo);

    forkliftMastCarriage.add(forkliftPallet);
    forkliftGroup.add(forkliftMastCarriage);

    scene.add(forkliftGroup);
  }

  /**
   * Partikel Debu Atmosferik Mengambang di Berkas Cahaya (Floating Dust Motes).
   */
  function buildAtmosphericDust() {
    if (!scene) return;
    const pCount = 180;
    const pGeo = new THREE.BufferGeometry();
    const pPos = new Float32Array(pCount * 3);

    for (let i = 0; i < pCount; i++) {
      pPos[i * 3] = (Math.random() - 0.5) * 48;
      pPos[i * 3 + 1] = 0.5 + Math.random() * 8.0;
      pPos[i * 3 + 2] = (Math.random() - 0.5) * 38;
    }

    pGeo.setAttribute('position', new THREE.BufferAttribute(pPos, 3));

    const pMat = new THREE.PointsMaterial({
      color: 0xffffff,
      size: 0.06,
      transparent: true,
      opacity: isNightOps ? 0.4 : 0.2,
      depthWrite: false
    });

    dustParticles = new THREE.Points(pGeo, pMat);
    scene.add(dustParticles);
  }

  /**
   * Lampu Jalan Industri (Streetlights) dengan kerucut cahaya ground.
   */
  function buildIndustrialStreetlights() {
    if (!scene) return;
    streetlights = [];

    const lightPositions = [
      new THREE.Vector3(-3.2, 0, -12.0),
      new THREE.Vector3(3.2, 0, -12.0),
      new THREE.Vector3(-3.2, 0, -4.5),
      new THREE.Vector3(3.2, 0, -4.5),
      new THREE.Vector3(-3.2, 0, 3.5),
      new THREE.Vector3(3.2, 0, 3.5),
      new THREE.Vector3(-3.2, 0, 11.5),
      new THREE.Vector3(3.2, 0, 11.5),
      new THREE.Vector3(-16.0, 0, -12.0),
      new THREE.Vector3(16.0, 0, -12.0),
      new THREE.Vector3(-16.0, 0, 12.0),
      new THREE.Vector3(16.0, 0, 12.0)
    ];

    lightPositions.forEach((pos) => {
      const poleGroup = new THREE.Group();
      poleGroup.position.copy(pos);

      const pole = new THREE.Mesh(
        new THREE.CylinderGeometry(0.05, 0.06, 3.6, 8),
        new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.8 })
      );
      pole.position.y = 1.8;
      poleGroup.add(pole);

      const arm = new THREE.Mesh(
        new THREE.BoxGeometry(0.8, 0.06, 0.06),
        new THREE.MeshStandardMaterial({ color: 0x3d3831 })
      );
      arm.position.set(pos.x < 0 ? 0.35 : pos.x > 0 ? -0.35 : 0, 3.55, 0);
      poleGroup.add(arm);

      const lampHead = new THREE.Mesh(
        new THREE.BoxGeometry(0.35, 0.08, 0.2),
        new THREE.MeshStandardMaterial({ color: 0x1a1815 })
      );
      lampHead.position.set(pos.x < 0 ? 0.7 : pos.x > 0 ? -0.7 : 0, 3.5, 0);
      poleGroup.add(lampHead);

      const light = new THREE.PointLight(0xffecd1, isNightOps ? 2.6 : 0.6, 8.0, 1.4);
      light.position.set(pos.x < 0 ? 0.7 : pos.x > 0 ? -0.7 : 0, 3.3, 0);
      poleGroup.add(light);
      streetlights.push(light);

      const pool = new THREE.Mesh(
        new THREE.CircleGeometry(1.8, 16),
        new THREE.MeshBasicMaterial({
          color: 0xffecd1,
          transparent: true,
          opacity: isNightOps ? 0.22 : 0.06,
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
    subGroup.position.set(16.5, 0, 7.5);

    subGroup.add(makeContactShadow(2.4, 2.0, 0.45));

    const metalMat = new THREE.MeshStandardMaterial({
      color: 0x2e2b26,
      metalness: 0.8,
      roughness: 0.3
    });

    const mainBody = new THREE.Mesh(new THREE.BoxGeometry(1.6, 1.4, 1.2), metalMat);
    mainBody.position.y = 0.7;
    mainBody.castShadow = true;
    subGroup.add(mainBody);

    for (let f = 0; f < 6; f++) {
      const fin = new THREE.Mesh(
        new THREE.BoxGeometry(0.04, 1.1, 1.4),
        new THREE.MeshStandardMaterial({ color: 0x1f1d19 })
      );
      fin.position.set(-0.85 - f * 0.12, 0.65, 0);
      subGroup.add(fin);
    }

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
   * Gedung Pusat Komando Operasi dengan Panel Surya Silikon di Atap.
   */
  function buildCentralCommandHQ() {
    if (!scene) return;
    const { podWall, podRoof } = themeInfo();

    hubGroup = new THREE.Group();
    hubGroup.position.set(0, 0, -8.5);

    hubGroup.add(makeContactShadow(7.4, 4.2, 0.5));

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

    const roof = new THREE.Mesh(
      new THREE.BoxGeometry(6.8, 0.16, 3.6),
      new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.6 })
    );
    roof.position.y = 1.98;
    hubGroup.add(roof);

    const solarMat = new THREE.MeshStandardMaterial({
      color: 0x0a2540,
      metalness: 0.95,
      roughness: 0.1
    });
    for (let r = 0; r < 2; r++) {
      for (let c = 0; c < 3; c++) {
        const panel = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.04, 0.8), solarMat);
        panel.rotation.x = -Math.PI / 10;
        panel.position.set(-2.0 + c * 1.5, 2.15, -0.6 + r * 1.0);
        panel.castShadow = true;
        hubGroup.add(panel);
      }
    }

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

    const gate = new THREE.Mesh(
      new THREE.BoxGeometry(1.8, 0.9, 0.08),
      new THREE.MeshBasicMaterial({ color: 0x070605 })
    );
    gate.position.set(0, 0.45, 1.72);
    hubGroup.add(gate);

    const hazardBar = new THREE.Mesh(
      new THREE.BoxGeometry(1.9, 0.1, 0.04),
      new THREE.MeshBasicMaterial({ color: 0xeab308 })
    );
    hazardBar.position.set(0, 0.95, 1.74);
    hubGroup.add(hazardBar);

    radarAntenna = new THREE.Group();
    radarAntenna.position.set(2.4, 2.06, -0.6);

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
    generatedTextures.push(tex);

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

  function buildFacilityUnits(list: ServiceHealth[]) {
    if (!scene) return;
    clearFacility();

    const apiList = list.filter((s) => categorize(s.name) === 'api');
    const webList = list.filter((s) => categorize(s.name) === 'web');
    const infraList = list.filter((s) => categorize(s.name) === 'infra');

    apiList.forEach((s, idx) => {
      const bayCode = `API-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.6 + idx * 1.55;
      const xPos = -6.2;
      createFreightLoadingBay(s, 'api', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI / 2);
    });

    webList.forEach((s, idx) => {
      const bayCode = `WEB-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.6 + idx * 1.55;
      const xPos = 6.2;
      createFreightLoadingBay(s, 'web', bayCode, new THREE.Vector3(xPos, 0, zPos), -Math.PI / 2);
    });

    infraList.forEach((s, idx) => {
      const bayCode = `INF-${String(idx + 1).padStart(2, '0')}`;
      if (s.name.toLowerCase().includes('database') || s.name.toLowerCase().includes('postgres')) {
        const xPos = -8.0 + idx * 3.2;
        const zPos = 8.8;
        createCryogenicDbSilo(s, bayCode, new THREE.Vector3(xPos, 0.75, zPos));
      } else {
        const xPos = 4.2 + idx * 2.4;
        const zPos = 8.5;
        createFreightLoadingBay(s, 'infra', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI);
      }
    });

    podBays.forEach((pod, bIdx) => {
      createRealisticSemiRig(pod, bIdx);
    });
  }

  function createFreightLoadingBay(
    s: ServiceHealth,
    cat: 'api' | 'web' | 'infra',
    bayCode: string,
    pos: THREE.Vector3,
    rotY: number
  ) {
    const { podWall, podRoof, safetyYellow } = themeInfo();
    const color = s.up ? COLOR_OK : COLOR_DANGER;

    const group = new THREE.Group();
    group.position.copy(pos);
    group.rotation.y = rotY;

    group.add(makeContactShadow(2.4, 1.8, 0.5));

    const bW = 2.0;
    const bH = 2.4;
    const bD = 1.0;

    // Fasad Gudang Distribusi Logistik
    const wallGeo = new THREE.BoxGeometry(bW, bH, bD);
    const wallMat = new THREE.MeshStandardMaterial({
      color: podWall,
      metalness: 0.65,
      roughness: 0.35
    });
    const bayWall = new THREE.Mesh(wallGeo, wallMat);
    bayWall.position.y = bH / 2;
    bayWall.castShadow = true;
    bayWall.receiveShadow = true;
    bayWall.userData = { isPod: true, name: s.name, bayCode };
    group.add(bayWall);
    interactiveObjects.push(bayWall);

    // Ceruk Bukaan Pintu Dermaga
    const recess = new THREE.Mesh(
      new THREE.BoxGeometry(bW * 0.75, bH * 0.78, 0.25),
      new THREE.MeshBasicMaterial({ color: 0x0c0b09 })
    );
    recess.position.set(0, bH * 0.44, bD / 2 - 0.08);
    group.add(recess);

    // Pintu Gulung Industri (Sectional Overhead Roll-Up Door)
    const doorSlatCount = 8;
    const rollupDoor = new THREE.Group();
    rollupDoor.position.set(0, s.up ? 0.65 : 0, 0);
    group.add(rollupDoor);

    const slatH = (bH * 0.74) / doorSlatCount;
    for (let d = 0; d < doorSlatCount; d++) {
      const slatMat = new THREE.MeshStandardMaterial({
        color: d === 0 ? safetyYellow : 0x22201d,
        metalness: 0.8,
        roughness: 0.25
      });
      const slat = new THREE.Mesh(new THREE.BoxGeometry(bW * 0.72, slatH * 0.92, 0.04), slatMat);
      slat.position.set(0, 0.2 + d * slatH, bD / 2 - 0.02);
      rollupDoor.add(slat);

      if (d === 4) {
        for (let w = -1; w <= 1; w++) {
          const win = new THREE.Mesh(
            new THREE.BoxGeometry(0.18, slatH * 0.45, 0.05),
            new THREE.MeshStandardMaterial({
              color: 0x0a1418,
              roughness: 0.1,
              metalness: 0.9,
              transparent: true,
              opacity: 0.8
            })
          );
          win.position.set(w * 0.38, 0.2 + d * slatH, bD / 2 - 0.015);
          rollupDoor.add(win);
        }
      }
    }

    // Heavy-Duty Black Rubber Dock Bumpers (Kiri & Kanan Penahan Bokong Trailer)
    const bumperMat = new THREE.MeshStandardMaterial({
      color: 0x0f0e0c,
      roughness: 0.95,
      metalness: 0.1
    });
    [-bW * 0.42, bW * 0.42].forEach((bx) => {
      const db = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.52, 0.18), bumperMat);
      db.position.set(bx, 0.32, bD / 2 + 0.09);
      group.add(db);
    });

    // Hydraulic Diamond-Plate Dock Leveler Lip (Jembatan Hidrolik Bordes Baja)
    const levelerMat = new THREE.MeshStandardMaterial({
      color: 0x3d3830,
      metalness: 0.85,
      roughness: 0.25
    });
    const leveler = new THREE.Mesh(new THREE.BoxGeometry(bW * 0.65, 0.05, 0.35), levelerMat);
    leveler.position.set(0, 0.08, bD / 2 + 0.14);
    group.add(leveler);

    // Kanopi Baja Kantilever Terusan
    const canopyMat = new THREE.MeshStandardMaterial({
      color: podRoof,
      roughness: 0.5,
      metalness: 0.6
    });
    const canopy = new THREE.Mesh(new THREE.BoxGeometry(bW + 0.2, 0.1, bD + 0.6), canopyMat);
    canopy.position.set(0, bH + 0.05, 0.3);
    canopy.castShadow = true;
    group.add(canopy);

    const chassisSteelMat = new THREE.MeshStandardMaterial({
      color: 0x161514,
      metalness: 0.85,
      roughness: 0.3
    });
    [-bW * 0.46, bW * 0.46].forEach((cx) => {
      const gusset = new THREE.Mesh(
        new THREE.CylinderGeometry(0.02, 0.02, 0.75, 6),
        chassisSteelMat
      );
      gusset.rotation.x = -Math.PI / 4;
      gusset.position.set(cx, bH - 0.22, 0.32);
      group.add(gusset);
    });

    // Lampu Sorot Downlight di Bawah Kanopi
    const downlight = new THREE.PointLight(0xfff1d6, s.up ? (isNightOps ? 2.5 : 1.0) : 0.2, 4.0);
    downlight.position.set(0, bH - 0.05, 0.45);
    group.add(downlight);

    // Dock Traffic Light Signal (Lampu Sinyal Dermaga: Merah / Hijau)
    const tlHousing = new THREE.Mesh(
      new THREE.BoxGeometry(0.12, 0.32, 0.08),
      new THREE.MeshStandardMaterial({ color: 0x11100e, roughness: 0.5 })
    );
    tlHousing.position.set(bW * 0.45, 1.25, bD / 2 + 0.06);
    group.add(tlHousing);

    const redLens = new THREE.Mesh(
      new THREE.CylinderGeometry(0.038, 0.038, 0.02, 12),
      new THREE.MeshStandardMaterial({
        color: 0xef4444,
        emissive: 0xef4444,
        emissiveIntensity: s.up ? 0.15 : 1.2
      })
    );
    redLens.rotation.x = Math.PI / 2;
    redLens.position.set(bW * 0.45, 1.32, bD / 2 + 0.11);
    group.add(redLens);

    const greenLens = new THREE.Mesh(
      new THREE.CylinderGeometry(0.038, 0.038, 0.02, 12),
      new THREE.MeshStandardMaterial({
        color: 0x22c55e,
        emissive: 0x22c55e,
        emissiveIntensity: s.up ? 1.2 : 0.15
      })
    );
    greenLens.rotation.x = Math.PI / 2;
    greenLens.position.set(bW * 0.45, 1.18, bD / 2 + 0.11);
    group.add(greenLens);

    // Wheel Guide Bollards / Pipa Pemandu Roda Baja Kuning
    [-bW * 0.48, bW * 0.48].forEach((wx) => {
      const curb = new THREE.Mesh(
        new THREE.CylinderGeometry(0.045, 0.045, 1.4, 8),
        new THREE.MeshStandardMaterial({ color: safetyYellow, roughness: 0.35 })
      );
      curb.rotation.x = Math.PI / 2;
      curb.position.set(wx, 0.045, bD / 2 + 0.85);
      group.add(curb);
    });

    // Optical Beacon & Halo Luminous Disk
    const beaconGeo = new THREE.CylinderGeometry(0.08, 0.08, 0.2, 12);
    const beaconMat = new THREE.MeshStandardMaterial({
      color,
      emissive: color,
      emissiveIntensity: s.up ? 1.2 : 0.4,
      roughness: 0.1
    });
    const beacon = new THREE.Mesh(beaconGeo, beaconMat);
    beacon.position.set(0.4, bH + 0.18, -0.2);
    group.add(beacon);

    let beaconLight: THREE.PointLight | null = null;
    let beaconHalo: THREE.Sprite | null = null;
    if (s.up) {
      beaconLight = new THREE.PointLight(color.getHex(), isNightOps ? 2.8 : 1.2, 4.5);
      beaconLight.position.set(0.4, bH + 0.32, -0.2);
      group.add(beaconLight);

      beaconHalo = makeHaloSprite(
        s.up ? 'rgb(34, 197, 94)' : 'rgb(239, 68, 68)',
        isNightOps ? 1.4 : 0.8
      );
      beaconHalo.position.set(0.4, bH + 0.28, -0.2);
      group.add(beaconHalo);
    }

    let hazardMesh: THREE.Mesh | null = null;
    if (!s.up) {
      hazardMesh = new THREE.Mesh(
        new THREE.BoxGeometry(1.6, 0.4, 0.06),
        new THREE.MeshBasicMaterial({ color: 0xef4444 })
      );
      hazardMesh.position.set(0, 0.3, bD / 2 + 0.3);
      group.add(hazardMesh);
    }

    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, bH + 0.65, 0.3);
    group.add(sign);

    const chevronTex = createHazardChevronTexture();
    const pad = new THREE.Mesh(
      new THREE.PlaneGeometry(1.8, 1.4),
      new THREE.MeshStandardMaterial({ map: chevronTex, roughness: 0.6 })
    );
    pad.rotation.x = -Math.PI / 2;
    pad.position.set(0, 0.005, bD / 2 + 0.8);
    group.add(pad);

    let dockPos: THREE.Vector3;
    let stagingPos: THREE.Vector3;
    let dockHeading: number;
    let inboundP0: THREE.Vector3;
    let inboundP1: THREE.Vector3;
    let inboundP2: THREE.Vector3;
    let outboundP0: THREE.Vector3;
    let outboundP1: THREE.Vector3;
    let outboundP2: THREE.Vector3;

    if (cat === 'api') {
      dockPos = new THREE.Vector3(-4.8, 0, pos.z);
      stagingPos = new THREE.Vector3(0, 0, pos.z);
      dockHeading = -Math.PI / 2;
      inboundP0 = new THREE.Vector3(0, 0, Math.min(-4.0, pos.z - 3.2));
      inboundP1 = new THREE.Vector3(0, 0, pos.z);
      inboundP2 = new THREE.Vector3(-4.8, 0, pos.z);
      outboundP0 = new THREE.Vector3(-4.8, 0, pos.z);
      outboundP1 = new THREE.Vector3(-0.8, 0, pos.z);
      outboundP2 = new THREE.Vector3(0, 0, Math.max(4.0, pos.z + 3.2));
    } else if (cat === 'web') {
      dockPos = new THREE.Vector3(4.8, 0, pos.z);
      stagingPos = new THREE.Vector3(0, 0, pos.z);
      dockHeading = Math.PI / 2;
      inboundP0 = new THREE.Vector3(0, 0, Math.min(-4.0, pos.z - 3.2));
      inboundP1 = new THREE.Vector3(0, 0, pos.z);
      inboundP2 = new THREE.Vector3(4.8, 0, pos.z);
      outboundP0 = new THREE.Vector3(4.8, 0, pos.z);
      outboundP1 = new THREE.Vector3(0.8, 0, pos.z);
      outboundP2 = new THREE.Vector3(0, 0, Math.max(4.0, pos.z + 3.2));
    } else {
      dockPos = new THREE.Vector3(pos.x, 0, 7.2);
      stagingPos = new THREE.Vector3(pos.x, 0, 2.0);
      dockHeading = 0;
      inboundP0 = new THREE.Vector3(0, 0, 2.0);
      inboundP1 = new THREE.Vector3(pos.x * 0.8, 0, 3.5);
      inboundP2 = new THREE.Vector3(pos.x, 0, 7.2);
      outboundP0 = new THREE.Vector3(pos.x, 0, 7.2);
      outboundP1 = new THREE.Vector3(pos.x * 0.8, 0, 3.5);
      outboundP2 = new THREE.Vector3(0, 0, 1.0);
    }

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
      stagingPosition: stagingPos,
      dockHeading,
      inboundP0,
      inboundP1,
      inboundP2,
      outboundP0,
      outboundP1,
      outboundP2,
      beaconMesh: beacon,
      beaconLight,
      beaconHalo,
      hazardMesh,
      dockLightRed: redLens,
      dockLightGreen: greenLens,
      rollupDoor
    });
  }

  function createCryogenicDbSilo(s: ServiceHealth, bayCode: string, pos: THREE.Vector3) {
    const { podWall, safetyYellow } = themeInfo();
    const color = s.up ? COLOR_OK : COLOR_DANGER;

    const group = new THREE.Group();
    group.position.copy(pos);

    group.add(makeContactShadow(2.2, 2.2, 0.45));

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

    const domeCap = new THREE.Mesh(
      new THREE.SphereGeometry(0.85, 20, 10, 0, Math.PI * 2, 0, Math.PI / 2),
      new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.9 })
    );
    domeCap.position.y = 1.7;
    group.add(domeCap);

    for (let r = 0; r < 3; r++) {
      const ring = new THREE.Mesh(
        new THREE.TorusGeometry(0.87, 0.035, 8, 28),
        new THREE.MeshBasicMaterial({ color })
      );
      ring.rotation.x = Math.PI / 2;
      ring.position.y = 0.45 + r * 0.42;
      group.add(ring);
    }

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

    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, 2.5, 0);
    group.add(sign);

    const dockPos = new THREE.Vector3(pos.x, 0, 7.2);
    const stagingPos = new THREE.Vector3(pos.x, 0, 2.0);
    const dockHeading = 0;
    const inboundP0 = new THREE.Vector3(0, 0, 2.0);
    const inboundP1 = new THREE.Vector3(pos.x * 0.8, 0, 3.5);
    const inboundP2 = new THREE.Vector3(pos.x, 0, 7.2);
    const outboundP0 = new THREE.Vector3(pos.x, 0, 7.2);
    const outboundP1 = new THREE.Vector3(pos.x * 0.8, 0, 3.5);
    const outboundP2 = new THREE.Vector3(0, 0, 1.0);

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
      stagingPosition: stagingPos,
      dockHeading,
      inboundP0,
      inboundP1,
      inboundP2,
      outboundP0,
      outboundP1,
      outboundP2,
      beaconMesh: mainSilo,
      beaconLight: null,
      beaconHalo: null,
      hazardMesh: null
    });
  }

  /**
   * Pemodelan Rig Truk Semi-Trailer Artikulasi Berbobot Nyata (18-Wheeler Heavy Freight).
   */
  function createRealisticSemiRig(pod: PodBay, idx: number) {
    const group = new THREE.Group();
    const serviceColor = pod.up ? 0xb23a1a : 0x777166;
    const { safetyYellow } = themeInfo();

    group.add(makeContactShadow(1.2, 3.2, 0.45));

    // 1. Tractor Unit Group (Prime Mover Cab)
    const tractorGroup = new THREE.Group();
    group.add(tractorGroup);

    // Chassis frame (twin steel I-beams)
    const chassisMat = new THREE.MeshStandardMaterial({
      color: 0x161514,
      metalness: 0.88,
      roughness: 0.3
    });
    const frameBeamL = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.12, 1.6), chassisMat);
    frameBeamL.position.set(-0.22, 0.2, 0.1);
    tractorGroup.add(frameBeamL);
    const frameBeamR = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.12, 1.6), chassisMat);
    frameBeamR.position.set(0.22, 0.2, 0.1);
    tractorGroup.add(frameBeamR);

    // Cross members
    for (let c = 0; c < 3; c++) {
      const cross = new THREE.Mesh(new THREE.BoxGeometry(0.38, 0.08, 0.06), chassisMat);
      cross.position.set(0, 0.2, -0.4 + c * 0.5);
      tractorGroup.add(cross);
    }

    // Heavy front steel bumper
    const bumperMat = new THREE.MeshStandardMaterial({
      color: 0x22201d,
      metalness: 0.8,
      roughness: 0.3
    });
    const bumper = new THREE.Mesh(new THREE.BoxGeometry(0.68, 0.14, 0.12), bumperMat);
    bumper.position.set(0, 0.18, 0.88);
    bumper.castShadow = true;
    tractorGroup.add(bumper);

    const bumperPlate = new THREE.Mesh(
      new THREE.BoxGeometry(0.4, 0.06, 0.02),
      new THREE.MeshStandardMaterial({ color: safetyYellow, roughness: 0.4 })
    );
    bumperPlate.position.set(0, 0.18, 0.95);
    tractorGroup.add(bumperPlate);

    // Front headlights recessed in bumper
    const hlMat = new THREE.MeshStandardMaterial({
      color: 0xfff6dd,
      emissive: 0xfff6dd,
      emissiveIntensity: 1.0,
      roughness: 0.1
    });
    const hlL = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.06, 0.02), hlMat);
    hlL.position.set(-0.25, 0.18, 0.95);
    tractorGroup.add(hlL);
    const hlR = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.06, 0.02), hlMat);
    hlR.position.set(0.25, 0.18, 0.95);
    tractorGroup.add(hlR);

    // Fog lamps / turn signals
    const turnMat = new THREE.MeshBasicMaterial({ color: 0xf59e0b });
    const turnL = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.04, 0.02), turnMat);
    turnL.position.set(-0.31, 0.18, 0.95);
    tractorGroup.add(turnL);
    const turnR = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.04, 0.02), turnMat);
    turnR.position.set(0.31, 0.18, 0.95);
    tractorGroup.add(turnR);

    // Tractor Cab Body
    const cabPaintMat = new THREE.MeshStandardMaterial({
      color: serviceColor,
      metalness: 0.65,
      roughness: 0.32
    });
    const cabLower = new THREE.Mesh(new THREE.BoxGeometry(0.62, 0.46, 0.72), cabPaintMat);
    cabLower.position.set(0, 0.48, 0.48);
    cabLower.castShadow = true;
    cabLower.userData = { isBot: true, botId: `TRUCK-${pod.bayCode}` };
    tractorGroup.add(cabLower);
    interactiveObjects.push(cabLower);

    const hood = new THREE.Mesh(new THREE.BoxGeometry(0.58, 0.22, 0.34), cabPaintMat);
    hood.position.set(0, 0.36, 0.86);
    hood.castShadow = true;
    tractorGroup.add(hood);

    // Front Chrome Radiator Grille
    const grilleMat = new THREE.MeshStandardMaterial({
      color: 0xcccccc,
      metalness: 0.95,
      roughness: 0.15
    });
    const grille = new THREE.Mesh(new THREE.BoxGeometry(0.44, 0.28, 0.03), grilleMat);
    grille.position.set(0, 0.39, 1.035);
    tractorGroup.add(grille);

    for (let g = 0; g < 4; g++) {
      const slat = new THREE.Mesh(
        new THREE.BoxGeometry(0.4, 0.02, 0.02),
        new THREE.MeshStandardMaterial({ color: 0x11100e, metalness: 0.9 })
      );
      slat.position.set(0, 0.28 + g * 0.07, 1.05);
      tractorGroup.add(slat);
    }

    // Windshield (dark tinted curved glass)
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0x0a1014,
      metalness: 0.95,
      roughness: 0.08,
      transparent: true,
      opacity: 0.88
    });
    const windshield = new THREE.Mesh(new THREE.BoxGeometry(0.54, 0.24, 0.03), glassMat);
    windshield.position.set(0, 0.58, 0.84);
    windshield.rotation.x = -0.22;
    tractorGroup.add(windshield);

    // Aerodynamic Sun Visor
    const visor = new THREE.Mesh(
      new THREE.BoxGeometry(0.58, 0.05, 0.12),
      new THREE.MeshStandardMaterial({ color: 0x181614, roughness: 0.4 })
    );
    visor.position.set(0, 0.72, 0.82);
    visor.rotation.x = -0.15;
    tractorGroup.add(visor);

    // Twin Aerodynamic Side Mirrors
    [-0.35, 0.35].forEach((mx) => {
      const mirrorBracket = new THREE.Mesh(
        new THREE.CylinderGeometry(0.012, 0.012, 0.22, 6),
        chassisMat
      );
      mirrorBracket.position.set(mx, 0.58, 0.65);
      tractorGroup.add(mirrorBracket);

      const mirrorHousing = new THREE.Mesh(
        new THREE.BoxGeometry(0.03, 0.16, 0.06),
        new THREE.MeshStandardMaterial({ color: 0x181614, metalness: 0.8 })
      );
      mirrorHousing.position.set(mx, 0.58, 0.65);
      tractorGroup.add(mirrorHousing);

      const mirrorFace = new THREE.Mesh(
        new THREE.PlaneGeometry(0.05, 0.14),
        new THREE.MeshStandardMaterial({ color: 0xeeeeee, metalness: 0.98, roughness: 0.05 })
      );
      mirrorFace.rotation.y = mx > 0 ? -Math.PI / 2 : Math.PI / 2;
      mirrorFace.position.set(mx + (mx > 0 ? -0.018 : 0.018), 0.58, 0.65);
      tractorGroup.add(mirrorFace);
    });

    // 5 Amber Cab-Roof Teardrop Clearance Lights
    const roofClearanceLights: THREE.Mesh[] = [];
    const amberClearanceMat = new THREE.MeshStandardMaterial({
      color: 0xf59e0b,
      emissive: 0xf59e0b,
      emissiveIntensity: 1.0
    });
    for (let c = -2; c <= 2; c++) {
      const cl = new THREE.Mesh(new THREE.BoxGeometry(0.03, 0.025, 0.05), amberClearanceMat);
      cl.position.set(c * 0.1, 0.73, 0.68);
      tractorGroup.add(cl);
      roofClearanceLights.push(cl);
    }

    // Sleeper Roof Aerodynamic Fairing
    const fairing = new THREE.Mesh(new THREE.BoxGeometry(0.58, 0.18, 0.42), cabPaintMat);
    fairing.position.set(0, 0.8, 0.35);
    tractorGroup.add(fairing);

    // Twin Cylindrical Chrome Diesel Tanks under Chassis
    const tankMat = new THREE.MeshStandardMaterial({
      color: 0xcccccc,
      metalness: 0.92,
      roughness: 0.18
    });
    const strapMat = new THREE.MeshStandardMaterial({ color: 0x161514, roughness: 0.5 });

    [-0.34, 0.34].forEach((tx) => {
      const tank = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.12, 0.58, 16), tankMat);
      tank.rotation.x = Math.PI / 2;
      tank.position.set(tx, 0.2, 0.35);
      tractorGroup.add(tank);

      [-0.18, 0.18].forEach((so) => {
        const strap = new THREE.Mesh(new THREE.CylinderGeometry(0.125, 0.125, 0.03, 16), strapMat);
        strap.rotation.x = Math.PI / 2;
        strap.position.set(tx, 0.2, 0.35 + so);
        tractorGroup.add(strap);
      });
    });

    // Vertical Chrome Exhaust Stack Pipe
    const exhaustMat = new THREE.MeshStandardMaterial({
      color: 0xd4d4d4,
      metalness: 0.95,
      roughness: 0.15
    });
    const exhaustPipe = new THREE.Mesh(
      new THREE.CylinderGeometry(0.03, 0.03, 0.88, 12),
      exhaustMat
    );
    exhaustPipe.position.set(0.28, 0.75, 0.08);
    tractorGroup.add(exhaustPipe);

    const exhaustTip = new THREE.Mesh(
      new THREE.CylinderGeometry(0.03, 0.028, 0.08, 12),
      exhaustMat
    );
    exhaustTip.rotation.x = 0.4;
    exhaustTip.position.set(0.28, 1.2, 0.06);
    tractorGroup.add(exhaustTip);

    // Fifth-Wheel Coupling Plate
    const fifthWheelMat = new THREE.MeshStandardMaterial({
      color: 0x2b2824,
      metalness: 0.9,
      roughness: 0.2
    });
    const fifthWheel = new THREE.Mesh(
      new THREE.CylinderGeometry(0.16, 0.16, 0.04, 16),
      fifthWheelMat
    );
    fifthWheel.position.set(0, 0.28, -0.35);
    tractorGroup.add(fifthWheel);

    // Wheel Assembly Builder (Tires + Rims + Hubs)
    const wheelMat = new THREE.MeshStandardMaterial({
      color: 0x11100e,
      roughness: 0.92,
      metalness: 0.08
    });
    const rimMat = new THREE.MeshStandardMaterial({
      color: 0x999488,
      metalness: 0.92,
      roughness: 0.18
    });
    const hubMat = new THREE.MeshStandardMaterial({
      color: 0x22201d,
      metalness: 0.85,
      roughness: 0.3
    });

    function makeSingleTire(): THREE.Group {
      const tg = new THREE.Group();
      const tire = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.12, 0.07, 16), wheelMat);
      tire.rotation.z = Math.PI / 2;
      tg.add(tire);
      const rim = new THREE.Mesh(new THREE.CylinderGeometry(0.075, 0.075, 0.072, 12), rimMat);
      rim.rotation.z = Math.PI / 2;
      tg.add(rim);
      const hub = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.076, 8), hubMat);
      hub.rotation.z = Math.PI / 2;
      tg.add(hub);
      return tg;
    }

    function makeDualTires(): THREE.Group {
      const dg = new THREE.Group();
      const t1 = makeSingleTire();
      t1.position.x = -0.045;
      dg.add(t1);
      const t2 = makeSingleTire();
      t2.position.x = 0.045;
      dg.add(t2);
      return dg;
    }

    // Front Steer Axle (2 steerable wheels with individual kingpin steering pivots)
    const frontSteerGroup = new THREE.Group();
    frontSteerGroup.position.set(0, 0.12, 0.72);
    tractorGroup.add(frontSteerGroup);

    const flPivot = new THREE.Group();
    flPivot.position.set(-0.32, 0, 0);
    frontSteerGroup.add(flPivot);
    const flTire = makeSingleTire();
    flPivot.add(flTire);

    const frPivot = new THREE.Group();
    frPivot.position.set(0.32, 0, 0);
    frontSteerGroup.add(frPivot);
    const frTire = makeSingleTire();
    frPivot.add(frTire);

    // Tractor Rear Tandem Dual Wheels (8 dual wheels)
    const tractorDuals: THREE.Mesh[] = [];
    [-0.2, -0.52].forEach((az) => {
      const dl = makeDualTires();
      dl.position.set(-0.3, 0.12, az);
      tractorGroup.add(dl);
      dl.traverse((c) => {
        if ((c as THREE.Mesh).isMesh) tractorDuals.push(c as THREE.Mesh);
      });

      const dr = makeDualTires();
      dr.position.set(0.3, 0.12, az);
      tractorGroup.add(dr);
      dr.traverse((c) => {
        if ((c as THREE.Mesh).isMesh) tractorDuals.push(c as THREE.Mesh);
      });
    });

    // 2. Articulated Trailer & 40ft Intermodal Container
    const trailerGroup = new THREE.Group();
    trailerGroup.position.set(0, 0.28, -0.35); // Pivots at the fifth wheel
    group.add(trailerGroup);

    const trailerChassis = new THREE.Mesh(new THREE.BoxGeometry(0.56, 0.1, 2.3), chassisMat);
    trailerChassis.position.set(0, 0.05, -1.05);
    trailerChassis.castShadow = true;
    trailerGroup.add(trailerChassis);

    // Intermodal Shipping Container Body
    const containerNorm = createCorrugatedContainerNormalMap();
    const containerColor = pod.up ? 0x244252 : 0x4a443b;
    const containerMat = new THREE.MeshStandardMaterial({
      color: containerColor,
      normalMap: containerNorm,
      normalScale: new THREE.Vector2(1.2, 1.2),
      roughness: 0.45,
      metalness: 0.55
    });

    const containerMesh = new THREE.Mesh(new THREE.BoxGeometry(0.66, 0.76, 2.2), containerMat);
    containerMesh.position.set(0, 0.48, -1.05);
    containerMesh.castShadow = true;
    containerMesh.receiveShadow = true;
    trailerGroup.add(containerMesh);

    // 8 ISO Corner Castings
    const cornerMat = new THREE.MeshStandardMaterial({
      color: 0x181614,
      metalness: 0.9,
      roughness: 0.2
    });
    [-0.32, 0.32].forEach((cx) => {
      [0.12, 0.84].forEach((cy) => {
        [0.03, -2.13].forEach((cz) => {
          const corner = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.06, 0.06), cornerMat);
          corner.position.set(cx, cy, cz);
          trailerGroup.add(corner);
        });
      });
    });

    // Container Double Rear Doors with 4 Locking Cam Rods
    const doorFace = new THREE.Mesh(
      new THREE.PlaneGeometry(0.64, 0.74),
      new THREE.MeshStandardMaterial({ color: 0x1f3440, roughness: 0.5, metalness: 0.4 })
    );
    doorFace.position.set(0, 0.48, -2.155);
    doorFace.rotation.y = Math.PI;
    trailerGroup.add(doorFace);

    const camRodMat = new THREE.MeshStandardMaterial({
      color: 0xd8d8d8,
      metalness: 0.95,
      roughness: 0.15
    });
    [-0.22, -0.07, 0.07, 0.22].forEach((rx) => {
      const rod = new THREE.Mesh(new THREE.CylinderGeometry(0.014, 0.014, 0.72, 8), camRodMat);
      rod.position.set(rx, 0.48, -2.165);
      trailerGroup.add(rod);

      const handle = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.02, 0.02), camRodMat);
      handle.position.set(rx + (rx < 0 ? -0.02 : 0.02), 0.42, -2.175);
      trailerGroup.add(handle);
    });

    // Rear ICC Underride Guard (Bumper) & Tail Lights
    const iccBumper = new THREE.Mesh(new THREE.BoxGeometry(0.68, 0.08, 0.06), chassisMat);
    iccBumper.position.set(0, 0.12, -2.18);
    trailerGroup.add(iccBumper);

    const flapMat = new THREE.MeshStandardMaterial({
      color: 0x0c0b0a,
      roughness: 0.95,
      metalness: 0.05
    });
    [-0.26, 0.26].forEach((fx) => {
      const flap = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.18, 0.015), flapMat);
      flap.position.set(fx, 0.12, -2.06);
      trailerGroup.add(flap);
    });

    // Rear Light Clusters (Red Brake + White Reverse + Amber Hazard)
    const brakeMat = new THREE.MeshStandardMaterial({
      color: 0xff0000,
      emissive: 0xbb0000,
      emissiveIntensity: 0.8
    });
    const revMat = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      emissive: 0xffffff,
      emissiveIntensity: 0.1
    });
    const hazMat = new THREE.MeshStandardMaterial({
      color: 0xf59e0b,
      emissive: 0xf59e0b,
      emissiveIntensity: 0.1
    });

    const reverseLenses: THREE.Mesh[] = [];
    const hazardLenses: THREE.Mesh[] = [];

    [-0.28, 0.28].forEach((lx) => {
      const brake = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.04, 0.015), brakeMat);
      brake.position.set(lx, 0.12, -2.215);
      trailerGroup.add(brake);

      const rev = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.015), revMat);
      rev.position.set(lx + (lx < 0 ? 0.05 : -0.05), 0.12, -2.215);
      trailerGroup.add(rev);
      reverseLenses.push(rev);

      const haz = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.04, 0.015), hazMat);
      haz.position.set(lx + (lx < 0 ? -0.05 : 0.05), 0.12, -2.215);
      trailerGroup.add(haz);
      hazardLenses.push(haz);
    });

    // Trailer Rear Tandem Dual Wheels (8 dual wheels)
    const trailerDuals: THREE.Mesh[] = [];
    [-1.55, -1.88].forEach((taz) => {
      const tdl = makeDualTires();
      tdl.position.set(-0.3, -0.16, taz);
      trailerGroup.add(tdl);
      tdl.traverse((c) => {
        if ((c as THREE.Mesh).isMesh) trailerDuals.push(c as THREE.Mesh);
      });

      const tdr = makeDualTires();
      tdr.position.set(0.3, -0.16, taz);
      trailerGroup.add(tdr);
      tdr.traverse((c) => {
        if ((c as THREE.Mesh).isMesh) trailerDuals.push(c as THREE.Mesh);
      });
    });

    // Headlight Spotlight
    const headlight = new THREE.SpotLight(0xfff6dd, isNightOps ? 3.8 : 1.4, 7.0, Math.PI / 4, 0.45);
    headlight.position.set(0, 0.25, 0.95);
    headlight.target.position.set(0, 0, 3.8);
    tractorGroup.add(headlight);
    tractorGroup.add(headlight.target);

    const headlightHalo = makeHaloSprite('rgb(255, 240, 180)', 0.85);
    headlightHalo.position.set(0, 0.25, 1.05);
    tractorGroup.add(headlightHalo);

    // Reverse Spotlight (for night reverse docking)
    const reverseLight = new THREE.SpotLight(0xffffff, 0, 4.5, Math.PI / 3, 0.6);
    reverseLight.position.set(0, 0.2, -2.2);
    reverseLight.target.position.set(0, 0, -4.5);
    trailerGroup.add(reverseLight);
    trailerGroup.add(reverseLight.target);

    scene!.add(group);

    const initialProgress = (idx * 0.18) % 1.0;
    const initialSpeed = 0.14 / Math.max(0.4, (pod.millis || 150) / 220);

    const startPos = getBezierPoint(pod.inboundP0, pod.inboundP1, pod.inboundP2, initialProgress);
    const startTan = getBezierTangent(pod.inboundP0, pod.inboundP1, pod.inboundP2, initialProgress);
    const startHeading = Math.atan2(startTan.x, startTan.z);
    group.position.copy(startPos);
    group.rotation.y = startHeading;

    carrierBots.push({
      id: `TRUCK-${pod.bayCode}`,
      targetPodName: pod.name,
      group,
      tractorGroup,
      trailerGroup,
      frontSteerGroup,
      steerPivots: { fl: flPivot, fr: frPivot },
      wheels: {
        fl: flTire.children[0] as THREE.Mesh,
        fr: frTire.children[0] as THREE.Mesh,
        tractorDuals,
        trailerDuals
      },
      headlight,
      headlightHalo,
      reverseLight,
      reverseLenses,
      hazardLenses,
      roofClearanceLights,
      exhaustPipe,
      state: 'transit_to_dock',
      progress: initialProgress,
      speed: initialSpeed,
      timer: 0,
      pitchAngle: 0,
      trailerWorldYaw: startHeading,
      dockHeading: pod.dockHeading,
      stagingPos: pod.stagingPosition.clone(),
      dockPos: pod.dockPosition.clone(),
      inboundP0: pod.inboundP0.clone(),
      inboundP1: pod.inboundP1.clone(),
      inboundP2: pod.inboundP2.clone(),
      outboundP0: pod.outboundP0.clone(),
      outboundP1: pod.outboundP1.clone(),
      outboundP2: pod.outboundP2.clone(),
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
        bot.headlight.color.setHex(s.up ? 0xfff6dd : 0xfca5a5);
      }
    });
  }

  function updateHostMetrics(h: HostMetrics | null) {
    if (!h) return;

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

  // =========================================================================
  // Game Animation Loop
  // =========================================================================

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
      fan.rotation.y += 0.09;
    });

    // 3. Denyut Uap Menara Pendingin
    coolingVapors.forEach((v, i) => {
      const scale = 1.0 + Math.sin(now * 2.5 + i) * 0.2;
      v.scale.set(scale, scale, 1);
      (v.material as THREE.MeshBasicMaterial).opacity = 0.14 + Math.sin(now * 2.0 + i) * 0.06;
    });

    // 4. Panning CCTV Kamera
    cctvCameras.forEach((cam, i) => {
      cam.rotation.y = Math.sin(now * 0.8 + i) * 0.6;
    });

    // 7. Micro-LED Telemetry Berkedip
    microLeds.forEach((led) => {
      const pulse = Math.sin(now * led.rate + led.offset);
      const intensity = pulse > 0.25 ? 1.0 : 0.15;
      (led.mesh.material as THREE.MeshStandardMaterial).emissiveIntensity = intensity;
    });

    // 8. Partikel Debu Atmosferik Melayang
    if (dustParticles) {
      const pAttr = dustParticles.geometry.attributes.position;
      for (let i = 0; i < pAttr.count; i++) {
        let py = pAttr.getY(i) - 0.003;
        if (py < 0.2) py = 6.5;
        pAttr.setY(i, py);
        pAttr.setX(i, pAttr.getX(i) + Math.sin(now + i) * 0.002);
      }
      pAttr.needsUpdate = true;
    }

    // 9. Siklus Operasional Hydraulic Forklift AGV
    if (forkliftGroup && forkliftMastCarriage) {
      if (forkliftState === 'moving_to_load') {
        forkliftProgress += dt * 0.18;
        forkliftGroup.position.x = THREE.MathUtils.lerp(4.5, 6.2, forkliftProgress);
        forkliftGroup.rotation.y = 0;
        if (forkliftProgress >= 1.0) {
          forkliftState = 'lifting';
          forkliftTimer = 0;
        }
      } else if (forkliftState === 'lifting') {
        forkliftTimer += dt;
        const liftY = Math.min(0.55, forkliftTimer * 0.5);
        forkliftMastCarriage.position.y = 0.15 + liftY;
        if (forkliftTimer > 1.2) {
          forkliftState = 'moving_to_drop';
          forkliftProgress = 0;
        }
      } else if (forkliftState === 'moving_to_drop') {
        forkliftProgress += dt * 0.18;
        forkliftGroup.position.x = THREE.MathUtils.lerp(6.2, 4.5, forkliftProgress);
        forkliftGroup.rotation.y = Math.PI;
        if (forkliftProgress >= 1.0) {
          forkliftState = 'lowering';
          forkliftTimer = 0;
        }
      } else if (forkliftState === 'lowering') {
        forkliftTimer += dt;
        const liftY = Math.max(0, 0.55 - forkliftTimer * 0.5);
        forkliftMastCarriage.position.y = 0.15 + liftY;
        if (forkliftTimer > 1.2) {
          forkliftState = 'moving_to_load';
          forkliftProgress = 0;
        }
      }
    }

    // 10. Kinematika Armada Semi-Rig Truk Kontainer Artikulasi
    carrierBots.forEach((bot) => {
      const targetPod = podBays.find((p) => p.name === bot.targetPodName);
      const prevPos = bot.group.position.clone();

      if (bot.state === 'transit_to_dock') {
        bot.progress += dt * bot.speed;
        bot.headlight.intensity = isNightOps ? 3.8 : 1.4;
        bot.reverseLight.intensity = 0;
        bot.reverseLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );
        bot.hazardLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );

        if (bot.progress >= 1.0) {
          bot.progress = 1.0;
          bot.state = 'docked_loading';
          bot.timer = 0;
          bot.steerPivots.fl.rotation.y = 0;
          bot.steerPivots.fr.rotation.y = 0;
          bot.trailerGroup.rotation.y = 0;
        }

        const P = getBezierPoint(bot.inboundP0, bot.inboundP1, bot.inboundP2, bot.progress);
        const V = getBezierTangent(bot.inboundP0, bot.inboundP1, bot.inboundP2, bot.progress);
        const targetHeading = Math.atan2(V.x, V.z);

        bot.group.position.copy(P);
        bot.group.rotation.y = targetHeading;
        bot.tractorGroup.rotation.y = 0;

        // Roda depan membelok nyata mengikuti kurvatur jalur di depan (lookahead preview)
        const nextT = Math.min(1.0, bot.progress + 0.12);
        const nextV = getBezierTangent(bot.inboundP0, bot.inboundP1, bot.inboundP2, nextT);
        const nextHeading = Math.atan2(nextV.x, nextV.z);
        const steerDiff = Math.atan2(
          Math.sin(nextHeading - targetHeading),
          Math.cos(nextHeading - targetHeading)
        );
        const steerAngle = THREE.MathUtils.clamp(steerDiff * 2.8, -0.45, 0.45);
        bot.steerPivots.fl.rotation.y = steerAngle;
        bot.steerPivots.fr.rotation.y = steerAngle;

        // Artikulasi gandengan trailer mengikuti jejak traktor secara fisik (trailing lag)
        const trailDiff = Math.atan2(
          Math.sin(targetHeading - bot.trailerWorldYaw),
          Math.cos(targetHeading - bot.trailerWorldYaw)
        );
        bot.trailerWorldYaw += trailDiff * Math.min(1.0, dt * bot.speed * 4.5);
        const articulation = Math.atan2(
          Math.sin(bot.trailerWorldYaw - targetHeading),
          Math.cos(bot.trailerWorldYaw - targetHeading)
        );
        bot.trailerGroup.rotation.y = THREE.MathUtils.clamp(articulation, -0.65, 0.65);
        bot.tractorGroup.rotation.x = THREE.MathUtils.lerp(bot.tractorGroup.rotation.x, 0, 0.1);
      } else if (bot.state === 'docked_loading') {
        bot.timer += dt;
        bot.reverseLight.intensity = 0;
        bot.reverseLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );
        bot.hazardLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );
        bot.tractorGroup.rotation.x = 0;
        bot.trailerGroup.rotation.y = 0;
        bot.steerPivots.fl.rotation.y = 0;
        bot.steerPivots.fr.rotation.y = 0;

        // Lampu dermaga merah menandakan proses bongkar-muat aktif
        if (targetPod?.dockLightRed && targetPod?.dockLightGreen) {
          (targetPod.dockLightRed.material as THREE.MeshStandardMaterial).emissiveIntensity = 1.2;
          (targetPod.dockLightGreen.material as THREE.MeshStandardMaterial).emissiveIntensity =
            0.15;
        }

        const turnaround = Math.max(1.8, (targetPod?.millis || 150) / 90);
        if (bot.timer > turnaround) {
          bot.state = 'dispatch';
          bot.timer = 0;
          bot.progress = 0;
        }
      } else if (bot.state === 'dispatch') {
        bot.progress += dt * bot.speed * 0.85;
        bot.headlight.intensity = isNightOps ? 2.5 : 1.0;

        // Lampu dermaga hijau menandakan bay siap diberangkatkan
        if (targetPod?.dockLightRed && targetPod?.dockLightGreen) {
          (targetPod.dockLightRed.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.15;
          (targetPod.dockLightGreen.material as THREE.MeshStandardMaterial).emissiveIntensity = 1.2;
        }

        // Lampu mundur putih menyala terang & hazard amber berkedip saat mundur keluar dermaga
        bot.reverseLight.intensity = isNightOps ? 3.2 : 1.4;
        bot.reverseLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 1.2)
        );
        const flashHazard = Math.sin(now * 12) > 0 ? 1.4 : 0.1;
        bot.hazardLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = flashHazard)
        );

        if (bot.progress >= 1.0) {
          bot.progress = 1.0;
          bot.state = 'idle';
          bot.timer = 0;
          bot.reverseLight.intensity = 0;
          bot.steerPivots.fl.rotation.y = 0;
          bot.steerPivots.fr.rotation.y = 0;
          bot.trailerGroup.rotation.y = 0;
        }

        const P = getBezierPoint(bot.outboundP0, bot.outboundP1, bot.outboundP2, bot.progress);
        const V = getBezierTangent(bot.outboundP0, bot.outboundP1, bot.outboundP2, bot.progress);
        const cabHeading = Math.atan2(-V.x, -V.z);

        bot.group.position.copy(P);
        bot.group.rotation.y = cabHeading;
        bot.tractorGroup.rotation.y = 0;

        // Roda depan membelok memandu manuver mundur kurva
        const nextT = Math.min(1.0, bot.progress + 0.12);
        const nextV = getBezierTangent(bot.outboundP0, bot.outboundP1, bot.outboundP2, nextT);
        const nextCabHeading = Math.atan2(-nextV.x, -nextV.z);
        const steerDiff = Math.atan2(
          Math.sin(nextCabHeading - cabHeading),
          Math.cos(nextCabHeading - cabHeading)
        );
        const steerAngle = THREE.MathUtils.clamp(-steerDiff * 2.5, -0.45, 0.45);
        bot.steerPivots.fl.rotation.y = steerAngle;
        bot.steerPivots.fr.rotation.y = steerAngle;

        // Artikulasi trailer saat mundur
        const trailDiff = Math.atan2(
          Math.sin(cabHeading - bot.trailerWorldYaw),
          Math.cos(cabHeading - bot.trailerWorldYaw)
        );
        bot.trailerWorldYaw += trailDiff * Math.min(1.0, dt * bot.speed * 4.5);
        const articulation = Math.atan2(
          Math.sin(bot.trailerWorldYaw - cabHeading),
          Math.cos(bot.trailerWorldYaw - cabHeading)
        );
        bot.trailerGroup.rotation.y = THREE.MathUtils.clamp(articulation, -0.55, 0.55);
      } else if (bot.state === 'idle') {
        bot.timer += dt;
        bot.reverseLight.intensity = 0;
        bot.reverseLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );
        bot.hazardLenses.forEach(
          (l) => ((l.material as THREE.MeshStandardMaterial).emissiveIntensity = 0.1)
        );
        bot.steerPivots.fl.rotation.y = 0;
        bot.steerPivots.fr.rotation.y = 0;
        bot.trailerGroup.rotation.y = 0;

        if (bot.timer > 0.8 && targetPod?.up) {
          bot.state = 'transit_to_dock';
          bot.progress = 0;
          bot.group.position.copy(bot.inboundP0);
          const initV = getBezierTangent(bot.inboundP0, bot.inboundP1, bot.inboundP2, 0);
          bot.group.rotation.y = Math.atan2(initV.x, initV.z);
          bot.trailerWorldYaw = bot.group.rotation.y;
        }
      }

      // 18 Roda Berputar Fisik Sesuai Jarak Tempuh (Maju / Mundur)
      const dist = bot.group.position.distanceTo(prevPos);
      if (dist > 0.0001) {
        const sign = bot.state === 'dispatch' ? -1 : 1;
        const roll = sign * (dist / 0.12);
        bot.wheels.fl.rotation.x += roll;
        bot.wheels.fr.rotation.x += roll;
        bot.wheels.tractorDuals.forEach((w) => {
          w.rotation.x += roll;
        });
        bot.wheels.trailerDuals.forEach((w) => {
          w.rotation.x += roll;
        });
      }

      if (trackedBotId === bot.id) {
        camTargetLook.copy(bot.group.position).add(new THREE.Vector3(0, 0.6, 0));
        camTargetPos.copy(bot.group.position).add(new THREE.Vector3(4.2, 3.6, 4.2));
      }
    });

    // 11. Proyeksi DOM Telemetry HUD
    if (inspection && canvasEl) {
      const targetPos = new THREE.Vector3();
      if (inspection.type === 'hub') {
        targetPos.set(0, 2.2, -8.5);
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

  // =========================================================================
  // Penanganan Interaksi Mouse, Drag, Klik & Keyboard
  // =========================================================================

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

      applySphericalToCamTarget();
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
            bot?.state === 'transit_to_dock'
              ? 'APPROACH // TURNING'
              : bot?.state === 'docked_loading'
                ? 'DOCKED // UNLOADING'
                : bot?.state === 'dispatch'
                  ? 'REVERSE DISPATCH'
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
    if (e.key === '4') setPreset('dock');
    if (e.key === '5') setPreset('stackyard');
    if (e.key === '+' || e.key === '=') zoomIn();
    if (e.key === '-' || e.key === '_') zoomOut();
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

    const isDocDark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    isNightOps = isDocDark;

    try {
      buildScene();
      syncFacility(services);
      updateHostMetrics(host);
      resize();
      updateZoomDisplay();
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

    if (containerEl) {
      containerEl.addEventListener('wheel', handleWheel, { passive: false });
    }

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
      if (containerEl) {
        containerEl.removeEventListener('wheel', handleWheel);
      }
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
    generatedTextures.forEach((t) => t.dispose());
    generatedTextures = [];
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

  <!-- Optical Tilt-Shift Diorama Vignette Mask -->
  <div class="tilt-shift-top" aria-hidden="true"></div>
  <div class="tilt-shift-bottom" aria-hidden="true"></div>

  <!-- Diorama View Angle, Zoom & Lighting Mode Toolbar -->
  <div class="scene-toolbar" role="toolbar" aria-label="Sudut Pandang & Suasana Diorama">
    <!-- Preset Kamera -->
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
        class:active={activePreset === 'dock'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('dock');
        }}
        title="Sudut Pandang Loading Dock Terminal (4)"
      >
        DOCK CAM
      </button>
      <button
        type="button"
        class="tb-btn"
        class:active={activePreset === 'stackyard'}
        onclick={(e) => {
          e.stopPropagation();
          setPreset('stackyard');
        }}
        title="Sudut Pandang Container Stacking Yard (5)"
      >
        STACK YARD
      </button>
    </div>

    <!-- Kontrol Zoom Interaktif (+ / -) -->
    <div class="zoom-group">
      <button
        type="button"
        class="tb-btn zoom-btn"
        onclick={(e) => {
          e.stopPropagation();
          zoomIn();
        }}
        title="Perbesar Tampilan (+)"
        aria-label="Zoom In"
      >
        +
      </button>
      <span class="zoom-indicator" title="Tingkat Pembesaran">{zoomLevel}%</span>
      <button
        type="button"
        class="tb-btn zoom-btn"
        onclick={(e) => {
          e.stopPropagation();
          zoomOut();
        }}
        title="Perkecil Tampilan (-)"
        aria-label="Zoom Out"
      >
        −
      </button>
    </div>

    <!-- Mode Pencahayaan (Daylight vs Night Ops) -->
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
    <span class="coord-tag">TERMINAL // FREIGHT_DEPOT_04</span>
    <span class="coord-sub">
      FLEET: {carrierBots.length} FREIGHT RIGS · BAYS: {podBays.length} ACTIVE LOGISTICS TERMINAL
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
              <span class="hud-label">FREIGHT RIG</span>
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
    min-height: 480px;
    background: var(--canvas);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
    cursor: grab;
    user-select: none;
    touch-action: none;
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

  /* Optical Tilt-Shift Macro Blur Vignette */
  .tilt-shift-top,
  .tilt-shift-bottom {
    position: absolute;
    left: 0;
    right: 0;
    height: 38px;
    pointer-events: none;
    z-index: 8;
  }
  .tilt-shift-top {
    top: 0;
    background: linear-gradient(to bottom, rgba(14, 12, 10, 0.45) 0%, rgba(14, 12, 10, 0) 100%);
  }
  .tilt-shift-bottom {
    bottom: 0;
    background: linear-gradient(to top, rgba(14, 12, 10, 0.45) 0%, rgba(14, 12, 10, 0) 100%);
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

  .preset-group,
  .zoom-group {
    display: flex;
    align-items: center;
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

  .zoom-btn {
    font-size: 0.85rem;
    line-height: 1;
    padding: 0.15rem 0.5rem;
  }
  .zoom-indicator {
    font-size: 0.58rem;
    font-family: var(--font-mono, monospace);
    font-weight: 700;
    color: #beb6a8;
    padding: 0 0.25rem;
    user-select: none;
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

  /* Reticle pembatas teknis */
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
