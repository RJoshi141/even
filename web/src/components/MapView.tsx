import * as maplibregl from 'maplibre-gl'
import { type GeoJSONSource, type LngLatBoundsLike, type StyleSpecification } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import { useEffect, useRef, useState } from 'react'
import type { Feature, FeatureCollection, Geometry } from 'geojson'
import type { Graph } from '../lib/graph'
import { COVERAGE } from '../lib/places'
import { addRisoPatterns, RISO, risoStyle } from '../lib/riso'
import { networkGeoJSON } from '../lib/routing'
import type { Coord, InspectResponse, Point, Profile, Route } from '../lib/types'

// bundlers don't follow MapLibre's own worker lookup, so point it at the copied file
maplibregl.setWorkerUrl(new URL(workerUrl, location.href).href)

// if the basemap can't load, the routes still draw on paper
const FALLBACK: StyleSpecification = {
  version: 8, sources: {},
  layers: [{ id: 'ground', type: 'background', paint: { 'background-color': RISO.orange } }],
}

const C = {
  ink: RISO.ink, paper: RISO.paper, easy: '#15803d', moderate: '#d98e04', over: '#1a1a1a',
}

const empty = (): FeatureCollection => ({ type: 'FeatureCollection', features: [] })
const fc = (features: Feature[]): FeatureCollection => ({ type: 'FeatureCollection', features })
const line = (coordinates: Coord[], properties: Record<string, unknown> = {}): Feature => ({
  type: 'Feature', properties, geometry: { type: 'LineString', coordinates } as Geometry,
})

export interface Padding { top: number; right: number; bottom: number; left: number }

function el(className: string, html = '') {
  const d = document.createElement('div')
  d.className = className
  d.innerHTML = html
  return d
}

// manual wheelchair glyph, the same one as the profile picker
const GAP_ICON = '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="#111" stroke-width="2.4" '
  + 'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="13" cy="4" r="2"/>'
  + '<path d="M12 7.5v5.5h5l2.5 5.5"/><path d="M12 10h4"/><path d="M8.5 10.6a5.5 5.5 0 1 0 7.2 7.1"/></svg>'

const pinHtml = (letter: 'A' | 'B') =>
  `<span class="pin big ${letter === 'B' ? 'b' : ''}" style="--size:30px">${letter}</span>`

