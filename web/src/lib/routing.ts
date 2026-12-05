// Route planning in the browser. A line-by-line port of api/routing.py, with pgRouting's
// Dijkstra and PostGIS distance functions replaced by plain TypeScript.

import type { Feature, FeatureCollection, LineString } from 'geojson'
import { edgeCoords, type Graph } from './graph'
import type {
  Coord, InspectResponse, Maneuver, PathClass, Point, Profile, Route, RouteResponse, RouteSummary,
  Segment, SlopeClass, Step,
} from './types'

export const MAX_SNAP_M = 200 // further than this from any sidewalk = outside coverage
export const INSPECT_RADIUS_M = 25

export class OutsideCoverage extends Error {}

const round1 = (x: number) => Math.round(x * 10) / 10

// ---------- geometry ----------

// WGS84 radii of curvature at a latitude. At city scale this matches PostGIS geography
// (which measures on the spheroid) to well under a meter.
const A = 6378137, E2 = 0.00669437999014
function metersPerDegree(lat: number): [number, number] {
  const phi = (lat * Math.PI) / 180
  const w = Math.sqrt(1 - E2 * Math.sin(phi) ** 2)
  const m = (A * (1 - E2)) / w ** 3, n = A / w
  return [(Math.PI / 180) * n * Math.cos(phi), (Math.PI / 180) * m] // [per degree lon, per degree lat]
}

/** Distance in meters between two [lon, lat] points. */
export function distM(a: Coord, b: Coord): number {
  const [kx, ky] = metersPerDegree((a[1] + b[1]) / 2)
  return Math.hypot((b[0] - a[0]) * kx, (b[1] - a[1]) * ky)
}

/** Distance from p to segment ab. `scaleX` stretches longitude; 1 = plain degrees like PostGIS `<->`. */
function segDist(px: number, py: number, ax: number, ay: number, bx: number, by: number, scaleX: number) {
  const dx = (bx - ax) * scaleX, dy = by - ay
  const qx = (px - ax) * scaleX, qy = py - ay
  const len2 = dx * dx + dy * dy
  const t = len2 === 0 ? 0 : Math.max(0, Math.min(1, (qx * dx + qy * dy) / len2))
  return Math.hypot(qx - t * dx, qy - t * dy)
}

function edgeDistance(g: Graph, e: number, p: Point, scaleX: number) {
  let best = Infinity
  for (let k = g.geomStart[e]; k < g.geomStart[e + 1] - 1; k++) {
    const d = segDist(p.lon, p.lat, g.xy[2 * k], g.xy[2 * k + 1], g.xy[2 * k + 2], g.xy[2 * k + 3], scaleX)
    if (d < best) best = d
  }
  return best
}


// ---------- costs ----------

type Cost = (e: number, forward: boolean) => number // -1 = impassable that way

// cost in "effective meters": hills, unverified curbs and bad ramps all make an edge feel longer.
// a bad ramp makes its crosswalk cost 4x, so a ~15 m crossing is worth a ~45 m detour to avoid.
// an estimated sidewalk costs 1.25x, so confirmed blocks win small detours
function weight(g: Graph, e: number) {
  return g.length[e] * (1 + Math.abs(g.grade[e]) / 10)
    * (g.curb[e] === 'unknown' ? 1.5 : 1)
    * (g.steepRamp[e] || g.poorRamp[e] ? 4 : 1)
    * (g.estimated[e] ? 1.25 : 1)
}

export function profileCost(g: Graph, p: Profile): Cost {
  const up = p.max_uphill, down = p.max_downhill
  return (e, forward) => {
    const blocked = (p.avoid_steps && g.kind[e] === 'steps') || (p.require_ramps && g.curb[e] === 'barrier')
    // forward travel climbs at +grade; reverse travel climbs at -grade
    const climb = forward ? g.grade[e] : -g.grade[e]
    if (blocked || climb > up || -climb > down) return -1
    return weight(g, e)
  }
}

const shortestCost = (g: Graph): Cost => (e) => g.length[e]

// ---------- dijkstra ----------

