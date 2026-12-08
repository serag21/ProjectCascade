#!/usr/bin/env node
/* Store art for Lasso a Spark: game icon, store thumbnails, pass and product icons,
   plus a creature lineup sheet used to review the 12 species models.

   Usage:  node tools/store_art/render.js /path/to/three.min.js [outDir] [--only name,name]
           (three@0.160.0 classic build: `npm install three@0.160.0` anywhere, then pass
           node_modules/three/build/three.min.js; Playwright Chromium renders headless.)

   Every creature is built from design/fable/data/models/meadow_creatures.json, the same
   part lists CreatureKit uses in game, with the same colour rules (palette body/accent,
   bodyDark = body 30% toward ink, gold and rainbow mutations). Scenes are ILLUSTRATIONS
   composed from game data, not in-game screenshots: replace thumbnails with Studio
   captures when they exist (docs/GAME1_STORE_KIT.md section 4). Fonts are local
   (Inter Display Black); no downloaded or third-party art. */
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const DATA = path.join(ROOT, 'design', 'fable', 'data');
const J = f => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf8'));
const args = process.argv.slice(2);
const three = args[0];
if (!three || !fs.existsSync(three)) { console.error('pass the path to three.min.js'); process.exit(1); }
const outDir = path.resolve(args[1] && !args[1].startsWith('--') ? args[1] : path.join(ROOT, 'release', 'art'));
const onlyIdx = args.indexOf('--only');
const only = onlyIdx >= 0 ? new Set(args[onlyIdx + 1].split(',')) : null;

const creatures = J('creatures.json').species.map(s => ({ id: s.id, name: s.name, biome: s.biome, palette: s.palette }));
const data = {
  models: J('models/meadow_creatures.json').species,
  creatures,
  arenas: { meadow: J('arenas/meadow.json').palette, canyon: J('arenas/canyon.json').palette, aurora: J('arenas/aurora.json').palette },
};

// name, width, height, final size (downscaled from a 2x render), circle-safe
const SHOTS = [
  ['lineup', 1600, 520],
  ['icon', 512, 512],
  ['thumb_1_lasso', 1920, 1080],
  ['thumb_2_pen', 1920, 1080],
  ['thumb_3_storm', 1920, 1080],
  ['thumb_4_zones', 1920, 1080],
  ['thumb_5_legends', 1920, 1080],
  ['pass_double', 512, 512],
  ['pass_vip', 512, 512],
  ['pass_mega', 512, 512],
  ['pass_swift', 512, 512],
  ['pass_trails', 512, 512],
  ['product_cash_s', 512, 512],
  ['product_cash_m', 512, 512],
  ['product_cash_l', 512, 512],
  ['product_skip_zone', 512, 512],
];

