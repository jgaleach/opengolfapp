// Runs the app's own course finder (apps/mobile/lib/findCourse.ts) on real
// courses and shows what it would add. Saves nothing.
import { appendFileSync } from 'node:fs'
import { readCourse, searchPlaces } from '../../apps/mobile/lib/findCourse'

const key = process.env.GOLFCOURSEAPI_KEY || null
const say = (s: string) => { console.log(s); if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, s + '\n') }
let bad = 0
async function main() {
for (const name of (process.argv[2] ?? '').split(',').map((s) => s.trim()).filter(Boolean)) {
  try {
    const s = await searchPlaces(name, key, { lat: 55.907, lng: -3.2965 })
    say(`## ${name}\nFound: ${s.places.map((p) => `${p.name} (${p.where})`).join('; ') || 'nothing'}${s.problem ? ` [${s.problem}]` : ''}\n`)
    if (!s.places[0]) { bad++; continue }
    const p = await readCourse(s, s.places[0], key, () => {})
    say(`**${p.name}**: ${p.holes.length} holes, par ${p.holes.reduce((n, h) => n + h.par, 0)}, ${p.holes.filter((h) => h.pin_lat != null).length} on the map, ${p.holes.filter((h) => h.green).length} greens. Pars from ${p.from}.\n`)
    say(`Par ${p.holes.map((h) => h.par).join(' ')}\n\nIndex ${p.holes.map((h) => h.si ?? '-').join(' ')}\n\nTees ${p.tees.map((t) => `${t.name} ${t.yards} ${t.rating}/${t.slope}`).join(', ') || 'none'}\n`)
    say(`Yards ${p.holes.map((h) => h.yards ?? '-').join(' ')}\n`)
    for (const n of p.notes) say(`- ${n}`)
  } catch (e) { bad++; say(`❌ ${name}: ${(e as Error).message}\n`) }
}
if (bad) process.exit(1)
}
void main()