class Heap {
  private keys: number[] = []
  private vals: number[] = []
  get size() { return this.keys.length }
  push(k: number, v: number) {
    const K = this.keys, V = this.vals
    let i = K.length
    K.push(k); V.push(v)
    while (i > 0) {
      const p = (i - 1) >> 1
      if (K[p] <= k) break
      K[i] = K[p]; V[i] = V[p]; i = p
    }
    K[i] = k; V[i] = v
  }
  pop(): [number, number] {
    const K = this.keys, V = this.vals
    const top: [number, number] = [K[0], V[0]]
    const k = K.pop()!, v = V.pop()!
    if (K.length) {
      let i = 0
      for (;;) {
        let c = 2 * i + 1
        if (c >= K.length) break
        if (c + 1 < K.length && K[c + 1] < K[c]) c++
        if (K[c] >= k) break
        K[i] = K[c]; V[i] = V[c]; i = c
      }
      K[i] = k; V[i] = v
    }
    return top
  }
}

interface Tree { dist: Float64Array; viaEdge: Int32Array; prev: Int32Array }

/** Directed Dijkstra from src. Stops early once dst is settled, or once costs pass `limit`. */
function dijkstra(g: Graph, cost: Cost, src: number, dst = -1, limit = Infinity): Tree {
  const n = g.nodeCount
  const dist = new Float64Array(n).fill(Infinity)
  const viaEdge = new Int32Array(n).fill(-1)
  const prev = new Int32Array(n).fill(-1)
  const done = new Uint8Array(n)
  dist[src] = 0
  const heap = new Heap()
  heap.push(0, src)
  while (heap.size) {
    const [d, u] = heap.pop()
    if (done[u]) continue
    if (d > limit) break
    done[u] = 1
    if (u === dst) break
    for (let k = g.adjStart[u]; k < g.adjStart[u + 1]; k++) {
      const e = g.adjEdge[k]
      const forward = g.source[e] === u
      const c = cost(e, forward)
      if (c < 0) continue
      const v = forward ? g.target[e] : g.source[e]
      const nd = d + c
      if (nd < dist[v]) {
        dist[v] = nd; viaEdge[v] = e; prev[v] = u
        heap.push(nd, v)
      }
    }
  }
  return { dist, viaEdge, prev }
}

/** One edge of a path, as PATH_SQL returns it: grade and geometry in travel direction. */
interface Row {
  edge: number
  kind: string
  curb: string | null
  steep: boolean
  poor: boolean
  length: number
  g: number
  coords: Coord[]
  osm: number
  surface: string | null
}

function rowsFrom(g: Graph, t: Tree, src: number, dst: number): Row[] {
  if (src === dst || !Number.isFinite(t.dist[dst])) return []
  const edges: [number, number][] = []
  for (let v = dst; v !== src; v = t.prev[v]) edges.push([t.viaEdge[v], t.prev[v]])
  edges.reverse()
  return edges.map(([e, from]) => {
    const fwd = g.source[e] === from
    return {
      edge: e, kind: g.kind[e], curb: g.curb[e], steep: !!g.steepRamp[e], poor: !!g.poorRamp[e],
      length: g.length[e], g: fwd ? g.grade[e] : -g.grade[e], coords: edgeCoords(g, e, !fwd),
      osm: g.osm[e], surface: g.surface[e],
    }
  })
}

function path(g: Graph, cost: Cost, src: number, dst: number): Row[] {
  return rowsFrom(g, dijkstra(g, cost, src, dst), src, dst)
}

// ---------- snapping ----------

/** Nearest node on the main network, like SNAP_SQL: ordered by plain degree distance. */
function snap(g: Graph, pt: Point, which: string): [number, number] {
  let best = -1, bestD = Infinity
  for (let i = 0; i < g.nodeCount; i++) {
    if (!g.main[i]) continue
    const d = (g.lon[i] - pt.lon) ** 2 + (g.lat[i] - pt.lat) ** 2
    if (d < bestD) { bestD = d; best = i }
  }
  const meters = best < 0 ? Infinity : distM([g.lon[best], g.lat[best]], [pt.lon, pt.lat])
  if (meters > MAX_SNAP_M) {
    throw new OutsideCoverage(`Your ${which} is outside the area Even covers so far: `
      + 'Downtown, SoMa and the Mission in San Francisco.')
  }
  return [best, meters]
}

// ---------- route ----------

