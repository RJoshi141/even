import { LocateFixed, MapPin, Search, X } from 'lucide-react'
import { useEffect, useId, useRef, useState } from 'react'
import { COVERAGE, inCoverage, searchPlaces, SUGGESTIONS, type Place } from '../lib/places'

/** "Start from?" / "Going to?": type to search, arrow keys to choose, Esc to cancel. */
export function PlaceSearch({ which, onPick, onClose }: {
  which: 'origin' | 'destination'
  onPick: (p: Place) => void
  onClose: () => void
}) {
  const [query, setQuery] = useState('')
  const [results, setResults] = useState<Place[]>([])
  const [searching, setSearching] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [active, setActive] = useState(0)
  const [locating, setLocating] = useState(false)
  const input = useRef<HTMLInputElement>(null)
  const listId = useId()

  useEffect(() => { input.current?.focus() }, [])

  // debounce while typing; a newer query cancels the older request
  useEffect(() => {
    const q = query.trim()
    if (q.length < 2) { setResults([]); setSearching(false); return }
    const ctrl = new AbortController()
    setSearching(true)
    const t = setTimeout(async () => {
      try {
        setResults(await searchPlaces(q, ctrl.signal))
        setError(null)
      } catch (e) {
        if (!ctrl.signal.aborted) setError(e instanceof Error ? e.message : 'Search failed')
      } finally {
        if (!ctrl.signal.aborted) setSearching(false)
      }
    }, 250)
    return () => { clearTimeout(t); ctrl.abort() }
  }, [query])

  useEffect(() => setActive(0), [results])

  const shown = query.trim().length < 2 ? SUGGESTIONS : results

  function locate() {
    if (!navigator.geolocation) { setError('Location is not available in this browser'); return }
    setLocating(true)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setLocating(false)
        const point = { lat: pos.coords.latitude, lon: pos.coords.longitude }
        if (!inCoverage(point)) { setError(`You're outside the area Even covers so far: ${COVERAGE.description}.`); return }
        onPick({ name: 'Current location', point })
      },
      () => { setLocating(false); setError('Location permission was denied. You can still search or click the map.') },
      { timeout: 10000, maximumAge: 60000 },
    )
  }

  function onKey(e: React.KeyboardEvent) {
    if (e.key === 'Escape') onClose()
    else if (e.key === 'ArrowDown') { e.preventDefault(); setActive((a) => Math.min(a + 1, shown.length - 1)) }
    else if (e.key === 'ArrowUp') { e.preventDefault(); setActive((a) => Math.max(a - 1, 0)) }
    else if (e.key === 'Enter' && shown[active]) { e.preventDefault(); onPick(shown[active]) }
  }

  const from = which === 'origin'
  return (
    <div className="search grid-paper" role="dialog" aria-modal="true" aria-label={from ? 'Choose a start' : 'Choose a destination'}
      onKeyDown={onKey}>
      <div className="search-head">
        <div className="search-title" aria-hidden="true">{from ? 'START' : 'GOING'}<span>{from ? 'FROM?' : 'TO?'}</span></div>
        <button className="btn icon" style={{ width: 40, minHeight: 40 }} onClick={onClose} aria-label="Cancel">
          <X size={16} strokeWidth={3} />
        </button>
      </div>
      <div className="search-field brutal">
        <Search size={18} strokeWidth={2.5} aria-hidden="true" />
        <input ref={input} value={query} onChange={(e) => setQuery(e.target.value)}
          placeholder="Search places or addresses" aria-label="Search places or addresses"
          role="combobox" aria-expanded={shown.length > 0} aria-controls={listId}
          aria-activedescendant={shown[active] ? `${listId}-${active}` : undefined} autoComplete="off" />
      </div>
      <div className="search-body">
        {query.trim().length < 2 && from && (
          <button className="btn" style={{ justifyContent: 'flex-start' }} onClick={locate} disabled={locating}>
            <LocateFixed size={16} strokeWidth={2.5} /> {locating ? 'Finding you…' : 'Use my location'}
          </button>
        )}
        {error && <div className="brutal" style={{ padding: 12, fontSize: 14, boxShadow: 'var(--shadow-sm)' }} role="alert">{error}</div>}
        {query.trim().length < 2 && <span className="label">Suggested</span>}
        {shown.length > 0 ? (
          <ul className="results" id={listId} role="listbox">
            {shown.map((p, i) => (
              <li key={`${p.name}${p.point.lat}${p.point.lon}`} role="option" id={`${listId}-${i}`} aria-selected={i === active}>
                <button className={`result ${i === active ? 'active' : ''}`} onClick={() => onPick(p)} onMouseEnter={() => setActive(i)} tabIndex={-1}>
                  <span className="ic"><MapPin size={16} strokeWidth={2.5} /></span>
                  <span style={{ minWidth: 0 }}>
                    <span className="t" style={{ display: 'block' }}>{p.name}</span>
                    {p.subtitle && <span className="s">{p.subtitle}</span>}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        ) : !searching && query.trim().length >= 2 && !error ? (
          <p className="muted" style={{ margin: 0 }}>No matches in {COVERAGE.description} yet.</p>
        ) : null}
        {searching && <p className="muted" style={{ margin: 0 }}>Searching…</p>}
        <p className="muted" style={{ fontSize: 13, margin: '6px 0 0' }}>Tip: you can also click any sidewalk on the map, or drag the A and B pins.</p>
      </div>
    </div>
  )
}
