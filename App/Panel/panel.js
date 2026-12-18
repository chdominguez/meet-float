// Panel UI running inside the native floating NSPanel (WKWebView).
// Receives Meet state + video from the Safari extension (via the app's WS bridge)
// and sends commands back.
'use strict';

const MAX_SLOTS = 4;
const RTC_TIMEOUT_MS = 6000;

const $ = (id) => document.getElementById(id);
const post = (m) => window.webkit.messageHandlers.bridge.postMessage(JSON.stringify(m));

const ui = {
  extConnected: false,
  panelVisible: false,
  state: null,          // last Meet state from content script
  streaming: null,      // null | 'rtc' | 'jpeg'
  rtcConnected: false,
  rtcFailed: false,     // sticky for this extension connection → use jpeg
  hideSelf: localStorage.getItem('hideSelf') === '1',
};

let pc = null;
let pendingIce = [];
let rtcTimer = null;

// ---------- icons (inline SVG, stroke = currentColor) ----------
const SLASH = '<path d="M3 3l18 18"/>';
const ICON_PATHS = {
  mic:   '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/>',
  cam:   '<rect x="2.5" y="6.5" width="13" height="11" rx="2"/><path d="M15.5 10.5l6-3.5v10l-6-3.5z"/>',
  hand:  '<path d="M7 12V6.5a1.5 1.5 0 0 1 3 0V11M10 11V4.5a1.5 1.5 0 0 1 3 0V11M13 11V5.5a1.5 1.5 0 0 1 3 0V12M16 12V8.5a1.5 1.5 0 0 1 3 0V14a7 7 0 0 1-7 7h-.5a6 6 0 0 1-5-2.7L4 14.2a1.5 1.5 0 0 1 2.4-1.8L7 13.5"/>',
  cc:    '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M10.5 10H9a1.5 1.5 0 0 0-1.5 1.5v1A1.5 1.5 0 0 0 9 14h1.5M16.5 10H15a1.5 1.5 0 0 0-1.5 1.5v1A1.5 1.5 0 0 0 15 14h1.5"/>',
  self:  '<circle cx="12" cy="8" r="4"/><path d="M4.5 20.5a7.5 7.5 0 0 1 15 0"/>',
  back:  '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 8.5h18M10 15l4-4M10.5 11H14v3.5"/>',
  leave: '<path d="M2.5 14.5c5.2-4.7 13.8-4.7 19 0l-2.3 2.6-3.4-1.3v-2.6a11.5 11.5 0 0 0-7.6 0v2.6l-3.4 1.3z" fill="currentColor" stroke="none"/>',
};
function icon(name, slashed) {
  return `<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${ICON_PATHS[name]}${slashed ? SLASH : ''}</svg>`;
}
['hand', 'cc', 'back', 'leave'].forEach((id) => { document.getElementById(id).innerHTML = icon(id); });

// ---------- tiles ----------
const grid = $('grid');
const tiles = [];
for (let i = 0; i < MAX_SLOTS; i++) {
  const el = document.createElement('div');
  el.className = 'tile';
  const v = document.createElement('video');
  v.autoplay = true; v.muted = true; v.playsInline = true;
  const n = document.createElement('div');
  n.className = 'name';
  el.append(v, n);
  grid.append(el);
  tiles.push({ el, video: v, name: n });
}

// ---------- stream lifecycle ----------
function wantStream() {
  return ui.panelVisible && ui.extConnected && ui.state && ui.state.inCall;
}

function reconcileStream() {
  if (wantStream() && !ui.streaming) startStream(ui.rtcFailed ? 'jpeg' : 'rtc');
  else if (!wantStream() && ui.streaming) stopStream(true);
}

function startStream(mode) {
  ui.streaming = mode;
  document.body.classList.toggle('jpeg', mode === 'jpeg');
  post({ type: 'startStream', mode, hideSelf: ui.hideSelf });
  if (mode === 'rtc') {
    clearTimeout(rtcTimer);
    rtcTimer = setTimeout(() => {
      if (!ui.rtcConnected && ui.streaming === 'rtc') {
        console.warn('WebRTC did not connect; falling back to JPEG frames');
        ui.rtcFailed = true;
        stopStream(true);
        startStream('jpeg');
      }
    }, RTC_TIMEOUT_MS);
  }
  render();
}

function stopStream(notify) {
  if (notify) post({ type: 'stopStream' });
  clearTimeout(rtcTimer);
  teardownPc();
  ui.streaming = null;
  $('jpeg').removeAttribute('src');
  document.body.classList.remove('jpeg');
  render();
}

function teardownPc() {
  if (pc) { try { pc.close(); } catch (_) {} }
  pc = null; pendingIce = []; ui.rtcConnected = false;
  tiles.forEach((t) => { t.video.srcObject = null; });
}

