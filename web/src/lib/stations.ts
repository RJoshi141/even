// Rail stations in the covered area, from OpenStreetMap (© OpenStreetMap contributors, ODbL).
// Kept as data rather than read from map tiles, which only carry stations when zoomed in.

import type { Point } from './types'

export interface RailStation {
  name: string
  lines: string // shown under the name
  point: Point
}

export const STATIONS: RailStation[] = [
  { name: 'Civic Center', lines: 'BART · Muni Metro', point: { lat: 37.77936, lon: -122.41396 } },
  { name: 'Powell Street', lines: 'BART · Muni Metro', point: { lat: 37.78471, lon: -122.40718 } },
  { name: 'Montgomery Street', lines: 'BART · Muni Metro', point: { lat: 37.78923, lon: -122.40147 } },
  { name: 'Embarcadero', lines: 'BART · Muni Metro', point: { lat: 37.79285, lon: -122.3969 } },
  { name: '16th Street Mission', lines: 'BART', point: { lat: 37.76507, lon: -122.41968 } },
  { name: '24th Street Mission', lines: 'BART', point: { lat: 37.75225, lon: -122.41845 } },
  { name: 'Van Ness', lines: 'Muni Metro', point: { lat: 37.77519, lon: -122.41926 } },
  { name: 'Church Street', lines: 'Muni Metro', point: { lat: 37.76727, lon: -122.42926 } },
  { name: 'Union Square/Market Street', lines: 'Muni Central Subway', point: { lat: 37.78685, lon: -122.40645 } },
  { name: 'Yerba Buena/Moscone', lines: 'Muni Central Subway', point: { lat: 37.78223, lon: -122.40173 } },
  { name: 'Chinatown-Rose Pak', lines: 'Muni Central Subway', point: { lat: 37.79481, lon: -122.40807 } },
  { name: 'Fourth/Brannan', lines: 'Muni T', point: { lat: 37.77868, lon: -122.39699 } },
  { name: '4th & King', lines: 'Caltrain · Muni N, T', point: { lat: 37.77637, lon: -122.39494 } },
  { name: '22nd Street', lines: 'Caltrain', point: { lat: 37.75728, lon: -122.3924 } },
  { name: 'Church & 18th Street', lines: 'Muni J', point: { lat: 37.7613, lon: -122.42834 } },
  { name: 'Church & 24th Street', lines: 'Muni J', point: { lat: 37.7517, lon: -122.42745 } },
]