export function slopeClass(grade: number, p: Profile): SlopeClass {
  if (grade > p.max_uphill || -grade > p.max_downhill) return 'over'
  return Math.abs(grade) < 3 ? 'easy' : 'moderate'
}

/** Merge consecutive edges that look the same, so the map draws fewer lines. */
function segments(rows: Row[], p: Profile): Segment[] {
  const out: Segment[] = []
  for (const r of rows) {
    const cls = slopeClass(r.g, p)
    const last = out[out.length - 1]
    if (last && last.kind === r.kind && last.slope === cls && last.curb === null && r.curb === null
        && !(r.steep || r.poor)) {
      last.coordinates.push(...r.coords.slice(1))
      last.length_m = round1(last.length_m + r.length)
      if (Math.abs(r.g) > Math.abs(last.grade)) last.grade = round1(r.g)
    } else {
      out.push({
        kind: r.kind, slope: cls, grade: round1(r.g), length_m: round1(r.length), curb: r.curb,
        ramp_issue: r.steep || r.poor, coordinates: r.coords.slice(),
      })
    }
  }
  return out
}

function summarize(rows: Row[], p: Profile): [RouteSummary, string[]] {
  const dist = rows.reduce((a, r) => a + r.length, 0)
  // uphill slows you down, floor at 40% of flat speed
  const dur = rows.reduce((a, r) => a + r.length / (p.speed_mps * Math.max(0.4, 1 - Math.max(r.g, 0) / 20)), 0)
  const grades = rows.length ? rows.map((r) => r.g) : [0]
  // a crosswalk is split into several edges, count each OSM crossing once
  const crosswalks = (test: (r: Row) => boolean) => new Set(rows.filter(test).map((r) => r.osm)).size

  const s: RouteSummary = {
    distance_m: round1(dist),
    duration_s: Math.round(dur),
    max_uphill: round1(Math.max(Math.max(...grades), 0)),
    max_downhill: round1(Math.max(-Math.min(...grades), 0)),
    steps: crosswalks((r) => r.kind === 'steps'),
    barrier_curbs: crosswalks((r) => r.curb === 'barrier'),
    unknown_curbs: crosswalks((r) => r.curb === 'unknown'),
    steep_ramps: crosswalks((r) => r.steep),
    poor_ramps: crosswalks((r) => r.poor),
  }
  const breaks: string[] = []
  if (s.max_uphill > p.max_uphill) breaks.push('uphill')
  if (s.max_downhill > p.max_downhill) breaks.push('downhill')
  if (p.avoid_steps && s.steps) breaks.push('steps')
  if (p.require_ramps && s.barrier_curbs) breaks.push('curb')
  return [s, breaks]
}

export function plan(g: Graph, origin: Point, destination: Point, p: Profile): RouteResponse {
  const [src, srcD] = snap(g, origin, 'starting point')
  const [dst, dstD] = snap(g, destination, 'destination')
  const cost = profileCost(g, p)

  let rows = path(g, cost, src, dst)
  let reaches = true
  let gap: number | null = null
  if (!rows.length && src !== dst) {
    // nothing fits the profile all the way, so get as close as the limits allow
    const tree = dijkstra(g, cost, src)
    let near = src, nearD = Infinity
    const target: Coord = [destination.lon, destination.lat]
    for (let i = 0; i < g.nodeCount; i++) {
      if (!Number.isFinite(tree.dist[i])) continue
      const d = distM([g.lon[i], g.lat[i]], target)
      if (d < nearD) { nearD = d; near = i }
    }
    rows = rowsFrom(g, tree, src, near)
    reaches = false
    gap = Math.round(nearD)
  }

  const shortRows = path(g, shortestCost(g), src, dst)

  const routes: Route[] = ([
    ['fits_profile', rows, reaches, gap],
    ['shortest', shortRows, true, null],
  ] as const).map(([kind, r, ok, gp]) => {
    const [summary, breaks] = summarize(r, p)
    return {
      kind, reaches_destination: ok, gap_m: gp, fits_profile: breaks.length === 0, breaks, summary,
      segments: segments(r, p), steps: directions(r, p, ok),
    }
  })

  const same = rows.length === shortRows.length && rows.every((r, i) => r.edge === shortRows[i].edge)
  return {
    profile: p,
    origin_snap_m: round1(srcD),
    destination_snap_m: round1(dstD),
    identical: same,
    routes,
  }
}