async function onRtc(payload) {
  try {
    if (payload.sdp) {
      if (payload.sdp.type !== 'offer') return;
      teardownPc();
      pc = new RTCPeerConnection({ iceServers: [] });
      pc.onicecandidate = (e) => post({ type: 'rtc', payload: { candidate: e.candidate ? e.candidate.toJSON() : null } });
      pc.onconnectionstatechange = () => {
        ui.rtcConnected = pc && pc.connectionState === 'connected';
        if (pc && pc.connectionState === 'failed' && ui.streaming === 'rtc') {
          ui.rtcFailed = true; stopStream(true); startStream('jpeg');
        }
        render();
      };
      pc.ontrack = (e) => {
        const slot = Number(e.transceiver && e.transceiver.mid);
        const t = tiles[Number.isInteger(slot) ? slot : 0];
        if (t) { t.video.srcObject = new MediaStream([e.track]); t.video.play().catch(() => {}); }
      };
      await pc.setRemoteDescription(payload.sdp);
      const answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      post({ type: 'rtc', payload: { sdp: { type: pc.localDescription.type, sdp: pc.localDescription.sdp } } });
      for (const c of pendingIce) await pc.addIceCandidate(c).catch(() => {});
      pendingIce = [];
    } else if ('candidate' in payload) {
      if (!payload.candidate) return;
      if (pc && pc.remoteDescription) await pc.addIceCandidate(payload.candidate).catch(() => {});
      else pendingIce.push(payload.candidate);
    }
  } catch (err) {
    console.error('rtc error', err);
  }
}

// ---------- render ----------
function render() {
  const s = ui.state || {};
  const parts = Array.isArray(s.participants) ? s.participants : [];
  let count = 0;
  tiles.forEach((t, i) => {
    const p = parts[i];
    const show = ui.streaming === 'rtc' && p && !(ui.hideSelf && p.self);
    t.el.classList.toggle('on', !!show);
    t.el.classList.toggle('self', !!(p && p.self));
    t.name.textContent = p ? (p.self ? `${p.name || 'You'} (you)` : (p.name || 'Participant')) : '';
    if (show) count++;
  });
  grid.className = 'n' + Math.max(1, Math.min(4, count));

  const hasVideo = (ui.streaming === 'rtc' && ui.rtcConnected && count > 0) ||
                   (ui.streaming === 'jpeg' && $('jpeg').getAttribute('src'));
  document.body.classList.toggle('has-video', !!hasVideo);
  document.body.classList.toggle('no-video', !hasVideo);

  $('emptyText').textContent =
    !ui.extConnected ? 'Safari extension not connected — open Safari and enable “Meet Float”.' :
    !s.inCall ? 'Not in a Google Meet call.' :
    ui.streaming === 'rtc' && !ui.rtcConnected ? 'Connecting video…' :
    'No participant video (cameras off).';

  setToggle('mic', s.mic);
  setToggle('cam', s.cam);
  setActive('hand', s.hand);
  setActive('cc', s.captions);
  $('self').classList.toggle('off', ui.hideSelf);
  setIcon('self', ui.hideSelf);
  ['back', 'leave'].forEach((id) => { $(id).disabled = !s.inCall; });

  const health = s.health ? Object.entries(s.health).filter(([, ok]) => !ok).map(([k]) => k) : [];
  $('status').textContent = [
    ui.extConnected ? null : 'ext offline',
    ui.streaming === 'rtc' ? (ui.rtcConnected ? 'WebRTC' : 'WebRTC…') : ui.streaming === 'jpeg' ? 'JPEG' : null,
    health.length ? 'missing: ' + health.join(', ') : null,
  ].filter(Boolean).join(' · ');
}

function setIcon(id, slashed) {
  const b = $(id);
  if (b.dataset.icon === String(!!slashed)) return;   // avoid re-rendering SVG every frame
  b.dataset.icon = String(!!slashed);
  b.innerHTML = icon(id, slashed);
}
function setToggle(id, on) {
  const b = $(id);
  b.disabled = on === null || on === undefined;
  setIcon(id, on === false);
  b.classList.toggle('off', on === false);
}
function setActive(id, on) {
  const b = $(id);
  b.disabled = on === null || on === undefined;
  b.classList.toggle('active', !!on);
}

// ---------- controls ----------
const cmd = (name, extra) => post({ type: 'command', name, ...extra });
$('mic').onclick = () => cmd('toggleMic');
$('cam').onclick = () => cmd('toggleCam');
$('hand').onclick = () => cmd('toggleHand');
$('cc').onclick = () => cmd('toggleCaptions');
$('back').onclick = () => cmd('focusTab');
$('leave').onclick = () => cmd('leave');
$('self').onclick = () => {
  ui.hideSelf = !ui.hideSelf;
  localStorage.setItem('hideSelf', ui.hideSelf ? '1' : '0');
  cmd('setHideSelf', { value: ui.hideSelf });
  render();
};

// ---------- inbound from app ----------
window.bridgeReceive = (json) => {
  let m;
  try { m = JSON.parse(json); } catch (_) { return; }
  switch (m.type) {
    case 'panelVisible':
      ui.panelVisible = m.visible; break;
    case 'extConnected':
      ui.extConnected = m.connected;
      ui.rtcFailed = false;
      if (!m.connected) { ui.state = null; stopStream(false); }
      break;
    case 'state':
      ui.extConnected = true;
      ui.state = m.state; break;
    case 'noCall':
      ui.state = null; stopStream(false); break;
    case 'streamEnded':   // content script reloaded / tab switched
      stopStream(false); break;
    case 'rtc':
      onRtc(m.payload); return;
    case 'demo':          // dev tool (scripts/fake_extension.swift): keep the control bar visible
      document.body.classList.add('pinned'); break;
    case 'frame':
      if (ui.streaming === 'jpeg') { $('jpeg').src = m.data; }
      break;
  }
  reconcileStream();
  render();
};

render();
post({ type: 'ready' });
