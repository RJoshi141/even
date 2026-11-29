import { ArrowLeft, ArrowRight, ArrowUpRight, LocateFixed, Mountain } from 'lucide-react'
import { useState } from 'react'
import { PRESET_COPY, PRESET_ORDER, PRESETS } from '../lib/presets'
import { COVERAGE, inCoverage } from '../lib/places'
import type { Point, PresetName } from '../lib/types'
import { LetterPin, PresetIcon, Wordmark } from './icons'

type Page = 0 | 1 | 2

/** First visit, three questions: what Even is, how you get around, where you start. */
export function Onboarding({ initial, onFinish }: {
  initial: PresetName
  onFinish: (preset: PresetName, start: Point | null) => void
}) {
  const [page, setPage] = useState<Page>(0)
  const [choice, setChoice] = useState<PresetName>(initial)
  const [asking, setAsking] = useState(false)
  const [note, setNote] = useState<string | null>(null)

  function askLocation() {
    if (!navigator.geolocation) { onFinish(choice, null); return }
    setAsking(true)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const pt = { lat: pos.coords.latitude, lon: pos.coords.longitude }
        if (inCoverage(pt)) { onFinish(choice, pt); return }
        // outside the data: say so, then carry on from the sample start
        setAsking(false)
        setNote(`You're outside the area Even covers so far (${COVERAGE.description}), so routes will start at Civic Center. You can change it anytime.`)
      },
      () => onFinish(choice, null),
      { timeout: 10000, maximumAge: 60000 },
    )
  }

  const l = PRESETS[choice]
  return (
    <div className="intro grid-paper">
      <div className="intro-inner">
        <div className="intro-bar">
          {page === 0 ? <Wordmark size={26} /> : (
            <button className="btn icon" style={{ width: 40, minHeight: 40 }} onClick={() => setPage((page - 1) as Page)} aria-label="Back">
              <ArrowLeft size={17} strokeWidth={3} />
            </button>
          )}
          <div className="progress" role="img" aria-label={`Step ${page + 1} of 3`}>
            {[0, 1, 2].map((i) => <i key={i} className={i === page ? 'on' : i < page ? 'done' : ''} />)}
          </div>
        </div>

        {page === 0 && (
          <main className="intro-main" key="welcome">
            <div>
              <h1 className="headline reveal">
                <span className="outline">DIRECTIONS</span><br />
                <span className="outline">THAT KNOW</span><br />
                <span className="blue">THE HILLS.</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.1s' }}>
                Step-free routes around steep blocks, missing curb ramps and stairs, planned for how you get around.
                Covering {COVERAGE.description} in San Francisco.
              </p>
              <div className="chips-row reveal" style={{ animationDelay: '0.2s' }}>
                <span className="tilt-chip brutal shout" style={{ transform: 'rotate(-2deg)' }}><ArrowUpRight size={13} strokeWidth={3} />Steep hills</span>
                <span className="tilt-chip brutal shout" style={{ transform: 'rotate(1.5deg)' }}><PresetIcon preset="manual_wheelchair" size={14} />Curb ramps</span>
                <span className="tilt-chip brutal shout" style={{ transform: 'rotate(-1deg)' }}><Mountain size={13} strokeWidth={3} />Stairs</span>
              </div>
              <div className="intro-actions reveal" style={{ animationDelay: '0.3s' }}>
                <button className="btn primary big" onClick={() => setPage(1)}>Get started <ArrowRight size={18} strokeWidth={3} /></button>
                <button className="link-btn" onClick={() => onFinish(choice, null)}>Skip to the map</button>
              </div>
            </div>
            <RouteArt />
          </main>
        )}

        {page === 1 && (
          <main className="intro-main" key="profile">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">HOW DO YOU</span><br /><span className="blue">GET AROUND?</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.08s' }}>Even shapes every route around this. Change it anytime.</p>
              <div className="intro-actions reveal" style={{ animationDelay: '0.3s' }}>
                <button className="btn primary big" onClick={() => setPage(2)}>Continue <ArrowRight size={18} strokeWidth={3} /></button>
              </div>
            </div>
            <div>
              <div className="profiles" role="radiogroup" aria-label="How you get around">
                {PRESET_ORDER.map((name, i) => (
                  <button key={name} className="profile-card preset-host reveal" style={{ animationDelay: `${0.12 + i * 0.05}s` }}
                    role="radio" aria-checked={choice === name} onClick={() => setChoice(name)}
                    aria-label={`${PRESET_COPY[name].label}. ${PRESET_COPY[name].limits}`}>
                    <span className="ic"><PresetIcon preset={name} size={24} active={choice === name} /></span>
                    <span>
                      <span className="t shout" style={{ display: 'block' }}>{PRESET_COPY[name].label}</span>
                      <span className="d">{PRESET_COPY[name].blurb}</span>
                    </span>
                  </button>
                ))}
              </div>
              <div className="limits-card brutal reveal" style={{ marginTop: 26, maxWidth: 520, animationDelay: '0.4s' }}
                aria-live="polite" aria-label={`Your limits: ${PRESET_COPY[choice].limits}`}>
                <div aria-hidden="true">
                  <span className="shout" style={{ fontSize: 11 }}>Your limits</span>
                  <div className="big num"><span>↑{l.max_uphill}%</span><span>↓{l.max_downhill}%</span></div>
                </div>
                <div className="rules shout" aria-hidden="true">No steps<br />{l.require_ramps ? 'Ramps at every curb' : 'Any curb'}</div>
              </div>
            </div>
          </main>
        )}

        {page === 2 && (
          <main className="intro-main" key="location">
            <div>
              <h1 className="headline reveal" style={{ fontSize: 'clamp(40px, 5vw, 68px)' }}>
                <span className="outline">START FROM</span><br /><span className="blue">WHERE YOU ARE?</span>
              </h1>
              <p className="lede reveal" style={{ animationDelay: '0.1s' }}>
                Even can use your location as point A, so you only choose where you're going.
                It's only used in your browser to plan the route, and never leaves it.
              </p>
              {note && <p className="brutal" role="status" style={{ padding: 14, marginTop: 20, maxWidth: 520 }}>{note}</p>}
              <div className="intro-actions reveal" style={{ animationDelay: '0.2s' }}>
                {note ? (
                  <button className="btn primary big" onClick={() => onFinish(choice, null)}>Open the map <ArrowRight size={18} strokeWidth={3} /></button>
                ) : (
                  <>
                    <button className="btn primary big" onClick={askLocation} disabled={asking}>
                      {asking ? 'Asking…' : 'Use my location'} <LocateFixed size={18} strokeWidth={3} />
                    </button>
                    <button className="btn big" onClick={() => onFinish(choice, null)}>Not now</button>
                  </>
                )}
              </div>
            </div>
            <div className="art reveal" style={{ animationDelay: '0.2s' }}>
              <div className="art-card brutal" style={{ transform: 'rotate(1.5deg)', display: 'grid', placeItems: 'center' }}>
                <StreetGrid />
                <span className="pulse" aria-hidden="true" />
                <span style={{ position: 'relative' }}><LetterPin letter="A" size={46} big /></span>
              </div>
            </div>
          </main>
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

/** A hill, the straight shortcut over it, then the Even route drawing itself around. */
function RouteArt() {
  return (
    <div className="art reveal" style={{ animationDelay: '0.25s' }} aria-hidden="true">
      <div className="art-card brutal" style={{ position: 'relative' }}>
        <StreetGrid />
        <svg viewBox="0 0 400 300" preserveAspectRatio="none" style={{ position: 'absolute', inset: 0, width: '100%', height: '100%' }}>
          <ellipse cx="200" cy="140" rx="86" ry="74" fill="none" stroke="var(--riso-ink)" strokeWidth={2} strokeDasharray="1 5" strokeLinecap="round" vectorEffect="non-scaling-stroke" /><ellipse cx="200" cy="140" rx="56" ry="46" fill="none" stroke="var(--riso-ink)" strokeWidth={2} strokeDasharray="1 5" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
          <path d="M184 150l16-26 16 26M196 150l12-18 10 18" fill="none" stroke="var(--riso-ink)" strokeWidth={4} strokeLinejoin="round" />
          <line className="art-shortcut" x1="64" y1="228" x2="336" y2="72" stroke="var(--riso-ink)" strokeWidth={4} strokeLinecap="round" strokeDasharray="2 10" vectorEffect="non-scaling-stroke" />
          <path className="art-route" d="M64 228H336V72" fill="none" stroke="var(--riso-paper)" strokeWidth={26} strokeLinecap="round" strokeLinejoin="round" pathLength={1} vectorEffect="non-scaling-stroke" />
          <path className="art-route" d="M64 228H336V72" fill="none" stroke="var(--ink)" strokeWidth={13} strokeLinecap="round" strokeLinejoin="round" pathLength={1} vectorEffect="non-scaling-stroke" />
          <path className="art-route" d="M64 228H336V72" fill="none" stroke="var(--easy)" strokeWidth={8} strokeLinecap="round" strokeLinejoin="round" pathLength={1} vectorEffect="non-scaling-stroke" />
        </svg>
        <span className="art-pin" style={{ left: '16%', top: '76%' }}><LetterPin letter="A" size={32} big /></span>
        <span className="art-pin" style={{ left: '84%', top: '24%' }}><LetterPin letter="B" size={32} big /></span>
      </div>
      <div className="art-stat brutal">
        <span className="shout" style={{ fontSize: 11 }}>Every block</span>
        <strong>CHECKED</strong>
        <span style={{ fontSize: 13 }}>for slope and curbs</span>
      </div>
    </div>
  )
}
