// Import courses by name: where it is, its holes on the map, and its scorecard.
//
//   tsx personal/courses/import.ts "North Berwick, Ratho Park"
//
// Where:     OpenGolfAPI (free, no key), else GolfCourseAPI.
// Holes:     OpenStreetMap, kept to the course's own boundary.
// Scorecard: pars typed in (PARS) > GolfCourseAPI (needs the free
//            GOLFCOURSEAPI_KEY; adds stroke indexes, tees, ratings) >
//            OpenGolfAPI > pars on the map > a guess from length, marked as one.
//            A card is refused when its pars or lengths don't fit the map.
import { appendFileSync } from 'node:fs'
import { osmGreenMap } from '@oga/core'
import { centroid, createOgaServiceClient, fetchOverpass, matchHoles, parseElements, upsertCourse, upsertMatchedHoles, upsertOsmGreenMaps } from '@oga/supabase'
import { fillGaps, finalHoles, golfCourseApiCard, km, nameScore, openGolfCard, pickCard, pickPlace, readPars, type Card, type LatLng, type MapHole } from './card'

type Raw = Record<string, any>
const HOME: LatLng = { lat: 55.907, lng: -3.2965 } // Baberton: breaks ties between names
const RADIUS_M = 1600
const KEY = process.env.GOLFCOURSEAPI_KEY ?? ''
const UA = 'oga-personal-import/1.0 (https://github.com/jgaleach/opengolfapp)'

async function getJson(url: string, headers: Record<string, string> = {}): Promise<Raw | null> {
  for (let i = 0; i < 3; i++) {
    try {
      const r = await fetch(url, { headers: { Accept: 'application/json', 'User-Agent': UA, ...headers } })
      if (r.ok) return (await r.json()) as Raw
      if (r.status === 401 || r.status === 403) throw new Error(`refused (HTTP ${r.status}): check the GOLFCOURSEAPI_KEY secret`)
      if (r.status === 404) return null
      if (r.status === 429) throw new Error('daily limit reached (HTTP 429)')
    } catch (e) {
      if (/refused|limit/.test((e as Error).message) || i === 2) throw e
    }
    await new Promise((f) => setTimeout(f, 1500 * (i + 1)))
  }
  return null
}

const at = (lat: unknown, lng: unknown): LatLng | null => (Number.isFinite(Number(lat)) && Number.isFinite(Number(lng)) && lat != null && lng != null ? { lat: Number(lat), lng: Number(lng) } : null)
const gcaName = (c: Raw) => (c.course_name && c.course_name !== c.club_name ? `${c.club_name} ${c.course_name}` : (c.club_name ?? c.course_name ?? ''))

