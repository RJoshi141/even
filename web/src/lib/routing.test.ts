// Parity with the Python API. Needs the API running on the same graph:
//   EVEN_API=http://localhost:8000 npm test
import { readFileSync, existsSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { decodeGraph } from './graph'
import { PRESETS, PRESET_ORDER } from './presets'
import { inspect, plan } from './routing'
import type { Point, RouteResponse } from './types'

const API = process.env.EVEN_API
const FILE = new URL('../../public/data/graph-sf-core.json', import.meta.url)
const ready = !!API && existsSync(FILE)

// deterministic points across the covered area
function points(n: number, seed = 1): Point[] {
  let x = seed
  const rnd = () => ((x = (x * 16807) % 2147483647) / 2147483647)
  return Array.from({ length: n }, () => ({ lat: 37.752 + rnd() * 0.028, lon: -122.432 + rnd() * 0.036 }))
}

describe.skipIf(!ready)('matches the API', () => {
  const graph = ready ? decodeGraph(JSON.parse(readFileSync(FILE, 'utf8'))) : null!

  it('plans the same routes', async () => {
    const pts = points(60)
    let compared = 0, exact = 0, routes = 0
    for (let i = 0; i < pts.length; i += 2) {
      for (const preset of PRESET_ORDER) {
        const body = { origin: pts[i], destination: pts[i + 1], preset }
        const res = await fetch(`${API}/route`, {
          method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body),
        })
        if (res.status === 422) {
          expect(() => plan(graph, pts[i], pts[i + 1], PRESETS[preset])).toThrow()
          continue
        }
        const api: RouteResponse = await res.json()
        const web = plan(graph, pts[i], pts[i + 1], PRESETS[preset])
        const before = exact
        for (let k = 0; k < 2; k++) {
          const a = api.routes[k], w = web.routes[k]
          const where = `${preset} #${i} ${a.kind}`
          expect(w.reaches_destination, where).toBe(a.reaches_destination)
          expect(w.fits_profile, where).toBe(a.fits_profile)
          expect(w.breaks, where).toEqual(a.breaks)
          expect(w.summary.distance_m, where).toBeCloseTo(a.summary.distance_m, -1)
          if (a.gap_m !== null) expect(Math.abs(w.gap_m! - a.gap_m), where).toBeLessThanOrEqual(2)
          // same path: same directions, word for word. Near-ties can pick a different, equally good path
          // (lengths are stored to the centimeter), so those only need the same verdict and length
          if (Math.abs(w.summary.distance_m - a.summary.distance_m) < 0.15) {
            expect(w.steps.map((s) => s.instruction), where).toEqual(a.steps.map((s) => s.instruction))
            expect(w.steps.map((s) => s.detail), where).toEqual(a.steps.map((s) => s.detail))
            expect(w.segments.length, where).toBe(a.segments.length)
            exact++
          } else {
            expect(Math.abs(w.summary.distance_m - a.summary.distance_m) / a.summary.distance_m, where).toBeLessThan(0.01)
          }
          routes++
        }
        if (exact - before === 2) expect(web.identical).toBe(api.identical)
        compared++
      }
    }
    expect(compared).toBeGreaterThan(50)
    expect(exact / routes).toBeGreaterThan(0.9)
    console.info(`${exact} of ${routes} routes identical to the API`)
  }, 60_000)

  it('inspects the same spots', async () => {
    for (const pt of points(80, 7)) {
      const preset = 'walker'
      const api = await (await fetch(`${API}/inspect?lat=${pt.lat}&lon=${pt.lon}&preset=${preset}`)).json()
      const web = inspect(graph, pt, PRESETS[preset])
      expect(web.found).toBe(api.found)
      if (!api.found) continue
      expect(web.verdict).toBe(api.verdict)
      expect(web.kind).toBe(api.kind)
      expect(Math.abs(web.grade! - api.grade)).toBeLessThanOrEqual(0.11)
    }
  })
})
