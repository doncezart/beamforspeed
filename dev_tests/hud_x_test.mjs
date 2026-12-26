// Round X without a browser: the pump, the panels at the bottom, the alert of an event, the interceptor that is no roadblock. Run: node dev_tests/hud_x_test.mjs
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
let clock = 1000, frames = [], all = 0, failed = 0
const check = (ok, text) => { all++; if (!ok) failed++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const made = []
function element(tag) {
  const calls = []
  const c = new Proxy({ canvas: null }, { get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : k === "createRadialGradient" || k === "createLinearGradient" ? (...a) => { if (a.some(v => !(v === v))) throw new Error("not a number in a gradient"); return { addColorStop() {} } }
    : (...a) => { for (const v of a) if (typeof v === "number" && v !== v || v === undefined && k !== "clearRect") throw new Error("not a number in " + String(k)); if (k === "clearRect") calls.length = 0; calls.push([k, ...a]) }, set: (t, k, v) => { t[k] = v; return true }, has: () => true })
  const el = { tag, style: {}, children: [], appendChild(e) { this.children.push(e) }, insertBefore() {}, remove() {}, getContext: () => c, calls, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 }
  made.push(el); return el
}
globalThis.window = globalThis
globalThis.document = { createElement: element, fonts: null, body: null }
globalThis.Path2D = class { moveTo() {} lineTo() {} }
globalThis.addEventListener = globalThis.removeEventListener = () => {}
globalThis.requestAnimationFrame = f => frames.push(f); globalThis.cancelAnimationFrame = () => {}
Object.defineProperty(globalThis, "performance", { value: { now: () => clock }, configurable: true })
const base = join(dirname(fileURLToPath(import.meta.url)), "../policecommand/ui/modules/apps/")
for (const f of ["BeamForSpeedStyle/style.js", "BeamForSpeedHud/hud.js", "BeamForSpeedHud/result.js", "PoliceChaseHud/hud.js"]) new Function(readFileSync(join(base, f), "utf8"))()
const Z = BeamForSpeedStyle, hud = BeamForSpeedHud.create(element("div"), {}), big = PoliceChaseHud.create(element("div"), { now: () => clock })
const part = n => made.find(e => e.part === n), words = n => part(n).calls.filter(c => c[0] === "fillText").map(c => c[1]).join("")
const run = (ms, data, each) => { for (let t = 0; t < ms; t += 16) { clock += 16; if (each) each(t); if (data && t % 64 === 0) data(t); const f = frames; frames = []; f.forEach(g => g()) } }
const msg = o => ({ on: true, money: 1250, nitro: {}, fuel: {}, marks: [], ...o })


const me = v => ({ x: 0, y: 0, h: 0, v, vx: 0, vy: v }), police = o => ({ v: 1, on: true, t: 9, st: "pursuit", me: me(20), units: [], blocks: [], news: [], warn: [], count: {}, heat: { l: 1, p: 0.2, top: 1, n: "x" }, ...o })
const quiet = o => ({ v: 1, on: true, idle: true, st: "idle", t: 1, me: me(0), units: [], blocks: [], news: [], warn: [], count: {}, ...o })
const off = n => part(n).style.display === "none"

console.log("The pump")
const pump = o => ({ title: "Gas station", part: 0.3, litres: 0, cost: 0, price: 1.6, key: "T", on: false, full: false, broke: false, left: 0.3, electric: false, low: false, ...o }), prompt = { text: "Hold {key} to refuel, $68", key: "T" }
run(300, () => hud.feed(msg({ fuel: { left: 0.3, electric: false, low: false }, prompt }))); check(off("pump") && !off("prompt"), "only the gauge in hud.fuel: no panel, the ordinary line is there")
run(300, () => hud.feed(msg({ fuel: pump(), prompt }))); check(!off("pump") && off("prompt") && ["Gas station", "$1.60 / L", "0.0", "0.00", "Hold", "T", "to fill up", "30"].every(w => words("pump").includes(w)), "at the pump: " + words("pump") + ", and not the ordinary line as well")
const seen = [], cost = () => Number(/L\D*?([\d.]+)\$/.exec(words("pump").replace(/^.*?\/ L/, ""))?.[1])
let L = 0; run(2000, t => { L = t / 1000 * 3; hud.feed(msg({ fuel: pump({ on: true, part: 0.3 + L / 62, litres: L, cost: L * 1.6 }) })) }, () => seen.push(cost()))
const steps_ = seen.filter(Number.isFinite), jumps = steps_.slice(1).map((v, i) => v - steps_[i])
check(steps_.length > 100 && Math.min(...jumps) >= 0 && Math.max(...jumps) < 0.25 && new Set(steps_).size > 90, `the price runs up smoothly: ${new Set(steps_).size} different sums in 2 s, the largest step $${Math.max(...jumps).toFixed(2)}`)
check(words("pump").includes("Let go of") && words("pump").includes("to stop"), "while he holds it: how to stop")
run(900, () => hud.feed(msg({ fuel: pump({ part: 0.3 + L / 62, litres: L, cost: L * 1.6 }) }))); check(words("pump").includes("to go on") && words("pump").includes((L * 1.6).toFixed(2)), "he lets go half-way: it stands at $" + (L * 1.6).toFixed(2) + ", and he may go on")
run(300, () => hud.feed(msg({ fuel: pump({ part: 1, litres: 43, cost: 68.8, full: true }) }))); check(words("pump").includes("Tank full") && !words("pump").includes("Hold"), "full")
run(300, () => hud.feed(msg({ fuel: pump({ part: 0.4, litres: 5, cost: 8, broke: true, on: true }) }))); check(words("pump").includes("Not enough money"), "no money left")
run(300, () => hud.feed(msg({ free: true, unit: "points", fuel: pump({ litres: 5, cost: 8 }) }))); check(words("pump").includes("PTS") && words("pump").includes("1.60 pts / L") && !words("pump").includes("$"), "freeplay: points")
run(300, () => hud.feed(msg({ free: true, fuel: pump({ litres: 5, cost: 8 }) }))); check(!/[$]|PTS|pts/.test(words("pump")), "free without points: no sum")
run(300, () => hud.feed(msg({ fuel: pump({ electric: true, title: undefined }) }))); check(words("pump").includes("Charging") && words("pump").includes("kWh"), "electric: kWh")
run(300, () => hud.feed(msg({ fuel: { left: 0.4 }, pump: pump() }))); check(!off("pump"), "sent apart as hud.pump: the same")
run(300, () => hud.feed(msg({ fuel: pump({ litres: "x", cost: null, part: undefined, price: undefined, key: undefined }) }))); check(!off("pump"), "strange numbers: nothing breaks")
run(300, () => hud.feed(msg({ fuel: { left: 0.4, electric: false, low: false } }))); check(off("pump"), "he drives off: gone")
const S_ = PoliceChaseHud.carState; check(S_(msg({ fuel: pump({ left: undefined, part: 0.55 }) })).fuel.left === 0.55 && S_(msg({ fuel: pump({ left: 0.42 }) })).fuel.left === 0.42 && S_(msg({ fuel: {}, full: 0.7 })).fuel.left === 0.7, "the gauge of the dial reads the same table: left, else part, else full")

console.log("The panels at the bottom")
const SW = (n, pick) => ({ controlsKey: "rbracket", controlsNextKey: "lbracket", controls: [["ESC", "Sport"], ["ABS", "Off"], ["DRIVE", "4WD"], ["RANGE", "High"], ["DIFF F", "Open"], ["DIFF R", "Locked"], ["LAUNCH", "Off"]].slice(0, n).map((p, i) => ({ id: p[0], name: p[0], state: p[1], tone: "", pick: i === pick })) })
const PW = (n, pick, have = 1) => ({ powersKey: "y", powersNextKey: "u", powers: ["oil", "smoke", "jammer", "pulse"].slice(0, n).map((id, i) => ({ id, name: id, icon: id, ready: 1, count: have, max: 2, pick: i === pick })) })
// The slab is the first rounded shape. Nothing stands beyond it, it is as wide as what is in it, and nothing is tilted
function frame(n) {
  const k = part(n).calls, i = k.findIndex(c => c[0] === "fill"), box = k.slice(0, i).filter(c => ["moveTo", "lineTo", "arcTo", "quadraticCurveTo", "roundRect"].includes(c[0])), xs = box.flatMap(c => c[0] === "roundRect" ? [c[1], c[1] + c[3]] : [c[1], c[0] === "arcTo" || c[0] === "quadraticCurveTo" ? c[3] : c[1]])
  const at = k.filter(c => c[0] === "fillText").map(c => c[2]), x = Math.min(...xs)
  return { x, w: Math.max(...xs) - x, l: Math.min(...at), r: Math.max(...at), things: at.length, tilted: k.some(c => c[0] === "transform") }
}
const sizes = {}
for (const n of [1, 2, 4, 7]) for (const pick of [0, n - 1]) {
  run(200, () => { big.feed(quiet()); big.car(msg({ ...SW(n, pick), ...PW(Math.min(4, n), Math.min(3, pick)) })) })
  for (const p of ["controls", "powers"]) { const f = frame(p); (sizes[p] = sizes[p] || {})[n] = f.w; if (!(f.x >= 0 && f.x + f.w <= (p === "powers" ? 300 : 384) && f.things && !f.tilted && f.l > f.x && f.r < f.x + f.w)) check(false, p + " with " + n + ": " + JSON.stringify(f)) }
}
check(sizes.controls[1] < sizes.controls[2] && sizes.controls[2] < sizes.controls[4] && sizes.powers[1] < sizes.powers[2] && sizes.powers[2] < sizes.powers[4], "as wide as what is in them: " + JSON.stringify(sizes) + "; nothing goes beyond, nothing is tilted")
{ const a = frame("controls"), b = frame("powers"); check(a.x === 2 && b.x + b.w === 298, "they begin next to the map and end next to the speedometer") }
run(200, () => { big.feed(police()); big.car(msg({ ...SW(2, 0) })) }); { const f = frame("near"); check(f.x === 2, "the police above them begin at the same place: " + JSON.stringify(f)) }

console.log("An event appears")
const event = { n: 40, kind: "event", title: "Drunk driver", text: "STOP HIM BEFORE HE HITS SOMEBODY", tone: "info" }
run(300, () => { big.feed(quiet()); big.car(msg({})) }); run(700, () => { big.feed(quiet()); big.car(msg({ alert: event })) })
check(words("alert") === "Drunk driverStop him before he hits somebody" && big.info().top.alert[0] < 60, "at the top: " + words("alert"))
run(2500, () => { big.feed(quiet()); big.car(msg({ alert: event })) }); check(!!big.info().top.alert, "3.2 s: still there"); run(8000, () => { big.feed(quiet()); big.car(msg({ alert: event })) }); check(!big.info().top.alert, "then gone")
big.car(msg({ alert: { ...event, n: 41 } })); run(400, () => big.feed(quiet())); big.car(msg({ alert: { n: 42, text: "OUT OF FUEL", tone: "danger" } })); run(500, () => big.feed(quiet())); check(words("alert").startsWith("Out of fuel"), "danger does not wait for it")
run(3000, () => big.feed(quiet())); big.car(msg({ news: { n: 1, kind: "event", title: "Breakdown", text: "Somebody needs a push" } })); run(400, () => big.feed(quiet())); check(words("alert").startsWith("Breakdown"), "sent as hud.news: the same")

run(3000, () => { big.feed(quiet()); big.car(msg({})) })
{ const ev = { title: "Accident", text: "Hospital: 1.2 km", info: "You are driving somebody to the hospital.", left: 74, part: 0.4, tone: "bad" }
  big.car(msg({ alert: { n: 50, kind: "event", title: "Accident", text: "You can stop and help" } })); run(300, () => big.feed(quiet()))
  run(2600, () => { big.feed(quiet()); big.car(msg({ event: ev })) }); check(words("event").startsWith("Accident") && words("event").includes("1:14") && words("event").includes("You are driving") && !big.info().top.alert, "the running event: one line in the middle, what it is about below it, its offer is gone: " + words("event"))
  run(7000, () => { big.feed(quiet()); big.car(msg({ event: ev })) }); const T = big.info().top.event; check(!words("event").includes("You are driving") && T[1] - T[0] < 40, "after some seconds only the line: " + words("event"))
  run(900, () => { big.feed(quiet()); big.car(msg({ event: { ...ev, text: "Thank you!" }, alert: { n: 51, text: "Thank you!" } })) }); check(!big.info().top.alert, "not said twice")
  run(900, () => { big.feed(quiet()); big.car(msg({})) }); check(!big.info().top.event, "over: away")
  big.car(msg({ alert: { n: 52, kind: "event", title: "Breakdown", text: "You can push it" } })); run(1700, () => big.feed(quiet())); const was = big.info().top.alert; run(700, () => { big.feed(quiet()); big.car(msg({ passed: true })) }); const still = big.info().top.alert; run(9000, () => { big.feed(quiet()); big.car(msg({})) }); check(was && still && !big.info().top.alert, "whoever drives on may still read it to the end, then it goes") }
console.log("The interceptor")
const names = () => made.filter(e => !e.part).map(e => e.calls.filter(c => c[0] === "fillText").map(c => c[1]).join("")).join("|")
run(6000, () => big.feed(quiet()))
let last_; const site = k => [{ k, x: 0, y: 95, h: 0, w: 5 }], W = l => l.map(k => ({ k, l: 0.7, a: 0, d: 95 }))
run(600, () => big.feed(last_ = police({ me: { ...me(0) }, blocks: site("block"), warn: W(["chaser", "block"]) }))); check(last_.blocks[0].k === "chaser" && names().includes("Interceptor") && !names().includes("Roadblock"), "sent as a roadblock, but its warning says interceptor: one sign, the right one")
run(300, () => big.feed(last_ = police({ me: me(0), blocks: site("block"), warn: [] }))); check(last_.blocks[0].k === "chaser", "it stays one when the warning is over")
run(300, () => big.feed(last_ = police({ me: me(0), blocks: site("chaser"), warn: W(["chaser"]) }))); check(last_.blocks[0].k === "chaser", "sent as k = chaser: the same")
run(300, () => big.feed(quiet())); run(300, () => big.feed(last_ = police({ me: me(0), blocks: site("block"), warn: W(["block"]) }))); check(last_.blocks[0].k === "block" && names().includes("Roadblock"), "a real roadblock in the next chase stays a roadblock")
check(!big.info().faults, "no drawing failed: " + JSON.stringify(big.info().faults))
console.log(all + " checks, " + failed + " failed")
process.exit(failed ? 1 : 0)
