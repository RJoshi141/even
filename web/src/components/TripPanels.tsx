import { distance, duration } from '../lib/format'
import type { Coord, RouteResponse, Step } from '../lib/types'
import { LetterPin, ManeuverIcon } from './icons'

export type Panel = 'info' | 'directions'

const fitsRoute = (r: RouteResponse) => r.routes.find((x) => x.kind === 'fits_profile')!

function FromTo({ origin, destination }: { origin: string; destination: string }) {
  return (
    <div className="from-to" aria-label={`From ${origin} to ${destination}`}>
      <LetterPin letter="A" size={16} /><span aria-hidden="true">{origin}</span>
      <span className="muted" aria-hidden="true" style={{ flex: 'none' }}>→</span>
      <LetterPin letter="B" size={16} /><span aria-hidden="true">{destination}</span>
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