// ---------------------------------------------------------------------------
// Everything below runs inside the page.
function pageLib(data) {
  const T = window.THREE;
  const INK = [27, 36, 64], WHITE = [255, 249, 231], GOLD = [255, 217, 90], BLUSH = [255, 150, 170];
  const lerp = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
  const col = c => new T.Color().setRGB(c[0] / 255, c[1] / 255, c[2] / 255, T.SRGBColorSpace);
  const byId = {}; for (const c of data.creatures) byId[c.id] = c;
  const SPH = new T.SphereGeometry(0.5, 40, 28), BOX = new T.BoxGeometry(1, 1, 1), CYL = new T.CylinderGeometry(0.5, 0.5, 1, 36);
  const mat = (c, o = {}) => new T.MeshStandardMaterial(Object.assign({ color: col(c), roughness: 0.55, metalness: 0 }, o));
  // Same as Roblox Color3.fromHSV.
  const hsv = (h, s, v) => { const i = Math.floor(h * 6), f = h * 6 - i, p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s); const [r, g, b] = [[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][i % 6]; return [r * 255, g * 255, b * 255]; };

  // Same colour rules as CreatureKit.colorOf / mutationColor.
  function colorOf(name, palette, mutation, index) {
    let c;
    if (Array.isArray(name)) c = name;
    else if (name === 'body') c = palette.body;
    else if (name === 'accent') c = palette.accent;
    else if (name === 'bodyDark') c = lerp(palette.body, INK, 0.3);
    else if (name === 'ink') return INK;
    else if (name === 'white') c = WHITE;
    else if (name === 'gold') c = GOLD;
    else if (name === 'blush') c = BLUSH;
    else c = palette.body;
    const tinted = name === 'body' || name === 'bodyDark' || name === 'accent';
    if (mutation === 2 && tinted) c = lerp(c, GOLD, 0.75);
    if (mutation === 3 && tinted) c = hsv((index * 0.13) % 1, 0.55, 1);
    return c;
  }

  function creature(id, o = {}) {
    const def = byId[id], model = data.models[id];
    const g = new T.Group();
    model.parts.forEach((p, i) => {
      const isEye = p.name.startsWith('eye');
      let c = colorOf(p.color, def.palette, o.mutation || 1, i + 1);
      // Same as RarityFx: Secret = inky body + neon edges; Epic+ accents glow.
      const accent = p.color === 'accent', bodyish = p.color === 'body' || p.color === 'bodyDark';
      if (o.void && accent) c = [120, 255, 246]; else if (o.void && bodyish) c = [34, 22, 58];
      const neon = accent && (o.void || o.neon);
      const m = isEye ? mat(c, { roughness: 0.12 }) : mat(c, { emissive: col(c), emissiveIntensity: neon ? 0.9 : (o.glow || 0.08) });
      const geo = p.shape === 'block' ? BOX : p.shape === 'cylinder' ? CYL : SPH;
      const mesh = new T.Mesh(geo, m);
      mesh.scale.set(p.size[0], p.size[1], p.size[2]);
      mesh.position.set(p.pos[0], p.pos[1], p.pos[2]);
      mesh.rotation.set(p.rot[0] * Math.PI / 180, p.rot[1] * Math.PI / 180, p.rot[2] * Math.PI / 180, 'XYZ');
      mesh.castShadow = true;
      g.add(mesh);
    });
    for (const d of model.nearDetail || []) {
      const c = colorOf(d.color, def.palette, 1, 0);
      const mesh = new T.Mesh(SPH, mat(c, { roughness: 0.3 }));
      mesh.scale.set(...d.size); mesh.position.set(...d.pos); g.add(mesh);
    }
    // In-game the creature faces -z; the art cameras look from +z.
    const holder = new T.Group(); g.rotation.y = Math.PI; holder.add(g);
    const s = (o.scale || 1) * 1.3; holder.scale.set(s, s, s);
    if (o.squash) g.scale.set(1 + o.squash, 1 - o.squash, 1 + o.squash);
    return holder;
  }

  // Mirror of Collection.TIERS + RarityFx.layout (feet-rooted). Wraps a creature
  // holder with its rarity effects; the wrapper is positioned/rotated by callers.
  const TIERS = {
    rare: {}, epic: { aura: 1 },
    legendary: { aura: 1, halo: 8, wings: 1, beacon: 1, color: [255, 190, 40] },
    mythic: { aura: 1, halo: 10, wings: 2, orbs: 3, hover: 1.2, beacon: 1, color: [255, 70, 120] },
    secret: { aura: 1, halo: 10, wings: 2, orbs: 5, hover: 0.8, beacon: 1, void: 1, color: [120, 255, 246] },
  };
  TIERS.rare.color = [90, 170, 255]; TIERS.epic.color = [190, 110, 255];
  function rarityFx(holder, tierName, o = {}) {
    const tier = TIERS[tierName] || {};
    const wrap = new T.Group();
    const box = new T.Box3().setFromObject(holder), size = new T.Vector3(); box.getSize(size);
    const h = size.y, w = Math.min(Math.max(size.x, size.z), h * 1.2), t = o.t || 0.6, pose = o.pose ? 1 : 0;
    const base = new T.Group(); base.position.y = (tier.hover || 0) * 1.3; wrap.add(base); base.add(holder);
    const bright = lerp(tier.color || WHITE, [255, 255, 255], 0.35);
    const glowMat = (c, op) => new T.MeshBasicMaterial({ color: col(c), transparent: op < 1, opacity: op, depthWrite: op >= 1 });
    if (tier.aura) {
      const k = 1 + 0.35 * pose, r = w * 0.75 * k;
      const disc = new T.Mesh(new T.CylinderGeometry(r, r, 0.08, 48), glowMat(tier.color, 0.42)); disc.position.y = 0.05; wrap.add(disc);
      const rim = new T.Mesh(new T.TorusGeometry(r, 0.09, 8, 48), glowMat(bright, 0.9)); rim.rotation.x = Math.PI / 2; rim.position.y = 0.08; wrap.add(rim);
    }
    for (let i = 0; i < (tier.halo || 0); i++) {
      const a = t * (0.9 + 2.2 * pose) + i / tier.halo * Math.PI * 2, rad = w * (0.42 + 0.15 * pose);
      const b = new T.Mesh(SPH, glowMat(bright, 1)); const s = Math.min(0.55, Math.max(0.25, w * 0.11)); b.scale.set(s, s, s);
      b.position.set(Math.cos(a) * rad, h + 0.55 * 1.3 + 0.25 * pose, Math.sin(a) * rad); base.add(b);
    }
    if (tier.wings) {
      const spread = 0.3 + 0.35 * pose, beat = 0.2;
      for (const side of [-1, 1]) {
        const wing = new T.Mesh(SPH, glowMat(bright, 0.6));
        const ws = 1 + 0.35 * (tier.wings - 1);
        wing.scale.set(w * 0.4 * ws, h * 0.4 * ws, 0.08);
        wing.position.set(side * w * (0.45 + 0.2 * ws), h * 0.62, -w * 0.12);
        wing.rotation.set(0, side * beat, side * spread, 'XYZ'); base.add(wing);
      }
    }
    for (let i = 0; i < (tier.orbs || 0); i++) {
      const a = -t * 1.6 + i / tier.orbs * Math.PI * 2, rad = w * (0.85 + 0.3 * pose);
      const b = new T.Mesh(SPH, glowMat(bright, 1)); const s = Math.min(0.7, Math.max(0.35, w * 0.16)); b.scale.set(s, s, s);
      b.position.set(Math.cos(a) * rad, h * 0.5 + Math.sin(t * 2.2 + i * 1.3) * h * 0.18, Math.sin(a) * rad); base.add(b);
    }
    if (tier.beacon && o.beacon !== false) {
      const beam = new T.Mesh(new T.CylinderGeometry(0.25, Math.max(0.9, w * 0.4), 70, 24, 1, true), glowMat(bright, 0.22));
      beam.position.y = h + 35; base.add(beam);
    }
    return wrap;
  }

  function renderer(w, h) {
    const r = new T.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true, alpha: true });
    r.setPixelRatio(window.devicePixelRatio); r.setSize(w, h);
    r.shadowMap.enabled = true; r.shadowMap.type = T.PCFSoftShadowMap;
    r.toneMapping = T.ACESFilmicToneMapping; r.toneMappingExposure = 1.05;
    document.getElementById('stage').appendChild(r.domElement);
    return r;
  }
  function gradient(stops, radial) {
    const c = document.createElement('canvas'); c.width = c.height = 512; const x = c.getContext('2d');
    const g = radial ? x.createRadialGradient(256, 230, 10, 256, 256, 380) : x.createLinearGradient(0, 0, 0, 512);
    stops.forEach(([t, s]) => g.addColorStop(t, s)); x.fillStyle = g; x.fillRect(0, 0, 512, 512);
    const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; return t;
  }
  function lights(scene, o = {}) {
    scene.add(new T.HemisphereLight(col(o.sky || [210, 235, 255]), col(o.ground || [120, 200, 140]), o.hemi || 1.6));
    const sun = new T.DirectionalLight(col([255, 246, 225]), o.sun || 2.4);
    sun.position.set(...(o.sunPos || [18, 30, 22])); sun.castShadow = true;
    sun.shadow.mapSize.set(2048, 2048); const sc = sun.shadow.camera; sc.left = sc.bottom = -40; sc.right = sc.top = 40; sc.far = 120;
    sun.shadow.bias = -0.0004; sun.shadow.radius = 6; scene.add(sun);
    return sun;
  }
  function ground(scene, pal, o = {}) {
    const g = new T.Mesh(new T.CircleGeometry(o.r || 90, 96), mat(pal.ground, { roughness: 0.95 }));
    g.rotation.x = -Math.PI / 2; g.receiveShadow = true; scene.add(g);
    // soft speckle of tiny flowers/pebbles
    const rnd = mulberry(o.seed || 7);
    const geo = new T.SphereGeometry(0.18, 8, 6);
    const tints = o.speckle || [pal.accent, pal.accent2, WHITE, pal.groundDark];
    for (let i = 0; i < (o.count || 420); i++) {
      const a = rnd() * Math.PI * 2, d = 4 + rnd() * (o.spread || 60);
      const m = new T.Mesh(geo, mat(tints[i % tints.length]));
      m.position.set(Math.cos(a) * d, 0.08, Math.sin(a) * d - 10); m.scale.y = 0.5; scene.add(m);
    }
    return g;
  }
  function mulberry(a) { return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
  function ribbon(points, o = {}) {
    const curve = new T.CatmullRomCurve3(points.map(p => new T.Vector3(...p)), o.closed !== false, 'centripetal');
    const c = o.color || [255, 120, 190];
    const tube = new T.Mesh(new T.TubeGeometry(curve, 240, o.width || 0.35, 16, o.closed !== false), mat(c, { emissive: col(c), emissiveIntensity: o.glow || 0.9, roughness: 0.3 }));
    tube.castShadow = true;
    const halo = new T.Mesh(new T.TubeGeometry(curve, 240, (o.width || 0.35) * 2.4, 12, o.closed !== false),
      new T.MeshBasicMaterial({ color: col(o.haloColor || [255, 240, 140]), transparent: true, opacity: 0.28, depthWrite: false }));
    const g = new T.Group(); g.add(halo); g.add(tube); return g;
  }
  function ringPoints(cx, cz, rx, rz, y, n = 14, wobble = 0.08, seed = 3) {
    const rnd = mulberry(seed), pts = [];
    for (let i = 0; i < n; i++) { const a = i / n * Math.PI * 2; const k = 1 + (rnd() - 0.5) * wobble; pts.push([cx + Math.cos(a) * rx * k, y + Math.sin(a * 3) * 0.15, cz + Math.sin(a) * rz * k]); }
    return pts;
  }
  function sparkles(scene, n, o = {}) {
    const rnd = mulberry(o.seed || 11);
    const geo = new T.OctahedronGeometry(0.5, 0);
    for (let i = 0; i < n; i++) {
      const c = (o.colors || [GOLD, WHITE, [255, 150, 210]])[i % (o.colors || [0, 0, 0]).length];
      const m = new T.Mesh(geo, new T.MeshBasicMaterial({ color: col(c), transparent: true, opacity: 0.95 }));
      const [cx, cy, cz] = o.center || [0, 4, 0], [sx, sy, sz] = o.spread || [12, 6, 6];
      m.position.set(cx + (rnd() - 0.5) * sx * 2, cy + (rnd() - 0.5) * sy * 2, cz + (rnd() - 0.5) * sz * 2);
      const s = (o.size || 0.5) * (0.4 + rnd()); m.scale.set(s * 0.6, s * 1.4, s * 0.6); m.rotation.y = rnd() * 3;
      scene.add(m);
    }
  }
  function avatar(o = {}) {
    // Generic blocky runner (not a Roblox avatar asset): torso, head, limbs.
    const g = new T.Group();
    const part = (size, pos, c, rot = [0, 0, 0]) => { const m = new T.Mesh(BOX, mat(c, { roughness: 0.7 })); m.scale.set(...size); m.position.set(...pos); m.rotation.set(...rot); m.castShadow = true; g.add(m); return m; };
    const shirt = o.shirt || [70, 140, 255], skin = [255, 214, 170], pants = [50, 60, 110];
    part([2, 2, 1], [0, 3, 0], shirt);
    const head = new T.Mesh(new T.CylinderGeometry(0.62, 0.62, 1.2, 28), mat(skin)); head.position.set(0, 4.65, 0); head.castShadow = true; g.add(head);
    const hair = new T.Mesh(new T.SphereGeometry(0.68, 20, 12, 0, Math.PI * 2, 0, Math.PI / 2), mat(o.hair || [90, 60, 40])); hair.position.set(0, 4.95, 0); g.add(hair);
    part([1, 2, 1], [-1.5, 3.2, 0.2], shirt, [0.9, 0, 0.2]);
    part([1, 2, 1], [1.5, 3.2, -0.3], shirt, [-0.8, 0, -0.2]);
    part([1, 2, 1], [-0.5, 1, -0.4], pants, [-0.6, 0, 0]);
    part([1, 2, 1], [0.5, 1.1, 0.5], pants, [0.7, 0, 0]);
    return g;
  }
  function pen(scene, x, z, w, d, c) {
    const post = new T.CylinderGeometry(0.25, 0.25, 2.2, 12), rail = BOX;
    const m = mat(c || [255, 249, 231]);
    const add = (geo, s, p) => { const k = new T.Mesh(geo, m); k.scale.set(...s); k.position.set(...p); k.castShadow = true; scene.add(k); };
    for (let i = 0; i <= 8; i++) { const t = i / 8; for (const [px, pz] of [[x - w / 2 + w * t, z - d / 2], [x - w / 2 + w * t, z + d / 2], [x - w / 2, z - d / 2 + d * t], [x + w / 2, z - d / 2 + d * t]]) add(post, [1, 1, 1], [px, 1.1, pz]); }
    for (const y of [0.8, 1.7]) { add(rail, [w, 0.22, 0.22], [x, y, z - d / 2]); add(rail, [w, 0.22, 0.22], [x, y, z + d / 2]); add(rail, [0.22, 0.22, d], [x - w / 2, y, z]); add(rail, [0.22, 0.22, d], [x + w / 2, y, z]); }
  }
  function project(v, camera, w, h) { const p = v.clone().project(camera); return [(p.x + 1) / 2 * w, (1 - p.y) / 2 * h]; }
  function label(html, x, y, cls) { const d = document.createElement('div'); d.className = 'lbl ' + (cls || ''); d.innerHTML = html; d.style.left = x + 'px'; d.style.top = y + 'px'; document.getElementById('over').appendChild(d); return d; }
  function text(html, style, cls) { const d = document.createElement('div'); d.className = 'txt ' + (cls || ''); d.innerHTML = html; Object.assign(d.style, style); document.getElementById('over').appendChild(d); return d; }
  return { T, INK, WHITE, GOLD, col, mat, lerp, creature, rarityFx, renderer, gradient, lights, ground, ribbon, ringPoints, sparkles, avatar, pen, project, label, text, mulberry, byId, data };
}

