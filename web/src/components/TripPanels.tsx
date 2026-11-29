import { ChartSpline, Check, Navigation, TriangleExclamationPoint } from 'lucide-react'
import { avoided, verdict, watchFor } from '../lib/copy'
import { distance, duration, percent } from '../lib/format'
import type { Coord, Profile, RouteResponse, Step } from '../lib/types'
import { LetterPin, ManeuverIcon } from './icons'
import { SlopeChart } from './SlopeChart'

export type Panel = 'info' | 'directions'

const fitsRoute = (r: RouteResponse) => r.routes.find((x) => x.kind === 'fits_profile')!

function Chip({ text, bad }: { text: string; bad: boolean }) {
  return <span className={`chip ${bad ? 'bad' : ''}`}>{text}</span>
}

/** The trip in one glance: time, distance, the two slopes that matter. */
export function TripSummary({ response, panel, onPanel, asTabs }: {
  response: RouteResponse
  panel: Panel | null
  onPanel: (p: Panel) => void
  asTabs?: boolean // desktop: the buttons switch the content below instead of opening a pop-up
}) {
  const route = fitsRoute(response)
  const s = route.summary, p = response.profile
  const label = `${route.fits_profile ? '' : verdict(route) + '. '}${duration(s.duration_s)}, ${distance(s.distance_m)}. `
    + `Steepest uphill ${percent(s.max_uphill)}, steepest downhill ${percent(s.max_downhill)}`
    + `${route.reaches_destination ? '' : '. Ends short of your destination'}`
  return (
    <div className="trip brutal">
      <div className="trip-top" role="group" aria-label={label}>
        <div aria-hidden="true">
          <div className="trip-time">{duration(s.duration_s)}</div>
          <div className="trip-dist shout muted">{distance(s.distance_m)}</div>
        </div>
        <div className="chips" aria-hidden="true">
          <Chip text={`↑ ${percent(s.max_uphill)}`} bad={s.max_uphill > p.max_uphill} />
          <Chip text={`↓ ${percent(s.max_downhill)}`} bad={s.max_downhill > p.max_downhill} />
        </div>
      </div>
      {!route.fits_profile && (
        <div className="verdict-bad"><TriangleExclamationPoint size={15} aria-hidden="true" />{verdict(route)}</div>
      )}
      {!route.reaches_destination && route.fits_profile && (
        <div className="verdict-bad" style={{ color: '#8a5a00' }}>
          <TriangleExclamationPoint size={15} aria-hidden="true" />
          Stops {distance(route.gap_m ?? 0)} short, the closest point within your limits
        </div>
      )}
      <div className="tabs" role={asTabs ? 'tablist' : undefined}>
        <button className="btn" role={asTabs ? 'tab' : undefined} aria-selected={asTabs ? panel === 'info' : undefined}
          onClick={() => onPanel('info')}>
          <ChartSpline size={15} strokeWidth={2.5} aria-hidden="true" /> Trip info
        </button>
        <button className={`btn ${asTabs ? '' : 'primary'}`} role={asTabs ? 'tab' : undefined}
          aria-selected={asTabs ? panel === 'directions' : undefined} onClick={() => onPanel('directions')}>
          <Navigation size={15} strokeWidth={2.5} aria-hidden="true" /> Directions
        </button>
      </div>
    </div>
  )
}

function FromTo({ origin, destination }: { origin: string; destination: string }) {
  return (
    <div className="from-to" aria-label={`From ${origin} to ${destination}`}>
      <LetterPin letter="A" size={16} /><span aria-hidden="true">{origin}</span>
      <span className="muted" aria-hidden="true" style={{ flex: 'none' }}>→</span>
      <LetterPin letter="B" size={16} /><span aria-hidden="true">{destination}</span>
    </div>
  )
}

function Stat({ label, value, bad }: { label: string; value: string; bad: boolean }) {
  return (
    <div className={`stat brutal ${bad ? 'bad' : ''}`}>
      <strong className="num">{value}</strong>
      <span className="label">{label}</span>
    </div>
  )
}

