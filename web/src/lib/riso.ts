// The basemap, printed like a two-ink risograph: fluorescent orange ground, paper streets, black ink
// for transit. Built on OpenFreeMap's OpenMapTiles vector tiles, so it needs no key.

import type { ExpressionSpecification as Expr, Map as MapLibre, StyleSpecification } from 'maplibre-gl'

export const RISO = {
  orange: '#ff6a13',
  orangeDeep: '#ee5c0b',
  paper: '#fcfbf8',
  ink: '#15120f',
}

/** Width that grows with zoom, roughly doubling per level like real street widths. */
const w = (z12: number, z15: number, z18: number): Expr =>
  ['interpolate', ['exponential', 1.5], ['zoom'], 12, z12, 15, z15, 18, z18]

const lines = (geom: string): Expr => ['match', ['geometry-type'], [geom, `Multi${geom}`], true, false]
const cls = (...v: string[]): Expr => ['match', ['get', 'class'], v, true, false]
const notTunnel: Expr = ['!=', ['get', 'brunnel'], 'tunnel']
const tunnel: Expr = ['==', ['get', 'brunnel'], 'tunnel']

const BOLD = ['Noto Sans Bold']

/**
 * Two plates, like the print: `ground` is orange with paper streets (everywhere),
 * `paper` swaps them, paper with orange streets (inside the ring).
 */
export function risoStyle(plate: 'ground' | 'paper' = 'ground'): StyleSpecification {
  const { orange, orangeDeep, paper, ink } = RISO
  const inside = plate === 'paper'
  const groundColor = inside ? paper : orange
  const street = inside ? orange : paper
  const pattern = (name: string) => (inside ? `${name}-paper` : name)
  return {
    version: 8,
    glyphs: 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    sources: {
      omt: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' },
    },
    layers: [
      { id: 'ground', type: 'background', paint: { 'background-color': groundColor } },

      // water: ruled, like a hatched plate
      { id: 'water', type: 'fill', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: { 'fill-pattern': pattern('riso-rules') } },
      { id: 'water-edge', type: 'line', source: 'omt', 'source-layer': 'water', filter: lines('Polygon'),
        paint: { 'line-color': street, 'line-width': 1.2 } },

      // parks and greens: halftone dots
      { id: 'park', type: 'fill', source: 'omt', 'source-layer': 'park', filter: lines('Polygon'),
        paint: { 'fill-pattern': pattern('riso-dots') } },
      { id: 'green', type: 'fill', source: 'omt', 'source-layer': 'landcover', filter: cls('grass', 'wood'),
        paint: { 'fill-pattern': pattern('riso-dots') } },

      // buildings: a shade into the orange outside, a pale tint of it on paper
      { id: 'building', type: 'fill', source: 'omt', 'source-layer': 'building', minzoom: 14,
        paint: {
          'fill-color': inside ? '#fde3d2' : orangeDeep,
          'fill-opacity': ['interpolate', ['linear'], ['zoom'], 14, 0, 15.5, inside ? 0.9 : 0.75],
        } },

      // streets, by size. On paper the big ones are drawn as outlines, like the print
      { id: 'path', type: 'line', source: 'omt', 'source-layer': 'transportation', minzoom: 15,
        filter: ['all', lines('LineString'), cls('path'), notTunnel],
        paint: { 'line-color': street, 'line-width': w(0.3, 0.8, 1.6), 'line-dasharray': [2, 1.5], 'line-opacity': 0.85 } },
      { id: 'minor', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('minor', 'service'), notTunnel],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': street, 'line-width': inside ? w(0.4, 1.2, 3) : w(0.5, 2.2, 10) } },
      { id: 'major', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('primary', 'secondary', 'tertiary', 'trunk'), notTunnel],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': street, 'line-width': w(1.1, 4, 18) } },
      ...(inside ? [{
        id: 'major-hollow', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('primary', 'secondary', 'tertiary', 'trunk'), notTunnel],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': paper, 'line-width': w(0, 2.4, 15) },
      } as const] : []),
      { id: 'motorway-casing', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('motorway'), notTunnel],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': inside ? orange : ink, 'line-width': w(2.2, 7, 24) } },
      { id: 'motorway', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('motorway'), notTunnel],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': paper, 'line-width': w(1.2, 5, 20) } },

      // transit in black ink. Underground lines (BART under Market) are dashed.
      { id: 'rail-tunnel', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('rail', 'transit'), tunnel],
        paint: { 'line-color': ink, 'line-width': w(1, 2, 3.5), 'line-dasharray': [2.5, 1.5], 'line-opacity': 0.85 } },
      { id: 'rail', type: 'line', source: 'omt', 'source-layer': 'transportation',
        filter: ['all', lines('LineString'), cls('rail', 'transit'), notTunnel],
        paint: { 'line-color': ink, 'line-width': w(0.8, 1.6, 3) } },

      // labels: black, bold, wide-spaced capitals with a paper edge
      { id: 'street-names', type: 'symbol', source: 'omt', 'source-layer': 'transportation_name', minzoom: 14.5,
        filter: cls('primary', 'secondary', 'tertiary', 'trunk', 'minor'),
        layout: {
          'symbol-placement': 'line', 'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD,
          'text-size': ['interpolate', ['linear'], ['zoom'], 14.5, 8.5, 18, 12], 'text-letter-spacing': 0.08,
          'text-max-angle': 30,
        },
        paint: { 'text-color': inside ? orange : ink, 'text-halo-color': paper, 'text-halo-width': 1.4 } },
      { id: 'water-names', type: 'symbol', source: 'omt', 'source-layer': 'water_name',
        layout: { 'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD, 'text-size': 11, 'text-letter-spacing': 0.25 },
        paint: { 'text-color': ink, 'text-halo-color': paper, 'text-halo-width': 2 } },
      { id: 'places', type: 'symbol', source: 'omt', 'source-layer': 'place',
        filter: cls('neighbourhood', 'suburb', 'quarter'),
        layout: {
          'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD, 'text-letter-spacing': 0.18,
          'text-size': ['interpolate', ['linear'], ['zoom'], 12, 10, 16, 13], 'text-max-width': 8,
        },
        paint: { 'text-color': ink, 'text-halo-color': paper, 'text-halo-width': 2.4 } },

      // stations: paper discs with an ink rim, like stops on a transit map
      { id: 'stations', type: 'circle', source: 'omt', 'source-layer': 'poi', minzoom: 13,
        filter: STATION_FILTER,
        paint: {
          'circle-color': paper, 'circle-stroke-color': ink,
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, 3, 17, 6],
          'circle-stroke-width': ['interpolate', ['linear'], ['zoom'], 13, 1.5, 17, 2.5],
        } },
      { id: 'station-names', type: 'symbol', source: 'omt', 'source-layer': 'poi', minzoom: 14.5,
        filter: ['all', cls('railway'), ['match', ['get', 'subclass'], ['station', 'subway'], true, false]],
        layout: {
          'text-field': ['upcase', ['get', 'name']], 'text-font': BOLD, 'text-size': 10, 'text-letter-spacing': 0.08,
          'text-anchor': 'left', 'text-offset': [0.9, 0], 'text-max-width': 9,
        },
        paint: { 'text-color': ink, 'text-halo-color': paper, 'text-halo-width': 2.2 } },
    ] as StyleSpecification['layers'],
  }
}