// ---------- tap to inspect ----------

export function inspect(g: Graph, pt: Point, p: Profile): InspectResponse {
  const empty: InspectResponse = {
    found: false, point: pt, kind: null, name: null, surface: null, grade: null, length_m: null,
    curb: null, ramp_issue: false, access: null, verdict: null, coordinates: [],
  }
  // nearest by plain degrees like `<->`, then measured in meters
  let best = -1, bestD = Infinity
  for (let e = 0; e < g.edgeCount; e++) {
    const d = edgeDistance(g, e, pt, 1)
    if (d < bestD) { bestD = d; best = e }
  }
  if (best < 0) return empty
  const [kx, ky] = metersPerDegree(pt.lat)
  const meters = edgeDistance(g, best, pt, kx / ky) * ky
  if (meters > INSPECT_RADIUS_M) return empty

  const kind = g.kind[best], grade = g.grade[best], curb = g.curb[best]
  const rampIssue = !!(g.steepRamp[best] || g.poorRamp[best])
  const steep = Math.abs(grade)
  const blocked = (kind === 'steps' && p.avoid_steps) || (curb === 'barrier' && p.require_ramps)
  const fwd = grade <= p.max_uphill && -grade <= p.max_downhill
  const rev = -grade <= p.max_uphill && grade <= p.max_downhill

  let access: InspectResponse['access'], verdict: string
  if (kind === 'steps' && p.avoid_steps) {
    access = 'none'; verdict = 'Steps, not usable with your profile'
  } else if (blocked) {
    access = 'none'; verdict = 'No curb ramp here, not usable with your profile'
  } else if (fwd && rev) {
    access = 'both_ways'; verdict = 'Works both ways for you'
  } else if (fwd || rev) {
    // one direction fails: say which one still works
    access = 'one_way'
    verdict = steep <= p.max_downhill ? 'Only works going downhill for you' : 'Only works going uphill for you'
  } else {
    access = 'none'; verdict = 'Too steep for you either way'
  }
  if (rampIssue && access !== 'none') verdict += '. A ramp here is steep or worn'

  return {
    found: true, point: pt, kind, name: g.name[best], surface: g.surface[best],
    grade: round1(steep), length_m: round1(g.length[best]), curb, ramp_issue: rampIssue,
    access, verdict, coordinates: edgeCoords(g, best),
  }
}

// ---------- slope layer ----------

/** Class of every path for a profile, like NETWORK_SQL. In the browser the whole area is drawn at once. */
export function pathClass(g: Graph, e: number, p: Profile): PathClass | null {
  const kind = g.kind[e]
  if (kind === 'elevator') return null
  if (kind === 'steps') return 'steps'
  if (g.curb[e] === 'barrier') return 'barrier'
  // "over" means too steep in at least one direction for this profile
  const a = Math.abs(g.grade[e])
  if (a > Math.min(p.max_uphill, p.max_downhill)) return 'over'
  return a >= 3 ? 'moderate' : 'easy'
}

export function networkGeoJSON(g: Graph, p: Profile): FeatureCollection<LineString> {
  const features: Feature<LineString>[] = []
  for (let e = 0; e < g.edgeCount; e++) {
    const cls = pathClass(g, e, p)
    if (!cls) continue
    features.push({ type: 'Feature', properties: { cls }, geometry: { type: 'LineString', coordinates: edgeCoords(g, e) } })
  }
  return { type: 'FeatureCollection', features }
}

// ---------- turn-by-turn ----------

const TURN_SLIGHT = 20 // degrees of heading change before it counts as a turn at all
const TURN_FULL = 55
const TURN_SHARP = 150
const CONNECTOR_M = 8 // tiny footway links between sidewalk and crosswalk; fold them in
const SLIVER_M = 12 // steps shorter than this fold into their neighbors

/** Compass heading from a to b, degrees clockwise from north. */
function bearing(a: Coord, b: Coord) {
  const lat = (((a[1] + b[1]) / 2) * Math.PI) / 180
  const dx = (b[0] - a[0]) * Math.cos(lat)
  const dy = b[1] - a[1]
  return ((Math.atan2(dx, dy) * 180) / Math.PI + 360) % 360
}