function shots(L, name, W, H) {
  const { T } = L;
  const scene = new T.Scene();
  const r = L.renderer(W, H);
  const cam = (fov, pos, look) => { const c = new T.PerspectiveCamera(fov, W / H, 0.1, 400); c.position.set(...pos); c.lookAt(...look); c.updateMatrixWorld(true); return c; };
  const M = L.data.arenas.meadow, C = L.data.arenas.canyon, A = L.data.arenas.aurora;
  const RAR = { rare: ['RARE', '#4aa8ff'], epic: ['EPIC', '#b15cff'], legendary: ['LEGENDARY', '#ffb21f'], mythic: ['MYTHIC', '#ff4f8b'], secret: ['SECRET', '#22e0c8'] };
  const tag = (key, extra) => `<span class="tag" style="background:${RAR[key][1]}">${RAR[key][0]}${extra ? ' • ' + extra : ''}</span>`;

  function iconBase(bg, glow) {
    scene.background = L.gradient(bg, true);
    L.lights(scene, { hemi: 1.9, sun: 2.2, sunPos: [6, 14, 16] });
    const c = cam(30, [0, 4.2, 15], [0, 2.4, 0]);
    if (glow) { const halo = new T.Mesh(new T.CircleGeometry(4.2, 64), new T.MeshBasicMaterial({ color: L.col(glow), transparent: true, opacity: 0.35 })); halo.position.set(0, 2.6, -3); scene.add(halo); }
    return c;
  }

  if (name === 'lineup') {
    scene.background = L.gradient([[0, '#fdf8ec'], [1, '#efe6cf']]);
    L.lights(scene, { ground: [240, 230, 200] });
    const g = new T.Mesh(new T.PlaneGeometry(200, 60), L.mat([235, 225, 200])); g.rotation.x = -Math.PI / 2; g.receiveShadow = true; scene.add(g);
    const ids = L.data.creatures.map(c => c.id);
    const c = cam(22, [0, 14, 92], [0, 3.2, 0]);
    let x = -46;
    ids.forEach((id, i) => {
      const k = L.creature(id); k.position.set(x, 0, 0); k.rotation.y = -0.45; scene.add(k);
      const [sx] = L.project(new T.Vector3(x, 0, 6), c, W, H);
      L.label(`${L.byId[id].name}<br><small>zone ${L.byId[id].biome}</small>`, sx, H - 60, 'name');
      x += 8.4;
    });
    L.text('All 12 Sparks, built from the in-game part data', { left: '24px', top: '18px', fontSize: '30px' }, 'dark');
    r.render(scene, c); return;
  }

  if (name === 'icon') {
    const c = iconBase([[0, '#d9ffb0'], [0.45, '#3fcf7a'], [1, '#0d6e4a']], [255, 255, 200]);
    const pip = L.creature('pip', { glow: 0.16, scale: 1.2, squash: -0.04 }); pip.position.set(0.5, 0.2, 0); pip.rotation.y = -0.25; scene.add(pip);
    const loop = L.ribbon(L.ringPoints(0, 0, 5.0, 3.2, 0.55, 16, 0.05, 5), { color: [255, 80, 170], width: 0.42 });
    loop.rotation.x = 0.32; loop.rotation.z = -0.1; scene.add(loop);
    L.sparkles(scene, 14, { center: [0, 4, 0], spread: [6.5, 3.5, 1.5], size: 0.55 });
    L.text('LASSO!', { left: '26px', top: '26px', fontSize: '72px', transform: 'rotate(-8deg)' }, 'pop');
    r.render(scene, c); return;
  }

  if (name === 'thumb_1_lasso') {
    scene.background = L.gradient([[0, '#8fe3ff'], [0.55, '#d8f7ff'], [1, '#fff6d6']]);
    scene.fog = new T.Fog(L.col([210, 245, 255]), 60, 140);
    L.lights(scene, {}); L.ground(scene, M, { count: 650 });
    const c = cam(40, [1, 11.5, 19], [0, 2.2, 0]);
    const herd = [['pip', -3.2, 0.5], ['pip', 0.2, -1.6], ['bunvolt', 3.2, 0.6], ['cubloom', -0.5, 2.4], ['pip', 2.4, 3.1]];
    herd.forEach(([id, x, z], i) => { const k = L.creature(id, { glow: 0.12, squash: i % 2 ? 0.06 : -0.03 }); k.position.set(x, 0, z); k.rotation.y = (i - 2) * 0.35; scene.add(k); });
    const loop = L.ribbon([[-7.5, 1, 1], [-6, 1, -4.6], [0, 1, -6.4], [6, 1, -4.4], [7.6, 1, 1.4], [5.2, 1, 6.2], [0.5, 1, 7.4], [-3.4, 1, 7.2], [-6.6, 1, 4.6]], { closed: false, width: 0.45 });
    scene.add(loop);
    const runner = L.avatar(); runner.position.set(-7.2, 0, 5.6); runner.rotation.y = 2.4; scene.add(runner);
    const fl = L.creature('flutter'); fl.position.set(12, 0, -12); fl.rotation.y = 0.6; scene.add(fl);
    const pip2 = L.creature('pip'); pip2.position.set(-14, 0, -10); scene.add(pip2);
    L.sparkles(scene, 26, { center: [0, 3.5, 0], spread: [8, 2.5, 6] });
    const [px, py] = L.project(new T.Vector3(0.5, 6.5, 0), c, W, H);
    L.label('+5!', px, py, 'plus');
    L.text('LASSO SPARKS!', { left: '70px', top: '54px', fontSize: '150px', transform: 'rotate(-4deg)' }, 'pop');
    r.render(scene, c); return;
  }

  if (name === 'thumb_2_pen') {
    scene.background = L.gradient([[0, '#7fd7ff'], [1, '#e8fbff']]);
    L.lights(scene, {}); L.ground(scene, M, { count: 500, seed: 9 });
    const c = cam(40, [0, 15, 24], [0, 2.4, 0]);
    L.pen(scene, 0, 0, 26, 15);
    const sparks = [
      ['crownlet', -9, -3, 3, 'legendary', '$840/s'], ['pip', -4, -4, 2, 'epic', '$95/s'], ['ribbubble', 1.5, -3.5, 1, 'rare', '$40/s'],
      ['antlume', 7.5, -3.2, 1, 'mythic', '$2.1K/s'], ['cubloom', -8, 3.5, 1], ['bunvolt', -3, 3, 3, 'epic', '$120/s'], ['flutter', 2.5, 3.2, 1],
      ['sunshell', 8, 3.5, 2], ['starwhirl', 11, -0.2, 1, 'rare', '$55/s'], ['pip', -11.2, 0.6, 1],
    ];
    sparks.forEach(([id, x, z, mut, rar, rate], i) => {
      const body = L.creature(id, { mutation: mut, glow: mut > 1 ? 0.18 : 0.1, scale: rar === 'mythic' ? 1.15 : 1, neon: rar === 'epic' || rar === 'legendary' || rar === 'mythic' });
      const k = rar ? L.rarityFx(body, rar, { t: i * 0.7, beacon: false }) : body; k.position.set(x, 0, z); k.rotation.y = (i % 3 - 1) * 0.4; scene.add(k);
      if (rar) { const top = id === 'antlume' ? 8.4 : rar === 'legendary' ? 6.9 : 5.6; const [sx, sy] = L.project(new T.Vector3(x, top, z), c, W, H); L.label(tag(rar, rate), sx, sy, 'tagwrap'); }
    });
    L.sparkles(scene, 30, { center: [0, 6, 0], spread: [13, 2, 7], colors: [L.GOLD, [120, 255, 170]] });
    L.text('THEY EARN CASH!', { left: '70px', top: '40px', fontSize: '140px', transform: 'rotate(-3deg)' }, 'pop green');
    L.text('<span class="coin">$</span> 1.24M', { right: '70px', bottom: '60px', fontSize: '110px' }, 'cash');
    r.render(scene, c); return;
  }

  if (name === 'thumb_3_storm') {
    scene.background = L.gradient([[0, '#2a145c'], [0.6, '#6a2fa8'], [1, '#c56ae0']]);
    L.lights(scene, { sky: [200, 160, 255], ground: [120, 90, 200], hemi: 1.4, sun: 1.6 });
    L.ground(scene, A, { count: 600, seed: 4, speckle: [[255, 120, 230], [120, 255, 220], [255, 240, 150]] });
    const c = cam(44, [0, 6.5, 26], [0, 6, 0]);
    // lightning bolts
    const bolt = (x, z, s) => { const pts = []; let px = x; for (let i = 0; i <= 7; i++) { pts.push(new T.Vector3(px, 34 - i * 4.6 * s, z)); px += (i % 2 ? 1.6 : -1.3) * s; }
      const m = new T.Mesh(new T.TubeGeometry(new T.CatmullRomCurve3(pts, false, 'catmullrom', 0), 60, 0.6 * s, 8), new T.MeshBasicMaterial({ color: L.col([255, 250, 200]) })); scene.add(m);
      const glow = new T.Mesh(new T.TubeGeometry(new T.CatmullRomCurve3(pts, false, 'catmullrom', 0), 60, 1.8 * s, 8), new T.MeshBasicMaterial({ color: L.col([255, 200, 255]), transparent: true, opacity: 0.25, depthWrite: false })); scene.add(glow); };
    bolt(-22, -30, 1.1); bolt(20, -34, 1); bolt(-2, -48, 0.8);
    const sparks = [['pip', -12, 2, 3], ['bunvolt', -7, 6, 2], ['starwhirl', 8, 6, 3], ['ribbubble', 13, 1, 2], ['ziptail', -16, -6, 1], ['prickle', 17, -6, 3], ['crownlet', 4, -8, 2], ['flutter', -4, -9, 3]];
    sparks.forEach(([id, x, z, mut], i) => { const k = L.creature(id, { mutation: mut, glow: 0.35 }); k.position.set(x, 0, z); k.rotation.y = (i % 3 - 1) * 0.5; scene.add(k); });
    const hero = L.rarityFx(L.creature('antlume', { mutation: 3, glow: 0.4, scale: 1.25, neon: true }), 'mythic', { t: 0.4, pose: true }); hero.position.set(0, 0, 4); scene.add(hero);
    L.sparkles(scene, 60, { center: [0, 8, -4], spread: [24, 8, 10], colors: [[255, 240, 150], [255, 140, 240], [140, 255, 230]], size: 0.6 });
    L.text('MEGA STORM', { left: '0', right: '0', top: '34px', fontSize: '150px', textAlign: 'center' }, 'pop gold');
    L.text('EVERY SATURDAY', { left: '0', right: '0', top: '196px', fontSize: '64px', textAlign: 'center' }, 'sub');
    L.text(`<div class="card"><div class="cr">MYTHIC!</div><div class="cn">Rainbow Antlume</div></div>`, { left: '0', right: '0', bottom: '64px', textAlign: 'center' }, 'cardwrap');
    r.render(scene, c); return;
  }

  if (name === 'thumb_4_zones') {
    // Three side-by-side scenes rendered with the scissor test.
    r.setScissorTest(true);
    const zones = [['POP MEADOW', M, ['pip', 'bunvolt', 'cubloom', 'flutter'], ['#8fe3ff', '#e6fbff']],
      ['FIZZ CANYON', C, ['sunshell', 'ziptail', 'prickle', 'dunefin'], ['#ffb37a', '#ffe7c4']],
      ['AURORA ARCADE', A, ['crownlet', 'ribbubble', 'starwhirl', 'antlume'], ['#3b2a8a', '#c7a8ff']]];
    zones.forEach(([title, pal, ids, sky], zi) => {
      const s = new T.Scene(); s.background = L.gradient([[0, sky[0]], [1, sky[1]]]);
      L.lights(s, { ground: pal.ground }); L.ground(s, pal, { count: 260, seed: 20 + zi, spread: 30 });
      const w = W / 3, x0 = Math.round(zi * w);
      const c = new T.PerspectiveCamera(40, w / H, 0.1, 300); c.position.set(0, 9, 22); c.lookAt(0, 2.6, 0);
      const spots = [[-3.6, 1.5], [3.4, 1.8], [-1.2, -3], [2.0, -4.6]];
      ids.forEach((id, i) => { const k = L.creature(id, { glow: 0.14, scale: id === 'antlume' ? 0.85 : 1 }); k.position.set(spots[i][0], 0, spots[i][1]); k.rotation.y = (i - 1.5) * 0.35; s.add(k); });
      r.setViewport(x0, 0, Math.round(w), H); r.setScissor(x0, 0, Math.round(w), H); r.render(s, c);
      L.text(title, { left: x0 + 'px', width: Math.round(w) + 'px', bottom: '70px', fontSize: '62px', textAlign: 'center' }, 'pop' + (zi === 0 ? ' green' : zi === 1 ? ' orange' : ' violet'));
      if (zi) L.text('', { left: (x0 - 6) + 'px', top: 0, bottom: 0, width: '12px' }, 'divider');
    });
    L.text('UNLOCK NEW ZONES', { left: '0', right: '0', top: '40px', fontSize: '128px', textAlign: 'center' }, 'pop');
    return;
  }

  if (name === 'thumb_5_legends') {
    // The rarity ladder as the game draws it (RarityFx): Epic -> Legendary -> Mythic -> Secret.
    scene.background = L.gradient([[0, '#141a3e'], [0.55, '#3a2a7a'], [1, '#7b4fc0']]);
    L.lights(scene, { sky: [210, 190, 255], ground: [110, 90, 190], hemi: 1.5, sun: 1.8 });
    L.ground(scene, A, { count: 500, seed: 31, speckle: [[255, 120, 230], [120, 255, 220], [255, 240, 150]] });
    const c = cam(38, [0, 7, 26], [0, 5, 0]);
    const ladder = [['bunvolt', -12.5, 'epic', 1, 1.25], ['crownlet', -4.2, 'legendary', 2, 1.35], ['starwhirl', 4.4, 'mythic', 3, 1.4], ['pip', 12.8, 'secret', 1, 1.5]];
    ladder.forEach(([id, x, rar, mut, sc], i) => {
      const body = L.creature(id, { mutation: rar === 'secret' ? 1 : mut, glow: 0.2, scale: sc, neon: true, void: rar === 'secret' });
      const k = L.rarityFx(body, rar, { t: 0.5 + i, pose: rar === 'legendary' }); k.position.set(x, 0, i % 2 ? -1.5 : 0.5); k.rotation.y = (1.5 - i) * 0.25; scene.add(k);
      const [sx, sy] = L.project(new T.Vector3(x, -0.6, i % 2 ? -1.5 : 0.5), c, W, H);
      L.label(tag(rar), sx, sy + 40, 'tagwrap');
    });
    L.sparkles(scene, 40, { center: [0, 9, -6], spread: [24, 7, 6], colors: [[255, 240, 150], [255, 140, 240], [140, 255, 230]], size: 0.55 });
    L.text('HOW RARE CAN YOU FIND?', { left: '0', right: '0', top: '36px', fontSize: '118px', textAlign: 'center' }, 'pop gold');
    L.text('LEGENDS SHOW OFF • MYTHICS FLY', { left: '0', right: '0', top: '176px', fontSize: '56px', textAlign: 'center' }, 'sub');
    r.render(scene, c); return;
  }

  // ---- pass and product icons (circle-safe: content inside the central 80%) ----
  if (name === 'pass_double') {
    const c = iconBase([[0, '#fff3a0'], [0.6, '#ffc93c'], [1, '#e88a00']], [255, 255, 220]);
    const pip = L.creature('pip', { mutation: 2, glow: 0.2, scale: 1.3 }); pip.position.set(0, 0.3, 0); pip.rotation.y = -0.2; scene.add(pip);
    L.sparkles(scene, 10, { center: [0, 3.5, 0], spread: [5, 3, 1] });
    L.text('2x', { left: '0', right: '0', top: '300px', fontSize: '170px', textAlign: 'center' }, 'pop');
    L.text('<span class="coin big">$</span>', { right: '86px', top: '70px' }, 'plain');
    r.render(scene, c); return;
  }
  if (name === 'pass_vip') {
    const c = iconBase([[0, '#ffe9ff'], [0.6, '#c58bff'], [1, '#6a2fb8']], [255, 230, 255]);
    const pip = L.creature('crownlet', { mutation: 3, glow: 0.22, scale: 1.2 }); pip.position.set(0, -0.2, 0); pip.rotation.y = -0.2; scene.add(pip);
    L.sparkles(scene, 12, { center: [0, 3.5, 0], spread: [5, 3, 1], colors: [[255, 240, 150], [255, 160, 240]] });
    L.text('VIP', { left: '0', right: '0', top: '318px', fontSize: '150px', textAlign: 'center' }, 'pop gold');
    r.render(scene, c); return;
  }
  if (name === 'pass_mega') {
    const c = iconBase([[0, '#fffbe0'], [0.6, '#ffd84a'], [1, '#c98a00']], [255, 255, 220]);
    const loop = L.ribbon(L.ringPoints(0, 0, 4.2, 2.2, 2.4, 16, 0.04, 9), { color: [255, 205, 40], haloColor: [255, 255, 200], width: 0.55 }); loop.rotation.x = 0.45; scene.add(loop);
    const a = L.creature('pip', { glow: 0.15, scale: 0.75 }); a.position.set(-1.6, 1.2, 0); scene.add(a);
    const b = L.creature('bunvolt', { glow: 0.15, scale: 0.7 }); b.position.set(1.7, 1.2, 0.3); b.rotation.y = -0.4; scene.add(b);
    L.text('+2', { left: '0', right: '0', top: '320px', fontSize: '150px', textAlign: 'center' }, 'pop');
    r.render(scene, c); return;
  }
  if (name === 'pass_swift') {
    const c = iconBase([[0, '#e2fbff'], [0.6, '#5fd3ff'], [1, '#1a78c8']], [230, 255, 255]);
    const z = L.creature('ziptail', { glow: 0.2, scale: 1.7 }); z.position.set(-0.4, 0.6, 0); z.rotation.y = -0.75; scene.add(z);
    for (let i = 0; i < 5; i++) { const m = new T.Mesh(new T.BoxGeometry(2.6 - i * 0.3, 0.16, 0.16), new T.MeshBasicMaterial({ color: L.col([255, 255, 255]) })); m.position.set(4.3 + i * 0.25, 1.4 + i * 0.6, 0); scene.add(m); }
    L.text('FAST!', { left: '0', right: '0', top: '330px', fontSize: '130px', textAlign: 'center' }, 'pop');
    r.render(scene, c); return;
  }
  if (name === 'pass_trails') {
    const c = iconBase([[0, '#f4e9ff'], [0.55, '#9b6bff'], [1, '#2a1a6e']], [240, 230, 255]);
    // Six neon streams fanning out behind a running Ziptail.
    const cols = [[0, 255, 200], [255, 120, 40], [170, 220, 255], [255, 150, 240], [150, 120, 255], [255, 220, 140]];
    cols.forEach((col, i) => {
      const pts = []; const y0 = -1.2 + i * 0.62;
      for (let k = 0; k <= 16; k++) { const t = k / 16; pts.push([4.8 - t * 4.4, (y0 * (1.15 - t * 0.85)) + Math.sin(t * 3 + i) * 0.2 + 1.9, -0.6]); }
      const rib = L.ribbon(pts, { color: col, haloColor: col, width: 0.16, glow: 1.4, closed: false }); scene.add(rib);
    });
    const z = L.creature('ziptail', { glow: 0.25, scale: 0.95 }); z.position.set(-1.3, 0.9, 0.4); z.rotation.y = -1.2; scene.add(z);
    L.sparkles(scene, 12, { center: [0, 3, 0], spread: [5, 3, 1], colors: [[0, 255, 200], [255, 150, 240], [255, 240, 150]] });
    L.text('x6', { left: '0', right: '0', top: '330px', fontSize: '130px', textAlign: 'center' }, 'pop');
    r.render(scene, c); return;
  }
  const coinPile = (n, spread) => {
    const geo = new T.CylinderGeometry(0.9, 0.9, 0.28, 40), rnd = L.mulberry(n);
    for (let i = 0; i < n; i++) { const m = new T.Mesh(geo, L.mat([255, 205, 50], { roughness: 0.3, emissive: L.col([255, 170, 20]), emissiveIntensity: 0.35 }));
      const ring = Math.floor(i / 7), a = rnd() * Math.PI * 2, d = rnd() * spread;
      m.position.set(Math.cos(a) * d, 1.3 + ring * 0.29 + rnd() * 0.1, Math.sin(a) * d * 0.6); m.rotation.set((rnd() - 0.5) * 0.5, 0, (rnd() - 0.5) * 0.5); m.castShadow = true; scene.add(m); }
  };
  if (name.startsWith('product_cash')) {
    const size = { product_cash_s: 1, product_cash_m: 2, product_cash_l: 3 }[name];
    const c = iconBase([[0, '#f2ffe0'], [0.6, '#5fe07a'], [1, '#14864a']], [240, 255, 220]);
    coinPile([10, 28, 60][size - 1], [1.6, 2.8, 3.6][size - 1]);
    L.sparkles(scene, 4 + size * 4, { center: [0, 3.2, 0], spread: [4, 2, 1], size: 0.45 });
    L.text(['POUCH', 'SACK', 'VAULT'][size - 1], { left: '0', right: '0', top: '346px', fontSize: '110px', textAlign: 'center' }, 'pop');
    L.text('<span class="coin big">$</span>', { left: '0', right: '0', top: '58px', textAlign: 'center' }, 'plain');
    r.render(scene, c); return;
  }
  if (name === 'product_skip_zone') {
    const c = iconBase([[0, '#fff0e0'], [0.55, '#ff9f5a'], [1, '#7a3cc8']], [255, 240, 220]);
    const gate = new T.Group();
    const m = L.mat([255, 249, 231]);
    for (const x of [-2.6, 2.6]) { const p = new T.Mesh(new T.BoxGeometry(0.8, 5, 0.8), m); p.position.set(x, 2.5, -1); gate.add(p); }
    const arch = new T.Mesh(new T.TorusGeometry(2.6, 0.4, 16, 48, Math.PI), L.mat([255, 214, 72], { emissive: L.col([255, 180, 40]), emissiveIntensity: 0.5 })); arch.position.set(0, 5, -1); gate.add(arch);
    scene.add(gate);
    const k = L.creature('starwhirl', { glow: 0.3, scale: 0.9 }); k.position.set(0, 0.2, 0.5); scene.add(k);
    L.text('NEXT ZONE', { left: '0', right: '0', top: '356px', fontSize: '80px', textAlign: 'center' }, 'pop');
    r.render(scene, c); return;
  }
  throw new Error('unknown shot ' + name);
}

