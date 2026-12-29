/**
 * Main interactive controller for Phone Link for Mac (satyamkumar.me/phone-link-mac/)
 * Uses vendored GSAP + ScrollTrigger and Three.js (zero external script CDNs).
 * Uses safe DOM text updates only, zero inline event handlers.
 */

const BREW_CMD = "brew install --cask satyamjha108/tap/phone-link-mac";
const SHA_CMD = "shasum -a 256 -c SHA256SUMS.txt";
const XATTR_CMD = 'xattr -cr "/Applications/PhoneLinkMac.app"';
const THEME_KEY = "plm-color-scheme";

const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
const gsap = window.gsap;
const ScrollTrigger = window.ScrollTrigger;
if (gsap && ScrollTrigger) {
  gsap.registerPlugin(ScrollTrigger);
}

const toastEl = document.getElementById("toast");
let toastTimer = 0;

function showToast(msg) {
  if (!toastEl) return;
  toastEl.textContent = msg;
  toastEl.classList.add("is-visible");
  window.clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => {
    toastEl.classList.remove("is-visible");
  }, 2400);
}

async function copyText(text, label) {
  try {
    await navigator.clipboard.writeText(text);
    showToast(label || "Copied to clipboard");
  } catch {
    showToast(text);
  }
}

function initTheme() {
  const btn = document.getElementById("theme-toggle");
  const schemeMeta = document.querySelector('meta[name="color-scheme"]');

  function currentTheme() {
    if (document.documentElement.dataset.theme) {
      return document.documentElement.dataset.theme;
    }
    return window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
  }

  function syncLabel() {
    if (!btn) return;
    const mode = currentTheme();
    btn.textContent = mode === "dark" ? "Paper" : "Dark";
    btn.setAttribute(
      "aria-label",
      mode === "dark" ? "Switch to paper light theme" : "Switch to darkroom theme"
    );
  }

  syncLabel();
  if (btn) {
    btn.addEventListener("click", () => {
      const next = currentTheme() === "dark" ? "light" : "dark";
      document.documentElement.dataset.theme = next;
      if (schemeMeta) schemeMeta.setAttribute("content", next);
      try {
        window.localStorage.setItem(THEME_KEY, next);
      } catch {
        // Ignore storage errors
      }
      syncLabel();
      showToast(`Theme: ${next === "dark" ? "Darkroom" : "Paper"}`);
    });
  }
}

function initScrollRail() {
  const fill = document.getElementById("scroll-rail-fill");
  if (!fill) return;
  const update = () => {
    const max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    const ratio = Math.max(0, Math.min(1, window.scrollY / max));
    fill.style.transform = `scaleX(${ratio.toFixed(4)})`;
  };
  update();
  window.addEventListener("scroll", update, { passive: true });
}

function initCopyControls() {
  document.getElementById("copy-brew")?.addEventListener("click", () => {
    copyText(BREW_CMD, "Copied Homebrew install command");
  });
  document.getElementById("copy-brew-dl")?.addEventListener("click", () => {
    copyText(BREW_CMD, "Copied Homebrew install command");
  });
  document.getElementById("copy-sha")?.addEventListener("click", () => {
    copyText(SHA_CMD, "Copied SHA-256 verification command");
  });
  document.getElementById("copy-xattr")?.addEventListener("click", () => {
    copyText(XATTR_CMD, "Copied Gatekeeper command");
  });
}

function initDoors() {
  const bays = Array.from(document.querySelectorAll(".door-bay"));
  const openAllBtn = document.getElementById("doors-open-all");
  const closeAllBtn = document.getElementById("doors-close-all");
  if (bays.length === 0) return;

  const controllers = bays.map((bay) => {
    const leaf = bay.querySelector(".door-leaf");
    const closeBtn = bay.querySelector(".door-close-btn");

    function setOpen(open, restoreFocus) {
      bay.classList.toggle("is-open", open);
      if (leaf) leaf.setAttribute("aria-expanded", open ? "true" : "false");
      if (leaf) {
        if (gsap && !reducedMotion) {
          gsap.to(leaf, {
            rotateY: open ? -108 : 0,
            duration: 0.72,
            ease: open ? "power3.out" : "power2.inOut",
          });
        } else {
          leaf.style.transform = open ? "rotateY(-108deg)" : "rotateY(0deg)";
        }
      }
      if (!open && restoreFocus && leaf) {
        leaf.focus();
      }
    }

    leaf?.addEventListener("click", () => setOpen(true, false));
    closeBtn?.addEventListener("click", () => setOpen(false, true));

    return { setOpen };
  });

  openAllBtn?.addEventListener("click", () => {
    controllers.forEach((ctrl) => ctrl.setOpen(true, false));
  });
  closeAllBtn?.addEventListener("click", () => {
    controllers.forEach((ctrl) => ctrl.setOpen(false, false));
  });
}

