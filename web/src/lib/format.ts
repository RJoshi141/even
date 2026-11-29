// Numbers the way the iOS app shows them: US units, short words.

const FT_PER_M = 3.28084

export function distance(m: number): string {
  const ft = m * FT_PER_M
  if (ft < 1000) {
    const step = ft < 300 ? 10 : 50
    return `${Math.max(step, Math.round(ft / step) * step)} ft`
  }
  const mi = m / 1609.344
  return `${mi < 10 ? Number(mi.toPrecision(2)) : Math.round(mi)} mi`
}

export function duration(s: number): string {
  const min = Math.max(1, Math.round(s / 60))
  if (min < 60) return `${min} min`
  const h = Math.floor(min / 60), rest = min % 60
  return rest ? `${h} hr ${rest} min` : `${h} hr`
}

export const percent = (v: number) => `${v.toFixed(1)}%`

export function plural(n: number, one: string, many: string) {
  return `${n} ${n === 1 ? one : many}`
}
