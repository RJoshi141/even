// The desktop plan, read top to bottom like a sentence and a ticket:
//   FROM · TO · AS        what you're asking
//   the sign              the answer, like a station's wayfinding sign
//   the hills, why, steps the details, all in one scroll (no hidden tabs)

import { ArrowUp, ArrowUpDown, Undo2, ChevronDown, ChevronRight, CircleDot, Minus, Plus, Route as RouteIcon } from 'lucide-react'
import { useId, useState } from 'react'
import { avoided, verdict, watchFor } from '../lib/copy'
import { distance, duration } from '../lib/format'
import { PRESET_COPY, PRESET_ORDER, PRESETS } from '../lib/presets'
import type { Reach } from '../lib/routing'
import type { Coord, PresetName, RouteResponse } from '../lib/types'
import { LetterPin, PresetIcon } from './icons'
import type { Station } from './MapView'
import { REACH_MAX, REACH_MIN, type ReachStation } from './ReachPanel'
import { SlopeChart } from './SlopeChart'
import { Directions } from './TripPanels'

type Mode = 'route' | 'reach'

export interface PlannerProps {
  mode: Mode
  onMode: (m: Mode) => void
  origin: string
  destination: string
  onEdit: (which: 'origin' | 'destination') => void
  onSwap: () => void
  backTo: { origin: string | null; destination: string | null }
  onBack: (which: 'origin' | 'destination') => void
  preset: PresetName
  onPreset: (p: PresetName) => void
  status: React.ReactNode // loading or error, when there's no answer yet
  response: RouteResponse | null
  onHover: (c: Coord | null) => void
  onFocusStep: (c: Coord) => void
  reach: Reach | null
  minutes: number
  onMinutes: (m: number) => void
  verb: string
  stations: ReachStation[]
  onRouteTo: (s: Station) => void
  onHoverStation?: (name: string | null) => void
}

export function Planner(p: PlannerProps) {
  return (
    <div className="pl">
      <Journey {...p} />
      {p.status ? <div className="pl-gap">{p.status}</div>
        : p.mode === 'route' ? (p.response && <RouteAnswer {...p} response={p.response} />)
          : <ReachAnswer {...p} />}
    </div>
  )
}

// ---------- the question: FROM · TO (or IN) · AS ----------

/** Puts A or B back where it was before the last change. */
export function BackButton({ to, letter, onClick }: { to: string; letter: 'A' | 'B'; onClick: () => void }) {
  return (
    <button className="back-btn" onClick={onClick} aria-label={`Move ${letter} back to ${to}`} title={`Back to ${to}`}>
      <Undo2 size={15} strokeWidth={2.75} aria-hidden="true" />
    </button>
  )
}