/** The course's boundary on the map: the one holding the point, else the best-named close by. */
async function boundary(p: LatLng, asked: string): Promise<LatLng[][] | null> {
  const q = `[out:json][timeout:25];(way["leisure"="golf_course"](around:1200,${p.lat},${p.lng});relation["leisure"="golf_course"](around:1200,${p.lat},${p.lng}););out geom;`
  let els: Raw[] = []
  for (const host of ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter', 'https://overpass.private.coffee/api/interpreter']) {
    try {
      const r = await fetch(host, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': UA }, body: 'data=' + encodeURIComponent(q) })
      if (r.ok) { els = ((await r.json()) as Raw).elements ?? []; break }
    } catch { /* next mirror */ }
  }
  const ring = (g: Raw[] | undefined) => (g ?? []).map((n) => ({ lat: n.lat, lng: n.lon }))
  const areas = els.map((e) => ({ name: e.tags?.name ?? '', rings: e.type === 'way' ? [ring(e.geometry)] : (e.members ?? []).filter((m: Raw) => m.role === 'outer').map((m: Raw) => ring(m.geometry)) }))
    .filter((a) => a.rings.length > 0 && a.rings.every((r: LatLng[]) => r.length > 3 && r[0]!.lat === r[r.length - 1]!.lat && r[0]!.lng === r[r.length - 1]!.lng))
  areas.sort((a, b) => nameScore(asked, b.name) - nameScore(asked, a.name) || Number(inside(p, b.rings)) - Number(inside(p, a.rings)))
  const best = areas[0]
  return best && (nameScore(asked, best.name) >= 0.5 || inside(p, best.rings)) ? best.rings : null
}
function inside(p: LatLng, rings: LatLng[][]): boolean {
  return rings.some((r) => {
    let hit = false
    for (let i = 0, j = r.length - 1; i < r.length; j = i++) {
      const a = r[i]!, b = r[j]!
      if (a.lng > p.lng !== b.lng > p.lng && p.lat < ((b.lat - a.lat) * (p.lng - a.lng)) / (b.lng - a.lng) + a.lat) hit = !hit
    }
    return hit
  })
}

export async function importCourse(db: any, asked: string, typed: number[] | null, say: (s: string) => void): Promise<{ estimated: boolean }> {
  const q = encodeURIComponent(asked)
  const auth = { Authorization: `Bearer ${KEY}` }
  const notes: string[] = []

  const open = ((await getJson(`https://api.opengolfapi.org/v1/courses/search?q=${q}`).catch(() => null))?.courses ?? []) as Raw[]
  let gca: Raw[] = []
  if (KEY) {
    try { gca = (await getJson(`https://api.golfcourseapi.com/v1/search?search_query=${q}`, auth))?.courses ?? [] }
    catch (e) { notes.push(`GolfCourseAPI: ${(e as Error).message}.`) }
  } else notes.push('No GOLFCOURSEAPI_KEY, so no stroke indexes or tee ratings.')

  const places = [
    ...open.map((c) => ({ name: c.course_name ?? c.name ?? '', at: at(c.lat ?? c.latitude, c.lng ?? c.longitude), open: c as Raw | null })),
    ...gca.map((c) => ({ name: gcaName(c), at: at(c.location?.latitude, c.location?.longitude), open: null as Raw | null })),
  ]
  const place = pickPlace(asked, places, HOME)
  if (!place?.at) throw new Error(`no course called "${asked}" found. Try the club's full name.`)

  // Holes from the map, kept to this course's own ground.
  const resp = await fetchOverpass({ lat: place.at.lat, lng: place.at.lng, radius: RADIUS_M })
  const parsed = parseElements(resp)
  const rings = await boundary(place.at, asked)
  const mid = (h: { teeFromHole: { lat: number; lon: number }; pinFromHole: { lat: number; lon: number } }) => ({ lat: (h.teeFromHole.lat + h.pinFromHole.lat) / 2, lng: (h.teeFromHole.lon + h.pinFromHole.lon) / 2 })
  if (rings) {
    const own = parsed.holes.filter((h) => inside(mid(h), rings))
    if (own.length >= 9) {
      const ends = (h: (typeof own)[number]) => ({ h, ref: h.ref, tee: { lat: h.teeFromHole.lat, lng: h.teeFromHole.lon }, pin: { lat: h.pinFromHole.lat, lng: h.pinFromHole.lon } })
      parsed.holes = fillGaps(own.map(ends), parsed.holes.filter((h) => !own.includes(h)).map(ends)).map((x) => x.h)
    }
  }
  const { matched, dedupedRefs } = matchHoles(parsed, { lat: place.at.lat, lon: place.at.lng })
  if (matched.length === 0) throw new Error(`found ${place.name}, but its holes aren't drawn on OpenStreetMap`)
  if (dedupedRefs.length) notes.push(`More than one hole numbered ${dedupedRefs.join(', ')} here (a club with two courses?). Check the map in the app.`)
  const want = matched[matched.length - 1]!.ref > 9 ? 18 : 9
  const missing = Array.from({ length: want }, (_, i) => i + 1).filter((n) => !matched.some((m) => m.ref === n))
  if (missing.length) notes.push(`Holes missing from the map: ${missing.join(', ')}.`)

  // OGA's reader turns a missing par into 4, so read the par tags again.
  const parTag = new Map<number, number>()
  for (const e of resp.elements as Raw[]) {
    if (e.type !== 'way' || e.tags?.golf !== 'hole') continue
    const ref = parseInt(String(e.tags.ref ?? e.tags.name ?? '').replace(/\D/g, ''), 10)
    const p = parseInt(e.tags.par ?? '', 10)
    if (matched.some((m) => m.ref === ref && m.par === p) && p >= 3 && p <= 6) parTag.set(ref, p)
  }
  const map: MapHole[] = matched.map((m) => ({ ref: m.ref, yards: m.yards, parTag: parTag.get(m.ref) ?? null }))

  // Scorecards.
  const cards: Card[] = []
  const nearby = gca.map((c) => ({ c, p: at(c.location?.latitude, c.location?.longitude) }))
    .filter(({ c, p }) => (p ? km(p, place.at!) <= 4 : nameScore(asked, gcaName(c)) >= 0.9 && /scotland|kingdom|england|wales|ireland|gb|uk/i.test(c.location?.country ?? '')))
    .slice(0, 4)
  for (const { c } of nearby) {
    try {
      const d = await getJson(`https://api.golfcourseapi.com/v1/courses/${c.id}`, auth)
      const card = d && golfCourseApiCard(d.course ?? d)
      if (card) cards.push(card)
    } catch (e) { notes.push(`GolfCourseAPI: ${(e as Error).message}.`); break }
  }
  const openHere = open.filter((c) => { const p = at(c.lat ?? c.latitude, c.lng ?? c.longitude); return p && km(p, place.at!) <= 2 })
  for (const c of openHere.slice(0, 3)) {
    const d = await getJson(`https://api.opengolfapi.org/v1/courses/${c.id}`).catch(() => null)
    const card = d && openGolfCard(d.course ?? d.data ?? d)
    if (card) cards.push(card)
  }
  const pick = pickCard(cards, map)
  if (!pick && cards.length) notes.push(`Found ${cards.length} scorecard(s), but none fits the holes on the map, so not used.`)
  if (pick?.fit.conflicts.length) notes.push(`Par looks odd for the length on hole ${pick.fit.conflicts.join(', ')}. Check it against the card.`)
  if (typed && matched.some((m) => m.ref > typed.length)) throw new Error('fewer pars typed than the course has holes')
  const holes = finalHoles(map, typed, pick?.card ?? null)
  const estimated = holes.some((h) => h.source === 'inferred')
  const differ = pick && !typed ? holes.filter((h) => parTag.has(h.ref) && parTag.get(h.ref) !== h.par) : []
  if (differ.length) notes.push(`The map gives a different par on hole ${differ.map((h) => `${h.ref} (${parTag.get(h.ref)}, card ${h.par})`).join(', ')}. The card was used; check it.`)
  else if (pick && !typed && parTag.size === holes.length) notes.push('The map, a separate source, has the same par on every hole.')

  // Save. A course already here keeps its name, so a re-import never makes a second one.
  const middle = centroid(matched.flatMap((h) => [h.tee, h.pin]))
  const { data: all, error: e0 } = await db.from('courses').select('id, name, lat, lng, external_id').not('lat', 'is', null)
  if (e0) throw e0
  const here = ((all ?? []) as Raw[]).find((c) => km({ lat: c.lat, lng: c.lng }, { lat: middle.lat, lng: middle.lon }) < 0.6 && nameScore(asked, c.name) >= 0.5)
  const { id } = await upsertCourse(db, here?.name ?? place.name, middle, false)
  // Pars someone corrected by hand stay.
  const { data: before, error: e1 } = await db.from('holes').select('number, par, stroke_index, par_source').eq('course_id', id)
  if (e1) throw e1
  const kept = new Map(((before ?? []) as Raw[]).filter((h) => h.par_source === 'user' && !typed).map((h) => [h.number, h]))
  const ids = await upsertMatchedHoles(db, id, matched)
  const idByNo = new Map(ids.map((h) => [h.number, h.id]))
  await upsertOsmGreenMaps(db, matched.flatMap((hole) => (idByNo.get(hole.ref) ? [{ id: idByNo.get(hole.ref)!, hole }] : [])), parsed.greenOutlines, osmGreenMap)
  for (const h of holes) {
    const k = kept.get(h.ref)
    if (k) { h.par = k.par; h.si = h.si ?? k.stroke_index; h.source = 'user' }
    const { error } = await db.from('holes').update({ par: h.par, stroke_index: h.si, yards: h.yards, par_source: h.source }).eq('id', idByNo.get(h.ref))
    if (error) throw error
  }
  if (pick?.card.tees.length) {
    // One tee per course may be the main one.
    const { error } = await db.from('course_tees').update({ is_primary: false }).eq('course_id', id)
    if (error) throw error
  }
  for (const [i, t] of (pick?.card.tees ?? []).entries()) {
    const { data: tee, error } = await db.from('course_tees').upsert({ course_id: id, tee_color: t.name.toLowerCase(), tee_name: t.name, course_rating: t.rating, slope_rating: t.slope, total_yards: t.yards, par: t.par, is_primary: i === 0 }, { onConflict: 'course_id,tee_color' }).select('id').single()
    if (error) throw error
    const rows = t.holes.flatMap((h) => (idByNo.get(h.number) ? [{ hole_id: idByNo.get(h.number), course_tee_id: tee.id, par: h.par, stroke_index: h.si, yards: h.yards }] : []))
    const { error: e2 } = await db.from('hole_tees').upsert(rows, { onConflict: 'hole_id,course_tee_id' })
    if (e2) throw e2
  }
  const patch: Raw = { approved_at: new Date().toISOString() }
  // The app's own search lists OpenGolfAPI courses: the id stops it adding this one twice.
  if (place.open?.id && !here?.external_id) patch.external_id = String(place.open.id)
  const { error: e3 } = await db.from('courses').update(patch).eq('id', id)
  if (e3) throw e3

  const total = holes.reduce((n, h) => n + h.par, 0)
  const from = typed ? 'typed in' : pick ? `${pick.card.source} (${pick.card.label})` : estimated ? 'GUESSED from the length of each hole' : 'the map'
  say(`## ${estimated || missing.length || differ.length ? '⚠️' : '✅'} ${here?.name ?? place.name}: ${holes.length} holes, par ${total}`)
  say(`Pars: **${from}**${estimated ? '. Run this again with the pars from the card.' : ''}\n`)
  say(`| Hole | ${holes.map((h) => h.ref).join(' | ')} |\n|${'---|'.repeat(holes.length + 1)}\n| Par | ${holes.map((h) => h.par).join(' | ')} |\n| Index | ${holes.map((h) => h.si ?? '-').join(' | ')} |\n| Yards | ${holes.map((h) => h.yards ?? '-').join(' | ')} |\n`)
  if (pick?.card.tees.length) say(`Tees: ${pick.card.tees.map((t) => `${t.name} (${t.yards ?? '?'} yd, ${t.rating ?? '?'}/${t.slope ?? '?'})`).join(', ')}\n`)
  for (const n of notes) say(`- ${n}`)
  return { estimated }
}

async function main() {
  const names = (process.argv[2] ?? '').split(',').map((s) => s.trim()).filter(Boolean)
  if (!names.length) throw new Error('give a course name')
  const typed = readPars(process.env.PARS)
  if (typed && names.length > 1) throw new Error('pars can be typed for one course at a time')
  const db = createOgaServiceClient(process.env.SUPABASE_URL!, process.env.SUPABASE_SERVICE_ROLE_KEY!)
  const out = process.env.GITHUB_STEP_SUMMARY
  const say = (s: string) => { console.log(s); if (out) appendFileSync(out, s + '\n') }
  let failed = 0
  for (const n of names) {
    try { await importCourse(db, n, typed, say) }
    catch (e) { failed++; say(`## ❌ ${n}\n${(e as Error).message ?? JSON.stringify(e)}\n`) }
  }
  if (failed) process.exit(1)
}
if (process.argv[1]?.endsWith('import.ts')) main().catch((e) => { console.error(`::error::${e.message}`); process.exit(1) })
