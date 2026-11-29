import {
  ArrowLeftRight, ArrowUp, ArrowUpLeft, ArrowUpRight, CornerUpLeft, CornerUpRight, Undo2, Redo2,
} from 'lucide-react'
import type { Maneuver, PresetName } from '../lib/types'

interface IconProps { size?: number; className?: string }

const svg = (size: number, children: React.ReactNode, className?: string) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2}
    strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" className={className}>
    {children}
  </svg>
)

/** Our own glyphs for how people get around, drawn to match the line icons. */
export function PresetIcon({ preset, size = 22, className }: IconProps & { preset: PresetName }) {
  switch (preset) {
    case 'manual_wheelchair':
      return svg(size, <>
        <circle cx="13" cy="4" r="2" />
        <path d="M12 7.5v5.5h5l2.5 5.5" />
        <path d="M12 10h4" />
        <path d="M8.5 10.6a5.5 5.5 0 1 0 7.2 7.1" />
      </>, className)
    case 'power_wheelchair':
      return svg(size, <>
        <circle cx="15" cy="4" r="2" />
        <path d="M14 7.5v5.5h5l2.5 5.5" />
        <path d="M14 10h4" />
        <path d="M10.5 10.6a5.5 5.5 0 1 0 7.2 7.1" />
        <path d="M1.5 9h3M1 12.5h2.5M1.5 16h2" />
      </>, className)
    case 'walker':
      return svg(size, <>
        <circle cx="10" cy="4" r="2" />
        <path d="M10 7.5 9 13.5" />
        <path d="m9 13.5-2.5 7M9 13.5l3 7" />
        <path d="M9.8 9.5 14.5 12" />
        <path d="M14.5 12 16 21" />
      </>, className)
    case 'stroller':
      return svg(size, <>
        <path d="M12 3.5a7 7 0 0 1 7 7h-7z" />
        <path d="M5 10.5h14a5 5 0 0 1-5 5h-4a5 5 0 0 1-5-5z" />
        <path d="M5 10.5 3.4 6H1.5" />
        <circle cx="8" cy="19" r="1.6" />
        <circle cx="16" cy="19" r="1.6" />
      </>, className)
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
