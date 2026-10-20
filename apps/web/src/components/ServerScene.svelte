<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "Hyper-Realistic Datacenter Campus & Living Logistics Diorama".
   *
   * Fitur Arsitektur & Realisme Fotorealistik:
   * - Procedural PBR Normal & Roughness Maps: Peta normal micro-relief aspal berbatu, seng bergelombang (corrugated metal),
   *   sambungan ekspansi beton (beveled concrete joints), dan kilau aspal basah di Night Ops.
   * - Optical Diorama Tilt-Shift & Bloom Halos: Lensa makro diorama dengan halo cahaya berpendar pada lampu sorot,
   *   beacon optik, dan rak server interior.
   * - Hydraulic Forklift AGV: Forklift industri otonom dengan tiang hidrolik ganda (twin mast) dan garpu baja
   *   yang mengangkat serta menurunkan palet muatan telemetry secara mekanikal.
   * - Atmospheric Dust Motes: Partikel debu mikroskopis melayang halus di lintasan berkas cahaya matahari & lampu sorot.
   * - Genangan Aspal Basah (Wet Pavement Puddles): Refleksi spekular di malam hari memantulkan lampu kendaraan.
   * - Twin Industrial Cooling Towers: Menara pendingin evaporatif dengan uap kondensasi naik dan impeller berputar kencang.
   * - Containerized Backup Diesel Generator: Genset Cummins/Cat dengan knalpot silencer, louver peredam suara, dan tangki solar.
   * - Overhead Chilled-Water Pipe Gantry: Pipa terisolasi (supply cyan & return oranye) dengan roda katup merah & dial tekanan.
   * - Rooftop PV Solar Array: Panel surya silikon biru berbingkai perak di atap HQ komando.
   * - Autonomous Surveillance Drone & Robotic Dog: Drone quadcopter patroli dengan laser scanner kerucut holografis.
   * - Articulated AGV Logistics Trucks: Truk 4 roda karet berputar fisik, kemudi belok otomatis, dan scissor-lift.
   * - Kontrol Kamera & Zoom Halus: Mouse wheel zoom, tombol Zoom (+) / (-), orbit 360°, dan preset sudut pandang.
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
      pos: new THREE.Vector3(13.5, 12.0, 15.0),
      target: new THREE.Vector3(0, 0.6, 0.5),
      radius: 22
    },
    yard: {
      pos: new THREE.Vector3(0.1, 18.0, 9.0),
      target: new THREE.Vector3(0, 0.5, 1.0),
      radius: 20
    },
    street: {
      pos: new THREE.Vector3(7.5, 3.8, 8.5),
      target: new THREE.Vector3(-0.5, 0.8, -0.5),
      radius: 12
    },
    crane: {
      pos: new THREE.Vector3(-1.0, 11.5, 3.5),
      target: new THREE.Vector3(0, 0.3, 0),
      radius: 15
    }
  };

  let camCurrentPos = new THREE.Vector3(13.5, 12.0, 15.0);
  let camTargetPos = new THREE.Vector3(13.5, 12.0, 15.0);
  let camCurrentLook = new THREE.Vector3(0, 0.6, 0.5);
  let camTargetLook = new THREE.Vector3(0, 0.6, 0.5);

  let isDragging = false;
  let previousMousePosition = { x: 0, y: 0 };
  let orbitSpherical = new THREE.Spherical(22, Math.PI / 3.2, Math.PI / 4);

  // Sumber Cahaya Utama
  let sunLight: THREE.DirectionalLight | null = null;
  let skyFillLight: THREE.DirectionalLight | null = null;
  let ambientLight: THREE.AmbientLight | null = null;
  let inspectionSpotlight: THREE.SpotLight | null = null;
  let streetlights: THREE.PointLight[] = [];

  // Material Dinamis (Dipengaruhi Night Ops / Day)
  let mainRoadMesh: THREE.Mesh | null = null;
  let wetPuddleMeshes: THREE.Mesh[] = [];

  // Elemen Dinamis Kampus Datacenter
  let hubGroup: THREE.Group | null = null;
  let radarAntenna: THREE.Group | null = null;
  let hvacFans: THREE.Mesh[] = [];
  let gantryTrolley: THREE.Group | null = null;
  let gantryHoistRope: THREE.Line | null = null;
  let gantryCargoBox: THREE.Mesh | null = null;
  let microLeds: { mesh: THREE.Mesh; rate: number; offset: number }[] = [];
  let securityDroneGroup: THREE.Group | null = null;
  let dronePropellers: THREE.Mesh[] = [];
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
    beaconHalo: THREE.Sprite | null;
    hazardMesh: THREE.Mesh | null;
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
    headlightHalo: THREE.Sprite;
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

  // =========================================================================
  // Pembangunan Scene Utama & Infrastruktur Kampus
  // =========================================================================

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg } = themeInfo();

    scene = new THREE.Scene();
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), isNightOps ? 18 : 24, isNightOps ? 54 : 60);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 480;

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

    // Bangun elemen kampus lengkap
    buildCampusPlatform();
    buildCentralCommandHQ();
    buildOverheadGantryCrane();
    buildIndustrialStreetlights();
    buildTransformerSubstation();
    buildCoolingTowers();
    buildBackupGensetStation();
    buildOverheadChilledWaterPipeGantry();
    buildPerimeterFenceAndCheckpoint();
    buildSurveillanceDrone();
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

    const tierEdgeLine = new THREE.LineSegments(
      new THREE.EdgesGeometry(tierGeo),
      new THREE.LineBasicMaterial({ color: slabEdge, opacity: 0.7, transparent: true })
    );
    tierEdgeLine.position.copy(tierMesh.position);
    scene.add(tierEdgeLine);

    buildPlatformHandrails(tierW, tierL, tierH, tierMesh.position);
    buildSteelStairs(new THREE.Vector3(2.35, 0, 3.0), tierH, Math.PI);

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

    // Avenue Tengah (North - South Arterial)
    mainRoadMesh = new THREE.Mesh(new THREE.PlaneGeometry(3.8, 12), roadMat);
    mainRoadMesh.rotation.x = -Math.PI / 2;
    mainRoadMesh.position.set(0, 0.003, 1.0);
    mainRoadMesh.receiveShadow = true;
    scene.add(mainRoadMesh);

    // Jalan Sayap Barat
    const westStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.5, 2.8), roadMat);
    westStreet.rotation.x = -Math.PI / 2;
    westStreet.position.set(-5.5, 0.003, 0.8);
    westStreet.receiveShadow = true;
    scene.add(westStreet);

    // Jalan Sayap Timur
    const eastStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.5, 2.8), roadMat);
    eastStreet.rotation.x = -Math.PI / 2;
    eastStreet.position.set(5.5, 0.003, 0.8);
    eastStreet.receiveShadow = true;
    scene.add(eastStreet);

    // Loop Jalan Selatan Bawah
    const southStreet = new THREE.Mesh(new THREE.PlaneGeometry(8.0, 2.8), roadMat);
    southStreet.rotation.x = -Math.PI / 2;
    southStreet.position.set(4.5, 0.003, 5.5);
    southStreet.receiveShadow = true;
    scene.add(southStreet);

    // Genangan Air Aspal Basah di Malam Hari (Wet Pavement Puddles)
    wetPuddleMeshes = [];
    const puddlePositions = [
      new THREE.Vector3(-1.1, 0.005, 1.4),
      new THREE.Vector3(0.9, 0.005, -0.6),
      new THREE.Vector3(4.2, 0.005, 5.2)
    ];

    puddlePositions.forEach((ppos) => {
      const pMesh = new THREE.Mesh(
        new THREE.CircleGeometry(0.75, 16),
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
   * Menara Pendingin Evaporatif Ganda (Twin Industrial Cooling Towers) dengan Uap Kondensasi.
   */
  function buildCoolingTowers() {
    if (!scene) return;
    const towerGroup = new THREE.Group();
    towerGroup.position.set(-8.8, 0, -5.2);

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
    gensetGroup.position.set(8.6, 0, -4.5);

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

    const booth = new THREE.Mesh(
      new THREE.BoxGeometry(1.2, 1.3, 1.2),
      new THREE.MeshStandardMaterial({ color: 0x221f1b, metalness: 0.5, roughness: 0.4 })
    );
    booth.position.set(2.4, 0.65, 7.8);
    booth.castShadow = true;
    fenceGroup.add(booth);

    const boothWindow = new THREE.Mesh(
      new THREE.BoxGeometry(1.0, 0.45, 0.04),
      new THREE.MeshStandardMaterial({ color: 0x111b24, roughness: 0.1, metalness: 0.9 })
    );
    boothWindow.position.set(2.4, 0.8, 7.18);
    fenceGroup.add(boothWindow);

    const barrierArm = new THREE.Mesh(
      new THREE.BoxGeometry(2.4, 0.06, 0.04),
      new THREE.MeshBasicMaterial({ color: 0xef4444 })
    );
    barrierArm.position.set(1.0, 0.55, 7.2);
    fenceGroup.add(barrierArm);

    const cctv = new THREE.Group();
    cctv.position.set(2.9, 1.35, 7.2);
    const cctvBody = new THREE.Mesh(
      new THREE.CylinderGeometry(0.035, 0.045, 0.14, 8),
      new THREE.MeshStandardMaterial({ color: 0xd8d4cc })
    );
    cctvBody.rotation.x = Math.PI / 3;
    cctv.add(cctvBody);

    const recLed = new THREE.Mesh(
      new THREE.SphereGeometry(0.015, 6, 6),
      new THREE.MeshBasicMaterial({ color: 0xef4444 })
    );
    recLed.position.set(0, -0.04, 0.06);
    cctv.add(recLed);
    fenceGroup.add(cctv);
    cctvCameras.push(cctv);

    const fenceMat = new THREE.MeshStandardMaterial({ color: 0x3d3831, metalness: 0.8 });
    const fencePts: THREE.Vector3[] = [];
    for (let x = -11.5; x <= 11.5; x += 1.6) {
      if (Math.abs(x) < 2.5) continue;
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, 1.2, 6), fenceMat);
      post.position.set(x, 0.6, 8.4);
      fenceGroup.add(post);

      fencePts.push(new THREE.Vector3(x - 0.8, 0.3, 8.4));
      fencePts.push(new THREE.Vector3(x + 0.8, 0.3, 8.4));
      fencePts.push(new THREE.Vector3(x - 0.8, 0.9, 8.4));
      fencePts.push(new THREE.Vector3(x + 0.8, 0.9, 8.4));
    }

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
    const pCount = 90;
    const pGeo = new THREE.BufferGeometry();
    const pPos = new Float32Array(pCount * 3);

    for (let i = 0; i < pCount; i++) {
      pPos[i * 3] = (Math.random() - 0.5) * 22;
      pPos[i * 3 + 1] = 0.5 + Math.random() * 6.5;
      pPos[i * 3 + 2] = (Math.random() - 0.5) * 16;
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
   * Drone Patroli Udara Otonom (Autonomous Surveillance Quadcopter).
   */
  function buildSurveillanceDrone() {
    if (!scene) return;
    securityDroneGroup = new THREE.Group();
    securityDroneGroup.position.set(0, 5.5, 0);

    const carbonMat = new THREE.MeshStandardMaterial({
      color: 0x181614,
      metalness: 0.9,
      roughness: 0.2
    });

    const body = new THREE.Mesh(new THREE.CylinderGeometry(0.2, 0.25, 0.1, 8), carbonMat);
    securityDroneGroup.add(body);

    const angles = [Math.PI / 4, (3 * Math.PI) / 4, (5 * Math.PI) / 4, (7 * Math.PI) / 4];
    angles.forEach((ang) => {
      const arm = new THREE.Mesh(new THREE.BoxGeometry(0.35, 0.02, 0.03), carbonMat);
      arm.rotation.y = ang;
      arm.position.set(Math.cos(ang) * 0.25, 0, Math.sin(ang) * 0.25);
      securityDroneGroup?.add(arm);

      const prop = new THREE.Mesh(
        new THREE.BoxGeometry(0.24, 0.005, 0.03),
        new THREE.MeshBasicMaterial({ color: 0x888277 })
      );
      prop.position.set(Math.cos(ang) * 0.44, 0.04, Math.sin(ang) * 0.44);
      securityDroneGroup?.add(prop);
      dronePropellers.push(prop);
    });

    const scannerGeo = new THREE.ConeGeometry(0.9, 3.8, 16, 1, true);
    const scannerMat = new THREE.MeshBasicMaterial({
      color: 0x06b6d4,
      transparent: true,
      opacity: isNightOps ? 0.24 : 0.08,
      side: THREE.DoubleSide,
      depthWrite: false
    });
    const scanner = new THREE.Mesh(scannerGeo, scannerMat);
    scanner.rotation.x = Math.PI;
    scanner.position.y = -1.9;
    securityDroneGroup.add(scanner);

    scene.add(securityDroneGroup);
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

      const bogie = new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.3, 1.8), craneYellowMat);
      bogie.position.set(lx, 0.15, 0);
      gantryGroup.add(bogie);
    });

    [-0.3, 0.3].forEach((gz) => {
      const girder = new THREE.Mesh(new THREE.BoxGeometry(spanW + 1.2, 0.28, 0.18), craneYellowMat);
      girder.position.set(0, heightY, gz);
      girder.castShadow = true;
      gantryGroup.add(girder);
    });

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

    gantryTrolley = new THREE.Group();
    gantryTrolley.position.set(0, heightY, 0);

    const trolleyMesh = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.35, 1.1), steelMat);
    trolleyMesh.position.y = 0.2;
    gantryTrolley.add(trolleyMesh);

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

    const ropeGeo = new THREE.BufferGeometry().setFromPoints([
      new THREE.Vector3(0, 0, 0),
      new THREE.Vector3(0, -2.2, 0)
    ]);
    gantryHoistRope = new THREE.Line(ropeGeo, new THREE.LineBasicMaterial({ color: 0x11100e }));
    gantryTrolley.add(gantryHoistRope);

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
    subGroup.position.set(8.2, 0, 5.8);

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
    hubGroup.position.set(0, 0, -4.6);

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
      const zPos = -1.6 + idx * 1.45;
      const xPos = -6.2;
      createHighDetailPod(s, 'api', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI / 2);
    });

    webList.forEach((s, idx) => {
      const bayCode = `WEB-${String(idx + 1).padStart(2, '0')}`;
      const zPos = -1.6 + idx * 1.45;
      const xPos = 6.2;
      createHighDetailPod(s, 'web', bayCode, new THREE.Vector3(xPos, 0, zPos), -Math.PI / 2);
    });

    infraList.forEach((s, idx) => {
      const bayCode = `INF-${String(idx + 1).padStart(2, '0')}`;
      if (s.name.toLowerCase().includes('database') || s.name.toLowerCase().includes('postgres')) {
        const xPos = -5.0 + idx * 3.4;
        const zPos = 5.4;
        createCryogenicDbSilo(s, bayCode, new THREE.Vector3(xPos, 0.75, zPos));
      } else {
        const xPos = 3.6 + idx * 1.8;
        const zPos = 5.5;
        createHighDetailPod(s, 'infra', bayCode, new THREE.Vector3(xPos, 0, zPos), Math.PI);
      }
    });

    podBays.forEach((pod, bIdx) => {
      createArticulatedAGVTruck(pod, bIdx);
    });
  }

  function createHighDetailPod(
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

    group.add(makeContactShadow(1.8, 1.4, 0.45));

    const pW = 1.4;
    const pH = 1.5;
    const pD = 1.1;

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

    const roof = new THREE.Mesh(
      new THREE.BoxGeometry(pW + 0.1, 0.12, pD + 0.1),
      new THREE.MeshStandardMaterial({ color: podRoof, roughness: 0.55 })
    );
    roof.position.y = pH + 0.06;
    group.add(roof);

    const cavity = new THREE.Mesh(
      new THREE.BoxGeometry(pW * 0.8, pH * 0.75, 0.2),
      new THREE.MeshBasicMaterial({ color: 0x080706 })
    );
    cavity.position.set(0, pH * 0.48, pD / 2 - 0.08);
    group.add(cavity);

    const bladeCount = 5;
    for (let b = 0; b < bladeCount; b++) {
      const by = 0.3 + b * 0.18;
      const blade = new THREE.Mesh(
        new THREE.BoxGeometry(pW * 0.74, 0.14, 0.15),
        new THREE.MeshStandardMaterial({ color: 0x1a1816, metalness: 0.8, roughness: 0.2 })
      );
      blade.position.set(0, by, pD / 2 - 0.06);
      group.add(blade);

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

    // Optical Beacon & Halo Luminous Disk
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
    let beaconHalo: THREE.Sprite | null = null;
    if (s.up) {
      beaconLight = new THREE.PointLight(color.getHex(), 0.8, 3.0);
      beaconLight.position.set(0.4, pH + 0.35, -0.3);
      group.add(beaconLight);

      beaconHalo = makeHaloSprite(s.up ? 'rgb(34, 197, 94)' : 'rgb(239, 68, 68)', 0.65);
      beaconHalo.position.set(0.4, pH + 0.35, -0.3);
      group.add(beaconHalo);
    }

    let hazardMesh: THREE.Mesh | null = null;
    if (!s.up) {
      hazardMesh = new THREE.Mesh(
        new THREE.BoxGeometry(1.3, 0.4, 0.06),
        new THREE.MeshBasicMaterial({ color: 0xef4444 })
      );
      hazardMesh.position.set(0, 0.25, pD / 2 + 0.4);
      group.add(hazardMesh);
    }

    const sign = makeDioramaSign(bayCode, s.up ? '#22c55e' : '#f87171');
    sign.position.set(0, pH + 0.7, 0);
    group.add(sign);

    [-0.8, 0.8].forEach((bx) => {
      const bollard = new THREE.Mesh(
        new THREE.CylinderGeometry(0.05, 0.05, 0.45, 8),
        new THREE.MeshStandardMaterial({ color: safetyYellow, roughness: 0.3 })
      );
      bollard.position.set(bx, 0.225, pD / 2 + 0.45);
      group.add(bollard);
    });

    const chevronTex = createHazardChevronTexture();
    const pad = new THREE.Mesh(
      new THREE.PlaneGeometry(1.5, 1.2),
      new THREE.MeshStandardMaterial({ map: chevronTex, roughness: 0.6 })
    );
    pad.rotation.x = -Math.PI / 2;
    pad.position.set(0, 0.005, pD / 2 + 0.6);
    group.add(pad);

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
      beaconHalo,
      hazardMesh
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
      beaconHalo: null,
      hazardMesh: null
    });
  }

  function createArticulatedAGVTruck(pod: PodBay, idx: number) {
    const group = new THREE.Group();
    const botColor = pod.up ? 0xe4683f : 0x777166;
    const { safetyYellow } = themeInfo();

    group.add(makeContactShadow(0.8, 1.1, 0.35));

    const chassis = new THREE.Mesh(
      new THREE.BoxGeometry(0.56, 0.16, 0.85),
      new THREE.MeshStandardMaterial({ color: 0x181614, metalness: 0.8, roughness: 0.25 })
    );
    chassis.position.y = 0.14;
    chassis.castShadow = true;
    chassis.userData = { isBot: true, botId: `TRUCK-${pod.bayCode}` };
    group.add(chassis);
    interactiveObjects.push(chassis);

    const frontBumper = new THREE.Mesh(
      new THREE.BoxGeometry(0.58, 0.08, 0.08),
      new THREE.MeshBasicMaterial({ color: safetyYellow })
    );
    frontBumper.position.set(0, 0.13, 0.45);
    group.add(frontBumper);

    const cab = new THREE.Mesh(
      new THREE.BoxGeometry(0.42, 0.14, 0.24),
      new THREE.MeshStandardMaterial({ color: botColor, roughness: 0.3 })
    );
    cab.position.set(0, 0.26, 0.26);
    group.add(cab);

    // 4 Roda Karet Fisik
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

    // Scissor-lift muatan
    const scissorBed = new THREE.Group();
    scissorBed.position.set(0, 0.22, -0.12);

    const bedPlate = new THREE.Mesh(
      new THREE.BoxGeometry(0.44, 0.04, 0.44),
      new THREE.MeshStandardMaterial({ color: 0x2e2b26, metalness: 0.8 })
    );
    bedPlate.position.y = 0.02;
    scissorBed.add(bedPlate);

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

    const headlight = new THREE.SpotLight(0xfff6dd, isNightOps ? 3.4 : 1.2, 5.5, Math.PI / 4, 0.5);
    headlight.position.set(0, 0.2, 0.46);
    headlight.target.position.set(0, 0, 2.5);
    group.add(headlight);
    group.add(headlight.target);

    const headlightHalo = makeHaloSprite('rgb(255, 240, 180)', 0.7);
    headlightHalo.position.set(0, 0.2, 0.55);
    group.add(headlightHalo);

    const roofBeacon = new THREE.Mesh(
      new THREE.CylinderGeometry(0.04, 0.04, 0.06, 8),
      new THREE.MeshBasicMaterial({ color: 0xf59e0b })
    );
    roofBeacon.position.set(0, 0.36, 0.26);
    group.add(roofBeacon);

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
      headlightHalo,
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

    // 2. Putaran Radar, Kipas HVAC & Baling-baling Drone
    if (radarAntenna) {
      radarAntenna.rotation.y += 0.024;
    }
    hvacFans.forEach((fan) => {
      fan.rotation.y += 0.09;
    });
    dronePropellers.forEach((p) => {
      p.rotation.y += 0.35;
    });

    // 3. Gerakan Drone Udara (Figure-8 Path)
    if (securityDroneGroup) {
      const droneX = Math.sin(now * 0.5) * 5.5;
      const droneZ = Math.sin(now * 1.0) * 2.8;
      const droneY = 5.2 + Math.cos(now * 0.8) * 0.3;
      securityDroneGroup.position.set(droneX, droneY, droneZ);
      securityDroneGroup.rotation.y = Math.atan2(
        Math.cos(now * 0.5) * 5.5,
        Math.cos(now * 1.0) * 2.8
      );
    }

    // 4. Denyut Uap Menara Pendingin
    coolingVapors.forEach((v, i) => {
      const scale = 1.0 + Math.sin(now * 2.5 + i) * 0.2;
      v.scale.set(scale, scale, 1);
      (v.material as THREE.MeshBasicMaterial).opacity = 0.14 + Math.sin(now * 2.0 + i) * 0.06;
    });

    // 5. Panning CCTV Kamera
    cctvCameras.forEach((cam, i) => {
      cam.rotation.y = Math.sin(now * 0.8 + i) * 0.6;
    });

    // 6. Trolley Gantry Crane Meluncur
    if (gantryTrolley) {
      const craneX = Math.sin(now * 0.35) * 6.5;
      gantryTrolley.position.x = craneX;
      if (gantryCargoBox) {
        gantryCargoBox.position.y = -2.4 + Math.sin(now * 0.8) * 0.18;
      }
    }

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

    // 10. Kinematika Armada Truk AGV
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
        bot.timer += dt;
        bot.liftHeight = Math.min(0.45, bot.liftHeight + dt * 0.6);
        bot.scissorBed.position.y = 0.22 + bot.liftHeight;

        if (bot.timer > 0.8) {
          bot.state = 'unloading';
          bot.timer = 0;
        }
      } else if (bot.state === 'unloading') {
        bot.timer += dt;
        bot.cargoMesh.position.y = Math.sin(bot.timer * 6) * 0.08;

        if (bot.timer > 1.2) {
          bot.state = 'lowering';
          bot.timer = 0;
        }
      } else if (bot.state === 'lowering') {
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

      const dist = bot.group.position.distanceTo(prevPos);
      if (dist > 0.0001) {
        const roll = dist / 0.09;
        bot.wheels.fl.rotation.x += roll;
        bot.wheels.fr.rotation.x += roll;
        bot.wheels.rl.rotation.x += roll;
        bot.wheels.rr.rotation.x += roll;
      }

      const beaconFlash = Math.sin(now * 8) > 0 ? 1 : 0.2;
      (bot.roofBeacon.material as THREE.MeshBasicMaterial).color.setHex(
        beaconFlash > 0.5 ? 0xf59e0b : 0x553508
      );

      if (trackedBotId === bot.id) {
        camTargetLook.copy(bot.group.position).add(new THREE.Vector3(0, 0.5, 0));
        camTargetPos.copy(bot.group.position).add(new THREE.Vector3(3.8, 3.4, 3.8));
      }
    });

    // 11. Proyeksi DOM Telemetry HUD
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
    <span class="coord-tag">CAMPUS // LOGISTICS_DIORAMA_03</span>
    <span class="coord-sub">
      FLEET: {carrierBots.length} AGV TRUCKS + 1 FORKLIFT · BAYS: {podBays.length} ACTIVE · DRONE: PATROLLING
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
