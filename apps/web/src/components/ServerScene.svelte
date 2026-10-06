<script lang="ts">
  /**
   * Peta operasi 3D: rak server isometrik (Three.js).
   *
   * Tiap layanan = satu rak server (balok bertingkat) dengan:
   *  - lampu status di depan (hijau hidup / merah mati)
   *  - label nama (sprite teks)
   *  - denyut halus saat hidup
   * Tersusun grid isometrik. Background transparan (ikut tema kanvas).
   * Realtime dari SSE (prop `services` & `host`).
   *
   * Aksesibilitas: canvas aria-hidden; data yang sama ada sebagai teks di DOM.
   */
  import { onMount, onDestroy } from 'svelte';
  import * as THREE from 'three';
  import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
  import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
  import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
  import type { HostMetrics, ServiceHealth } from '$lib/types';

  let { services = [], host = null }: { services: ServiceHealth[]; host: HostMetrics | null } =
    $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let reduced = $state(false);

  let renderer: THREE.WebGLRenderer | null = null;
  let composer: EffectComposer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let raf = 0;
  let running = false;

  type Rack = {
    name: string;
    group: THREE.Group;
    leds: THREE.Mesh[]; // lampu status per unit
    label: THREE.Sprite;
    up: boolean;
    millis: number;
    baseY: number;
  };
  let racks: Rack[] = [];

  const OK = new THREE.Color('#1f7a4d');
  const ACCENT = new THREE.Color('#b23a1a');
  const DANGER = new THREE.Color('#a5271f');

  const RACK_W = 0.9;
  const RACK_D = 0.7;
  const UNIT_H = 0.14;
  const UNITS = 5; // jumlah unit bertingkat per rak

  // ── Label teks (sprite dari canvas) ──
  function makeLabel(text: string, color = '#e8e4da'): THREE.Sprite {
    const pad = 8;
    const fs = 44;
    const cv = document.createElement('canvas');
    const ctx = cv.getContext('2d')!;
    ctx.font = `600 ${fs}px system-ui, sans-serif`;
    const w = Math.ceil(ctx.measureText(text).width) + pad * 2;
    const h = fs + pad * 2;
    cv.width = w;
    cv.height = h;
    const c2 = cv.getContext('2d')!;
    c2.font = `600 ${fs}px system-ui, sans-serif`;
    c2.fillStyle = 'rgba(0,0,0,0.35)';
    c2.fillText(text, pad + 1, fs + pad + 1);
    c2.fillStyle = color;
    c2.fillText(text, pad, fs + pad);
    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    const mat = new THREE.SpriteMaterial({ map: tex, transparent: true, depthWrite: false });
    const sprite = new THREE.Sprite(mat);
    const scale = 0.006;
    sprite.scale.set(w * scale, h * scale, 1);
    return sprite;
  }

  function readThemeBackground(): number {
    // Ikut tema: terang -> krem, gelap -> hampir hitam. Bukan hitam selalu.
    const dark =
      typeof document !== 'undefined' &&
      document.documentElement.dataset.theme === 'dark';
    return dark ? 0x141311 : 0xf4f1ea;
  }

  function buildScene() {
    if (!canvasEl) return;
    scene = new THREE.Scene();
    // Background TIDAK hitam: transparan agar mengikuti kanvas tema.
    scene.background = null;
    const fogColor = new THREE.Color(readThemeBackground());
    scene.fog = new THREE.Fog(fogColor, 14, 34);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    camera = new THREE.PerspectiveCamera(38, w / h, 0.1, 200);
    camera.position.set(0, 7.5, 12);
    camera.lookAt(0, 1, 0);

    renderer = new THREE.WebGLRenderer({ canvas: canvasEl, antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(w, h, false);
    renderer.setClearColor(0x000000, 0); // transparan

    composer = new EffectComposer(renderer);
    composer.addPass(new RenderPass(scene, camera));
    composer.addPass(new UnrealBloomPass(new THREE.Vector2(w, h), 0.5, 0.7, 0.9));
    composer.setSize(w, h);

    scene.add(new THREE.AmbientLight(0xffffff, 0.7));
    const key = new THREE.DirectionalLight(0xffffff, 1.1);
    key.position.set(5, 12, 8);
    scene.add(key);
    const fill = new THREE.DirectionalLight(0xffe6d8, 0.4);
    fill.position.set(-6, 4, -6);
    scene.add(fill);

    // Lantai: grid samar (isometrik terasa).
    const dark = typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    const grid = new THREE.GridHelper(30, 30, dark ? 0x2e2b26 : 0xd8d2c4, dark ? 0x232019 : 0xe6e1d6);
    grid.position.y = 0;
    scene.add(grid);
  }

  function makeRack(s: ServiceHealth, x: number, z: number): Rack {
    const group = new THREE.Group();
    group.position.set(x, 0, z);

    const color = s.up ? OK : DANGER;
    const bodyColor = s.up ? 0x2b2a26 : 0x3a2422;

    // Badan rak (balok tinggi).
    const bodyH = UNIT_H * UNITS + 0.1;
    const body = new THREE.Mesh(
      new THREE.BoxGeometry(RACK_W, bodyH, RACK_D),
      new THREE.MeshStandardMaterial({ color: bodyColor, roughness: 0.55, metalness: 0.35 })
    );
    body.position.y = bodyH / 2;
    group.add(body);

    // Garis tepi (edge) menyala sesuai status.
    const edges = new THREE.LineSegments(
      new THREE.EdgesGeometry(new THREE.BoxGeometry(RACK_W * 1.01, bodyH, RACK_D * 1.01)),
      new THREE.LineBasicMaterial({ color, transparent: true, opacity: 0.75 })
    );
    edges.position.y = bodyH / 2;
    group.add(edges);

    // Unit bertingkat + lampu status di depan.
    const leds: THREE.Mesh[] = [];
    for (let u = 0; u < UNITS; u++) {
      // slot garis unit
      const slot = new THREE.Mesh(
        new THREE.BoxGeometry(RACK_W * 0.86, UNIT_H * 0.55, 0.02),
        new THREE.MeshStandardMaterial({ color: 0x14120f, roughness: 0.9 })
      );
      slot.position.set(0, 0.12 + u * UNIT_H, RACK_D / 2 + 0.011);
      group.add(slot);

      const led = new THREE.Mesh(
        new THREE.SphereGeometry(0.028, 8, 8),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: s.up ? 0.95 : 0.5 })
      );
      led.position.set(RACK_W * 0.36, 0.12 + u * UNIT_H, RACK_D / 2 + 0.02);
      group.add(led);
      leds.push(led);
    }

    // Label nama di atas rak.
    const label = makeLabel(s.name, s.up ? '#e8e4da' : '#f2b7ae');
    label.position.set(0, bodyH + 0.24, 0);
    group.add(label);

    scene!.add(group);
    return { name: s.name, group, leds, label, up: s.up, millis: s.millis, baseY: bodyH };
  }

  function rebuildRacks(list: ServiceHealth[]) {
    if (!scene) return;
    for (const r of racks) {
      scene.remove(r.group);
      r.group.traverse((o: THREE.Object3D) => {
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
    racks = [];

    // Grid isometrik: kolom = ceil(sqrt(n)), baris.
    const n = list.length;
    const cols = Math.max(1, Math.ceil(Math.sqrt(n)));
    const spacingX = 2.1;
    const spacingZ = 2.1;
    list.forEach((s, i) => {
      const col = i % cols;
      const row = Math.floor(i / cols);
      const x = (col - (cols - 1) / 2) * spacingX;
      const z = (row - (Math.ceil(n / cols) - 1) / 2) * spacingZ;
      racks.push(makeRack(s, x, z));
    });

    // Arahkan kamera agar grid terlihat (sesuaikan bila banyak rak).
    if (camera) {
      const rows = Math.ceil(n / cols);
      const dist = 8 + Math.max(cols, rows) * 1.1;
      const cam = new THREE.Vector3(0, 6 + rows * 0.6, dist);
      camera.position.copy(cam);
      camera.lookAt(0, 1, 0);
    }
  }

  function syncRacks(list: ServiceHealth[]) {
    const same =
      list.length === racks.length && list.every((s, i) => racks[i] && racks[i].name === s.name);
    if (!same) {
      rebuildRacks(list);
      return;
    }
    list.forEach((s, i) => {
      const r = racks[i];
      r.up = s.up;
      r.millis = s.millis;
      const color = s.up ? OK : DANGER;
      r.group.traverse((o: THREE.Object3D) => {
        if ((o as THREE.LineSegments).isLineSegments) {
          const lm = (o as THREE.LineSegments).material as THREE.LineBasicMaterial;
          lm.color.copy(color);
          lm.opacity = s.up ? 0.75 : 0.5;
        }
      });
      for (const led of r.leds) {
        (led.material as THREE.MeshBasicMaterial).color.copy(color);
        (led.material as THREE.MeshBasicMaterial).opacity = s.up ? 0.95 : 0.5;
      }
    });
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;

    // Lampu rak berkedip halus saat hidup (aktivitas).
    for (const r of racks) {
      const speed = 2.5 / Math.max(0.3, (r.millis || 200) / 300);
      r.leds.forEach((led, k) => {
        const mat = led.material as THREE.MeshBasicMaterial;
        if (r.up) {
          mat.opacity = 0.55 + 0.45 * Math.abs(Math.sin(now * speed + k));
        } else {
          mat.opacity = 0.25 + 0.15 * Math.abs(Math.sin(now * 1.2 + k));
        }
      });
      // denyut grup saat hidup
      const s = r.up ? 1 + Math.sin(now * 1.5 + r.group.position.x) * 0.01 : 1;
      r.group.scale.setScalar(s);
    }

    if (composer) composer.render();
    else renderer.render(scene, camera);
  }

  function resize() {
    if (!canvasEl || !renderer || !composer || !camera) return;
    const w = canvasEl.clientWidth;
    const h = canvasEl.clientHeight;
    if (w === 0 || h === 0) return;
    renderer.setSize(w, h, false);
    composer.setSize(w, h);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
  }

  onMount(() => {
    reduced =
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    buildScene();
    syncRacks(services);
    resize();

    if (!reduced) {
      running = true;
      animate();
    } else if (renderer && scene && camera) {
      renderer.render(scene, camera);
    }

    const onWindowResize = () => resize();
    window.addEventListener('resize', onWindowResize);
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

    return () => {
      window.removeEventListener('resize', onWindowResize);
      document.removeEventListener('visibilitychange', onVis);
    };
  });

  // Sinkronkan saat data SSE berubah.
  $effect(() => {
    const list = services;
    if (scene) syncRacks(list);
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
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
    composer?.dispose();
    renderer?.dispose();
  });
</script>

<div class="scene">
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>
</div>

<style>
  .scene {
    position: relative;
    width: 100%;
    aspect-ratio: 21 / 9;
    max-height: 38vh;
    /* Background mengikuti tema kanvas (bukan hitam). */
    background: radial-gradient(circle at 50% 30%, var(--surface-2), var(--canvas));
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
  }
  canvas {
    display: block;
    width: 100%;
    height: 100%;
  }
</style>
