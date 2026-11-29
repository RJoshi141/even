import { useRef } from 'react'

export interface RingLabels {
  badge: string // the big number on the rim
  before?: string // along the rim, ending at the badge: "MAX ROLL"
  after?: string // along the rim, starting after the badge: "MIN · 860 M"
  bottom?: string // along the bottom: "● 4 STATIONS · 15 MI OF SIDEWALK"
}

export interface Knob {
  value: number
  min: number
  max: number
  metersPerUnit: number
  label: string // for screen readers: "Minutes of travel"
  onChange: (v: number) => void
}


/** Point on a circle, angle in degrees clockwise from the top. */
function polar(cx: number, cy: number, r: number, deg: number): [number, number] {
  const a = (deg * Math.PI) / 180
  return [cx + r * Math.sin(a), cy - r * Math.cos(a)]
}

function arc(cx: number, cy: number, r: number, from: number, to: number) {
  const [x0, y0] = polar(cx, cy, r, from)
  const [x1, y1] = polar(cx, cy, r, to)
  const large = Math.abs(to - from) > 180 ? 1 : 0
  const sweep = to > from ? 1 : 0
  return `M${x0} ${y0}A${r} ${r} 0 ${large} ${sweep} ${x1} ${y1}`
}

/** The rim of the paper ring: an ink circle, a number badge, and labels set along the curve. */
export function Ring({ x, y, r, badgeAt: BADGE_AT, labels, knob, meters }: {
  x: number; y: number; r: number
  badgeAt: number // degrees clockwise from the top, where the badge sits on the rim
  labels: RingLabels
  knob: Knob | null
  meters: number
}) {
  const svg = useRef<SVGSVGElement>(null)
  const dragging = useRef(false)
  if (r < 24) return null

  const size = Math.max(12, Math.min(22, r / 12)) // label type scales with the ring
  const badge = Math.max(18, Math.min(28, r / 9))
  const [bx, by] = polar(x, y, r, BADGE_AT)
  const roomy = r > 150 // small rings keep only the badge and its unit
  const id = 'ring'

  function fromPointer(e: React.PointerEvent) {
    if (!knob || !svg.current) return
    const box = svg.current.getBoundingClientRect()
    const d = Math.hypot(e.clientX - box.left - x, e.clientY - box.top - y)
    const m = (d / r) * meters
    knob.onChange(Math.max(knob.min, Math.min(knob.max, Math.round(m / knob.metersPerUnit))))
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

  const text = { fontSize: size, className: 'ring-text' }
  return (
    <svg ref={svg} className="ring" aria-hidden={!knob} width="100%" height="100%">
      <defs>
        {/* text runs clockwise either side of the badge, kept off the bottom so it never turns upside down */}
        <path id={`${id}-before`} d={arc(x, y, r + 10, Math.max(BADGE_AT - 150, -125), BADGE_AT - 13)} />
        <path id={`${id}-after`} d={arc(x, y, r + 10, BADGE_AT + 13, Math.min(BADGE_AT + 120, 125))} />
        <path id={`${id}-bottom`} d={arc(x, y, r + 10 + size * 0.78, 262, 130)} />
      </defs>
      <circle cx={x} cy={y} r={r} className="ring-rim" />
      {labels.before && roomy && (
        <text {...text}><textPath href={`#${id}-before`} startOffset="100%" textAnchor="end">{labels.before}</textPath></text>
      )}
      {labels.after && (
        <text {...text}><textPath href={`#${id}-after`} startOffset="0%">{labels.after}</textPath></text>
      )}
      {labels.bottom && roomy && (
        <text {...text} fontSize={size * 0.72}><textPath href={`#${id}-bottom`} startOffset="50%" textAnchor="middle">{labels.bottom}</textPath></text>
      )}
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
        onPointerDown={(e) => { if (!knob) return; dragging.current = true; (e.target as Element).setPointerCapture(e.pointerId) }}
        onPointerMove={(e) => { if (dragging.current) fromPointer(e) }}
        onPointerUp={() => { dragging.current = false }}
        onPointerCancel={() => { dragging.current = false }}
      >
        <circle r={badge + 7} className="ring-badge-outer" />
        <circle r={badge + 3.5} className="ring-badge-gap" />
        <circle r={badge} className="ring-badge-disc" />
        <text className="ring-badge-text" fontSize={badge * 0.95} dy="0.35em" textAnchor="middle">{labels.badge}</text>
      </g>
    </svg>
  )
}
