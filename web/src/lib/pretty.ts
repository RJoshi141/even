// The basemap drawn like prettymaps (github.com/marceloprates/prettymaps, and its rewrite prettymapp):
// every building its own colour from a small palette, dark streets, soft greens and dotted water,
// all outlined in one ink. Inside the ring it's in full colour; outside, the same map, washed out,
// so the trip is what you see first. Uses prettymapp's "Peach" palette.

import type { ExpressionSpecification as Expr, StyleSpecification } from 'maplibre-gl'
import { PATTERNS, STATION_FILTER } from './riso'

export const PEACH = {
  bg: '#F2F4CB',
  buildings: ['#FFC857', '#E9724C', '#C5283D'],
  edge: '#2F3737',
  water: '#A1E3FF',
  waterEdge: '#85C9E6',
  grass: '#D0F1BF',
  wood: '#64B96A',
  street: '#2F3737',
}

/** Mixes a hex colour toward another: t = 0 keeps it, 1 is all `to`. */
function mix(hex: string, to: string, t: number) {
  const p = (h: string) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16))
  const [a, b] = [p(hex), p(to)]
  return '#' + a.map((v, i) => Math.round(v + (b[i] - v) * t).toString(16).padStart(2, '0')).join('')
}

const lines = (geom: string): Expr => ['match', ['geometry-type'], [geom, `Multi${geom}`], true, false]
const cls = (...v: string[]): Expr => ['match', ['get', 'class'], v, true, false]
const notTunnel: Expr = ['!=', ['get', 'brunnel'], 'tunnel']
const BOLD = ['Noto Sans Bold']
/** street widths by zoom, in the same proportions as prettymapp's STREETS_WIDTH */
const sw = (k: number): Expr => ['interpolate', ['exponential', 1.6], ['zoom'], 12, k * 0.35, 15, k * 1.2, 18, k * 5]