const CSS = `
html,body{margin:0;padding:0;overflow:hidden;background:transparent}
#stage,#over{position:absolute;left:0;top:0}
#over{width:100%;height:100%;pointer-events:none}
.txt{position:absolute;font-family:'Inter Display','Inter',sans-serif;font-weight:900;letter-spacing:-0.01em;line-height:0.95;white-space:nowrap}
.txt.pop{color:#fff;-webkit-text-stroke:0.13em #1b2440;paint-order:stroke fill;text-shadow:0 0.07em 0 #1b2440, 0 0.12em 0.18em rgba(0,0,0,.35)}
.txt.pop.green{color:#b6ff6e}.txt.pop.gold{color:#ffd84a}.txt.pop.orange{color:#ffd08a}.txt.pop.violet{color:#e5c4ff}
.txt.pop.storm{background:linear-gradient(#fff6a0,#ff8ae0);-webkit-background-clip:text;color:transparent;-webkit-text-stroke:0}
.txt.pop.storm{filter:drop-shadow(0 6px 0 #1b2440) drop-shadow(0 0 3px #1b2440) drop-shadow(0 0 3px #1b2440)}
.txt.sub{color:#fff;-webkit-text-stroke:0.12em #1b2440;paint-order:stroke fill;letter-spacing:.08em}
.txt.dark{color:#1b2440;font-weight:800}
.txt.cash{color:#fff;-webkit-text-stroke:0.1em #0d5a2c;paint-order:stroke fill;background:rgba(27,36,64,.55);padding:18px 40px;border-radius:40px;-webkit-text-stroke:0}
.coin{display:inline-flex;align-items:center;justify-content:center;width:1em;height:1em;border-radius:50%;background:radial-gradient(circle at 35% 30%,#fff3a0,#ffc41f 55%,#d98a00);color:#8a5300;font-size:.8em;vertical-align:.04em;box-shadow:0 .05em 0 #8a5300}
.coin.big{font-size:110px;color:#7a4a00;font-family:'Inter Display';font-weight:900}
.txt.divider{background:#1b2440}
.lbl{position:absolute;transform:translate(-50%,-50%);font-family:'Inter Display','Inter',sans-serif;font-weight:900;white-space:nowrap}
.lbl.name{font-size:20px;color:#1b2440;text-align:center;line-height:1.1}.lbl.name small{font-weight:600;font-size:14px;opacity:.6}
.lbl.plus{font-size:120px;color:#fff36a;-webkit-text-stroke:0.13em #1b2440;paint-order:stroke fill}
.tag{display:inline-block;color:#fff;font-size:30px;padding:6px 16px;border-radius:14px;border:4px solid #1b2440;box-shadow:0 4px 0 #1b2440}
.card{display:inline-block;background:linear-gradient(135deg,#ff4f8b,#b15cff 50%,#22e0c8);border:8px solid #fff;border-radius:34px;padding:18px 54px;box-shadow:0 0 0 6px #1b2440,0 14px 40px rgba(0,0,0,.45)}
.card .cr{font-size:96px;color:#fff;-webkit-text-stroke:0.12em #1b2440;paint-order:stroke fill}
.card .cn{font-size:44px;color:#fff;-webkit-text-stroke:0.12em #1b2440;paint-order:stroke fill;margin-top:4px}
`;

