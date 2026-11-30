import { useRef } from 'react'
import { RISO } from '../lib/riso'

export interface RingLabels {
  badge: string // the big number on the rim
  before?: string // along the rim, ending at the badge: "MAX ROLL"
  after?: string // along the rim, starting after the badge: "MIN · 860 M"
  opposite?: string // across the ring from the badge: "● 4 STATIONS · 60% OF PATHS"
}

export interface Knob {
  value: number
  min: number
  max: number
  metersPerUnit: number
  label: string // for screen readers: "Minutes of travel"
  onChange: (v: number) => void
  /** Live while dragging: the angle the badge should sit at, and the ring's size in meters. */
  onDrag: (drag: { angle: number; meters: number } | null) => void
}

/** Point on a circle, angle in degrees clockwise from the top. */
function polar(cx: number, cy: number, r: number, deg: number): [number, number] {
  const a = (deg * Math.PI) / 180
  return [cx + r * Math.sin(a), cy - r * Math.cos(a)]
}

const norm = (deg: number) => ((deg % 360) + 360) % 360

/**
 * An arc for text centered on `mid`, `span` degrees long. Text in the bottom half runs the other way
 * round, a little further out, so it always reads upright.
 */
function textArc(cx: number, cy: number, r: number, mid: number, span: number, size: number) {
  const flip = norm(mid) > 90 && norm(mid) < 270
  const rad = flip ? r + size * 0.78 : r
  const [from, to] = flip ? [mid + span / 2, mid - span / 2] : [mid - span / 2, mid + span / 2]
  const [x0, y0] = polar(cx, cy, rad, from)
  const [x1, y1] = polar(cx, cy, rad, to)
  return { d: `M${x0} ${y0}A${rad} ${rad} 0 ${span > 180 ? 1 : 0} ${flip ? 0 : 1} ${x1} ${y1}`, flip }
}

/** The orange band behind a label, so map lines don't run through the letters. */
function bandArc(cx: number, cy: number, r: number, mid: number, span: number) {
  const [x0, y0] = polar(cx, cy, r, mid - span / 2)
  const [x1, y1] = polar(cx, cy, r, mid + span / 2)
  return `M${x0} ${y0}A${r} ${r} 0 ${span > 180 ? 1 : 0} 1 ${x1} ${y1}`
}

/** The rim of the paper ring: an ink circle, a number badge you can turn, and labels set along the curve. */
export function Ring({ x, y, r, angle, labels, knob, meters }: {
  x: number; y: number; r: number
  angle: number // degrees clockwise from the top, where the badge sits
  labels: RingLabels
  knob: Knob | null
  meters: number
}) {
  const svg = useRef<SVGSVGElement>(null)
  const dragging = useRef(false)

  const size = Math.max(13, Math.min(21, 11 + r / 30)) // label type grows a little with the ring
  const badge = Math.max(19, Math.min(27, r / 8))
  const [bx, by] = polar(x, y, r, angle)
  const gap = badge + 9 // clear of the badge, in px along the rim
  const textR = r + 10 + size * 0.15
  const degFor = (px: number) => Math.min(150, ((px / textR) * 180) / Math.PI)
  const width = (s: string) => s.length * size * 0.66 + size * 0.4
  const gapDeg = degFor(gap)

  // read left to right as "MAX WALK (12) MIN · 960 M": on the bottom half, left is clockwise of the badge
  const side = norm(angle) > 90 && norm(angle) < 270 ? -1 : 1
  const labelsOn = [
    labels.before && { key: 'before', text: labels.before, mid: angle - side * (gapDeg + degFor(width(labels.before)) / 2), span: degFor(width(labels.before)) },
    labels.after && { key: 'after', text: labels.after, mid: angle + side * (gapDeg + degFor(width(labels.after)) / 2), span: degFor(width(labels.after)) },
    labels.opposite && r > 70 && { key: 'opp', text: labels.opposite, mid: angle + 180, span: degFor(width(labels.opposite) * 0.8), small: true },
  ].filter(Boolean) as { key: string; text: string; mid: number; span: number; small?: boolean }[]

  function fromPointer(e: React.PointerEvent) {
    if (!knob || !svg.current) return
    const box = svg.current.getBoundingClientRect()
    const dx = e.clientX - box.left - x, dy = e.clientY - box.top - y
    const d = Math.max(4, Math.hypot(dx, dy))
    const min = knob.min * knob.metersPerUnit, max = knob.max * knob.metersPerUnit
    const m = Math.max(min, Math.min(max, (d / r) * meters))
    const a = (Math.atan2(dx, -dy) * 180) / Math.PI
    knob.onDrag({ angle: a, meters: m })
    knob.onChange(Math.round(m / knob.metersPerUnit))
  }

  function end() {
    if (!dragging.current) return
    dragging.current = false
    knob?.onDrag(null)
  }

  function onKey(e: React.KeyboardEvent) {
    if (!knob) return
    const step = { ArrowUp: 1, ArrowRight: 1, ArrowDown: -1, ArrowLeft: -1, PageUp: 5, PageDown: -5 }[e.key]
    let v = knob.value
    if (step) v += step
    else if (e.key === 'Home') v = knob.min
    else if (e.key === 'End') v = knob.max
    else return
    e.preventDefault()
    knob.onChange(Math.max(knob.min, Math.min(knob.max, v)))
  }

  return (
    <svg ref={svg} className="ring" aria-hidden={!knob} width="100%" height="100%">
      <defs>
        {labelsOn.map((l) => (
          <path key={l.key} id={`ring-${l.key}`} d={textArc(x, y, textR, l.mid, l.span, l.small ? size * 0.75 : size).d} />
        ))}
      </defs>
      {/* clear bands, then the rim, then the words */}
      {labelsOn.map((l) => (
        <path key={l.key} d={bandArc(x, y, textR + (l.small ? size * 0.75 : size) * 0.38, l.mid, l.span + degFor(size))}
          className="ring-band" strokeWidth={(l.small ? size * 0.75 : size) * 1.7} style={{ stroke: "var(--ring-band, " + RISO.orange + ")" }} />
      ))}
      <circle cx={x} cy={y} r={r} className="ring-rim" />
      {labelsOn.map((l) => (
        <text key={l.key} className="ring-text" fontSize={l.small ? size * 0.75 : size}>
          <textPath href={`#ring-${l.key}`} startOffset="50%" textAnchor="middle">{l.text}</textPath>
        </text>
      ))}
      <g
        className={`ring-badge ${knob ? 'live' : ''}`}
        transform={`translate(${bx} ${by})`}
        tabIndex={knob ? 0 : -1}
        role={knob ? 'slider' : undefined}
        aria-label={knob?.label}
        aria-valuemin={knob?.min}
        aria-valuemax={knob?.max}
        aria-valuenow={knob?.value}
        aria-valuetext={knob ? `${knob.value} minutes` : undefined}
        onKeyDown={onKey}
        onPointerDown={(e) => {
          if (!knob) return
          dragging.current = true
          ;(e.currentTarget as Element).setPointerCapture(e.pointerId)
        }}
        onPointerMove={(e) => { if (dragging.current) fromPointer(e) }}
        onPointerUp={end}
        onPointerCancel={end}
      >
        <circle r={badge + 7} className="ring-badge-outer" />
        <circle r={badge + 3.5} className="ring-badge-gap" />
        <circle r={badge} className="ring-badge-disc" />
        <text className="ring-badge-text" fontSize={badge * 0.95} dy="0.35em" textAnchor="middle">{labels.badge}</text>
      </g>
    </svg>
  )
}