/** Rail stations only (BART, Muni Metro, Caltrain), for the list of places you can reach. */
export const RAIL_STATION_FILTER: Expr =
  ['all', ['match', ['get', 'class'], ['railway'], true, false], ['match', ['get', 'subclass'], ['station', 'halt', 'subway'], true, false]]

export const STATION_FILTER: Expr =
  ['all', ['match', ['get', 'class'], ['railway'], true, false], ['match', ['get', 'subclass'], ['station', 'halt', 'subway', 'tram_stop'], true, false]]

// ---------- print textures, drawn once into small tiles ----------

function tile(size: number, draw: (c: CanvasRenderingContext2D, s: number) => void) {
  const ratio = 2
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = size * ratio
  const c = canvas.getContext('2d')!
  c.scale(ratio, ratio)
  draw(c, size)
  return { image: c.getImageData(0, 0, size * ratio, size * ratio), ratio }
}

const PATTERNS: Record<string, () => ReturnType<typeof tile>> = {
  // paper halftone on orange, on a 45° screen
  'riso-dots': () => tile(6, (c, s) => {
    c.fillStyle = RISO.orange
    c.fillRect(0, 0, s, s)
    c.fillStyle = RISO.paper
    for (const [x, y] of [[0, 0], [s, 0], [0, s], [s, s], [s / 2, s / 2]]) {
      c.beginPath(); c.arc(x, y, 1.15, 0, Math.PI * 2); c.fill()
    }
  }),
  // horizontal paper rules on orange
  'riso-rules': () => tile(4, (c, s) => {
    c.fillStyle = RISO.orange
    c.fillRect(0, 0, s, s)
    c.fillStyle = RISO.paper
    c.fillRect(0, 0, s, 1.6)
  }),
  // the same, swapped, for inside the ring
  'riso-dots-paper': () => tile(6, (c, s) => {
    c.fillStyle = RISO.paper
    c.fillRect(0, 0, s, s)
    c.fillStyle = RISO.orange
    for (const [x, y] of [[0, 0], [s, 0], [0, s], [s, s], [s / 2, s / 2]]) {
      c.beginPath(); c.arc(x, y, 1.05, 0, Math.PI * 2); c.fill()
    }
  }),
  'riso-rules-paper': () => tile(4, (c, s) => {
    c.fillStyle = RISO.paper
    c.fillRect(0, 0, s, s)
    c.fillStyle = RISO.orange
    c.fillRect(0, 0, s, 1.1)
  }),
  // a crossing on the route: a black square stop
  'stop-square': () => tile(12, (c) => {
    c.fillStyle = RISO.ink
    c.fillRect(1, 1, 10, 10)
  }),
}

/** Supplies the textures when the style asks for them. */
export function addRisoPatterns(map: MapLibre) {
  map.on('styleimagemissing', (e: { id: string }) => {
    const make = PATTERNS[e.id]
    if (!make || map.hasImage(e.id)) return
    const { image, ratio } = make()
    map.addImage(e.id, image, { pixelRatio: ratio })
  })
}