export function Journey(p: PlannerProps) {
  const [picking, setPicking] = useState(false)
  const limits = PRESETS[p.preset]
  return (
    <section className="pl-journey" aria-label="Your trip">
      <div className="pl-tabs" role="tablist" aria-label="What to show">
        <button role="tab" aria-selected={p.mode === 'route'} onClick={() => p.onMode('route')}>
          <RouteIcon size={15} strokeWidth={2.5} aria-hidden="true" /> Route
        </button>
        <button role="tab" aria-selected={p.mode === 'reach'} onClick={() => p.onMode('reach')}>
          <CircleDot size={15} strokeWidth={2.5} aria-hidden="true" /> Reach
        </button>
      </div>

      <div className="pl-card brutal">
        <div className="pl-rows">
          <div className={`pl-line ${p.backTo.origin ? 'has-back' : ''}`}>
            <button className="pl-row" onClick={() => p.onEdit('origin')} aria-label={`From ${p.origin}. Change`}>
              <span className="pl-key">From</span>
              <LetterPin letter="A" size={22} />
              <span className="pl-val">{p.origin}</span>
            </button>
            {p.backTo.origin && <BackButton to={p.backTo.origin} letter="A" onClick={() => p.onBack('origin')} />}
          </div>

          {p.mode === 'route' ? (
            <div className={`pl-line ${p.backTo.destination ? 'has-back' : ''}`}>
              <button className="pl-row" onClick={() => p.onEdit('destination')} aria-label={`To ${p.destination}. Change`}>
                <span className="pl-key">To</span>
                <LetterPin letter="B" size={22} />
                <span className="pl-val">{p.destination}</span>
              </button>
              {p.backTo.destination && <BackButton to={p.backTo.destination} letter="B" onClick={() => p.onBack('destination')} />}
            </div>
          ) : (
            <div className="pl-row pl-row-static">
              <span className="pl-key">In</span>
              <div className="pl-stepper" role="group" aria-label="Minutes of travel">
                <button className="btn icon" onClick={() => p.onMinutes(Math.max(REACH_MIN, p.minutes - 1))}
                  aria-label="One minute less" disabled={p.minutes <= REACH_MIN}><Minus size={14} strokeWidth={3} /></button>
                <span className="pl-minutes num" aria-live="polite">{p.minutes} min</span>
                <button className="btn icon" onClick={() => p.onMinutes(Math.min(REACH_MAX, p.minutes + 1))}
                  aria-label="One minute more" disabled={p.minutes >= REACH_MAX}><Plus size={14} strokeWidth={3} /></button>
              </div>
            </div>
          )}

          <button className={`pl-row preset-host ${picking ? 'open' : ''}`} onClick={() => setPicking(!picking)}
            aria-expanded={picking} aria-label={`As ${PRESET_COPY[p.preset].label}. Change how you get around`}>
            <span className="pl-key">As</span>
            <span className="pl-as-icon"><PresetIcon preset={p.preset} size={22} active /></span>
            <span className="pl-val">
              {PRESET_COPY[p.preset].label}
              <small className="num">↑{limits.max_uphill}% ↓{limits.max_downhill}% · {limits.require_ramps ? 'ramps at every curb' : 'any curb'}</small>
            </span>
            <ChevronDown size={16} strokeWidth={2.5} className="pl-chev" aria-hidden="true" />
          </button>
        </div>

        {p.mode === 'route' && (
          <button className="pl-swap" onClick={p.onSwap} aria-label="Swap start and destination" title="Swap">
            <ArrowUpDown size={16} strokeWidth={2.5} />
          </button>
        )}

        {picking && (
          <div className="pl-pick" role="radiogroup" aria-label="How you get around">
            {PRESET_ORDER.map((name) => (
              <button key={name} role="radio" aria-checked={name === p.preset} className="pl-pick-tile preset-host"
                onClick={() => { p.onPreset(name); setPicking(false) }}
                aria-label={`${PRESET_COPY[name].label}. ${PRESET_COPY[name].limits}`}>
                <PresetIcon preset={name} size={30} active={name === p.preset} />
                <span className="t">{PRESET_COPY[name].short}</span>
                <span className="d">{PRESET_COPY[name].blurb}</span>
              </button>
            ))}
          </div>
        )}
      </div>
    </section>
  )
}

// ---------- the answer for a route: a wayfinding sign, like the ones in a station ----------

type Tone = 'ok' | 'mid' | 'bad'
const slopeTone = (v: number, limit: number): Tone => (v > limit ? 'bad' : v < 3 ? 'ok' : 'mid')

/** A short explainer that opens on hover or keyboard focus. `side` keeps it inside the panel. */
function Tip({ text, side = 'start', children, className = '' }: {
  text: string; side?: 'start' | 'center' | 'end'; children: React.ReactNode; className?: string
}) {
  const id = useId()
  return (
    <span className={`tip ${className}`} tabIndex={0} aria-describedby={id}>
      {children}
      <span className={`tip-box ${side}`} role="tooltip" id={id}>{text}</span>
    </span>
  )
}

/** A round line bullet, the way transit signs mark a line. */
function Bullet({ tone, value, label, tip, side }: {
  tone: Tone | 'info' | 'ink'; value: string; label: React.ReactNode; tip: string; side?: 'start' | 'center' | 'end'
}) {
  return (
    <Tip text={tip} side={side} className="sign-bullet">
      <b className={tone}>{value}</b>
      <span>{label}</span>
    </Tip>
  )
}

/** Compass heading from the start of the route to its end, so the sign's arrow points the way. */
function heading(route: { segments: { coordinates: [number, number][] }[] }) {
  const first = route.segments[0]?.coordinates[0]
  const last = route.segments.at(-1)?.coordinates.at(-1)
  if (!first || !last) return 0
  const lat = ((first[1] + last[1]) / 2) * (Math.PI / 180)
  return (Math.atan2((last[0] - first[0]) * Math.cos(lat), last[1] - first[1]) * 180) / Math.PI
}

type Part = { part?: 'all' | 'sign' | 'details'; signExtra?: React.ReactNode }

