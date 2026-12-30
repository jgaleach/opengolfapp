// Every golf course in the UK and Ireland on OpenStreetMap: name, nearest town,
// position, and how many holes are drawn. Data © OpenStreetMap contributors, ODbL.
import { mkdirSync, writeFileSync } from 'node:fs'
const HOSTS = ['https://overpass-api.de/api/interpreter', 'https://overpass.private.coffee/api/interpreter', 'https://overpass.kumi.systems/api/interpreter']
async function ask(body) {
  const q = `[out:json][timeout:240][maxsize:1000000000];(area["ISO3166-1"="GB"][admin_level=2];area["ISO3166-1"="IE"][admin_level=2];)->.uk;${body}`
  for (let i = 0; i < 6; i++) {
    const host = HOSTS[i % HOSTS.length]
    try {
      const r = await fetch(host, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'oga-personal-import/1.0 (https://github.com/jgaleach/opengolfapp)' }, body: 'data=' + encodeURIComponent(q), signal: AbortSignal.timeout(280000) })
      if (r.ok) { const j = await r.json(); if (j.elements?.length) return j.elements; console.log(host, 'empty', j.remark ?? '') } else console.log(host, r.status)
    } catch (e) { console.log(host, e.message) }
    await new Promise((f) => setTimeout(f, 15000))
  }
  throw new Error('no answer from the map service')
}
const R = Math.PI / 180
const km = (a, b, c, d) => 12742 * Math.asin(Math.sqrt(Math.sin(((c - a) * R) / 2) ** 2 + Math.cos(a * R) * Math.cos(c * R) * Math.sin(((d - b) * R) / 2) ** 2))
const f5 = (n) => Math.round(n * 1e5) / 1e5

const areas = await ask('node["leisure"="golf_course"](area.uk);out;wr["leisure"="golf_course"](area.uk);out tags bb;')
console.log('courses', areas.length)
const lines = await ask('way["golf"="hole"](area.uk);out tags geom;')
console.log('holes', lines.length)
const towns = await ask('node["place"~"^(city|town|village|suburb)$"]["name"](area.uk);out;')
console.log('towns', towns.length)

const holes = lines.filter((w) => w.geometry?.length > 1).map((w) => {
  const g = w.geometry, a = g[0], b = g[g.length - 1]
  let m = 0
  for (let i = 1; i < g.length; i++) m += km(g[i - 1].lat, g[i - 1].lon, g[i].lat, g[i].lon) * 1000
  return { ref: w.tags.ref ?? '', name: w.tags.name ?? '', course: w.tags['course'] ?? w.tags['golf:course'] ?? w.tags['golf:course:name'] ?? '', par: w.tags.par ?? '', si: w.tags.handicap ?? '', y: Math.round(m * 1.09361), t: [f5(a.lat), f5(a.lon)], g: [f5(b.lat), f5(b.lon)] }
})
const courses = areas.flatMap((e) => {
  const b = e.bounds, c = b ? { lat: (b.minlat + b.maxlat) / 2, lon: (b.minlon + b.maxlon) / 2 } : { lat: e.lat, lon: e.lon }
  if (!c.lat) return []
  let town = '', best = 99
  for (const p of towns) { if (Math.abs(p.lat - c.lat) > 0.15) continue; const d = km(p.lat, p.lon, c.lat, c.lon) / (p.tags.place === 'city' ? 3 : p.tags.place === 'town' ? 2 : 1); if (d < best) { best = d; town = p.tags.name } }
  const inBox = b ? holes.filter((h) => { const y = (h.t[0] + h.g[0]) / 2, x = (h.t[1] + h.g[1]) / 2; return y >= b.minlat && y <= b.maxlat && x >= b.minlon && x <= b.maxlon }).length : 0
  return [{ id: e.type[0] + e.id, n: e.tags.name ?? '', alt: e.tags.alt_name ?? e.tags.official_name ?? '', op: e.tags.operator ?? '', kind: e.tags.golf ?? e.tags['golf:type'] ?? '', holes: e.tags.holes ?? e.tags['golf:holes'] ?? '', town, at: [f5(c.lat), f5(c.lon)], box: b ? [b.minlat, b.minlon, b.maxlat, b.maxlon].map(f5) : null, drawn: inBox }]
})
mkdirSync('personal/courses/data', { recursive: true })
writeFileSync('personal/courses/data/uk-raw.json', '[\n' + courses.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
// Holes near Edinburgh, to test telling neighbouring courses apart.
writeFileSync('personal/courses/data/lothian-holes.json', '[\n' + holes.filter((h) => km(55.95, -3.1, ...h.t) < 60).map((h) => JSON.stringify(h)).join(',\n') + '\n]\n')
const named = courses.filter((c) => c.n)
if (named.length < 1500) throw new Error(`only ${named.length} courses: something is wrong`)
console.log(`named ${named.length}, with 9+ holes drawn ${named.filter((c) => c.drawn >= 9).length}, unnamed ${courses.length - named.length}`)
