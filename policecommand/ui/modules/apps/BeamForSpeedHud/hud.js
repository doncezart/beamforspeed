// What only Beam for Speed has: money, the running job, small rewards for good driving, the race or the event the player is in, what the key does here,
// the menu of a repair garage, the phone, the black sheet (garages, the mechanic).
// Nitrous, fuel, lamps, damage, places, directions (route), powers, effects of speed and the alerts are drawn by the big display (PoliceChaseHud/hud.js), which gets the same data.
// Plain JavaScript without any framework: the game page (ui/ui-vue/mods/policecommand/index.js) and the preview (dev_tests/bfs_preview.html)
// use this file. It only defines window.BeamForSpeedHud. What it is fed with comes from beamforspeed/main.lua, send().
//
//   const hud = BeamForSpeedHud.create(element, {fonts: "/ui/common/", onShown: shown => {}})
//   hud.feed(data)   hud.key("T")   hud.units("metric" | "imperial")   hud.allow(false) while a menu is open   hud.chase(true) during a chase   hud.destroy()
//   data.rewards, race, event, prompt: dev_tests/INTERFACES.md, Round J. prompt is the old text with {key} in it, or {text, key, part}. What is missing takes no room
//   data.phone = nil | {title, rows = {{text, note, icon, off}}, at = 1.., time = "14:05", hold = 0..1 (how far the action key is held: fills the chosen row), use = "t" the action key,
//                key = "o" opens and closes it, say = "Mechanic: on my way": shown as a call for some seconds}
//   data.car = {level 0..10, part 0..1 of the next one}: how well the police know this car. Nothing at level 0
//   data.unit = "points" (freeplay): every sum is points, "1,250 pts", also in the sentences of others. data.free without it: no sums at all
//   data.card = the panel beside a racer's car {id, name, style, his, mine, kind, kindKey, go, goKey, dare}, its place comes with hud.pose(p), p[7..10]: see carcard.lua
//   data.target = a money transport nearby, data.rewards.items / mult / chain = what is running right now: dev_tests/INTERFACES.md, Round W
//   data.fuel (or data.pump) = {title, part 0..1, litres, cost, price, key, on, full, broke} while he stands at a pump: dev_tests/INTERFACES.md, Round X
//   data.fade = 0..1: black over the whole page. It goes away by itself when nothing is sent any more
//   (stop and law are drawn by the big display, at the top and where the reasons for the heat stand)
//
// Sizes are in points like in the big display: 1080 points = the height of the screen. The top right belongs to the player: money, below it a card for each thing
// that is going on (race or event, job), below that what was paid. The garage menu is on the left above the map, the key's text in the lower middle.

