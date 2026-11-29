// Small per-browser memory: the chosen profile and whether the intro was seen.
// Storage can be missing or throw (private mode, embedded frames), so every call is guarded.

export function read(key: string): string | null {
  try {
    return localStorage.getItem(`even.${key}`)
  } catch {
    return null
  }
}

export function write(key: string, value: string | null) {
  try {
    if (value === null) localStorage.removeItem(`even.${key}`)
    else localStorage.setItem(`even.${key}`, value)
  } catch {
    // not saved; the app still works for this visit
  }
}
