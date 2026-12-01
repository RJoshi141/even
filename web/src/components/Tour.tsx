// A short tour of the map on first visit, right after the intro: a soft spotlight on one thing at a
// time, with a card that says what it does. It never blocks the app: you can try each thing as it's
// pointed out. Steps whose target isn't on screen (the phone layout has no edge tab) are skipped.

import { ArrowLeft, ArrowRight, X } from 'lucide-react'
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'

export interface TourStep {
  target: string // a CSS selector
  title: string
  text: string
  round?: boolean // spotlight as a circle (the ring)
  pad?: number
}

export const TOUR: TourStep[] = [
  { target: '.pl-journey', title: 'Your trip',
    text: 'From, To and As. Click a place to change it. "As" is how you get around: it sets how steep you can go up and down, and whether every curb needs a ramp.' },
  { target: '.ring-rim', round: true, pad: 10, title: 'The ring',
    text: 'It frames your trip in full colour and fades out the rest. The rim reads the answer: the time, whether it fits you, and the hills on the way.' },
  { target: '.mk-pin', round: true, pad: 8, title: 'Drag A or B',
    text: 'Move either pin and the route redraws as you go. You can also click any sidewalk to see its slope and surface, then start or end there.' },
  { target: '.sign', title: 'The answer',
    text: 'Read it like a station sign: which way, how long, and the steepest climb and drop. Hover any number to see what it means. More details sit below it.' },
  { target: '.pl-tabs', title: 'Reach',
    text: 'Switch to Reach to see everywhere you can get to in a few minutes. Then the number on the ring becomes a dial you can turn.' },
  { target: '.control-stack', title: 'Map tools',
    text: 'The legend, a slope layer that colours every sidewalk by steepness, fit to screen, the map style, and ? to replay this tour or the intro.' },
  { target: '.edge-tab', title: 'More room',
    text: 'Hide the plan for a full-width map. The [ key does the same.' },
]

interface Box { x: number; y: number; w: number; h: number }

export function Tour({ steps = TOUR, onDone }: { steps?: TourStep[]; onDone: () => void }) {
  const [i, setI] = useState(0)
  const [box, setBox] = useState<Box | null>(null)
  const [card, setCard] = useState<{ x: number; y: number } | null>(null)
  const cardRef = useRef<HTMLDivElement>(null)
  // only the steps whose target is on screen, checked once when the tour opens
  const live = useMemo(() => steps.filter((s) => document.querySelector(s.target)), [steps])
  const step = live[i]

  // follow the target, even while the map moves or the panel resizes
  useEffect(() => {
    if (!step) return
    let raf = 0
    const tick = () => {
      const el = document.querySelector(step.target)
      if (el) {
        const r = el.getBoundingClientRect()
        const p = step.pad ?? 6
        const b = { x: r.left - p, y: r.top - p, w: r.width + p * 2, h: r.height + p * 2 }
        setBox((o) => (o && Math.abs(o.x - b.x) < 0.5 && Math.abs(o.y - b.y) < 0.5 && Math.abs(o.w - b.w) < 0.5 && Math.abs(o.h - b.h) < 0.5 ? o : b))
      }
      raf = requestAnimationFrame(tick)
    }
    tick()
    return () => cancelAnimationFrame(raf)
  }, [step])

  // put the card beside the spotlight, wherever there's room, and keep it on screen
  useLayoutEffect(() => {
    if (!box || !cardRef.current) return
    const cw = cardRef.current.offsetWidth, ch = cardRef.current.offsetHeight
    const W = innerWidth, H = innerHeight, gap = 16, m = 12
    let x: number, y: number
    if (box.x + box.w + gap + cw < W - m) { x = box.x + box.w + gap; y = box.y }
    else if (box.x - gap - cw > m) { x = box.x - gap - cw; y = box.y }
    else if (box.y + box.h + gap + ch < H - m) { x = box.x; y = box.y + box.h + gap }
    else { x = box.x; y = box.y - gap - ch }
    // a big target (the ring): sit the card over its middle-left instead of off screen
    if (box.w > W * 0.6 || box.h > H * 0.8) { x = box.x + gap; y = box.y + box.h / 2 - ch / 2 }
    setCard({ x: Math.min(Math.max(m, x), W - cw - m), y: Math.min(Math.max(m, y), H - ch - m) })
  }, [box, i])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onDone()
      else if (e.key === 'ArrowRight') next()
      else if (e.key === 'ArrowLeft') setI((v) => Math.max(0, v - 1))
    }
    addEventListener('keydown', onKey)
    return () => removeEventListener('keydown', onKey)
  })

  if (!step) return null
  const last = i === live.length - 1
  function next() { if (last) onDone(); else setI((v) => v + 1) }

  return (
    <div className="tour" role="dialog" aria-modal="false" aria-labelledby="tour-title">
      {box && (
        <div className={`tour-spot ${step.round ? 'round' : ''}`} aria-hidden="true"
          style={{ left: box.x, top: box.y, width: box.w, height: box.h }} />
      )}
      <div ref={cardRef} className="tour-card brutal" style={card ? { left: card.x, top: card.y } : { visibility: 'hidden' }}>
        <div className="tour-head">
          <span className="tour-count num">{i + 1} / {live.length}</span>
          <button className="tour-x" onClick={onDone} aria-label="Skip the tour"><X size={15} strokeWidth={3} /></button>
        </div>
        <h2 id="tour-title" key={`t${i}`}>{step.title}</h2>
        <p key={`p${i}`}>{step.text}</p>
        <div className="tour-dots" aria-hidden="true">
          {live.map((_, k) => <i key={k} className={k === i ? 'on' : k < i ? 'done' : ''} />)}
        </div>
        <div className="tour-actions">
          {i > 0
            ? <button className="btn icon" onClick={() => setI(i - 1)} aria-label="Back"><ArrowLeft size={16} strokeWidth={3} /></button>
            : <button className="link-btn" onClick={onDone}>Skip</button>}
          <button className="btn primary" onClick={next} autoFocus>
            {last ? 'Start planning' : 'Next'} {!last && <ArrowRight size={16} strokeWidth={3} />}
          </button>
        </div>
      </div>
    </div>
  )
}
