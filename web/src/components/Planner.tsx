// The desktop plan, read top to bottom like a sentence and a ticket:
//   FROM · TO · AS        what you're asking
//   the ticket            the answer, with a stamp
//   the hills, why, steps the details, all in one scroll (no hidden tabs)

import { ArrowUpDown, ChevronDown, ChevronRight, CircleDot, Minus, Plus, Route as RouteIcon } from 'lucide-react'
import { useState } from 'react'
import { avoided, verdict, watchFor } from '../lib/copy'
import { distance, duration, percent } from '../lib/format'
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

function Journey(p: PlannerProps) {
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
          <button className="pl-row" onClick={() => p.onEdit('origin')} aria-label={`From ${p.origin}. Change`}>
            <span className="pl-key">From</span>
            <LetterPin letter="A" size={22} />
            <span className="pl-val">{p.origin}</span>
          </button>

          {p.mode === 'route' ? (
            <button className="pl-row" onClick={() => p.onEdit('destination')} aria-label={`To ${p.destination}. Change`}>
              <span className="pl-key">To</span>
              <LetterPin letter="B" size={22} />
              <span className="pl-val">{p.destination}</span>
            </button>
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

// ---------- the answer for a route: a ticket with a stamp ----------

function Stamp({ text, bad, id }: { text: string; bad?: boolean; id: string }) {
  // keyed by the answer, so it thumps down again whenever the answer changes
  return <span key={id} className={`pl-stamp ${bad ? 'bad' : ''}`} aria-hidden="true">{text}</span>
}

function RouteAnswer(p: PlannerProps & { response: RouteResponse }) {
  const route = p.response.routes.find((r) => r.kind === 'fits_profile')!
  const s = route.summary, lim = p.response.profile
  const items = watchFor(route)
  const why = avoided(p.response)
  const stampText = !route.reaches_destination ? 'Gets close' : route.fits_profile ? 'Fits you' : verdict(route)
  const id = `${s.distance_m}|${s.duration_s}|${p.preset}`
  return (
    <>
      <section className="pl-ticket" aria-label={`${duration(s.duration_s)}, ${distance(s.distance_m)}. ${verdict(route)}`}>
        <div className="pl-ticket-top">
          <div>
            <span className="pl-ticket-label">Even route</span>
            <div className="pl-big num">{duration(s.duration_s)}</div>
            <div className="pl-ticket-sub num">{distance(s.distance_m)} · {route.steps.filter((x) => x.maneuver !== 'arrive').length} steps</div>
          </div>
          <Stamp text={stampText} bad={!route.fits_profile} id={id} />
        </div>
        <div className="pl-perf" aria-hidden="true" />
        <div className="pl-ticket-bottom">
          <div className={`pl-slope ${s.max_uphill > lim.max_uphill ? 'bad' : ''}`}>
            <span>Steepest up</span><strong className="num">↑ {percent(s.max_uphill)}</strong>
          </div>
          <div className={`pl-slope ${s.max_downhill > lim.max_downhill ? 'bad' : ''}`}>
            <span>Steepest down</span><strong className="num">↓ {percent(s.max_downhill)}</strong>
          </div>
          <div className={`pl-slope ${s.steps && lim.avoid_steps ? 'bad' : ''}`}>
            <span>Steps</span><strong className="num">{s.steps || 'None'}</strong>
          </div>
        </div>
      </section>

      {!route.reaches_destination && route.gap_m !== null && (
        <p className="pl-note">It stops {distance(route.gap_m)} short of {p.destination}: that's the closest point within your limits.</p>
      )}

      <section className="pl-block" aria-label="The hills on the way">
        <div className="pl-head"><h3>The hills on the way</h3><span className="limits-key"><i />Your limits</span></div>
        <div className="pl-chart">
          <SlopeChart route={route} profile={lim} onHover={p.onHover} />
          <div className="pl-chart-ends"><LetterPin letter="A" size={18} /><span>hover to find it on the map</span><LetterPin letter="B" size={18} /></div>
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
    </>
  )
}

// ---------- the answer for reach ----------

function ReachAnswer(p: PlannerProps) {
  const r = p.reach
  const reached = p.stations.filter((s) => s.reached).sort((a, b) => (a.minutes ?? 0) - (b.minutes ?? 0))
  const pct = r?.nearby_m ? Math.round((r.sidewalk_m / r.nearby_m) * 100) : 0
  const fill = `${((p.minutes - REACH_MIN) / (REACH_MAX - REACH_MIN)) * 100}%`
  return (
    <>
      <section className="pl-ticket" aria-label={`In ${p.minutes} minutes you can reach ${pct}% of paths and ${reached.length} stations`}>
        <div className="pl-ticket-top">
          <div>
            <span className="pl-ticket-label">Max {p.verb}</span>
            <div className="pl-big num">{p.minutes} min</div>
            <div className="pl-ticket-sub num">up to {r ? distance(r.radius_m) : '–'} on the flat</div>
          </div>
          <Stamp text={`${pct}% in reach`} bad={pct < 50} id={`${p.minutes}|${p.preset}|${pct}`} />
        </div>
        <input className="range pl-range" type="range" min={REACH_MIN} max={REACH_MAX} step={1} value={p.minutes}
          onChange={(e) => p.onMinutes(Number(e.target.value))} aria-label="Minutes of travel"
          aria-valuetext={`${p.minutes} minutes`} style={{ '--fill': fill } as React.CSSProperties} />
        <div className="pl-perf" aria-hidden="true" />
        <div className="pl-ticket-bottom">
          <div className="pl-slope"><span>Paths you can use</span><strong className="num">{r ? distance(r.sidewalk_m) : '–'}</strong></div>
          <div className="pl-slope"><span>Stations</span><strong className="num">{reached.length}</strong></div>
        </div>
      </section>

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
                <button className="station-row" onClick={() => p.onRouteTo(s)} aria-label={`Route to ${s.name}, ${s.minutes} minutes`}>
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
    </>
  )
}