(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const report = [];
  for (const [name, w, h] of SHOTS) {
    if (only && !only.has(name)) continue;
    const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 2 });
    const errors = [];
    page.on('pageerror', e => errors.push(String(e)));
    page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
    await page.setContent(`<!doctype html><html><head><meta charset="utf-8"><style>${CSS}</style></head><body><div id="stage"></div><div id="over"></div></body></html>`);
    await page.addScriptTag({ path: three });
    await page.evaluate(`(${pageLib.toString()})`); // syntax check
    await page.evaluate(([lib, shot, data, name, w, h]) => {
      const L = eval('(' + lib + ')')(data); eval('(' + shot + ')')(L, name, w, h);
    }, [pageLib.toString(), shots.toString(), data, name, w, h]);
    await page.evaluate(() => document.fonts.ready);
    const file = path.join(outDir, name + '.png');
    const raw = file.replace(/\.png$/, '.2x.png');
    await page.screenshot({ path: raw, omitBackground: false });
    await page.close();
    if (errors.length) { console.error(name, errors); process.exitCode = 1; }
    report.push({ name, w, h, raw });
    console.log('rendered', name);
  }
  await browser.close();
  fs.writeFileSync(path.join(outDir, '.render-list.json'), JSON.stringify(report, null, 2));
})();