export function prettyStyle(plate: 'ground' | 'paper' = 'ground'): StyleSpecification {
  const inside = plate === 'paper'
  // outside the ring: the same print, washed toward the paper
  const c = (hex: string) => (inside ? hex : mix(hex, PEACH.bg, 0.62))
  const edge = c(PEACH.edge)
  const street = c(PEACH.street)
  // each building takes one of the three colours, picked from its OpenStreetMap id. Outside the
  // ring they share one washed tone (and there, zoomed out, the tiles merge buildings anyway)
  const buildingColor: Expr | string = inside
    ? ['match', ['%', ['floor', ['/', ['to-number', ['id'], 0], 10]], 3], 0, PEACH.buildings[0], 1, PEACH.buildings[1], PEACH.buildings[2]]
    : c(PEACH.buildings[1])
  const street$ = (id: string, filter: Expr, k: number, extra: Record<string, unknown> = {}) => ({
    id, type: 'line', source: 'omt', 'source-layer': 'transportation',
    filter: ['all', lines('LineString'), filter, notTunnel],
    layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': street, 'line-width': sw(k), ...extra },
  })
  return {
    version: 8,
    glyphs: 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    sources: {
      omt: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' },
    },
    layers: [
      { id: 'ground', type: 'background', paint: { 'background-color': PEACH.bg } },

      // water: blue with a dotted hatch, like prettymapp's "ooo..."
      { id: 'water', type: 'fill', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: { 'fill-pattern': inside ? 'pretty-water' : 'pretty-water-faint' } },
      { id: 'water-edge', type: 'line', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: { 'line-color': c(PEACH.waterEdge), 'line-width': 1.2 } },

      // greens, outlined in ink
      { id: 'green', type: 'fill', source: 'omt', 'source-layer': 'landcover', filter: cls('grass'),
        paint: { 'fill-color': c(PEACH.grass), 'fill-outline-color': edge } },
      { id: 'wood', type: 'fill', source: 'omt', 'source-layer': 'landcover', filter: cls('wood'),
        paint: { 'fill-color': c(PEACH.wood) } },
      { id: 'park', type: 'fill', source: 'omt', 'source-layer': 'park', filter: lines('Polygon'),
        paint: { 'fill-color': c(PEACH.grass) } },
      { id: 'park-edge', type: 'line', source: 'omt', 'source-layer': 'park', filter: lines('Polygon'),
        paint: { 'line-color': edge, 'line-width': ['interpolate', ['linear'], ['zoom'], 13, 0.5, 17, 1.4] } },

      // streets: one dark ink, wider for bigger roads
      street$('path', cls('path'), 0.9, { 'line-opacity': 0.75 }),
      street$('minor', cls('minor', 'service'), 2),
      street$('major', cls('primary', 'secondary', 'tertiary'), 3),
      street$('motorway', cls('motorway', 'trunk'), 4),
      { id: 'rail', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('rail', 'transit'), notTunnel],
        paint: { 'line-color': street, 'line-width': sw(1), 'line-dasharray': [3, 1.5] } },

      // buildings: a colour each, with a thin ink edge and a soft offset shadow under them
      { id: 'building-shadow', type: 'fill', source: 'omt', 'source-layer': 'building', minzoom: 13,
        paint: { 'fill-color': edge, 'fill-opacity': inside ? 0.35 : 0.15, 'fill-translate': [1.5, 1.5] } },
      { id: 'building', type: 'fill', source: 'omt', 'source-layer': 'building', minzoom: 13,
        paint: { 'fill-color': buildingColor } },
      { id: 'building-edge', type: 'line', source: 'omt', 'source-layer': 'building', minzoom: 14,
        paint: { 'line-color': edge, 'line-width': ['interpolate', ['linear'], ['zoom'], 14, 0.3, 17, 1] } },

      // labels: quiet ink capitals with a paper edge
      { id: 'street-names', type: 'symbol', source: 'omt', 'source-layer': 'transportation_name', minzoom: 15,
        filter: cls('primary', 'secondary', 'tertiary', 'trunk', 'minor'),
        layout: {
          'symbol-placement': 'line', 'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD,
          'text-size': ['interpolate', ['linear'], ['zoom'], 15, 8.5, 18, 12], 'text-letter-spacing': 0.08, 'text-max-angle': 30,
        },
        paint: { 'text-color': PEACH.bg, 'text-halo-color': street, 'text-halo-width': 1.2, 'text-opacity': inside ? 1 : 0.7 } },
      { id: 'places', type: 'symbol', source: 'omt', 'source-layer': 'place',
        filter: cls('neighbourhood', 'suburb', 'quarter'),
        layout: {
          'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD, 'text-letter-spacing': 0.18,
          'text-size': ['interpolate', ['linear'], ['zoom'], 12, 10, 16, 13], 'text-max-width': 8,
        },
        paint: { 'text-color': PEACH.edge, 'text-halo-color': PEACH.bg, 'text-halo-width': 2.4, 'text-opacity': inside ? 1 : 0.6 } },
      { id: 'stations', type: 'circle', source: 'omt', 'source-layer': 'poi', minzoom: 13, filter: STATION_FILTER,
        paint: {
          'circle-color': '#ffffff', 'circle-stroke-color': PEACH.edge,
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, 3, 17, 6],
          'circle-stroke-width': ['interpolate', ['linear'], ['zoom'], 13, 1.5, 17, 2.5],
        } },
    ] as StyleSpecification['layers'],
  }
}

// dotted water, drawn once into small tiles
function tile(size: number, draw: (c: CanvasRenderingContext2D, s: number) => void) {
  const ratio = 2
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = size * ratio
  const c = canvas.getContext('2d')!
  c.scale(ratio, ratio)
  draw(c, size)
  return { image: c.getImageData(0, 0, size * ratio, size * ratio), ratio }
}
const dots = (bg: string, dot: string) => () => tile(7, (c, s) => {
  c.fillStyle = bg; c.fillRect(0, 0, s, s)
  c.fillStyle = dot
  for (const [x, y] of [[0, 0], [s, 0], [0, s], [s, s], [s / 2, s / 2]]) { c.beginPath(); c.arc(x, y, 1.1, 0, Math.PI * 2); c.fill() }
})
PATTERNS['pretty-water'] = dots(PEACH.water, mix(PEACH.edge, PEACH.water, 0.35))
PATTERNS['pretty-water-faint'] = dots(mix(PEACH.water, PEACH.bg, 0.62), mix(PEACH.edge, PEACH.bg, 0.75))

export type MapLook = 'pretty' | 'riso'
