import { ChevronRight } from 'lucide-react'
import { distance } from '../lib/format'
import type { Reach } from '../lib/routing'
import type { Station } from './MapView'

export type ReachStation = Station & { reached: boolean; minutes: number | null }

export const REACH_MIN = 2
export const REACH_MAX = 30

/** "Max roll" for chairs, "max walk" for walkers, "max stroll" for strollers. */
export function reachVerb(preset: string) {
  if (preset.includes('wheelchair')) return 'roll'
  if (preset === 'stroller') return 'stroll'
  return 'walk'
}

const gerund = (verb: string) => (verb === 'roll' ? 'rolling' : verb === 'stroll' ? 'strolling' : 'walking')

/** How far you can get from A in a few minutes, within your limits. */
export function ReachPanel({ reach, minutes, onMinutes, verb, origin, stations, onRouteTo, compact, onHoverStation }: {
  reach: Reach | null
  minutes: number
  onMinutes: (m: number) => void
  verb: string
  origin: string
  stations: ReachStation[]
  onRouteTo: (s: Station) => void
  compact?: boolean
  onHoverStation?: (name: string | null) => void
}) {
  const reached = stations.filter((s) => s.reached).sort((a, b) => (a.minutes ?? 0) - (b.minutes ?? 0))
  const pct = reach?.nearby_m ? Math.round((reach.sidewalk_m / reach.nearby_m) * 100) : 0
  const fill = `${((minutes - REACH_MIN) / (REACH_MAX - REACH_MIN)) * 100}%`

  const slider = (
    <div className="reach-slider">
      <input className="range" type="range" min={REACH_MIN} max={REACH_MAX} step={1} value={minutes}
        onChange={(e) => onMinutes(Number(e.target.value))} aria-label="Minutes of travel"
        aria-valuetext={`${minutes} minutes`} style={{ '--fill': fill } as React.CSSProperties} />
      <div className="reach-scale muted" aria-hidden="true"><span>{REACH_MIN} min</span><span>{REACH_MAX} min</span></div>
    </div>
  )

  // phones: one compact card, stations as chips
  if (compact) {
    return (
      <div className="trip brutal reach-card">
        <div className="reach-head">
          <div className="trip-time num">{minutes} min</div>
          <div className="reach-mini muted num">{pct}% of paths · {reached.length} {reached.length === 1 ? 'station' : 'stations'}</div>
        </div>
        {slider}
        {reached.length > 0 && (
          <div className="station-chips" aria-label="Stations within reach">
            {reached.map((s) => (
              <button key={s.name} className="chip station-chip" onClick={() => onRouteTo(s)} onMouseEnter={() => onHoverStation?.(s.name)} onMouseLeave={() => onHoverStation?.(null)}
                  onFocus={() => onHoverStation?.(s.name)} onBlur={() => onHoverStation?.(null)} aria-label={`Route to ${s.name}`}>
                <i aria-hidden="true" />{s.name}<span className="muted">{s.minutes} min</span>
              </button>
            ))}
          </div>
        )}
      </div>
    )
  }

  return (
    <div className="reach-panel">
      <div className="trip brutal reach-card">
        <div>
          <span className="label">Reach from A</span>
          <div className="trip-time num" style={{ marginTop: 6 }}>{minutes} min</div>
          <div className="reach-from muted">of {gerund(verb)} from <strong>{origin}</strong></div>
        </div>
        {slider}
      </div>

      {reach && (
        <div className="stats reach-stats">
          <div className="stat brutal" title={`${distance(reach.sidewalk_m)} of the ${distance(reach.nearby_m)} of paths inside the ring`}>
            <strong className="num">{pct}%</strong>
            <span className="label">of paths in the ring</span>
          </div>
          <div className="stat brutal">
            <strong className="num">{reached.length}</strong>
            <span className="label">{reached.length === 1 ? 'station' : 'stations'} in reach</span>
          </div>
        </div>
      )}

      <div className="reach-key">
        <div><i className="key-ink" aria-hidden="true" />You can get here in the time</div>
        <div><i className="key-dots" aria-hidden="true" />Ruled out by a hill, steps or no ramp</div>
        <div><i className="key-drag" aria-hidden="true">{minutes}</i>Drag the number on the ring to change the time</div>
      </div>

      <div className="section" style={{ marginTop: 4 }}>
        <span className="label">Stations within reach</span>
        {reached.length === 0 ? (
          <p className="muted" style={{ fontSize: 14, margin: '10px 0 0' }}>None yet. Give it more time with the slider.</p>
        ) : (
          <ul className="station-list">
            {reached.map((s) => (
              <li key={s.name}>
                <button className="station-row" onClick={() => onRouteTo(s)} onMouseEnter={() => onHoverStation?.(s.name)} onMouseLeave={() => onHoverStation?.(null)}
                  onFocus={() => onHoverStation?.(s.name)} onBlur={() => onHoverStation?.(null)} aria-label={`Route to ${s.name}, ${s.minutes} minutes`}>
                  <span className="station-disc" aria-hidden="true" />
                  <span className="station-name">{s.name}{s.lines && <small>{s.lines}</small>}</span>
                  <span className="station-time num">{s.minutes} min</span>
                  <span className="station-go" aria-hidden="true">Route <ChevronRight size={14} strokeWidth={3} /></span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  )
}
