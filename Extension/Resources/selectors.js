// Every Google Meet DOM dependency lives here. Meet changes its UI often:
// when a control stops working, fix it in this file.
// Controls are matched by aria-label / tooltip prefixes (English + Spanish UI)
// and stable data-* attributes, never obfuscated class names.
'use strict';

(() => {
  // Label prefixes, per state. "on" = label shown while the feature is ON
  // (e.g. "Turn off microphone" is shown while the mic is on).
  const L = {
    micOn:   [/^turn off microphone/i, /^desactivar (el )?micr[oó]fono/i],
    micOff:  [/^turn on microphone/i,  /^activar (el )?micr[oó]fono/i],
    camOn:   [/^turn off camera/i,     /^desactivar (la )?c[aá]mara/i],
    camOff:  [/^turn on camera/i,      /^activar (la )?c[aá]mara/i],
    leave:   [/^leave call/i, /^(salir de|abandonar) (la )?llamada/i, /^colgar/i],
    handUp:  [/^lower hand/i, /^bajar (la )?mano/i],
    handDown:[/^raise hand/i, /^levantar (la )?mano/i],
    ccOn:    [/^turn off captions/i, /^desactivar (los )?subt[ií]tulos/i, /^ocultar subt[ií]tulos/i],
    ccOff:   [/^turn on captions/i,  /^activar (los )?subt[ií]tulos/i, /^mostrar subt[ií]tulos/i],
  };

  const label = (el) => (el && (el.getAttribute('aria-label') || el.getAttribute('data-tooltip') || '')).trim();

  const controls = () => document.querySelectorAll('button[aria-label], [role="button"][aria-label], button[data-tooltip]');

  /** Find the control whose label matches one of the given pattern groups. Returns {el, key}. */
  const find = (...keys) => {
    for (const el of controls()) {
      const l = label(el);
      if (!l) continue;
      for (const k of keys) if (L[k].some((re) => re.test(l))) return { el, key: k };
    }
    return null;
  };

  const leaveFallback = () => document.querySelector('[jsname="CQylAd"]');

  const micButton = () => find('micOn', 'micOff')?.el || null;
  const camButton = () => find('camOn', 'camOff')?.el || null;
  const leaveButton = () => find('leave')?.el || leaveFallback();
  const handButton = () => find('handUp', 'handDown')?.el || null;
  const captionsButton = () => find('ccOn', 'ccOff')?.el || null;

  /** true = on, false = off, null = control not found. */
  const stateOf = (onKey, offKey) => {
    const hit = find(onKey, offKey);
    if (!hit) return null;
    const muted = hit.el.getAttribute('data-is-muted');
    if (muted === 'true') return false;
    if (muted === 'false') return true;
    return hit.key === onKey;
  };

  // ---- participant tiles ----
  const tileFor = (video) =>
    video.closest('[data-participant-id]') ||
    video.closest('[data-requested-participant-id]') ||
    video.closest('[data-ssrc]') ||
    video.parentElement?.parentElement?.parentElement || null;

  const BUTTONISH = /^(more options|más opciones|pin|unpin|fijar|dejar de fijar|mute|silenciar|remove|quitar|you|tú|backgrounds|fondos|apply visual effects|aplicar efectos visuales|encuadrar|reframe|framing|fondos y efectos|backgrounds and effects)/i;

  const nameFor = (video) => {
    const tile = tileFor(video);
    if (!tile) return '';
    const selfName = tile.querySelector('[data-self-name]');
    if (selfName) return selfName.getAttribute('data-self-name') || selfName.textContent.trim();
    const lines = (tile.innerText || '').split('\n').map((s) => s.trim())
      .filter((s) => s && s.length <= 60 && !BUTTONISH.test(s) && !/^[a-z_]+$/.test(s)); // skip icon ligatures
    return lines[0] || '';
  };

  const isSelf = (video) => {
    const tile = tileFor(video);
    if (!tile) return false;
    if (tile.querySelector('[data-self-name]')) return true;
    const t = getComputedStyle(video).transform; // Meet mirrors the local preview
    return !!t && t.startsWith('matrix(-1');
  };

  /** Diagnostics: every labelled control on the page (to update patterns above). */
  const dumpLabels = () => [...new Set([...controls()].map(label).filter(Boolean))].slice(0, 120);

  window.MeetSelectors = {
    micButton, camButton, leaveButton, handButton, captionsButton,
    nameFor, isSelf, dumpLabels,
    inCall: () => !!leaveButton(),
    micOn: () => stateOf('micOn', 'micOff'),
    camOn: () => stateOf('camOn', 'camOff'),
    handRaised: () => { const h = find('handUp', 'handDown'); return h ? h.key === 'handUp' : null; },
    captionsOn: () => { const h = find('ccOn', 'ccOff'); return h ? h.key === 'ccOn' : null; },
    health: () => ({
      mic: !!micButton(), cam: !!camButton(), leave: !!leaveButton(),
      hand: !!handButton(), captions: !!captionsButton(),
    }),
  };
})();