const SHOWCASE_META = {
  mac: {
    caption: "macOS Dashboard built in SwiftUI and Network.framework (real screenshot).",
    spec: "1024 x 665 WEBP | MACOS 14+",
  },
  gif: {
    caption: "Live Android companion capture showing screen mirroring, touch control, and sync.",
    spec: "360 x 821 GIF | 22 FPS MIRROR",
  },
  android: {
    caption: "Android Companion App written in Kotlin with Material UI and local socket client.",
    spec: "449 x 1024 WEBP | ANDROID 8+",
  },
  setup: {
    caption: "One-time permission guide for Notification Listener, MediaProjection, and Accessibility.",
    spec: "449 x 1024 WEBP | ZERO ADB",
  },
};

function initShowcaseTabs() {
  const tabs = Array.from(document.querySelectorAll("[data-preview]"));
  const panes = Array.from(document.querySelectorAll("[data-preview-pane]"));
  const capEl = document.getElementById("showcase-caption");
  const specEl = document.getElementById("showcase-spec");
  if (tabs.length === 0 || panes.length === 0) return;

  function activate(key) {
    tabs.forEach((tab) => {
      const isAct = tab.dataset.preview === key;
      tab.classList.toggle("is-active", isAct);
      tab.setAttribute("aria-selected", String(isAct));
      tab.setAttribute("tabindex", isAct ? "0" : "-1");
    });
    panes.forEach((pane) => {
      const isAct = pane.dataset.previewPane === key;
      pane.classList.toggle("is-active", isAct);
      pane.setAttribute("aria-hidden", String(!isAct));
    });
    const meta = SHOWCASE_META[key];
    if (meta) {
      if (capEl) capEl.textContent = meta.caption;
      if (specEl) specEl.textContent = meta.spec;
    }
  }

  tabs.forEach((tab, idx) => {
    tab.addEventListener("click", () => {
      activate(tab.dataset.preview);
    });
    tab.addEventListener("keydown", (ev) => {
      let nextIdx = -1;
      if (ev.key === "ArrowRight") nextIdx = (idx + 1) % tabs.length;
      if (ev.key === "ArrowLeft") nextIdx = (idx - 1 + tabs.length) % tabs.length;
      if (ev.key === "Home") nextIdx = 0;
      if (ev.key === "End") nextIdx = tabs.length - 1;
      if (nextIdx >= 0) {
        ev.preventDefault();
        tabs[nextIdx].focus();
        activate(tabs[nextIdx].dataset.preview);
      }
    });
  });
}

const PROTO_TRACES = {
  "48721": {
    label: "tcp://_phonelink._tcp.local:48721 | Control & Messaging (JSON-lines)",
    text: `// Pairing handshake: 6-digit PIN + persistent UUID token (v2 adds X25519 pubkeys)
> {"type":"pair_request","protocol_version":2,"client_pubkey":"<32B base64>","pin":"482913"}
< {"type":"pair_ack","protocol_version":2,"server_pubkey":"<32B base64>","token":"9f2b7c1a-..."}

// Live notification + Auto-OTP clipboard routing
> {"type":"notification","app":"Messages","title":"Bank Alert","otp":"849201"}
< [clipboard] copied OTP 849201 | Privacy Lock toggle ready`,
  },
  "48722": {
    label: "tcp://_phonelink._tcp.local:48722 | Full-Duplex Call Audio (16 kHz PCM)",
    text: `// Raw 16 kHz, 16-bit mono PCM duplex stream
[PeerGuard] peer IP matches paired Control socket (48721)
[macOS]     AVAudioEngine inputTap -> 320-sample frames (20 ms)
[Android]   AudioRecord / AudioTrack STREAM_VOICE_CALL active
[v2 HKDF]   info="phonelink-v2-audio" | 256-bit AES-GCM key prepared`,
  },
  "48723": {
    label: "tcp://_phonelink._tcp.local:48723 | File & Photo Transfer (Binary LAN)",
    text: `// JSON header line followed by raw binary bytes (Mac <-> Android)
[PeerGuard] peer IP matches paired Control socket (48721)
> {"direction":"push","file_name":"IMG_20261223_0512.jpg","file_size":4404019,"mime_type":"image/jpeg"}
< [stream]  raw binary bytes -> ~/Downloads/PhoneLink/
[v2 HKDF]   info="phonelink-v2-files" | max frame payload 16 MiB`,
  },
  "48724": {
    label: "tcp://_phonelink._tcp.local:48724 | 22 FPS Screen Mirroring (JPEG Frames)",
    text: `// 4-byte big-endian frame length prefix + JPEG payload from MediaProjection
[PeerGuard] peer IP matches paired Control socket (48721)
[stream]    ~22 FPS steady | zero ADB daemon required
< [touch]   {"type":"input","action":"tap","x":0.52,"y":0.74}
< [nav]     {"type":"input","action":"global","key":"BACK"}`,
  },
  bt: {
    label: "Bluetooth Classic RFCOMM + BLE GATT | Optional Fallback & HFP 1.7 HF",
    text: `// Fallback transport when local Wi-Fi is unavailable
[RFCOMM]    BluetoothServer channels 1..8 (same JSON pairing/session logic)
[BLE GATT]  BleGattServer / BleGattTransport fallback advertising
[HFP 1.7]   Experimental HfpHandsFreeServer (0x111E) on RFCOMM 9..16
[Codecs]    mSBC (16 kHz wideband) and CVSD (8 kHz) SLC state machine`,
  },
};

