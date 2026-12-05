// The sidewalk graph exported by pipeline/export_web.py, unpacked into typed arrays.

import type { Coord } from './types'

export interface GraphFile {
  version: number
  area: string
  bbox: [number, number, number, number] // west, south, east, north
  generated: string
  kinds: string[]
  curbs: string[]
  surfaces: string[]
  names: string[]
  nodes: { lon: number[]; lat: number[]; main: number[] }
  edges: {
    s: number[]; t: number[]; osm: number[]; kind: number[]; len: number[]; grade: number[]
    curb: number[]; flags: number[]; surface: number[]; name: number[]; gn: number[]; g: number[]
  }
}

export interface Graph {
  area: string
  bbox: [number, number, number, number]
  generated: string
  nodeCount: number
  edgeCount: number
  // nodes
  lon: Float64Array
  lat: Float64Array
  main: Uint8Array
  // edges
  source: Int32Array
  target: Int32Array
  osm: Int32Array
  length: Float64Array
  grade: Float64Array // percent, source -> target
  kind: string[]
  curb: (string | null)[]
  steepRamp: Uint8Array
  poorRamp: Uint8Array
  estimated: Uint8Array   // sidewalk the pipeline filled in with no map or city data behind it
  surface: (string | null)[]
  name: (string | null)[]
  geomStart: Int32Array // edge i's points are xy[2*geomStart[i] .. 2*geomStart[i+1])
  xy: Float64Array
  // edges touching each node, CSR
  adjStart: Int32Array
  adjEdge: Int32Array
}

export function decodeGraph(f: GraphFile): Graph {
  const n = f.nodes.lon.length
  const m = f.edges.s.length
  const lon = new Float64Array(n), lat = new Float64Array(n)
  for (let i = 0; i < n; i++) {
    lon[i] = f.nodes.lon[i] / 1e6
    lat[i] = f.nodes.lat[i] / 1e6
  }

  const E = f.edges
  const length = new Float64Array(m), grade = new Float64Array(m)
  const steepRamp = new Uint8Array(m), poorRamp = new Uint8Array(m), estimated = new Uint8Array(m)
  const kind: string[] = new Array(m), curb: (string | null)[] = new Array(m)
  const surface: (string | null)[] = new Array(m), name: (string | null)[] = new Array(m)
  const geomStart = new Int32Array(m + 1)
  for (let i = 0; i < m; i++) {
    length[i] = E.len[i] / 100
    grade[i] = E.grade[i] / 1e4
    kind[i] = f.kinds[E.kind[i]]
    curb[i] = E.curb[i] < 0 ? null : f.curbs[E.curb[i]]
    steepRamp[i] = E.flags[i] & 1
    poorRamp[i] = (E.flags[i] >> 1) & 1
    estimated[i] = (E.flags[i] >> 2) & 1
    surface[i] = E.surface[i] < 0 ? null : f.surfaces[E.surface[i]]
    name[i] = E.name[i] < 0 ? null : f.names[E.name[i]]
    geomStart[i + 1] = geomStart[i] + E.gn[i]
  }

  // geometry is delta encoded across the whole file
  const xy = new Float64Array(E.g.length)
  let x = 0, y = 0
  for (let i = 0; i < E.g.length; i += 2) {
    x += E.g[i]
    y += E.g[i + 1]
    xy[i] = x / 1e6
    xy[i + 1] = y / 1e6
  }

  const source = Int32Array.from(E.s), target = Int32Array.from(E.t)
  const degree = new Int32Array(n + 1)
  for (let i = 0; i < m; i++) {
    if (source[i] === target[i]) continue // a loop never helps a route
    degree[source[i] + 1]++
    degree[target[i] + 1]++
  }
  for (let i = 0; i < n; i++) degree[i + 1] += degree[i]
  const adjStart = degree.slice()
  const fill = degree.slice(0, n)
  const adjEdge = new Int32Array(adjStart[n])
  for (let i = 0; i < m; i++) {
    if (source[i] === target[i]) continue
    adjEdge[fill[source[i]]++] = i
    adjEdge[fill[target[i]]++] = i
  }

  return {
    area: f.area, bbox: f.bbox, generated: f.generated, nodeCount: n, edgeCount: m,
    lon, lat, main: Uint8Array.from(f.nodes.main),
    source, target, osm: Int32Array.from(E.osm), length, grade, kind, curb, steepRamp, poorRamp, estimated,
    surface, name, geomStart, xy, adjStart, adjEdge,
  }
}

export function edgeCoords(g: Graph, e: number, reverse = false): Coord[] {
  const out: Coord[] = []
  for (let k = g.geomStart[e]; k < g.geomStart[e + 1]; k++) out.push([g.xy[2 * k], g.xy[2 * k + 1]])
  return reverse ? out.reverse() : out
}

export async function loadGraph(url: string, signal?: AbortSignal): Promise<Graph> {
  const missing = 'The sidewalk map data is missing. Run pipeline/export_web.py, then reload.'
  const res = await fetch(url, { signal })
  // dev servers answer a missing file with the app's own HTML page, not a 404
  if (!res.ok || !(res.headers.get('content-type') ?? '').includes('json')) throw new Error(missing)
  try {
    return decodeGraph(await res.json())
  } catch {
    throw new Error(missing)
  }
}