export function RouteAnswer(p: PlannerProps & Part & { response: RouteResponse }) {
  const part = p.part ?? 'all'
  const route = p.response.routes.find((r) => r.kind === 'fits_profile')!
  const s = route.summary, lim = p.response.profile
  const items = watchFor(route)
  const why = avoided(p.response)
  const status: { tone: Tone; mark: string; text: string } = !route.reaches_destination
    ? { tone: 'mid', mark: '!', text: 'Gets close' }
    : route.fits_profile ? { tone: 'ok', mark: '✓', text: 'Fits you' } : { tone: 'bad', mark: '!', text: 'Over limits' }
  const steps = route.steps.filter((x) => x.maneuver !== 'arrive').length
  return (
    <>
      {part !== 'details' && <section className="sign" aria-label={`${duration(s.duration_s)} to ${p.destination}, ${distance(s.distance_m)}. ${verdict(route)}`}>
        <div className="sign-rule" aria-hidden="true" />
        <div className="sign-head">
          <span className="sign-arrow" aria-hidden="true">
            <ArrowUp size={24} strokeWidth={3} style={{ transform: `rotate(${heading(route)}deg)` }} />
          </span>
          <div className="sign-dest">
            <span className="sign-small">To</span>
            <strong>{p.destination}</strong>
          </div>
          <Tip side="end" className={`sign-status ${status.tone}`} text={
            !route.reaches_destination
              ? `Nothing within your limits reaches ${p.destination} all the way. This route takes you as close as it can, then shows how far is left.`
              : route.fits_profile
                ? 'Every slope on this route is within your limits, with no steps, and every curb has a ramp where you need one.'
                : 'Even could not find a way that keeps to all your limits. The details below say which one this route breaks, and where.'}>
            <i aria-hidden="true">{status.mark}</i>{status.text}
          </Tip>
        </div>
        <div className="sign-time">
          {/* keyed by the answer, so it flips like a departure board when it changes */}
          <strong key={`${s.duration_s}|${p.preset}`} className="num">{duration(s.duration_s)}</strong>
          <span className="num">{distance(s.distance_m)} · {steps} {steps === 1 ? 'step' : 'steps'}</span>
        </div>
        <div className="sign-bullets">
          <Bullet tone={slopeTone(s.max_uphill, lim.max_uphill)} value={s.max_uphill.toFixed(1)} label={<>Max<br />climb %</>}
            tip={`The steepest uphill stretch on the route, as a grade: ${s.max_uphill.toFixed(1)} ft up for every 100 ft along. Your limit is ${lim.max_uphill}%. Green is under 3%, amber is within your limit, red is over it.`} />
          <Bullet tone={slopeTone(s.max_downhill, lim.max_downhill)} value={s.max_downhill.toFixed(1)} label={<>Max<br />drop %</>} side="center"
            tip={`The steepest downhill stretch, ${s.max_downhill.toFixed(1)}%. Downhill is scored on its own because steep descents are hard to control. Your limit is ${lim.max_downhill}%.`} />
          <Bullet tone={s.steps && lim.avoid_steps ? 'bad' : 'ok'} value={String(s.steps)} label={<>Steps on<br />the way</>} side="end"
            tip={s.steps ? `This route has ${s.steps} set${s.steps > 1 ? 's' : ''} of stairs or steps, because there was no step-free way within your limits.` : 'No stairs or steps anywhere on this route.'} />
        </div>
        {p.signExtra}
      </section>}
      {part !== 'sign' && <>

      {!route.reaches_destination && route.gap_m !== null && (
        <p className="pl-note">It stops {distance(route.gap_m)} short of {p.destination}: that's the closest point within your limits.</p>
      )}

      <section className="pl-block" aria-label="The hills on the way">
        <div className="pl-head"><h3>The hills on the way</h3><span className="limits-key"><i />Your limits</span></div>
        <div className="pl-chart">
          <SlopeChart route={route} profile={lim} onHover={p.onHover} />
          <div className="pl-chart-ends"><LetterPin letter="A" size={18} /><span>hover or drag along it to find the spot</span><LetterPin letter="B" size={18} /></div>
        </div>
      </section>

      <section className="pl-block" aria-label="Watch for">
        <div className="pl-head"><h3>Watch for</h3></div>
        <div className="pl-tags">
          {items.length === 0
            ? <span className="pl-tag ok">✓ Every curb is ramped</span>
            : items.map((it) => <span key={it.text} className={`pl-tag ${it.kind}`}><b>{it.glyph}</b>{it.text}</span>)}
        </div>
        {why && <p className="pl-why">{why}</p>}
      </section>

      <section className="pl-block" aria-label="Step by step">
        <div className="pl-head"><h3>Step by step</h3><span className="pl-hint">click a step to fly there</span></div>
        <Directions response={p.response} origin={p.origin} destination={p.destination}
          onHover={p.onHover} onFocusStep={p.onFocusStep} showHeader={false} />
      </section>
      </>}
    </>
  )
}