function initProtocolInspector() {
  const buttons = Array.from(document.querySelectorAll("[data-port]"));
  const labelEl = document.getElementById("proto-label");
  const outEl = document.getElementById("proto-output");
  const copyBtn = document.getElementById("copy-proto");
  if (!outEl || buttons.length === 0) return;

  let activePort = "48721";
  let timer = 0;

  function showPort(port, instant) {
    const entry = PROTO_TRACES[port];
    if (!entry) return;
    activePort = port;
    buttons.forEach((btn) => {
      const act = btn.dataset.port === port;
      btn.classList.toggle("is-active", act);
      btn.setAttribute("aria-selected", String(act));
    });
    if (labelEl) labelEl.textContent = entry.label;
    window.clearInterval(timer);

    if (instant || reducedMotion) {
      outEl.textContent = entry.text;
      return;
    }

    outEl.textContent = "";
    let idx = 0;
    timer = window.setInterval(() => {
      idx += 16;
      outEl.textContent = entry.text.slice(0, idx);
      if (idx >= entry.text.length) window.clearInterval(timer);
    }, 12);
  }

  showPort("48721", true);

  buttons.forEach((btn) => {
    btn.addEventListener("click", () => {
      showPort(btn.dataset.port, false);
    });
  });

  copyBtn?.addEventListener("click", () => {
    const text = PROTO_TRACES[activePort]?.text || "";
    copyText(text, `Copied ${activePort === "bt" ? "Bluetooth" : `TCP ${activePort}`} trace`);
  });
}

function initEntranceMotion() {
  if (!gsap || reducedMotion) return;
  const heroItems = document.querySelectorAll(".hero-stagger");
  if (heroItems.length > 0) {
    gsap.from(heroItems, {
      y: 18,
      opacity: 0,
      duration: 0.65,
      stagger: 0.08,
      ease: "power3.out",
      clearProps: "transform,opacity",
    });
  }
}

initTheme();
initScrollRail();
initCopyControls();
initDoors();
initShowcaseTabs();
initProtocolInspector();
initEntranceMotion();

const heroCanvas = document.getElementById("hero-canvas");
const sceneToggle = document.getElementById("scene-toggle");
if (heroCanvas) {
  const can3D =
    !window.matchMedia("(prefers-reduced-motion: reduce)").matches &&
    window.matchMedia("(hover: hover) and (pointer: fine)").matches &&
    !window.matchMedia("(max-width: 900px)").matches &&
    !(navigator.connection && navigator.connection.saveData) &&
    !(typeof navigator.deviceMemory === "number" && navigator.deviceMemory <= 4);
  if (can3D) {
    const load = () =>
      import("./scene3d.js")
        .then((mod) => mod.initHeroScene(heroCanvas, sceneToggle))
        .catch(() => {
          if (sceneToggle) sceneToggle.hidden = true;
          heroCanvas.parentElement?.classList.add("is-lite-hero");
        });
    if ("requestIdleCallback" in window) window.requestIdleCallback(load, { timeout: 1400 });
    else window.setTimeout(load, 200);
  } else {
    heroCanvas.hidden = true;
    if (sceneToggle) sceneToggle.hidden = true;
    heroCanvas.parentElement?.classList.add("is-lite-hero");
  }
}
