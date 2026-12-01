import * as maplibregl from 'maplibre-gl'
import { type GeoJSONSource, type LngLatBoundsLike, type StyleSpecification } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import { useEffect, useRef, useState } from 'react'
import type { Feature, FeatureCollection, Geometry } from 'geojson'
import type { Graph } from '../lib/graph'
import { COVERAGE } from '../lib/places'
import { addRisoPatterns, ensureRisoImage, RISO, risoStyle } from '../lib/riso'
import { PALETTES, prettyStyle, type MapLook } from '../lib/pretty'
import { SHIFT, shiftLayer, shiftStyle } from '../lib/zoomshift'

const styleFor = (look: MapLook, plate: 'ground' | 'paper') => {
  const st = look === 'riso' ? risoStyle(plate) : prettyStyle(plate, look)
  // the paper plate is drawn a zoom closer at twice the size (see zoomshift.ts)
  return plate === 'paper' ? shiftStyle(st) : st
}
const SCALE = 2 ** SHIFT
const groundFor = (look: MapLook, plate: 'ground' | 'paper') =>
  look !== 'riso' ? PALETTES[look].bg : plate === 'ground' ? RISO.orange : RISO.paper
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
export interface Station { name: string; point: Point; lines?: string }
export type MapStation = Station & { reached: boolean; minutes: number | null }

function el(className: string, html = '') {
  const d = document.createElement('div')
  d.className = className
  d.innerHTML = html
  return d
}

const pinHtml = (letter: 'A' | 'B') =>
  `<span class="pin big ${letter === 'B' ? 'b' : ''}" style="--size:30px">${letter}</span>`

// manual wheelchair glyph, the same one as the profile picker
const GAP_ICON = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" '
  + 'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="13" cy="4" r="2"/>'
  + '<path d="M12 7.5v5.5h5l2.5 5.5"/><path d="M12 10h4"/><path d="M8.5 10.6a5.5 5.5 0 1 0 7.2 7.1"/></svg>'

/** A point `meters` east of `p`, for measuring the ring on screen. */
function east(p: Point, meters: number): [number, number] {
  return [p.lon + meters / (111320 * Math.cos((p.lat * Math.PI) / 180)), p.lat]
}