// ---------- the answer for reach ----------

export function ReachAnswer(p: PlannerProps & Part) {
  const part = p.part ?? 'all'
  const r = p.reach
  const reached = p.stations.filter((s) => s.reached).sort((a, b) => (a.minutes ?? 0) - (b.minutes ?? 0))
  const pct = r?.nearby_m ? Math.round((r.sidewalk_m / r.nearby_m) * 100) : 0
  const fill = `${((p.minutes - REACH_MIN) / (REACH_MAX - REACH_MIN)) * 100}%`
  return (
    <>
      {part !== 'details' && <section className="sign" aria-label={`In ${p.minutes} minutes you can reach ${pct}% of paths and ${reached.length} stations`}>
        <div className="sign-rule" aria-hidden="true" />
        <div className="sign-head">
          <span className="sign-arrow plain" aria-hidden="true"><CircleDot size={34} strokeWidth={2.5} /></span>
          <div className="sign-dest">
            <span className="sign-small">From</span>
            <strong>{p.origin}</strong>
          </div>
          <Tip side="end" className={`sign-status ${pct >= 75 ? 'ok' : pct >= 45 ? 'mid' : 'bad'}`}
            text={`Of all the sidewalks and crosswalks inside the ring, ${pct}% are ones you can get to in ${p.minutes} minutes within your limits. The ring is how far you'd get on flat, open ground. The rest is cut off by hills, steps or missing ramps, or the detour around them takes too long.`}>
            <i aria-hidden="true" className="num">{pct}</i>% in reach
          </Tip>
        </div>
        <div className="sign-time">
          <strong key={`${p.minutes}|${p.preset}`} className="num">{p.minutes} min</strong>
          <span className="num">max {p.verb} · up to {r ? distance(r.radius_m) : '–'}</span>
        </div>
        <input className="range sign-range" type="range" min={REACH_MIN} max={REACH_MAX} step={1} value={p.minutes}
          onChange={(e) => p.onMinutes(Number(e.target.value))} aria-label="Minutes of travel"
          aria-valuetext={`${p.minutes} minutes`} style={{ '--fill': fill } as React.CSSProperties} />
        <div className="sign-bullets">
          <Bullet tone="info" value={r ? String(Math.round(r.sidewalk_m / 1609.344)) : '–'} label={<>Miles of path<br />you can use</>}
            tip={`The total length of sidewalk and crosswalk you can reach in ${p.minutes} minutes, the inked lines on the map. Sidewalks on both sides of a street count separately.`} />
          <Bullet tone="ink" value={String(reached.length)} label={<>{reached.length === 1 ? 'Station' : 'Stations'}<br />in reach</>} side="end"
            tip={`BART, Muni Metro and Caltrain stations you can get to within your limits in ${p.minutes} minutes. They turn black on the map. Pick one below to route there.`} />
        </div>
        {p.signExtra}
      </section>}
      {part !== 'sign' && <>

      <section className="pl-block" aria-label="How to read the ring">
        <div className="pl-tags">
          <span className="pl-tag key"><i className="key-ink" />You can get here</span>
          <span className="pl-tag key"><i className="key-dots" />Hill, steps or no ramp</span>
          <span className="pl-tag key"><i className="key-drag">{p.minutes}</i>Turn the dial on the map</span>
        </div>
      </section>

      <section className="pl-block" aria-label="Stations within reach">
        <div className="pl-head"><h3>Stations within reach</h3><span className="pl-hint">click to route there</span></div>
        {reached.length === 0 ? (
          <p className="pl-note" style={{ marginTop: 8 }}>None yet. Give it a few more minutes.</p>
        ) : (
          <ul className="station-list">
            {reached.map((s) => (
              <li key={s.name}>
                <button className="station-row" onClick={() => p.onRouteTo(s)} onMouseEnter={() => p.onHoverStation?.(s.name)} onMouseLeave={() => p.onHoverStation?.(null)}
                  onFocus={() => p.onHoverStation?.(s.name)} onBlur={() => p.onHoverStation?.(null)}
                  aria-label={`Route to ${s.name}, ${s.minutes} minutes`}>
                  <span className="station-disc" aria-hidden="true" />
                  <span className="station-name">{s.name}{s.lines && <small>{s.lines}</small>}</span>
                  <span className="station-time num">{s.minutes} min</span>
                  <span className="station-go" aria-hidden="true">Route <ChevronRight size={14} strokeWidth={3} /></span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </section>
      </>}
    </>
  )
}
