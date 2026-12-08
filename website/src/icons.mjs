// Kachel's own icons, drawn like the layout pictures: rounded tiles, the one
// that matters solid, the others lighter. 24-point grid, currentColor only,
// so they take the colour of the text around them (light and dark mode).
const light = 'opacity=".35"';

const svg = (body) =>
  `<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${body}</svg>`;

export const ICONS = {
  // The bar: windows above, the bar along the bottom.
  bar: svg(`
    <rect x="3" y="3" width="10" height="11" rx="2" ${light}/>
    <rect x="14.5" y="3" width="6.5" height="11" rx="2" ${light}/>
    <rect x="3" y="16.5" width="18" height="4" rx="2"/>`),

  // Light: a leaf, cut from a tile with two round corners.
  // The vein is cut out of the leaf, so it shows on any background.
  light: svg(`
    <mask id="k-leaf-vein"><rect width="24" height="24" fill="#fff"/>
      <path d="M7 17 15.5 8.5" stroke="#000" stroke-width="1.6" stroke-linecap="round"/></mask>
    <path mask="url(#k-leaf-vein)" d="M4 20v-7.5A9.5 9.5 0 0 1 13.5 3H20v7.5A9.5 9.5 0 0 1 10.5 20Z"/>`),

  // Find a window: tiles, and a lens over them.
  search: svg(`
    <rect x="3" y="3" width="8" height="8" rx="2"/>
    <rect x="13" y="3" width="8" height="6" rx="2" ${light}/>
    <rect x="3" y="13" width="6" height="8" rx="2" ${light}/>
    <circle cx="15.5" cy="15.5" r="4" fill="none" stroke="currentColor" stroke-width="2"/>
    <path d="m18.5 18.5 2.6 2.6" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`),

  // A link: two rounded tiles, linked.
  link: svg(`
    <rect x="2" y="7.5" width="12" height="9" rx="4.5" fill="none" stroke="currentColor" stroke-width="2"/>
    <rect x="10" y="7.5" width="12" height="9" rx="4.5" fill="none" stroke="currentColor" stroke-width="2" ${light}/>`),

  // Swipe: workspaces side by side, the one you're on solid.
  swipe: svg(`
    <rect x="2" y="4" width="5" height="10" rx="1.75" ${light}/>
    <rect x="9.5" y="2.5" width="5" height="13" rx="1.75"/>
    <rect x="17" y="4" width="5" height="10" rx="1.75" ${light}/>
    <path d="M7.5 19.5h9M14 17l2.5 2.5L14 22" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" fill="none"/>`),

  // Scratchpads: one tile over the tiled ones.
  scratchpad: svg(`
    <rect x="3" y="3" width="8" height="18" rx="2" opacity=".25"/>
    <rect x="13" y="3" width="8" height="8" rx="2" opacity=".25"/>
    <rect x="13" y="13" width="8" height="8" rx="2" opacity=".25"/>
    <rect x="6" y="7" width="12" height="10" rx="2.5"/>`),

  // Dependable: back where it was, every tile in place.
  restore: svg(`
    <path d="M19.5 12A7.5 7.5 0 1 1 17 6.4" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>
    <path d="M17.5 2.5v4.5H13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
    <rect x="9" y="9" width="6" height="6" rx="1.5"/>`),

  // Settings: sliders whose knobs are tiles.
  // Two desks: a display and a laptop, the one in use solid.
  setups: svg(`<rect x="2" y="3" width="13" height="9.5" rx="2"/>
    <rect x="7.5" y="12.5" width="2" height="3.5" ${light}/>
    <rect x="5" y="16" width="7" height="1.75" rx=".875" ${light}/>
    <rect x="14" y="10" width="8" height="6" rx="1.5" ${light}/>
    <rect x="12.5" y="17.25" width="11" height="1.75" rx=".875" ${light}/>`),
  settings: svg(`
    <rect x="3" y="4.75" width="18" height="2.5" rx="1.25" ${light}/>
    <rect x="3" y="10.75" width="18" height="2.5" rx="1.25" ${light}/>
    <rect x="3" y="16.75" width="18" height="2.5" rx="1.25" ${light}/>
    <rect x="5.5" y="3" width="5" height="6" rx="1.5"/>
    <rect x="13.5" y="9" width="5" height="6" rx="1.5"/>
    <rect x="8" y="15" width="5" height="6" rx="1.5"/>`),
};
