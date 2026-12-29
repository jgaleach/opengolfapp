import { describe, expect, it } from 'vitest'
import { fillGaps, finalHoles, fitCard, golfCourseApiCard, nameScore, openGolfCard, pickCard, pickPlace, readPars, type Card, type MapHole } from './card'
const HOME = { lat: 55.907, lng: -3.2965 }
// Lengths OpenStreetMap gives for Baberton, holes 1-14 as imported; 15-18 from the yellow card.
const YARDS = [252, 491, 357, 292, 217, 350, 375, 163, 289, 330, 199, 455, 383, 108, 455, 415, 155, 375]
const PARS = [4, 5, 4, 4, 3, 4, 4, 3, 4, 4, 3, 4, 4, 3, 5, 4, 3, 4]
const map: MapHole[] = YARDS.map((yards, i) => ({ ref: i + 1, yards, parTag: null }))
const card = (pars: number[], source = 'x', yards: number[] | null = null): Card => ({ source, label: '', tees: [], holes: pars.map((par, i) => ({ number: i + 1, par, yards: yards?.[i] ?? null, si: null })) })
const NB = [4, 4, 4, 3, 4, 3, 4, 5, 5, 3, 5, 4, 4, 4, 3, 4, 4, 4]

describe('finding the course', () => {
  it('Ratho is the one near Edinburgh, not Tasmania', () => {
    const got = pickPlace('ratho', [{ name: 'Ratho Farm Golf Course', at: { lat: -42.37, lng: 147 } }, { name: 'Ratho Park Golf Club', at: { lat: 55.9216, lng: -3.3591 } }], HOME)
    expect(got?.name).toBe('Ratho Park Golf Club')
  })
  it('North Berwick matches the full club name, and not Berwick', () => {
    expect(nameScore('north berwick', 'The North Berwick Golf Club')).toBe(1)
    expect(pickPlace('north berwick', [{ name: 'Berwick-upon-Tweed Golf Club', at: { lat: 55.7, lng: -1.9 } }, { name: 'The North Berwick Golf Club', at: { lat: 56.06, lng: -2.75 } }], HOME)?.name).toContain('North Berwick')
  })
  it('gives nothing rather than a wrong name, and still finds a course abroad', () => {
    expect(pickPlace('muirfield', [{ name: 'Ratho Park', at: HOME }], HOME)).toBeNull()
    expect(pickPlace('ratho farm', [{ name: 'Ratho Farm Golf Course', at: { lat: -42.37, lng: 147 } }], HOME)?.name).toContain('Farm')
  })
})
describe('checking the card against the map', () => {
  it('accepts the right card', () => expect(pickCard([card(PARS)], map)?.fit.conflicts).toEqual([]))
  it("refuses another course's card and an all-par-4 one", () => {
    expect(pickCard([card(NB)], map)).toBeNull()
    expect(pickCard([card(Array(18).fill(4))], map)).toBeNull()
  })
  it('refuses a card that is short of holes or the wrong length', () => {
    expect(fitCard(card(PARS.slice(0, 9)), map)).toBeNull()
    expect(pickCard([card(PARS, 'x', YARDS.map((y) => y * 1.3))], map)).toBeNull()
  })
  it('of two cards at one club, takes the one whose lengths match', () => {
    const got = pickCard([card(PARS, 'other', YARDS.map((y) => y * 1.12)), card(PARS, 'this', YARDS.map((y) => y + 5))], map)
    expect(got?.card.source).toBe('this')
  })
})
describe('final pars', () => {
  it('typed pars win, then the card, then the map, then length', () => {
    expect(finalHoles(map, NB, card(PARS))[3]).toMatchObject({ par: 3, source: 'user' })
    expect(finalHoles(map, null, card(PARS)).map((h) => h.par)).toEqual(PARS)
    expect(finalHoles(map.map((m, i) => ({ ...m, parTag: PARS[i]! })), null, null)[1]).toMatchObject({ par: 5, source: 'osm' })
    const guess = finalHoles(map, null, null)
    expect(guess.every((h) => h.source === 'inferred')).toBe(true)
    expect(guess.filter((h, i) => h.par !== PARS[i]).map((h) => h.ref)).toEqual([15])
  })
  it('reads typed pars and refuses nonsense', () => {
    expect(readPars('454 434 434 / 434 435 434'.replace('454', '454'))).toHaveLength(18)
    expect(readPars('')).toBeNull()
    expect(() => readPars('45443443')).toThrow()
    expect(() => readPars('454434434434435432')).toThrow()
  })
})
describe('reading the sources', () => {
  it('OpenGolfAPI: hole and par; an empty or wrong-total card is ignored', () => {
    const raw = { course_name: 'NB', par: 71, scorecard: NB.map((par, i) => ({ hole: i + 1, par })) }
    expect(openGolfCard(raw)?.holes.map((h) => h.par)).toEqual(NB)
    expect(openGolfCard({ ...raw, par: 70 })).toBeNull()
    expect(openGolfCard({ par: null, scorecard: [] })).toBeNull()
  })
  it("GolfCourseAPI: longest men's tee first, partial stroke indexes dropped", () => {
    const holes = (n: number, si = true) => PARS.map((par, i) => ({ par, yardage: YARDS[i]! - n, handicap: si ? i + 1 : 1 }))
    const c = golfCourseApiCard({ club_name: 'B', course_name: 'B', tees: { female: [{}], male: [{ tee_name: 'Yellow', total_yards: 5700, holes: holes(20, false) }, { tee_name: 'White', total_yards: 6016, course_rating: 69.6, slope_rating: 126, par_total: 70, holes: holes(0) }] } })!
    expect(c.tees.map((t) => t.name)).toEqual(['White', 'Yellow'])
    expect(c.holes[1]).toEqual({ number: 2, par: 5, yards: 491, si: 2 })
    expect(c.tees[1]!.holes[0]!.si).toBeNull()
  })
})

describe('fillGaps', () => {
  const h = (ref: number, a: number, b: number, tag = '') => ({ ref, tee: { lat: 56, lng: a }, pin: { lat: 56, lng: b }, tag })
  it('adds edge holes that join on, not a neighbour with the same number', () => {
    const own = [h(1, 0, 0.005), h(4, 0.018, 0.022)]
    const others = [h(2, 0.006, 0.011, 'ours'), h(2, 0.05, 0.055, 'theirs'), h(3, 0.012, 0.017, 'ours'), h(9, 0.09, 0.1, 'theirs'), h(1, 0.001, 0.004, 'theirs')]
    const got = fillGaps(own, others)
    expect(got.map((x) => x.ref).sort()).toEqual([1, 2, 3, 4])
    expect(got.some((x) => x.tag === 'theirs')).toBe(false)
  })
})