export function TripInfo({ response, origin, destination, onHover, showHeader = true }: {
  response: RouteResponse
  origin: string
  destination: string
  onHover?: (c: Coord | null) => void
  showHeader?: boolean
}) {
  const route = fitsRoute(response)
  const s = route.summary, p: Profile = response.profile
  const items = watchFor(route)
  const line = avoided(response)
  return (
    <div className="details">
      {showHeader && (
        <div className="details-head">
          <span className="label">Trip info</span>
          <div className="big-time"><strong>{duration(s.duration_s)}</strong><span>{distance(s.distance_m)}</span></div>
          {!route.fits_profile && <div className="verdict-bad"><TriangleExclamationPoint size={15} aria-hidden="true" />{verdict(route)}</div>}
          <FromTo origin={origin} destination={destination} />
        </div>
      )}
      {showHeader && !route.reaches_destination && route.gap_m !== null && (
        <p className="muted" style={{ margin: 0, fontSize: 14 }}>
          Ends {distance(route.gap_m)} from {destination}, the closest point within your limits.
        </p>
      )}

      <div className="chart-box">
        <div className="row">
          <span className="label">Slope profile</span>
          <span className="limits-key"><i />Your limits</span>
        </div>
        <SlopeChart route={route} profile={p} onHover={onHover} />
        <div className="row">
          <LetterPin letter="A" size={18} />
          <span className="label" style={{ textTransform: 'none', letterSpacing: 0 }}>
            {p.max_uphill}% up · {p.max_downhill}% down
          </span>
          <LetterPin letter="B" size={18} />
        </div>
      </div>

      <div className="stats">
        <Stat label="Max climb" value={`↑ ${percent(s.max_uphill)}`} bad={s.max_uphill > p.max_uphill} />
        <Stat label="Max descent" value={`↓ ${percent(s.max_downhill)}`} bad={s.max_downhill > p.max_downhill} />
        <Stat label="Steps" value={s.steps ? String(s.steps) : 'None'} bad={s.steps > 0 && p.avoid_steps} />
      </div>

      <div className="watch">
        <span className="label">Watch for</span>
        {items.length === 0 ? (
          <div className="watch-row"><span className="ic ok"><Check size={13} strokeWidth={3} /></span>Nothing on this route. Every curb is ramped.</div>
        ) : items.map((it) => (
          <div className="watch-row" key={it.text}><span className={`ic ${it.kind}`} aria-hidden="true">{it.glyph}</span>{it.text}</div>
        ))}
      </div>

      {line && <div className="pull">{line}</div>}
    </div>
  )
}

function detailLine(step: Step) {
  const bits: string[] = []
  if (step.length_m > 0) bits.push(distance(step.length_m))
  if (step.detail) bits.push(step.detail)
  return bits.join(' · ')
}

const DOT = { easy: 'var(--easy)', moderate: 'var(--moderate)', over: 'var(--over)' }

export function Directions({ response, origin, destination, onHover, onFocusStep, showHeader = true }: {
  response: RouteResponse
  origin: string
  destination: string
  onHover?: (c: Coord | null) => void
  onFocusStep?: (c: Coord) => void
  showHeader?: boolean
}) {
  const route = fitsRoute(response)
  const steps = route.steps
  const turns = steps.filter((s) => s.maneuver !== 'arrive').length
  return (
    <div className="details">
      {showHeader && (
        <div className="details-head">
          <span className="label">Directions</span>
          <strong style={{ fontSize: 22, textTransform: 'uppercase', letterSpacing: '-0.01em' }}>
            {turns} {turns === 1 ? 'step' : 'steps'} · {distance(route.summary.distance_m)} · {duration(route.summary.duration_s)}
          </strong>
          <FromTo origin={origin} destination={destination} />
        </div>
      )}
      {steps.length === 0 ? (
        <p className="muted">You're already there. Pick a different start or destination.</p>
      ) : (
        <ol className="timeline" aria-label="Turn-by-turn directions" onMouseLeave={() => onHover?.(null)}>
          {steps.map((step, i) => (
            <li key={i} className="tl-step" tabIndex={0}
              aria-label={`Step ${i + 1} of ${steps.length}. ${step.instruction}. ${detailLine(step)}`}
              onMouseEnter={() => onHover?.(step.coordinate)}
              onFocus={() => onHover?.(step.coordinate)}
              onBlur={() => onHover?.(null)}
              onClick={() => onFocusStep?.(step.coordinate)}
              onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onFocusStep?.(step.coordinate) } }}>
              <span className="tl-rail" aria-hidden="true">
                {step.maneuver === 'start' ? <LetterPin letter="A" size={32} />
                  : step.maneuver === 'arrive' ? <LetterPin letter="B" size={32} />
                    : <span className="tl-node"><ManeuverIcon maneuver={step.maneuver} /></span>}
              </span>
              <span className="tl-text" aria-hidden="true">
                <span className="i">{step.instruction}</span>
                {detailLine(step) && (
                  <span className="d">
                    {step.length_m > 0 && <span className="dot" style={{ background: DOT[step.slope] }} />}
                    {detailLine(step)}
                  </span>
                )}
              </span>
            </li>
          ))}
        </ol>
      )}
    </div>
  )
}
