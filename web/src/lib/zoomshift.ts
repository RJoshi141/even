// The paper plate inside the ring is drawn one zoom level closer, at twice the size, then shrunk
// by half with CSS. It looks the same, costs the same pixels (it renders at half the pixel ratio),
// but it reads the next, more detailed level of tiles. Below z14 the tiles merge a whole block of
// buildings into one shape; one level closer, each building is its own, so each gets its own colour.
//
// To look the same, every zoom stop moves up by one and every size doubles.

import type { AddLayerObject, StyleSpecification } from 'maplibre-gl'

export const SHIFT = 1 // zoom levels
const K = 2 ** SHIFT

// paint and layout properties measured in pixels: these double
const SIZES = new Set([
  'line-width', 'line-gap-width', 'line-offset', 'line-blur', 'circle-radius', 'circle-stroke-width', 'circle-blur',
  'text-size', 'text-halo-width', 'text-halo-blur', 'icon-size', 'fill-translate', 'line-translate', 'circle-translate',
  'text-max-width', // in ems, but the ems double with text-size; keep wrapping the same
])
const NOT_SCALED = new Set(['text-max-width'])

type Json = unknown

/** Moves zoom stops up and, for sizes, doubles the outputs. Works on plain values and expressions. */
function shift(v: Json, size: boolean): Json {
  if (Array.isArray(v)) {
    const [op] = v
    if ((op === 'interpolate' || op === 'interpolate-hcl' || op === 'interpolate-lab') && Array.isArray(v[2]) && v[2][0] === 'zoom') {
      const out: Json[] = [op, v[1], v[2]]
      for (let i = 3; i < v.length; i += 2) out.push((v[i] as number) + SHIFT, shift(v[i + 1], size))
      return out
    }
    if (op === 'step' && Array.isArray(v[1]) && v[1][0] === 'zoom') {
      const out: Json[] = [op, v[1], shift(v[2], size)]
      for (let i = 3; i < v.length; i += 2) out.push((v[i] as number) + SHIFT, shift(v[i + 1], size))
      return out
    }
    if (typeof op === 'string') {
      // an expression: only its numeric outputs (case/match results) scale, not its inputs
      if (op === 'match') {
        const out: Json[] = [op, v[1]]
        for (let i = 2; i < v.length - 1; i += 2) out.push(v[i], shift(v[i + 1], size))
        out.push(shift(v[v.length - 1], size))
        return out
      }
      if (op === 'case') {
        const out: Json[] = [op]
        for (let i = 1; i < v.length - 1; i += 2) out.push(v[i], shift(v[i + 1], size))
        out.push(shift(v[v.length - 1], size))
        return out
      }
      return size ? ['*', v, K] : v
    }
    // a plain array, like fill-translate [x, y]
    return size ? v.map((x) => (typeof x === 'number' ? x * K : x)) : v
  }
  if (typeof v === 'number') return size ? v * K : v
  return v
}

export function shiftLayer<T extends AddLayerObject | StyleSpecification['layers'][number]>(layer: T): T {
  const l = { ...layer } as Record<string, Json>
  if (typeof l.minzoom === 'number') l.minzoom = (l.minzoom as number) + SHIFT
  if (typeof l.maxzoom === 'number') l.maxzoom = (l.maxzoom as number) + SHIFT
  for (const part of ['paint', 'layout'] as const) {
    const p = l[part] as Record<string, Json> | undefined
    if (!p) continue
    const q: Record<string, Json> = {}
    for (const [k, v] of Object.entries(p)) q[k] = shift(v, SIZES.has(k) && !NOT_SCALED.has(k))
    l[part] = q
  }
  return l as T
}

export function shiftStyle(style: StyleSpecification): StyleSpecification {
  return { ...style, layers: style.layers.map((l) => shiftLayer(l)) }
}
