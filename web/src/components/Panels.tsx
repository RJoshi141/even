import { ArrowUpDown, Check, Layers, List, Palette, RotateCcw, Scan, X } from 'lucide-react'
import { useState } from 'react'
import { LOOKS, PALETTES, type MapLook } from '../lib/pretty'
import { PRESET_COPY, PRESET_ORDER, PRESETS } from '../lib/presets'
import { distance, percent } from '../lib/format'
import type { InspectResponse, PresetName, Profile } from '../lib/types'
import { CurbMarker, LetterPin, PresetIcon } from './icons'
import { BackButton } from './Planner'

// ---------- from / to ----------

export function PlacesCard({ origin, destination, onEdit, onSwap, backTo, onBack }: {
  origin: string
  destination: string
  onEdit: (which: 'origin' | 'destination') => void
  onSwap: () => void
  backTo: { origin: string | null; destination: string | null }
  onBack: (which: 'origin' | 'destination') => void
}) {
  return (
    <div className="places brutal">
      <div className="places-rows">
        <div className="place-line">
          <button className="place-row" onClick={() => onEdit('origin')} aria-label={`From ${origin}. Search for a place`}>
            <LetterPin letter="A" size={20} /><span className="name">{origin}</span>
          </button>
          {backTo.origin && <BackButton to={backTo.origin} letter="A" onClick={() => onBack('origin')} />}
        </div>
        <div className="places-rule" />
        <div className="place-line">
          <button className="place-row" onClick={() => onEdit('destination')} aria-label={`To ${destination}. Search for a place`}>
            <LetterPin letter="B" size={20} /><span className="name">{destination}</span>
          </button>
          {backTo.destination && <BackButton to={backTo.destination} letter="B" onClick={() => onBack('destination')} />}
        </div>
      </div>
      <button className="swap-btn" onClick={onSwap} aria-label="Swap start and destination" title="Swap">
        <ArrowUpDown size={18} strokeWidth={2.5} />
      </button>
    </div>
  )
}

// ---------- how you get around ----------

/** Desktop: all four at once, so changing it is one click and the route redraws immediately. */
export function ProfileSegmented({ preset, onChange }: { preset: PresetName; onChange: (p: PresetName) => void }) {
  const p = PRESETS[preset]
  return (
    <div className="brutal">
      <div className="profile-seg" role="radiogroup" aria-label="How you get around">
        {PRESET_ORDER.map((name) => (
          <button key={name} className="preset-host" role="radio" aria-checked={name === preset} onClick={() => onChange(name)}
            title={PRESET_COPY[name].label} aria-label={`${PRESET_COPY[name].label}. ${PRESET_COPY[name].limits}`}>
            <PresetIcon preset={name} size={22} active={name === preset} />
            {PRESET_COPY[name].short}
          </button>
        ))}
      </div>
      <div className="profile-limits">
        <span className="num"><strong>↑ {p.max_uphill}%</strong> · <strong>↓ {p.max_downhill}%</strong> max</span>
        <span className="muted">{p.require_ramps ? 'No steps · ramps at every curb' : 'No steps · any curb'}</span>
      </div>
    </div>
  )
}

/** Mobile: a list that opens beside the map controls, like the iOS app. */
export function ProfilePanel({ preset, onChange, onSetUpAgain }: {
  preset: PresetName
  onChange: (p: PresetName) => void
  onSetUpAgain: () => void
}) {
  return (
    <div className="panel-list brutal">
      <span className="label">How you get around</span>
      <div role="radiogroup" aria-label="How you get around">
        {PRESET_ORDER.map((name) => (
          <button key={name} className="option preset-host" role="radio" aria-checked={name === preset} onClick={() => onChange(name)}
            aria-label={`${PRESET_COPY[name].label}. ${PRESET_COPY[name].limits}`}>
            <span className="ic"><PresetIcon preset={name} size={22} active={name === preset} /></span>
            <span style={{ flex: 1 }}>
              <span className="t" style={{ display: 'block' }}>{PRESET_COPY[name].label}</span>
              <span className="d">{PRESET_COPY[name].blurb}</span>
            </span>
            {name === preset && <Check size={16} strokeWidth={3} />}
          </button>
        ))}
      </div>
      <div style={{ height: 1, background: 'var(--hairline)', margin: '6px 0' }} />
      <button className="link-btn" style={{ textDecoration: 'none', display: 'flex', gap: 6, alignItems: 'center', padding: '4px 8px' }}
        onClick={onSetUpAgain}>
        <RotateCcw size={14} /> Set up again
      </button>
    </div>
  )
}

// ---------- legend ----------

