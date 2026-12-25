// The page after a chase, a traffic stop or a race, in the middle of the screen. Three steps, readable in 3 seconds: what happened and the money (huge),
// three or four numbers that matter for this kind of page (big), and everything else as small grey lines. No boxes: a soft dark shade carries it, the game goes on behind it.
// Plain DOM, no framework: the game page (ui/ui-vue/mods/beamforspeed/index.js) and the preview (dev_tests/bfs_preview.html?scene=res_escaped) use this file.
//
//   const page = BeamForSpeedResult.create(host, {fonts: "/ui/common/", onShown: shown => {}})
//   page.feed({on, how: "escaped" | "busted" | "fined" | "race", title, sub, money, rows: [{name, value, note}], groups: [{name, rows}], best: [{name, value}], key})
//   page.feed({on: false})   page.chase(true) when a chase begins   page.allow(false) while a menu is open: its time stands still   page.destroy()
//
// value is text or a number. Which numbers are the big ones: MAIN, looked up by name in rows and groups; what is missing is filled up from rows, in their order.
// Colours, type and keys: BeamForSpeedStyle/style.js. 1 em = 10 points here.
// What stands there is not said a second time below. A record gets a small tag (big number) or green (grey line). A group with a name and no rows is the sentence under the title.
// key: the name of the key that closes it. unit = "points" (freeplay, or what hud.js was told last): every sum on it is points, "1,250 pts". Freeplay without points
// (free = true, or window.BeamForSpeedFree, which hud.js sets): no sums on it at all.

