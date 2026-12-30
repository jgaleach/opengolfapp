// Runs the app's own course search and reader on real courses and shows what it
// would add. Saves nothing. Names must match the app's list ("Gullane No. 2").
import { appendFileSync, readFileSync } from 'node:fs'
import { readListed, searchListed } from '@oga/core'
import { fetchListed, planCourse } from '../../apps/mobile/lib/findCourse'

const key = process.env.GOLFCOURSEAPI_KEY || null
const list = readListed(JSON.parse(readFileSync('apps/mobile/assets/data/uk-courses.json', 'utf8')))
const say = (s: string) => { console.log(s); if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, s + '\n') }
let bad = 0
async function main() {
for (const name of (process.argv[2] ?? '').split(',').map((s) => s.trim()).filter(Boolean)) {
  try {
    const c = searchListed(list, name, { lat: 55.907, lng: -3.2965 }, 1)[0]
    if (!c) { bad++; say(`## ${name}\nnot in the list\n`); continue }
    const f = await fetchListed(c, key, () => {})
    const p = planCourse(f)
    say(`## ${c.name} (${c.town})\nOutline: ${f.rings ? f.rings.map((r) => r.length).join('+') + ' points' : 'none'}. Cards: ${f.cards.map((x) => `${x.name} ${x.card.holes.reduce((n, h) => n + (h.yards ?? 0), 0)} yd`).join('; ') || 'none'}\n`)
    if ('options' in p) { say(p.options.map((o) => `- ${o.label}: ${o.detail}`).join('\n') + '\n'); continue }
    say(`**${p.name}**: ${p.holes.length} holes, par ${p.holes.reduce((n, h) => n + h.par, 0)}, ${p.holes.filter((h) => h.pin_lat != null).length} on the map, ${p.holes.filter((h) => h.green).length} greens. Pars from ${p.from}.\n`)
    say(`Par ${p.holes.map((h) => h.par).join(' ')}\n\nIndex ${p.holes.map((h) => h.si ?? '-').join(' ')}\n\nYards ${p.holes.map((h) => h.yards ?? '-').join(' ')}\n\nTees ${p.tees.map((t) => `${t.name} ${t.yards} ${t.rating}/${t.slope}`).join(', ') || 'none'}\n`)
    for (const n of p.notes) say(`- ${n}`)
  } catch (e) { bad++; say(`❌ ${name}: ${(e as Error).message}\n`) }
}
if (bad) process.exit(1)
}
void main()