export function Legend({ profile, mode = 'route', look = 'peach' }: { profile: Profile; mode?: 'route' | 'reach'; look?: MapLook }) {
  const reachInk = look !== 'riso' ? '#1D4ED8' : 'var(--riso-ink)'
  const limit = Math.min(profile.max_uphill, profile.max_downhill)
  const row = (sw: React.ReactNode, t: string, d: string) => (
    <div className="legend-row"><span className="sw">{sw}</span><span><span className="t" style={{ display: 'block' }}>{t}</span><span className="d">{d}</span></span></div>
  )
  const disc = (fill: string, stroke: string) => (
    <span style={{ width: 14, height: 14, borderRadius: '50%', background: fill, border: `2.5px solid ${stroke}` }} />
  )
  return (
    <div className="legend brutal" role="region" aria-label="Map legend">
      {mode === 'reach' ? <>
        <span className="label">Reach</span>
        {row(<span className="line-sw" style={{ background: reachInk, height: 4 }} />, 'You can get here', 'In the time, within your limits')}
        {row(<span style={{ width: 24, height: 4, background: `radial-gradient(circle, ${reachInk} 1.3px, transparent 1.5px) 0 50% / 5px 4px repeat-x` }} />, 'Ruled out', 'A hill, steps or no curb ramp')}
        {row(disc('var(--riso-ink)', 'var(--riso-paper)'), 'Station within reach', 'Click it in the list to route there')}
        {row(disc('var(--riso-paper)', 'var(--riso-ink)'), 'Station out of reach', 'Needs more time, or a detour')}
      </> : <>
        <span className="label">Slope</span>
        {row(<span className="line-sw" style={{ background: 'var(--easy)' }} />, 'Easy', 'Under 3%')}
        {row(<span className="line-sw" style={{ background: 'var(--moderate)' }} />, 'Moderate', `3 to ${limit}%`)}
        {row(<span className="line-sw over" style={{ background: 'var(--over)' }} />, 'Over your limit', `Over ${limit}%, avoided`)}
        <span className="label">Curbs</span>
        {row(<CurbMarker kind="unknown" />, 'Not surveyed', 'Curb status unknown')}
        {row(<CurbMarker kind="poor" />, 'Steep or worn ramp', 'Usable with care')}
        {row(<CurbMarker kind="barrier" />, 'No curb ramp', 'Not passable')}
        <span className="label">Map</span>
        {row(<LetterPin letter="A" size={20} />, 'Start', 'Drag it to move')}
        {row(<LetterPin letter="B" size={20} />, 'Destination', 'Drag it to move')}
        {row(<span style={{ width: 12, height: 12, background: 'var(--riso-ink)' }} />, 'Crossing', 'Each step is a stop on the line')}
        {row(<span style={{ width: 24, height: 8, borderRadius: 4, background: 'radial-gradient(circle, var(--ink) 1.4px, transparent 1.6px) 0 50% / 6px 6px repeat-x, var(--riso-paper)', border: '1px solid var(--hairline)' }} />, 'Gap', "Distance your limits can't cover")}
      </>}
    </div>
  )
}

// ---------- map buttons ----------

