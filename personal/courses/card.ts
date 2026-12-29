// Choosing the right course and the right scorecard. No network, no database.
export interface LatLng { lat: number; lng: number }
export interface CardHole { number: number; par: number; yards: number | null; si: number | null }
export interface CardTee { name: string; rating: number | null; slope: number | null; yards: number | null; par: number | null; holes: CardHole[] }
export interface Card { source: string; label: string; holes: CardHole[]; tees: CardTee[] }
export interface MapHole { ref: number; yards: number | null; parTag: number | null }

export function km(a: LatLng, b: LatLng): number {
  const r = Math.PI / 180
  const s = Math.sin(((b.lat - a.lat) * r) / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(((b.lng - a.lng) * r) / 2) ** 2
  return 2 * 6371 * Math.asin(Math.sqrt(s))
}

const NOISE = new Set(['the', 'golf', 'club', 'course', 'links', 'country', 'and', 'gc', 'at', 'of'])
export function words(name: string): string[] {
  return name.toLowerCase().normalize('NFKD').replace(/[^a-z0-9 ]+/g, ' ').split(/\s+/).filter((w) => w && !NOISE.has(w))
}

/** 0 to 1: how much of what was asked for is in the name, less a little for extra words. */
export function nameScore(asked: string, name: string): number {
  const a = words(asked)
  const n = words(name)
  if (a.length === 0 || n.length === 0) return 0
  const hit = a.filter((w) => n.includes(w)).length / a.length
  const extra = n.filter((w) => !a.includes(w)).length
  return Math.max(0, hit - 0.05 * extra)
}

/** The best-named candidate; among near-equal names, the one nearest home. A
 *  course over 1,000 km away only wins when nothing closer has the name. */
export function pickPlace<T extends { name: string; at: LatLng | null }>(asked: string, all: T[], home: LatLng): T | null {
  const ok = all.flatMap((c) => {
    const s = nameScore(asked, c.name)
    return c.at && s >= 0.6 ? [{ c, s, d: km(home, c.at) }] : []
  })
  const near = ok.filter((x) => x.d <= 1000)
  const pool = near.length ? near : ok
  pool.sort((x, y) => (Math.abs(x.s - y.s) > 0.15 ? y.s - x.s : x.d - y.d))
  return pool[0]?.c ?? null
}

/** Whether a par is possible for a hole this long on the map (tee to green line). */
export function parFits(par: number, yards: number | null): boolean {
  if (yards == null) return true
  if (par === 3) return yards <= 285
  if (par === 4) return yards >= 210 && yards <= 530
  if (par === 5) return yards >= 420
  return par === 6 && yards >= 550
}

export interface Fit { conflicts: number[]; yardsOff: number | null }
export function fitCard(card: Card, map: MapHole[]): Fit | null {
  const byNo = new Map(card.holes.map((h) => [h.number, h]))
  if (map.some((m) => !byNo.has(m.ref))) return null
  const conflicts = map.filter((m) => !parFits(byNo.get(m.ref)!.par, m.yards)).map((m) => m.ref)
  const offs = map.flatMap((m) => {
    const y = byNo.get(m.ref)!.yards
    return y && m.yards ? [Math.abs(y - m.yards) / m.yards] : []
  })
  return { conflicts, yardsOff: offs.length >= map.length / 2 ? offs.reduce((a, b) => a + b, 0) / offs.length : null }
}

/** Another course's card, or holes numbered differently: too many holes that can't be right. */
export function cardAccepted(f: Fit): boolean {
  return f.conflicts.length <= 2 && (f.yardsOff == null || f.yardsOff <= 0.15)
}

/** Best card for the mapped holes: fewest impossible pars, then closest lengths, then first given. */
export function pickCard(cards: Card[], map: MapHole[]): { card: Card; fit: Fit } | null {
  const ok = cards.flatMap((card, i) => {
    const fit = fitCard(card, map)
    return fit && cardAccepted(fit) ? [{ card, fit, i }] : []
  })
  ok.sort((a, b) => a.fit.conflicts.length - b.fit.conflicts.length || (a.fit.yardsOff ?? 0.1) - (b.fit.yardsOff ?? 0.1) || a.i - b.i)
  return ok[0] ?? null
}

export function parFromLength(yards: number | null): number {
  if (!yards) return 4
  return yards < 250 ? 3 : yards > 470 ? 5 : 4
}

export interface FinalHole { ref: number; par: number; si: number | null; yards: number | null; source: 'user' | 'api' | 'osm' | 'inferred' }
export function finalHoles(map: MapHole[], typed: number[] | null, card: Card | null): FinalHole[] {
  const byNo = new Map((card?.holes ?? []).map((h) => [h.number, h]))
  const allTagged = map.length > 0 && map.every((m) => m.parTag != null)
  return map.map((m) => {
    const c = byNo.get(m.ref)
    const base = { ref: m.ref, si: c?.si ?? null, yards: c?.yards ?? m.yards }
    if (typed) return { ...base, par: typed[m.ref - 1]!, source: 'user' as const }
    if (c) return { ...base, par: c.par, source: 'api' as const }
    if (allTagged || m.parTag != null) return { ...base, par: m.parTag!, source: 'osm' as const }
    return { ...base, par: parFromLength(m.yards), source: 'inferred' as const }
  })
}

/** "454 434 434 / 434 435 434" → 18 pars; null when blank. */
export function readPars(text: string | undefined): number[] | null {
  const t = (text ?? '').trim()
  if (!t) return null
  const p = (t.match(/\d/g) ?? []).map(Number)
  if ((p.length !== 18 && p.length !== 9) || p.some((n) => n < 3 || n > 6) || /[^\d\s,/|-]/.test(t)) throw new Error(`"pars" must be 18 numbers from 3 to 6 (or 9 for a 9-hole course); got "${t}"`)
  return p
}

type Raw = Record<string, any>
const num = (v: unknown): number | null => {
  const n = typeof v === 'string' ? parseFloat(v) : v
  return typeof n === 'number' && Number.isFinite(n) && n > 0 ? n : null
}

export function openGolfCard(raw: Raw): Card | null {
  const list: Raw[] = Array.isArray(raw.scorecard) && raw.scorecard.length ? raw.scorecard : Array.isArray(raw.holes_data) ? raw.holes_data : []
  const holes = list.flatMap((h) => {
    const number = num(h.hole ?? h.number)
    const par = num(h.par)
    return number && par && par >= 3 && par <= 6 ? [{ number, par, yards: null, si: num(h.handicap_index) }] : []
  })
  if (holes.length < 9) return null
  const total = num(raw.par)
  if (total && holes.reduce((n, h) => n + h.par, 0) !== total) return null
  return { source: 'OpenGolfAPI', label: raw.course_name ?? raw.name ?? '', holes, tees: [] }
}

/** The men's tees; the longest gives the course's own pars and stroke indexes. */
export function golfCourseApiCard(raw: Raw): Card | null {
  const tees: CardTee[] = (raw.tees?.male ?? []).flatMap((t: Raw) => {
    const holes: CardHole[] = (t.holes ?? []).map((h: Raw, i: number) => ({ number: i + 1, par: num(h.par) ?? 0, yards: num(h.yardage), si: num(h.handicap) }))
    if (holes.length < 9 || holes.some((h) => h.par < 3 || h.par > 6)) return []
    const si = holes.map((h) => h.si)
    // Stroke indexes are used only when they are a complete set.
    if (new Set(si).size !== holes.length || si.includes(null)) holes.forEach((h) => (h.si = null))
    return [{ name: String(t.tee_name ?? '').trim() || 'Men', rating: num(t.course_rating), slope: num(t.slope_rating), yards: num(t.total_yards), par: num(t.par_total), holes }]
  })
  if (!tees.length) return null
  tees.sort((a, b) => (b.yards ?? 0) - (a.yards ?? 0))
  return { source: 'GolfCourseAPI', label: [raw.club_name, raw.course_name].filter(Boolean).join(' - '), holes: tees[0]!.holes, tees }
}

/** Holes along the edge can sit just outside the drawn boundary. For each number
 *  missing from the course's own holes, take the one that joins on: it starts by
 *  the green before, or ends by the tee after. */
export function fillGaps<T extends { ref: number; tee: LatLng; pin: LatLng }>(own: T[], others: T[], reachKm = 0.25): T[] {
  const out = [...own]
  let added = true
  while (added) {
    added = false
    for (let n = 1; n <= 18; n++) {
      if (out.some((h) => h.ref === n)) continue
      const joins = others.filter((h) => h.ref === n).map((h) => {
        const d = [...out.filter((o) => o.ref === n - 1).map((o) => km(o.pin, h.tee)), ...out.filter((o) => o.ref === n + 1).map((o) => km(h.pin, o.tee))]
        return { h, d: Math.min(Infinity, ...d) }
      }).filter((x) => x.d <= reachKm).sort((a, b) => a.d - b.d)
      if (joins[0]) { out.push(joins[0].h); added = true }
    }
  }
  return out
}
