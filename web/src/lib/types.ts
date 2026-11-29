// Mirrors api/models.py, so the web app and the API speak the same shapes.

export interface Point {
  lat: number
  lon: number
}

export interface Profile {
  max_uphill: number
  max_downhill: number
  avoid_steps: boolean
  require_ramps: boolean
  speed_mps: number
}

export type PresetName = 'manual_wheelchair' | 'power_wheelchair' | 'walker' | 'stroller'
export type SlopeClass = 'easy' | 'moderate' | 'over'
export type Coord = [number, number] // [lon, lat]

export interface Segment {
  kind: string
  slope: SlopeClass
  grade: number
  length_m: number
  curb: string | null
  ramp_issue: boolean
  coordinates: Coord[]
}

export interface RouteSummary {
  distance_m: number
  duration_s: number
  max_uphill: number
  max_downhill: number
  steps: number
  barrier_curbs: number
  unknown_curbs: number
  steep_ramps: number
  poor_ramps: number
}

export type Maneuver =
  | 'start' | 'straight' | 'slight_left' | 'slight_right' | 'left' | 'right'
  | 'sharp_left' | 'sharp_right' | 'cross' | 'arrive'

export interface Step {
  maneuver: Maneuver
  instruction: string
  detail: string | null
  length_m: number
  grade: number
  slope: SlopeClass
  kind: string | null
  curb: string | null
  coordinate: Coord
}

export interface Route {
  kind: 'fits_profile' | 'shortest'
  reaches_destination: boolean
  gap_m: number | null
  fits_profile: boolean
  breaks: string[]
  summary: RouteSummary
  segments: Segment[]
  steps: Step[]
}

export interface RouteResponse {
  profile: Profile
  origin_snap_m: number
  destination_snap_m: number
  identical: boolean
  routes: Route[]
}

export interface InspectResponse {
  found: boolean
  point: Point
  kind: string | null
  name: string | null
  surface: string | null
  grade: number | null
  length_m: number | null
  curb: string | null
  ramp_issue: boolean
  access: 'both_ways' | 'one_way' | 'none' | null
  verdict: string | null
  coordinates: Coord[]
}

export type PathClass = 'easy' | 'moderate' | 'over' | 'steps' | 'barrier'
