import type { PresetName, Profile } from './types'

// mirrors PRESETS in api/models.py. Starting points, to be tuned with real users
export const PRESETS: Record<PresetName, Profile> = {
  manual_wheelchair: { max_uphill: 5, max_downhill: 8, avoid_steps: true, require_ramps: true, speed_mps: 1.0 },
  power_wheelchair: { max_uphill: 8, max_downhill: 8, avoid_steps: true, require_ramps: true, speed_mps: 1.3 },
  walker: { max_uphill: 8, max_downhill: 5, avoid_steps: true, require_ramps: true, speed_mps: 0.8 },
  stroller: { max_uphill: 12, max_downhill: 8, avoid_steps: true, require_ramps: false, speed_mps: 1.2 },
}

export const PRESET_ORDER: PresetName[] = ['manual_wheelchair', 'power_wheelchair', 'walker', 'stroller']

export const PRESET_COPY: Record<PresetName, { label: string; short: string; blurb: string; limits: string }> = {
  manual_wheelchair: {
    label: 'Manual wheelchair', short: 'Manual chair',
    blurb: 'Gentle hills, a ramp at every curb',
    limits: 'Up to 5% uphill and 8% downhill. Avoids steps and curbs without ramps.',
  },
  power_wheelchair: {
    label: 'Power wheelchair', short: 'Power chair',
    blurb: 'Moderate hills, a ramp at every curb',
    limits: 'Up to 8% uphill and downhill. Avoids steps and curbs without ramps.',
  },
  walker: {
    label: 'Walker or cane', short: 'Walker',
    blurb: 'Easy descents matter most',
    limits: 'Up to 8% uphill and 5% downhill. Avoids steps and curbs without ramps.',
  },
  stroller: {
    label: 'Stroller or cart', short: 'Stroller',
    blurb: 'No steps, hills are fine',
    limits: 'Up to 12% uphill and 8% downhill. Avoids steps.',
  },
}

export function isPreset(v: unknown): v is PresetName {
  return typeof v === 'string' && v in PRESETS
}
