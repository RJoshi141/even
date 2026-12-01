// The basemap drawn like prettymaps (github.com/marceloprates/prettymaps, and its rewrite prettymapp):
// every building its own colour from a small palette, streets in one ink, greens and dotted water,
// all outlined in one edge colour. Inside the ring it's in full colour; outside, the same map, washed
// out, so the trip is what you see first. The palettes are prettymapp's own (prettymapp/settings.py).

import type { ExpressionSpecification as Expr, StyleSpecification } from 'maplibre-gl'
import { PATTERNS, STATION_FILTER } from './riso'

export interface Palette {
  name: string
  bg: string
  buildings: readonly string[]
  edge: string
  water: string
  waterEdge: string
  waterDots?: string // the "ooo..." hatch; none for a flat fill
  grass: string
  grassDots?: string
  wood: string
  street: string
  /** a dark ground: labels and the ring's ink flip to light */
  dark?: boolean
  /** light ink for labels on a dark map */
  text?: string
}

export const PALETTES: Record<'peach' | 'auburn' | 'citrus' | 'midnight', Palette> = {
  peach: {
    name: 'Peach', bg: '#F2F4CB', buildings: ['#FFC857', '#E9724C', '#C5283D'], edge: '#2F3737',
    water: '#A1E3FF', waterEdge: '#85C9E6', waterDots: '#2F3737', grass: '#D0F1BF', wood: '#64B96A', street: '#2F3737',
  },
  auburn: {
    name: 'Auburn', bg: '#F2F4CB', buildings: ['#433633', '#FF5E5B', '#FF5E5B'], edge: '#2F3737',
    water: '#A8E1E6', waterEdge: '#2F3737', waterDots: '#9BC3D4', grass: '#8BB174', grassDots: '#A7C497', wood: '#64B96A', street: '#2F3737',
  },
  citrus: {
    name: 'Citrus', bg: '#EAE2B7', buildings: ['#FFFF3F', '#F4D58D', '#F5CB5C'], edge: '#2F3737',
    water: '#007F5F', waterEdge: '#2F3737', grass: '#55A630', grassDots: '#80B918', wood: '#80B918', street: '#FFFFFF',
  },
  // not from prettymaps: a dark editor theme, near-black ground with muted syntax colours
  midnight: {
    name: 'Midnight', bg: '#0D0E12', buildings: ['#5470A8', '#B8975A', '#8274B0', '#4C8F88', '#A8616E'], edge: '#0D0E12',
    water: '#0F2A3D', waterEdge: '#1E4A6B', waterDots: '#2C6A94', grass: '#14322A', wood: '#1B4536', street: '#2B2F3A',
    dark: true, text: '#C9CED9',
  },
}

export type PaletteId = keyof typeof PALETTES
/** the basemap: one of the prettymaps palettes, or the two-ink riso print */
export type MapLook = PaletteId | 'riso'
export const LOOKS: MapLook[] = ['peach', 'auburn', 'citrus', 'midnight'] // the riso print stays in the code, not in the picker
export const isLook = (v: unknown): v is MapLook => LOOKS.includes(v as MapLook)

/** Mixes a hex colour toward another: t = 0 keeps it, 1 is all `to`. */
export function mix(hex: string, to: string, t: number) {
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

const light = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16))
  return 0.299 * r + 0.587 * g + 0.114 * b > 186
}

export function prettyStyle(plate: 'ground' | 'paper' = 'ground', pal: PaletteId = 'peach'): StyleSpecification {
  const P = PALETTES[pal]
  const inside = plate === 'paper'
  const faint = inside ? '' : '-faint'
  // outside the ring: the same print, washed toward the paper
  const c = (hex: string) => (inside ? hex : mix(hex, P.bg, 0.62))
  const edge = c(P.edge)
  const street = c(P.street)
  // each building takes one of the three colours, picked from its OpenStreetMap id. Outside the
  // ring they share one washed tone (and there, zoomed out, the tiles merge buildings anyway)
  const n = P.buildings.length
  const pick: (string | number)[] = []
  P.buildings.slice(0, -1).forEach((col, k) => pick.push(k, col))
  const buildingColor: Expr | string = inside
    ? ['match', ['%', ['floor', ['/', ['to-number', ['id'], 0], 10]], n], ...pick, P.buildings[n - 1]] as unknown as Expr
    : P.dark ? '#1E2029' : c(P.buildings[1]) // outside, dark: plain charcoal blocks
  const grassPaint = P.grassDots ? { 'fill-pattern': `pretty-grass-${pal}${faint}` } : { 'fill-color': c(P.grass) }
  // labels read on the streets: pale letters on dark streets, dark letters when the streets are white
  const lightStreets = light(P.street)
  const nameColor = P.dark ? P.text! : lightStreets ? P.edge : P.bg
  const nameHalo = P.dark ? P.bg : lightStreets ? P.bg : street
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
      { id: 'ground', type: 'background', paint: { 'background-color': P.bg } },

      // water: blue with a dotted hatch, like prettymapp's "ooo..."
      { id: 'water', type: 'fill', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: P.waterDots ? { 'fill-pattern': `pretty-water-${pal}${faint}` } : { 'fill-color': c(P.water) } },
      { id: 'water-edge', type: 'line', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: { 'line-color': c(P.waterEdge), 'line-width': 1.2 } },

      // greens, outlined in ink
      { id: 'green', type: 'fill', source: 'omt', 'source-layer': 'landcover', filter: cls('grass'),
        paint: grassPaint },
      { id: 'wood', type: 'fill', source: 'omt', 'source-layer': 'landcover', filter: cls('wood'),
        paint: { 'fill-color': c(P.wood) } },
      { id: 'park', type: 'fill', source: 'omt', 'source-layer': 'park', filter: lines('Polygon'),
        paint: grassPaint },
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
        paint: { 'text-color': nameColor, 'text-halo-color': nameHalo, 'text-halo-width': 1.2, 'text-opacity': inside ? 1 : 0.7 } },
      { id: 'places', type: 'symbol', source: 'omt', 'source-layer': 'place',
        filter: cls('neighbourhood', 'suburb', 'quarter'),
        layout: {
          'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD, 'text-letter-spacing': 0.18,
          'text-size': ['interpolate', ['linear'], ['zoom'], 12, 10, 16, 13], 'text-max-width': 8,
        },
        paint: { 'text-color': P.dark ? P.text! : P.edge, 'text-halo-color': P.bg, 'text-halo-width': 2.4, 'text-opacity': inside ? 1 : 0.6 } },
      { id: 'stations', type: 'circle', source: 'omt', 'source-layer': 'poi', minzoom: 13, filter: STATION_FILTER,
        paint: {
          'circle-color': P.dark ? P.bg : '#ffffff', 'circle-stroke-color': P.dark ? P.text! : P.edge,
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
for (const [id, p] of Object.entries(PALETTES) as [PaletteId, Palette][]) {
  if (p.waterDots) {
    const dot = p.waterDots === p.edge ? mix(p.edge, p.water, 0.35) : p.waterDots
    PATTERNS[`pretty-water-${id}`] = dots(p.water, dot)
    PATTERNS[`pretty-water-${id}-faint`] = dots(mix(p.water, p.bg, 0.62), mix(dot, p.bg, 0.62))
  }
  if (p.grassDots) {
    PATTERNS[`pretty-grass-${id}`] = dots(p.grass, p.grassDots)
    PATTERNS[`pretty-grass-${id}-faint`] = dots(mix(p.grass, p.bg, 0.62), mix(p.grassDots, p.bg, 0.62))
  }
}

