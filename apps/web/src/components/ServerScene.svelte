<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — gaya "holographic instrument".
   * Struktur: inti host di tengah, layanan mengorbit, pipa + aliran data.
   *
   * Kualitas visual (biang "basic" diperbaiki):
   *  - IBL: environment map prosedural (gradient) -> permukaan memantul.
   *  - Material metalik/emissive (bukan plastik).
   *  - Kontak shadow (kedalaman).
   *  - Ring berputar mengelilingi tiap node (= aktivitas).
   *  - Kamera 50mm, sudut rendah, orbit lembut.
   * Background mengikuti tema kanvas (bukan hitam).
   *
   * Aksesibilitas: canvas aria-hidden; data yang sama ada sebagai teks di DOM.
   */
  import { onMount, onDestroy } from 'svelte';
  import * as THREE from 'three';
  import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
  import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
  import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
  import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
  import type { HostMetrics, ServiceHealth } from '$lib/types';

  let { services = [], host = null }: { services: ServiceHealth[]; host: HostMetrics | null } =
    $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let reduced = $state(false);

  let renderer: THREE.WebGLRenderer | null = null;
  let composer: EffectComposer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let pmrem: THREE.PMREMGenerator | null = null;
  let envRT: THREE.WebGLRenderTarget | null = null;
  let core: THREE.Mesh | null = null;
  let coreHalo: THREE.Mesh | null = null;
  let shadowPlane: THREE.Mesh | null = null;
  let raf = 0;
  let running = false;

  type Node3D = {
    name: string;
    group: THREE.Group;
    sphere: THREE.Mesh;
    ring: THREE.Mesh;
    glow: THREE.Mesh;
    pipe: THREE.Mesh;
    flow: THREE.Mesh;
    dir: THREE.Vector3;
    angle: number;
    up: boolean;
    millis: number;
  };
  let nodes: Node3D[] = [];

  const OK = new THREE.Color('#4fbf8a');
  const ACCENT = new THREE.Color('#b23a1a');
  const DANGER = new THREE.Color('#d9534a');

  const R = 3.8; // radius orbit

  function themeIsDark(): boolean {
    return (
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark'
    );
  }

  function buildScene() {
    if (!canvasEl) return;
    const dark = themeIsDark();
    scene = new THREE.Scene();
    scene.background = null;

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    // Kamera 50mm, sudut rendah (megah).
    camera = new THREE.PerspectiveCamera(38, w / h, 0.1, 200);
    camera.position.set(0, 4.2, 9.5);
    camera.lookAt(0, 0.4, 0);

    renderer = new THREE.WebGLRenderer({ canvas: canvasEl, antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(w, h, false);
    renderer.setClearColor(0x000000, 0);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.05;

    // IBL dari RoomEnvironment (prosedural, tanpa file) -> material "hidup".
    pmrem = new THREE.PMREMGenerator(renderer);
    envRT = pmrem.fromScene(new RoomEnvironment(), 0.04);
    scene.environment = envRT.texture;

    // Bloom halus.
    composer = new EffectComposer(renderer);
    composer.addPass(new RenderPass(scene, camera));
    composer.addPass(new UnrealBloomPass(new THREE.Vector2(w, h), 0.6, 0.85, 0.82));
    composer.setSize(w, h);

    // Cahaya: key (shadow) + fill + rim warna aksen.
    const key = new THREE.DirectionalLight(0xffffff, 1.6);
    key.position.set(6, 10, 7);
    key.castShadow = true;
    key.shadow.mapSize.set(1024, 1024);
    key.shadow.camera.near = 1;
    key.shadow.camera.far = 30;
    key.shadow.camera.left = -8;
    key.shadow.camera.right = 8;
    key.shadow.camera.top = 8;
    key.shadow.camera.bottom = -8;
    key.shadow.bias = -0.0005;
    scene.add(key);

    const fill = new THREE.DirectionalLight(dark ? 0x8899bb : 0xffffff, 0.5);
    fill.position.set(-6, 4, -5);
    scene.add(fill);

    const rim = new THREE.PointLight(ACCENT.getHex(), 2.2, 20);
    rim.position.set(0, 1.5, -2);
    scene.add(rim);

    scene.add(new THREE.AmbientLight(0xffffff, 0.25));

    // Inti host: KUBUS server (bukan bola) + panel menyala + halo.
    core = new THREE.Mesh(
      new THREE.BoxGeometry(1.5, 1.1, 1.1),
      new THREE.MeshStandardMaterial({
        color: 0x1a1815,
        metalness: 0.9,
        roughness: 0.25,
        emissive: new THREE.Color(0x241410),
        emissiveIntensity: 0.5
      })
    );
    core.castShadow = true;
    scene.add(core);

    // Garis tepi inti (menandai "instrumen").
    const coreEdges = new THREE.LineSegments(
      new THREE.EdgesGeometry(new THREE.BoxGeometry(1.52, 1.12, 1.12)),
      new THREE.LineBasicMaterial({ color: ACCENT, transparent: true, opacity: 0.6 })
    );
    scene.add(coreEdges);

    // Panel garis menyala di depan inti (unit server).
    for (let u = 0; u < 4; u++) {
      const panel = new THREE.Mesh(
        new THREE.BoxGeometry(1.1, 0.06, 0.02),
        new THREE.MeshBasicMaterial({ color: OK, transparent: true, opacity: 0.8 })
      );
      panel.position.set(0, -0.36 + u * 0.24, 0.56);
      scene.add(panel);
    }

    coreHalo = new THREE.Mesh(
      new THREE.BoxGeometry(2.1, 1.7, 1.7),
      new THREE.MeshBasicMaterial({
        color: ACCENT,
        transparent: true,
        opacity: 0.1,
        side: THREE.BackSide
      })
    );
    scene.add(coreHalo);

    // Lantai penerima bayangan (tak terlihat, hanya menangkap shadow).
    shadowPlane = new THREE.Mesh(
      new THREE.PlaneGeometry(40, 40),
      new THREE.ShadowMaterial({ opacity: 0.28 })
    );
    shadowPlane.rotation.x = -Math.PI / 2;
    shadowPlane.position.y = -1.6;
    shadowPlane.receiveShadow = true;
    scene.add(shadowPlane);
  }

  function makeLabel(text: string, color = '#e8e4da'): THREE.Sprite {
    const pad = 10;
    const fs = 48;
    const cv = document.createElement('canvas');
    const ctx = cv.getContext('2d')!;
    ctx.font = `600 ${fs}px system-ui, sans-serif`;
    const w = Math.ceil(ctx.measureText(text).width) + pad * 2;
    const h = fs + pad * 2;
    cv.width = w;
    cv.height = h;
    const c2 = cv.getContext('2d')!;
    c2.font = `600 ${fs}px system-ui, sans-serif`;
    c2.textBaseline = 'middle';
    c2.fillStyle = 'rgba(0,0,0,0.45)';
    c2.fillText(text, pad + 2, h / 2 + 2);
    c2.fillStyle = color;
    c2.fillText(text, pad, h / 2);
    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    const mat = new THREE.SpriteMaterial({ map: tex, transparent: true, depthWrite: false });
    const sprite = new THREE.Sprite(mat);
    const scale = 0.0052;
    sprite.scale.set(w * scale, h * scale, 1);
    return sprite;
  }

  function rebuildNodes(list: ServiceHealth[]) {
    if (!scene) return;
    for (const n of nodes) {
      scene.remove(n.group);
      scene.remove(n.pipe);
      scene.remove(n.flow);
      n.group.traverse((o: THREE.Object3D) => {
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
      n.pipe.geometry.dispose();
      (n.pipe.material as THREE.Material).dispose();
      n.flow.geometry.dispose();
      (n.flow.material as THREE.Material).dispose();
    }
    nodes = [];

    const count = Math.max(1, list.length);
    list.forEach((s, i) => {
      const angle = (i / count) * Math.PI * 2;
      const pos = new THREE.Vector3(Math.cos(angle) * R, 0, Math.sin(angle) * R);
      const color = s.up ? OK : DANGER;

      const group = new THREE.Group();
      group.position.copy(pos);

      // Node: TOWER server (balok tinggi ramping) + unit lampu menyala.
      const towerH = 0.95;
      const sphere = new THREE.Mesh(
        new THREE.BoxGeometry(0.46, towerH, 0.42),
        new THREE.MeshStandardMaterial({
          color: 0x1a1815,
          metalness: 0.9,
          roughness: 0.25,
          emissive: color,
          emissiveIntensity: s.up ? 0.35 : 0.2
        })
      );
      sphere.position.y = towerH / 2 - 0.3;
      sphere.castShadow = true;
      group.add(sphere);

      // Garis tepi tower.
      const edges = new THREE.LineSegments(
        new THREE.EdgesGeometry(new THREE.BoxGeometry(0.47, towerH, 0.43)),
        new THREE.LineBasicMaterial({ color, transparent: true, opacity: s.up ? 0.8 : 0.4 })
      );
      edges.position.copy(sphere.position);
      group.add(edges);

      // Unit lampu di depan tower (berkedip = aktivitas).
      for (let u = 0; u < 4; u++) {
        const slot = new THREE.Mesh(
          new THREE.BoxGeometry(0.3, 0.05, 0.02),
          new THREE.MeshBasicMaterial({ color, transparent: true, opacity: s.up ? 0.9 : 0.35 })
        );
        slot.position.set(0, -0.24 + u * 0.22, 0.22);
        group.add(slot);
      }

      // Ring mengelilingi node (= aktivitas).
      const ring = new THREE.Mesh(
        new THREE.TorusGeometry(0.62, 0.012, 8, 48),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: s.up ? 0.85 : 0.4 })
      );
      ring.rotation.x = Math.PI / 2.4;
      group.add(ring);

      const glow = new THREE.Mesh(
        new THREE.SphereGeometry(0.62, 24, 24),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.07 })
      );
      glow.position.y = 0.1;
      group.add(glow);

      const label = makeLabel(s.name, s.up ? '#eae6dc' : '#f2b7ae');
      label.position.set(0, 0.95, 0);
      group.add(label);

      scene!.add(group);

      // Pipa inti->node + titik aliran.
      const len = pos.length();
      const pipe = new THREE.Mesh(
        new THREE.CylinderGeometry(0.022, 0.022, len, 8),
        new THREE.MeshStandardMaterial({
          color: 0x2b2822,
          metalness: 0.8,
          roughness: 0.4,
          transparent: true,
          opacity: 0.7
        })
      );
      pipe.position.copy(pos.clone().multiplyScalar(0.5));
      pipe.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), pos.clone().normalize());
      scene!.add(pipe);

      const flow = new THREE.Mesh(
        new THREE.SphereGeometry(0.05, 10, 10),
        new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.95 })
      );
      flow.position.copy(pos);
      scene!.add(flow);

      nodes.push({
        name: s.name,
        group,
        sphere,
        ring,
        glow,
        pipe,
        flow,
        dir: pos.clone().normalize(),
        angle,
        up: s.up,
        millis: s.millis
      });
    });
  }

  function syncNodes(list: ServiceHealth[]) {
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
      const color = s.up ? OK : DANGER;

      const smat = n.sphere.material as THREE.MeshStandardMaterial;
      smat.emissive.copy(color);
      smat.emissiveIntensity = s.up ? 0.35 : 0.2;

      const rmat = n.ring.material as THREE.MeshBasicMaterial;
      rmat.color.copy(color);
      rmat.opacity = s.up ? 0.85 : 0.4;
      (n.glow.material as THREE.MeshBasicMaterial).color.copy(color);

      // Update edges + unit lampu (anak group) ke warna status.
      n.group.traverse((o: THREE.Object3D) => {
        if ((o as THREE.LineSegments).isLineSegments) {
          const lm = (o as THREE.LineSegments).material as THREE.LineBasicMaterial;
          lm.color.copy(color);
          lm.opacity = s.up ? 0.8 : 0.4;
        }
        if ((o as THREE.Mesh).isMesh && (o as THREE.Mesh) !== n.sphere) {
          const m = (o as THREE.Mesh).material as THREE.MeshBasicMaterial;
          if (m && 'color' in m && (o as THREE.Mesh).geometry.type === 'BoxGeometry') {
            const geo = (o as THREE.Mesh).geometry as THREE.BoxGeometry;
            const p = geo.parameters as { height: number };
            if (p.height <= 0.06) {
              m.color.copy(color);
              m.opacity = s.up ? 0.9 : 0.35;
            }
          }
        }
      });
    });
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;

    // Orbit kamera lembut, sudut rendah.
    const ang = now * 0.05;
    camera.position.set(Math.sin(ang) * 9.2, 4.2, Math.cos(ang) * 9.2);
    camera.lookAt(0, 0.4, 0);

    // Inti berdenyut mengikuti load.
    if (core && coreHalo) {
      const load = host?.load1 ?? 0;
      core.scale.setScalar(1 + Math.sin(now * (1.1 + load)) * 0.05);
      (coreHalo.material as THREE.MeshBasicMaterial).opacity =
        0.1 + Math.min(0.25, load * 0.08);
      coreHalo.scale.setScalar(1 + Math.min(0.4, load * 0.07));
    }

    for (const n of nodes) {
      // Ring berputar = aktivitas (lebih cepat bila latensi tinggi).
      const spin = n.up ? 0.6 / Math.max(0.3, n.millis / 200) : 0.1;
      n.ring.rotation.z += spin * 0.02;
      n.ring.rotation.y += spin * 0.01;

      // denyut node hidup
      const s = n.up ? 1 + Math.sin(now * 2 + n.angle * 3) * 0.04 : 1;
      n.sphere.scale.setScalar(s);

      // aliran data di pipa (hanya saat hidup)
      if (n.up) {
        const speed = 0.45 / Math.max(0.3, n.millis / 250);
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
      if (composer) composer.render();
      else renderer.render(scene, camera);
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

  $effect(() => {
    const list = services;
    if (scene) syncNodes(list);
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
    envRT?.dispose();
    pmrem?.dispose();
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
    background: radial-gradient(circle at 50% 35%, var(--surface-2), var(--canvas));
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
