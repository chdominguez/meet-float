// Content script on meet.google.com.
// - Reports call state (in call, mic/cam/hand/captions, participants) to the app.
// - Streams participant video to the floating panel: WebRTC (per-participant
//   tracks, re-sent over loopback) or JPEG composite frames as a fallback.
// - Executes commands from the panel by pressing Meet's own buttons.
'use strict';

(() => {
  if (window.__meetFloatLoaded) return;
  window.__meetFloatLoaded = true;

  const api = globalThis.browser || globalThis.chrome;
  const S = window.MeetSelectors;
  const MAX_SLOTS = 4;
  const JPEG_FPS = 12;

  let port = null;
  let hideSelf = false;

  // ---------- port to background ----------
  function connect() {
    try {
      port = api.runtime.connect({ name: 'meet' });
    } catch (_) {
      setTimeout(connect, 2000);
      return;
    }
    port.onMessage.addListener(onMessage);
    port.onDisconnect.addListener(() => {
      port = null;
      stopStream();           // background (or app) went away
      setTimeout(connect, 1000);
    });
    lastSent = '';
    sendState(true);
  }

  function send(m) {
    if (!port) return;
    try { port.postMessage(m); } catch (_) {}
  }

  function onMessage(m) {
    switch (m.type) {
      case 'command': runCommand(m); break;
      case 'startStream':
        hideSelf = !!m.hideSelf;
        m.mode === 'jpeg' ? startJpeg() : startRtc();
        break;
      case 'stopStream': stopStream(); break;
      case 'rtc': onRtc(m.payload); break;
      case 'tick': jpegTick(); break;
    }
  }

  // ---------- commands ----------
  function press(el) {
    if (!el) return false;
    const o = { bubbles: true, cancelable: true, view: window };
    el.dispatchEvent(new PointerEvent('pointerdown', o));
    el.dispatchEvent(new MouseEvent('mousedown', o));
    el.dispatchEvent(new PointerEvent('pointerup', o));
    el.dispatchEvent(new MouseEvent('mouseup', o));
    el.click();
    return true;
  }

  function runCommand(m) {
    const ok = (() => {
      switch (m.name) {
        case 'toggleMic': return press(S.micButton());
        case 'toggleCam': return press(S.camButton());
        case 'toggleHand': return press(S.handButton());
        case 'toggleCaptions': return press(S.captionsButton());
        case 'leave': return press(S.leaveButton());
        case 'setHideSelf': hideSelf = !!m.value; return true;
        default: return false;
      }
    })();
    if (!ok) console.warn('[MeetFloat] command failed (control not found):', m.name);
    // Meet updates aria-labels asynchronously; report the new state soon after.
    setTimeout(() => sendState(true), 150);
    setTimeout(() => sendState(true), 600);
  }

  // ---------- participant discovery ----------
  /** slot index -> track id currently assigned (keeps tiles from jumping around). */
  let slotTrackIds = new Array(MAX_SLOTS).fill(null);
  let slotInfo = new Array(MAX_SLOTS).fill(null);
  let slotTiles = new Array(MAX_SLOTS).fill(null);

  function collectTiles() {
    const seen = new Set();
    const out = [];
    for (const v of document.querySelectorAll('video')) {
      const ms = v.srcObject;
      if (!ms || typeof ms.getVideoTracks !== 'function') continue;
      const track = ms.getVideoTracks().find((t) => t.readyState === 'live' && !t.muted);
      if (!track || seen.has(track.id) || v.videoWidth === 0) continue;
      seen.add(track.id);
      const r = v.getBoundingClientRect();
      out.push({ video: v, track, name: S.nameFor(v), self: S.isSelf(v), area: r.width * r.height });
    }
    // Biggest tiles first (Meet enlarges the active speaker); always keep self if present.
    const others = out.filter((t) => !t.self).sort((a, b) => b.area - a.area);
    const self = out.find((t) => t.self);
    const picked = others.slice(0, self ? MAX_SLOTS - 1 : MAX_SLOTS);
    if (self) picked.push(self);
    return picked;
  }

  /** Assign tiles to stable slots. Returns true if any slot's track changed. */
  function assignSlots() {
    const tiles = collectTiles();
    const byId = new Map(tiles.map((t) => [t.track.id, t]));
    const next = new Array(MAX_SLOTS).fill(null);
    // keep existing assignments
    slotTrackIds.forEach((id, i) => { if (id && byId.has(id)) { next[i] = byId.get(id); byId.delete(id); } });
    // fill gaps
    for (const t of byId.values()) {
      const free = next.indexOf(null);
      if (free === -1) break;
      next[free] = t;
    }
    let changed = false;
    next.forEach((t, i) => {
      const id = t ? t.track.id : null;
      if (id !== slotTrackIds[i]) changed = true;
      slotTrackIds[i] = id;
      slotTiles[i] = t;
      slotInfo[i] = t ? { name: t.name, self: t.self } : null;
    });
    return changed;
  }

  // ---------- state reporting ----------
  let lastSent = '';
  let lastSentAt = 0;

  function readState() {
    return {
      inCall: S.inCall(),
      mic: S.micOn(),
      cam: S.camOn(),
      hand: S.handRaised(),
      captions: S.captionsOn(),
      visible: document.visibilityState === 'visible',
      participants: slotInfo,
      health: S.health(),
      title: document.title,
    };
  }

  function sendState(force) {
    const state = readState();
    const json = JSON.stringify(state);
    const now = Date.now();
    if (!force && json === lastSent && now - lastSentAt < 2000) return;
    lastSent = json;
    lastSentAt = now;
    send({ type: 'state', state });
  }

  let moPending = false;
  new MutationObserver(() => {
    if (moPending) return;
    moPending = true;
    setTimeout(() => { moPending = false; sendState(false); }, 250);
  }).observe(document.body, { subtree: true, childList: true, attributes: true,
    attributeFilter: ['aria-label', 'data-is-muted', 'aria-pressed'] });

  document.addEventListener('visibilitychange', () => sendState(true));

  // 1s housekeeping: participant slots + heartbeat (keeps the background page alive).
  setInterval(async () => {
    const changed = assignSlots();
    if (changed && pc) await applyTracks();
    sendState(changed);
  }, 1000);

  // Diagnostics for the app log (selector tuning): labels + video stats every 10s.
  setInterval(() => {
    const vids = [...document.querySelectorAll('video')].map((v) => ({
      w: v.videoWidth, h: v.videoHeight,
      tracks: v.srcObject && v.srcObject.getVideoTracks ? v.srcObject.getVideoTracks().map((t) => `${t.readyState}${t.muted ? '/muted' : ''}`) : null,
      name: S.nameFor(v), self: S.isSelf(v),
    }));
    send({ type: 'debug', labels: S.dumpLabels(), videos: vids, rtc: pc ? pc.connectionState : null, jpeg: jpegOn });
  }, 10000);

  // ---------- WebRTC sender ----------
  let pc = null;
  let transceivers = [];

  async function startRtc() {
    stopStream();
    pc = new RTCPeerConnection({ iceServers: [] });
    transceivers = Array.from({ length: MAX_SLOTS }, () => pc.addTransceiver('video', { direction: 'sendonly' }));
    pc.onicecandidate = (e) => send({ type: 'rtc', payload: { candidate: e.candidate ? e.candidate.toJSON() : null } });
    pc.onconnectionstatechange = () => send({ type: 'rtcState', state: pc && pc.connectionState });
    assignSlots();
    await applyTracks();
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    send({ type: 'rtc', payload: { sdp: { type: pc.localDescription.type, sdp: pc.localDescription.sdp } } });
    sendState(true);
  }

  async function applyTracks() {
    if (!pc) return;
    await Promise.all(transceivers.map((tr, i) => {
      const t = slotTiles[i];
      const track = t ? t.track : null;
      if (tr.sender.track === track) return null;
      return tr.sender.replaceTrack(track).catch((e) => console.warn('[MeetFloat] replaceTrack', e));
    }));
  }

  async function onRtc(payload) {
    if (!pc) return;
    try {
      if (payload.sdp && payload.sdp.type === 'answer') await pc.setRemoteDescription(payload.sdp);
      else if (payload.candidate) await pc.addIceCandidate(payload.candidate);
    } catch (e) {
      console.warn('[MeetFloat] rtc', e);
    }
  }

  // ---------- JPEG fallback ----------
  let canvas = null;
  let ctx = null;
  let jpegOn = false;
  let encoding = false;

  function startJpeg() {
    stopStream();
    canvas = canvas || Object.assign(document.createElement('canvas'), { width: 960, height: 540 });
    ctx = canvas.getContext('2d');
    jpegOn = true;
    send({ type: 'wantTicks', fps: JPEG_FPS });
  }

  function jpegTick() {
    if (!jpegOn || encoding) return;
    drawComposite();
    encoding = true;
    canvas.toBlob((blob) => {
      if (!blob || !jpegOn) { encoding = false; return; }
      const r = new FileReader();
      r.onload = () => { encoding = false; send({ type: 'frame', data: r.result }); };
      r.onerror = () => { encoding = false; };
      r.readAsDataURL(blob);
    }, 'image/jpeg', 0.7);
  }

  function drawComposite() {
    const W = canvas.width, H = canvas.height;
    ctx.fillStyle = '#000';
    ctx.fillRect(0, 0, W, H);
    const tiles = slotTiles.filter((t) => t && !(hideSelf && t.self));
    const n = tiles.length;
    if (!n) return;
    const cols = n === 1 ? 1 : 2;
    const rows = n <= 2 ? 1 : 2;
    const tw = W / cols, th = H / rows;
    tiles.forEach((t, i) => {
      const x = (i % cols) * tw, y = Math.floor(i / cols) * th;
      const v = t.video;
      const vw = v.videoWidth || 16, vh = v.videoHeight || 9;
      const scale = Math.max(tw / vw, th / vh);            // cover
      const sw = tw / scale, sh = th / scale;
      ctx.save();
      ctx.beginPath(); ctx.rect(x + 1, y + 1, tw - 2, th - 2); ctx.clip();
      try { ctx.drawImage(v, (vw - sw) / 2, (vh - sh) / 2, sw, sh, x, y, tw, th); } catch (_) {}
      const label = t.self ? `${t.name || 'You'} (you)` : (t.name || '');
      if (label) {
        ctx.font = '600 16px -apple-system, system-ui, sans-serif';
        const w = ctx.measureText(label).width + 14;
        ctx.fillStyle = 'rgba(0,0,0,.55)';
        ctx.fillRect(x + 8, y + th - 32, w, 24);
        ctx.fillStyle = '#fff';
        ctx.fillText(label, x + 15, y + th - 14);
      }
      ctx.restore();
    });
  }

  // ---------- teardown ----------
  function stopStream() {
    if (pc) { try { pc.close(); } catch (_) {} }
    pc = null;
    transceivers = [];
    if (jpegOn) send({ type: 'wantTicks', fps: 0 });
    jpegOn = false;
    encoding = false;
  }

  window.addEventListener('pagehide', stopStream);
  connect();
})();
