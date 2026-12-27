/* Lightweight Three.js + GSAP progressive enhancement (respects prefers-reduced-motion).
 * Adds an ambient interactive 3D particle wave field + ScrollTrigger reveals + spotlight hover.
 */
(function () {
  const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const scriptEl = document.currentScript;
  const accentHex = (scriptEl && scriptEl.dataset.fxColor) || '#38bdf8';

  // Spotlight hover on cards (pure CSS custom props, ultra-cheap)
  const cardSelector = '.card, .project-card, .feature-card, .bento-card, article';
  document.addEventListener('pointermove', (e) => {
    const card = e.target.closest ? e.target.closest(cardSelector) : null;
    if (!card) return;
    const r = card.getBoundingClientRect();
    card.style.setProperty('--mx', (e.clientX - r.left) + 'px');
    card.style.setProperty('--my', (e.clientY - r.top) + 'px');
  }, { passive: true });

  if (reduced) return;

  // Inject subtle spotlight CSS
  const style = document.createElement('style');
  style.textContent = `
    #satyam-fx-canvas {
      position: fixed; inset: 0; width: 100vw; height: 100vh;
      pointer-events: none; z-index: 0; opacity: 0.42;
    }
    body > *:not(#satyam-fx-canvas):not(script):not(style) {
      position: relative;
      z-index: 1;
    }
  `;
  document.head.appendChild(style);

  // Start Three.js interactive 3D field
  function initThree() {
    if (!window.THREE) return;
    const canvas = document.createElement('canvas');
    canvas.id = 'satyam-fx-canvas';
    canvas.setAttribute('aria-hidden', 'true');
    document.body.prepend(canvas);

    const renderer = new window.THREE.WebGLRenderer({ canvas, alpha: true, antialias: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    const scene = new window.THREE.Scene();
    const camera = new window.THREE.PerspectiveCamera(52, window.innerWidth / window.innerHeight, 0.1, 100);
    camera.position.set(0, 3.6, 10);

    const geom = new window.THREE.PlaneGeometry(24, 14, 42, 24);
    const pos = geom.attributes.position;
    const mat = new window.THREE.PointsMaterial({
      color: new window.THREE.Color(accentHex),
      size: 0.052,
      transparent: true,
      opacity: 0.65,
    });
    const points = new window.THREE.Points(geom, mat);
    points.rotation.x = -Math.PI / 2.35;
    points.position.y = -1.8;
    scene.add(points);

    let mx = 0, my = 0;
    window.addEventListener('pointermove', (e) => {
      mx = (e.clientX / window.innerWidth - 0.5) * 0.7;
      my = (e.clientY / window.innerHeight - 0.5) * 0.4;
    }, { passive: true });

    function onResize() {
      renderer.setSize(window.innerWidth, window.innerHeight);
      camera.aspect = window.innerWidth / window.innerHeight;
      camera.updateProjectionMatrix();
    }
    onResize();
    window.addEventListener('resize', onResize, { passive: true });

    const clock = new window.THREE.Clock();
    (function animate() {
      const t = clock.getElapsedTime();
      for (let i = 0; i < pos.count; i++) {
        const x = pos.getX(i), y = pos.getY(i);
        pos.setZ(i, Math.sin(x * 0.42 + t * 0.75) * 0.3 + Math.cos(y * 0.48 + t * 0.6) * 0.22);
      }
      pos.needsUpdate = true;
      camera.position.x += (mx - camera.position.x) * 0.025;
      camera.position.y += (3.6 - my - camera.position.y) * 0.025;
      camera.lookAt(0, -0.6, 0);
      renderer.render(scene, camera);
      requestAnimationFrame(animate);
    })();
  }

  // GSAP subtle scroll reveals (safe: never leaves content stuck invisible)
  function initGsap() {
    if (!window.gsap) return;
    if (window.ScrollTrigger) window.gsap.registerPlugin(window.ScrollTrigger);
    const heroTargets = document.querySelectorAll('header h1, header p, .hero-cta');
    if (heroTargets.length) {
      window.gsap.from(heroTargets, {
        y: 18, opacity: 0.01, duration: 0.7, stagger: 0.08, ease: 'power3.out', clearProps: 'transform,opacity'
      });
    }
    document.querySelectorAll('main section').forEach((sec) => {
      window.gsap.from(sec, {
        y: 22, opacity: 0.15, duration: 0.6, ease: 'power2.out', clearProps: 'transform,opacity',
        scrollTrigger: window.ScrollTrigger ? { trigger: sec, start: 'top 90%', once: true } : undefined,
      });
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => { initThree(); initGsap(); });
  } else {
    initThree();
    initGsap();
  }
})();
