import { useMemo, useState } from 'react'
import { distance, percent } from '../lib/format'
import { distM } from '../lib/routing'
import type { Coord, Profile, Route, Segment } from '../lib/types'

const COLORS = { easy: 'var(--easy)', moderate: 'var(--moderate)', over: 'var(--over)' }
const W = 1000, H = 110

/** Where along the route a distance lands, so the map can follow the chart. */
export function pointAlong(segments: Segment[], d: number): { coord: Coord; seg: Segment } | null {
  let left = d
  for (const seg of segments) {
    if (left <= seg.length_m || seg === segments[segments.length - 1]) {
      const c = seg.coordinates
      const legs = c.slice(1).map((p, i) => distM(c[i], p))
      const total = legs.reduce((a, b) => a + b, 0) || 1
      let want = (Math.min(left, seg.length_m) / Math.max(seg.length_m, 1e-6)) * total
      for (let i = 0; i < legs.length; i++) {
        if (want <= legs[i] || i === legs.length - 1) {
          const t = legs[i] ? Math.min(1, want / legs[i]) : 0
          return { seg, coord: [c[i][0] + (c[i + 1][0] - c[i][0]) * t, c[i][1] + (c[i + 1][1] - c[i][1]) * t] }
        }
        want -= legs[i]
      }
      return { seg, coord: c[c.length - 1] }
    }
    left -= seg.length_m
  }
  return null
}

/** Grade along the route as bars, with dashed lines at the user's limits. Hover to find it on the map. */
export function SlopeChart({ route, profile, onHover }: {
  route: Route
  profile: Profile
  onHover?: (c: Coord | null) => void
}) {
  const [readout, setReadout] = useState<string | null>(null)
  const [cursor, setCursor] = useState<number | null>(null)

  const total = Math.max(route.segments.reduce((a, s) => a + s.length_m, 0), 1)
  const grades = route.segments.map((s) => s.grade)
  // scale to the limits and the route's steepest point, with headroom, so the bars fill the chart
  const top = Math.min(16, Math.max(profile.max_uphill, Math.max(0, ...grades)) + 2)
  const bottom = Math.min(16, Math.max(profile.max_downhill, -Math.min(0, ...grades)) + 2)
  const y = (g: number) => ((top - Math.max(-bottom, Math.min(top, g))) / (top + bottom)) * H

  const bars = useMemo(() => {
    let x = 0
    return route.segments.map((s, i) => {
      const x0 = (x / total) * W
      x += s.length_m
      // clamp so one extreme stretch doesn't flatten everything else
      const g = Math.max(-16, Math.min(16, s.grade))
      return { key: i, x: x0, w: Math.max((s.length_m / total) * W, 1.5), y: Math.min(y(0), y(g)), h: Math.abs(y(g) - y(0)), color: COLORS[s.slope] }
    })
  }, [route, top, bottom])

  const over = route.segments.filter((s) => s.slope === 'over').reduce((a, s) => a + s.length_m, 0)
  const spoken = over === 0 ? 'Stays within your limits the whole way'
    : `${Math.round((over / total) * 100)} percent of the way is over your limits`

  function move(e: React.PointerEvent<SVGSVGElement>) {
    const box = e.currentTarget.getBoundingClientRect()
    const f = Math.max(0, Math.min(1, (e.clientX - box.left) / box.width))
    const hit = pointAlong(route.segments, f * total)
    setCursor(f * W)
    if (!hit) return
    const g = hit.seg.grade
    const how = Math.abs(g) < 2 ? 'flat' : `${percent(Math.abs(g))} ${g > 0 ? 'up' : 'down'}`
    setReadout(`${distance(f * total)} in · ${how}`)
    onHover?.(hit.coord)
  }

  function leave() {
    setCursor(null)
    setReadout(null)
    onHover?.(null)
  }

  return (
    <div>
      <svg className="chart" viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" role="img"
        aria-label={`Slope along the route. ${spoken}`} onPointerMove={move} onPointerLeave={leave}>
        <line className="chart-zero" x1={0} x2={W} y1={y(0)} y2={y(0)} stroke="rgb(0 0 0 / 0.2)" strokeWidth={1} vectorEffect="non-scaling-stroke" />
        {bars.map((b) => <rect key={b.key} x={b.x} y={b.y} width={b.w} height={Math.max(b.h, 1)} fill={b.color} />)}
        {[profile.max_uphill, -profile.max_downhill].map((g) => (
          <line key={g} className="chart-limit" x1={0} x2={W} y1={y(g)} y2={y(g)} stroke="var(--muted)" strokeWidth={1}
            strokeDasharray="3 3" vectorEffect="non-scaling-stroke" />
        ))}
        {cursor !== null && (
          <line x1={cursor} x2={cursor} y1={0} y2={H} stroke="var(--brand)" strokeWidth={2} vectorEffect="non-scaling-stroke" />
        )}
      </svg>
      <div className="chart-readout" aria-live="polite">{readout ?? ' '}</div>
    </div>
  )
}
