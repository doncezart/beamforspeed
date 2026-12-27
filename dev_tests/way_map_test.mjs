// The way on the small map of Velocity UI (BeamForSpeedHud/way.js), without a browser. Run: node dev_tests/way_map_test.mjs
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
let failed = 0
const check = (ok, text) => { if (!ok) failed++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
class El {
  constructor(tag) { this.tag = tag; this.children = []; this.at = {}; this.sets = 0 }
  setAttribute(k, v) { this.at[k] = String(v); this.sets++ }
  appendChild(e) { this.children.push(e); e.parentNode = this }
  remove() { const p = this.parentNode; if (p) p.children.splice(p.children.indexOf(this), 1); this.parentNode = null }
  get lastElementChild() { return this.children[this.children.length - 1] }
}
let group = null
globalThis.window = globalThis
globalThis.document = { createElementNS: (_, tag) => new El(tag), querySelector: q => q.includes("velo-mm-road-clip") ? group : null }
new Function(readFileSync(join(dirname(fileURLToPath(import.meta.url)), "../policecommand/ui/modules/apps/BeamForSpeedHud/way.js"), "utf8"))()
const way = BeamForSpeedWay.create(), points = { points: [100, 200, 150.5, 260, 300, 400] }
way.feed(points); way.middle({ cx: 100, cy: 200 })
check(true, "that map is not there: nothing happens, no error")
group = new El("g"); const street = new El("path"); group.appendChild(street)
way.middle({ cx: 100, cy: 200 })
check(group.children.length === 3 && group.children[0] === street, "it is there: two lines on top of the streets")
check(group.children[2].at.d === "M0.0 0.0L50.5 60.0L200.0 200.0", "metres from the middle of its streets: " + group.children[2].at.d)
const before = group.children[2].sets
for (let i = 0; i < 50; i++) way.middle({ cx: 100, cy: 200 })
check(group.children[2].sets === before && group.children.length === 3, "nothing is touched while nothing changes")
way.middle({ cx: 90, cy: 190 })
check(group.children[2].at.d.startsWith("M10.0 10.0") && group.children[1].at.d === group.children[2].at.d, "the streets get another middle: the line moves with them")
group.appendChild(new El("path")); way.middle({ cx: 90, cy: 190 })
check(group.children.length === 4 && group.children[3].at.stroke === "#ff7a2f", "more streets come: the line is on top again")
const old = group; group = new El("g"); way.middle({ cx: 90, cy: 190 })
check(group.children.length === 2, "the map is made anew: the line is there again"); void old
way.feed({ points: false })
check(group.children.length === 0, "no way any more: the line is gone")
way.feed({ points: [1, 2, NaN, 4] }); way.feed({ points: [1, 2] }); way.feed(null); way.middle({}); way.middle(null)
check(group.children.length === 0, "nonsense draws nothing")
way.feed(points); way.destroy()
check(group.children.length === 0, "and it cleans up after itself")
console.log(failed ? failed + " FAILED" : "ALL OK"); process.exit(failed ? 1 : 0)