function cardinal(deg: number) {
  const names = ['north', 'northeast', 'east', 'southeast', 'south', 'southwest', 'west', 'northwest']
  return names[Math.floor((deg + 22.5) / 45) % 8]
}

type Turn = Exclude<Maneuver, 'start' | 'cross' | 'arrive'>

/** Heading change in degrees, -180..180, positive = right. */
function turnOf(delta: number): Turn {
  const a = Math.abs(delta)
  const side = delta > 0 ? 'right' : 'left'
  if (a < TURN_SLIGHT) return 'straight'
  if (a < TURN_FULL) return `slight_${side}`
  if (a < TURN_SHARP) return side
  return `sharp_${side}`
}

const headingDelta = (start: number, end: number) => ((start - end + 540) % 360) - 180

const ON: Record<string, string> = {
  sidewalk: 'on the sidewalk', footway: 'on the path', pedestrian: 'through the plaza',
  steps: 'up the steps', elevator: 'in the elevator',
}
const TURN_WORDS: Record<Turn, string> = {
  straight: 'Continue', slight_left: 'Slight left', slight_right: 'Slight right',
  left: 'Turn left', right: 'Turn right', sharp_left: 'Sharp left', sharp_right: 'Sharp right',
}
const CURB_WORDS: Record<string, string> = {
  ramp: 'Curb ramps', flush: 'Level with the street', barrier: 'No curb ramp', unknown: 'Curbs not surveyed',
}
const CURB_RANK: Record<string, number> = { barrier: 3, unknown: 2, flush: 1, ramp: 0 }

function slopeWords(g: number, p: Profile) {
  const a = Math.abs(g)
  const way = g > 0 ? 'uphill' : 'downhill'
  if (a < 2) return 'Flat'
  if ((g > 0 && a > p.max_uphill) || (g < 0 && a > p.max_downhill)) return `Steep ${way}, ${a.toFixed(1)}%`
  return `${a < 5 ? 'Gentle' : 'Moderate'} ${way}, ${a.toFixed(1)}%`
}

const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1).toLowerCase()

interface Group {
  kind: string
  turn: Turn
  length: number
  grade: number
  curb: string | null
  ramp_issue: boolean
  surface: string | null
  start_b: number
  end_b: number
  at: Coord
  end: Coord
  then?: boolean
}

/** Group path edges into human steps: a new step when the kind of path changes
 * or the heading turns, with tiny connectors folded into their neighbors. */
function directions(rows: Row[], p: Profile, reaches: boolean): Step[] {
  let groups: Group[] = []
  for (const r of rows) {
    const coords = r.coords
    if (coords.length < 2) continue
    const startB = bearing(coords[0], coords[1])
    const endB = bearing(coords[coords.length - 2], coords[coords.length - 1])
    const last = groups[groups.length - 1]
    if (last && r.kind === 'footway' && r.length < CONNECTOR_M) {
      last.length += r.length // connector: part of whatever came before
      last.end_b = endB
      continue
    }
    let turn: Turn = 'straight'
    if (last) {
      turn = turnOf(headingDelta(startB, last.end_b))
      const sameLine = turn === 'straight' || (r.kind === 'crossing' && last.kind === 'crossing')
      if (r.kind === last.kind && sameLine) {
        last.length += r.length
        last.end_b = endB
        if (Math.abs(r.g) > Math.abs(last.grade)) last.grade = r.g
        if (r.curb && (CURB_RANK[r.curb] ?? 0) > (CURB_RANK[last.curb ?? 'ramp'] ?? 0)) last.curb = r.curb
        last.ramp_issue ||= r.steep || r.poor
        last.surface = last.surface || r.surface
        continue
      }
    }
    groups.push({
      kind: r.kind, turn, length: r.length, grade: r.g, curb: r.curb, ramp_issue: r.steep || r.poor,
      surface: r.surface, start_b: startB, end_b: endB, at: coords[0], end: coords[coords.length - 1],
    })
  }

  groups = consolidate(groups)

  const steps: Step[] = groups.map((gr, i) => {
    const on = ON[gr.kind] ?? 'on the path'
    let maneuver: Maneuver, text: string
    if (i === 0) {
      maneuver = 'start'
      text = gr.kind !== 'crossing' ? `Head ${cardinal(gr.start_b)} ${on}` : `Head ${cardinal(gr.start_b)} and cross the street`
    } else if (gr.kind === 'crossing') {
      maneuver = 'cross'
      text = gr.turn === 'straight' ? 'Cross the street' : `${TURN_WORDS[gr.turn]} and cross the street`
      if (gr.then) text += ', then continue'
    } else {
      maneuver = gr.turn
      text = `${TURN_WORDS[gr.turn]} ${on}`
    }

    const bits = [slopeWords(gr.grade, p)]
    if (gr.kind === 'crossing') {
      const curb = CURB_WORDS[gr.curb ?? 'unknown'] ?? CURB_WORDS.unknown
      bits.push(curb + (gr.ramp_issue && gr.curb !== 'barrier' ? ', one is steep or worn' : ''))
    } else if (gr.surface) {
      bits.push(capitalize(gr.surface.replaceAll('_', ' ')))
    }

    return {
      maneuver, instruction: text, detail: bits.join(' · '), length_m: round1(gr.length),
      grade: round1(gr.grade), slope: slopeClass(gr.grade, p), kind: gr.kind, curb: gr.curb, coordinate: gr.at,
    }
  })

  if (groups.length) {
    steps.push({
      maneuver: 'arrive',
      instruction: reaches ? 'Arrive at your destination' : 'The closest point within your limits',
      detail: null, length_m: 0, grade: 0, slope: 'easy', kind: null, curb: null,
      coordinate: groups[groups.length - 1].end,
    })
  }
  return steps
}

