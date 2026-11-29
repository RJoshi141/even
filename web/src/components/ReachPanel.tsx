import { ArrowRight } from 'lucide-react'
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

/** How far you can get from A in a few minutes, within your limits. */
export function ReachPanel({ reach, minutes, onMinutes, verb, origin, stations, onRouteTo, compact }: {
  reach: Reach | null
  minutes: number
  onMinutes: (m: number) => void
  verb: string
  origin: string
  stations: ReachStation[]
  onRouteTo: (s: Station) => void
  compact?: boolean
}) {
  const reached = stations.filter((s) => s.reached).sort((a, b) => (a.minutes ?? 0) - (b.minutes ?? 0))
  return (
    <div className="reach-panel">
      <div className="trip brutal">
        <div className="reach-top">
          <div>
            <span className="label">Reach from A</span>
            <div className="trip-time num">{minutes} min</div>
            <div className="trip-dist muted" style={{ textTransform: 'none', letterSpacing: 0, fontSize: 13 }}>
              of {verb === 'roll' ? 'rolling' : verb === 'stroll' ? 'strolling' : 'walking'} from {origin}
            </div>
          </div>
          {reach && (
            <div className="chips" style={{ display: 'flex', gap: 6, flexWrap: 'wrap', justifyContent: 'flex-end' }}>
              <span className="chip" title={`${distance(reach.sidewalk_m)} of the ${distance(reach.nearby_m)} of paths inside the ring`}>
                {reach.nearby_m ? Math.round((reach.sidewalk_m / reach.nearby_m) * 100) : 0}% of paths
              </span>
              <span className="chip">{reached.length} {reached.length === 1 ? 'station' : 'stations'}</span>
            </div>
          )}
        </div>
        <input className="range" type="range" min={REACH_MIN} max={REACH_MAX} step={1} value={minutes}
          onChange={(e) => onMinutes(Number(e.target.value))} aria-label="Minutes of travel"
          aria-valuetext={`${minutes} minutes`} style={{ '--fill': `${((minutes - REACH_MIN) / (REACH_MAX - REACH_MIN)) * 100}%` } as React.CSSProperties} />
        {!compact && (
          <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>
            Ink shows every path you can get to within your limits. Dotted paths are ruled out by a hill, steps
            or a missing ramp. Drag the number on the ring, or use the slider.
          </p>
        )}
        {compact && reached.length > 0 && (
          <div className="station-chips" aria-label="Stations within reach">
            {reached.map((s) => (
              <button key={s.name} className="chip station-chip" onClick={() => onRouteTo(s)}>
                <i aria-hidden="true" />{s.name}{s.minutes !== null && <span className="muted"> · {s.minutes} min</span>}
              </button>
            ))}
          </div>
        )}
      </div>

      {!compact && (
        <div className="section">
          <span className="label">Stations within reach</span>
          {reached.length === 0 ? (
            <p className="muted" style={{ fontSize: 14 }}>None yet. Give it more time with the slider.</p>
          ) : (
            <ul className="station-list">
              {reached.map((s) => (
                <li key={s.name}>
                  <span className="station-disc" aria-hidden="true" />
                  <span className="station-name">{s.name}</span>
                  <span className="muted num">{s.minutes} min</span>
                  <button className="btn" style={{ minHeight: 32, padding: '0 10px', fontSize: 11 }} onClick={() => onRouteTo(s)}
                    aria-label={`Route to ${s.name}`}>
                    Route <ArrowRight size={13} strokeWidth={3} />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  )
}
