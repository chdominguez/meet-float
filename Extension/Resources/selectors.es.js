// Spanish Meet UI patterns. Loaded before selectors.js (see manifest.json), which merges them in.
'use strict';

window.MeetLocaleEs = {
  labels: {
    micOn:   [/^desactivar (el )?micr[oó]fono/i],
    micOff:  [/^activar (el )?micr[oó]fono/i],
    camOn:   [/^desactivar (la )?c[aá]mara/i],
    camOff:  [/^activar (la )?c[aá]mara/i],
    leave:   [/^(salir de|abandonar) (la )?llamada/i, /^colgar/i],
    handUp:  [/^bajar (la )?mano/i],
    handDown:[/^levantar (la )?mano/i],
    ccOn:    [/^desactivar (los )?subt[ií]tulos/i, /^ocultar subt[ií]tulos/i],
    ccOff:   [/^activar (los )?subt[ií]tulos/i, /^mostrar subt[ií]tulos/i],
  },
  // Words a tile line can start with when it is a button, not a name.
  buttonish: ['más opciones', 'fijar', 'dejar de fijar', 'silenciar', 'quitar', 'tú', 'fondos',
    'aplicar efectos visuales', 'encuadrar', 'fondos y efectos'],
};
