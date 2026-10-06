<script lang="ts">
  /**
   * Peta operasi 3D (Three.js): host di pusat, layanan mengorbit.
   * Data-driven:
   *  - layanan hidup: bola + glow aksen; mati: redup merah
   *  - denyut inti host mengikuti load (metrik)
   *  - paket bergerak host<->layanan saat health check (kecepatan = latensi)
   * Realtime dari SSE (prop `services` & `host`).
   *
   * Aksesibilitas: canvas aria-hidden; data yang sama disediakan sebagai teks
   * di DOM oleh halaman induk.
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

  // Objek Three.js
  let renderer: THREE.WebGLRenderer | null = null;
  let composer: EffectComposer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let core: THREE.Mesh | null = null;
  let coreWire: THREE.Mesh | null = null;
  let coreGlow: THREE.Mesh | null = null;
  let raf = 0;
  let running = false;

  type Node3D = {
    name: string;
    group: THREE.Group;
    sphere: THREE.Mesh;
    glow: THREE.Mesh;
    angle: number;
    up: boolean;
    millis: number;
  };
  let nodes: Node3D[] = [];
  let lines: THREE.Line[] = [];

  type Packet = { mesh: THREE.Mesh; from: THREE.Vector3; to: THREE.Vector3; t: number; speed: number };
  let packets: Packet[] = [];

  const OK = new THREE.Color('#1f7a4d');
  const ACCENT = new THREE.Color('#b23a1a');
  const DANGER = new THREE.Color('#a5271f');
  const MUTED = new THREE.Color('#5f5c55');

  function buildScene() {
    if (!canvasEl) return;
    scene = new THREE.Scene();
    scene.fog = new THREE.Fog(0x16181c, 9, 22);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    camera = new THREE.PerspectiveCamera(45, w / h, 0.1, 100);
    camera.position.set(0, 5.5, 8);
    camera.lookAt(0, 0, 0);

    renderer = new THREE.WebGLRenderer({ canvas: canvasEl, antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(w, h, false);

    // Bloom ringan: bikin glow inti & node terasa "menyala" (post-processing).
    composer = new EffectComposer(renderer);
    composer.addPass(new RenderPass(scene, camera));
    const bloom = new UnrealBloomPass(
      new THREE.Vector2(w, h),
      0.55, // kekuatan
      0.8, // radius
      0.85 // ambang (hanya bagian terang yang bloom)
    );
    composer.addPass(bloom);
    composer.setSize(w, h);

    scene.add(new THREE.AmbientLight(0xffffff, 0.55));
    const key = new THREE.DirectionalLight(0xffffff, 1.05);
    key.position.set(4, 8, 6);
    scene.add(key);
    const rim = new THREE.DirectionalLight(0xffd9c9, 0.5);
    rim.position.set(-6, -2, -4);
    scene.add(rim);

    // Inti host: solid + wireframe (dua lapis -> terasa "instrumen").
    core = new THREE.Mesh(
      new THREE.IcosahedronGeometry(0.9, 1),
      new THREE.MeshStandardMaterial({
        color: 0xf4f1ea,
        roughness: 0.35,
        metalness: 0.15,
        emissive: new THREE.Color(0x2a1d16),
        emissiveIntensity: 0.4
      })
    );
    scene.add(core);

    coreWire = new THREE.Mesh(
      new THREE.IcosahedronGeometry(1.02, 1),
      new THREE.MeshBasicMaterial({
        color: OK,
        wireframe: true,
        transparent: true,
        opacity: 0.25
      })
    );
    scene.add(coreWire);

    coreGlow = new THREE.Mesh(
      new THREE.SphereGeometry(1.35, 24, 24),
      new THREE.MeshBasicMaterial({ color: ACCENT, transparent: true, opacity: 0.14 })
    );
    scene.add(coreGlow);

    // Lantai sampler
    const grid = new THREE.GridHelper(14, 14, 0x2e2b26, 0x211e18);
    grid.position.y = -1.6;
    scene.add(grid);
  }

  function rebuildNodes(list: ServiceHealth[]) {
    if (!scene) return;
    // Hapus node + garis lama (cegah kebocoran saat rebuild).
    for (const n of nodes) {
      scene.remove(n.group);
      n.sphere.geometry.dispose();
      (n.sphere.material as THREE.Material).dispose();
      n.glow.geometry.dispose();
      (n.glow.material as THREE.Material).dispose();
    }
    for (const l of lines) {
      scene.remove(l);
      l.geometry.dispose();
      (l.material as THREE.Material).dispose();
    }
    nodes = [];
    lines = [];

    const count = Math.max(1, list.length);
    list.forEach((s, i) => {
      const angle = (i / count) * Math.PI * 2;
      const radius = 3.4;
      const group = new THREE.Group();
      group.position.set(Math.cos(angle) * radius, 0, Math.sin(angle) * radius);

      const color = s.up ? OK : DANGER;
      const sphere = new THREE.Mesh(
        new THREE.SphereGeometry(0.5, 24, 24),
        new THREE.MeshStandardMaterial({
          color: s.up ? 0xf4f1ea : 0x7a3b36,
          emissive: color,
          emissiveIntensity: s.up ? 0.5 : 0.25,
          roughness: 0.45
        })
      );
      group.add(sphere);

      const glow = new THREE.Mesh(
        new THREE.SphereGeometry(0.75, 20, 20),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.12 })
      );
      group.add(glow);

      // Garis ke inti
      const line = new THREE.Line(
        new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(0, 0, 0), group.position.clone()]),
        new THREE.LineBasicMaterial({ color: 0x3a352c, transparent: true, opacity: 0.6 })
      );
      scene!.add(line);
      lines.push(line);

      scene!.add(group);
      const node: Node3D = {
        name: s.name,
        group,
        sphere,
        glow,
        angle,
        up: s.up,
        millis: s.millis
      };
      nodes.push(node);
    });
  }

  function syncNodes(list: ServiceHealth[]) {
    // Jika daftar berubah panjang/nama, bangun ulang; jika tidak, cukup update status.
    const same =
      list.length === nodes.length && list.every((s, i) => nodes[i] && nodes[i].name === s.name);
    if (!same) {
      rebuildNodes(list);
      return;
    }
    list.forEach((s, i) => {
      const n = nodes[i];
      n.up = s.up;
      n.millis = s.millis;
      const mat = n.sphere.material as THREE.MeshStandardMaterial;
      const gmat = n.glow.material as THREE.MeshBasicMaterial;
      if (s.up) {
        mat.color.set(0xf4f1ea);
        mat.emissive.copy(OK);
        mat.emissiveIntensity = 0.5;
        gmat.color.copy(OK);
      } else {
        mat.color.set(0x7a3b36);
        mat.emissive.copy(DANGER);
        mat.emissiveIntensity = 0.25;
        gmat.color.copy(DANGER);
      }
    });
  }

  function spawnPacket() {
    if (!scene || !core || nodes.length === 0) return;
    // Pilih node hidup acak; jika tidak ada, jangan spawn (jujur: tak ada aktivitas).
    const live = nodes.filter((n) => n.up);
    if (live.length === 0) return;
    const target = live[Math.floor(Math.random() * live.length)];

    const mesh = new THREE.Mesh(
      new THREE.SphereGeometry(0.09, 10, 10),
      new THREE.MeshBasicMaterial({ color: OK })
    );
    scene.add(mesh);
    packets.push({
      mesh,
      from: new THREE.Vector3(0, 0, 0),
      to: target.group.position.clone(),
      t: 0,
      // Kecepatan mengikuti latensi nyata (ms): makin lambat, makin pelan.
      speed: 0.9 / Math.max(0.4, target.millis / 1000)
    });
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;

    // Orbit kamera lembut (tanpa klik). Perlahan mengelilingi inti.
    const orbitR = 8;
    const ang = now * 0.06;
    camera.position.set(Math.sin(ang) * orbitR, 5.5, Math.cos(ang) * orbitR);
    camera.lookAt(0, 0, 0);

    // Inti berdenyut mengikuti load (metrik nyata).
    if (core && coreGlow) {
      const load = host?.load1 ?? 0;
      const pulse = 1 + Math.sin(now * (1.2 + load)) * 0.06;
      core.scale.setScalar(pulse);
      const glowMat = coreGlow.material as THREE.MeshBasicMaterial;
      glowMat.opacity = 0.1 + Math.min(0.25, load * 0.08);
      coreGlow.scale.setScalar(1 + Math.min(0.5, load * 0.08));
    }
    // Wireframe inti berputar pelan (ciri "instrumen").
    if (coreWire) {
      coreWire.rotation.y = now * 0.15;
      coreWire.rotation.x = now * 0.05;
    }

    // Node hidup berdenyut lembut.
    for (const n of nodes) {
      const s = n.up ? 1 + Math.sin(now * 2 + n.angle * 3) * 0.05 : 0.92;
      n.sphere.scale.setScalar(s);
    }

    // Paket bergerak; jika ada berarti aktivitas health nyata.
    if (Math.random() < 0.06) spawnPacket();
    for (let i = packets.length - 1; i >= 0; i--) {
      const p = packets[i];
      p.t += p.speed * 0.016;
      if (p.t >= 1) {
        scene.remove(p.mesh);
        p.mesh.geometry.dispose();
        (p.mesh.material as THREE.Material).dispose();
        packets.splice(i, 1);
        continue;
      }
      p.mesh.position.lerpVectors(p.from, p.to, p.t);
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
    syncNodes(services);
    resize();

    if (!reduced) {
      running = true;
      animate();
    } else if (renderer && scene && camera) {
      // Sekali render statis (tanpa composer agar tak perlu bloom pada frame diam).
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
    if (scene) syncNodes(list);
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    if (scene) {
      scene.traverse((o: THREE.Object3D) => {
        const m = o as THREE.Mesh;
        if (m.geometry) m.geometry.dispose();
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
    background: radial-gradient(circle at 50% 40%, var(--surface-2), var(--canvas));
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
