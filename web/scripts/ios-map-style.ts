// Writes the iOS map styles from the web's own styles, so both apps draw the same map: one pair of
// files per map style (Peach, Auburn, Citrus, Midnight), the city everywhere ("ground") and the
// full-colour plate inside the ring ("paper"). The paper plate is drawn a zoom closer at twice the
// size, like on the web (src/lib/zoomshift.ts), so its zoom stops are shifted here.
// Run from web/:  npx tsx scripts/ios-map-style.ts
import { readdirSync, rmSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { PALETTES, prettyStyle, type PaletteId } from '../src/lib/pretty.ts'
import { shiftStyle } from '../src/lib/zoomshift.ts'

const OUT = process.env.OUT ?? fileURLToPath(new URL('../../ios/Even/Even/Data/', import.meta.url))

const width = (b: number) => ['interpolate', ['exponential', 1.6], ['zoom'], 13, b * 0.45, 16, b, 19, b * 2.4]
const C = { ink: '#15120f', paper: '#fcfbf8', easy: '#15803d', moderate: '#d98e04', over: '#1a1a1a' }
const round = { 'line-cap': 'round', 'line-join': 'round' }
const ids = ['network', 'reach-blocked', 'reach', 'gap', 'route', 'stops', 'inspect']

// the same layers as addDataLayers() in web/src/components/MapView.tsx
function data(pal: PaletteId) {
  const p = PALETTES[pal]
  const dark = !!p.dark
  const reach = dark ? '#7C9DFF' : '#1D4ED8'
  return [
    { id: 'network-paper', type: 'line', source: 'network', layout: round, paint: { 'line-color': C.paper, 'line-width': width(6) } },
    { id: 'network', type: 'line', source: 'network', filter: ['!=', ['get', 'cls'], 'steps'], layout: round,
      paint: { 'line-color': ['match', ['get', 'cls'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(3) } },
    { id: 'network-steps', type: 'line', source: 'network', filter: ['==', ['get', 'cls'], 'steps'],
      paint: { 'line-color': C.ink, 'line-width': width(3), 'line-dasharray': [0.7, 1] } },
    { id: 'reach-blocked', type: 'line', source: 'reach-blocked', layout: { 'line-cap': 'round' },
      paint: { 'line-color': reach, 'line-width': width(2), 'line-dasharray': [0.2, 1.6], 'line-opacity': 0.75 } },
    { id: 'reach-paper', type: 'line', source: 'reach', layout: round, paint: { 'line-color': dark ? p.bg : '#ffffff', 'line-width': width(5) } },
    { id: 'reach', type: 'line', source: 'reach', layout: round, paint: { 'line-color': reach, 'line-width': width(2.4) } },
    { id: 'gap-paper', type: 'line', source: 'gap', layout: { 'line-cap': 'round' }, paint: { 'line-color': C.paper, 'line-width': 7 } },
    { id: 'gap', type: 'line', source: 'gap', layout: { 'line-cap': 'round' }, paint: { 'line-color': C.ink, 'line-width': 3, 'line-dasharray': [0.3, 2] } },
    { id: 'route-paper', type: 'line', source: 'route', layout: round, paint: { 'line-color': dark ? p.bg : C.paper, 'line-width': width(30) } },
    { id: 'route-casing', type: 'line', source: 'route', layout: round, paint: { 'line-color': dark ? '#E8EAF0' : C.ink, 'line-width': width(13) } },
    { id: 'route', type: 'line', source: 'route', layout: round,
      paint: { 'line-color': ['match', ['get', 'slope'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(8) } },
    { id: 'route-over', type: 'line', source: 'route', filter: ['==', ['get', 'slope'], 'over'], layout: { 'line-cap': 'round' },
      paint: { 'line-color': '#ffffff', 'line-width': width(2.5), 'line-dasharray': [1, 2.5] } },
    { id: 'stops', type: 'circle', source: 'stops', filter: ['!=', ['get', 'cross'], 'yes'],
      paint: { 'circle-color': C.ink, 'circle-radius': width(5), 'circle-stroke-color': C.paper, 'circle-stroke-width': 2 } },
    { id: 'stops-cross', type: 'symbol', source: 'stops', filter: ['==', ['get', 'cross'], 'yes'],
      layout: { 'icon-image': 'stop-square', 'icon-allow-overlap': true, 'icon-size': ['interpolate', ['linear'], ['zoom'], 13, 0.6, 16, 1, 19, 1.6] } },
    { id: 'inspect-casing', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' }, paint: { 'line-color': C.ink, 'line-width': 10 } },
    { id: 'inspect', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' }, paint: { 'line-color': '#ffffff', 'line-width': 4 } },
  ]
}

// the old orange styles are gone from the app
for (const f of readdirSync(OUT)) if (/^riso-.*\.json$/.test(f)) rmSync(OUT + f)

for (const pal of Object.keys(PALETTES) as PaletteId[]) {
  for (const plate of ['ground', 'paper'] as const) {
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    let s: any = prettyStyle(plate, pal)
    for (const id of ids) s.sources[id] = { type: 'geojson', data: { type: 'FeatureCollection', features: [] } }
    // our layers go under the map labels, so street names stay readable
    const at = s.layers.findIndex((l: { id: string }) => l.id === 'street-names')
    s.layers.splice(at, 0, ...data(pal))
    if (plate === 'paper') s = shiftStyle(s)
    writeFileSync(`${OUT}map-${pal}-${plate}.json`, JSON.stringify(s, null, 1))
  }
}
console.log('ok')