/** Our layers: the same on both plates, so they read across the ring's edge. */
function addDataLayers(m: maplibregl.Map, look: MapLook, shifted = false) {
  // on the colourful map the streets are already ink, so what you can reach is drawn in blue
  const pal = look === 'riso' ? null : PALETTES[look]
  // a dark map: light edges where the paper map has ink ones
  const darkMap = !!pal?.dark
  const reachInk = !pal ? C.ink : darkMap ? '#7C9DFF' : '#1D4ED8'
  ensureRisoImage(m, 'stop-square')
  for (const id of ['network', 'route', 'gap', 'inspect', 'reach', 'reach-blocked', 'stops']) {
    m.addSource(id, { type: 'geojson', data: empty() })
  }
  const width = (base: number): maplibregl.ExpressionSpecification =>
    ['interpolate', ['exponential', 1.6], ['zoom'], 13, base * 0.45, 16, base, 19, base * 2.4]
  // under the map labels, so street names stay readable
  const below = m.getLayer('street-names') ? 'street-names' : undefined
  const add = (layer: maplibregl.AddLayerObject) => m.addLayer(shifted ? shiftLayer(layer) : layer, below)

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
    paint: { 'line-color': reachInk, 'line-width': width(2), 'line-dasharray': [0.2, 1.6], 'line-opacity': 0.75 } })
  if (pal) add({ id: 'reach-paper', type: 'line', source: 'reach', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': darkMap ? pal.bg : '#ffffff', 'line-width': width(5) } })
  add({ id: 'reach', type: 'line', source: 'reach', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': reachInk, 'line-width': width(2.4) } })

  add({ id: 'gap-paper', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.paper, 'line-width': 7 } })
  add({ id: 'gap', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
    paint: { 'line-color': C.ink, 'line-width': 3, 'line-dasharray': [0.3, 2] } })

  // the route is printed on a strip of paper, then an ink casing, the slope colors, and white
  // dashes over anything above your limits: readable without relying on color
  add({ id: 'route-paper', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': darkMap ? pal!.bg : C.paper, 'line-width': width(30) } })
  add({ id: 'route-casing', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': darkMap ? '#E8EAF0' : C.ink, 'line-width': width(13) } })
  add({ id: 'route', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': ['match', ['get', 'slope'], 'easy', C.easy, 'moderate', C.moderate, C.over], 'line-width': width(8) } })
  add({ id: 'route-over', type: 'line', source: 'route', filter: ['==', ['get', 'slope'], 'over'], layout: { 'line-cap': 'round' },
    paint: { 'line-color': '#ffffff', 'line-width': width(2.5), 'line-dasharray': [1, 2.5] } })

  // each direction step is a stop on the line: dots for turns, squares for crossings
  add({ id: 'stops', type: 'circle', source: 'stops', filter: ['!=', ['get', 'cross'], true],
    paint: { 'circle-color': C.ink, 'circle-radius': width(5), 'circle-stroke-color': C.paper, 'circle-stroke-width': 2 } })
  add({ id: 'stops-cross', type: 'symbol', source: 'stops', filter: ['==', ['get', 'cross'], true],
    layout: { 'icon-image': 'stop-square', 'icon-size': ['interpolate', ['linear'], ['zoom'], 13, 0.6, 16, 1, 19, 1.6], 'icon-allow-overlap': true } })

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
  stations: MapStation[]
  highlightStation?: string | null // lit up while its row in the list is hovered
  ring: RingSpec | null
  /** While the badge is being turned: where it sits, and the ring follows the pointer exactly. */
  ringDrag: { angle: number; meters: number } | null
  ringLabels: RingLabels | null
  knob: Knob | null
  fitKey: string
  flyTo: { coord: Coord; n: number } | null
  padding: Padding
  /** which basemap: prettymaps colours, or the two-ink riso print */
  look: MapLook
  onTap: (p: Point) => void
  onDrag: (which: 'origin' | 'destination', p: Point) => void
  onDragEnd: (which: 'origin' | 'destination', p: Point) => void
}) {
  const box = useRef<HTMLDivElement>(null)
  const outer = useRef<maplibregl.Map | null>(null)
  const inner = useRef<maplibregl.Map | null>(null)
  const plate = useRef<HTMLDivElement | null>(null)
  const ready = useRef<maplibregl.Map[]>([])
  const markers = useRef<{ a?: maplibregl.Marker; b?: maplibregl.Marker; tap?: maplibregl.Marker; gap?: maplibregl.Marker; hover?: maplibregl.Marker; curbs: maplibregl.Marker[] }>({ curbs: [] })
  const [tick, setTick] = useState(0) // bumps when a plate finishes loading, so data effects re-run
  const [screen, setScreen] = useState<{ x: number; y: number; r: number; angle: number } | null>(null)
  const shown = useRef(0) // the ring's size on screen right now, in meters; eases toward the real one
  const anim = useRef(0)
  const lastAngle = useRef(40)
  const stationMarks = useRef<{ s: MapStation; mk: maplibregl.Marker }[]>([])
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
    const e = m.project(east(r.center, shown.current))
    const px = Math.hypot(e.x - c.x, e.y - c.y)
    plate.current.style.clipPath = `circle(${px * SCALE}px at ${c.x * SCALE}px ${c.y * SCALE}px)`
    // put the badge where it won't sit on A or B
    const pins = [latest.current.origin, ...(latest.current.showDestination ? [latest.current.destination] : [])]
      .map((p) => m.project([p.lon, p.lat]))
      .filter((p) => Math.hypot(p.x - c.x, p.y - c.y) > px * 0.6)
      .map((p) => (Math.atan2(p.x - c.x, -(p.y - c.y)) * 180) / Math.PI)
    const gap = (a: number, b: number) => Math.abs(((a - b + 540) % 360) - 180)
    const drag = latest.current.ringDrag
    const angle = drag ? drag.angle : latest.current.knob ? lastAngle.current
      : [40, -40, 65, -65].reduce((best, a) =>
        Math.min(...pins.map((p) => gap(a, p)), 360) > Math.min(...pins.map((p) => gap(best, p)), 360) + 25 ? a : best, 40)
    if (drag) lastAngle.current = drag.angle
    setScreen({ x: c.x, y: c.y, r: px, angle })

    // the station nearest the badge gets its name tag, like a stop you're about to take in
    const [bx, by] = [c.x + px * Math.sin((angle * Math.PI) / 180), c.y - px * Math.cos((angle * Math.PI) / 180)]
    let near: Element | null = null, nearD = 110
    for (const { s, mk } of stationMarks.current) {
      const p = m.project([s.point.lon, s.point.lat])
      const d = Math.hypot(p.x - bx, p.y - by)
      if (drag && d < nearD) { nearD = d; near = mk.getElement() }
    }
    for (const { mk } of stationMarks.current) mk.getElement().classList.toggle('near', mk.getElement() === near)
  }

  // ---- create once: the orange plate, and the paper plate inside it, clipped to the ring ----
  useEffect(() => {
    const [w, s, e, n] = COVERAGE.bbox
    const o = new maplibregl.Map({
      container: box.current!,
      style: styleFor(latest.current.look, 'ground'),
      bounds: [[w, s], [e, n]],
      maxBounds: [[w - 0.06, s - 0.05], [e + 0.06, n + 0.05]],
      attributionControl: { compact: true },
      dragRotate: false,
      pitchWithRotate: false,
    })
    o.touchZoomRotate.disableRotation()
    addRisoPatterns(o)
    outer.current = o
    if (import.meta.env.DEV) (window as unknown as { __evenMap: unknown }).__evenMap = o // for debugging in the console

    // the paper plate goes between the canvas and the markers, so pins stay on top of both
    const div = document.createElement('div')
    div.className = 'plate-paper'
    div.style.clipPath = 'circle(0px at 0 0)'
    o.getCanvasContainer().insertBefore(div, o.getCanvas().nextSibling)
    plate.current = div
    const i = new maplibregl.Map({
      container: div, style: styleFor(latest.current.look, 'paper'), interactive: false, attributionControl: false,
      center: o.getCenter(), zoom: o.getZoom() + SHIFT, pixelRatio: Math.max(1, window.devicePixelRatio) / SCALE,
    })
    addRisoPatterns(i)
    inner.current = i

    const sync = () => {
      const pd = o.getPadding()
      i.jumpTo({ center: o.getCenter(), zoom: o.getZoom() + SHIFT, bearing: o.getBearing(), pitch: o.getPitch(),
        padding: { top: (pd.top ?? 0) * SCALE, bottom: (pd.bottom ?? 0) * SCALE, left: (pd.left ?? 0) * SCALE, right: (pd.right ?? 0) * SCALE } })
      placeRing()
    }
    o.on('move', sync)
    o.on('resize', () => { i.resize(); sync() })
    // the sidebar can collapse, so watch the container, not just the window
    const ro = new ResizeObserver(() => o.resize())
    ro.observe(box.current!)

    const setup = (m: maplibregl.Map, plateName: 'ground' | 'paper') => {
      let done = false
      const go = () => {
        if (done) return
        done = true
        addDataLayers(m, latest.current.look, plateName === 'paper')
        ready.current.push(m)
        setTick((t) => t + 1)
      }
      m.on('error', (ev) => {
        if (import.meta.env.DEV) console.warn('map error', ev.error?.message)
        if (!done && /style|fetch|Failed/i.test(String(ev.error?.message ?? ''))) {
          m.setStyle(fallback(groundFor(latest.current.look, plateName)))
          m.once('style.load', go)
        }
      })
      m.on('load', go)
    }
    setup(o, 'ground')
    setup(i, 'paper')

    o.on('click', (ev) => {
      if ((ev.originalEvent.target as HTMLElement).closest('.maplibregl-marker')) return
      latest.current.onTap({ lat: ev.lngLat.lat, lon: ev.lngLat.lng })
    })
    o.getCanvas().style.cursor = 'pointer'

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

    return () => { ro.disconnect(); i.remove(); o.remove(); outer.current = null; inner.current = null; ready.current = [] }
  }, [])

  // the band behind the ring's words, and the colour behind the tiles, follow the basemap
  useEffect(() => {
    const host = box.current?.parentElement
    host?.style.setProperty('--ring-band', props.look !== 'riso' ? PALETTES[props.look].bg : RISO.orange)
    // on a dark map the ring's rim, words and badge flip to light ink
    const pal = props.look === 'riso' ? null : PALETTES[props.look]
    host?.style.setProperty('--riso-ink', pal?.dark ? '#E8EAF0' : '')
    host?.style.setProperty('--riso-paper', pal?.dark ? pal.bg : '')
    if (box.current) box.current.style.background = groundFor(props.look, 'ground')
  }, [props.look])

  // ---- switching the basemap: restyle both plates, then put our layers and data back ----
  const firstLook = useRef(props.look)
  useEffect(() => {
    if (props.look === firstLook.current) return
    firstLook.current = props.look
    const pairs: [maplibregl.Map | null, 'ground' | 'paper'][] = [[outer.current, 'ground'], [inner.current, 'paper']]
    for (const [m, which] of pairs) {
      if (!m) continue
      m.once('style.load', () => { addDataLayers(m, props.look, which === 'paper'); setTick((t) => t + 1) })
      m.setStyle(styleFor(props.look, which), { diff: false })
    }
  }, [props.look])

  // ---- the ring grows and shrinks smoothly; while the badge is turned it follows the pointer exactly ----
  useEffect(() => {
    cancelAnimationFrame(anim.current)
    const target = props.ringDrag?.meters ?? props.ring?.meters ?? 0
    if (props.ringDrag) { shown.current = target; placeRing(); return }
    const from = shown.current, t0 = performance.now()
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches
    const dur = reduce ? 0 : 520
    const step = (now: number) => {
      const k = dur ? Math.min(1, (now - t0) / dur) : 1
      const ease = 1 - Math.pow(1 - k, 3)
      shown.current = from + (target - from) * ease
      placeRing()
      if (k < 1) anim.current = requestAnimationFrame(step)
    }
    anim.current = requestAnimationFrame(step)
    return () => cancelAnimationFrame(anim.current)
  }, [props.ring, props.ringDrag])

  // ---- stations: stamped black the moment you can reach them ----
  useEffect(() => {
    const o = outer.current
    if (!o) return
    const byName = new Map(stationMarks.current.map((x) => [x.s.name, x]))
    const keep = new Set<string>()
    for (const s of props.stations) {
      keep.add(s.name)
      const tag = `${s.name.toUpperCase()}${s.minutes !== null ? ` · ${s.minutes} MIN` : ''}`
      let rec = byName.get(s.name)
      if (!rec) {
        const node = el('st-mark', `<span class="st-dot"></span><span class="st-tag"></span>`)
        node.setAttribute('role', 'img')
        rec = { s, mk: new maplibregl.Marker({ element: node }).setLngLat([s.point.lon, s.point.lat]).addTo(o) }
        stationMarks.current.push(rec)
      }
      const node = rec.mk.getElement()
      const was = node.classList.contains('in')
      node.classList.toggle('in', s.reached)
      if (s.reached && !was) { node.classList.remove('stamp'); void node.offsetWidth; node.classList.add('stamp') }
      node.querySelector('.st-tag')!.textContent = tag
      node.setAttribute('aria-label', s.reached ? `${s.name}, ${s.minutes} minutes away` : `${s.name}, out of reach`)
      rec.s = s
    }
    stationMarks.current = stationMarks.current.filter((x) => {
      if (keep.has(x.s.name)) return true
      x.mk.remove()
      return false
    })
  }, [props.stations])

  // ---- a station hovered in the list lights up here, and comes into view if it's off screen ----
  useEffect(() => {
    const o = outer.current
    for (const { s, mk } of stationMarks.current) {
      const on = s.name === props.highlightStation
      mk.getElement().classList.toggle('hl', on)
      if (on && o && !o.getBounds().contains([s.point.lon, s.point.lat])) {
        o.easeTo({ center: [s.point.lon, s.point.lat], duration: 500 })
      }
    }
  }, [props.highlightStation, props.stations])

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
    const o = outer.current
    if (!o || !props.ring || props.ringDrag) return
    const t = setTimeout(() => {
      const r = latest.current.ring
      if (!r || latest.current.ringDrag) return
      const { width, height } = o.getContainer().getBoundingClientRect()
      const c = o.project([r.center.lon, r.center.lat])
      const px = Math.hypot(o.project(east(r.center, r.meters)).x - c.x, 0) || 0
      const m = 24
      if (c.x - px < m || c.y - px < m || c.x + px > width - m || c.y + px > height - m) fitRing()
    }, 450)
    return () => clearTimeout(t)
  }, [props.ring, props.ringDrag])

  // ---- slope layer ----
  useEffect(() => {
    setData('network', props.slopeLayer && props.graph ? networkGeoJSON(props.graph, props.profile) : empty())
  }, [tick, props.slopeLayer, props.graph, props.profile])

  // ---- reach ----
  useEffect(() => {
    setData('reach', props.reach?.reached ?? empty())
    setData('reach-blocked', props.reach?.blocked ?? empty())
  }, [tick, props.reach])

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
      {screen && props.ringLabels && screen.r > 6 && (
        <Ring {...screen} labels={props.ringLabels} knob={props.knob} meters={shown.current || (props.ring?.meters ?? 0)} />
      )}
      <div className="north" aria-hidden="true" title="North is up">
        <svg width="34" height="40" viewBox="0 0 34 40"><path d="M17 1 31 22a15 15 0 1 1-28 0Z" fill={RISO.ink} /><text x="17" y="30" textAnchor="middle" fill={RISO.paper} fontSize="13" fontWeight="800" fontFamily="var(--font)">N</text></svg>
      </div>
    </>
  )
}