;(function (root) {
  "use strict"

  const Z = root.BeamForSpeedStyle, STAY = 14000, BIG = 4, LINES = 4, CELLS = 5
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : [])
  const HOW = { escaped: "You got away", busted: "Busted", fined: "Fined", race: "Finished" } // the title when none is sent
  const MAIN = { // the numbers that matter, and how many there should be at least
    escaped: [3, "Time", "Top speed", "Police cars disabled", "Damage to police"], busted: [3, "Time", "Top speed", "Highest heat", "Police cars disabled"],
    fined: [0, "Top speed", "Laws broken", "Time"], race: [3, "Time", "Your top speed", "His top speed", "Their top speed"],
  }
  const CSS = `
.bfsr { position: absolute; left: 0; top: 0; width: 100%; height: 100%; display: flex; align-items: center; justify-content: center; text-align: center;
  line-height: 1.25; opacity: 0; visibility: hidden; pointer-events: none; transition: opacity .3s ease-in, visibility 0s linear .3s; }
.bfsr.on { opacity: 1; visibility: visible; transition: opacity .3s ease-out; }
.bfsr-in { position: relative; z-index: 0; flex: none; width: 96em; padding: 3em 4em 2.6em; transform: scale(.98); transition: transform .3s var(--ease); }
.bfsr.on .bfsr-in { transform: none; }
.bfsr-in::before { content: ""; position: absolute; z-index: -1; left: -26em; right: -26em; top: -13em; bottom: -13em;
  background: radial-gradient(ellipse 50% 50% at 50% 50%, rgba(8,10,13,.90) 0%, rgba(8,10,13,.86) 40%, rgba(11,13,16,.68) 60%, rgba(11,13,16,.32) 80%, rgba(11,13,16,.08) 93%, rgba(11,13,16,0) 100%); }
.bfsr-title { font: 400 3.8em/1.25 var(--race); text-transform: uppercase; white-space: nowrap; }
.bfsr.busted .bfsr-title { color: #ffe9e6; text-shadow: 0 0 .5em var(--danger), 0 0 1.4em rgba(255,69,58,.7); }
.bfsr-money { display: flex; justify-content: center; align-items: baseline; position: relative; margin-top: .1em; font-family: var(--race); line-height: 1.12; color: var(--cash); }
.bfsr-money::before { content: ""; position: absolute; z-index: -1; left: 50%; top: 50%; width: 92em; height: 21em; margin: -10.5em 0 0 -46em; background: radial-gradient(ellipse 50% 50% at 50% 50%, var(--cash), transparent 100%); opacity: .20; }
.bfsr-money s, .bfsr-money u { text-decoration: none; font-size: 8em; }
.bfsr-money em { font-style: normal; font-size: 3.4em; margin-left: .35em; }
.bfsr-money u { width: .93em; text-align: center; }
.bfsr-money u.thin { width: .36em; }
.bfsr-money.done u { width: auto; } /* it has stopped counting: the digits stand at their own distance */
.bfsr-say { font-size: 1.9em; color: var(--soft); margin-top: .35em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.bfsr-big { display: flex; justify-content: center; margin-top: 3.2em; }
.bfsr-big > div { flex: 0 1 23em; min-width: 0; padding: 0 1.2em; box-shadow: -1px 0 0 var(--line-high); }
.bfsr-big > div:first-child { box-shadow: none; }
.bfsr-big b { display: block; font: 400 2.7em/1.35 var(--race); white-space: nowrap; }
.bfsr-big > div > span { display: block; font-size: 1.6em; color: var(--soft); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.bfsr .bf-tag { margin-top: .6em; }
.bfsr-more { margin-top: 2em; font-size: 1.6em; line-height: 1.7; color: var(--soft); }
.bfsr-more p { margin: 0; white-space: nowrap; }
.bfsr-more i { font-style: normal; margin: 0 .55em; color: var(--faint); }
.bfsr-more .best { color: var(--good); }
.bfsr-foot { justify-content: center; margin-top: 2.4em; }
.bfsr .bfsr-time { width: 12em; height: .4em; border-radius: .2em; background: var(--ghost); overflow: hidden; }
.bfsr-time i { display: block; width: 100%; height: 100%; background: var(--soft); transform-origin: 0 50%; animation: bfsr-run ${STAY}ms linear forwards; }
.bfsr.still .bfsr-time i { animation-play-state: paused; }
.bfsr.on .late { animation: bfsr-in .3s ease-out backwards; }
@keyframes bfsr-run { to { transform: scaleX(0); } }
@keyframes bfsr-in { from { opacity: 0; transform: translateY(.6em); } to { opacity: 1; transform: none; } }
`
  const el = (cls, tag, parent, text) => { const e = document.createElement(tag || "div"); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; if (parent) parent.appendChild(e); return e }
  const commas = Z.commas
  const show = v => (typeof v === "number" ? (Number.isFinite(v) ? (v < 0 ? "-" : "") + commas(Math.abs(Number.isInteger(v) ? v : Math.round(v * 10) / 10)).replace(/(\.\d*).*/, "$1") : "") : v === undefined || v === null ? "" : String(v))
  const record = r => !!r && (r.record === true || /record/i.test(r.note || ""))
  const same = s => String(s || "").trim().toLowerCase()

  // points: the sums somebody else wrote into the rows, "$340" > "340 pts"
  function inPoints(d) {
    const one = r => r && Object.assign({}, r, { name: Z.sums(typeof r.name === "string" ? r.name.replace(/^Money\b/, "Points") : r.name), value: Z.sums(r.value), note: Z.sums(r.note) }), rows = l => list(l).map(one)
    return Object.assign({}, d, { title: Z.sums(d.title), rows: rows(d.rows), best: rows(d.best), groups: list(d.groups).filter(Boolean).map(g => Object.assign({}, g, { name: Z.sums(g.name), rows: rows(g.rows) })) })
  }
  // freeplay: the same page without anything that is counted in money
  function noMoney(d) {
    const keep = r => r && !/^\s*[-+\u2013]?\s*\$/.test(String(r.value)), clean = r => (r.note && /\$\s*\d/.test(r.note) ? Object.assign({}, r, { note: "" }) : r), rows = l => list(l).filter(keep).map(clean)
    return Object.assign({}, d, { money: null, rows: rows(d.rows), best: rows(d.best), groups: list(d.groups).filter(Boolean).map(g => { const all = list(g.rows), left = rows(all); return Object.assign({}, g, { rows: left, name: all.length && !left.length ? "" : g.name }) }) })
  }

  // What is big, what is the sentence, what is grey. Plain data, so it can be tested without a page.
  // Gives {main: [{name, value, note, best}], say: text, lines: [[{name, value, note, best}]]}
  function sort(d) {
    const [least, ...names] = MAIN[d.how] || MAIN.escaped, m = Number(d.money), cash = m ? Z.sum(Math.abs(m)) : null
    const ok = r => r && r.name && show(r.value) !== "" && !(cash && !r.note && show(r.value) === cash) // a prize or a fine is the money above
    const cell = r => ({ name: String(r.name), value: show(r.value), note: r.note && !/record/i.test(r.note) ? String(r.note) : "", best: record(r) })
    const rows = list(d.rows).filter(ok), groups = list(d.groups).map(g => ({ name: g && g.name ? String(g.name) : "", rows: list(g && g.rows).filter(ok) })), all = rows.concat(...groups.map(g => g.rows))
    const main = [], said = new Set()
    const say = [groups.filter(g => g.name && !g.rows.length).map(g => g.name).join(". ")]
    if (d.how === "fined") { // what it was for, as a sentence
      const laws = (groups.find(g => /law/i.test(g.name)) || { rows: [] }).rows.filter(r => !/^fine/i.test(r.name))
      say.push(laws.slice(0, 3).map(r => r.name + (r.note ? " " + r.note : Number(r.value) > 1 ? " x" + show(r.value) : "")).join(", ") + (laws.length > 3 ? " and " + (laws.length - 3) + " more" : ""))
      for (const r of laws.slice(0, 3)) said.add(same(r.name))
      if (laws.length === 1 && !(Number(laws[0].value) > 1)) said.add("laws broken")
    }
    const big = r => { if (r && main.length < BIG && !said.has(same(r.name))) { said.add(same(r.name)); main.push(cell(r)) } }
    for (const n of names) big(all.find(r => same(r.name) === same(n)))
    for (const r of rows) if (main.length < least && !/^rival$/i.test(r.name)) big(r)
    const rest = list_ => list_.filter(r => !said.has(same(r.name)) && said.add(same(r.name))).map(cell), lines = []
    const totals = new Map(groups.map(g => [g, rows.find(r => same(r.name) === same(g.name) && !said.has(same(r.name)))])) // "Laws broken 31" stands in front of the laws
    for (const r of totals.values()) if (r) said.add(same(r.name))
    const inGroup = new Set([].concat(...groups.map(g => g.rows.map(r => same(r.name)))))
    const lone = rest(list(d.best).filter(b => ok(b) && record(b) && !inGroup.has(same(b.name)) && !rows.some(r => same(r.name) === same(b.name)))), own = rest(rows.filter(r => !inGroup.has(same(r.name)))).concat(lone)
    if (own.length) lines.push(own)
    for (const g of groups) { const l = rest(g.rows), t = totals.get(g); if (t) l.unshift(cell(t)); if (l.length) lines.push(l) }
    for (let i = 0; i < lines.length; i++) { // short and calm: the first of each group, records always, and small groups share a line
      while (lines[i].length > CELLS) { const k = lines[i].map(r => r.best).lastIndexOf(false); lines[i].splice(k < 1 ? CELLS : k, 1) }
      if (i && lines[i - 1].length + lines[i].length <= CELLS) { lines[i - 1].push(...lines[i]); lines.splice(i--, 1) }
    }
    while (lines.length > LINES) { let k = lines.length - 1; while (k > 0 && lines[k].some(r => r.best)) k--; lines.splice(k || LINES, 1) } // a line with a record stays
    return { main, say: say.filter(Boolean).join(". "), lines }
  }

  function create(host, opts) {
    opts = opts || {}
    const style = el("", "style", host)
    style.textContent = Z.CSS + CSS
    const box = el("bf bfsr", "div", host)
    let on = false, allowed = true, chased = false, left = 0, since = 0, timer = 0, count = 0, dead = false, D = null
    const now = () => root.performance.now()
    Z.fonts(opts.fonts, () => { if (D) fit() })
    function resize() {
      const h = host.clientHeight || root.innerHeight, em = Math.min(h / 1080, (host.clientWidth || root.innerWidth) / 1500) * 10
      box.style.fontSize = em + "px"; box.style.setProperty("--u", em / 10 + "px")
      if (D) fit()
    }

    let money, title, big, more, page
    function cash(v) { // with a cell for each digit, like all numbers that change
      money.textContent = ""
      const pts = Z.unit() === "points", sign = (v < 0 ? "–" : D.money > 0 ? "+" : "") + (pts ? "" : "$")
      if (sign) el("", "s", money, sign)
      for (const ch of commas(Math.abs(Math.round(v)))) el(ch === "," ? "thin" : "", "u", money, ch)
      if (pts) el("", "em", money, "PTS")
    }
    function build() {
      const m = Number(D.money)
      D.sorted = sort(D)
      box.classList.toggle("busted", D.how === "busted")
      box.textContent = ""
      page = el("bfsr-in", "div", box)
      title = el("bfsr-title", "div", page, Z.calm(D.title || HOW[D.how] || HOW.escaped))
      money = el("bfsr-money", "div", page)
      money.style.setProperty("--cash", m > 0 ? Z.C.good : Z.C.danger)
      if (D.money === undefined || D.money === null || !Number.isFinite(m) || !Math.round(m)) money.remove(); else cash(m)
      if (D.sorted.say) el("bfsr-say", "div", page, D.sorted.say)
      big = el("bfsr-big late", "div", page)
      if (!D.sorted.main.length) big.remove()
      for (const r of D.sorted.main) { const cell = el("", "div", big); el("", "b", cell, r.value); el("", "span", cell, r.name); if (r.best) el("bf-tag new", "div", cell, "New record") }
      more = el("bfsr-more late", "div", page); more.style.animationDelay = ".12s"
      const foot = el("bfsr-foot bf-keys late", "div", page); foot.style.animationDelay = ".24s"
      if (D.key) { const k = el("", "span", foot); el("bf-key", "b", k, Z.calm(String(D.key).toUpperCase())); el("", "span", k, "Close") }
      el("", "i", el("bfsr-time", "div", foot))
      fit()
    }
    // One grey line for each group. What does not fit into its line is left out, records last: this is the part nobody has to read
    function fit() {
      const shrink = (e, most, from) => { let k = from; e.style.fontSize = k + "em"; while (k > from * 0.45 && e.scrollWidth > most() + 1) e.style.fontSize = (k -= from * 0.05) + "em" }
      if (money.isConnected) { money.style.fontSize = "1em"; const w = money.scrollWidth, most = page.clientWidth * 0.9; if (w > most) money.style.fontSize = (most / w).toFixed(3) + "em" }
      shrink(title, () => title.clientWidth, 3.8)
      if (big.isConnected) { // the numbers all get the same size
        const cells = [...big.children], least = Math.min(...cells.map(cell => { const b = cell.firstChild; shrink(b, () => b.clientWidth, 2.7); return parseFloat(b.style.fontSize) }))
        for (const cell of cells) cell.firstChild.style.fontSize = least + "em"
      }
      more.textContent = ""; more.style.display = D.sorted.lines.length ? "" : "none"
      for (const line of D.sorted.lines) {
        const p = el("", "p", more), in_ = el("", "span", p); let cells = line
        const paint = () => { in_.textContent = ""; cells.forEach((r, i) => { if (i) el("", "i", in_, "·"); el(r.best ? "best" : "", "span", in_, r.name + " " + r.value + (r.note ? " (" + r.note + ")" : "") + (r.best ? ", record" : "")) }) }
        paint()
        while (cells.length > 1 && in_.offsetWidth > p.clientWidth) { const at = cells.map(r => r.best).lastIndexOf(false); cells = cells.filter((_, i) => i !== (at < 1 ? cells.length - 1 : at)); paint() }
      }
    }

    function clock() { // its time stands still while a menu is open
      clearTimeout(timer)
      if (on && allowed) { since = now(); timer = setTimeout(away, left) }
    }
    function away() {
      clearTimeout(timer); root.cancelAnimationFrame(count)
      if (!on) return
      on = false; D = null
      box.classList.remove("on")
      if (opts.onShown) opts.onShown(false)
    }
    function open(d) {
      const again = on
      if (d.unit) Z.unit(d.unit)
      if (Z.unit() === "points") d = inPoints(d)
      else if (d.free || d.free !== false && root.BeamForSpeedFree) d = noMoney(d)
      D = Object.assign({}, d)
      left = STAY
      build()
      box.classList.remove("still")
      if (!again) { on = true; void box.offsetWidth; if (allowed) box.classList.add("on"); if (opts.onShown) opts.onShown(true) }
      clock()
      const to = Number(d.money) || 0, from = now() + 200
      root.cancelAnimationFrame(count)
      if (money.isConnected && Math.abs(to) > 9 && !again) {
        const run = () => { if (!on) return; const k = Math.min(1, Math.max(0, (now() - from) / 800)); cash(to * (1 - Math.pow(1 - k, 3))); if (k < 1) count = root.requestAnimationFrame(run); else money.classList.add("done") }
        run()
      } else money.classList.add("done")
    }

    root.addEventListener("resize", resize)
    resize()
    return {
      feed(d) { if (dead || !d || typeof d !== "object") return; if (d.on === false || !d.on) away(); else open(d) },
      chase(yes) { yes = !!yes; if (yes && !chased) away(); chased = yes },
      allow(yes) {
        yes = yes !== false
        if (yes === allowed) return
        allowed = yes
        if (!on) return
        if (!yes) left = Math.max(1500, left - (now() - since))
        box.classList.toggle("on", yes); box.classList.toggle("still", !yes)
        clock()
      },
      resize,
      info: () => { // how far the middle of the page is from the middle of the screen, in px
        const p = on && page.getBoundingClientRect(), h = host.getBoundingClientRect()
        return { on, off: p ? [p.left + p.width / 2 - h.left - h.width / 2, p.top + p.height / 2 - h.top - h.height / 2] : null, height: p ? p.height / parseFloat(box.style.fontSize) * 10 : 0, main: D ? D.sorted.main.length : 0 }
      },
      destroy() { away(); dead = true; root.removeEventListener("resize", resize); box.remove(); style.remove() },
    }
  }

  root.BeamForSpeedResult = { create, sort, show, noMoney, inPoints }
})(typeof window !== "undefined" ? window : globalThis)
