import * as maplibregl from 'maplibre-gl'
import { type GeoJSONSource, type LngLatBoundsLike, type StyleSpecification } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import { useEffect, useRef, useState } from 'react'
import type { Feature, FeatureCollection, Geometry } from 'geojson'
import type { Graph } from '../lib/graph'
import { COVERAGE } from '../lib/places'
import { addRisoPatterns, RAIL_STATION_FILTER, RISO, risoStyle } from '../lib/riso'
import { networkGeoJSON, type Reach } from '../lib/routing'
import type { Coord, InspectResponse, Point, Profile, Route } from '../lib/types'
import { Ring, type RingLabels, type Knob } from './Ring'

// bundlers don't follow MapLibre's own worker lookup, so point it at the copied file
maplibregl.setWorkerUrl(new URL(workerUrl, location.href).href)

// if the basemap can't load, the routes still draw on the plain inks
const fallback = (color: string): StyleSpecification => ({
  version: 8, sources: {},
  layers: [{ id: 'ground', type: 'background', paint: { 'background-color': color } }],
})

const C = { ink: RISO.ink, paper: RISO.paper, easy: '#15803d', moderate: '#d98e04', over: '#1a1a1a' }

const empty = (): FeatureCollection => ({ type: 'FeatureCollection', features: [] })
const fc = (features: Feature[]): FeatureCollection => ({ type: 'FeatureCollection', features })
const line = (coordinates: Coord[], properties: Record<string, unknown> = {}): Feature => ({
  type: 'Feature', properties, geometry: { type: 'LineString', coordinates } as Geometry,
})
const point = (coordinates: Coord, properties: Record<string, unknown> = {}): Feature => ({
  type: 'Feature', properties, geometry: { type: 'Point', coordinates } as Geometry,
})

export interface Padding { top: number; right: number; bottom: number; left: number }
export interface RingSpec { center: Point; meters: number }
export interface Station { name: string; point: Point }

function el(className: string, html = '') {
  const d = document.createElement('div')
  d.className = className
  d.innerHTML = html
  return d
}

const pinHtml = (letter: 'A' | 'B') =>
  `<span class="pin big ${letter === 'B' ? 'b' : ''}" style="--size:30px">${letter}</span>`

// manual wheelchair glyph, the same one as the profile picker
const GAP_ICON = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="#111" stroke-width="2.4" '
  + 'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="13" cy="4" r="2"/>'
  + '<path d="M12 7.5v5.5h5l2.5 5.5"/><path d="M12 10h4"/><path d="M8.5 10.6a5.5 5.5 0 1 0 7.2 7.1"/></svg>'

/** A point `meters` east of `p`, for measuring the ring on screen. */
function east(p: Point, meters: number): [number, number] {
  return [p.lon + meters / (111320 * Math.cos((p.lat * Math.PI) / 180)), p.lat]
}

