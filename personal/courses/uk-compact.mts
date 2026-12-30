// Tidies data/uk-raw.json into the list the app carries: [id, name, town, lat, lng, holes drawn].
//   npx tsx personal/courses/uk-compact.mts <raw.json> <out.json>
import { readFileSync, writeFileSync } from 'node:fs'
const cc: any = await import(process.env.CARD ?? '../../packages/core/src/course-card.ts')
type Raw = { id: string; n: string; alt: string; op: string; kind: string; town: string; at: [number, number]; drawn: number }
const raw: Raw[] = JSON.parse(readFileSync(process.argv[2]!, 'utf8'))
const NOT = /pitch\s*(and|&|n|-and-|-)?\s*-?\s*putt|foot\s?-?golf|foot golf|footee|crazy golf|mini(ature)? golf|adventure golf|simulator|disc golf|\bclosed\b|disused|practice (area|facility|academy|ground)|child(ren)?'?s|^driving range$|golf driving range|^(the )?putting/i
const GENERIC = new Set('east west north south old new championship main academy short par park links castle valley the course golf club 1 2 3 no red blue yellow white green lake lakes'.split(' '))
const clean = (s: string) => s.replace(/\s+/g, ' ').trim()
const opName = (op: string) => {
  if (!op || /[@/]|council|leisure|trust ltd|limited|ltd/i.test(op)) return ''
  return clean(op.replace(/\b(hotel|spa|resort|links trust|golf club|golf links|country club|club)\b/gi, '').replace(/[&,]+\s*$/g, '').replace(/&\s*(?=$)/g, '').replace(/\s+&\s*$/,''))
}
let named = 0
const out = raw.flatMap((c) => {
  if (!c.n || NOT.test(c.n) || ['driving_range', 'indoor_simulation', 'green', 'rough', 'out_of_bounds'].includes(c.kind)) return []
  if (/driving range|golf academy/i.test(c.n) && c.drawn < 9) return []
  let n = clean(c.n)
  if (n.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean).every((w) => GENERIC.has(w))) {
    const op = opName(c.op)
    if (op) { n = `${op} ${n.replace(/^the /i, '')}`; named++ }
  }
  return [{ ...c, n }]
})
// The same course drawn twice: keep the one with its holes.
out.sort((a, b) => b.drawn - a.drawn)
const kept: Raw[] = []
for (const c of out) {
  const w = cc.words(c.n).join(' ')
  if (!kept.some((k) => Math.abs(k.at[0] - c.at[0]) < 0.015 && Math.abs(k.at[1] - c.at[1]) < 0.025 && cc.words(k.n).join(' ') === w)) kept.push(c)
}
// One outline, several courses, and nothing on the map to name them by.
const SPLIT: Record<string, [string, number, number][]> = { w1083233390: [['Gullane No. 1', 56.03313, -2.84832], ['Gullane No. 2', 56.02969, -2.84899], ['Gullane No. 3', 56.0278, -2.8441]] }
const rows = kept.flatMap((c): unknown[][] =>
  SPLIT[c.id] ? SPLIT[c.id]!.map(([n, la, ln], i) => [`${c.id}#${i + 1}`, n, c.town, la || c.at[0], ln || c.at[1], 18]) : [[c.id, c.n, c.town, c.at[0], c.at[1], c.drawn]])
rows.sort((a, b) => String(a[1]).localeCompare(String(b[1])))
writeFileSync(process.argv[3]!, '[\n' + rows.map((r) => JSON.stringify(r)).join(',\n') + '\n]\n')
console.log(raw.length, '->', rows.length, 'named from operator', named)
