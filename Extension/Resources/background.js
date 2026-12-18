// Background: routes messages between Meet tabs (content scripts) and the
// native Meet Float app (loopback WebSocket).
'use strict';

const WS_URL = 'ws://127.0.0.1:47823';
const api = globalThis.browser || globalThis.chrome;

let ws = null;
let wsOpen = false;
let reconnectDelay = 1000;

/** tabId -> { port, state } */
const tabs = new Map();
/** The Meet tab whose call the floating window shows. */
let activeTab = null;
/** tabId -> interval handle for JPEG-mode frame ticks */
const tickers = new Map();

// ---------- WebSocket to native app ----------
function connectWS() {
  if (ws && (ws.readyState === WebSocket.OPEN || ws.readyState === WebSocket.CONNECTING)) return;
  try {
    ws = new WebSocket(WS_URL);
  } catch (e) {
    scheduleReconnect();
    return;
  }
  ws.onopen = () => {
    wsOpen = true;
    reconnectDelay = 1000;
    toApp({ type: 'hello', role: 'extension', version: api.runtime.getManifest().version });
    const t = activeTab != null && tabs.get(activeTab);
    if (t && t.state) toApp({ type: 'state', tabId: activeTab, state: t.state });
  };
  ws.onmessage = (ev) => {
    let m;
    try { m = JSON.parse(ev.data); } catch (_) { return; }
    fromApp(m);
  };
  ws.onclose = () => {
    wsOpen = false;
    ws = null;
    // App went away: stop any streams so the tab doesn't keep encoding.
    for (const { port } of tabs.values()) safePost(port, { type: 'stopStream' });
    scheduleReconnect();
  };
  ws.onerror = () => { /* onclose follows */ };
}

let nextAttemptAt = 0;
function scheduleReconnect() {
  // Timers can be dropped when Safari suspends this page, so heartbeats from Meet
  // tabs also call maybeReconnect(); this timer is just the fast path.
  nextAttemptAt = Date.now() + reconnectDelay;
  if (tabs.size > 0) setTimeout(maybeReconnect, reconnectDelay);
  reconnectDelay = Math.min(reconnectDelay * 2, 5000);
}

function maybeReconnect() {
  if (!ws && Date.now() >= nextAttemptAt) connectWS();
}

function toApp(m) {
  if (wsOpen && ws) ws.send(JSON.stringify(m));
}

function safePost(port, m) {
  try { port.postMessage(m); } catch (_) {}
}

// ---------- App -> tab ----------
async function fromApp(m) {
  if (m.type === 'command' && m.name === 'focusTab') {
    if (activeTab == null) return;
    try {
      const tab = await api.tabs.update(activeTab, { active: true });
      if (tab && tab.windowId != null) await api.windows.update(tab.windowId, { focused: true });
    } catch (e) { console.warn('focusTab failed', e); }
    return;
  }
  const t = activeTab != null && tabs.get(activeTab);
  if (!t) {
    if (m.type === 'startStream') toApp({ type: 'noCall' });
    return;
  }
  safePost(t.port, m);
}

// ---------- Tab <-> background ----------
api.runtime.onConnect.addListener((port) => {
  if (port.name !== 'meet' || !port.sender || !port.sender.tab) return;
  const tabId = port.sender.tab.id;
  tabs.set(tabId, { port, state: null });
  connectWS();

  port.onMessage.addListener((m) => {
    // Self-heal: Safari may suspend this page and drop pending reconnect timers;
    // tab heartbeats (every 1-2s) wake us, so reconnect from here when needed.
    maybeReconnect();
    const entry = tabs.get(tabId);
    if (!entry) return;

    if (m.type === 'state') {
      const wasInCall = entry.state && entry.state.inCall;
      entry.state = m.state;
      if (m.state.inCall && (!wasInCall || activeTab == null || !isInCall(activeTab))) {
        if (activeTab !== tabId && activeTab != null) {
          safePost(tabs.get(activeTab)?.port, { type: 'stopStream' });
          toApp({ type: 'streamEnded' });
        }
        activeTab = tabId;
      }
      if (!m.state.inCall && activeTab === tabId) {
        toApp({ type: 'state', tabId, state: m.state });
        pickNewActiveTab(tabId);
        return;
      }
    }

    if (m.type === 'wantTicks') { setTicks(tabId, m.fps); return; }

    if (tabId === activeTab) toApp({ ...m, tabId });
  });

  port.onDisconnect.addListener(() => {
    setTicks(tabId, 0);
    tabs.delete(tabId);
    if (activeTab === tabId) {
      toApp({ type: 'streamEnded' });
      pickNewActiveTab(tabId);
    }
  });
});

function isInCall(tabId) {
  const t = tabs.get(tabId);
  return !!(t && t.state && t.state.inCall);
}

function pickNewActiveTab(oldTabId) {
  activeTab = null;
  for (const [id, t] of tabs) {
    if (id !== oldTabId && t.state && t.state.inCall) { activeTab = id; break; }
  }
  if (activeTab == null) toApp({ type: 'noCall' });
  else toApp({ type: 'state', tabId: activeTab, state: tabs.get(activeTab).state });
}

// Background timers aren't throttled like hidden-tab timers, so we drive the
// JPEG fallback's frame clock from here.
function setTicks(tabId, fps) {
  clearInterval(tickers.get(tabId));
  tickers.delete(tabId);
  const t = tabs.get(tabId);
  if (!fps || !t) return;
  tickers.set(tabId, setInterval(() => safePost(t.port, { type: 'tick' }), Math.round(1000 / fps)));
}

// ---------- toolbar button / keyboard shortcut ----------
api.action.onClicked.addListener(() => { connectWS(); toApp({ type: 'togglePanel' }); });
api.commands.onCommand.addListener((name) => {
  if (name === 'toggle-panel') { connectWS(); toApp({ type: 'togglePanel' }); }
});
