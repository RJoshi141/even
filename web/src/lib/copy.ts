// Plain-language lines about a route, shared by the summary, trip info and screen-reader labels.
import { distance, percent, plural } from './format'
import type { Route, RouteResponse } from './types'

export function verdict(route: Route): string {
  if (route.fits_profile) return 'Fits you'
  if (route.breaks.length !== 1) return `Breaks ${route.breaks.length} of your limits`
  switch (route.breaks[0]) {
    case 'uphill': return 'Too steep uphill'
    case 'downhill': return 'Too steep downhill'
    case 'steps': return 'Has steps'
    case 'curb': return 'A curb has no ramp'
    default: return 'Breaks a limit'
  }
}

export type WatchKind = 'warn' | 'mod' | 'unk'
export interface WatchItem { kind: WatchKind; glyph: string; text: string }

export function watchFor(r: Route): WatchItem[] {
  const s = r.summary
  const out: WatchItem[] = []
  if (s.barrier_curbs) out.push({ kind: 'warn', glyph: '×', text: `${plural(s.barrier_curbs, 'crossing has', 'crossings have')} no curb ramp` })
  if (s.steps) out.push({ kind: 'warn', glyph: '≡', text: plural(s.steps, 'set of steps', 'sets of steps') })
  if (s.steep_ramps) out.push({ kind: 'mod', glyph: '!', text: `${plural(s.steep_ramps, 'curb ramp is', 'curb ramps are')} steeper than the ADA limit` })
  if (s.poor_ramps) out.push({ kind: 'mod', glyph: '!', text: `${plural(s.poor_ramps, 'curb ramp is', 'curb ramps are')} worn or damaged` })
  if (s.unknown_curbs) out.push({ kind: 'unk', glyph: '?', text: `${plural(s.unknown_curbs, "crossing hasn't", "crossings haven't")} been surveyed yet` })
  return out
}

/** Why not the obvious way, in one line. */
export function avoided(res: RouteResponse): string | null {
  if (res.identical) return 'This is also the shortest way.'
  const route = res.routes.find((r) => r.kind === 'fits_profile')
  const shortest = res.routes.find((r) => r.kind === 'shortest')
  if (!route || !shortest || shortest.fits_profile) return null
  const diff = route.summary.distance_m - shortest.summary.distance_m
  const shorter = diff > 15 ? `${distance(diff)} shorter` : 'about the same length'
  const why: Record<string, string> = {
    uphill: `climbs ${percent(shortest.summary.max_uphill)}`,
    downhill: `drops ${percent(shortest.summary.max_downhill)}`,
    steps: 'has steps',
    curb: 'crosses where there is no curb ramp',
  }
  const reasons = shortest.breaks.map((b) => why[b]).filter(Boolean)
  const list = reasons.length > 1 ? `${reasons.slice(0, -1).join(', ')} and ${reasons.at(-1)}` : reasons[0]
  return `The shortest way is ${shorter} but ${list ?? 'breaks your limits'}, so Even avoids it.`
}