export function MapButtons({ legend, slope, onLegend, onSlope, onFit, profile, look, onLook }: {
  legend: boolean
  slope: boolean
  onLegend: () => void
  onSlope: () => void
  onFit: () => void
  look?: MapLook
  onLook?: (l: MapLook) => void
  profile?: { preset: PresetName; open: boolean; onToggle: () => void }
}) {
  const [picking, setPicking] = useState(false)
  return (
    <div className="control-stack brutal">
      {profile && (
        <button className="control preset-host" aria-expanded={profile.open} onClick={profile.onToggle}
          aria-label={`How you get around: ${PRESET_COPY[profile.preset].label}`} title="How you get around">
          <PresetIcon preset={profile.preset} size={22} />
        </button>
      )}
      <button className="control" aria-expanded={legend} onClick={onLegend} aria-label="Legend" title="Legend">
        <List size={20} />
      </button>
      <button className="control" aria-pressed={slope} onClick={onSlope} aria-label="Slope layer" title="Slope layer: every sidewalk by steepness">
        <Layers size={20} />
      </button>
      <button className="control" onClick={onFit} aria-label="Fit route on screen" title="Fit route on screen">
        <Scan size={20} />
      </button>
      {onLook && look && (
        <div className="look-host">
          <button className="control" onClick={() => setPicking(!picking)} aria-expanded={picking} aria-haspopup="true"
            aria-label={`Map style: ${lookName(look)}. Change`} title="Map style">
            <Palette size={20} />
          </button>
          {picking && (
            <div className="look-pick brutal" role="radiogroup" aria-label="Map style">
              <span className="label">Map style</span>
              {LOOKS.map((l) => (
                <button key={l} role="radio" aria-checked={l === look} className="look-row"
                  onClick={() => { onLook(l); setPicking(false) }}>
                  <LookSwatch look={l} />
                  <span>{lookName(l)}</span>
                </button>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  )
}

// ---------- tapped spot ----------

function titleOf(info: InspectResponse) {
  if (!info.found) return 'Open spot'
  if (info.name) return info.name
  switch (info.kind) {
    case 'crossing': return 'Crosswalk'
    case 'footway': return 'Path'
    case 'pedestrian': return 'Plaza'
    case 'steps': return 'Steps'
    case 'elevator': return 'Elevator'
    default: return 'Sidewalk'
  }
}

function curbText(info: InspectResponse) {
  if (info.ramp_issue) return 'Steep or worn'
  switch (info.curb) {
    case 'ramp': return 'Ramp'
    case 'flush': return 'Flush'
    case 'barrier': return 'No ramp'
    default: return 'Unverified'
  }
}

function dotColor(info: InspectResponse) {
  if (info.access !== 'both_ways') return 'var(--warning)'
  return (info.grade ?? 0) < 3 ? 'var(--easy)' : 'var(--moderate)'
}

export function InspectCard({ info, origin, destination, onStart, onGo, onClose }: {
  info: InspectResponse
  origin: string
  destination: string
  onStart: () => void
  onGo: () => void
  onClose: () => void
}) {
  const kindWord = info.found && info.name ? (info.kind === 'crossing' ? 'Crosswalk' : 'Sidewalk') : null
  return (
    <section className="inspect brutal" aria-label="Tapped spot" aria-live="polite">
      <div className="inspect-head">
        <div style={{ flex: 1, minWidth: 0 }}>
          {kindWord && <span className="label">{kindWord}</span>}
          <h2 className="shout">{titleOf(info)}</h2>
          <div className="inspect-verdict">
            {info.found ? <><span className="dot" style={{ width: 8, height: 8, background: dotColor(info) }} />{info.verdict}</>
              : 'No sidewalk data here. You can still start or end a route here.'}
          </div>
        </div>
        <button className="btn icon" onClick={onClose} aria-label="Close"><X size={15} strokeWidth={3} /></button>
      </div>
      {info.found && (
        <div className="facts">
          <div className="fact"><span className="label">Incline</span><strong className="num">{percent(info.grade ?? 0)}</strong></div>
          <div className="fact"><span className="label">Length</span><strong className="num">{distance(info.length_m ?? 0)}</strong></div>
          {info.kind === 'crossing'
            ? <div className="fact"><span className="label">Curb</span><strong>{curbText(info)}</strong></div>
            : info.surface && <div className="fact"><span className="label">Surface</span><strong style={{ textTransform: 'capitalize' }}>{info.surface.replaceAll('_', ' ')}</strong></div>}
        </div>
      )}
      <div className="pin-actions">
        <button className="pin-action" onClick={onStart}>
          <LetterPin letter="A" size={24} />
          <span><span className="t">Start here</span><span className="s">Instead of {origin}</span></span>
        </button>
        <button className="pin-action primary" onClick={onGo}>
          <LetterPin letter="B" size={24} filled={false} />
          <span><span className="t">Go here</span><span className="s">Instead of {destination}</span></span>
        </button>
      </div>
    </section>
  )
}

// ---------- map style swatches ----------

const lookName = (l: MapLook) => (l === 'riso' ? 'Riso orange' : PALETTES[l].name)

/** a little round map: the ground, three buildings and a street, in the style's own colours */
function LookSwatch({ look }: { look: MapLook }) {
  const p = look === 'riso'
    ? { bg: '#FF6A13', b: ['#FCFBF8', '#FCFBF8', '#FCFBF8'], street: '#FCFBF8', edge: '#15120F' }
    : { bg: PALETTES[look].bg, b: PALETTES[look].buildings, street: PALETTES[look].street, edge: PALETTES[look].edge }
  return (
    <svg width="34" height="34" viewBox="0 0 34 34" aria-hidden="true">
      <clipPath id={`sw-${look}`}><circle cx="17" cy="17" r="15" /></clipPath>
      <g clipPath={`url(#sw-${look})`}>
        <rect width="34" height="34" fill={p.bg} />
        <rect x="3" y="4" width="11" height="9" fill={p.b[0]} stroke={p.edge} strokeWidth="0.8" />
        <rect x="19" y="3" width="12" height="10" fill={p.b[1]} stroke={p.edge} strokeWidth="0.8" />
        <rect x="4" y="20" width="10" height="11" fill={p.b[2]} stroke={p.edge} strokeWidth="0.8" />
        <rect x="19" y="20" width="12" height="10" fill={p.b[0]} stroke={p.edge} strokeWidth="0.8" />
        <path d="M0 16.5h34M16.5 0v34" stroke={p.street} strokeWidth="3" />
      </g>
      <circle cx="17" cy="17" r="15" fill="none" stroke="#15120F" strokeWidth="2" />
    </svg>
  )
}
