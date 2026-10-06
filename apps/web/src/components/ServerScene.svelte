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
    box: THREE.Mesh;
    edge: THREE.LineSegments;
    glow: THREE.Mesh;
    pipe: THREE.Mesh;
    flow: THREE.Mesh;
    dir: THREE.Vector3;
    angle: number;
    up: boolean;
    millis: number;
  };
  let nodes: Node3D[] = [];

  const OK = new THREE.Color('#1f7a4d');
  const ACCENT = new THREE.Color('#b23a1a');
  const DANGER = new THREE.Color('#a5271f');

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

    // Lantai sampler + refleksi samar (plane metalik, terima cahaya).
    const floor = new THREE.Mesh(
      new THREE.PlaneGeometry(40, 40),
      new THREE.MeshStandardMaterial({
        color: 0x14120f,
        roughness: 0.35,
        metalness: 0.85,
        transparent: true,
        opacity: 0.9
      })
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.y = -1.62;
    scene.add(floor);

    const grid = new THREE.GridHelper(16, 16, 0x2e2b26, 0x211e18);
    grid.position.y = -1.6;
    scene.add(grid);

    // Partikel latar (kedalaman ruang).
    const pcount = 350;
    const pos = new Float32Array(pcount * 3);
    for (let i = 0; i < pcount; i++) {
      pos[i * 3] = (Math.random() - 0.5) * 40;
      pos[i * 3 + 1] = Math.random() * 14 - 2;
      pos[i * 3 + 2] = (Math.random() - 0.5) * 40;
    }
    const pgeo = new THREE.BufferGeometry();
    pgeo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    const particles = new THREE.Points(
      pgeo,
      new THREE.PointsMaterial({ color: 0x8a857a, size: 0.05, transparent: true, opacity: 0.5 })
    );
    scene.add(particles);
  }

  function rebuildNodes(list: ServiceHealth[]) {
    if (!scene) return;
    // Hapus node + pipa lama (cegah kebocoran saat rebuild).
    for (const n of nodes) {
      scene.remove(n.group);
      scene.remove(n.pipe);
      scene.remove(n.flow);
      n.box.geometry.dispose();
      (n.box.material as THREE.Material).dispose();
      n.edge.geometry.dispose();
      (n.edge.material as THREE.Material).dispose();
      n.glow.geometry.dispose();
      (n.glow.material as THREE.Material).dispose();
      n.pipe.geometry.dispose();
      (n.pipe.material as THREE.Material).dispose();
      n.flow.geometry.dispose();
      (n.flow.material as THREE.Material).dispose();
    }
    nodes = [];

    const count = Math.max(1, list.length);
    list.forEach((s, i) => {
      const angle = (i / count) * Math.PI * 2;
      const radius = 3.6;
      const pos = new THREE.Vector3(Math.cos(angle) * radius, 0, Math.sin(angle) * radius);
      const color = s.up ? OK : DANGER;

      const group = new THREE.Group();
      group.position.copy(pos);

      // Node = KUBUS berlapis + garis tepi terang (gaya instrumen).
      const size = 0.7;
      const box = new THREE.Mesh(
        new THREE.BoxGeometry(size, size, size),
        new THREE.MeshStandardMaterial({
          color: s.up ? 0x1c1a17 : 0x3a1f1c,
          emissive: color,
          emissiveIntensity: s.up ? 0.55 : 0.3,
          roughness: 0.3,
          metalness: 0.6
        })
      );
      group.add(box);

      const edge = new THREE.LineSegments(
        new THREE.EdgesGeometry(new THREE.BoxGeometry(size * 1.03, size * 1.03, size * 1.03)),
        new THREE.LineBasicMaterial({ color, transparent: true, opacity: s.up ? 0.9 : 0.5 })
      );
      group.add(edge);

      const glow = new THREE.Mesh(
        new THREE.BoxGeometry(size * 1.6, size * 1.6, size * 1.6),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.06 })
      );
      group.add(glow);

      scene!.add(group);

      // Pipa (cylinder) dari inti (0,0,0) ke node + titik data mengalir.
      const pipeLen = pos.length();
      const pipeGeo = new THREE.CylinderGeometry(0.03, 0.03, pipeLen, 8);
      const pipe = new THREE.Mesh(
        pipeGeo,
        new THREE.MeshBasicMaterial({ color: 0x3a352c, transparent: true, opacity: 0.5 })
      );
      // Posisikan: tengah antara origin & node; arah dari sumbu Y default.
      const mid = pos.clone().multiplyScalar(0.5);
      pipe.position.copy(mid);
      pipe.quaternion.setFromUnitVectors(
        new THREE.Vector3(0, 1, 0),
        pos.clone().normalize()
      );
      scene!.add(pipe);

      const flow = new THREE.Mesh(
        new THREE.SphereGeometry(0.06, 8, 8),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.95 })
      );
      flow.position.copy(pos);
      scene!.add(flow);

      const dir = pos.clone().normalize();
      const node: Node3D = {
        name: s.name,
        group,
        box,
        edge,
        glow,
        pipe,
        flow,
        dir,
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
      const mat = n.box.material as THREE.MeshStandardMaterial;
      const emat = n.edge.material as THREE.LineBasicMaterial;
      const gmat = n.glow.material as THREE.MeshBasicMaterial;
      if (s.up) {
        mat.color.set(0x1c1a17);
        mat.emissive.copy(OK);
        mat.emissiveIntensity = 0.55;
        emat.color.copy(OK);
        gmat.color.copy(OK);
      } else {
        mat.color.set(0x3a1f1c);
        mat.emissive.copy(DANGER);
        mat.emissiveIntensity = 0.3;
        emat.color.copy(DANGER);
        gmat.color.copy(DANGER);
      }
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

    // Node: denyut + aliran data di pipa (hanya bila layanan hidup).
    for (const n of nodes) {
      const s = n.up ? 1 + Math.sin(now * 2 + n.angle * 3) * 0.05 : 1;
      n.box.scale.setScalar(s);
      n.edge.scale.setScalar(s);

      if (n.up) {
        // Titik data bergerak dari inti ke node; kecepatan dari latensi nyata.
        const speed = 0.5 / Math.max(0.3, n.millis / 250);
        const t = (now * speed + n.angle) % 1;
        const len = n.group.position.length();
        n.flow.visible = true;
        n.flow.position.copy(n.dir).multiplyScalar(t * len);
        (n.flow.material as THREE.MeshBasicMaterial).opacity = 0.9 * (1 - Math.abs(t - 0.5) * 0.6);
      } else {
        n.flow.visible = false;
      }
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
