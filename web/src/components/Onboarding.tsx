import { ArrowLeft, ArrowRight, LocateFixed, MapPin } from 'lucide-react'
import { useEffect, useState } from 'react'
import { PRESET_COPY, PRESET_ORDER, PRESETS } from '../lib/presets'
import { COVERAGE, inCoverage } from '../lib/places'
import type { Point, PresetName } from '../lib/types'
import { CurbMarker, LetterPin, PresetIcon, Wordmark } from './icons'

type Mode = 'route' | 'reach'

const STEPS = ['Welcome', 'What it checks', 'You', 'Two ways', 'Start'] as const
type Page = 0 | 1 | 2 | 3 | 4

/**
 * First visit. Five short pages that tell you everything before you touch the map:
 * what Even is, what it checks and where the data comes from, how you get around,
 * the two ways to plan, and where you start. Skippable from anywhere.
 */
export function Onboarding({ initial, onFinish }: {
  initial: PresetName
  onFinish: (preset: PresetName, start: Point | null, mode: Mode) => void
}) {
  const [page, setPage] = useState<Page>(0)
  const [choice, setChoice] = useState<PresetName>(initial)
  const [mode, setMode] = useState<Mode>('route')
  const [asking, setAsking] = useState(false)
  const [note, setNote] = useState<string | null>(null)

  const go = (p: number) => setPage(Math.max(0, Math.min(4, p)) as Page)
  const finish = (start: Point | null) => onFinish(choice, start, mode)

  // arrow keys page through
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'ArrowRight') go(page + 1)
      else if (e.key === 'ArrowLeft') go(page - 1)
    }
    addEventListener('keydown', onKey)
    return () => removeEventListener('keydown', onKey)
  })

  function askLocation() {
    if (!navigator.geolocation) { finish(null); return }
    setAsking(true)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const pt = { lat: pos.coords.latitude, lon: pos.coords.longitude }
        if (inCoverage(pt)) { finish(pt); return }
        // outside the data: say so, then carry on from the sample start
        setAsking(false)
        setNote(`You're outside the area Even covers so far (${COVERAGE.description}), so you'll start at Civic Center. You can change it anytime.`)
      },
      () => finish(null),
      { timeout: 10000, maximumAge: 60000 },
    )
  }

  const next = (label: string) => (
    <button className="btn primary big" onClick={() => go(page + 1)}>{label} <ArrowRight size={18} strokeWidth={3} /></button>
  )

  const l = PRESETS[choice]
  return (
    <div className="intro grid-paper">
      <div className="intro-inner">
        <header className="intro-bar">
          <Wordmark size={26} />
          <nav className="ob-steps" aria-label="Onboarding steps">
            {STEPS.map((s, i) => (
              <button key={s} className={i === page ? 'on' : i < page ? 'done' : ''} onClick={() => go(i)}
                aria-current={i === page ? 'step' : undefined} disabled={i > page}>
                <span className="num">{String(i + 1).padStart(2, '0')}</span>{s}
              </button>
            ))}
          </nav>
          <button className="link-btn" onClick={() => finish(null)}>Skip to the map</button>
        </header>

        {page === 0 && (
          <main className="intro-main" key="welcome">
            <div>
              <h1 className="headline reveal">
                <span className="outline">DIRECTIONS</span><br />
                <span className="outline">THAT KNOW</span><br />
                <span className="blue">THE HILLS.</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.1s' }}>
                Regular map apps send everyone the same way. In San Francisco that can mean a 15% hill, a corner
                with no curb ramp, or stairs in the middle of the route. Even plans step-free routes around all of
                that, for how <em>you</em> get around, and shows you why.
              </p>
              <div className="ob-facts reveal" style={{ animationDelay: '0.2s' }}>
                <div><strong>Every</strong><span>sidewalk measured for slope, both ways</span></div>
                <div><strong>77%</strong><span>of crossings checked for curb ramps</span></div>
                <div><strong>0</strong><span>accounts. It runs in your browser</span></div>
              </div>
            </div>
            <RouteArt />
            <div className="intro-actions reveal" style={{ animationDelay: '0.3s' }}>
              {next('Get started')}
              <span className="ob-hint">Takes a minute · or use ← → keys</span>
            </div>
          </main>
        )}

        {page === 1 && (
          <main className="intro-main" key="checks">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">WHAT EVEN</span><br /><span className="blue">CHECKS.</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.08s' }}>
                Three things decide whether a block works for you. Even checks all three on every route, using open
                city data, and marks anything it isn't sure about.
              </p>
              <div className="ob-legend reveal" style={{ animationDelay: '0.16s' }} aria-label="How slope is colored">
                <span><i style={{ background: 'var(--easy)' }} />Easy, under 3%</span>
                <span><i style={{ background: 'var(--moderate)' }} />Moderate</span>
                <span><i className="over" />Over your limit</span>
              </div>
            </div>
            <div className="ob-cards">
              <article className="ob-card brutal reveal" style={{ animationDelay: '0.1s' }}>
                <div className="ob-card-art" aria-hidden="true">
                  <svg viewBox="0 0 120 44" width="120" height="44">
                    {[[0, 6, 'easy'], [14, 10, 'easy'], [28, 18, 'moderate'], [42, 26, 'moderate'], [56, 36, 'over'], [70, 22, 'moderate'], [84, 8, 'easy'], [98, 4, 'easy']].map(([x, h, c]) => (
                      <rect key={x} x={Number(x) + 2} y={40 - Number(h)} width="12" height={h} fill={`var(--${c})`} />
                    ))}
                    <line x1="0" x2="120" y1="14" y2="14" stroke="var(--muted)" strokeDasharray="3 3" />
                  </svg>
                </div>
                <span className="ob-num">01</span>
                <h2>Slope</h2>
                <p>Every sidewalk is cut into short runs and measured with USGS elevation data. Uphill and downhill are scored separately, because they're not the same effort.</p>
              </article>
              <article className="ob-card brutal reveal" style={{ animationDelay: '0.18s' }}>
                <div className="ob-card-art" aria-hidden="true" style={{ gap: 8 }}>
                  <CurbMarker kind="poor" /><CurbMarker kind="unknown" /><CurbMarker kind="barrier" />
                </div>
                <span className="ob-num">02</span>
                <h2>Curb ramps</h2>
                <p>San Francisco's own curb ramp survey is matched to both ends of every crosswalk. Steep or worn ramps get a <b>!</b>, unsurveyed corners a <b>?</b>, and missing ramps an <b>×</b>.</p>
              </article>
              <article className="ob-card brutal reveal" style={{ animationDelay: '0.26s' }}>
                <div className="ob-card-art" aria-hidden="true">
                  <svg viewBox="0 0 60 40" width="60" height="40" fill="none" stroke="var(--ink)" strokeWidth="3" strokeLinejoin="round">
                    <path d="M6 34h12v-9h12v-9h12V7h12" />
                    <path d="M6 6l48 30" stroke="var(--warning)" />
                  </svg>
                </div>
                <span className="ob-num">03</span>
                <h2>Steps</h2>
                <p>Stairs and steps from OpenStreetMap are left out of every route. If nothing fits the whole way, Even gets you as close as it can and tells you how far is left.</p>
              </article>
            </div>
            <div className="intro-actions reveal" style={{ animationDelay: '0.24s' }}>{next('Continue')}</div>
          </main>
        )}

        {page === 2 && (
          <main className="intro-main" key="profile">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">HOW DO YOU</span><br /><span className="blue">GET AROUND?</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.08s' }}>
                Each choice sets your limits: how steep you can go up, how steep you can go down, and whether every
                corner needs a ramp. You can change it anytime.
              </p>
              <div className="limits-card brutal reveal" style={{ marginTop: 28, maxWidth: 520, animationDelay: '0.3s' }}
                aria-live="polite">
                <span className="ob-limits-icon preset-host"><PresetIcon preset={choice} size={40} active /></span>
                <div>
                  <span className="shout" style={{ fontSize: 11 }}>Your limits</span>
                  <div className="big num"><span>↑{l.max_uphill}%</span><span>↓{l.max_downhill}%</span></div>
                  <p className="ob-limits-text">
                    Even won't send you up anything steeper than {l.max_uphill}% or down anything steeper
                    than {l.max_downhill}%. No steps{l.require_ramps ? ', and a ramp at every curb.' : '. Curbs without ramps are fine.'}
                  </p>
                </div>
              </div>
            </div>
            <div className="profiles" role="radiogroup" aria-label="How you get around">
              {PRESET_ORDER.map((name, i) => (
                <button key={name} className="profile-card preset-host reveal" style={{ animationDelay: `${0.12 + i * 0.05}s` }}
                  role="radio" aria-checked={choice === name} onClick={() => setChoice(name)}
                  aria-label={`${PRESET_COPY[name].label}. ${PRESET_COPY[name].limits}`}>
                  <span className="ic"><PresetIcon preset={name} size={24} active={choice === name} /></span>
                  <span style={{ flex: 1 }}>
                    <span className="t shout" style={{ display: 'block' }}>{PRESET_COPY[name].label}</span>
                    <span className="d">{PRESET_COPY[name].blurb}</span>
                  </span>
                  <span className="ob-chip num">↑{PRESETS[name].max_uphill} ↓{PRESETS[name].max_downhill}</span>
                </button>
              ))}
            </div>
            <div className="intro-actions reveal" style={{ animationDelay: '0.36s' }}>{next('Continue')}</div>
          </main>
        )}

        {page === 3 && (
          <main className="intro-main" key="modes">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">TWO WAYS</span><br /><span className="blue">TO PLAN.</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.08s' }}>
                Pick one to start with. You can switch between them anytime from the tabs at the top of the plan.
              </p>
              <ul className="ob-tips reveal" style={{ animationDelay: '0.16s' }}>
                <li><LetterPin letter="A" size={20} /><span><b>Drag A or B</b> on the map and the route redraws as you move.</span></li>
                <li><MapPin size={18} strokeWidth={2.5} /><span><b>Click any sidewalk</b> to see its slope, surface and curbs.</span></li>
                <li><span className="ob-dial">10</span><span><b>Turn the number on the ring</b> to change the time in Reach.</span></li>
                <li><kbd>[</kbd><span><b>Hide the plan</b> for a full-width map.</span></li>
              </ul>
            </div>
            <div className="ob-modes" role="radiogroup" aria-label="Start with">
              <button className="ob-mode brutal reveal" role="radio" aria-checked={mode === 'route'} onClick={() => setMode('route')}
                style={{ animationDelay: '0.1s' }}>
                <RingArt mode="route" />
                <span>
                  <span className="ob-mode-t">Route A to B</span>
                  <span className="ob-mode-d">The gentlest way between two places, with every hill, curb and step on the way, and why Even chose it.</span>
                </span>
              </button>
              <button className="ob-mode brutal reveal" role="radio" aria-checked={mode === 'reach'} onClick={() => setMode('reach')}
                style={{ animationDelay: '0.18s' }}>
                <RingArt mode="reach" />
                <span>
                  <span className="ob-mode-t">Reach from A</span>
                  <span className="ob-mode-d">Everywhere you can get to in a few minutes within your limits, and which BART and Muni stations are in reach.</span>
                </span>
              </button>
            </div>
            <div className="intro-actions reveal" style={{ animationDelay: '0.24s' }}>{next('Continue')}</div>
          </main>
        )}

        {page === 4 && (
          <main className="intro-main" key="location">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">START FROM</span><br /><span className="blue">WHERE YOU ARE?</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.1s' }}>
                Even can use your location as point A, so you only choose where you're going. It's used in your
                browser to plan the route and never leaves it.
              </p>
              <p className="ob-coverage reveal" style={{ animationDelay: '0.16s' }}>
                <b>Covered for now:</b> {COVERAGE.description}, San Francisco. Outside that, you'll start at Civic Center.
              </p>
              {note && <p className="brutal" role="status" style={{ padding: 14, marginTop: 20, maxWidth: 520 }}>{note}</p>}
            </div>
            <div className="art reveal" style={{ animationDelay: '0.2s' }}>
              <div className="art-card brutal" style={{ transform: 'rotate(1.5deg)', display: 'grid', placeItems: 'center' }}>
                <StreetGrid />
                <span className="pulse" aria-hidden="true" />
                <span style={{ position: 'relative' }}><LetterPin letter="A" size={46} big /></span>
              </div>
            </div>
            <div className="intro-actions reveal" style={{ animationDelay: '0.24s' }}>
              {note ? (
                <button className="btn primary big" onClick={() => finish(null)}>Open the map <ArrowRight size={18} strokeWidth={3} /></button>
              ) : (
                <>
                  <button className="btn primary big" onClick={askLocation} disabled={asking}>
                    {asking ? 'Asking…' : 'Use my location'} <LocateFixed size={18} strokeWidth={3} />
                  </button>
                  <button className="btn big" onClick={() => finish(null)}>Start at Civic Center</button>
                </>
              )}
            </div>
          </main>
        )}

        {page > 0 && (
          <footer className="ob-back">
            <button className="btn icon" style={{ width: 40, minHeight: 40 }} onClick={() => go(page - 1)} aria-label="Back">
              <ArrowLeft size={17} strokeWidth={3} />
            </button>
            <span className="muted num">{page + 1} of {STEPS.length}</span>
          </footer>
        )}
      </div>
    </div>
  )
}