/** Fewer, more meaningful steps:
 * - slivers (short pieces) fold into the step before them, keeping the heading before the sliver,
 *   so a real turn still shows up on the next step
 * - a crossing followed by sidewalk straight ahead becomes one step: "Cross the street, then continue"
 * Turns are recomputed against whatever step they now follow. */
function consolidate(groups: Group[]): Group[] {
  const out: Group[] = []
  groups.forEach((g, i) => {
    const isLast = i === groups.length - 1
    const prev = out[out.length - 1]
    if (prev && g.kind !== 'crossing' && g.length < SLIVER_M && !isLast) {
      prev.length += g.length // fold; keep prev.end_b so the next turn still counts
      return
    }
    if (prev) g.turn = turnOf(headingDelta(g.start_b, prev.end_b))

    if (prev && prev.kind === 'crossing' && !prev.then && g.kind === 'sidewalk' && g.turn === 'straight') {
      prev.then = true
      prev.length += g.length
      if (Math.abs(g.grade) > Math.abs(prev.grade)) prev.grade = g.grade
      prev.end_b = g.end_b
      prev.end = g.end
      prev.surface = prev.surface || g.surface
      return
    }
    if (prev && prev.kind === g.kind && g.turn === 'straight' && g.kind !== 'crossing') {
      prev.length += g.length // two straight pieces of the same thing
      if (Math.abs(g.grade) > Math.abs(prev.grade)) prev.grade = g.grade
      prev.end_b = g.end_b
      prev.end = g.end
      return
    }
    out.push(g)
  })
  return out
}

// ---------- reach: everywhere you can get to in a time, within your limits ----------

/** Seconds to travel an edge one way, or -1 when the profile can't use it that way. */
export function travelTime(g: Graph, p: Profile): Cost {
  return (e, forward) => {
    const blocked = (p.avoid_steps && g.kind[e] === 'steps') || (p.require_ramps && g.curb[e] === 'barrier')
    const climb = forward ? g.grade[e] : -g.grade[e]
    if (blocked || climb > p.max_uphill || -climb > p.max_downhill) return -1
    // same pace model as the route summary: uphill slows you down, floor at 40% of flat speed
    return g.length[e] / (p.speed_mps * Math.max(0.4, 1 - Math.max(climb, 0) / 20))
  }
}

export interface Reach {
  origin: Point
  snap_m: number
  seconds: number
  radius_m: number // the furthest anyone could go on flat ground in the time
  sidewalk_m: number // length of path reachable
  nearby_m: number // length of all path inside the ring, reachable or not
  reached: FeatureCollection<LineString> // paths you can get to
  blocked: FeatureCollection<LineString> // paths inside the ring your limits rule out
  time: Float64Array // seconds to each node, Infinity if out of reach
}

