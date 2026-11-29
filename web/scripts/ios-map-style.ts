// Writes the iOS map styles from the web's riso style, so both apps print the same map.
// Run from web/:  npx tsx scripts/ios-map-style.ts
import { writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { risoStyle } from '../src/lib/riso.ts'

const OUT = fileURLToPath(new URL('../../ios/Even/Even/Data/', import.meta.url))

const width = (b: number) => ['interpolate', ['exponential', 1.6], ['zoom'], 13, b * 0.45, 16, b, 19, b * 2.4]
const C = { ink: '#15120f', paper: '#fcfbf8', easy: '#15803d', moderate: '#d98e04', over: '#1a1a1a' }
const round = { 'line-cap': 'round', 'line-join': 'round' }
const ids = ['network', 'reach-blocked', 'reach', 'gap', 'route', 'stops', 'inspect']
// the same layers as addDataLayers() in web/src/components/MapView.tsx
const data = [
  { id: 'network-paper', type: 'line', source: 'network', layout: round, paint: { 'line-color': C.paper, 'line-width': width(6) } },
  { id: 'network', type: 'line', source: 'network', filter: ['!=', ['get', 'cls'], 'steps'], layout: round,
    paint: { 'line-color': ['match', ['get', 'cls'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(3) } },
  { id: 'network-steps', type: 'line', source: 'network', filter: ['==', ['get', 'cls'], 'steps'],
    paint: { 'line-color': C.ink, 'line-width': width(3), 'line-dasharray': [0.7, 1] } },
  { id: 'reach-blocked', type: 'line', source: 'reach-blocked', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.ink, 'line-width': width(2), 'line-dasharray': [0.2, 1.6], 'line-opacity': 0.75 } },
  { id: 'reach', type: 'line', source: 'reach', layout: round, paint: { 'line-color': C.ink, 'line-width': width(2.4) } },
  { id: 'gap-paper', type: 'line', source: 'gap', layout: { 'line-cap': 'round' }, paint: { 'line-color': C.paper, 'line-width': 7 } },
  { id: 'gap', type: 'line', source: 'gap', layout: { 'line-cap': 'round' }, paint: { 'line-color': C.ink, 'line-width': 3, 'line-dasharray': [0.3, 2] } },
  { id: 'route-paper', type: 'line', source: 'route', layout: round, paint: { 'line-color': C.paper, 'line-width': width(30) } },
  { id: 'route-casing', type: 'line', source: 'route', layout: round, paint: { 'line-color': C.ink, 'line-width': width(13) } },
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
for (const plate of ['ground', 'paper'] as const) {
  const s: any = risoStyle(plate)
  for (const id of ids) s.sources[id] = { type: 'geojson', data: { type: 'FeatureCollection', features: [] } }
  // our layers go under the map labels, so street names stay readable
  const at = s.layers.findIndex((l: any) => l.id === 'street-names')
  s.layers.splice(at, 0, ...data)
  // on the phone the web's orange reads redder, so iOS prints it a touch more yellow
  const json = JSON.stringify(s, null, 1).replace(/#ff6a13/gi, '#ff7518').replace(/#ee5c0b/gi, '#f2690f')
  writeFileSync(`${OUT}riso-${plate}.json`, json)
}
console.log('ok')
