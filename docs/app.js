const BREW_CMD = "brew install --cask satyamjha108/tap/phone-link-mac";
const REDUCED_MOTION = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

const toast = document.getElementById("toast");
let toastTimer = null;
function showToast(msg) {
  if (!toast) return;
  toast.textContent = msg;
  toast.classList.add("is-visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove("is-visible"), 2200);
}
async function copyText(text, label) {
  try {
    await navigator.clipboard.writeText(text);
    showToast(label || `Copied ${text}`);
  } catch {
    showToast(text);
  }
}

document.getElementById("copy-brew")?.addEventListener("click", () =>
  copyText(BREW_CMD, "Copied Homebrew install command!")
);
document.getElementById("copy-sha")?.addEventListener("click", () =>
  copyText("shasum -a 256 -c SHA256SUMS.txt", "Copied SHA-256 verify command!")
);

// Theme toggle respecting system preference
const schemeMeta = document.querySelector('meta[name="color-scheme"]');
const osDark = window.matchMedia("(prefers-color-scheme: dark)");
document.getElementById("theme-toggle")?.addEventListener("click", () => {
  const cur = document.documentElement.dataset.theme || (osDark.matches ? "dark" : "light");
  const next = cur === "dark" ? "light" : "dark";
  document.documentElement.dataset.theme = next;
  if (schemeMeta) schemeMeta.content = next;
  try { localStorage.setItem("plm-color-scheme", next); } catch {}
  showToast(`Theme: ${next.toUpperCase()}`);
});

// Scroll progress & reveal fallbacks (Modern Web Guidance)
if (!CSS.supports?.("animation-timeline", "scroll()")) {
  const bar = document.getElementById("scroll-progress");
  window.addEventListener("scroll", () => {
    const max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    if (bar) bar.style.transform = `scaleX(${Math.min(1, window.scrollY / max)})`;
  }, { passive: true });
}
if (!REDUCED_MOTION && !CSS.supports?.("(animation-timeline: view()) and (animation-range: entry)")) {
  const items = document.querySelectorAll(".reveal");
  items.forEach((el) => el.classList.add("js-ready"));
  const io = new IntersectionObserver((entries) => {
    for (const en of entries) {
      if (en.isIntersecting) {
        en.target.classList.add("js-visible");
        io.unobserve(en.target);
      }
    }
  }, { threshold: 0.1 });
  items.forEach((el) => io.observe(el));
}

// Interactive Real App Screenshot Tabs
const CAPTIONS = {
  mac: "macOS Liquid Glass Dashboard — SwiftUI + Network.framework (real screenshot)",
  gif: "Live Android Companion Demo — Screen Mirroring, Touch Control & Sync",
  android: "Android Companion App — Kotlin Material UI (v1.0.0)",
  setup: "One-time Permission Checklist — Notification Listener, MediaProjection & Accessibility",
};
const capEl = document.getElementById("preview-caption");
document.querySelectorAll("[data-preview]").forEach((btn) => {
  btn.addEventListener("click", () => {
    const key = btn.dataset.preview;
    document.querySelectorAll("[data-preview]").forEach((b) => {
      const act = b === btn;
      b.classList.toggle("is-active", act);
      b.setAttribute("aria-selected", String(act));
    });
    document.querySelectorAll("[data-preview-img]").forEach((img) => {
      img.classList.toggle("is-active", img.dataset.previewImg === key);
    });
    if (capEl) capEl.textContent = CAPTIONS[key] || "";
  });
});

// Interactive 4-Port Protocol Inspector Terminal
const PROTO_LOGS = {
  "48721": {
    label: "tcp://_phonelink._tcp.local:48721 — Control & Messaging",
    text: `// Pairing handshake (6-digit PIN + UUID session token + PeerGuard IP gate)
> {"type":"pair_request","device":"Pixel / Galaxy","pin":"482913"}
< {"type":"pair_ok","token":"9f2b7c1a-...","ports":{"audio":48722,"files":48723,"mirror":48724}}

// Live notification + auto-OTP detection
> {"type":"notification","app":"Messages","title":"Bank Alert","otp":"849201"}
< [clipboard] auto-copied OTP 849201 · Privacy Lock ready`,
  },
  "48722": {
    label: "tcp://_phonelink._tcp.local:48722 — Two-Way Call Audio",
    text: `// Full-duplex 16 kHz, 16-bit mono PCM audio bridge
[PeerGuard] verified peer IP matches paired Control socket (48721)
[macOS]     AVAudioEngine inputTap -> 320-sample frames (20ms)
[Android]   AudioRecord / AudioTrack STREAM_VOICE_CALL active
[latency]   local LAN jitter < 18ms · 0 cloud hops`,
  },
  "48723": {
    label: "tcp://_phonelink._tcp.local:48723 — File & Photo Transfer",
    text: `// JSON header line followed by raw binary bytes (Mac <-> Android)
[PeerGuard] verified peer IP matches paired Control socket (48721)
> {"direction":"push","file_name":"IMG_20261223_0512.jpg","file_size":4404019,"mime_type":"image/jpeg"}
< [stream]  raw binary bytes -> ~/Downloads/PhoneLink/
[done]      transferred at full Wi-Fi throughput · zero cloud storage`,
  },
  "48724": {
    label: "tcp://_phonelink._tcp.local:48724 — 22 FPS Screen Mirroring",
    text: `// Length-prefixed JPEG frames from MediaProjection + Accessibility touch
[PeerGuard] verified peer IP matches paired Control socket (48721)
[stream]    4-byte BE frame len + JPEG payload · ~22 FPS steady
< [touch]   {"type":"input","action":"tap","x":0.52,"y":0.74}
< [nav]     {"type":"input","action":"global","key":"BACK"}`,
  },
};

const protoOut = document.getElementById("proto-output");
const protoLbl = document.getElementById("proto-label");
let activePort = "48721";
let typeTimer = null;

function showPort(port) {
  activePort = port;
  const entry = PROTO_LOGS[port];
  if (!entry || !protoOut) return;
  if (protoLbl) protoLbl.textContent = entry.label;
  clearInterval(typeTimer);
  if (REDUCED_MOTION) {
    protoOut.textContent = entry.text;
    return;
  }
  protoOut.textContent = "";
  let i = 0;
  typeTimer = setInterval(() => {
    i += 10;
    protoOut.textContent = entry.text.slice(0, i);
    if (i >= entry.text.length) clearInterval(typeTimer);
  }, 10);
}

showPort("48721");
document.querySelectorAll("[data-port]").forEach((card) => {
  card.addEventListener("click", () => {
    document.querySelectorAll("[data-port]").forEach((c) => c.classList.toggle("is-active", c === card));
    showPort(card.dataset.port);
  });
});
document.getElementById("copy-proto")?.addEventListener("click", () => {
  copyText(PROTO_LOGS[activePort]?.text || "", `Copied TCP ${activePort} protocol trace!`);
});
