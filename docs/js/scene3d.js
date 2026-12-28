/**
 * Three.js architectural hero stage for Phone Link for Mac.
 * Receding steel-slate monolith portal frames over a sculpted raster horizon plane.
 * Uses vendored local Three.js (zero external script CDNs).
 * Honors prefers-reduced-motion, manual Pause 3D toggle, and pauses off-screen.
 */
import * as THREE from "../vendor/three.module.min.js";

function paletteForTheme() {
  const isLight =
    document.documentElement.dataset.theme === "light" ||
    (!document.documentElement.dataset.theme &&
      window.matchMedia("(prefers-color-scheme: light)").matches);
  return isLight
    ? {
        bg: 0xece7dc,
        fog: 0xece7dc,
        wire: 0x9aa3a8,
        monolith: 0xd3cfc4,
        accent: 0x3e5c70,
        copper: 0xa85024,
      }
    : {
        bg: 0x11110e,
        fog: 0x11110e,
        wire: 0x394248,
        monolith: 0x1b1d1c,
        accent: 0x7a9ab0,
        copper: 0xc86d3b,
      };
}

export function initHeroScene(canvas, toggleBtn) {
  if (!canvas) return null;

  const reducedQuery = window.matchMedia("(prefers-reduced-motion: reduce)");
  let paused = reducedQuery.matches;
  let visible = true;
  let rafId = 0;

  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: true,
      alpha: true,
      powerPreference: "low-power",
    });
  } catch {
    if (toggleBtn) toggleBtn.hidden = true;
    return null;
  }

  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.75));

  const scene = new THREE.Scene();
  const colors = paletteForTheme();
  scene.fog = new THREE.Fog(colors.fog, 9, 30);

  const camera = new THREE.PerspectiveCamera(42, 1, 0.1, 64);
  camera.position.set(0, 1.9, 10.6);

  const group = new THREE.Group();
  scene.add(group);

  // Sculpted raster horizon plane representing local LAN signal corridor
  const terrainGeo = new THREE.PlaneGeometry(36, 26, 48, 30);
  terrainGeo.rotateX(-Math.PI / 2);
  const posAttr = terrainGeo.attributes.position;
  const baseY = new Float32Array(posAttr.count);
  for (let i = 0; i < posAttr.count; i += 1) {
    const x = posAttr.getX(i);
    const z = posAttr.getZ(i);
    const valley = Math.min(1, Math.abs(x) / 6.2);
    const ridge = (Math.sin(x * 0.42) * 0.52 + Math.cos(z * 0.38) * 0.34) * valley;
    posAttr.setY(i, ridge - 1.35);
    baseY[i] = posAttr.getY(i);
  }
  const terrainMat = new THREE.MeshBasicMaterial({
    color: colors.wire,
    wireframe: true,
    transparent: true,
    opacity: 0.46,
  });
  const terrain = new THREE.Mesh(terrainGeo, terrainMat);
  terrain.position.z = -3.8;
  group.add(terrain);

  // Receding monolith portal frames (4 ports + primary bridge frame)
  const portalGroup = new THREE.Group();
  const edgeMat = new THREE.LineBasicMaterial({
    color: colors.accent,
    transparent: true,
    opacity: 0.58,
  });
  const frameMat = new THREE.MeshBasicMaterial({
    color: colors.monolith,
    transparent: true,
    opacity: 0.62,
  });

  const portalCount = 5;
  const portalMeshes = [];
  for (let i = 0; i < portalCount; i += 1) {
    const portal = new THREE.Group();
    const w = 5.6 - i * 0.38;
    const h = 4.7 - i * 0.28;
    const depth = 0.16;

    const leftPillar = new THREE.Mesh(new THREE.BoxGeometry(0.22, h, depth), frameMat);
    leftPillar.position.set(-w / 2, h / 2 - 1.35, 0);
    const rightPillar = new THREE.Mesh(new THREE.BoxGeometry(0.22, h, depth), frameMat);
    rightPillar.position.set(w / 2, h / 2 - 1.35, 0);
    const lintel = new THREE.Mesh(new THREE.BoxGeometry(w + 0.46, 0.2, depth + 0.04), frameMat);
    lintel.position.set(0, h - 1.35, 0);

    const outlinePts = [
      new THREE.Vector3(-w / 2, -1.35, 0.12),
      new THREE.Vector3(-w / 2, h - 1.35, 0.12),
      new THREE.Vector3(w / 2, h - 1.35, 0.12),
      new THREE.Vector3(w / 2, -1.35, 0.12),
    ];
    const outlineGeo = new THREE.BufferGeometry().setFromPoints(outlinePts);
    const outline = new THREE.Line(outlineGeo, edgeMat);

    portal.add(leftPillar, rightPillar, lintel, outline);
    portal.position.z = 2.1 - i * 3.5;
    portal.position.x = 1.75;
    portalGroup.add(portal);
    portalMeshes.push(portal);
  }
  group.add(portalGroup);

  // Subtle vertical copper bridge marker at vanishing point
  const slitGeo = new THREE.BoxGeometry(0.055, 3.1, 0.055);
  const slitMat = new THREE.MeshBasicMaterial({ color: colors.copper });
  const slit = new THREE.Mesh(slitGeo, slitMat);
  slit.position.set(1.75, 0.85, -12.2);
  group.add(slit);

  let pointerX = 0;
  let pointerY = 0;
  let targetScroll = 0;

  function resize() {
    const parent = canvas.parentElement;
    if (!parent) return;
    const rect = parent.getBoundingClientRect();
    const width = Math.max(1, Math.floor(rect.width));
    const height = Math.max(1, Math.floor(rect.height));
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
    renderFrame(0);
  }

  function applyThemeColors() {
    const next = paletteForTheme();
    scene.fog.color.setHex(next.fog);
    terrainMat.color.setHex(next.wire);
    frameMat.color.setHex(next.monolith);
    edgeMat.color.setHex(next.accent);
    slitMat.color.setHex(next.copper);
    renderFrame(clockTime);
  }

  let clockTime = 0;
  let lastTimestamp = 0;

  function renderFrame(elapsed) {
    if (!paused) {
      const attrs = terrainGeo.attributes.position;
      for (let i = 0; i < attrs.count; i += 1) {
        const x = attrs.getX(i);
        const z = attrs.getZ(i);
        const wave = Math.sin(z * 0.4 + elapsed * 0.68) * 0.13 * Math.min(1, Math.abs(x) / 5.5);
        attrs.setY(i, baseY[i] + wave);
      }
      attrs.needsUpdate = true;
    }

    camera.position.x += (pointerX * 0.6 - camera.position.x) * 0.06;
    camera.position.y += (1.9 - pointerY * 0.25 + targetScroll * 0.85 - camera.position.y) * 0.06;
    camera.position.z += (10.6 - targetScroll * 2.8 - camera.position.z) * 0.06;
    camera.lookAt(0.9, 0.35 - targetScroll * 0.35, -7.8);

    portalMeshes.forEach((portal, idx) => {
      portal.rotation.y = Math.sin(elapsed * 0.2 + idx * 0.42) * 0.022 + pointerX * 0.018;
    });

    renderer.render(scene, camera);
  }

  function tick(ts) {
    if (paused || !visible || document.hidden) {
      rafId = 0;
      return;
    }
    if (!lastTimestamp) lastTimestamp = ts;
    const dt = Math.min(0.05, (ts - lastTimestamp) / 1000);
    lastTimestamp = ts;
    clockTime += dt;
    renderFrame(clockTime);
    rafId = window.requestAnimationFrame(tick);
  }

  function startLoop() {
    if (!rafId && !paused && visible && !document.hidden) {
      lastTimestamp = 0;
      rafId = window.requestAnimationFrame(tick);
    }
  }

  function updateToggleLabel() {
    if (!toggleBtn) return;
    toggleBtn.textContent = paused ? "Resume 3D" : "Pause 3D";
    toggleBtn.setAttribute(
      "aria-label",
      paused ? "Resume 3D background motion" : "Pause 3D background motion"
    );
  }

  if (toggleBtn) {
    updateToggleLabel();
    toggleBtn.addEventListener("click", () => {
      paused = !paused;
      updateToggleLabel();
      if (paused) {
        if (rafId) {
          window.cancelAnimationFrame(rafId);
          rafId = 0;
        }
      } else {
        startLoop();
      }
    });
  }

  window.addEventListener(
    "pointermove",
    (ev) => {
      if (paused) return;
      pointerX = (ev.clientX / Math.max(1, window.innerWidth) - 0.5) * 2;
      pointerY = (ev.clientY / Math.max(1, window.innerHeight) - 0.5) * 2;
    },
    { passive: true }
  );

  window.addEventListener(
    "scroll",
    () => {
      const parent = canvas.parentElement;
      if (!parent) return;
      const heroHeight = Math.max(1, parent.offsetHeight);
      targetScroll = Math.max(0, Math.min(1, window.scrollY / heroHeight));
      if (paused) renderFrame(clockTime);
    },
    { passive: true }
  );

  window.addEventListener("resize", resize);
  document.addEventListener("visibilitychange", () => {
    if (document.hidden && rafId) {
      window.cancelAnimationFrame(rafId);
      rafId = 0;
    } else {
      startLoop();
    }
  });

  if ("IntersectionObserver" in window && canvas.parentElement) {
    const io = new IntersectionObserver(
      (entries) => {
        visible = entries.some((entry) => entry.isIntersecting);
        if (!visible && rafId) {
          window.cancelAnimationFrame(rafId);
          rafId = 0;
        } else {
          startLoop();
        }
      },
      { rootMargin: "120px" }
    );
    io.observe(canvas.parentElement);
  }

  const themeObserver = new MutationObserver(applyThemeColors);
  themeObserver.observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["data-theme"],
  });

  resize();
  startLoop();

  return { applyThemeColors };
}
