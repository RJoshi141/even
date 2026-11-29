import { Check, Link2, LoaderCircle, TriangleExclamationPoint, X } from 'lucide-react'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Wordmark } from './components/icons'
import { MapView, type Padding } from './components/MapView'
import { Onboarding } from './components/Onboarding'
import { InspectCard, Legend, MapButtons, PlacesCard, ProfilePanel, ProfileSegmented } from './components/Panels'
import { PlaceSearch } from './components/PlaceSearch'
import { Directions, TripInfo, TripSummary, type Panel } from './components/TripPanels'
import { loadGraph, type Graph } from './lib/graph'
import { CIVIC_CENTER, nameFor, SUGGESTIONS, type Place } from './lib/places'
import { isPreset, PRESETS } from './lib/presets'
import { inspect, OutsideCoverage, plan } from './lib/routing'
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

function fromUrl() {
  const q = new URLSearchParams(location.search)
  const preset = q.get('p')
  return { origin: parsePlace(q.get('a')), destination: parsePlace(q.get('b')), preset: isPreset(preset) ? preset : null }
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
  const [preset, setPresetState] = useState<PresetName>(shared.preset ?? (isPreset(stored) ? stored : 'manual_wheelchair'))
  const [origin, setOrigin] = useState<Place>(shared.origin ?? CIVIC_CENTER)
  const [destination, setDestination] = useState<Place>(shared.destination ?? SUGGESTIONS[1])

  const [graph, setGraph] = useState<Graph | null>(null)
  const [graphError, setGraphError] = useState<string | null>(null)

  const [searching, setSearching] = useState<'origin' | 'destination' | null>(null)
  const [tapped, setTapped] = useState<Point | null>(null)
  const [tab, setTab] = useState<Panel>('info')
  const [sheet, setSheet] = useState<Panel | null>(null)
  const [legend, setLegend] = useState(false)
  const [profileOpen, setProfileOpen] = useState(false)
  const [slopeLayer, setSlopeLayer] = useState(false)
  const [hover, setHover] = useState<Coord | null>(null)
  const [flyTo, setFlyTo] = useState<{ coord: Coord; n: number } | null>(null)
  const [fitN, setFitN] = useState(0)
  const [dragging, setDragging] = useState(false)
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

  // ---- remember and share ----
  useEffect(() => { write('preset', preset) }, [preset])
  useEffect(() => {
    if (!onboarded || dragging) return
    const q = new URLSearchParams({ a: placeParam(origin), b: placeParam(destination), p: preset })
    history.replaceState(null, '', `${location.pathname}?${q}`)
  }, [onboarded, dragging, origin, destination, preset])

  // ---- actions ----
  const setPreset = (p: PresetName) => { setPresetState(p); refit() }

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
      else if (profileOpen) setProfileOpen(false)
    }
    addEventListener('keydown', onKey)
    return () => removeEventListener('keydown', onKey)
  }, [searching, sheet, tapped, legend, profileOpen])

  if (!onboarded) {
    return (
      <Onboarding initial={preset} onFinish={(p, start) => {
        write('onboarded', '1')
        setPresetState(p)
        if (start) setOrigin({ name: 'Current location', point: start })
        setOnboarded(true)
        refit()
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
    ? { top: 130, right: 84, bottom: tapped ? 290 : 250, left: 36 }
    : { top: 70, right: 90, bottom: tapped ? 300 : 70, left: 70 }

  const map = (
    <MapView graph={graph} profile={profile} slopeLayer={slopeLayer} route={route}
      origin={origin.point} destination={destination.point} inspected={inspected} tapped={tapped} hover={hover}
      fitKey={`${fitN}`} flyTo={flyTo} padding={padding}
      onTap={(p) => { setTapped(p); setLegend(false); setProfileOpen(false) }}
      onDrag={onDrag} onDragEnd={onDragEnd} />
  )

  const focusStep = (coord: Coord) => {
    setFlyTo((f) => ({ coord, n: (f?.n ?? 0) + 1 }))
    if (mobile) setSheet(null)
  }

  const search = searching && (
    <PlaceSearch which={searching} onPick={(p) => choose(searching, p)} onClose={() => setSearching(null)} />
  )

  // ---- phone: the map is the screen, like the iOS app ----
  if (mobile) {
    return (
      <div className="app mobile">
        <div className="map-wrap">{map}</div>
        <div className="m-top">
          <PlacesCard origin={origin.name} destination={destination.name} onEdit={setSearching} onSwap={swap} />
        </div>
        <div className="controls">
          {profileOpen && <ProfilePanel preset={preset} onChange={(p) => { setPreset(p); setProfileOpen(false) }} onSetUpAgain={setUpAgain} />}
          {!profileOpen && legend && <Legend profile={profile} />}
          <MapButtons legend={legend} slope={slopeLayer}
            onLegend={() => { setLegend(!legend); setProfileOpen(false) }} onSlope={() => setSlopeLayer(!slopeLayer)} onFit={refit}
            profile={{ preset, open: profileOpen, onToggle: () => { setProfileOpen(!profileOpen); setLegend(false) } }} />
        </div>
        <div className="m-bottom">
          {inspectCard || status || (response && <TripSummary response={response} panel={sheet} onPanel={setSheet} />)}
        </div>
        {sheet && response && (
          <div className="scrim" onClick={() => setSheet(null)}>
            <div className="popup brutal" role="dialog" aria-modal="true" aria-label={sheet === 'info' ? 'Trip info' : 'Directions'}
              onClick={(e) => e.stopPropagation()}>
              <button className="btn icon close" onClick={() => setSheet(null)} aria-label="Close" autoFocus><X size={15} strokeWidth={3} /></button>
              {sheet === 'info'
                ? <TripInfo response={response} origin={origin.name} destination={destination.name} />
                : <Directions response={response} origin={origin.name} destination={destination.name} onFocusStep={focusStep} />}
            </div>
          </div>
        )}
        {search && <div style={{ position: 'fixed', inset: 0, zIndex: 40 }}>{search}</div>}
      </div>
    )
  }

  // ---- desktop: the plan on the left, the map gets the rest ----
  return (
    <div className="app">
      <aside className="side grid-paper" aria-label="Route planner">
        <header className="side-head">
          <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
            <Wordmark size={26} />
            <span className="area-chip" title="The area Even has data for">SF · Mission & SoMa</span>
          </div>
          <button className="btn" style={{ minHeight: 34, padding: '0 10px', fontSize: 11 }} onClick={copyLink}
            aria-label="Copy a link to this route">
            {copied ? <><Check size={14} strokeWidth={3} /> Copied</> : <><Link2 size={14} strokeWidth={2.5} /> Share</>}
          </button>
        </header>
        <div className="side-scroll">
          <PlacesCard origin={origin.name} destination={destination.name} onEdit={setSearching} onSwap={swap} />
          <div className="section"><ProfileSegmented preset={preset} onChange={setPreset} /></div>
          <div className="section">
            {status || (response && <TripSummary response={response} panel={tab} onPanel={setTab} asTabs />)}
          </div>
          {response && (
            <div className="section" role="tabpanel" aria-label={tab === 'info' ? 'Trip info' : 'Directions'}>
              {tab === 'info'
                ? <TripInfo response={response} origin={origin.name} destination={destination.name} onHover={setHover} showHeader={false} />
                : <Directions response={response} origin={origin.name} destination={destination.name}
                  onHover={setHover} onFocusStep={focusStep} showHeader={false} />}
            </div>
          )}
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
      <main className="map-wrap">
        {map}
        {dragging && <div className="drag-hint brutal">Release to set the {pending.current?.which === 'origin' ? 'start' : 'destination'}</div>}
        <div className="controls">
          {legend && <Legend profile={profile} />}
          <MapButtons legend={legend} slope={slopeLayer} onLegend={() => setLegend(!legend)}
            onSlope={() => setSlopeLayer(!slopeLayer)} onFit={refit} />
        </div>
        {inspectCard && <div className="float-bottom">{inspectCard}</div>}
      </main>
    </div>
  )
}
