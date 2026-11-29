import {
  ArrowLeftRight, ArrowUp, ArrowUpLeft, ArrowUpRight, CornerUpLeft, CornerUpRight, Undo2, Redo2,
} from 'lucide-react'
import type { Maneuver, PresetName } from '../lib/types'

interface IconProps { size?: number; className?: string }

/**
 * Our own glyphs for how people get around, drawn to match the line icons. Each one moves the way that
 * person moves: wheels turn and arms push, a power chair hums along, a walker steps with the cane, a
 * stroller rolls and bounces. They move on hover, and play twice when picked. See .pi in styles.css.
 */
export function PresetIcon({ preset, size = 22, className, active }: IconProps & { preset: PresetName; active?: boolean }) {
  const cls = `pi pi-${preset} ${className ?? ''}`
  const svgProps = {
    width: size, height: size, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 2,
    strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const, 'aria-hidden': true, className: cls,
    'data-active': active ? 'true' : undefined,
  }
  switch (preset) {
    case 'manual_wheelchair':
      return (
        <svg {...svgProps}>
          <circle className="pi-head" cx="13" cy="4" r="2" />
          <path d="M12 7.5v5.5h5l2.5 5.5" />
          <path className="pi-arm" d="M12 10h4" />
          <path d="M8.5 10.6a5.5 5.5 0 1 0 7.2 7.1" />
          <path className="pi-spokes" d="M10.58 15.69V13.3M10.58 15.69l2.07 1.2M10.58 15.69l-2.07 1.2" strokeWidth={1.4} />
        </svg>
      )
    case 'power_wheelchair':
      return (
        <svg {...svgProps}>
          <circle className="pi-head" cx="15" cy="4" r="2" />
          <path d="M14 7.5v5.5h5l2.5 5.5" />
          <path d="M14 10h4" />
          <path d="M10.5 10.6a5.5 5.5 0 1 0 7.2 7.1" />
          <path className="pi-spokes" d="M12.58 15.69V13.3M12.58 15.69l2.07 1.2M12.58 15.69l-2.07 1.2" strokeWidth={1.4} />
          <path className="pi-speed" d="M1.5 9h3M1 12.5h2.5M1.5 16h2" />
        </svg>
      )
    case 'walker':
      return (
        <svg {...svgProps}>
          <circle className="pi-head" cx="10" cy="4" r="2" />
          <path className="pi-torso" d="M10 7.5 9 13.5" />
          <path className="pi-leg-a" d="m9 13.5-2.5 7" />
          <path className="pi-leg-b" d="M9 13.5l3 7" />
          <g className="pi-cane">
            <path d="M9.8 9.5 14.5 12" />
            <path d="M14.5 12 16 21" />
          </g>
        </svg>
      )
    case 'stroller':
      return (
        <svg {...svgProps}>
          <g className="pi-body">
            <path d="M12 3.5a7 7 0 0 1 7 7h-7z" />
            <path d="M5 10.5h14a5 5 0 0 1-5 5h-4a5 5 0 0 1-5-5z" />
            <path d="M5 10.5 3.4 6H1.5" />
          </g>
          <circle className="pi-wheel" cx="8" cy="19" r="1.7" strokeDasharray="2.4 1" />
          <circle className="pi-wheel" cx="16" cy="19" r="1.7" strokeDasharray="2.4 1" />
        </svg>
      )
  }
}

export function LetterPin({ letter, size = 30, big, filled = letter === 'B' }: {
  letter: 'A' | 'B'; size?: number; big?: boolean; filled?: boolean
}) {
  return (
    <span className={`pin ${filled ? 'b' : ''} ${big ? 'big' : ''}`}
      style={{ '--size': `${size}px` } as React.CSSProperties} aria-hidden="true">
      {letter}
    </span>
  )
}

export function ManeuverIcon({ maneuver, size = 15 }: { maneuver: Maneuver; size?: number }) {
  const p = { size, strokeWidth: 2.5, 'aria-hidden': true }
  switch (maneuver) {
    case 'slight_left': return <ArrowUpLeft {...p} />
    case 'slight_right': return <ArrowUpRight {...p} />
    case 'left': return <CornerUpLeft {...p} />
    case 'right': return <CornerUpRight {...p} />
    case 'sharp_left': return <Undo2 {...p} />
    case 'sharp_right': return <Redo2 {...p} />
    case 'cross': return <ArrowLeftRight {...p} />
    default: return <ArrowUp {...p} />
  }
}

export function Wordmark({ size = 24 }: { size?: number }) {
  return (
    <span className="wordmark" style={{ fontSize: size }} aria-label="Even">
      even<i />
    </span>
  )
}

export function CurbMarker({ kind }: { kind: 'unknown' | 'poor' | 'barrier' }) {
  return <span className={`curb-marker ${kind}`} aria-hidden="true">{kind === 'unknown' ? '?' : kind === 'poor' ? '!' : '×'}</span>
}
