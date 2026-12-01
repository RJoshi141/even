import { Check, ChevronLeft, ChevronRight, ChevronUp, Link2, LoaderCircle, MapPin, TriangleExclamationPoint, X } from 'lucide-react'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Wordmark } from './components/icons'
import { MapView, type Padding, type RingSpec, type Station } from './components/MapView'
import { REACH_MAX, REACH_MIN, reachVerb, type ReachStation } from './components/ReachPanel'
import type { Knob, RingLabels } from './components/Ring'
import { Onboarding } from './components/Onboarding'
import { HelpCard, InspectCard, Legend, MapButtons } from './components/Panels'
import { Tour } from './components/Tour'
import { isLook, type MapLook } from './lib/pretty'
import { PlaceSearch } from './components/PlaceSearch'
import { Journey, Planner, ReachAnswer, RouteAnswer } from './components/Planner'
import type { Panel } from './components/TripPanels'
import { loadGraph, type Graph } from './lib/graph'
import { distance } from './lib/format'
import { STATIONS } from './lib/stations'
import { CIVIC_CENTER, nameFor, SUGGESTIONS, type Place } from './lib/places'
import { isPreset, PRESETS } from './lib/presets'
import { distM, inspect, OutsideCoverage, plan, reach as reachFrom, timeTo } from './lib/routing'
import { read, write } from './lib/storage'
import type { Coord, Point, PresetName, RouteResponse } from './lib/types'

const DATA_URL = `${import.meta.env.BASE_URL}data/graph-sf-core.json`
const CASE_STUDY = 'https://rjoshi141.github.io/portfolio-v2/#/work/even'
const REPO = 'https://github.com/RJoshi141/even'

// ---------- shareable links: ?a=lat,lon,Name&b=lat,lon,Name&p=preset ----------

function parsePlace(v: string | null): Place | null {
  if (!v) return null
  const [lat, lon, ...name] = v.split(',')
  const point = { lat: Number(lat), lon: Number(lon) }
  if (!Number.isFinite(point.lat) || !Number.isFinite(point.lon)) return null
  return { name: name.join(',') || 'Dropped pin', point }
}

const placeParam = (p: Place) => `${p.point.lat.toFixed(5)},${p.point.lon.toFixed(5)},${p.name}`

type Mode = 'route' | 'reach'

function fromUrl() {
  const q = new URLSearchParams(location.search)
  const preset = q.get('p')
  const t = Number(q.get('t'))
  return {
    origin: parsePlace(q.get('a')), destination: parsePlace(q.get('b')), preset: isPreset(preset) ? preset : null,
    mode: (q.get('m') === 'reach' ? 'reach' : 'route') as Mode,
    minutes: Number.isFinite(t) && t >= REACH_MIN && t <= REACH_MAX ? Math.round(t) : 10,
  }
}

/** The trip ring: the smallest easy circle around the route and both pins, with a little air. */
function tripRing(points: [number, number][]): RingSpec | null {
  if (!points.length) return null
  const lons = points.map((p) => p[0]), lats = points.map((p) => p[1])
  const center = { lon: (Math.min(...lons) + Math.max(...lons)) / 2, lat: (Math.min(...lats) + Math.max(...lats)) / 2 }
  const far = Math.max(...points.map((p) => distM([center.lon, center.lat], p)))
  return { center, meters: far * 1.08 + 45 }
}

function useIsMobile() {
  const query = '(max-width: 899px)'
  const [mobile, setMobile] = useState(() => matchMedia(query).matches)
  useEffect(() => {
    const mq = matchMedia(query)
    const on = () => setMobile(mq.matches)
    mq.addEventListener('change', on)
    return () => mq.removeEventListener('change', on)
  }, [])
  return mobile
}

type Plan = { ok: RouteResponse } | { error: string }

