import type { Point } from './types'

export interface Place {
  name: string
  point: Point
  subtitle?: string
}

export const placeId = (p: Place) => `${p.name}|${p.point.lat.toFixed(6)},${p.point.lon.toFixed(6)}`

export const CIVIC_CENTER: Place = { name: 'Civic Center Station', point: { lat: 37.7796, lon: -122.4138 } }

// shown before the user types anything (same as the iOS app)
export const SUGGESTIONS: Place[] = [
  CIVIC_CENTER,
  { name: 'Mission Dolores Park', point: { lat: 37.7596, lon: -122.4269 } },
  { name: '24th St Mission Station', point: { lat: 37.7522, lon: -122.4184 } },
  { name: 'Union Square', point: { lat: 37.788, lon: -122.4075 } },
]

// the area the pipeline has data for (pipeline/areas.py "sf-core")
export const COVERAGE = {
  bbox: [-122.43, 37.748, -122.39, 37.795] as [number, number, number, number], // west, south, east, north
  description: 'Downtown, SoMa and the Mission',
}

export function inCoverage(p: Point) {
  const [w, s, e, n] = COVERAGE.bbox
  return p.lon >= w && p.lon <= e && p.lat >= s && p.lat <= n
}

// ---------- search: Photon (OpenStreetMap), kept inside the covered area ----------

const PHOTON = 'https://photon.komoot.io'

interface PhotonFeature {
  geometry: { coordinates: [number, number] }
  properties: {
    name?: string; housenumber?: string; street?: string; district?: string; locality?: string
    city?: string; type?: string
  }
}

function toPlace(f: PhotonFeature): Place | null {
  const p = f.properties
  const [lon, lat] = f.geometry.coordinates
  const address = [p.housenumber, p.street].filter(Boolean).join(' ')
  const name = p.name || address
  if (!name) return null
  const area = p.district || p.locality || p.city
  const subtitle = [p.name ? address : '', area].filter(Boolean).join(', ')
  return { name, subtitle: subtitle || undefined, point: { lat, lon } }
}

export async function searchPlaces(q: string, signal?: AbortSignal): Promise<Place[]> {
  const [w, s, e, n] = COVERAGE.bbox
  const url = `${PHOTON}/api/?q=${encodeURIComponent(q)}&lat=37.7715&lon=-122.41&limit=10&lang=en&bbox=${w},${s},${e},${n}`
  const res = await fetch(url, { signal })
  if (!res.ok) throw new Error('Search is unavailable right now')
  const data: { features: PhotonFeature[] } = await res.json()
  const seen = new Set<string>()
  return data.features
    .map(toPlace)
    .filter((p): p is Place => !!p && inCoverage(p.point))
    .filter((p) => {
      const k = `${p.name}|${p.subtitle}`
      if (seen.has(k)) return false
      seen.add(k)
      return true
    })
}

/** A readable name for a spot on the map, like "552-598 14th St". Falls back to "Dropped pin". */
export async function nameFor(pt: Point, signal?: AbortSignal): Promise<string> {
  try {
    const res = await fetch(`${PHOTON}/reverse?lat=${pt.lat}&lon=${pt.lon}&limit=1&lang=en`, { signal })
    const data: { features: PhotonFeature[] } = await res.json()
    const place = data.features[0] && toPlace(data.features[0])
    return place?.name ?? 'Dropped pin'
  } catch {
    return 'Dropped pin'
  }
}