/** A few blocks printed like the map: orange ground, paper streets, a halftone park. */
function StreetGrid() {
  return (
    <svg aria-hidden="true" style={{ position: 'absolute', inset: 0, width: '100%', height: '100%' }} preserveAspectRatio="none" viewBox="0 0 100 100">
      <defs>
        <pattern id="art-dots" width="2.2" height="2.2" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
          <circle cx="1.1" cy="1.1" r="0.45" fill="var(--riso-paper)" />
        </pattern>
      </defs>
      <rect width="100" height="100" fill="var(--riso)" />
      <rect x="61" y="52" width="18" height="22" fill="url(#art-dots)" />
      {[20, 40, 60, 80].map((x) => <line key={`x${x}`} x1={x} x2={x} y1={0} y2={100} stroke="var(--riso-paper)" strokeWidth={2.4} />)}
      {[25, 50, 75].map((y) => <line key={`y${y}`} x1={0} x2={100} y1={y} y2={y} stroke="var(--riso-paper)" strokeWidth={3} />)}
    </svg>
  )
}

/** The two modes in miniature: the paper ring around a route, or the dial ring of reach. */
function RingArt({ mode }: { mode: Mode }) {
  const id = `ring-${mode}`
  const grid = (color: string, w: number) => (
    <>
      {[16, 32, 48, 64, 80].map((x) => <line key={`x${x}`} x1={x} x2={x} y1={0} y2={96} stroke={color} strokeWidth={w} />)}
      {[18, 36, 54, 72].map((y) => <line key={`y${y}`} x1={0} x2={96} y1={y} y2={y} stroke={color} strokeWidth={w} />)}
    </>
  )
  return (
    <svg className="ob-ring" viewBox="0 0 96 96" width="96" height="96" aria-hidden="true">
      <defs><clipPath id={id}><circle cx="48" cy="48" r="32" /></clipPath></defs>
      <rect width="96" height="96" fill="var(--riso)" />
      {grid('var(--riso-paper)', 2.5)}
      <g clipPath={`url(#${id})`}>
        <rect width="96" height="96" fill="var(--riso-paper)" />
        {grid('var(--riso)', 1.2)}
        {mode === 'route' ? (
          <>
            <path d="M26 58H48V36H66" fill="none" stroke="var(--riso-ink)" strokeWidth="6" strokeLinejoin="round" strokeLinecap="round" />
            <path d="M26 58H48V36H66" fill="none" stroke="var(--easy)" strokeWidth="3" strokeLinejoin="round" strokeLinecap="round" />
            <circle cx="48" cy="58" r="2.4" fill="var(--riso-ink)" stroke="var(--riso-paper)" />
          </>
        ) : (
          <>
            <path d="M48 20V76M20 48H76M32 26v44M64 26v44M26 32h44M26 64h44" stroke="var(--riso-ink)" strokeWidth="1.8" />
            <path d="M64 26v44" stroke="var(--riso-paper)" strokeWidth="2" strokeDasharray="1 3" />
          </>
        )}
      </g>
      <circle cx="48" cy="48" r="32" fill="none" stroke="var(--riso-ink)" strokeWidth="2.5" />
      {mode === 'route' ? (
        <>
          <circle cx="26" cy="58" r="5" fill="#fff" stroke="var(--riso-ink)" strokeWidth="1.5" />
          <circle cx="66" cy="36" r="5" fill="var(--brand)" stroke="var(--riso-ink)" strokeWidth="1.5" />
        </>
      ) : <circle cx="48" cy="48" r="5" fill="#fff" stroke="var(--riso-ink)" strokeWidth="1.5" />}
      <g transform="translate(70 26)">
        <circle r="10" fill="var(--riso-ink)" />
        <circle r="8" fill="none" stroke="var(--riso-paper)" strokeWidth="1.2" />
        <text textAnchor="middle" dy="3.4" fontSize="9" fontWeight="800" fill="var(--riso-paper)" fontFamily="Anybody, var(--font)">{mode === 'route' ? '12' : '10'}</text>
      </g>
    </svg>
  )
}

