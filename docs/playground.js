(() => {
  'use strict';
  if (window.__pgInit) return;
  window.__pgInit = true;

  const SITES = {
    portfolio: { n: 1, name: 'Portfolio Hub', url: 'https://satyamkumar.me/', stack: 'Vanilla ES2020, Liquid Glass CSS, Blood WASM' },
    wellbeing: { n: 2, name: 'Mac Digital Wellbeing', url: 'https://satyamkumar.me/mac-digital-wellbeing/', stack: 'Swift 6, IOKit, Blood 0.0.27 (2.0 KB WASM)' },
    maclink:   { n: 3, name: 'MacLink Hotspot', url: 'https://satyamkumar.me/maclink-hotspot/', stack: 'SwiftUI, AWDL/USB/LAN, C Proxy, Kotlin, Blood FSM' },
    phonelink: { n: 4, name: 'Phone Link for Mac', url: 'https://satyamkumar.me/phone-link-mac/', stack: 'SwiftUI, CryptoKit X25519/AES-256-GCM, BLE GATT, Kotlin' },
    tare:      { n: 5, name: 'Tare Suite', url: 'https://satyamkumar.me/tare-mac/', stack: 'Swift 6, CLI, Kotlin, Dry-Run Cache Analyzer' }
  };
  const KEYS = Object.keys(SITES);
  const CMDS = ['help', 'whoami', 'ls', 'projects', 'stack', 'stats', 'open', 'theme', 'sfx', 'replay', 'sudo', 'clear', 'exit'];
  const TOY_LABELS = { portfolio: 'sys.live', wellbeing: 'mWh.check', maclink: '5-mode.net', phonelink: 'x25519.step', tare: 'cache.dry' };
  const brand = (document.documentElement.dataset.brand || document.body?.dataset.brand || 'portfolio').toLowerCase();
  const activeBrand = SITES[brand] ? brand : 'portfolio';
  const reduced = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  let sfxOn = false, audioCtx = null, toastTimer = null, fpsRaf = null, stepTimer = null;
  let shellOpen = false, toyOpen = false;
  const hist = []; let hIdx = -1;
  const startedAt = Date.now();

  function tick(freq = 660, dur = 0.03) {
    if (!sfxOn) return;
    try {
      audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
      if (audioCtx.state === 'suspended') audioCtx.resume();
      const t = audioCtx.currentTime, osc = audioCtx.createOscillator(), g = audioCtx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, t);
      osc.frequency.exponentialRampToValueAtTime(freq * 0.52, t + dur);
      g.gain.setValueAtTime(0.045, t);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      osc.connect(g); g.connect(audioCtx.destination);
      osc.start(t); osc.stop(t + dur);
    } catch (_) {}
  }

  function toggleTheme() {
    const root = document.documentElement;
    const cur = root.dataset.theme || (window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark');
    const next = cur === 'dark' ? 'light' : 'dark';
    root.dataset.theme = next;
    tick(760, 0.03);
    return next;
  }

  function consoleEasterEgg() {
    const art = [
      '  ___   _ _____ __   __ _   __  __   __  __ ___ ',
      ' / __| /_\\_   _|\\ \\ / //_\\ |  \\/  | |  \\/  | __|',
      ' \\__ \\/ _ \\| |   \\ V // _ \\| |\\/| |_| |\\/| | _| ',
      ' |___/_/ \\_\\_|    |_|/_/ \\_\\_|  |_(_)_|  |_|___|'
    ].join('\n');
    console.log('%c' + art + '\n%c Native macOS + Android Systems | brand=' + activeBrand + ' | Type satyam.help() or press ~',
      'color:#3b82f6;font-weight:700;font-family:monospace', 'color:#34d399;font-family:monospace');
    window.satyam = {
      help: () => (console.log('%csatyam.{help, projects, hire, source, blood}()', 'color:#3b82f6;font-family:monospace'), 'Commands ready.'),
      projects: () => (console.table(SITES), SITES),
      hire: () => ({ status: 'OPEN_TO_BUILD', email: 'Satyamjha8424@gmail.com', site: 'https://satyamkumar.me', github: 'https://github.com/Satyamjha108' }),
      source: () => 'https://github.com/Satyamjha108',
      blood: () => ({ version: '0.0.27', wasmSize: '2.0 KB', usage: 'mac-digital-wellbeing engine + maclink bridge_fsm.blood' })
    };
  }

  function boot() {
    consoleEasterEgg();

    const modeEl = document.createElement('button');
    modeEl.className = 'pg-glass pg-mode pg-mono';
    modeEl.title = 'Press ? for Vim keys, ~ for shell';
    modeEl.innerHTML = '<i></i><span>NORMAL</span>';

    const dock = document.createElement('div');
    dock.className = 'pg-glass pg-dock';
    dock.innerHTML =
      `<button class="pg-chip" data-act="toy" title="Interactive proof (t)"><span class="pg-dot-live"></span>${TOY_LABELS[activeBrand]}</button>` +
      `<button class="pg-chip" data-act="sfx" title="Toggle micro-SFX (default OFF)">sfx:off</button>` +
      `<button class="pg-chip" data-act="shell" title="Open terminal (~ or /)">&gt;_</button>`;

    const toyEl = document.createElement('section');
    toyEl.className = 'pg-glass pg-toy';
    toyEl.setAttribute('aria-label', 'Interactive Proof');

    const shellEl = document.createElement('section');
    shellEl.className = 'pg-glass pg-shell';
    shellEl.setAttribute('aria-label', 'Developer Terminal');
    shellEl.innerHTML =
      `<div class="pg-term-bar"><div class="pg-lights"><span style="background:#ff5f56"></span><span style="background:#ffbd2e"></span><span style="background:#27c93f"></span></div>` +
      `<span class="pg-mono" style="font-size:11px;color:var(--pg-muted)">satyam@${activeBrand} ~ zsh</span>` +
      `<button class="pg-x" data-act="close-shell" aria-label="Close">x</button></div>` +
      `<div class="pg-log"></div>` +
      `<div class="pg-in-wrap"><span class="pg-mono" style="color:var(--pg-acc);font-size:12px">$</span>` +
      `<input class="pg-in" type="text" autocomplete="off" spellcheck="false" placeholder="type help (Tab to complete)"></div>`;

    const toastEl = document.createElement('div');
    toastEl.className = 'pg-glass pg-toast';
    toastEl.setAttribute('role', 'status');

    document.body.append(modeEl, dock, toyEl, shellEl, toastEl);

    const logEl = shellEl.querySelector('.pg-log');
    const inEl = shellEl.querySelector('.pg-in');
    const sfxBtn = dock.querySelector('[data-act="sfx"]');
    const toyBtn = dock.querySelector('[data-act="toy"]');
    const shBtn = dock.querySelector('[data-act="shell"]');

    function toast(msg, ms = 2400) {
      toastEl.textContent = msg;
      toastEl.classList.add('open');
      clearTimeout(toastTimer);
      toastTimer = setTimeout(() => toastEl.classList.remove('open'), ms);
    }

    function print(text, cls) {
      const line = document.createElement('div');
      if (cls) line.className = cls;
      line.textContent = text;
      logEl.appendChild(line);
      logEl.scrollTop = logEl.scrollHeight;
    }

    function setSfx(val) {
      sfxOn = val;
      sfxBtn.textContent = sfxOn ? 'sfx:on' : 'sfx:off';
      sfxBtn.classList.toggle('is-on', sfxOn);
      if (sfxOn) tick(880, 0.03);
      toast(sfxOn ? 'Micro-SFX enabled (30ms WebAudio)' : 'Micro-SFX muted');
    }

    function setModePill() {
      modeEl.classList.toggle('is-shell', shellOpen);
      modeEl.querySelector('span').textContent = shellOpen ? 'SHELL' : 'NORMAL';
    }

    function toggleShell(force) {
      shellOpen = typeof force === 'boolean' ? force : !shellOpen;
      if (shellOpen && toyOpen) toggleToy(false);
      shellEl.classList.toggle('open', shellOpen);
      shBtn.classList.toggle('is-on', shellOpen);
      setModePill();
      tick(shellOpen ? 720 : 520, 0.028);
      if (shellOpen) {
        if (!logEl.childElementCount) print(`satyamkumar.me interactive shell [${activeBrand}]. Type help or press Tab.`, 'dim');
        setTimeout(() => inEl.focus(), 40);
      } else inEl.blur();
    }

    function stopToyLoops() {
      if (fpsRaf) { cancelAnimationFrame(fpsRaf); fpsRaf = null; }
      if (stepTimer) { clearInterval(stepTimer); stepTimer = null; }
    }

    function toggleToy(force) {
      toyOpen = typeof force === 'boolean' ? force : !toyOpen;
      if (toyOpen && shellOpen) toggleShell(false);
      toyEl.classList.toggle('open', toyOpen);
      toyBtn.classList.toggle('is-on', toyOpen);
      tick(toyOpen ? 700 : 500, 0.028);
      stopToyLoops();
      if (toyOpen) mountToy();
    }

    function mountToy(autoReplay = false) {
      stopToyLoops();
      if (activeBrand === 'portfolio') {
        toyEl.innerHTML = `<div class="pg-head"><span class="pg-title">Live Telemetry + Runner</span><button class="pg-x" data-close>x</button></div>` +
          `<div class="pg-stat pg-mono">FPS: <b id="pg-fps">60</b> | Uptime: <b id="pg-up">00:00</b> | Nodes: <b>5 apps</b></div>` +
          `<div class="pg-pills">${['whoami', 'projects', 'stack', 'sudo hire-me'].map((c) => `<button class="pg-pill" data-run="${c}">$ ${c}</button>`).join('')}</div>`;
        let frames = 0, last = performance.now();
        const loop = (now) => {
          frames++;
          if (now - last >= 500) {
            const fpsEl = toyEl.querySelector('#pg-fps'), upEl = toyEl.querySelector('#pg-up');
            if (fpsEl) fpsEl.textContent = String(Math.round((frames * 1000) / (now - last)));
            const s = Math.floor((Date.now() - startedAt) / 1000);
            if (upEl) upEl.textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
            frames = 0; last = now;
          }
          fpsRaf = requestAnimationFrame(loop);
        };
        fpsRaf = requestAnimationFrame(loop);
      } else if (activeBrand === 'wellbeing') {
        toyEl.innerHTML = `<div class="pg-head"><span class="pg-title">mWh Watt-Budget Proof</span><button class="pg-x" data-close>x</button></div>` +
          `<div class="pg-row pg-mono"><span>Idle</span><span id="w-v0">1200 mWh</span></div><input class="pg-range" id="w-r0" type="range" min="200" max="2500" value="1200">` +
          `<div class="pg-row pg-mono"><span>App</span><span id="w-v1">3400 mWh</span></div><input class="pg-range" id="w-r1" type="range" min="500" max="6000" value="3400">` +
          `<div class="pg-row pg-mono"><span>Display</span><span id="w-v2">1800 mWh</span></div><input class="pg-range" id="w-r2" type="range" min="400" max="4000" value="1800">` +
          `<div class="pg-bar"><span id="w-b0" style="background:#3e9b6e"></span><span id="w-b1" style="background:#d47452"></span><span id="w-b2" style="background:#3b82f6"></span></div>` +
          `<div class="pg-stat pg-mono" id="w-out"></div>`;
        const upd = () => {
          const v = [0, 1, 2].map((i) => +toyEl.querySelector('#w-r' + i).value);
          const tot = v[0] + v[1] + v[2];
          v.forEach((n, i) => {
            toyEl.querySelector('#w-v' + i).textContent = `${n} mWh`;
            toyEl.querySelector('#w-b' + i).style.width = `${(n / tot) * 100}%`;
          });
          toyEl.querySelector('#w-out').textContent = `Total: ${tot} mWh | OK: Idle+App+Display === ${tot} (0 drift)`;
        };
        toyEl.querySelectorAll('.pg-range').forEach((r) => r.addEventListener('input', () => { upd(); tick(540, 0.015); }));
        upd();
      } else if (activeBrand === 'maclink') {
        const modes = [
          { k: 'AWDL', iface: 'awdl0', rtt: '0.8 ms', rate: '5 GHz P2P', spd: '0.7s', col: '#f04a2e' },
          { k: 'USB', iface: 'cdc-ncm', rtt: '0.4 ms', rate: 'Wired', spd: '0.5s', col: '#f59e0b' },
          { k: 'LAN', iface: 'en0:8888', rtt: '1.4 ms', rate: 'C Proxy', spd: '0.95s', col: '#32ade6' },
          { k: 'USB-IN', iface: 'adb rev', rtt: '0.6 ms', rate: 'Mac -> Phone', spd: '1.15s', col: '#34d399' },
          { k: 'Stock', iface: 'wlan0', rtt: 'clean', rate: 'Restored', spd: '1.8s', col: '#818cf8' }
        ];
        toyEl.innerHTML = `<div class="pg-head"><span class="pg-title">5-Mode Packet Path</span><button class="pg-x" data-close>x</button></div>` +
          `<div class="pg-pills">${modes.map((m, i) => `<button class="pg-pill${i === 0 ? ' active' : ''}" data-m="${i}">${m.k}</button>`).join('')}</div>` +
          `<svg class="pg-svg" viewBox="0 0 320 44" aria-hidden="true"><rect x="4" y="10" width="54" height="24" rx="7" fill="var(--pg-well)" stroke="var(--pg-border)"/>` +
          `<text x="31" y="26" text-anchor="middle" fill="var(--pg-ink)" font-size="10" font-family="monospace">MAC</text>` +
          `<line x1="62" y1="22" x2="258" y2="22" stroke="var(--pg-border)" stroke-dasharray="4 4"/>` +
          `<circle class="pg-hop" id="ml-d1" cx="62" cy="22" r="4" fill="#f04a2e"/><circle class="pg-hop" id="ml-d2" cx="62" cy="22" r="3" fill="#f04a2e" style="animation-delay:0.35s"/>` +
          `<rect x="262" y="10" width="54" height="24" rx="7" fill="var(--pg-well)" stroke="var(--pg-border)"/>` +
          `<text x="289" y="26" text-anchor="middle" fill="var(--pg-ink)" font-size="10" font-family="monospace">PHONE</text></svg>` +
          `<div class="pg-stat pg-mono" id="ml-out"></div>`;
        const sel = (idx) => {
          const m = modes[idx];
          toyEl.querySelectorAll('[data-m]').forEach((b, i) => b.classList.toggle('active', i === idx));
          ['#ml-d1', '#ml-d2'].forEach((id) => { const el = toyEl.querySelector(id); el.setAttribute('fill', m.col); el.style.setProperty('--pg-spd', m.spd); });
          toyEl.querySelector('#ml-out').textContent = `${m.k} (${m.iface}) | RTT ${m.rtt} | ${m.rate}`;
        };
        toyEl.querySelectorAll('[data-m]').forEach((b) => b.addEventListener('click', () => { sel(+b.dataset.m); tick(740, 0.025); }));
        sel(0);
        if (autoReplay) { let i = 0; stepTimer = setInterval(() => { i = (i + 1) % modes.length; sel(i); if (i === 0) stopToyLoops(); }, 650); }
      } else if (activeBrand === 'phonelink') {
        const steps = [
          { t: '1. X25519', d: 'Ephemeral Curve25519 keypair generated' },
          { t: '2. ECDH', d: '32-byte shared secret derived over TCP 48721' },
          { t: '3. HKDF', d: 'HKDF-SHA256 expands directional TX/RX session keys' },
          { t: '4. AES-GCM', d: 'AES-256-GCM active (96-bit nonce, 128-bit auth tag)' }
        ];
        toyEl.innerHTML = `<div class="pg-head"><span class="pg-title">SecureChannel v2 Handshake</span><button class="pg-x" data-close>x</button></div>` +
          `<div class="pg-pills">${steps.map((s, i) => `<button class="pg-pill" data-s="${i}">${s.t}</button>`).join('')}<button class="pg-pill" id="pl-rep">Replay</button></div>` +
          `<div class="pg-stat pg-mono" id="pl-out"></div>`;
        const show = (i) => {
          toyEl.querySelectorAll('[data-s]').forEach((b, idx) => b.classList.toggle('active', idx <= i));
          toyEl.querySelector('#pl-out').textContent = `[Step ${i + 1}/4] ${steps[i].d}`;
        };
        const replay = () => {
          stopToyLoops(); let i = 0; show(0); tick(620, 0.025);
          stepTimer = setInterval(() => { i++; if (i >= steps.length) { stopToyLoops(); return; } show(i); tick(620 + i * 90, 0.025); }, reduced() ? 180 : 520);
        };
        toyEl.querySelectorAll('[data-s]').forEach((b) => b.addEventListener('click', () => { stopToyLoops(); show(+b.dataset.s); tick(700, 0.022); }));
        toyEl.querySelector('#pl-rep').addEventListener('click', replay);
        autoReplay ? replay() : show(3);
      } else {
        const items = [['~/Library/Caches', 12.4], ['Ollama Blobs', 18.6], ['Xcode DerivedData', 14.2]];
        toyEl.innerHTML = `<div class="pg-head"><span class="pg-title">Dry-Run Cache Reclaimer</span><button class="pg-x" data-close>x</button></div>` +
          items.map(([n, max], i) => `<div class="pg-row pg-mono"><span>${n}</span><span id="tr-v${i}">${(max * 0.6).toFixed(1)} GiB</span></div>` +
            `<input class="pg-range" id="tr-r${i}" type="range" min="0" max="${max}" step="0.2" value="${(max * 0.6).toFixed(1)}">`).join('') +
          `<div class="pg-row" style="margin-top:8px"><div class="pg-stat pg-mono" style="flex:1">Saved: <b id="tr-sum">0.0 GiB</b> (dry-run)</div>` +
          `<button class="pg-pill active" id="tr-go">Scan</button></div>`;
        const calc = () => {
          let tot = 0;
          items.forEach((_, i) => { const v = +toyEl.querySelector('#tr-r' + i).value; tot += v; toyEl.querySelector('#tr-v' + i).textContent = `${v.toFixed(1)} GiB`; });
          toyEl.querySelector('#tr-sum').textContent = `${tot.toFixed(1)} GiB`;
          return tot;
        };
        const scan = () => {
          const target = calc();
          if (reduced()) return toast(`Dry-run ready: ${target.toFixed(1)} GiB reclaimable`);
          let cur = 0; stopToyLoops();
          stepTimer = setInterval(() => {
            cur = Math.min(target, cur + target / 12);
            toyEl.querySelector('#tr-sum').textContent = `${cur.toFixed(1)} GiB`;
            if (cur >= target) { stopToyLoops(); tick(840, 0.03); toast(`Dry-run verified: ${target.toFixed(1)} GiB safe to reclaim`); }
          }, 30);
        };
        toyEl.querySelectorAll('.pg-range').forEach((r) => r.addEventListener('input', () => { calc(); tick(560, 0.015); }));
        toyEl.querySelector('#tr-go').addEventListener('click', scan);
        calc();
        if (autoReplay) scan();
      }
      toyEl.querySelector('[data-close]')?.addEventListener('click', () => toggleToy(false));
      toyEl.querySelectorAll('[data-run]').forEach((b) => b.addEventListener('click', () => { toggleShell(true); runCmd(b.dataset.run); }));
    }

    function runCmd(raw) {
      const line = raw.trim();
      if (!line) return;
      hist.unshift(line); hIdx = -1;
      print(`$ ${esc(line)}`, 'acc');
      const [cmd, ...args] = line.split(/\s+/);
      const arg = (args[0] || '').toLowerCase();
      tick(680, 0.024);

      switch (cmd.toLowerCase()) {
        case 'help':
          print('Commands: whoami, ls, projects, stack, stats, open <site>, theme, sfx, replay, sudo hire-me, clear, exit');
          break;
        case 'whoami':
          print('Satyam Kumar - Systems & Native App Engineer (macOS SwiftUI, Android Kotlin, Local AI, Blood 0.0.27).');
          break;
        case 'ls':
          print(KEYS.map((k) => k === activeBrand ? `${k}/ *` : `${k}/`).join('   '), 'ok');
          break;
        case 'projects':
          KEYS.forEach((k) => print(`[${SITES[k].n}] ${k} - ${SITES[k].name}`));
          break;
        case 'stack':
          print(`${activeBrand}: ${SITES[activeBrand].stack}`, 'ok');
          break;
        case 'stats':
          print(`brand=${activeBrand} | theme=${document.documentElement.dataset.theme || 'system'} | sfx=${sfxOn ? 'on' : 'off'} | viewport=${innerWidth}x${innerHeight}`);
          break;
        case 'open':
          if (SITES[arg]) {
            print(`Navigating to ${SITES[arg].url} ...`, 'ok');
            setTimeout(() => { window.location.href = SITES[arg].url; }, 160);
          } else print(`Usage: open <${KEYS.join('|')}>`);
          break;
        case 'theme':
          print(`Switched theme to ${toggleTheme()}.`, 'ok');
          break;
        case 'sfx':
          setSfx(!sfxOn);
          print(`WebAudio micro-SFX: ${sfxOn ? 'ON' : 'OFF'}`, 'ok');
          break;
        case 'replay':
          toggleShell(false); toggleToy(true); mountToy(true);
          break;
        case 'sudo':
          if (args.join(' ').toLowerCase() === 'hire-me') {
            print('[sudo] password for recruiter: ********', 'dim');
            print('Access Denied: user is not in the sudoers file. Direct route unlocked:', 'acc');
            print('Email:  Satyamjha8424@gmail.com\nGitHub: https://github.com/Satyamjha108', 'ok');
          } else print('sudo: try sudo hire-me');
          break;
        case 'clear':
          logEl.textContent = '';
          break;
        case 'exit':
          toggleShell(false);
          break;
        default:
          print(`zsh: command not found: ${cmd}. Type help.`);
      }
    }

    inEl.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { runCmd(inEl.value); inEl.value = ''; }
      else if (e.key === 'Escape') { e.preventDefault(); toggleShell(false); }
      else if (e.key === 'ArrowUp' && hist.length) { e.preventDefault(); hIdx = Math.min(hist.length - 1, hIdx + 1); inEl.value = hist[hIdx]; }
      else if (e.key === 'ArrowDown') { e.preventDefault(); hIdx = Math.max(-1, hIdx - 1); inEl.value = hIdx < 0 ? '' : hist[hIdx]; }
      else if (e.key === 'Tab') {
        e.preventDefault();
        const parts = inEl.value.trimStart().split(/\s+/);
        if (parts.length === 1) {
          const hit = CMDS.find((c) => c.startsWith(parts[0].toLowerCase()));
          if (hit) inEl.value = hit + (hit === 'open' || hit === 'sudo' ? ' ' : '');
        } else if (parts[0] === 'open') {
          const hit = KEYS.find((k) => k.startsWith((parts[1] || '').toLowerCase()));
          if (hit) inEl.value = 'open ' + hit;
        } else if (parts[0] === 'sudo' && 'hire-me'.startsWith((parts[1] || '').toLowerCase())) {
          inEl.value = 'sudo hire-me';
        }
        tick(780, 0.018);
      }
    });

    dock.addEventListener('click', (e) => {
      const btn = e.target.closest('[data-act]');
      if (!btn) return;
      if (btn.dataset.act === 'shell') toggleShell();
      else if (btn.dataset.act === 'toy') toggleToy();
      else if (btn.dataset.act === 'sfx') setSfx(!sfxOn);
    });
    modeEl.addEventListener('click', () => toast('Keys: j/k scroll | g/G top/end | 1-5 sites | ~ or / shell | t toy', 3200));
    shellEl.querySelector('[data-act="close-shell"]').addEventListener('click', () => toggleShell(false));
    document.addEventListener('copy', () => { toast('Copied to clipboard'); tick(820, 0.028); });

    document.addEventListener('keydown', (e) => {
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const tag = document.activeElement?.tagName;
      const editing = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || document.activeElement?.isContentEditable;
      if (e.key === 'Escape') { if (shellOpen) toggleShell(false); else if (toyOpen) toggleToy(false); return; }
      if (editing) return;
      if (e.key === '`' || e.key === '~' || e.key === '/') { e.preventDefault(); toggleShell(true); }
      else if (e.key === 't') { e.preventDefault(); toggleToy(); }
      else if (e.key === 'j' || e.key === 'k') { window.scrollBy({ top: e.key === 'j' ? 220 : -220, behavior: reduced() ? 'auto' : 'smooth' }); }
      else if (e.key === 'g') { window.scrollTo({ top: 0, behavior: reduced() ? 'auto' : 'smooth' }); }
      else if (e.key === 'G') { window.scrollTo({ top: document.documentElement.scrollHeight, behavior: reduced() ? 'auto' : 'smooth' }); }
      else if (e.key === '?') { toast('Keys: j/k scroll | g/G top/end | 1-5 sites | / or ~ shell | t toy', 3400); }
      else if (e.key >= '1' && e.key <= '5') {
        const key = KEYS[+e.key - 1];
        if (key === activeBrand) toast(`Already on [${e.key}] ${SITES[key].name}`);
        else { toast(`Jumping to [${e.key}] ${SITES[key].name}...`); setTimeout(() => { window.location.href = SITES[key].url; }, 180); }
      }
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
