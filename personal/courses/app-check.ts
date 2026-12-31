// Runs the app's own course search and reader on real courses and shows what it
// would add. Saves nothing. Names must match the app's list ("Gullane No. 2").
import { appendFileSync, readFileSync } from 'node:fs'
import { clubQuery, readListed, searchListed } from '@oga/core'
import { fetchListed, planCourse } from '../../apps/mobile/lib/findCourse'

const key = process.env.GOLFCOURSEAPI_KEY || null
const list = readListed(JSON.parse(readFileSync('apps/mobile/assets/data/uk-courses.json', 'utf8')))
const say = (s: string) => { console.log(s); if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, s + '\n') }
let bad = 0
type Raw = Record<string, any>
// What the map and the scorecard lists hold for a club, for working out a mismatch.
async function detail(c: { name: string }, f: Awaited<ReturnType<typeof fetchListed>>) {
  const nodes = new Map((f.resp.elements as Raw[]).filter((e) => e.type === 'node').map((e) => [e.id, e]))
  console.log('HOLES ref|start|end|tags')
  for (const e of f.resp.elements as Raw[]) {
    if (e.type !== 'way' || e.tags?.golf !== 'hole') continue
    const at = (i: number) => { const n = nodes.get(e.nodes?.at(i)); return n ? `${n.lat.toFixed(5)},${n.lon.toFixed(5)}` : '?' }
    const { golf: _g, ...tags } = e.tags
    console.log(`${e.id}|${at(0)}|${at(-1)}|${JSON.stringify(tags)}`)
  }
  if (!key) return console.log('no scorecard key')
  const q = clubQuery(c.name)
  const r = await fetch(`https://api.golfcourseapi.com/v1/search?search_query=${encodeURIComponent(q)}`, { headers: { Authorization: `Bearer ${key}` } })
  console.log('CARDS for', q, r.status)
  for (const x of ((await r.json().catch(() => ({}))) as Raw).courses ?? []) {
    console.log(`${x.id}|${x.club_name}|${x.course_name}|${x.location?.latitude},${x.location?.longitude}|${x.location?.country}`)
    for (const t of Array.isArray(x.tees?.male) ? x.tees.male : []) console.log(`   ${t.tee_name} ${t.total_yards}: ${(t.holes ?? []).map((h: Raw) => `${h.par}/${h.yardage}/${h.handicap ?? '-'}`).join(' ')}`)
  }
}
function show(p: ReturnType<typeof planCourse>) {
  if ('options' in p) return say('still asks which course\n')
  say(`**${p.name}**: ${p.holes.length} holes, par ${p.holes.reduce((n, h) => n + h.par, 0)}, ${p.holes.filter((h) => h.pin_lat != null).length} on the map, ${p.holes.filter((h) => h.green).length} greens. Pars from ${p.from}.\n`)
  say(`Par ${p.holes.map((h) => h.par).join(' ')}\n\nIndex ${p.holes.map((h) => h.si ?? '-').join(' ')}\n\nYards ${p.holes.map((h) => h.yards ?? '-').join(' ')}\n\nTees ${p.tees.map((t) => `${t.name} ${t.yards} ${t.rating}/${t.slope}`).join(', ') || 'none'}\n`)
  for (const n of p.notes) say(`- ${n}`)
}
async function main() {
for (const name of (process.argv[2] ?? '').split(',').map((s) => s.trim()).filter(Boolean)) {
  try {
    const c = searchListed(list, name, { lat: 55.907, lng: -3.2965 }, 1)[0]
    if (!c) { bad++; say(`## ${name}\nnot in the list\n`); continue }
    const f = await fetchListed(c, key, () => {})
    if (process.env.DETAIL === '1') await detail(c, f)
    const p = planCourse(f)
    say(`## ${c.name} (${c.town})\nOutline: ${f.rings ? f.rings.map((r) => r.length).join('+') + ' points' : 'none'}. Cards: ${f.cards.map((x) => `${x.name} ${x.card.holes.reduce((n, h) => n + (h.yards ?? 0), 0)} yd`).join('; ') || 'none'}\n`)
    if ('options' in p) say(p.options.map((o) => `- ${o.label}: ${o.detail}`).join('\n') + '\n')
    // A club with several courses: each one, as if picked.
    for (const q of 'options' in p ? p.options.map((o) => planCourse(f, o.label)) : [p]) show(q)
  } catch (e) { bad++; say(`❌ ${name}: ${(e as Error).message}\n`) }
}
if (bad) process.exit(1)
}
void main()