export default function App() {
  const shared = useMemo(fromUrl, [])
  const stored = read('preset')
  const [onboarded, setOnboarded] = useState(() => read('onboarded') === '1' || !!(shared.origin && shared.destination))
  // the map tour runs once, the first time the map opens after the intro
  const [touring, setTouring] = useState(false)
  const endTour = () => { setTouring(false); write('toured', '1') }
  const [preset, setPresetState] = useState<PresetName>(shared.preset ?? (isPreset(stored) ? stored : 'manual_wheelchair'))
  const [origin, setOrigin] = useState<Place>(shared.origin ?? CIVIC_CENTER)
  const [destination, setDestination] = useState<Place>(shared.destination ?? SUGGESTIONS[1])
  const [mode, setModeState] = useState<Mode>(shared.mode)
  const [minutes, setMinutes] = useState(shared.minutes)
  const [hoverStation, setHoverStation] = useState<string | null>(null)
  const [ringDrag, setRingDrag] = useState<{ angle: number; meters: number } | null>(null)
  const [collapsed, setCollapsed] = useState(() => read('collapsed') === '1')

  const [graph, setGraph] = useState<Graph | null>(null)
  const [graphError, setGraphError] = useState<string | null>(null)

  const [searching, setSearching] = useState<'origin' | 'destination' | null>(null)
  const [tapped, setTapped] = useState<Point | null>(null)
  const [sheet, setSheet] = useState<Panel | null>(null)
  const [legend, setLegendOpen] = useState(false)
  const [help, setHelpOpen] = useState(false)
  // the legend and the help card share the spot beside the map buttons; one at a time
  const setLegend = (v: boolean) => { setLegendOpen(v); if (v) setHelpOpen(false) }
  const setHelp = (v: boolean) => { setHelpOpen(v); if (v) setLegendOpen(false) }
  const [profileOpen, setProfileOpen] = useState(false)
  const [slopeLayer, setSlopeLayer] = useState(false)
  // the basemap: prettymaps colours by default, the two-ink riso print as the alternative
  const [look, setLook] = useState<MapLook>(() => { const v = read('look'); return isLook(v) ? v : 'peach' })
  const pickLook = (l: MapLook) => { setLook(l); write('look', l) }
  const [hover, setHover] = useState<Coord | null>(null)
  const [flyTo, setFlyTo] = useState<{ coord: Coord; n: number } | null>(null)
  const [fitN, setFitN] = useState(0)
  const [dragging, setDragging] = useState(false)

  // ---- going back: each of A and B remembers where it was before ----
  type Which = 'origin' | 'destination'
  const [trail, setTrail] = useState<Record<Which, Place[]>>({ origin: [], destination: [] })
  const committed = useRef<Record<Which, Place>>({ origin, destination })
  const restoring = useRef<Record<Which, boolean>>({ origin: false, destination: false })
  const samePoint = (a: Place, b: Place) =>
    Math.abs(a.point.lat - b.point.lat) < 1e-6 && Math.abs(a.point.lon - b.point.lon) < 1e-6
  useEffect(() => {
    if (dragging) return // a drag is one move, recorded when it's let go
    for (const [which, now] of [['origin', origin], ['destination', destination]] as const) {
      const before = committed.current[which]
      committed.current[which] = now
      if (samePoint(before, now)) continue // only the name changed (an address arrived)
      if (restoring.current[which]) { restoring.current[which] = false; continue }
      setTrail((h) => ({ ...h, [which]: [...h[which].filter((x) => !samePoint(x, before)), before].slice(-10) }))
    }
  }, [origin, destination, dragging])

  function goBack(which: Which) {
    const stack = trail[which]
    const prev = stack[stack.length - 1]
    if (!prev) return
    restoring.current[which] = true
    setTrail((h) => ({ ...h, [which]: h[which].slice(0, -1) }))
    if (which === 'origin') setOrigin(prev)
    else setDestination(prev)
    setTapped(null)
    refit()
  }
  const backTo = {
    origin: trail.origin.at(-1)?.name ?? null,
    destination: trail.destination.at(-1)?.name ?? null,
  }
  const [copied, setCopied] = useState(false)

  const mobile = useIsMobile()
  const profile = PRESETS[preset]
  const refit = useCallback(() => setFitN((n) => n + 1), [])

  // ---- data: one file, then every route is computed right here ----
  useEffect(() => {
    const ctrl = new AbortController()
    loadGraph(DATA_URL, ctrl.signal)
      .then((g) => { setGraph(g); refit() })
      .catch((e) => { if (!ctrl.signal.aborted) setGraphError(e instanceof Error ? e.message : String(e)) })
    return () => ctrl.abort()
  }, [refit])

  const result: Plan | null = useMemo(() => {
    if (!graph) return null
    try {
      return { ok: plan(graph, origin.point, destination.point, profile) }
    } catch (e) {
      return { error: e instanceof OutsideCoverage ? e.message : 'Something went wrong planning this route.' }
    }
  }, [graph, origin.point, destination.point, profile])

  const response = result && 'ok' in result ? result.ok : null
  const route = response?.routes.find((r) => r.kind === 'fits_profile') ?? null
  const inspected = useMemo(() => (graph && tapped ? inspect(graph, tapped, profile) : null), [graph, tapped, profile])

  // ---- reach: everywhere you can get to from A in the time, within your limits ----
  const reach = useMemo(() => {
    if (!graph || mode !== 'reach') return null
    try {
      return reachFrom(graph, origin.point, profile, minutes * 60)
    } catch {
      return null
    }
  }, [graph, mode, origin.point, profile, minutes])

  const stations: ReachStation[] = useMemo(() => {
    if (!graph || !reach) return []
    return STATIONS
      .filter((s) => distM([reach.origin.lon, reach.origin.lat], [s.point.lon, s.point.lat]) <= reach.radius_m)
      .map((s) => {
        const t = timeTo(graph, reach, s.point)
        return { ...s, reached: t !== null, minutes: t === null ? null : Math.max(1, Math.round(t / 60)) }
      })
  }, [graph, reach])

  const verb = reachVerb(preset)

  // ---- the ring and what's written around it ----
  const ring: RingSpec | null = useMemo(() => {
    if (mode === 'reach') return reach ? { center: origin.point, meters: reach.radius_m } : null
    if (!route) return null
    const pts: [number, number][] = [[origin.point.lon, origin.point.lat], [destination.point.lon, destination.point.lat]]
    for (const seg of route.segments) for (const c of seg.coordinates) pts.push(c)
    return tripRing(pts)
  }, [mode, reach, route, origin.point, destination.point])

  const ringLabels: RingLabels | null = useMemo(() => {
    if (mode === 'reach') {
      if (!reach) return null
      const n = stations.filter((s) => s.reached).length
      const pct = reach.nearby_m ? Math.round((reach.sidewalk_m / reach.nearby_m) * 100) : 0
      return {
        badge: String(minutes), before: `MAX ${verb.toUpperCase()}`,
        after: `MIN · ${distance(reach.radius_m).toUpperCase()}`,
        opposite: `● ${n} ${n === 1 ? 'STATION' : 'STATIONS'} · ${pct}% OF PATHS`,
      }
    }
    if (!route) return null
    const s = route.summary
    const ramps = s.steep_ramps + s.poor_ramps
    const issues = [
      ramps ? `■ ${ramps} RAMP${ramps > 1 ? 'S' : ''} TO WATCH` : '',
      s.unknown_curbs ? `■ ${s.unknown_curbs} UNSURVEYED` : '',
    ].filter(Boolean).join('  ')
    return {
      badge: String(Math.max(1, Math.round(s.duration_s / 60))),
      before: route.fits_profile ? 'FITS YOU' : 'OVER YOUR LIMITS',
      after: `MIN · ${distance(s.distance_m).toUpperCase()}`,
      opposite: `UP ${s.max_uphill.toFixed(1)}% · DOWN ${s.max_downhill.toFixed(1)}%${issues ? `  ${issues}` : ''}`,
    }
  }, [mode, reach, route, minutes, verb, stations])

  const knob: Knob | null = mode === 'reach' ? {
    value: minutes, min: REACH_MIN, max: REACH_MAX, metersPerUnit: 60 * profile.speed_mps,
    label: 'Minutes of travel', onChange: setMinutes, onDrag: setRingDrag,
  } : null

  // ---- remember and share ----
  useEffect(() => { write('preset', preset) }, [preset])
  useEffect(() => {
    write('collapsed', collapsed ? '1' : null)
    // recenter once the panel has slid away (or back), so the ring sits in the middle of the map
    const t = setTimeout(refit, 380)
    return () => clearTimeout(t)
  }, [collapsed, refit])

  // "[" hides or shows the plan, like a sidebar in a design tool
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== '[' || e.metaKey || e.ctrlKey) return
      if ((e.target as HTMLElement).closest('input, textarea, [contenteditable]')) return
      setCollapsed((c) => !c)
    }
    addEventListener('keydown', onKey)
    return () => removeEventListener('keydown', onKey)
  }, [])
  useEffect(() => {
    if (!onboarded || dragging) return
    const q = new URLSearchParams({ a: placeParam(origin), b: placeParam(destination), p: preset })
    if (mode === 'reach') { q.set('m', 'reach'); q.set('t', String(minutes)) }
    history.replaceState(null, '', `${location.pathname}?${q}`)
  }, [onboarded, dragging, origin, destination, preset, mode, minutes])

  // ---- actions ----
  const setPreset = (p: PresetName) => { setPresetState(p); refit() }
  const setMode = (m: Mode) => { setModeState(m); setTapped(null); setSheet(null); refit() }
  const routeTo = (s: Station) => {
    setDestination({ name: s.name, point: s.point })
    setModeState('route')
    refit()
  }

  function choose(which: 'origin' | 'destination', place: Place) {
    if (which === 'origin') setOrigin(place)
    else setDestination(place)
    setSearching(null)
    setTapped(null)
    refit()
  }

  function swap() {
    setOrigin(destination)
    setDestination(origin)
  }

  // the tapped spot becomes A or B: named by its street now, by its address once we know it
  async function routeFromTapped(which: 'origin' | 'destination') {
    if (!tapped) return
    const point = tapped
    const name = inspected?.found && inspected.name ? inspected.name : 'Dropped pin'
    choose(which, { name, point })
    const better = await nameFor(point)
    if (better !== 'Dropped pin') {
      const set = which === 'origin' ? setOrigin : setDestination
      set((cur) => (cur.point === point ? { ...cur, name: better } : cur))
    }
  }

  // dragging re-plans every frame; requestAnimationFrame keeps it to one plan per frame
  const frame = useRef(0)
  const pending = useRef<{ which: 'origin' | 'destination'; p: Point } | null>(null)
  function onDrag(which: 'origin' | 'destination', p: Point) {
    setDragging(true)
    pending.current = { which, p }
    if (frame.current) return
    frame.current = requestAnimationFrame(() => {
      frame.current = 0
      const d = pending.current
      if (!d) return
      const place = { name: 'Dropped pin', point: d.p }
      if (d.which === 'origin') setOrigin(place)
      else setDestination(place)
    })
  }
  async function onDragEnd(which: 'origin' | 'destination', p: Point) {
    cancelAnimationFrame(frame.current)
    frame.current = 0
    pending.current = null
    const place = { name: 'Dropped pin', point: p }
    const set = which === 'origin' ? setOrigin : setDestination
    set(place)
    setDragging(false)
    const name = await nameFor(p)
    set((cur) => (cur.point === p ? { ...cur, name } : cur))
  }

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(location.href)
      setCopied(true)
      setTimeout(() => setCopied(false), 1800)
    } catch { /* clipboard blocked; the address bar has the same link */ }
  }

  function startTour() {
    setHelp(false)
    setTouring(true)
  }

  function setUpAgain() {
    write('onboarded', null)
    setProfileOpen(false)
    setOnboarded(false)
  }

  // Esc closes whatever is on top
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || searching) return
      if (sheet) setSheet(null)
      else if (tapped) setTapped(null)
      else if (legend) setLegend(false)
      else if (help) setHelp(false)
      else if (profileOpen) setProfileOpen(false)
    }
    addEventListener('keydown', onKey)
    return () => removeEventListener('keydown', onKey)
  }, [searching, sheet, tapped, legend, help, profileOpen])

  if (!onboarded) {
    return (
      <Onboarding initial={preset} onFinish={(p, start, m) => {
        write('onboarded', '1')
        setPresetState(p)
        setModeState(m)
        if (start) setOrigin({ name: 'Current location', point: start })
        setOnboarded(true)
        refit()
        if (read('toured') !== '1') setTimeout(() => setTouring(true), 1400) // once the map and ring are drawn
      }} />
    )
  }

  // ---- shared pieces ----

  const status = graphError ? (
    <div className="state-card brutal" role="alert">
      <TriangleExclamationPoint size={18} color="var(--warning)" style={{ flex: 'none', marginTop: 1 }} />
      <span>{graphError}</span>
    </div>
  ) : !result ? (
    <div className="state-card brutal" role="status">
      <LoaderCircle size={18} className="spinner" /> <span className="muted">Loading the sidewalk map…</span>
    </div>
  ) : 'error' in result ? (
    <div className="state-card brutal" role="alert">
      <TriangleExclamationPoint size={18} color="var(--warning)" style={{ flex: 'none', marginTop: 1 }} />
      <span>{result.error}</span>
    </div>
  ) : null

  const inspectCard = inspected && (
    <InspectCard info={inspected} origin={origin.name} destination={destination.name}
      onStart={() => routeFromTapped('origin')} onGo={() => routeFromTapped('destination')} onClose={() => setTapped(null)} />
  )

  const padding: Padding = mobile
    ? { top: 232, right: 72, bottom: tapped ? 290 : mode === 'reach' ? 300 : 262, left: 30 }
    : { top: 70, right: 90, bottom: tapped ? 300 : 70, left: 70 }

  const map = (
    <MapView graph={graph} profile={profile} slopeLayer={slopeLayer} look={look} route={route} showRoute={mode === 'route'}
      origin={origin.point} destination={destination.point} showDestination={mode === 'route'}
      inspected={inspected} tapped={tapped} hover={hover}
      reach={reach} stations={stations} ring={ring} ringDrag={ringDrag} highlightStation={mode === 'reach' ? hoverStation : null} ringLabels={ringLabels} knob={knob}
      fitKey={`${fitN}`} flyTo={flyTo} padding={padding}
      onTap={(p) => { setTapped(p); setLegend(false); setHelp(false); setProfileOpen(false) }}
      onDrag={onDrag} onDragEnd={onDragEnd} />
  )

  const focusStep = (coord: Coord) => {
    setFlyTo((f) => ({ coord, n: (f?.n ?? 0) + 1 }))
    if (mobile) setSheet(null)
  }

  const search = searching && (
    <PlaceSearch which={searching} onPick={(p) => choose(searching, p)} onClose={() => setSearching(null)} />
  )

  // ---- phone: the map is the screen, with the same dark pieces as the desktop plan ----
  const planProps = {
    mode, onMode: setMode, origin: origin.name, destination: destination.name, backTo, onBack: goBack,
    onEdit: setSearching, onSwap: swap, preset, onPreset: setPreset, status: null,
    response, onHover: setHover, onFocusStep: focusStep, onHoverStation: setHoverStation,
    reach, minutes, onMinutes: setMinutes, verb, stations, onRouteTo: routeTo,
  }
  const detailsButton = (
    <button className="m-details" onClick={() => setSheet('info')} aria-haspopup="dialog">
      {mode === 'reach' ? 'Stations and how to read the ring' : 'Hills, curbs and steps'}
      <ChevronUp size={16} strokeWidth={3} aria-hidden="true" />
    </button>
  )

  if (mobile) {
    const reachReady = mode === 'reach' && graph
    return (
      <div className="app mobile">
        <div className="map-wrap">{map}</div>
        <div className="m-top pl">
          <Journey {...planProps} />
        </div>
        <div className="controls">
          {legend && <Legend look={look} profile={profile} mode={mode} />}
          {help && <HelpCard onTour={startTour} onIntro={() => { setHelp(false); setUpAgain() }} />}
          <MapButtons legend={legend} help={help} onHelp={() => setHelp(!help)} slope={slopeLayer}
            onLegend={() => setLegend(!legend)} onSlope={() => setSlopeLayer(!slopeLayer)} onFit={refit} look={look} onLook={pickLook} />
        </div>
        <div className="m-bottom pl">
          {inspectCard || (reachReady
            ? <ReachAnswer {...planProps} part="sign" signExtra={detailsButton} />
            : status || (response && <RouteAnswer {...planProps} response={response} part="sign" signExtra={detailsButton} />))}
        </div>
        {sheet && (mode === 'reach' ? reachReady : response) && (
          <div className="scrim m-scrim" onClick={() => setSheet(null)}>
            <div className="m-sheet" role="dialog" aria-modal="true"
              aria-label={mode === 'reach' ? 'Stations within reach' : 'Route details'} onClick={(e) => e.stopPropagation()}>
              <div className="m-sheet-head">
                <span className="m-grip" aria-hidden="true" />
                <strong>{mode === 'reach' ? `Reach · ${minutes} min` : `${origin.name} → ${destination.name}`}</strong>
                <button className="btn icon" onClick={() => setSheet(null)} aria-label="Close" autoFocus><X size={15} strokeWidth={3} /></button>
              </div>
              <div className="m-sheet-body pl">
                {mode === 'reach'
                  ? <ReachAnswer {...planProps} part="details" />
                  : response && <RouteAnswer {...planProps} response={response} part="details" />}
              </div>
            </div>
          </div>
        )}
        {search && <div style={{ position: 'fixed', inset: 0, zIndex: 40 }}>{search}</div>}
        {touring && <Tour onDone={endTour} />}
      </div>
    )
  }

  // ---- desktop: the plan on the left, the map gets the rest ----
  return (
    <div className={`app ${collapsed ? 'collapsed' : ''}`}>
      <aside className="side grid-paper" aria-label="Route planner" aria-hidden={collapsed} inert={collapsed}>
        <header className="side-head">
          <div style={{ display: 'flex', alignItems: 'flex-start', gap: 14 }}>
            <Wordmark size={26} />
            <span className="area-chip" title="The area Even has data for">
              <MapPin size={14} strokeWidth={2.5} aria-hidden="true" />SF · Mission & SoMa
            </span>
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <button className="btn" style={{ minHeight: 34, padding: '0 10px', fontSize: 11 }} onClick={copyLink}
              aria-label="Copy a link to this route">
              {copied ? <><Check size={14} strokeWidth={3} /> Copied</> : <><Link2 size={14} strokeWidth={2.5} /> Share</>}
            </button>
          </div>
        </header>
        <div className="side-scroll">
          <Planner mode={mode} onMode={setMode} origin={origin.name} destination={destination.name}
            backTo={backTo} onBack={goBack}
            onEdit={setSearching} onSwap={swap} preset={preset} onPreset={setPreset}
            status={mode === 'reach' ? (graph ? null : status) : status}
            response={response} onHover={setHover} onFocusStep={focusStep} onHoverStation={setHoverStation}
            reach={reach} minutes={minutes} onMinutes={setMinutes} verb={verb} stations={stations} onRouteTo={routeTo} />
        </div>
        <footer className="side-foot">
          <span>Routed in your browser from OpenStreetMap, DataSF and USGS data.</span>
          <span style={{ display: 'flex', gap: 10, flex: 'none' }}>
            <a href={CASE_STUDY} target="_blank" rel="noreferrer">Case study</a>
            <a href={REPO} target="_blank" rel="noreferrer">Code</a>
          </span>
        </footer>
        {search}
      </aside>
      <button className="edge-tab" onClick={() => setCollapsed(!collapsed)}
        aria-label={collapsed ? 'Show the plan' : 'Hide the plan'} aria-expanded={!collapsed}
        title={`${collapsed ? 'Show' : 'Hide'} the plan  [`}>
        {collapsed ? <ChevronRight size={18} strokeWidth={3} /> : <ChevronLeft size={18} strokeWidth={3} />}
      </button>
      <main className="map-wrap">
        {map}
        {collapsed && (
          <div className="side-peek brutal">
            <Wordmark size={20} />
            <span className="peek-text num">
              {mode === 'reach' ? `Reach · ${minutes} min from ${origin.name}`
                : route ? `${origin.name} → ${destination.name}` : 'Plan a route'}
            </span>
          </div>
        )}
        {dragging && <div className="drag-hint brutal">Release to set the {pending.current?.which === 'origin' ? 'start' : 'destination'}</div>}
        <div className="controls">
          {legend && <Legend look={look} profile={profile} mode={mode} />}
          {help && <HelpCard onTour={startTour} onIntro={() => { setHelp(false); setUpAgain() }} />}
          <MapButtons legend={legend} help={help} onHelp={() => setHelp(!help)} slope={slopeLayer} onLegend={() => setLegend(!legend)}
            onSlope={() => setSlopeLayer(!slopeLayer)} onFit={refit} look={look} onLook={pickLook} />
        </div>
        {inspectCard && <div className="float-bottom">{inspectCard}</div>}
      </main>
      {touring && <Tour onDone={endTour} />}
    </div>
  )
}