/** Our layers: the same on both plates, so they read across the ring's edge. */
function addDataLayers(m: maplibregl.Map) {
  for (const id of ['network', 'route', 'gap', 'inspect', 'reach', 'reach-blocked', 'stops', 'reach-stations']) {
    m.addSource(id, { type: 'geojson', data: empty() })
  }
  const width = (base: number): maplibregl.ExpressionSpecification =>
    ['interpolate', ['exponential', 1.6], ['zoom'], 13, base * 0.45, 16, base, 19, base * 2.4]
  // under the map labels, so street names stay readable
  const below = m.getLayer('street-names') ? 'street-names' : undefined
  const add = (layer: maplibregl.AddLayerObject) => m.addLayer(layer, below)

  // slope layer, with a paper edge so the colors read on orange
  add({ id: 'network-paper', type: 'line', source: 'network', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': C.paper, 'line-width': width(6) } })
  add({ id: 'network', type: 'line', source: 'network', filter: ['!=', ['get', 'cls'], 'steps'],
    layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': ['match', ['get', 'cls'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(3) } })
  add({ id: 'network-steps', type: 'line', source: 'network', filter: ['==', ['get', 'cls'], 'steps'],
    paint: { 'line-color': C.ink, 'line-width': width(3), 'line-dasharray': [0.7, 1] } })

  // reach: everywhere you can get to, in ink; what your limits rule out, dotted
  add({ id: 'reach-blocked', type: 'line', source: 'reach-blocked', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.ink, 'line-width': width(2), 'line-dasharray': [0.2, 1.6], 'line-opacity': 0.75 } })
  add({ id: 'reach', type: 'line', source: 'reach', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': C.ink, 'line-width': width(2.4) } })

  add({ id: 'gap-paper', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.paper, 'line-width': 7 } })
  add({ id: 'gap', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.ink, 'line-width': 3, 'line-dasharray': [0.3, 2] } })

  // the route is printed on a strip of paper, then an ink casing, the slope colors, and white
  // dashes over anything above your limits: readable without relying on color
  add({ id: 'route-paper', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': C.paper, 'line-width': width(30) } })
  add({ id: 'route-casing', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': C.ink, 'line-width': width(13) } })
  add({ id: 'route', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': ['match', ['get', 'slope'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(8) } })
  add({ id: 'route-over', type: 'line', source: 'route', filter: ['==', ['get', 'slope'], 'over'], layout: { 'line-cap': 'round' },
    paint: { 'line-color': '#ffffff', 'line-width': width(2.5), 'line-dasharray': [1, 2.5] } })

  // each direction step is a stop on the line: dots for turns, squares for crossings
  add({ id: 'stops', type: 'circle', source: 'stops', filter: ['!=', ['get', 'cross'], true],
    paint: { 'circle-color': C.ink, 'circle-radius': width(5), 'circle-stroke-color': C.paper, 'circle-stroke-width': 2 } })
  add({ id: 'stops-cross', type: 'symbol', source: 'stops', filter: ['==', ['get', 'cross'], true],
    layout: { 'icon-image': 'stop-square', 'icon-size': ['interpolate', ['linear'], ['zoom'], 13, 0.6, 16, 1, 19, 1.6], 'icon-allow-overlap': true } })

  // stations you can reach are stamped black
  add({ id: 'reach-stations', type: 'circle', source: 'reach-stations',
    paint: {
      'circle-color': ['case', ['get', 'reached'], C.ink, C.paper], 'circle-stroke-color': ['case', ['get', 'reached'], C.paper, C.ink],
      'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, 5, 17, 9], 'circle-stroke-width': 2.5,
    } })

  add({ id: 'inspect-casing', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.ink, 'line-width': 10 } })
  add({ id: 'inspect', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' },
    paint: { 'line-color': '#ffffff', 'line-width': 4 } })
}

export function MapView(props: {
  graph: Graph | null
  profile: Profile
  slopeLayer: boolean
  route: Route | null
  showRoute: boolean
  origin: Point
  destination: Point
  showDestination: boolean
  inspected: InspectResponse | null
  tapped: Point | null
  hover: Coord | null
  reach: Reach | null
  stations: (Station & { reached: boolean })[]
  ring: RingSpec | null
  ringLabels: RingLabels | null
  knob: Knob | null
  fitKey: string
  flyTo: { coord: Coord; n: number } | null
  padding: Padding
  onTap: (p: Point) => void
  onDrag: (which: 'origin' | 'destination', p: Point) => void
  onDragEnd: (which: 'origin' | 'destination', p: Point) => void
  onStations?: (s: Station[]) => void
}) {
  const box = useRef<HTMLDivElement>(null)
  const outer = useRef<maplibregl.Map | null>(null)
  const inner = useRef<maplibregl.Map | null>(null)
  const plate = useRef<HTMLDivElement | null>(null)
  const ready = useRef<maplibregl.Map[]>([])
  const markers = useRef<{ a?: maplibregl.Marker; b?: maplibregl.Marker; tap?: maplibregl.Marker; gap?: maplibregl.Marker; hover?: maplibregl.Marker; curbs: maplibregl.Marker[] }>({ curbs: [] })
  const lastStations = useRef('')
  const [tick, setTick] = useState(0) // bumps when a plate finishes loading, so data effects re-run
  const [screen, setScreen] = useState<{ x: number; y: number; r: number; badgeAt: number } | null>(null)
  const latest = useRef(props)
  latest.current = props

  /** Every loaded plate. Data goes to both. */
  const each = (fn: (m: maplibregl.Map) => void) => ready.current.forEach(fn)
  const setData = (id: string, data: FeatureCollection) =>
    each((m) => (m.getSource(id) as GeoJSONSource | undefined)?.setData(data))

  // where the ring sits on screen; the paper plate is clipped to it
  const placeRing = () => {
    const m = outer.current, r = latest.current.ring
    if (!m || !plate.current) return
    if (!r) {
      plate.current.style.clipPath = 'circle(0px at 0 0)'
      setScreen(null)
      return
    }
    const c = m.project([r.center.lon, r.center.lat])
    const e = m.project(east(r.center, r.meters))
    const px = Math.hypot(e.x - c.x, e.y - c.y)
    plate.current.style.clipPath = `circle(${px}px at ${c.x}px ${c.y}px)`
    // put the badge where it won't sit on A or B
    const pins = [latest.current.origin, ...(latest.current.showDestination ? [latest.current.destination] : [])]
      .map((p) => m.project([p.lon, p.lat]))
      .filter((p) => Math.hypot(p.x - c.x, p.y - c.y) > px * 0.6)
      .map((p) => (Math.atan2(p.x - c.x, -(p.y - c.y)) * 180) / Math.PI)
    const gap = (a: number, b: number) => Math.abs(((a - b + 540) % 360) - 180)
    const badgeAt = [40, -40, 65, -65].reduce((best, a) =>
      Math.min(...pins.map((p) => gap(a, p)), 360) > Math.min(...pins.map((p) => gap(best, p)), 360) + 25 ? a : best, 40)
    setScreen({ x: c.x, y: c.y, r: px, badgeAt })
  }

  // ---- create once: the orange plate, and the paper plate inside it, clipped to the ring ----
  useEffect(() => {
    const [w, s, e, n] = COVERAGE.bbox
    const o = new maplibregl.Map({
      container: box.current!,
      style: risoStyle('ground'),
      bounds: [[w, s], [e, n]],
      maxBounds: [[w - 0.06, s - 0.05], [e + 0.06, n + 0.05]],
      attributionControl: { compact: true },
      dragRotate: false,
      pitchWithRotate: false,
    })
    o.touchZoomRotate.disableRotation()
    addRisoPatterns(o)
    outer.current = o

    // the paper plate goes between the canvas and the markers, so pins stay on top of both
    const div = document.createElement('div')
    div.className = 'plate-paper'
    div.style.clipPath = 'circle(0px at 0 0)'
    o.getCanvasContainer().insertBefore(div, o.getCanvas().nextSibling)
    plate.current = div
    const i = new maplibregl.Map({
      container: div, style: risoStyle('paper'), interactive: false, attributionControl: false,
      center: o.getCenter(), zoom: o.getZoom(),
    })
    addRisoPatterns(i)
    inner.current = i

    const sync = () => {
      i.jumpTo({ center: o.getCenter(), zoom: o.getZoom(), bearing: o.getBearing(), pitch: o.getPitch(), padding: o.getPadding() })
      placeRing()
    }
    o.on('move', sync)
    o.on('resize', () => { i.resize(); sync() })

    const setup = (m: maplibregl.Map, ground: string) => {
      let done = false
      const go = () => {
        if (done) return
        done = true
        addDataLayers(m)
        ready.current.push(m)
        setTick((t) => t + 1)
      }
      m.on('error', (ev) => {
        if (!done && /style|fetch|Failed/i.test(String(ev.error?.message ?? ''))) {
          m.setStyle(fallback(ground))
          m.once('style.load', go)
        }
      })
      m.on('load', go)
    }
    setup(o, RISO.orange)
    setup(i, RISO.paper)

    o.on('click', (ev) => {
      if ((ev.originalEvent.target as HTMLElement).closest('.maplibregl-marker')) return
      latest.current.onTap({ lat: ev.lngLat.lat, lon: ev.lngLat.lng })
    })
    o.getCanvas().style.cursor = 'pointer'

    // stations come from the map tiles; read them once the view settles
    o.on('idle', () => {
      const cb = latest.current.onStations
      if (!cb || !o.getSource('omt')) return
      const seen = new Map<string, Station>()
      for (const f of o.querySourceFeatures('omt', { sourceLayer: 'poi', filter: RAIL_STATION_FILTER })) {
        const name = String(f.properties?.name ?? '')
        const [lon, lat] = (f.geometry as GeoJSON.Point).coordinates
        if (name && !seen.has(name)) seen.set(name, { name, point: { lat, lon } })
      }
      // only report a change, or setting the stations would trigger another idle, and so on
      const key = [...seen.keys()].sort().join('|')
      if (key !== lastStations.current) { lastStations.current = key; cb([...seen.values()]) }
    })

    // A and B can be dragged; the route follows live, since it's computed right here
    const drag = (which: 'origin' | 'destination', mk: maplibregl.Marker) => {
      mk.on('drag', () => { const l = mk.getLngLat(); latest.current.onDrag(which, { lat: l.lat, lon: l.lng }) })
      mk.on('dragend', () => { const l = mk.getLngLat(); latest.current.onDragEnd(which, { lat: l.lat, lon: l.lng }) })
    }
    const a = new maplibregl.Marker({ element: el('mk-pin', pinHtml('A')), draggable: true })
      .setLngLat([latest.current.origin.lon, latest.current.origin.lat]).addTo(o)
    const b = new maplibregl.Marker({ element: el('mk-pin', pinHtml('B')), draggable: true })
      .setLngLat([latest.current.destination.lon, latest.current.destination.lat]).addTo(o)
    a.getElement().setAttribute('aria-label', 'Start, drag to move')
    b.getElement().setAttribute('aria-label', 'Destination, drag to move')
    drag('origin', a)
    drag('destination', b)
    markers.current.a = a
    markers.current.b = b

    return () => { i.remove(); o.remove(); outer.current = null; inner.current = null; ready.current = [] }
  }, [])

  // ---- the ring. When it outgrows the view (say the minutes went up), ease out to fit it ----
  const fitRing = () => {
    const o = outer.current, p = latest.current
    if (!o || !p.ring) return
    const dLat = p.ring.meters / 111320
    const dLon = east(p.ring.center, p.ring.meters)[0] - p.ring.center.lon
    const pad = p.padding, extra = 34
    o.fitBounds([[p.ring.center.lon - dLon, p.ring.center.lat - dLat], [p.ring.center.lon + dLon, p.ring.center.lat + dLat]], {
      padding: { top: pad.top + extra, right: pad.right + extra, bottom: pad.bottom + extra, left: pad.left + extra },
      maxZoom: 17, duration: 700,
    })
  }
  useEffect(() => {
    placeRing()
    const o = outer.current
    if (!o || !props.ring) return
    const t = setTimeout(() => {
      const r = latest.current.ring
      if (!r) return
      const { width, height } = o.getContainer().getBoundingClientRect()
      const c = o.project([r.center.lon, r.center.lat])
      const px = Math.hypot(o.project(east(r.center, r.meters)).x - c.x, 0) || 0
      const m = 24
      if (c.x - px < m || c.y - px < m || c.x + px > width - m || c.y + px > height - m) fitRing()
    }, 450)
    return () => clearTimeout(t)
  }, [props.ring])

  // ---- slope layer ----
  useEffect(() => {
    setData('network', props.slopeLayer && props.graph ? networkGeoJSON(props.graph, props.profile) : empty())
  }, [tick, props.slopeLayer, props.graph, props.profile])

  // ---- reach ----
  useEffect(() => {
    setData('reach', props.reach?.reached ?? empty())
    setData('reach-blocked', props.reach?.blocked ?? empty())
  }, [tick, props.reach])
  useEffect(() => {
    setData('reach-stations', fc(props.stations.map((s) => point([s.point.lon, s.point.lat], { reached: s.reached }))))
  }, [tick, props.stations])

  // ---- route ----
  useEffect(() => {
    const o = outer.current
    const r = props.showRoute ? props.route : null
    setData('route', r ? fc(r.segments.map((s) => line(s.coordinates, { slope: s.slope }))) : empty())
    setData('stops', r ? fc(r.steps.filter((s) => s.maneuver !== 'start' && s.maneuver !== 'arrive')
      .map((s) => point(s.coordinate, { cross: s.maneuver === 'cross' }))) : empty())

    for (const mk of markers.current.curbs) mk.remove()
    markers.current.curbs = []
    markers.current.gap?.remove()
    markers.current.gap = undefined
    if (!r || !o) { setData('gap', empty()); return }

    // curb problems marked right on the route
    for (const s of r.segments) {
      if (s.kind !== 'crossing' || !s.coordinates.length) continue
      const kind = s.curb === 'barrier' ? 'barrier' : s.ramp_issue ? 'poor' : s.curb === 'unknown' ? 'unknown' : null
      if (!kind) continue
      const glyph = kind === 'unknown' ? '?' : kind === 'poor' ? '!' : '×'
      markers.current.curbs.push(new maplibregl.Marker({ element: el('', `<span class="curb-marker ${kind}">${glyph}</span>`) })
        .setLngLat(s.coordinates[Math.floor(s.coordinates.length / 2)]).addTo(o))
    }

    // can't reach it: where the route stops, and the gap left
    const last = r.segments.at(-1)?.coordinates.at(-1)
    if (!r.reaches_destination && last) {
      setData('gap', fc([line([last, [props.destination.lon, props.destination.lat]])]))
      markers.current.gap = new maplibregl.Marker({ element: el('mk-gap', GAP_ICON) }).setLngLat(last).addTo(o)
      markers.current.gap.getElement().title = 'The closest point within your limits'
    } else {
      setData('gap', empty())
    }
  }, [tick, props.route, props.showRoute, props.destination])

  // ---- A and B ----
  useEffect(() => {
    markers.current.a?.setLngLat([props.origin.lon, props.origin.lat])
    markers.current.b?.setLngLat([props.destination.lon, props.destination.lat])
    const b = markers.current.b?.getElement()
    if (b) b.style.display = props.showDestination ? '' : 'none'
  }, [props.origin, props.destination, props.showDestination])

  // ---- tapped spot ----
  useEffect(() => {
    const o = outer.current
    if (!o) return
    markers.current.tap?.remove()
    markers.current.tap = undefined
    if (props.tapped) {
      markers.current.tap = new maplibregl.Marker({ element: el('mk-tap') }).setLngLat([props.tapped.lon, props.tapped.lat]).addTo(o)
    }
    const info = props.inspected
    setData('inspect', info?.found ? fc([line(info.coordinates)]) : empty())
  }, [tick, props.tapped, props.inspected])

  // ---- hover from the chart or the directions ----
  useEffect(() => {
    const o = outer.current
    if (!o) return
    if (!props.hover) { markers.current.hover?.remove(); markers.current.hover = undefined; return }
    if (!markers.current.hover) markers.current.hover = new maplibregl.Marker({ element: el('mk-hover') })
    markers.current.hover.setLngLat(props.hover).addTo(o)
  }, [props.hover])

  // ---- fit the ring (or the route) when asked, not while dragging ----
  useEffect(() => {
    const o = outer.current, p = latest.current
    if (!o) return
    if (p.ring) { fitRing(); return }
    const pts: Coord[] = [[p.origin.lon, p.origin.lat], [p.destination.lon, p.destination.lat]]
    for (const s of p.route?.segments ?? []) pts.push(...s.coordinates)
    const lons = pts.map((c) => c[0]), lats = pts.map((c) => c[1])
    const bounds: LngLatBoundsLike = [[Math.min(...lons), Math.min(...lats)], [Math.max(...lons), Math.max(...lats)]]
    o.fitBounds(bounds, { padding: p.padding, maxZoom: 17, duration: 700 })
  }, [props.fitKey])

  useEffect(() => {
    if (props.flyTo) outer.current?.easeTo({ center: props.flyTo.coord, zoom: Math.max(outer.current.getZoom(), 17), duration: 600 })
  }, [props.flyTo])

  return (
    <>
      <div ref={box} className="map" aria-label="Map. Click a sidewalk to inspect it." role="application" />
      <div className="map-grain" aria-hidden="true" />
      {screen && props.ringLabels && <Ring {...screen} labels={props.ringLabels} knob={props.knob} meters={props.ring?.meters ?? 0} />}
      <div className="north" aria-hidden="true" title="North is up">
        <svg width="34" height="40" viewBox="0 0 34 40"><path d="M17 1 31 22a15 15 0 1 1-28 0Z" fill={RISO.ink} /><text x="17" y="30" textAnchor="middle" fill={RISO.paper} fontSize="13" fontWeight="800" fontFamily="var(--font)">N</text></svg>
      </div>
    </>
  )
}