export function MapView(props: {
  graph: Graph | null
  profile: Profile
  slopeLayer: boolean
  route: Route | null
  origin: Point
  destination: Point
  inspected: InspectResponse | null
  tapped: Point | null
  hover: Coord | null
  fitKey: string
  flyTo: { coord: Coord; n: number } | null
  padding: Padding
  onTap: (p: Point) => void
  onDrag: (which: 'origin' | 'destination', p: Point) => void
  onDragEnd: (which: 'origin' | 'destination', p: Point) => void
}) {
  const box = useRef<HTMLDivElement>(null)
  const map = useRef<maplibregl.Map | null>(null)
  const markers = useRef<{ a?: maplibregl.Marker; b?: maplibregl.Marker; tap?: maplibregl.Marker; gap?: maplibregl.Marker; hover?: maplibregl.Marker; curbs: maplibregl.Marker[] }>({ curbs: [] })
  const [ready, setReady] = useState(false)
  const latest = useRef(props)
  latest.current = props

  // ---- create once ----
  useEffect(() => {
    const [w, s, e, n] = COVERAGE.bbox
    const m = new maplibregl.Map({
      container: box.current!,
      style: risoStyle(),
      bounds: [[w, s], [e, n]],
      maxBounds: [[w - 0.06, s - 0.05], [e + 0.06, n + 0.05]],
      attributionControl: { compact: true },
      dragRotate: false,
      pitchWithRotate: false,
    })
    m.touchZoomRotate.disableRotation()
    addRisoPatterns(m)
    map.current = m
    let loaded = false

    m.on('error', (ev) => {
      if (!loaded && /style|fetch|Failed/i.test(String(ev.error?.message ?? ''))) {
        loaded = true
        m.setStyle(FALLBACK)
        m.once('style.load', setup)
      }
    })
    m.on('load', () => { if (!loaded) { loaded = true; setup() } })

    function setup() {
      for (const id of ['network', 'route', 'gap', 'inspect']) m.addSource(id, { type: 'geojson', data: empty() })

      const width = (base: number): maplibregl.ExpressionSpecification =>
        ['interpolate', ['exponential', 1.6], ['zoom'], 13, base * 0.45, 16, base, 19, base * 2.4]

      // our layers go under the map labels, so street names stay readable
      const below = m.getLayer('street-names') ? 'street-names' : undefined
      const add = (layer: maplibregl.AddLayerObject) => m.addLayer(layer, below)

      add({
        id: 'network-paper', type: 'line', source: 'network',
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': C.paper, 'line-width': width(6) },
      })
      add({
        id: 'network', type: 'line', source: 'network', filter: ['!=', ['get', 'cls'], 'steps'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': ['match', ['get', 'cls'], 'easy', C.easy, 'moderate', C.moderate, C.over],
          'line-width': width(3),
        },
      })
      add({
        id: 'network-steps', type: 'line', source: 'network', filter: ['==', ['get', 'cls'], 'steps'],
        paint: { 'line-color': C.ink, 'line-width': width(3), 'line-dasharray': [0.7, 1] },
      })
      add({
        id: 'gap-paper', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
        paint: { 'line-color': C.paper, 'line-width': 7 },
      })
      add({
        id: 'gap', type: 'line', source: 'gap', layout: { 'line-cap': 'round' },
        paint: { 'line-color': C.ink, 'line-width': 3, 'line-dasharray': [0.3, 2] },
      })
      // the route is printed on a strip of paper laid over the orange map, so its slope colors
      // read like they do in the app. Then an ink casing, the colors, and white dashes over
      // anything above the limits: readable without relying on color
      add({
        id: 'route-paper', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': C.paper, 'line-width': width(30) },
      })
      add({
        id: 'route-casing', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: { 'line-color': C.ink, 'line-width': width(13) },
      })
      add({
        id: 'route', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': ['match', ['get', 'slope'], 'easy', C.easy, 'moderate', C.moderate, C.over],
          'line-width': width(8),
        },
      })
      add({
        id: 'route-over', type: 'line', source: 'route', filter: ['==', ['get', 'slope'], 'over'],
        layout: { 'line-cap': 'round' },
        paint: { 'line-color': '#ffffff', 'line-width': width(2.5), 'line-dasharray': [1, 2.5] },
      })
      add({
        id: 'inspect-casing', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' },
        paint: { 'line-color': C.ink, 'line-width': 10 },
      })
      add({
        id: 'inspect', type: 'line', source: 'inspect', layout: { 'line-cap': 'round' },
        paint: { 'line-color': '#ffffff', 'line-width': 4 },
      })
      setReady(true)
    }

    m.on('click', (ev) => {
      if ((ev.originalEvent.target as HTMLElement).closest('.maplibregl-marker')) return
      latest.current.onTap({ lat: ev.lngLat.lat, lon: ev.lngLat.lng })
    })
    // pointer feedback: sidewalks are clickable
    m.getCanvas().style.cursor = 'pointer'

    // A and B can be dragged; the route follows live, since it's computed right here
    const drag = (which: 'origin' | 'destination', mk: maplibregl.Marker) => {
      mk.on('drag', () => { const l = mk.getLngLat(); latest.current.onDrag(which, { lat: l.lat, lon: l.lng }) })
      mk.on('dragend', () => { const l = mk.getLngLat(); latest.current.onDragEnd(which, { lat: l.lat, lon: l.lng }) })
    }
    const a = new maplibregl.Marker({ element: el('mk-pin', pinHtml('A')), draggable: true })
      .setLngLat([latest.current.origin.lon, latest.current.origin.lat]).addTo(m)
    const b = new maplibregl.Marker({ element: el('mk-pin', pinHtml('B')), draggable: true })
      .setLngLat([latest.current.destination.lon, latest.current.destination.lat]).addTo(m)
    a.getElement().setAttribute('aria-label', 'Start, drag to move')
    b.getElement().setAttribute('aria-label', 'Destination, drag to move')
    drag('origin', a)
    drag('destination', b)
    markers.current.a = a
    markers.current.b = b

    return () => { m.remove(); map.current = null }
  }, [])

  // ---- slope layer ----
  useEffect(() => {
    const m = map.current
    if (!ready || !m) return
    const src = m.getSource('network') as GeoJSONSource
    src.setData(props.slopeLayer && props.graph ? networkGeoJSON(props.graph, props.profile) : empty())
  }, [ready, props.slopeLayer, props.graph, props.profile])

  // ---- route ----
  useEffect(() => {
    const m = map.current
    if (!ready || !m) return
    const r = props.route
    ;(m.getSource('route') as GeoJSONSource).setData(
      r ? fc(r.segments.map((s) => line(s.coordinates, { slope: s.slope }))) : empty())

    for (const mk of markers.current.curbs) mk.remove()
    markers.current.curbs = []
    markers.current.gap?.remove()
    markers.current.gap = undefined
    if (!r) { (m.getSource('gap') as GeoJSONSource).setData(empty()); return }

    // curb problems marked right on the route
    for (const s of r.segments) {
      if (s.kind !== 'crossing' || !s.coordinates.length) continue
      const kind = s.curb === 'barrier' ? 'barrier' : s.ramp_issue ? 'poor' : s.curb === 'unknown' ? 'unknown' : null
      if (!kind) continue
      const glyph = kind === 'unknown' ? '?' : kind === 'poor' ? '!' : '×'
      const mk = new maplibregl.Marker({ element: el('', `<span class="curb-marker ${kind}">${glyph}</span>`) })
        .setLngLat(s.coordinates[Math.floor(s.coordinates.length / 2)]).addTo(m)
      markers.current.curbs.push(mk)
    }

    // can't reach it: where the route stops, and the gap left
    const last = r.segments.at(-1)?.coordinates.at(-1)
    if (!r.reaches_destination && last) {
      ;(m.getSource('gap') as GeoJSONSource).setData(fc([line([last, [props.destination.lon, props.destination.lat]])]))
      markers.current.gap = new maplibregl.Marker({ element: el('mk-gap', GAP_ICON) })
        .setLngLat(last).addTo(m)
      markers.current.gap.getElement().title = 'The closest point within your limits'
    } else {
      ;(m.getSource('gap') as GeoJSONSource).setData(empty())
    }
  }, [ready, props.route, props.destination])

  // ---- A and B ----
  useEffect(() => {
    markers.current.a?.setLngLat([props.origin.lon, props.origin.lat])
    markers.current.b?.setLngLat([props.destination.lon, props.destination.lat])
  }, [props.origin, props.destination])

  // ---- tapped spot ----
  useEffect(() => {
    const m = map.current
    if (!m) return
    markers.current.tap?.remove()
    markers.current.tap = undefined
    if (props.tapped) {
      markers.current.tap = new maplibregl.Marker({ element: el('mk-tap') })
        .setLngLat([props.tapped.lon, props.tapped.lat]).addTo(m)
    }
    if (ready) {
      const info = props.inspected
      ;(m.getSource('inspect') as GeoJSONSource).setData(info?.found ? fc([line(info.coordinates)]) : empty())
    }
  }, [ready, props.tapped, props.inspected])

  // ---- hover from the chart or the directions ----
  useEffect(() => {
    const m = map.current
    if (!m) return
    if (!props.hover) { markers.current.hover?.remove(); markers.current.hover = undefined; return }
    if (!markers.current.hover) markers.current.hover = new maplibregl.Marker({ element: el('mk-hover') })
    markers.current.hover.setLngLat(props.hover).addTo(m)
  }, [props.hover])

  // ---- fit the route when it changes (not while dragging) or on request ----
  useEffect(() => {
    const m = map.current
    if (!m) return
    const pts: Coord[] = [[props.origin.lon, props.origin.lat], [props.destination.lon, props.destination.lat]]
    for (const s of props.route?.segments ?? []) pts.push(...s.coordinates)
    const lons = pts.map((p) => p[0]), lats = pts.map((p) => p[1])
    const bounds: LngLatBoundsLike = [[Math.min(...lons), Math.min(...lats)], [Math.max(...lons), Math.max(...lats)]]
    m.fitBounds(bounds, { padding: props.padding, maxZoom: 17, duration: 700 })
  }, [props.fitKey])

  useEffect(() => {
    if (props.flyTo) map.current?.easeTo({ center: props.flyTo.coord, zoom: Math.max(map.current.getZoom(), 17), duration: 600, padding: props.padding })
  }, [props.flyTo])

  return (
    <>
      <div ref={box} className="map" aria-label="Map. Click a sidewalk to inspect it." role="application" />
      <div className="map-grain" aria-hidden="true" />
      <div className="north" aria-hidden="true" title="North is up">
        <svg width="34" height="40" viewBox="0 0 34 40"><path d="M17 1 31 22a15 15 0 1 1-28 0Z" fill={RISO.ink} /><text x="17" y="30" textAnchor="middle" fill={RISO.paper} fontSize="13" fontWeight="800" fontFamily="var(--font)">N</text></svg>
      </div>
    </>
  )
}