;(function (root) {
  "use strict"

  // colours, type, corners and signs of all screens: BeamForSpeedStyle/style.js
  const Z = root.BeamForSpeedStyle, { C, tint, text, width, fit, digits, bar: meter, icon, calm, commas } = Z
  const INK = C.ink, SOFT = C.soft, FAINT = C.faint, GHOST = C.ghost, EDGE = C.line, ACCENT = C.accent, RED = C.danger, GREEN = C.good
  const STRONG = Z.FACE.strong, RACE = Z.FACE.race, { slab, steps, loud } = Z
  const { min, max, round, floor, ceil, abs, exp, hypot, atan2 } = Math
  const clamp = (v, a, b) => (v < a ? a : v > b ? b : v)
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : [])

  const panel = (c, x, y, w, h, r) => Z.panel(c, x, y, w, h, r)
  // "1.4 km", "12 s left": the number in cells, the words after it. Right aligned, gives back where it begins
  function measure(c, s, right, y, size, color) {
    const m = /^([\d.,:]+)\s*(.*)$/.exec(s)
    if (!m) { text(c, s, right, y, size - 2, color, "right"); return right - width(c, s, size - 2) }
    const w = m[2] ? text(c, m[2], right, y, 16, SOFT, "right") + 5 : 0
    return right - w - digits(c, m[1], right - w, y, size, color, "right")
  }
  // "Tap {key} next    Hold {key} buy": words and keys in one line. Gives back where it ends
  function keyed(c, line, name, x, y, size, color, high, ask) {
    line.split("{key}").forEach((part, i) => { if (i) { const w = Z.keyWide(c, name, high); Z.key(c, name, x + w / 2, y - size * 0.35, high, ask); x += w } x += text(c, part, x, y, size, color) })
    return x
  }

  // Which of the newest rewards are new: n = how many. The list may have the newest one first or last, the old list tells
  const alike = (a, b) => !!a && !!b && a.text === b.text && a.value === b.value && a.money === b.money
  function fresh(was, is, n) {
    n = min(n, is.length)
    const same = (a, b) => a.length > 0 && a.every((e, i) => alike(e, b[i]))
    const first = same(is.slice(n), was) && !same(is.slice(0, is.length - n), was.slice(-(is.length - n)))
    return first ? is.slice(0, n).reverse() : is.slice(is.length - n)
  }

  // -------------------------------------------------------------------------------------------------------------------------------
  // The phone: a smartphone that stands to the right of the car. Two canvases in one box that only is moved: the frame, painted once, and the screen,
  // painted when something on it changes. Rows, keys, signs and colours are the ones of every other screen
  // -------------------------------------------------------------------------------------------------------------------------------

  const PW = 256, PH = 510, RIM = 6, SWI = PW - 2 * RIM, SHI = PH - 2 * RIM, FOOT = 30 // the phone, its frame, its screen, the air below it. Points
  const ROWS = 8, ROWH = 46, ROWTOP = 80, CALL = 4500 // rows at once (phone.lua has no more than 8), a list that is longer scrolls; ms a call stays
  function Phone(box) {
    const el = document.createElement("div")
    el.style.cssText = "position:absolute;left:0;top:0;will-change:transform;visibility:hidden;"
    box.appendChild(el)
    const glow = document.createElement("div") // the light of its screen on the scene around it
    glow.style.cssText = "position:absolute;inset:0;"; el.appendChild(glow)
    const sheet = () => { const k = document.createElement("canvas"); k.style.cssText = "position:absolute;left:0;top:0;"; el.appendChild(k); return { el: k, c: k.getContext("2d"), was: null } }
    const body = sheet(), glass = sheet()
    let P = null, go = 0, wide = 0, z = 1, S = 1, H = 0, last = "", lastAt = null, held = 0, say = "", sayAt = -1e9, sayN = null, scroll = 0, pickY = 0

    function paintBody() {
      const c = body.c
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, body.el.width, body.el.height); c.setTransform(z, 0, 0, z, 0, 0)
      Z.rr(c, 0.5, 0.5, PW - 1, PH - 1, 36); c.fillStyle = "#07090b"; c.fill()
      c.save(); c.clip(); Z.light(c, PW * 0.5, -20, 330, ACCENT, 0.34, 0.75); Z.light(c, PW * 0.5, PH + 40, 260, C.ice, 0.12, 0.6); c.restore() // a dark screen with a lamp above it
      Z.rr(c, RIM / 2, RIM / 2, PW - RIM, PH - RIM, 33); c.strokeStyle = "#000"; c.lineWidth = RIM; c.stroke()
      Z.rr(c, 0.75, 0.75, PW - 1.5, PH - 1.5, 35); const edge = c.createLinearGradient(0, 0, 0, PH); edge.addColorStop(0, "rgba(255,214,190,.75)"); edge.addColorStop(0.3, "rgba(255,255,255,.22)"); edge.addColorStop(1, "rgba(255,255,255,.14)")
      c.strokeStyle = edge; c.lineWidth = 1.5; c.stroke()
      c.beginPath(); c.arc(PW / 2, 21, 5.5, 0, 7); c.fillStyle = "#000"; c.fill()
      Z.rr(c, PW / 2 - 42, PH - 15, 84, 4, 2); c.fillStyle = SOFT; c.fill()
    }

    // the keys, on one line in the middle
    function hints(c, parts, y) {
      const high = 20, one = ([k, b]) => Z.keyWide(c, k, high) + 6 + width(c, b, 14), sum = parts.reduce((n, p) => n + one(p), 0) + 14 * (parts.length - 1)
      let x = (SWI - sum) / 2
      for (const [k, b] of parts) { const w = Z.keyWide(c, k, high); Z.key(c, k, x + w / 2, y - 5, high); text(c, b, x + w + 6, y, 14, SOFT); x += w + 6 + width(c, b, 14) + 14 }
    }

    function paintGlass(t, call) {
      const rows = P ? P.rows : [], n = rows.length, at = P ? P.at : 0, off = round(scroll * 10) / 10, py = round(pickY * 10) / 10
      const secs = call ? floor((t - sayAt) / 1000) : 0
      const state = call ? ["c", say, secs, P.time, P.key].join("|") : [P.title, P.time, P.use, P.key, at, off, py, round(held * 100), ...rows.map(r => r.text + "/" + r.note + "/" + r.icon + "/" + r.off)].join("|")
      if (state === glass.was) return
      glass.was = state
      const c = glass.c
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, glass.el.width, glass.el.height); c.setTransform(z, 0, 0, z, RIM * z, RIM * z)
      // clock, signal, battery
      if (P.time) digits(c, P.time, 22, 20, 14, INK)
      for (let i = 0; i < 4; i++) { Z.rr(c, SWI - 67 + i * 4.5, 19 - 2.6 * (i + 1), 3, 2.6 * (i + 1), 1); c.fillStyle = i < 3 ? INK : FAINT; c.fill() }
      Z.rr(c, SWI - 43, 9, 18, 10, 3); c.strokeStyle = SOFT; c.lineWidth = 1.2; c.stroke(); Z.rr(c, SWI - 41, 11, 10, 6, 1.5); c.fillStyle = INK; c.fill()
      if (call) {
        const cut = say.indexOf(":"), named = cut > 0 && cut < 24, who = named ? say.slice(0, cut).trim() : P.title || "Phone", words = named ? say.slice(cut + 1).trim() : say
        const id = Z.ICON[who.toLowerCase()] ? who.toLowerCase() : "phone", mid = SWI / 2
        Z.light(c, mid, 130, 120, GREEN, 0.42)
        c.beginPath(); c.arc(mid, 130, 42, 0, 7); c.fillStyle = "rgba(10,14,12,.85)"; c.fill(); c.strokeStyle = tint("good", 0.8); c.lineWidth = 1.6; c.stroke()
        icon(c, id, mid, 130, 42, INK)
        text(c, who, mid, 208, fit(c, who, 26, SWI - 36, STRONG), INK, "center", STRONG)
        text(c, "On the line  0:" + String(secs).padStart(2, "0"), mid, 233, 16, GREEN, "center")
        const lines = [""]
        for (const w of words.split(" ")) { const next = lines[lines.length - 1] ? lines[lines.length - 1] + " " + w : w; if (width(c, next, 19) > SWI - 48 && lines.length < 5) lines.push(w); else lines[lines.length - 1] = next }
        lines.forEach((l, i) => text(c, i ? l : small(l), mid, 280 + i * 26, fit(c, l, 19, SWI - 40), INK, "center"))
        if (P.key) hints(c, [[P.key, "Close"]], SHI - 26)
        return
      }
      const title = calm(P.title || "Phone"), more = n > ROWS
      text(c, loud(title), 20, 63, fit(c, loud(title), 19, SWI - (more ? 90 : 40), RACE), INK, "left", RACE)
      if (more) text(c, at + " of " + n, SWI - 20, 62, 14, SOFT, "right")
      c.save(); c.beginPath(); c.rect(0, ROWTOP, SWI, ROWS * ROWH); c.clip(); c.translate(0, ROWTOP - off)
      const r = rows[at - 1], bx = 8, bw = SWI - 16, bh = ROWH - 4
      if (r) Z.pick(c, bx, py + 2, bw, bh, r.off ? SOFT : ACCENT, r.off ? 0 : held) // the selected one is lit; while the key is held, orange fills it
      rows.forEach((r, i) => {
        const y = i * ROWH, on = i === at - 1 && !r.off, most = SWI - 60 - 18
        if (y - off > ROWS * ROWH || y - off < -ROWH) return
        c.beginPath(); c.arc(33, y + ROWH / 2, 16.5, 0, 7); c.fillStyle = on ? ACCENT : tint("ink", r.off ? 0.04 : 0.09); c.fill()
        icon(c, r.icon, 33, y + ROWH / 2, 20, r.off ? FAINT : on ? C.onAccent : INK)
        text(c, r.text, 60, y + (r.note ? 21 : 29), fit(c, r.text, 18, most), r.off ? FAINT : INK)
        if (r.note) text(c, r.note, 60, y + 37.5, fit(c, r.note, 14, most), r.off ? FAINT : on && held > 0.2 ? INK : SOFT)
      })
      c.restore()
      if (more) { const h = ROWS * ROWH - 4; Z.rr(c, SWI - 5, ROWTOP + 2, 3, h, 1.5); c.fillStyle = GHOST; c.fill(); Z.rr(c, SWI - 5, ROWTOP + 2 + h * off / (n * ROWH), 3, h * ROWS / n, 1.5); c.fillStyle = SOFT; c.fill() }
      if (P.use) hints(c, [[P.use, "Next"], ["Hold " + P.use, "Go"], P.key ? [P.key, "Close"] : null].filter(Boolean), SHI - 26)
    }

    return {
      size(scale, dpr, w, h) {
        S = scale; z = scale * dpr; H = h; wide = w / scale / 2; last = ""
        el.style.width = PW * S + "px"; el.style.height = PH * S + "px"
        glow.style.borderRadius = 36 * S + "px"; glow.style.boxShadow = "0 " + 10 * S + "px " + 50 * S + "px rgba(0,0,0,.6), 0 0 " + 90 * S + "px " + tint("accent", 0.20)
        for (const k of [body, glass]) { k.el.width = Math.ceil(PW * z); k.el.height = Math.ceil(PH * z); k.el.style.width = k.el.width / dpr + "px"; k.el.style.height = k.el.height / dpr + "px"; k.was = null }
      },
      again() { body.was = glass.was = null },
      feed(p, t) {
        if (!p || typeof p !== "object") { if (P) P.open = false; lastAt = null; say = ""; sayN = null; return }
        const rows = list(p.rows).filter(r => r && typeof r === "object").map(r => ({ text: Z.sums(small(r.text || "")), note: r.note ? Z.sums(String(r.note)) : "", icon: String(r.icon || ""), off: !!r.off }))
        const at = clamp(round(Number(p.at) || 1), 1, max(1, rows.length)), fresh = !P || !P.open || p.title !== undefined && String(p.title) !== P.title, hold = clamp(Number(p.hold) || 0, 0, 1)
        if (fresh || at !== lastAt || hold < held) held = 0
        lastAt = at
        const words = p.say ? Z.sums(String(p.say)) : ""
        if (words && (words !== say || Number.isFinite(p.sayN) && p.sayN !== sayN)) sayAt = t
        say = words; sayN = p.sayN
        const y = (at - 1) * ROWH, end = max(0, rows.length - ROWS) * ROWH
        P = { open: true, hold, use: p.use ? String(p.use).toUpperCase() : "", key: p.key ? String(p.key).toUpperCase() : "", title: p.title ? String(p.title) : "", time: p.time ? String(p.time) : "", rows, at, y, scroll: clamp(fresh ? 0 : P.scroll, max(0, y - (ROWS - 1) * ROWH), min(end, y)) }
        if (fresh) { pickY = y; scroll = P.scroll }
      },
      draw(t, dt) {
        const open_ = !!P && P.open, call = open_ && !!say && (t - sayAt < CALL || !P.rows.length)
        go = clamp(go + (open_ ? dt / 0.34 : -dt / 0.24), 0, 1)
        if (!go) { if (last) { last = ""; el.style.visibility = "hidden"; P = null } return 0 }
        if (body.was === null) { body.was = 1; paintBody() }
        const k = 1 - exp(-22 * dt), up = 1 - (1 - go) ** 3 // comes in fast and settles, leaves the other way round
        pickY += (P.y - pickY) * k; if (abs(P.y - pickY) < 0.15) pickY = P.y
        scroll += (P.scroll - scroll) * k; if (abs(P.scroll - scroll) < 0.15) scroll = P.scroll
        held = P.hold > held ? min(P.hold, held + (P.hold - held) * k + dt * 0.6) : P.hold
        paintGlass(t, call)
        // beside the car and the radar of the chase, clear of the dial and the powers. On whole pixels, so the text stays sharp
        const left = min(190, wide - 383 - PW - 8), px = v => round(v * z) / z * S
        const style = "translate3d(" + px(wide + left).toFixed(3) + "px," + px(H / S - (PH + FOOT) * up).toFixed(3) + "px,0)"
        if (style !== last) { if (!last) el.style.visibility = "visible"; last = style; el.style.transform = style }
        return up
      },
      hide() { go = 0; P = null; if (last) { last = ""; el.style.visibility = "hidden" } },
      info: () => ({ up: 1 - (1 - go) ** 3, call: !!say && performance.now() - sayAt < CALL, at: P && P.at, hold: held }),
    }
  }

  // -------------------------------------------------------------------------------------------------------------------------------
  // The panel beside a racer's car (carcard.lua): his car against the player's, which race it shall be, the key that asks him. It stands beside the car, away from
  // the road ahead, and a thin line leads to his roof. The place comes with every picture of the game (BeamForSpeedPose); here it is only moved, and painted when a
  // word on it changes. Out of the picture (behind, beside the camera) it waits at the edge of the screen on his side
  // -------------------------------------------------------------------------------------------------------------------------------

  const LESS = "rgba(244,246,248,.52)", VW = 288, VH = 194, VUP = 0 // the panel, straight. Points
  function Rival(box) {
    const part = (tag, css) => { const e = document.createElement(tag); e.style.cssText = "position:absolute;left:0;top:0;visibility:hidden;" + css; box.appendChild(e); return e }
    const stem = part("div", "transform-origin:0 50%;background:rgba(244,246,248,.9);box-shadow:0 1px 0 rgba(0,0,0,.55);"), dot = part("div", "border-radius:50%;background:#f4f6f8;box-shadow:0 0 0 1.5px rgba(8,10,13,.55);"), el = part("canvas", "will-change:transform,opacity;")
    el.part = "rival"
    const c = el.getContext("2d")
    let K = null, how = 0, ax = 0, ay = 0, far = 0, go = 0, side = 1, S = 1, z = 1, wide = 1920, x = 0, y = 0, ex = 0, ey = 0, near = 0, was = "", last = "", placed = false
    // > 1 = his car is the quicker one: half of it is the start, half of it the top speed
    const against = (h, m) => (m.sprint > 0 && h.sprint > 0 ? m.sprint / h.sprint : 1) / 2 + (m.top > 0 && h.top > 0 ? h.top / m.top : 1) / 2

    function paint(imperial, dock) {
      const h = K.his || {}, m = K.mine && typeof K.mine === "object" ? K.mine : null
      const state = [K.name, K.style, K.dare, K.go, K.goKey, K.kind, K.kindKey, imperial, dock || side, h.hp, h.sprint, h.top, h.weight, m ? [m.hp, m.sprint, m.top, m.weight].join() : ""].join("|")
      if (state === was) return
      was = state
      const L = 18, E = VW - 18
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, el.width, el.height); c.setTransform(z, 0, 0, z, 0, 0)
      const quick = m ? against(h, m) : 1, tone = quick > 1.05 ? C.caution : quick < 0.95 ? GREEN : SOFT
      Z.rr(c, 0, 0, VW, VH, 10); c.fillStyle = "rgba(8,10,13,.52)"; c.fill() // the road is to be seen through it
      // who
      const hint = m ? (quick > 1.05 ? "faster than you" : quick < 0.95 ? "slower than you" : "a match for you") : ""
      let right = E
      if (dock) { icon(c, dock < 0 ? "left" : "right", dock < 0 ? L + 2 : E - 2, 22, 18, ACCENT, 3); right -= 20 }
      const nx = dock < 0 ? L + 18 : L, name = loud(K.name)
      text(c, name, nx, 28, fit(c, name, 16, right - nx - (dock < 0 ? 0 : 4), RACE), INK, "left", RACE)
      let at = L + text(c, K.dare ? "Wants to race" : String(K.style || ""), L, 47, 14, K.dare ? ACCENT : SOFT)
      if (hint) { if (at > L) { c.beginPath(); c.arc(at + 7, 42.5, 1.5, 0, 7); c.fillStyle = FAINT; c.fill(); at += 14 } text(c, hint, at, 47, 14, tone) }
      // who is quicker, at a glance: the longer half wins. White is him, orange is you
      const top = m ? 66 : 48, bw = E - L - 78
      if (m) {
        const cut = bw * clamp(0.5 + (quick - 1) * 1.1, 0.12, 0.88), bx = L + 36
        text(c, "HIM", L, top + 4.5, 12.5, INK, "left", STRONG); text(c, "YOU", E, top + 4.5, 12.5, ACCENT, "right", STRONG)
        Z.rr(c, bx, top - 2.5, cut - 1.5, 5, 2.5); c.fillStyle = INK; c.fill()
        Z.rr(c, bx + cut + 1.5, top - 2.5, bw - cut - 1.5, 5, 2.5); c.fillStyle = ACCENT; c.fill()
      }
      // the numbers, one line each: his, what it is, yours. The better one is bright
      const speed = v => (imperial ? round(v / 1.609) : v), mass = v => (imperial ? commas(round(v * 2.2046 / 10) * 10) : commas(v))
      const rows = [["Power", "hp", "hp", 1, v => String(v)], [imperial ? "0-60" : "0-100", "sprint", "s", -1, v => v.toFixed(1)], ["Top speed", "top", imperial ? "mph" : "km/h", 1, v => String(speed(v))], ["Weight", "weight", imperial ? "lb" : "kg", -1, mass]] // the sum ends at 100 km/h = 62 mph
      rows.forEach(([label, key, unit, more, show], i) => {
        const yy = top + 28 + i * 19.5, a = Number(h[key]), b = m ? Number(m[key]) : NaN
        const better = Number.isFinite(a) && Number.isFinite(b) && a !== b ? (a > b ? more : -more) : 0
        const all = width(c, label, 14) + 4 + width(c, unit, 12.5), lx = m ? L + (E - L - all) / 2 : L
        const w = text(c, label, lx, yy, 14, SOFT); text(c, unit, lx + w + 4, yy, 12.5, LESS)
        if (Number.isFinite(a)) digits(c, show(a), m ? L : E, yy, 17, better < 0 ? LESS : INK, m ? "left" : "right")
        if (Number.isFinite(b)) digits(c, show(b), E, yy, 17, better > 0 ? LESS : INK, "right")
      })
      // what the keys do
      const foot = VH - 16
      c.fillStyle = EDGE; c.fillRect(L, VH - 34, VW - 2 * L, 1)
      let end = E
      if (K.kind) {
        const s = String(K.kind), size = 14, w = width(c, s, size)
        text(c, s, end, foot + 4, size, K.kindKey ? SOFT : INK, "right"); end -= w + 6
        if (K.kindKey) { const kw = Z.keyWide(c, K.kindKey, 19); Z.key(c, K.kindKey, end - kw / 2, foot - 0.5, 19); end -= kw + 12 }
      }
      let from = L
      if (K.goKey) { const kw = Z.keyWide(c, K.goKey, 20); Z.key(c, K.goKey, from + kw / 2, foot - 0.5, 20, true); from += kw + 7 }
      if (K.go) text(c, K.go, from, foot + 4, fit(c, K.go, 15, end - from), K.goKey ? INK : GREEN)
    }

    return {
      size(scale, dpr, w) {
        S = scale; z = scale * dpr; wide = w / scale; was = last = ""
        el.width = ceil(VW * z); el.height = ceil((VH + VUP) * z); el.style.width = el.width / dpr + "px"; el.style.height = el.height / dpr + "px"
        stem.style.width = 100 * S + "px"; stem.style.height = max(1, 1.5 * S) + "px"; dot.style.width = dot.style.height = 6 * S + "px"
      },
      again() { was = "" },
      feed(k) { K = k && typeof k === "object" && k.his ? Object.assign({}, k, { goKey: k.goKey ? String(k.goKey).toUpperCase() : "", kindKey: k.kindKey ? String(k.kindKey).toUpperCase() : "", id: String(k.id) }) : K && { ...K, gone: true } },
      pose(p) { how = Number(p[7]) || 0; if (how) { ax = Number(p[8]) || 0; ay = Number(p[9]) || 0; far = Number(p[10]) || 0 } },
      draw(dt, away, imperial) {
        const on = !!K && !K.gone && how > 0 && !away
        go = clamp(go + (on ? dt / 0.20 : -dt / 0.15), 0, 1)
        if (!go) { if (last) { last = ""; for (const e of [el, stem, dot]) e.style.visibility = "hidden" } placed = false; return 0 }
        const mid = wide / 2, px = ax * wide, py = ay * 1080, dock = how === 2 ? -1 : how === 3 ? 1 : 0
        let tx, ty
        if (dock) { side = dock; tx = dock < 0 ? 48 : wide - 48 - VW; ty = 400 }
        else {
          if (!placed) side = px < mid ? -1 : 1
          if (px < mid - 90) side = -1; else if (px > mid + 90) side = 1 // to the side where he is, and not there and back when he is in the middle
          const out = max(210, min(abs(px - mid) + 44, mid - 394 - VW)) // never over the road ahead, never over the cards at the sides
          tx = side > 0 ? mid + out : mid - out - VW; ty = clamp(py - 28 - VH, 150, 480)
        }
        if (!on) { tx = x; ty = y } // it goes where it stands
        const k = placed ? 1 - exp(-11 * dt) : 1, kn = placed ? 1 - exp(-30 * dt) : 1, light = dock ? 0.85 : clamp(1 - (far - 18) / 27 * 0.4, 0.6, 1)
        x += (tx - x) * k; y += (ty - y) * k; near += (light - near) * k; if (!dock) { ex += (px - ex) * kn; ey += (py - ey) * kn }
        placed = true
        paint(imperial, dock)
        const up = 1 - (1 - go) ** 3, a = up * near, whole = v => round(v * S)
        const lx = whole(x), ly = whole(y + (1 - up) * 8), style = "translate3d(" + lx + "px," + ly + "px,0)"
        const line = dock || !on ? 0 : a
        const sx = clamp(ex, x + 14, x + VW - 14), sy = ey > y + VH + VUP ? y + VH + VUP / 2 - 2 : clamp(ey, y + 24, y + VH - 10), dx = ex - sx, dy = ey - sy, len = max(0, hypot(dx, dy) - 5)
        const now_ = [style, a.toFixed(2), line.toFixed(2), ex.toFixed(1), ey.toFixed(1)].join()
        if (now_ === last) return up
        if (!last) el.style.visibility = "visible"
        last = now_
        el.style.transform = style; el.style.opacity = a.toFixed(2)
        stem.style.visibility = dot.style.visibility = line > 0.02 && len > 12 ? "visible" : "hidden"
        stem.style.opacity = (line * 0.7).toFixed(2); dot.style.opacity = line.toFixed(2)
        stem.style.transform = "translate3d(" + (sx * S).toFixed(1) + "px," + (sy * S).toFixed(1) + "px,0) rotate(" + atan2(dy, dx).toFixed(4) + "rad) scaleX(" + (len / 100).toFixed(4) + ")"
        dot.style.transform = "translate3d(" + ((ex - 3) * S).toFixed(1) + "px," + ((ey - 3) * S).toFixed(1) + "px,0)"
        return up
      },
      hide() { go = 0; if (last) { last = ""; for (const e of [el, stem, dot]) e.style.visibility = "hidden" } placed = false },
      info: () => ({ on: go > 0, up: go, how, side, x, y, w: VW, h: VH, name: K && !K.gone ? K.name : null }),
    }
  }
  const small = m => String(m).charAt(0).toUpperCase() + String(m).slice(1)

  function create(host, opts) {
    opts = opts || {}
    const box = document.createElement("div")
    box.style.cssText = "position:absolute;inset:0;overflow:hidden;pointer-events:none;display:none;"
    host.appendChild(box)
    const now = () => root.performance.now()
    const layers = {}
    function layer(name, w, h) {
      const el = document.createElement("canvas")
      el.style.cssText = "position:absolute;display:none;"; el.part = name // its name, for the tests
      box.appendChild(el)
      layers[name] = { el, w, h, c: el.getContext("2d"), was: "" }
    }
    const PURSE = 48, CARHEAT = 40, CARD = 330 // points
    layer("purse", 360, PURSE); layer("carheat", 360, CARHEAT); layer("prompt", 860, 64); layer("menu", 404, 532); layer("pump", 312, 148) // as wide as the space between the two panels of the car
    layer("task", CARD, 280); layer("rewards", 360, 110); layer("live", 460, 40); layer("count", 420, 250)
    layer("combo", 880, 48); layer("target", 344, 232)
    const phone = Phone(box), rival = Rival(box)
    // the black sheet lies over the whole page, also over the big display and the game's own apps. Only menus stay in front of it
    const black = document.createElement("div"), page = document.body || box
    black.style.cssText = "position:fixed;inset:0;background:#000;opacity:0;visibility:hidden;pointer-events:none;z-index:11900;will-change:opacity;"
    page.appendChild(black)
    let dark = 0, fedAt = -1e9, phoneUp = 0
    function drawBlack(dt, t) {
      const to = D && allowed && t - fedAt < 8000 ? clamp(Number(D.fade) || 0, 0, 1) : 0 // nobody may be left in the dark when the messages stop
      const was = dark
      dark += (to - dark) * (1 - exp(-20 * dt)); if (abs(to - dark) < 0.006) dark = to
      if (dark !== was) { black.style.opacity = dark.toFixed(3); black.style.visibility = dark ? "visible" : "hidden" }
    }

    let count = 0, D = null, allowed = true, shown = false, dead = false, raf = 0, imperial = false, key = "T", scale = 1
    let hotCar = 0, hotAt = -1e9 // the heat of the car itself: its level in the last message, and when it changed
    let money = null, gain = 0, gainAt = -1e9, last = 0, hold = 0
    let chase = false, paid = [], paidN = null, paidWas = [], combo = 0, live = null, liveAt = -1e9, bar = 0, barOf = "", goAt = -1e9, counting = 0

    Z.fonts(opts.fonts, () => again())
    function again() { for (const n in layers) layers[n].was = ""; phone.again(); rival.again() }
    const bare = () => !!D && !!D.free && D.unit !== "points" // no sums anywhere
    const priced = s => Z.sums(String(s)) // a sentence somebody else wrote, with the sums of this mode

    function resize() {
      const W = host.clientWidth || root.innerWidth, H = host.clientHeight || root.innerHeight, dpr = root.devicePixelRatio || 1
      scale = min(H / 1080, W / 1500)
      const side = 48, top = 40, under = top + (bare() ? 0 : PURSE + 8) + (hotCar ? CARHEAT + 8 : 0) // without money the cards stand at the top
      const place = { purse: { right: side, top }, carheat: { right: side, top: top + PURSE + 4 }, task: { right: side, top: under }, rewards: { right: side, top: under + cards }, menu: { left: side, top: 164 },
        prompt: { middle: 1, bottom: chase ? 290 : 116 }, pump: { middle: 1, bottom: chase ? 290 : 116 }, live: { middle: 1, bottom: chase ? 246 : 184 }, combo: { middle: 1, bottom: chase ? 243 : 184 }, target: { left: side, bottom: 366 }, count: { middle: 1, top: 236 } } // in a chase the lower middle belongs to what comes from behind
      for (const name in layers) {
        const l = layers[name], p = place[name], s = l.el.style
        const w = l.w * scale, h = l.h * scale, x = p.middle ? (W - w) / 2 : p.left !== undefined ? p.left * scale : W - p.right * scale - w, y = p.top !== undefined ? p.top * scale : H - p.bottom * scale - h
        const o = Z.box(x, y, w, h), k = scale * dpr
        l.el.width = ceil(o.w * dpr); l.el.height = ceil(o.h * dpr)
        s.width = l.el.width / dpr + "px"; s.height = l.el.height / dpr + "px"; s.left = o.left + "px"; s.top = o.top + "px"; s.display = "none"
        l.base = [o.m[0] * k, o.m[1] * k, o.m[2] * k, o.m[3] * k, o.m[4] * dpr, o.m[5] * dpr]
        l.z = scale * dpr; l.was = ""
      }
      phone.size(scale, dpr, W, H); rival.size(scale, dpr, W)
    }

    function draw(name, state, fn) { // only when something changed
      const l = layers[name]
      if (state === l.was) return
      l.was = state
      l.c.setTransform(1, 0, 0, 1, 0, 0); l.c.clearRect(0, 0, l.el.width, l.el.height); l.c.setTransform(...l.base)
      l.el.style.display = state ? "" : "none" // an empty one would still be laid over the picture
      if (state) fn(l.c, l.w, l.h)
    }
    const clockOf = v => floor(max(0, v) / 60) + ":" + String(floor(max(0, v) % 60)).padStart(2, "0")
    const far = m => (imperial ? (m < 160 ? round(m * 3.281 / 10) * 10 + " ft" : (m / 1609.3).toFixed(1) + " mi") : m < 1000 ? round(m / 10) * 10 + " m" : (m / 1000).toFixed(1) + " km")

    function drawPurse(t) {
      const age = (t - gainAt) / 1000, show = gain && age < 3
      draw("purse", bare() ? "" : [Z.unit(), round(money), show ? gain : "", show ? round(clamp((3 - age) * 2, 0, 1) * 10) : ""].join("|"), (c, w, h) => {
        const mine = round(money), own = { mark: ACCENT }, ink = mine < 0 ? RED : INK, wide = Z.cashWide(mine, 25, own) + 4, change = show ? gain : 0, more = change ? Z.cashWide(change, 17, { sign: true }) + 16 : 0
        const x0 = w - wide - more - 74, tone = change ? (gain > 0 ? GREEN : RED) : ACCENT
        slab(c, x0, 0, w - x0 - 6, h, { side: 1, color: tone, at: w - 24 - wide + 6, a: change ? 0.20 + 0.30 * clamp((3 - age) * 2, 0, 1) : 0.24 })
        Z.cash(c, mine, w - 24, 33, 25, ink, own)
        if (change) { c.globalAlpha = clamp((3 - age) * 2, 0, 1); Z.cash(c, change, w - 24 - wide - 14, 31, 17, gain > 0 ? GREEN : RED, { sign: true }); c.globalAlpha = 1 }
      })
    }

    // how well the police know this car (see lib/carbook.lua): ten steps. Quiet, and lit for a moment when the level changes
    function drawCarHeat(t) {
      const K = hotCar && D.car, news = clamp((4 - (t - hotAt) / 1000) * 2, 0, 1)
      draw("carheat", K ? [K.level, K.part, round(news * 10)].join("|") : "", (c, w, h) => {
        const tone = K.level >= 8 ? RED : K.level >= 4 ? C.caution : INK, x = w - 24 - 118
        slab(c, x - 122, 0, w - x + 116, h, { side: 1, color: tone, at: x - 44, a: 0.10 + 0.36 * news })
        icon(c, "heat", x - 72, h / 2, 20, tone, 2.2)
        text(c, String(K.level), x - 14, h / 2 + 7, 19, tone, "right", RACE)
        steps(c, x, h / 2 - 4, 118, 8, 10, (K.level + (Number(K.part) || 0)) / 10, tone)
      })
    }

    // At the pump: the tank, how much has gone in and what it costs, like the display of a real pump. What was in the tank before is white, what he pays for is
    // orange. The numbers run smoothly between two messages. Nothing at all when he does not stand there
    let pump = null // what is drawn now: {from: the tank before, part, litres, cost}
    const pumpOf = d => { const F = [d && d.pump, d && d.fuel].find(f => f && typeof f === "object" && (f.title || f.litres !== undefined && f.litres !== null)); return F || null }
    function drawPump(dt) {
      const F = phoneUp > 0.3 || D.menu && list(D.menu.rows).length ? null : pumpOf(D), num = v => (Number.isFinite(Number(v)) ? max(0, Number(v)) : 0)
      if (!F) { pump = null; return draw("pump", "") }
      const now_ = { part: clamp(num(F.part === undefined || F.part === null ? F.left : F.part), 0, 1), litres: num(F.litres), cost: num(F.cost) }
      if (!pump || now_.litres < pump.litres - 1) pump = Object.assign({ from: now_.part }, now_) // he has just come, or it begins anew
      if (now_.litres <= 0) pump.from = now_.part
      for (const k of ["part", "litres", "cost"]) { pump[k] += (now_[k] - pump[k]) * (1 - exp(-11 * dt)); if (abs(now_[k] - pump[k]) < (k === "part" ? 0.0008 : 0.004)) pump[k] = now_[k] }
      const pts = Z.unit() === "points", full = !!F.full, broke = !!F.broke && !full, on = !!F.on && !full && !broke, keyName = F.key ? String(F.key).toUpperCase() : key, each = num(F.price), unit = F.electric ? "kWh" : "L"
      const litres = pump.litres.toFixed(1), cost = bare() ? "" : pts ? commas(round(pump.cost)) : pump.cost.toFixed(2).replace(/\B(?=(\d{3})+\.)/g, ","), title = calm(F.title || (F.electric ? "Charging" : "Fuel"))
      draw("pump", [title, litres, cost, pts, each, unit, round(pump.part * 700), round(pump.from * 700), full, broke, on, keyName].join("|"), (c, w, h) => {
        const x = 20, end = w - 20, tone = full ? GREEN : broke ? RED : ACCENT, wide = end - x
        const back = c.createLinearGradient(0, 0, 0, h); back.addColorStop(0, tint("dark", 0.66)); back.addColorStop(1, tint("dark", 0.82)) // even, like the panels of the car beside it
        Z.rr(c, 0, 0, w, h, 10); c.fillStyle = back; c.fill()
        // what it is, and the price of one
        Z.icon(c, "fuel", x + 8, 24, 18, SOFT, 2.2)
        const per = !each || cost === "" ? "" : (pts ? each.toFixed(each < 10 ? 2 : 0) + " pts" : "$" + each.toFixed(2)) + " / " + unit, pw = per ? text(c, per, end, 29.5, 15, SOFT, "right") + 16 : 0
        text(c, title, x + 26, 29.5, fit(c, title, 16, wide - 26 - pw, STRONG), INK, "left", STRONG)
        // how much, and what it costs so far
        const z = (Z.wide(litres, 27, RACE) + Z.wide(cost, 27, RACE) + (cost === "" ? 0 : pts ? 50 : 29) + width(c, unit, 17) + 6 + 18) > wide ? 21 : 27 // both numbers get smaller when they are long
        const lw = digits(c, litres, x, 72, z, INK, "left", RACE); text(c, unit, x + lw + 6, 72, 17, SOFT)
        if (cost !== "") { const unit_ = pts ? text(c, "PTS", end, 72, 16, SOFT, "right", RACE) + 6 : 0, cw = digits(c, cost, end - unit_, 72, z, INK, "right", RACE); if (!pts) text(c, "$", end - cw - 4, 72, z - 2, ACCENT, "right", RACE) }
        // the tank
        const y = 86, high = 12, at = x + wide * pump.part, was = x + wide * min(pump.from, pump.part)
        c.save(); Z.rr(c, x, y, wide, high, 4); c.clip()
        c.fillStyle = GHOST; c.fillRect(x, y, wide, high)
        c.fillStyle = INK; c.fillRect(x, y, was - x, high)
        if (at > was) { c.fillStyle = full ? GREEN : ACCENT; c.fillRect(was, y, at - was, high) }
        c.restore()
        if (on) Z.light(c, at, y + high / 2, 34, ACCENT, 0.55)
        for (const q of [0.25, 0.5, 0.75]) { c.fillStyle = tint("dark", 0.55); c.fillRect(x + wide * q - 1, y, 2, high) }
        // what he can do
        const line = full ? "Tank full" : broke ? (pts ? "Not enough points" : "Not enough money") : on ? "Let go of {key} to stop" : pump.litres > 0.05 ? "Hold {key} to go on" : "Hold {key} to fill up"
        if (full || broke) text(c, F.electric && full ? "Battery full" : line, x, 127, 16, tone, "left", STRONG)
        else keyed(c, line, keyName, x, 127, 16, on ? SOFT : INK, 24, !on)
        const pc = floor(pump.part * 100 + 0.01) + "%"; digits(c, pc.slice(0, -1), end - text(c, "%", end, 127, 15, SOFT, "right") - 3, 127, 16, SOFT, "right")
      })
    }

    // "Hold {key} to refuel, $42": the key is drawn as a small cap
    function drawPrompt() {
      const O = D.prompt && typeof D.prompt === "object" ? D.prompt : null // a chance: {text, key, part}
      let s = phoneUp > 0.3 || D.menu && list(D.menu.rows).length || pumpOf(D) ? "" : O ? String(O.text || "") : typeof D.prompt === "string" ? D.prompt : ""
      const keyName = O && O.key ? String(O.key).toUpperCase() : key, can = O ? true : D.can
      s = priced(s)
      if (O && O.key && s && !s.includes("{key}")) s = "{key}  " + s
      const p = round(clamp(Number(O ? O.part : D.progress) || 0, 0, 1) * 100)
      draw("prompt", s && [s, p, can, keyName].join("|"), (c, w) => {
        const parts = s.split("{key}")
        const plain = parts.join(""), size = min(21, 21 * (w - 60 - (parts.length - 1) * 60) / width(c, plain, 21)), cap = parts.length > 1 ? Z.keyWide(c, keyName, 30) : 0
        const all = width(c, plain, size) + cap * (parts.length - 1), x = (w - all) / 2, left = x - 24, long = all + 48
        slab(c, left - 16, 4, long + 32, 52, { side: 0, dark: 0.72, color: can ? ACCENT : undefined, a: 0.30 + 0.25 * p / 100 })
        if (p > 0 && can) { c.save(); Z.rr(c, left - 16, 4, long + 32, 52, 10); c.clip(); c.fillStyle = tint("accent", 0.85); c.fillRect(left - 16, 4, (long + 32) * p / 100, 52); c.restore() } // held: orange fills it
        keyed(c, s, keyName, x, 37, size, can ? INK : SOFT, 30, can)
      })
    }

    // the menu of a repair garage: what can be repaired and what it costs. What you cannot pay is dim
    function drawMenu() {
      const M = D.menu && typeof D.menu === "object" ? D.menu : null, rows = M ? list(M.rows).filter(r => r && typeof r === "object").slice(0, 8) : []
      const pick = M ? clamp(round(Number(M.pick) || 1), 1, max(1, rows.length)) - 1 : 0, p = round(hold * 100)
      const keyName = key
      const state = rows.length ? [bare(), Z.unit(), M.title, pick, p, keyName, M.foot, ...rows.map(r => r.name + "/" + r.price + "/" + r.hint + "/" + r.can)].join("|") : ""
      draw("menu", state, (c, w) => {
        const top = 62, high = 52, end = top + rows.length * high, h = end + 50
        slab(c, 0, 0, w, h, { side: -1, dark: 0.80 })
        text(c, loud(M.title || "Garage"), 24, 40, fit(c, loud(M.title || "Garage"), 20, w - 48, RACE), INK, "left", RACE)
        rows.forEach((r, i) => {
          const y = top + i * high, on = i === pick, can = r.can !== false, ink = can ? INK : FAINT, price = bare() ? 0 : Number(r.price) || 0 // in freeplay they cost points
          if (on) { // selected: it is lit; while the key is held, orange fills it
            Z.pick(c, 10, y + 1, w - 20, high - 2, can ? ACCENT : SOFT, can ? hold : 0)
          }
          const pts = price > 0 && Z.unit() === "points", end = pts ? w - 24 - text(c, "pts", w - 24, y + 33, 14, can ? SOFT : FAINT, "right") - 6 : w - 24
          const from = price > 0 ? end - digits(c, (pts ? "" : "$") + commas(round(price)), end, y + 33, 19, ink, "right") : end
          const hint = r.hint ? String(r.hint) : "", name = small(r.name || ""), room = from - 24 - 20
          text(c, name, 24, y + (hint ? 24 : 33), fit(c, name, 19, room), ink)
          if (hint) text(c, hint, 24, y + 43, fit(c, hint, 14, room), can ? SOFT : FAINT)
        })
        keyed(c, M.foot ? String(M.foot) : "Tap {key} next    Hold {key} " + (bare() ? "repair" : "buy"), keyName, 24, end + 30, 16, SOFT, 23) // the keys: what the Lua side says, or the usual ones
      })
    }

    // One card for each thing the player is in the middle of: a race or an event, and the job. All look the same: what it is, what to do, how it stands, how much is left
    let cards = 0 // how much room they take
    function drawTask(t, dt) {
      const R = D.race && typeof D.race === "object" && D.race.title ? D.race : null, X = R, J = D.job
      const id = X ? "r" + X.title : ""
      const counts = R && (R.waits || Number(R.countdown) > 0) // before the start
      const to = X && !counts && Number.isFinite(X.part) ? clamp(X.part, 0, 1) : -1
      bar = to < 0 || id !== barOf || abs(to - bar) > 0.3 ? to : bar + (to - bar) * (1 - exp(-6 * dt))
      barOf = id
      const all = []
      if (X) {
        const Q = R && R.quit && typeof R.quit === "object" && R.quit.key ? R.quit : null
        const gap = R && !counts && Number.isFinite(R.gap) && R.gap !== 0 ? R.gap : null
        all.push({ icon: "race", title: calm(X.title), line: X.text ? priced(X.text) : "", tone: X.tone === "bad" ? RED : X.tone === "good" ? GREEN : ACCENT, bar: bar < 0 ? null : round(bar * 300) / 300, barName: X.partName ? String(X.partName) : undefined,
          right: !bare() && Number(R.prize) > 0 ? Z.sum(R.prize) : "", hurry: false,
          place: R && !counts && Number(R.place) > 0 ? round(R.place) : 0, of: R && R.of, gap: gap === null ? "" : (gap > 0 ? "+" : "–") + (abs(gap) >= 99 ? "99" : abs(gap).toFixed(1)),
          left: R ? String(R.leftText || (Number.isFinite(R.left) ? round(R.left) : "")) : "",
          quit: Q ? { key: String(Q.key).toUpperCase(), part: round(clamp(Number(Q.part) || 0, 0, 1) * 60) / 60 } : undefined })
      }
      if (J) { const late = J.dist !== undefined && J.left <= 20; all.push({ icon: "job", title: calm(J.kind), line: priced(J.goal || ""), tone: late ? RED : ACCENT, bar: null, right: clockOf(J.left), hurry: late, place: 0, gap: "", left: J.dist !== undefined ? far(J.dist) : "" }) }
      const highOf = k => 46 + (k.line || k.left ? 24 : 0) + (k.place || k.gap ? 40 : 0) + (k.bar !== null ? 16 : 0) + (k.quit ? 34 : 0), room = all.reduce((n, k) => n + highOf(k) + 8, 0)
      if (room !== cards) { cards = room; resize() }
      draw("task", all.length ? JSON.stringify(all) : "", (c, w) => {
        let top = 0
        for (const k of all) {
          const h = highOf(k), end = w - 30, big = k.place || k.gap, y = top + 31
          slab(c, 2, top, w - 8, h, { side: 1, color: k.tone, at: 33, a: 0.42 })
          icon(c, k.icon, 33, top + 24, 22, k.tone)
          const pts = / pts$/.test(k.right), sum = pts ? k.right.slice(0, -4) : k.right, after = pts ? text(c, "PTS", end + 4, y, 11, ACCENT, "right", RACE) + 5 : 0
          const from = k.right ? end - after - digits(c, sum, end + 4 - after, y, 17, k.hurry ? RED : INK, "right", RACE) : end
          text(c, loud(k.title), 52, y - 0.5, fit(c, loud(k.title), 18, from - 62, RACE), INK, "left", RACE)
          const own = !big && k.left ? measure(c, k.left, end, y + 25, 19, INK) - 10 : end // what is left stands in the second line, with a place in the third
          if (k.line) text(c, k.line, 22, y + 25, fit(c, k.line, 16, own - 22), SOFT)
          if (big) {
            const at = y + (k.line ? 63 : 39)
            let x = 16
            if (k.place) { x += text(c, String(k.place), x, at + 2, 38, k.place === 1 ? ACCENT : INK, "left", RACE) + 2; if (k.of) x += text(c, "/" + k.of, x + 3, at, 19, SOFT) + 3; x += 20 }
            if (k.gap) { const tone = k.gap[0] === "+" ? GREEN : RED; x += digits(c, k.gap, x, at, 17, tone, "left", RACE); text(c, "s", x + 4, at, 16, SOFT) } // + you lead
            if (k.left) measure(c, k.left, end, at, 19, INK)
          }
          if (k.bar !== null) { const by = top + h - (k.quit ? 53 : 19), named = k.barName ? text(c, k.barName, 22, by + 7, 13, SOFT) + 10 : 0; steps(c, 22 + named, by, w - 50 - named, 5, named ? 20 : 24, k.bar, k.tone, { gap: 2.5 }) } // what the bar counts, when that is not clear by itself
          if (k.quit) { // the way out: small, and it fills while the key is held
            const part = k.quit.part, wide = Z.keyWide(c, k.quit.key, 22), at = top + h - 23
            Z.key(c, k.quit.key, 22 + wide / 2, at, 22, part > 0)
            text(c, part > 0 ? "Quitting the race" : "Hold: quit the race", 32 + wide, at + 5, 15, part > 0 ? INK : SOFT)
            if (part > 0) Z.bar(c, 22, top + h - 9, w - 50, 3, part, RED)
          }
          top += h + 8
        }
      })
    }

    // 3, 2, 1 before a race. Large and quiet: a number, no flashing
    function drawCount(t) {
      const n = D.race && Number(D.race.countdown) > 0 ? Math.ceil(D.race.countdown) : 0
      if (counting && !n && D.race) goAt = t
      if (n) goAt = -1e9
      counting = n
      const go = t - goAt < 900 ? clamp((900 - (t - goAt)) / 300, 0, 1) : 0
      draw("count", n ? "n" + n : go ? "go" + round(go * 12) : "", (c, w) => {
        c.globalAlpha = n ? 1 : go
        c.shadowColor = n ? ACCENT : GREEN; c.shadowBlur = 40 * layers.count.z
        text(c, n ? String(n) : "GO", w / 2 - 6, 170, 158, n ? "#fff3ec" : "#e9fff2", "center", Z.FACE.move)
        c.shadowBlur = 0; c.globalAlpha = 1
      })
    }

    // What was paid for, the newest at the bottom: Drift 86 m +$25. Each stays 4.5 s
    function drawRewards(t) {
      const STAY = 4500
      while (paid.length && t - paid[0].at > STAY) paid.shift()
      const rows = paid.map(p => ({ p, a: round(clamp((STAY - (t - p.at)) / 400, 0, 1) * clamp((t - p.at) / 160 + 0.1, 0, 1) * 12) / 12 }))
      draw("rewards", rows.length ? [combo, bare(), Z.unit(), ...rows.map(r => r.p.id + ":" + r.a)].join("|") : "", (c, w) => {
        rows.forEach(({ p, a }, i) => {
          const y = i * 36, sum = round(Number(p.money) || 0), money = bare() || !sum ? "" : Z.sum(sum, true), value = p.value === undefined || p.value === null ? "" : p.value + (p.unit ? " " + p.unit : ""), name = calm(p.text)
          const times = i === rows.length - 1 && combo > 1 ? "×" + (Number.isInteger(combo) ? combo : combo.toFixed(1)) : ""
          c.globalAlpha = a
          const right = w - 22, mw = money ? width(c, money, 16, RACE) + 14 : 0, vw = value ? width(c, value, 16) + 8 : 0, tw = times ? width(c, times, 16, RACE) + 10 : 0
          const size = fit(c, name, 17, w - 62 - mw - vw - tw), from = right - mw - vw - width(c, name, size) - tw, base = y + 21.5
          slab(c, from - 40, y, w - from + 34, 32, { side: 1, color: money ? (sum < 0 ? RED : GREEN) : undefined, at: right - mw / 2, a: 0.24 })
          let x = from
          if (times) { text(c, times, x, base, 16, ACCENT, "left", RACE); x += tw } // how many in a row: still running
          x += text(c, name, x, base, size, INK) + 8
          if (value) text(c, value, x, base, 16, SOFT)
          if (money) text(c, money, right, base, 16, sum < 0 ? RED : GREEN, "right", RACE)
          c.globalAlpha = 1
        })
      })
    }
    // Several at once, each makes the others worth more: ×2.4  High speed +24  Wrong way +12. The number in front is the point of it: it grows with every step.
    // The thin line below runs out when nothing new comes. What is running now is bright, what only still counts is dim
    const row = { a: 0, mult: 1, pop: 0, chain: 0, all: [], x: 0, w: 0 }
    function drawCombo(dt) {
      const W_ = D.rewards && typeof D.rewards === "object" ? D.rewards : null, now_ = W_ && !(phoneUp > 0.3) ? list(W_.items).filter(e => e && e.name).slice(0, 4) : [], on = now_.length > 0
      if (on) {
        const mult = max(1, Number(W_.mult) || 1), fresh_ = !row.a
        if (mult > row.mult + 0.04 && !fresh_) row.pop = 1
        row.mult = mult
        const chain = clamp(W_.chain === undefined ? 1 : Number(W_.chain) || 0, 0, 1); row.chain = fresh_ || chain > row.chain ? chain : row.chain + (chain - row.chain) * (1 - exp(-12 * dt))
        const c = layers.combo.c, old = row.all
        row.all = now_.map((e, i) => {
          const id = String(e.id === undefined ? e.name : e.id), v = e.value, name = calm(e.name)
          const value = v === undefined || v === null || v === "" ? "" : typeof v === "number" ? (bare() ? "" : (v < 0 ? "-" : "+") + (Z.unit() === "points" ? "" : "$") + commas(abs(round(v)))) : priced(v)
          const was = old.find(o => o.id === id)
          return { id, name, value, live: e.live !== false, w: width(c, name, 17) + (value ? 7 + Z.wide(value, 17) : 0), x: was ? was.x : null, a: was ? was.a : 0 }
        })
      }
      row.a = clamp(row.a + (on ? dt / 0.16 : -dt / 0.30), 0, 1)
      if (!row.a) { row.all = []; row.pop = 0; row.mult = 1; return draw("combo", "") }
      row.pop = max(0, row.pop - dt / 0.28)
      const size = 21 + 13 * clamp((row.mult - 1) / 4, 0, 1), times = "×" + row.mult.toFixed(1), tw = row.mult > 1.04 ? Z.wide(row.mult.toFixed(1), size, RACE) + size * 0.75 + 18 : 0, k = 1 - exp(-14 * dt)
      let at = tw
      for (const e of row.all) { if (e.x === null) e.x = at; e.x += (at - e.x) * k; if (abs(at - e.x) < 0.3) e.x = at; e.a = min(1, e.a + dt / 0.2); at += e.w + 22 }
      const all = at - 22
      row.w = row.w ? row.w + (all - row.w) * k : all; if (abs(all - row.w) < 0.3) row.w = all
      draw("combo", [times, round(row.a * 12), round(row.pop * 10), round(row.chain * 160), round(row.w * 2), ...row.all.map(e => e.name + e.value + e.live + round(e.x * 2) + "/" + round(e.a * 8))].join("|"), (c, w) => {
        const x = (w - row.w) / 2, heat = clamp((row.mult - 1) / 4, 0, 1)
        c.globalAlpha = row.a
        slab(c, x - 40, 0, row.w + 80, 46, { side: 0, dark: 0.66, color: ACCENT, at: x + tw / 2 - 8, a: 0.14 + 0.34 * heat + 0.25 * row.pop })
        if (tw) { // it jumps a little when it rises
          const big = size * (1 + 0.16 * row.pop), n = row.mult.toFixed(1), wide = Z.wide(n, big, RACE), mid = x + (tw - 18) / 2 + size * 0.36, tone = row.pop > 0.4 ? "#ffd9c2" : ACCENT
          digits(c, n, mid - wide / 2, 20 + size * 0.38, big, tone, "left", RACE); text(c, "×", mid - wide / 2 - 3, 20 + size * 0.36, big * 0.95, tone, "right", STRONG)
        }
        for (const e of row.all) {
          c.globalAlpha = row.a * e.a
          const nw = text(c, e.name, x + e.x, 26.5, 17, e.live ? INK : FAINT)
          if (e.value) digits(c, e.value, x + e.x + nw + 7, 26.5, 17, e.live ? GREEN : FAINT)
        }
        c.globalAlpha = row.a
        Z.bar(c, x, 38, row.w, 2.5, row.chain, row.chain < 0.3 ? SOFT : ACCENT)
        c.globalAlpha = 1
      })
    }

    // A money transport nearby: what is in it, how hard it is to open, who comes with it, what it costs. Above the map, away from the road. It comes in from the side
    const van = { X: null, a: 0, near: 0, was: "" }
    function drawTarget(dt) {
      const X = D.target && typeof D.target === "object" && D.target.name && !(D.menu && list(D.menu.rows).length) ? D.target : null, l = layers.target
      if (X) van.X = X
      van.a = clamp(van.a + (X ? dt / 0.24 : -dt / 0.18), 0, 1)
      if (!van.a || !van.X) { van.X = null; van.was = ""; return draw("target", "") }
      const T_ = van.X, near = clamp(T_.near === undefined ? 1 : Number(T_.near) || 0, 0, 1); van.near += (near - van.near) * (van.was ? 1 - exp(-6 * dt) : 1)
      const R_ = T_.reward && typeof T_.reward === "object" ? T_.reward : null, lo = R_ ? Number(R_.lo) || 0 : 0, hi = R_ ? Number(R_.hi) || lo : 0, armour = clamp(Number(T_.armour) || 0, 0, 1), heat = clamp(Number(T_.heat) || 0, 0, 10)
      const tiers = clamp(round(Number(T_.tiers) || 0), 0, 6), tier = clamp(round(Number(T_.tier) || 0), 0, tiers)
      draw("target", [T_.name, tier, tiers, lo, hi, T_.guards, round(armour * 100), heat, T_.how, bare(), Z.unit()].join("|"), (c, w, h) => {
        const L = 20, E = w - 26, mid = 118, how = []
        if (T_.how) { const all = priced(small(T_.how)).split(" "); for (const part of all) { const now_ = how.length ? how[how.length - 1] + " " + part : part; if (how.length && (width(c, now_, 15) <= E - L || how.length > 1)) how[how.length - 1] = now_; else how.push(part) } }
        const need = how.length ? 184 + how.length * 20 : 170
        c.translate(0, h - need); h = need // it stands on the map, however high it is
        slab(c, 0, 0, w, h - 2, { side: -1, dark: 0.80 })
        c.save(); Z.rr(c, 0, 0, w, h - 2, 10); c.clip(); Z.light(c, 40, 74, 230, ACCENT, 0.24, 0.42); Z.ray(c, 0, w, 0, 40, INK, 0.4, 1.5); c.restore()
        // what it is, and how big a one
        icon(c, "truck", L + 12, 24, 25, ACCENT)
        const pips = tiers > 1 ? tiers * 11 : 0, name = loud(T_.name)
        text(c, name, L + 34, 30, fit(c, name, 16, E - L - 34 - pips - 10, RACE, 9), INK, "left", RACE)
        for (let i = 0; i < tiers && tiers > 1; i++) { const px = E - pips + i * 11 + 4; c.save(); c.translate(px, 24.5); c.rotate(Math.PI / 4); c.fillStyle = i < tier ? ACCENT : GHOST; c.fillRect(-3.4, -3.4, 6.8, 6.8); c.restore() }
        // what is in it: the big thing on the card
        const money = bare() || !hi ? "" : hi > lo ? Z.sum(lo).replace(" pts", "") + " – " + commas(hi) : Z.sum(hi).replace(" pts", "")
        if (money) { const size = fit(c, money, 27, E - L - (Z.unit() === "points" ? 46 : 0), RACE), mw = text(c, money, L, 74, size, INK, "left", RACE); if (Z.unit() === "points") text(c, "PTS", L + mw + 8, 74, size * 0.55, ACCENT, "left", RACE) }
        else text(c, "Money transport", L, 72, 21, INK)
        // what stands in the way
        const line = (i, id, label) => { const y = 104 + i * 25; icon(c, id, L + 8, y - 5, 17, SOFT, 2.2); text(c, label, L + 25, y, 15, SOFT); return y }
        let y = line(0, "shield", "Armour"); steps(c, mid, y - 10, E - mid, 9, 10, armour, INK, { gap: 3 })
        y = line(1, "guard", "Guards"); const g = T_.guards === undefined || T_.guards === null || T_.guards === "" ? "None" : small(T_.guards); text(c, g, mid, y, fit(c, g, 15.5, E - mid), INK)
        y = line(2, "heat", "Heat"); steps(c, mid, y - 10, E - mid, 9, 10, heat / 10, i => (i >= 7 ? RED : i >= 3 ? C.caution : INK), { gap: 3 })
        if (how.length) { c.fillStyle = EDGE; c.fillRect(L, 170, E - L, 1); how.forEach((s, i) => text(c, s, L, 191 + i * 19, fit(c, s, 15, E - L), ACCENT)) }
      })
      const up = 1 - (1 - van.a) ** 3, a = (up * (0.62 + 0.38 * van.near)).toFixed(2), style = a + "|" + round((up - 1) * 30 * scale)
      if (style !== van.was) { van.was = style; l.el.style.opacity = a; l.el.style.transform = "translate3d(" + style.split("|")[1] + "px,0,0)" }
    }

    // What is still going on, close to the car because that is where the eyes are: Drift 86 m, and a thin line that fills up
    function drawLive(t) {
      const L_ = !(phoneUp > 0.3) && !row.a && D.rewards && D.rewards.live && D.rewards.live.text ? D.rewards.live : null
      if (L_) { live = { text: String(L_.text), value: L_.value === undefined || L_.value === null ? "" : String(L_.value), unit: L_.unit ? String(L_.unit) : "", part: clamp(Number(L_.part) || 0, 0, 1) }; liveAt = t }
      const a = L_ ? 1 : clamp(1 - (t - liveAt) / 250, 0, 1)
      if (!a) live = null
      draw("live", live ? [live.text, live.value, live.unit, round(live.part * 100), round(a * 10)].join("|") : "", (c, w) => {
        c.globalAlpha = a
        const name = calm(live.text), nw = width(c, name, 17), cells = live.value ? Z.wide(live.value, 17) : 0, uw = live.unit ? width(c, live.unit, 16) + 5 : 0
        const all = nw + (live.value ? 10 + cells + uw : 0), x = (w - all) / 2
        slab(c, x - 36, 0, all + 72, 40, { side: 0, color: ACCENT, at: x + all * live.part, a: 0.14 + 0.26 * live.part })
        text(c, name, x, 24, 17, INK)
        if (live.value) { digits(c, live.value, x + nw + 10, 24, 17, INK); if (live.unit) text(c, live.unit, x + nw + 15 + cells, 24, 16, SOFT) }
        Z.bar(c, x, 31, all, 3, live.part, ACCENT)
        c.globalAlpha = 1
      })
    }

    function frame() {
      raf = 0
      if (dead) return
      const t = now(), dt = min(0.1, (t - last) / 1000)
      last = t
      const show = !!D && allowed
      if (show !== shown) { shown = show; box.style.display = show ? "block" : "none"; if (show) resize(); if (opts.onShown) opts.onShown(show) }
      drawBlack(dt, t)
      if (!show) { phone.hide(); rival.hide(); phoneUp = 0; if (dark) raf = root.requestAnimationFrame(frame); return } // nothing runs until the next message
      const k = 1 - exp(-14 * dt)
      const to = clamp(Number(D.progress) || 0, 0, 1)
      hold = to < hold ? to : min(to, hold + (to - hold) * k + 0.002)
      money = money === null || abs(D.money - money) < 1 ? D.money : money + (D.money - money) * (1 - exp(-6 * dt))
      phoneUp = phone.draw(t, dt)
      drawPurse(t); drawCarHeat(t); drawPump(dt); drawPrompt(); drawMenu(); drawTask(t, dt); drawCount(t); drawRewards(t); drawCombo(dt); drawLive(t); drawTarget(dt)
      rival.draw(dt, counting > 0 || phoneUp > 0.3 && !!D.menu, imperial)
      raf = root.requestAnimationFrame(frame)
    }
    const wake = () => { if (!raf && !dead) { last = now(); raf = root.requestAnimationFrame(frame) } }

    function feed(d) {
      if (!d || typeof d !== "object") return
      if (!d.on) { D = null; hotCar = 0; money = null; gain = 0; paid = []; paidN = null; paidWas = []; live = null; goAt = -1e9; counting = 0; rival.feed(null); Z.unit("$"); return wake() }
      const t = now()
      const lv = d.car && typeof d.car === "object" ? clamp(round(Number(d.car.level) || 0), 0, 10) : 0, moved = !!(D && D.free) !== !!d.free || (D && D.unit) !== d.unit || !!lv !== !!hotCar
      if (lv !== hotCar) { if (D) hotAt = t; hotCar = lv }
      root.BeamForSpeedFree = d.free === true // the page with the result looks here
      if (Z.unit() !== Z.unit(d.unit || "$")) again() // the letters of all sums on the page
      fedAt = t; phone.feed(d.phone, t); rival.feed(d.card)
      d.money = Number(d.money) || 0
      const W_ = d.rewards && typeof d.rewards === "object" ? d.rewards : null, all = W_ ? list(W_.list).filter(e => e && e.text) : []
      let small = 0 // what the rewards brought stands in their own rows, not a second time under the money
      if (!W_ && paidN === null) paidN = 0 // nothing paid so far: the first one is news. (What is there in the very first message is not)
      if (W_ && Number.isFinite(W_.n)) {
        if (paidN !== null && W_.n > paidN) for (const e of fresh(paidWas, all, W_.n - paidN)) { small += Number(e.money) || 0; paid.push(Object.assign({ at: t, id: ++count }, e)) }
        while (paid.length > 3) paid.shift()
        paidN = W_.n; paidWas = all.map(e => Object.assign({}, e))
        combo = Number(W_.combo) || 0
      }
      if (D && small && abs(d.money - D.money - small) < 10) { /* only that */ }
      else if (D && d.money - D.money > 9 || D && D.money - d.money > 40) { gain = d.money - D.money; gainAt = t } // the slow drip at the pump is no news
      D = d
      if (moved) resize()
      wake()
    }

    root.addEventListener("resize", resize)
    resize()
    return {
      feed, resize,
      pose(p) { rival.pose(p) }, // with every picture of the game: where his car is
      key(name) { if (name) key = String(name).toUpperCase() },
      chase(yes) { yes = !!yes; if (yes !== chase) { chase = yes; resize() } }, // the lower middle belongs to what comes from behind then
      units(system) { imperial = system === "imperial"; again() },
      allow(yes) { allowed = yes !== false; wake() },
      info: () => ({ shown, money, chase, paid: paid.length, live: live && live.text, task: barOf, count: counting, phone: phone.info(), dark, rival: rival.info(), combo: row.a ? row.all.map(e => e.name) : null, mult: row.mult, target: van.X && van.X.name }),
      destroy() { dead = true; if (raf) root.cancelAnimationFrame(raf); root.removeEventListener("resize", resize); if (shown && opts.onShown) opts.onShown(false); box.remove(); black.remove() },
    }
  }

  root.BeamForSpeedHud = { create, fresh }
})(typeof window !== "undefined" ? window : globalThis)
