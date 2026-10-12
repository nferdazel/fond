<script lang="ts">
  /**
   * Peta operasi 3D (Three.js) — "reactive network graph".
   *
   * Node (layanan) tersebar di grid organik (bukan orbit). Data menggerakkan:
   *  - ukuran + denyut node mengikuti latensi & health
   *  - aliran titik sepanjang edge (kecepatan = latensi; mati saat down)
   *  - warna: hijau hidup, merah mati
   * Kamera diam (breathing halus), bukan orbit.
   *
   * Kualitas: IBL (RoomEnvironment), material metalik, kontak shadow, bloom,
   * background mengikuti tema kanvas (bukan hitam).
   *
   * Aksesibilitas: canvas aria-hidden; data yang sama ada sebagai teks di DOM.
   */
  import { onMount, onDestroy } from 'svelte';
  import * as THREE from 'three';
  import type { HostMetrics, ServiceHealth } from '$lib/types';
  import { t } from '$lib/i18n.svelte';

  let { services = [], host = null }: { services: ServiceHealth[]; host: HostMetrics | null } =
    $props();

  let canvasEl: HTMLCanvasElement | undefined = $state();
  let reduced = $state(false);
  let sceneError = $state('');

  let renderer: THREE.WebGLRenderer | null = null;
  let scene: THREE.Scene | null = null;
  let camera: THREE.PerspectiveCamera | null = null;
  let pmrem: THREE.PMREMGenerator | null = null;
  let envRT: THREE.WebGLRenderTarget | null = null;
  let core: THREE.Mesh | null = null;
  let raf = 0;
  let running = false;

  type GraphNode = {
    name: string;
    group: THREE.Group;
    body: THREE.Mesh;
    edgeLines: THREE.Line[]; // garis ke node lain
    flows: { mesh: THREE.Mesh; a: THREE.Vector3; b: THREE.Vector3; phase: number }[];
    basePos: THREE.Vector3;
    up: boolean;
    millis: number;
  };
  let gNodes: GraphNode[] = [];
  let links: THREE.Line[] = [];

  /** Baca token CSS agar scene konsisten dengan tema (light/dark). */
  function cssColor(name: string, fallback: string): THREE.Color {
    if (typeof document === 'undefined') return new THREE.Color(fallback);
    const v = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
    return new THREE.Color(v || fallback);
  }

  // Warna status/aksen dari token (bukan hardcode) — dievaluasi ulang saat build.
  let OK = new THREE.Color('#1f7a4d');
  let ACCENT = new THREE.Color('#b23a1a');
  let DANGER = new THREE.Color('#a5271f');

  function refreshColors() {
    OK = cssColor('--ok', '#1f7a4d');
    ACCENT = cssColor('--accent', '#b23a1a');
    DANGER = cssColor('--danger', '#a5271f');
  }

  function themeColors() {
    const dark =
      typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark';
    return {
      dark,
      bg: cssColor('--canvas', dark ? '#141311' : '#f4f1ea')
    };
  }

  function buildScene() {
    if (!canvasEl) return;
    refreshColors();
    const { dark, bg } = themeColors();
    scene = new THREE.Scene();
    // Background solid mengikuti tema.
    scene.background = bg;
    scene.fog = new THREE.Fog(bg.getHex(), 16, 40);

    const w = canvasEl.clientWidth || 600;
    const h = canvasEl.clientHeight || 360;

    // Kamera sinematik: sudut rendah, lebih dekat (inti jadi hero).
    camera = new THREE.PerspectiveCamera(34, w / h, 0.1, 200);
    camera.position.set(0, 5.2, 12);
    camera.lookAt(0, 1.0, 0);

    renderer = new THREE.WebGLRenderer({ canvas: canvasEl, antialias: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(w, h, false);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.1;

    // Environment (IBL) dibuat manual dari gradient: aman lintas versi Three,
    // tanpa bergantung API RoomEnvironment.
    const envScene = new THREE.Scene();
    {
      const { dark } = themeColors();
      const top = new THREE.Color(dark ? 0x3a3730 : 0xffffff);
      const bottom = new THREE.Color(dark ? 0x14120f : 0xd8d2c4);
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

    // Cahaya dramatis: key (shadow) + fill + rim aksen + titik fokus.
    const key = new THREE.DirectionalLight(0xffffff, 1.7);
    key.position.set(6, 12, 8);
    key.castShadow = true;
    key.shadow.mapSize.set(1024, 1024);
    key.shadow.camera.near = 1;
    key.shadow.camera.far = 40;
    key.shadow.camera.left = -12;
    key.shadow.camera.right = 12;
    key.shadow.camera.top = 12;
    key.shadow.camera.bottom = -12;
    key.shadow.bias = -0.0005;
    scene.add(key);
    scene.add(new THREE.AmbientLight(0xffffff, 0.3));
    const rim = new THREE.PointLight(ACCENT.getHex(), 3, 30);
    rim.position.set(0, 4, -4);
    scene.add(rim);

    // Inti host: HERO — kubus server lebih besar + halo glow berlapis (manual).
    core = new THREE.Mesh(
      new THREE.BoxGeometry(1.15, 0.9, 0.9),
      new THREE.MeshStandardMaterial({
        color: 0x14120f,
        metalness: 0.85,
        roughness: 0.22,
        emissive: new THREE.Color(ACCENT),
        emissiveIntensity: 0.85
      })
    );
    core.position.y = 0.55;
    core.castShadow = true;
    scene.add(core);
    const coreEdges = new THREE.LineSegments(
      new THREE.EdgesGeometry(new THREE.BoxGeometry(1.17, 0.92, 0.92)),
      new THREE.LineBasicMaterial({ color: ACCENT, transparent: true, opacity: 0.9 })
    );
    coreEdges.position.copy(core.position);
    scene.add(coreEdges);

    // Halo glow berlapis (efek "menyala" tanpa post-processing).
    for (let k = 0; k < 3; k++) {
      const halo = new THREE.Mesh(
        new THREE.BoxGeometry(1.35 + k * 0.35, 1.1 + k * 0.35, 1.1 + k * 0.35),
        new THREE.MeshBasicMaterial({
          color: ACCENT,
          transparent: true,
          opacity: 0.09 - k * 0.025,
          side: THREE.BackSide
        })
      );
      halo.position.copy(core.position);
      scene.add(halo);
    }

    // Lantai: grid + penerima bayangan (memberi RUANG, bukan melayang).
    const gridFloor = new THREE.GridHelper(
      34,
      34,
      dark ? 0x302c25 : 0xcfc8b8,
      dark ? 0x24211a : 0xded8ca
    );
    gridFloor.position.y = 0.001;
    scene.add(gridFloor);
    const floor = new THREE.Mesh(
      new THREE.PlaneGeometry(80, 80),
      new THREE.ShadowMaterial({ opacity: 0.22 })
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.y = 0;
    floor.receiveShadow = true;
    scene.add(floor);

    // Partikel debu halus (atmosfer).
    const pc = 220;
    const arr = new Float32Array(pc * 3);
    for (let i = 0; i < pc; i++) {
      arr[i * 3] = (Math.random() - 0.5) * 36;
      arr[i * 3 + 1] = Math.random() * 10;
      arr[i * 3 + 2] = (Math.random() - 0.5) * 36;
    }
    const pg = new THREE.BufferGeometry();
    pg.setAttribute('position', new THREE.BufferAttribute(arr, 3));
    scene.add(
      new THREE.Points(
        pg,
        new THREE.PointsMaterial({
          color: dark ? 0x8a857a : 0x9a9285,
          size: 0.045,
          transparent: true,
          opacity: 0.5
        })
      )
    );
  }

  function makeLabel(text: string, color = '#e8e4da'): THREE.Sprite {
    const pad = 10;
    const fs = 46;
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
    c2.fillStyle = 'rgba(0,0,0,0.5)';
    c2.fillText(text, pad + 2, h / 2 + 2);
    c2.fillStyle = color;
    c2.fillText(text, pad, h / 2);
    const tex = new THREE.CanvasTexture(cv);
    tex.colorSpace = THREE.SRGBColorSpace;
    const sprite = new THREE.Sprite(
      new THREE.SpriteMaterial({ map: tex, transparent: true, depthWrite: false })
    );
    sprite.scale.set(w * 0.005, h * 0.005, 1);
    return sprite;
  }

  /** Posisi deterministik dari nama (stabil antar render). */
  function posFor(name: string, i: number, n: number): THREE.Vector3 {
    // Sebar merata pada elips (lebar > dalam) agar semua node terlihat dari
    // kamera depan dan tidak ada yang persis di belakang inti.
    const count = Math.max(1, n);
    // Hindari sudut yang tepat menutupi inti (dekat 90° di belakang): mulai
    // dari sudut menyamping, putar merata.
    const a = (i / count) * Math.PI * 2 + 0.6;
    const rx = 5.2; // lebar (x)
    const rz = 3.4; // dalam (z) lebih sempit -> tak ada yang jauh di belakang
    // ketinggian kecil bervariasi agar tidak satu bidang datar
    const y = 0;
    void name;
    return new THREE.Vector3(Math.cos(a) * rx, y, Math.sin(a) * rz);
  }

  function clearGraph() {
    if (!scene) return;
    for (const n of gNodes) {
      scene.remove(n.group);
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
      for (const f of n.flows) {
        scene.remove(f.mesh);
        f.mesh.geometry.dispose();
        (f.mesh.material as THREE.Material).dispose();
      }
    }
    for (const l of links) {
      scene.remove(l);
      l.geometry.dispose();
      (l.material as THREE.Material).dispose();
    }
    gNodes = [];
    links = [];
  }

  function buildGraph(list: ServiceHealth[]) {
    if (!scene) return;
    clearGraph();
    const n = list.length;

    list.forEach((s, i) => {
      const pos = posFor(s.name, i, n);
      const color = s.up ? OK : DANGER;

      const group = new THREE.Group();
      group.position.copy(pos);

      const h = 0.7;
      const body = new THREE.Mesh(
        new THREE.BoxGeometry(0.42, h, 0.38),
        new THREE.MeshStandardMaterial({
          color: 0x1a1815,
          metalness: 0.9,
          roughness: 0.25,
          emissive: color,
          emissiveIntensity: s.up ? 0.35 : 0.2
        })
      );
      body.position.y = h / 2;
      body.castShadow = true;
      group.add(body);

      const edges = new THREE.LineSegments(
        new THREE.EdgesGeometry(new THREE.BoxGeometry(0.43, h, 0.39)),
        new THREE.LineBasicMaterial({ color, transparent: true, opacity: s.up ? 0.8 : 0.4 })
      );
      edges.position.y = h / 2;
      group.add(edges);

      // Lampu unit (berkedip = aktivitas).
      for (let u = 0; u < 3; u++) {
        const slot = new THREE.Mesh(
          new THREE.BoxGeometry(0.26, 0.045, 0.02),
          new THREE.MeshBasicMaterial({ color, transparent: true, opacity: s.up ? 0.9 : 0.35 })
        );
        slot.position.set(0, 0.18 + u * 0.2, 0.2);
        group.add(slot);
      }

      // Halo glow node (efek menyala, tanpa post-processing).
      const halo = new THREE.Mesh(
        new THREE.BoxGeometry(0.72, h + 0.35, 0.68),
        new THREE.MeshBasicMaterial({
          color,
          transparent: true,
          opacity: s.up ? 0.12 : 0.06,
          side: THREE.BackSide
        })
      );
      halo.position.y = h / 2;
      group.add(halo);

      const label = makeLabel(s.name, s.up ? '#eae6dc' : '#f2b7ae');
      label.position.set(0, h + 0.3, 0);
      group.add(label);

      scene!.add(group);
      gNodes.push({
        name: s.name,
        group,
        body,
        edgeLines: [],
        flows: [],
        basePos: pos.clone(),
        up: s.up,
        millis: s.millis
      });
    });

    // Edge: dari inti (0,0,0) ke tiap node + aliran.
    for (const gn of gNodes) {
      const color = gn.up ? OK : DANGER;
      const a = new THREE.Vector3(0, 0.5, 0);
      const b = gn.basePos.clone().setY(0.35);
      const line = new THREE.Line(
        new THREE.BufferGeometry().setFromPoints([a, b]),
        new THREE.LineBasicMaterial({ color, transparent: true, opacity: gn.up ? 0.5 : 0.25 })
      );
      if (scene) scene.add(line);
      links.push(line);

      const count = gn.up ? 3 : 0;
      for (let k = 0; k < count; k++) {
        const flow = new THREE.Mesh(
          new THREE.SphereGeometry(0.055, 8, 8),
          new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.95 })
        );
        if (scene) scene.add(flow);
        gn.flows.push({ mesh: flow, a: a.clone(), b: b.clone(), phase: k / count });
      }
    }
  }

  function syncGraph(list: ServiceHealth[]) {
    const same =
      list.length === gNodes.length && list.every((s, i) => gNodes[i] && gNodes[i].name === s.name);
    if (!same) {
      buildGraph(list);
      return;
    }
    list.forEach((s, i) => {
      const gn = gNodes[i];
      gn.up = s.up;
      gn.millis = s.millis;
      const color = s.up ? OK : DANGER;
      const bmat = gn.body.material as THREE.MeshStandardMaterial;
      bmat.emissive.copy(color);
      bmat.emissiveIntensity = s.up ? 0.35 : 0.2;
      gn.group.traverse((o: THREE.Object3D) => {
        if ((o as THREE.LineSegments).isLineSegments) {
          const lm = (o as THREE.LineSegments).material as THREE.LineBasicMaterial;
          lm.color.copy(color);
          lm.opacity = s.up ? 0.8 : 0.4;
        }
        if ((o as THREE.Mesh).isMesh && o !== gn.body) {
          const m = (o as THREE.Mesh).material as THREE.MeshBasicMaterial;
          if (m && 'color' in m) {
            m.color.copy(color);
            m.opacity = s.up ? 0.9 : 0.35;
          }
        }
      });
    });
    // Warna link + aliran mengikuti status.
    gNodes.forEach((gn, idx) => {
      const color = gn.up ? OK : DANGER;
      const line = links[idx];
      if (line) (line.material as THREE.LineBasicMaterial).color.copy(color);
      for (const f of gn.flows) (f.mesh.material as THREE.MeshBasicMaterial).color.copy(color);
      // tampilkan/sembunyikan aliran sesuai status
      for (const f of gn.flows) f.mesh.visible = gn.up;
    });
  }

  function animate() {
    if (!running || !renderer || !scene || !camera) return;
    raf = requestAnimationFrame(animate);
    const now = performance.now() / 1000;

    // Kamera diam dengan "breathing" halus (bukan orbit).
    const breathe = Math.sin(now * 0.25) * 0.35;
    camera.position.set(Math.sin(now * 0.08) * 1.5, 5.2 + breathe, 12 + Math.cos(now * 0.08) * 0.8);
    camera.lookAt(0, 1.0, 0);

    // Inti berdenyut mengikuti load.
    if (core) {
      const load = host?.load1 ?? 0;
      core.scale.setScalar(1 + Math.sin(now * (1.1 + load)) * 0.04);
      (core.material as THREE.MeshStandardMaterial).emissiveIntensity =
        0.4 + Math.min(0.5, load * 0.12);
    }

    // Node: denyut + tinggi mengikuti latensi (makin lambat, makin "berat").
    for (const gn of gNodes) {
      const latency = gn.millis || 200;
      // denyut halus saat hidup
      const pulse = gn.up ? 1 + Math.sin(now * 2 + gn.basePos.x) * 0.05 : 1;
      gn.body.scale.set(pulse, 1, pulse);
      // tinggi mengikuti latensi (dinormalisasi, dibatasi)
      const hScale = gn.up ? 0.75 + Math.min(0.7, latency / 600) : 0.6;
      gn.body.scale.y = hScale;

      // aliran sepanjang edge
      for (const f of gn.flows) {
        const speed = 0.35 / Math.max(0.3, latency / 300);
        const t = (now * speed + f.phase) % 1;
        f.mesh.position.lerpVectors(f.a, f.b, t);
        (f.mesh.material as THREE.MeshBasicMaterial).opacity = 0.9 * (1 - Math.abs(t - 0.5) * 0.5);
      }
    }

    renderer.render(scene, camera);
  }

  function resize() {
    if (!canvasEl || !renderer || !camera) return;
    const host = canvasEl.parentElement as HTMLElement | null;
    const w = host?.clientWidth || canvasEl.clientWidth;
    const h = host?.clientHeight || canvasEl.clientHeight;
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
      syncGraph(services);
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
    // Ukur ulang saat ukuran elemen berubah (layout belum settle saat mount).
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

    // Ikut tema: perbarui background bila tema berubah.
    const themeObs = new MutationObserver(() => {
      if (scene) {
        refreshColors();
        const { bg } = themeColors();
        scene.background = bg;
        (scene.fog as THREE.Fog).color.copy(bg);
        // Warna node/edge bergantung token -> bangun ulang agar ikut tema.
        buildGraph(services);
      }
    });
    themeObs.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme']
    });

    return () => {
      window.removeEventListener('resize', onWindowResize);
      document.removeEventListener('visibilitychange', onVis);
      ro.disconnect();
      themeObs.disconnect();
    };
  });

  $effect(() => {
    const list = services;
    if (scene) syncGraph(list);
  });

  onDestroy(() => {
    running = false;
    cancelAnimationFrame(raf);
    clearGraph();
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
    renderer?.dispose();
  });
</script>

<div class="scene">
  <canvas bind:this={canvasEl} aria-hidden="true"></canvas>
  {#if sceneError}
    <p class="scene-error">{t('scene.error')}: {sceneError}</p>
  {/if}
</div>

<style>
  .scene {
    position: relative;
    width: 100%;
    aspect-ratio: 21 / 9;
    max-height: 38vh;
    background: var(--canvas);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    overflow: hidden;
  }
  canvas {
    position: absolute;
    inset: 0;
    display: block;
    width: 100%;
    height: 100%;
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