/**
 * The welcome picture: one clean plate, the way the app looks. An orange map, the paper ring, a hill
 * the straight line runs over, and the Even route drawing itself around it. The badge lands last.
 */
function RouteArt() {
  const ring = (r: number, from: number, to: number) => {
    const p = (deg: number) => {
      const a = (deg * Math.PI) / 180
      return `${200 + r * Math.sin(a)} ${200 - r * Math.cos(a)}`
    }
    return `M${p(from)}A${r} ${r} 0 0 ${to > from ? 1 : 0} ${p(to)}`
  }
  return (
    <div className="art welcome-art reveal" style={{ animationDelay: '0.2s' }} aria-hidden="true">
      <svg viewBox="0 0 400 400" className="wa">
        <defs>
          <clipPath id="wa-in"><circle cx="200" cy="200" r="138" /></clipPath>
          <pattern id="wa-dots" width="5" height="5" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
            <circle cx="2.5" cy="2.5" r="1" fill="var(--riso-paper)" />
          </pattern>
          <path id="wa-top" d={ring(150, -125, -59)} />
          <path id="wa-right" d={ring(150, -31, 62)} />
          <path id="wa-band-a" d={ring(156, -114, -64)} />
          <path id="wa-band-b" d={ring(156, -27, 58)} />
        </defs>

        {/* the orange plate: paper streets, a halftone park */}
        <rect width="400" height="400" fill="var(--riso)" />
        <rect x="292" y="292" width="74" height="74" fill="url(#wa-dots)" />
        <g stroke="var(--riso-paper)" strokeWidth="5">
          {[54, 128, 200, 272, 346].map((v) => <line key={`v${v}`} x1={v} x2={v} y1="0" y2="400" />)}
          {[54, 128, 200, 272, 346].map((v) => <line key={`h${v}`} y1={v} y2={v} x1="0" x2="400" />)}
        </g>

        {/* the paper plate inside the ring: orange streets, a hill drawn as contours */}
        <g clipPath="url(#wa-in)" className="wa-paper">
          <rect width="400" height="400" fill="var(--riso-paper)" />
          <g stroke="var(--riso)" strokeWidth="1.6">
            {[54, 128, 200, 272, 346].map((v) => <line key={`v${v}`} x1={v} x2={v} y1="0" y2="400" />)}
            {[54, 128, 200, 272, 346].map((v) => <line key={`h${v}`} y1={v} y2={v} x1="0" x2="400" />)}
          </g>
          <g fill="none" stroke="var(--riso-ink)" strokeWidth="1.4" opacity="0.7">
            <ellipse cx="200" cy="200" rx="56" ry="42" />
            <ellipse cx="200" cy="200" rx="36" ry="26" />
            <ellipse cx="200" cy="200" rx="16" ry="11" />
          </g>
          <text x="200" y="149" textAnchor="middle" className="wa-tag">18% HILL</text>
          {/* the obvious way: straight over the top */}
          <line className="art-shortcut" x1="128" y1="272" x2="272" y2="128" stroke="var(--riso-ink)" strokeWidth="3" strokeDasharray="1 8" strokeLinecap="round" />
          {/* the Even way: around the hill, on the flat */}
          <path className="art-route" d="M128 272H272V128" fill="none" stroke="var(--riso-ink)" strokeWidth="15" strokeLinecap="round" strokeLinejoin="round" pathLength={1} />
          <path className="art-route" d="M128 272H272V128" fill="none" stroke="var(--easy)" strokeWidth="9" strokeLinecap="round" strokeLinejoin="round" pathLength={1} />
          <rect className="wa-stop" x="194" y="266" width="12" height="12" fill="var(--riso-ink)" />
          <circle className="wa-stop" cx="272" cy="272" r="6" fill="var(--riso-ink)" stroke="var(--riso-paper)" strokeWidth="2.5" />
          <rect className="wa-stop" x="266" y="194" width="12" height="12" fill="var(--riso-ink)" />
        </g>

        <circle cx="200" cy="200" r="138" fill="none" stroke="var(--riso-ink)" strokeWidth="4" className="wa-rim" />

        {/* words on the rim, with a clear band behind them */}
        <g className="wa-words">
          <use href="#wa-band-a" stroke="var(--riso)" strokeWidth="21" fill="none" />
          <use href="#wa-band-b" stroke="var(--riso)" strokeWidth="21" fill="none" />
          <text className="wa-rim-text"><textPath href="#wa-top" startOffset="50%" textAnchor="middle">FITS YOU</textPath></text>
          <text className="wa-rim-text"><textPath href="#wa-right" startOffset="50%" textAnchor="middle">MIN · 0.4 MI</textPath></text>
        </g>

        {/* A and B */}
        <g className="wa-pin" style={{ animationDelay: '0.35s' }}>
          <circle cx="131" cy="275" r="15" fill="var(--riso-ink)" />
          <circle cx="128" cy="272" r="15" fill="#fff" stroke="var(--riso-ink)" strokeWidth="2.5" />
          <text x="128" y="278" textAnchor="middle" className="wa-letter">A</text>
        </g>
        <g className="wa-pin" style={{ animationDelay: '0.45s' }}>
          <circle cx="275" cy="131" r="15" fill="var(--riso-ink)" />
          <circle cx="272" cy="128" r="15" fill="var(--brand)" stroke="var(--riso-ink)" strokeWidth="2.5" />
          <text x="272" y="134" textAnchor="middle" className="wa-letter" fill="#fff">B</text>
        </g>

        {/* the badge lands once the route has drawn */}
        <g className="wa-badge" transform="translate(102 102)">
          <circle r="31" fill="var(--riso-ink)" />
          <circle r="26.5" fill="var(--riso-paper)" />
          <circle r="23.5" fill="var(--riso-ink)" />
          <text textAnchor="middle" dy="8" className="wa-badge-num">12</text>
        </g>
      </svg>
    </div>
  )
}