/** Part of an edge's line, from fraction a to b of its length. */
function slice(coords: Coord[], a: number, b: number): Coord[] {
  const legs = coords.slice(1).map((c, i) => distM(coords[i], c))
  const total = legs.reduce((x, y) => x + y, 0) || 1
  const at = (f: number): [Coord, number] => {
    let want = f * total
    for (let i = 0; i < legs.length; i++) {
      if (want <= legs[i] || i === legs.length - 1) {
        const t = legs[i] ? Math.min(1, want / legs[i]) : 0
        return [[coords[i][0] + (coords[i + 1][0] - coords[i][0]) * t, coords[i][1] + (coords[i + 1][1] - coords[i][1]) * t], i]
      }
      want -= legs[i]
    }
    return [coords[coords.length - 1], legs.length - 1]
  }
  const [p0, i0] = at(a)
  const [p1, i1] = at(b)
  return [p0, ...coords.slice(i0 + 1, i1 + 1), p1]
}

export function reach(g: Graph, origin: Point, p: Profile, seconds: number): Reach {
  const [src, snapM] = snap(g, origin, 'starting point')
  const cost = travelTime(g, p)
  const { dist } = dijkstra(g, cost, src, -1, seconds)
  const radius = seconds * p.speed_mps
  const here: Coord = [g.lon[src], g.lat[src]]

  const reached: Feature<LineString>[] = []
  const blocked: Feature<LineString>[] = []
  let meters = 0, nearby = 0
  const line = (coordinates: Coord[]): Feature<LineString> => ({ type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates } })

  for (let e = 0; e < g.edgeCount; e++) {
    if (g.kind[e] === 'elevator') continue
    const mid = g.geomStart[e] + Math.floor((g.geomStart[e + 1] - g.geomStart[e]) / 2)
    const inside = distM(here, [g.xy[2 * mid], g.xy[2 * mid + 1]]) <= radius
    if (inside) nearby += g.length[e]
    const s = g.source[e], t = g.target[e]
    const fwd = cost(e, true), rev = cost(e, false)
    // how far along the edge you get from each end before time runs out
    const fromS = fwd >= 0 && dist[s] <= seconds ? Math.min(1, (seconds - dist[s]) / Math.max(fwd, 1e-6)) : 0
    const fromT = rev >= 0 && dist[t] <= seconds ? Math.min(1, (seconds - dist[t]) / Math.max(rev, 1e-6)) : 0
    if (fromS + fromT >= 1) {
      reached.push(line(edgeCoords(g, e)))
      meters += g.length[e]
      continue
    }
    if (fromS > 0.02) { reached.push(line(slice(edgeCoords(g, e), 0, fromS))); meters += g.length[e] * fromS }
    if (fromT > 0.02) { reached.push(line(slice(edgeCoords(g, e), 1 - fromT, 1))); meters += g.length[e] * fromT }
    // inside the ring but ruled out by a hill, steps or a missing ramp, both ways
    if (fwd < 0 && rev < 0 && inside) blocked.push(line(edgeCoords(g, e)))
  }

  return {
    origin, snap_m: round1(snapM), seconds, radius_m: radius, sidewalk_m: Math.round(meters), nearby_m: Math.round(nearby),
    reached: { type: 'FeatureCollection', features: reached },
    blocked: { type: 'FeatureCollection', features: blocked },
    time: dist,
  }
}

/** Seconds to the reachable sidewalk nearest a point, if one is within `within` meters. */
export function timeTo(g: Graph, r: Reach, pt: Point, within = 60): number | null {
  let best: number | null = null
  for (let i = 0; i < g.nodeCount; i++) {
    if (r.time[i] > r.seconds) continue
    if (Math.abs(g.lat[i] - pt.lat) > 0.001 || Math.abs(g.lon[i] - pt.lon) > 0.0013) continue
    if (distM([g.lon[i], g.lat[i]], [pt.lon, pt.lat]) > within) continue
    if (best === null || r.time[i] < best) best = r.time[i]
  }
  return best
}
