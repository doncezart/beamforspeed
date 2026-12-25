// The one look of Beam for Speed. Every screen takes its colours, type, shapes and icons from here and has none of its own. The rules in words: dev_tests/DESIGN.md
// Plain JavaScript without any framework. It must be loaded before the screens (index.js, Screen.vue, app.vue, the previews and the tests do that).
//
//   window.BeamForSpeedStyle = {C colours, R corners, T sizes of type, FACE names of the fonts, fonts(base, again), CSS, ICON, svg(id), kit for canvases}
//
// Sizes are points: 1080 points = the height of the screen. A page (DOM) says how big a point is with --u and has the class "bf": box.style.setProperty("--u", px + "px")

;(function (root) {
  "use strict"

  // ---- colours. Every one has a single job
  const C = {
    page: "#0b0d10", panel: "#13161b", raised: "#1c2027", high: "#272d36",            // surfaces, from the back to the front
    glass: "rgba(11,13,16,.78)", glassSoft: "rgba(11,13,16,.60)", glassFull: "rgba(11,13,16,.94)", // a panel that stands over the game
    line: "rgba(255,255,255,.09)", lineHigh: "rgba(255,255,255,.18)",
    ink: "#f4f6f8", soft: "rgba(244,246,248,.70)", faint: "rgba(244,246,248,.42)", ghost: "rgba(244,246,248,.14)", // text and what is lit; ghost = the empty part of a bar
    onInk: "#0b0d10", onAccent: "#1a0a02",                                              // text on white and on orange
    accent: "#ff7a2f",  // orange: what to do, and your goal
    danger: "#ff453a",  // red: police that act against you, a loss, broken
    caution: "#ffc53d", // yellow: watch out, soon, worn
    good: "#3ddc84",    // green: a gain, won, better
    ice: "#74c7ff",     // light blue: safe and hidden, nitrous, information
    blue: "#3f8cff",    // only the blue lamp of the police
  }
  const RGB = { ink: "244,246,248", dark: "11,13,16", accent: "255,122,47", danger: "255,69,58", caution: "255,197,61", good: "61,220,132", ice: "116,199,255" }
  const tint = (name, a) => "rgba(" + RGB[name] + "," + a + ")"

  // ---- corners and type
  const R = { small: 5, control: 8, panel: 14 } // keys and bars, rows and buttons, panels and cards. Instruments are circles, single words are pills (half the height)
  const T = { note: 14, small: 16, body: 19, lead: 23, title: 32, big: 48, huge: 96 } // nothing is smaller than note
  const FACE = { text: '"BFS Text","Overpass","Segoe UI",sans-serif', strong: '"BFS Strong","Overpass","Segoe UI Semibold","Segoe UI",sans-serif', mark: '"BFS Mark","Conthrax","Bahnschrift",sans-serif', race: '"BFS Mark","Conthrax","Bahnschrift",sans-serif', move: '"BFS Race","Conthrax","Bahnschrift",sans-serif' } // race = wide and upright: titles and big numbers. move = the same, leaning: only for the logo and the big moments (busted, 3 2 1)
  // Overpass: the letters of road signs. It comes with the game. Its line box is too deep, so words would stand too high in a button: that is set right here
  const FILES = [["BFS Text", "Overpass/static/Overpass-SemiBold.ttf", 1], ["BFS Strong", "Overpass/static/Overpass-Bold.ttf", 1], ["BFS Mark", "conthrax-sb.otf", 0], ["BFS Race", "conthrax-sb-it.otf", 0]]
  const BOX = { ascentOverride: "94%", descentOverride: "24%", lineGapOverride: "0%" }
  const asked = {}
  function fonts(base, again) { // loads them once for the whole page; again() is called for each one that is there
    if (!base || !root.FontFace || !root.document || !document.fonts) return
    for (const [name, file, box] of FILES) {
      if (!asked[name]) asked[name] = new FontFace(name, 'url("' + base + file + '")', box ? BOX : {}).load().then(f => { document.fonts.add(f); return true }, () => false)
      asked[name].then(ok => { if (ok && again) again() })
    }
  }

  // ---- icons: a grid of 24 x 24, one line width (2), round ends. s = drawn as a line, f = filled
  const ICON = {
    fuel: { s: "M4.500 20.500V5.500a2 2 0 0 1 2-2h5a2 2 0 0 1 2 2v15 M3 20.500h12 M7.500 10h3 M13.500 12.500h1.700a1.500 1.500 0 0 1 1.500 1.500v2.700a1.700 1.700 0 0 0 3.400 0V9.300L17 6.200" },
    repair: { s: "M14.700 6.300a4.500 4.500 0 0 1 5.300-1.600l-2.900 2.900.4 2 2 .4 2.900-2.900a4.500 4.500 0 0 1-6.100 5.500l-7.700 7.700a2.050 2.050 0 0 1-2.900-2.900l7.700-7.700a4.500 4.500 0 0 1 1.300-3.400Z" },
    spray: { s: "M6 11.500a2.500 2.500 0 0 1 2.500-2.500h4a2.500 2.500 0 0 1 2.500 2.500v7a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2Z M8.500 9V5.500h4V9 M6 14.500h9", f: "M18.200 4.500a1.200 1.200 0 1 0 .01 0Z M21.200 2.400a1.100 1.100 0 1 0 .01 0Z M21.200 7a1.100 1.100 0 1 0 .01 0Z" },
    job: { s: "M4 8.200 12 4l8 4.200v7.900L12 20.300l-8-4.200Z M4.300 8.400 12 12.400l7.700-4 M12 12.400v7.600" },
    goal: { s: "M12 21.200c-4.200-4-6.300-7.400-6.300-10.600a6.300 6.300 0 0 1 12.600 0c0 3.200-2.100 6.600-6.300 10.600Z", f: "M12 8.200a2.400 2.400 0 1 0 .01 0Z" },
    race: { s: "M5 21V4 M5 4.500h14.500v9H5", f: "M5 4.500h4.800v3H5Z M14.700 4.500h4.800v3h-4.800Z M9.800 7.500h4.900v3H9.800Z M5 10.500h4.800v3H5Z M14.700 10.500h4.800v3h-4.800Z" },
    event: { s: "M12 4.500v9.500", f: "M12 17.400a1.700 1.700 0 1 0 .01 0Z", w: 3 },
    hideout: { s: "M3 11 12 4.500 21 11 M5 10v10 M19 10v10 M9 20v-4.500h6V20" },
    garage: { s: "M3.500 10.500 12 4.500l8.500 6V20h-17Z M7.500 20v-6.500h9V20 M7.500 16.700h9" },
    police: { s: "M12 3.200 19.500 6v5.600c0 4.400-3 7.600-7.500 9.200-4.500-1.600-7.500-4.800-7.500-9.200V6Z", f: "M12 7.800l1.250 2.550 2.800.4-2.050 2 .5 2.800-2.500-1.350-2.500 1.350.5-2.800-2.050-2 2.800-.4Z" },
    car: { s: "M4 16.500v-3.700l2.200-5.100h11.600l2.200 5.100v3.700Z M6.600 16.500v2.200 M17.400 16.500v2.200 M4.600 12.300h14.800" },
    map: { s: "M3.600 6.600 9 4.400l6 2.400 5.400-2.200v12.800L15 19.600l-6-2.400-5.400 2.200Z M9 4.400v12.800 M15 6.800v12.800" },
    phone: { s: "M6.600 4.400 9.400 4l1.600 4.200-2 1.600a12 12 0 0 0 5.200 5.200l1.600-2 4.200 1.600-.4 2.800c-.2 1.400-1.200 2.200-2.600 2.200C10 19.600 4.400 14 4.400 7c0-1.400.8-2.400 2.200-2.600Z" },
    radio: { s: "M7 9.500h10v11H7Z M9 9.500V3.500 M10 13h4 M10 16.500h4" },
    close: { s: "M6.400 6.400 17.600 17.600 M17.600 6.400 6.400 17.600" },
    check: { s: "M5 12.600 9.800 17.400 19.200 7" },
    plus: { s: "M12 5v14 M5 12h14" },
    left: { s: "M14.500 5.500 8 12l6.500 6.500" }, right: { s: "M9.500 5.500 16 12l-6.500 6.500" }, up: { s: "M5.500 14.500 12 8l6.500 6.500" }, down: { s: "M5.500 9.500 12 16l6.500-6.500" },
    search: { s: "M10.700 4.200a6.500 6.500 0 1 0 .01 0Z M15.600 15.600l4.400 4.400" },
    cart: { s: "M3 4.500h2.600l2.300 10.600h9.700l2.200-7.600H6.400", f: "M9.300 17.700a1.500 1.500 0 1 0 .01 0Z M16.300 17.700a1.500 1.500 0 1 0 .01 0Z" },
    money: { s: "M3 6.500h18v11H3Z M6 9.500v5 M18 9.500v5", f: "M12 9.600a2.400 2.400 0 1 0 .01 0Z" },
    clock: { s: "M12 3.800a8.200 8.200 0 1 0 .01 0Z M12 7.700v4.600l3 1.900" },
    nitro: { s: "M8 21v-9.500a4 4 0 0 1 8 0V21Z M12 7.500V4 M9 4h6 M8 14.500h8" },
    heat: { s: "M12 21c-3.900 0-6.700-2.700-6.700-6.400 0-3 1.900-4.900 3.300-6.700.3 1.500 1 2.400 2 2.900-.2-3.200 1-5.900 3.600-7.800-.1 3 1 4.500 2.500 6.300 1.200 1.500 2 3 2 5.200 0 3.800-2.800 6.500-6.700 6.500Z" },
    plate: { s: "M4.500 7h15a1.500 1.500 0 0 1 1.500 1.500v7a1.500 1.500 0 0 1-1.500 1.500h-15A1.500 1.500 0 0 1 3 15.500v-7A1.500 1.500 0 0 1 4.500 7Z M7 10v4 M10.500 10v4 M14 10h3.500 M14 14h3.500" },
    truck: { s: "M4.700 17.500H2.500V6H15v11.500 M9.500 17.500h5.700 M15 9.500h3.500l3 3.800v4.200h-1.200 M5.500 9.200h6.500", f: "M7 15.500a2.300 2.300 0 1 0 .01 0Z M17.800 15.500a2.300 2.300 0 1 0 .01 0Z" }, // an armoured one
    shield: { s: "M12 3.200 19.500 6v5.600c0 4.400-3 7.600-7.500 9.200-4.500-1.600-7.500-4.800-7.500-9.200V6Z" },
    guard: { s: "M4.800 20c0-4 2.900-6.500 7.200-6.500s7.200 2.500 7.200 6.500", f: "M12 3.800a3.900 3.900 0 1 0 .01 0Z" },
    laser: { s: "M3.500 7.500H14v5.500H3.500Z M6.800 13l-1.200 6.500h3.600L10.400 13 M17.300 10.200H21.500 M16.800 6.700l3.400-1.900 M16.800 13.700l3.400 1.900" }, // a speed gun
    dot: { f: "M12 8.500a3.500 3.500 0 1 0 .01 0Z" },
  }
  ICON.mechanic = ICON.repair; ICON.both = ICON.repair // the same thing has the same sign wherever it stands
  const svg = (id, cls) => { const g = ICON[id] || ICON.dot; return `<svg class="bf-icon ${cls || ""}" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="${g.w || 2}" stroke-linecap="round" stroke-linejoin="round">${g.s ? `<path d="${g.s}"/>` : ""}${g.f ? `<path d="${g.f}" fill="currentColor" stroke="none"/>` : ""}</svg>` }

  // ---- canvases
  function rr(c, x, y, w, h, r) { // a rectangle with round corners, only the path
    r = Math.max(0, Math.min(r === undefined ? R.panel : r, w / 2, h / 2))
    c.beginPath(); c.moveTo(x + r, y)
    c.arcTo(x + w, y, x + w, y + h, r); c.arcTo(x + w, y + h, x, y + h, r); c.arcTo(x, y + h, x, y, r); c.arcTo(x, y, x + w, y, r); c.closePath()
  }
  function panel(c, x, y, w, h, r, fill, line) { // the surface everything over the game stands on
    rr(c, x, y, w, h, r); c.fillStyle = fill || C.glass; c.fill()
    if (line !== null) { rr(c, x + 0.5, y + 0.5, w - 1, h - 1, r === undefined ? R.panel - 0.5 : r - 0.5); c.strokeStyle = line || C.line; c.lineWidth = 1; c.stroke() }
  }
  function bar(c, x, y, w, h, part, color, back) { // how much of something: round ends, fills from the left. A negative w fills from the right
    const from = w < 0 ? x + w : x, all = Math.abs(w), len = all * Math.max(0, Math.min(1, part))
    rr(c, from, y, all, h, h / 2); c.fillStyle = back || C.ghost; c.fill()
    if (len > 0.3) { c.save(); rr(c, from, y, all, h, h / 2); c.clip(); c.fillStyle = color || C.ink; c.fillRect(w < 0 ? x - len : from, y, len, h); c.restore() }
  }
  // ---- light. Nothing has an outline or a pattern: a part of the display is a quiet shade, and what matters in it is a lamp that lights up what is around it
  const HOT = ["#ffb931", "#ff7a2f", "#ff453a"], loud = s => String(s === undefined || s === null ? "" : s).toUpperCase()
  const rgbs = {}
  const rgbOf = color => { // "#rrggbb" or "rgb..." > "r,g,b"
    if (rgbs[color]) return rgbs[color]
    const m = /^#(..)(..)(..)$/.exec(color)
    return (rgbs[color] = m ? [1, 2, 3].map(i => parseInt(m[i], 16)).join() : (String(color).match(/[\d.]+/g) || [255, 255, 255]).slice(0, 3).join())
  }
  function light(c, x, y, r, color, a, flat) { // light that falls from a lamp at x, y. It loses its strength fast, like real light. flat = how high the pool is compared with its width
    if (!(x - x === 0 && y - y === 0 && r > 0 && r < 1e5 && a > 0)) return // a number that never came: no light, but nothing breaks
    const q = rgbOf(color), g = c.createRadialGradient(0, 0, 0, 0, 0, r)
    g.addColorStop(0, "rgba(" + q + "," + a + ")"); g.addColorStop(0.25, "rgba(" + q + "," + (a * 0.52).toFixed(3) + ")"); g.addColorStop(0.55, "rgba(" + q + "," + (a * 0.16).toFixed(3) + ")"); g.addColorStop(1, "rgba(" + q + ",0)")
    c.save(); c.translate(x, y); if (flat) c.scale(1, flat); c.fillStyle = g; c.fillRect(-r, -r, 2 * r, 2 * r); c.restore()
  }
  function ray(c, x1, x2, y, at, color, a, w) { // a thin edge that catches the light of the lamp at "at"
    const g = c.createLinearGradient(x1, 0, x2, 0), q = rgbOf(color), k = Math.max(0.001, Math.min(0.999, (at - x1) / (x2 - x1) || 0.5))
    if (!(a > 0)) return
    g.addColorStop(0, "rgba(" + q + "," + (k < 0.02 ? a : 0) + ")"); g.addColorStop(k, "rgba(" + q + "," + a + ")"); g.addColorStop(1, "rgba(" + q + "," + (k > 0.98 ? a : 0) + ")")
    c.fillStyle = g; c.fillRect(x1, y, x2 - x1, w || 1.5)
  }
  // The shade behind a part: dark where the words begin, almost gone at the other end. side = where it is dark: -1 left, 1 right, 0 all of it.
  // color = the lamp in it, at = where that is (else at the dark end), a = how bright
  function slab(c, x, y, w, h, o) {
    o = o || {}
    const side = o.side === undefined ? -1 : o.side, r = Math.min(10, h / 2)
    const g = c.createLinearGradient(x, 0, x + w, 0), full = o.dark || 0.70, low = full * 0.16
    if (side < 0) { g.addColorStop(0, "rgba(8,10,13," + full * 0.3 + ")"); g.addColorStop(0.12, "rgba(8,10,13," + full + ")"); g.addColorStop(0.5, "rgba(8,10,13," + full * 0.92 + ")"); g.addColorStop(1, "rgba(8,10,13," + low + ")") }
    else if (side > 0) { g.addColorStop(0, "rgba(8,10,13," + low + ")"); g.addColorStop(0.5, "rgba(8,10,13," + full * 0.92 + ")"); g.addColorStop(0.88, "rgba(8,10,13," + full + ")"); g.addColorStop(1, "rgba(8,10,13," + full * 0.3 + ")") }
    else { g.addColorStop(0, "rgba(8,10,13," + low + ")"); g.addColorStop(0.22, "rgba(8,10,13," + full * 0.95 + ")"); g.addColorStop(0.78, "rgba(8,10,13," + full * 0.95 + ")"); g.addColorStop(1, "rgba(8,10,13," + low + ")") }
    rr(c, x, y, w, h, r); c.fillStyle = g; c.fill()
    if (!o.color) return
    const at = o.at === undefined ? (side < 0 ? x + 22 : side > 0 ? x + w - 22 : x + w / 2) : o.at, a = o.a === undefined ? 0.34 : o.a
    c.save(); rr(c, x, y, w, h, r); c.clip()
    light(c, at, y + h * 0.5, Math.max(h * 1.5, Math.min(190, w * 0.55)), o.color, a, Math.min(1, h / 90 + 0.25))
    ray(c, x, x + w, y + h - 1.5, at, o.color, Math.min(1, a * 2.4))
    c.restore()
  }
  // What is selected: it is lit. part = how much of it is held down already
  function pick(c, x, y, w, h, color, part) {
    c.save(); rr(c, x, y, w, h, R.control); c.clip()
    c.fillStyle = "rgba(244,246,248,.10)"; c.fillRect(x, y, w, h)
    light(c, x + 24, y + h / 2, w * 0.7, color, 0.62, 0.4)
    if (part > 0) { c.fillStyle = color; c.globalAlpha = 0.85; c.fillRect(x, y, w * part, h); c.globalAlpha = 1 }
    ray(c, x, x + w, y + h - 2, x + 24, color, 1, 2)
    c.restore()
  }
  function glow(c, color, size, paint) { const k = ((c.getTransform && c.getTransform()) || {}).d || 1; c.save(); c.shadowColor = color; c.shadowBlur = size * k; paint(); c.restore() } // not for what is painted with every frame
  // How much of something in steps. color = one colour or (i, n) => colour
  function steps(c, x, y, w, h, n, part, color, o) {
    o = o || {}
    const gap = o.gap || 3, cw = (w - gap * (n - 1)) / n, full = part * n, grow = o.grow || 0 // grow: the last one is that much higher than the first
    for (let i = 0; i < n; i++) {
      const hh = h - grow * (1 - i / Math.max(1, n - 1)), xx = x + i * (cw + gap), yy = y + h - hh, on = Math.max(0, Math.min(1, full - i))
      rr(c, xx, yy, cw, hh, 1.5); c.fillStyle = o.back || C.ghost; c.fill()
      if (on > 0.02) { c.save(); if (on < 1) { c.beginPath(); c.rect(xx, yy, cw * on, hh); c.clip(); rr(c, xx, yy, cw, hh, 1.5) } c.fillStyle = typeof color === "function" ? color(i, n) : color || C.ink; c.fill(); c.restore() }
    }
  }
  const face = (size, f) => size + "px " + (f || FACE.text)
  function text(c, s, x, y, size, color, align, f) { // gives back how wide it is
    c.font = face(size, f); c.fillStyle = color || C.ink; c.textAlign = align || "left"; c.textBaseline = "alphabetic"
    c.fillText(s, x, y)
    return c.measureText(s).width
  }
  function width(c, s, size, f) { c.font = face(size, f); return c.measureText(s).width }
  function fit(c, s, size, most, f, least) { least = least || 12; while (size > least && width(c, s, size, f) > most) size -= 0.5; return size } // smaller instead of cut
  // Numbers that change: every digit gets a cell of the same width, so nothing moves about. Gives back the width
  const CELL = 0.64, THIN = 0.30, cellOf = (ch, f) => (ch === "." || ch === "," || ch === ":" ? (f === FACE.race ? 0.36 : THIN) : f === FACE.race ? (ch === "1" ? 0.62 : ch === "-" ? 0.72 : 0.93) : CELL)
  const wide = (s, size, f) => { let w = 0; for (const ch of String(s)) w += cellOf(ch, f) * size; return w }
  function digits(c, s, x, y, size, color, align, f) {
    s = String(s)
    const w = wide(s, size, f); let at = align === "right" ? x - w : align === "center" ? x - w / 2 : x
    c.font = face(size, f || FACE.strong); c.fillStyle = color || C.ink; c.textAlign = "center"; c.textBaseline = "alphabetic"
    for (const ch of s) { const k = cellOf(ch, f) * size; c.fillText(ch, at + k / 2, y); at += k }
    return w
  }
  // A key. ask = the game wants it pressed now (white); else a quiet hint. x = its middle, y = the middle of its height. Gives back the width
  const keyWide = (c, name, h) => Math.max(h, width(c, name, h * 0.62, FACE.strong) + h * 0.62)
  function key(c, name, x, y, h, ask) {
    const w = keyWide(c, name, h)
    rr(c, x - w / 2, y - h / 2, w, h, R.small); c.fillStyle = ask ? C.ink : "rgba(244,246,248,.15)"; c.fill()
    if (!ask) { rr(c, x - w / 2 + 0.5, y - h / 2 + 0.5, w - 1, h - 1, R.small - 0.5); c.strokeStyle = "rgba(244,246,248,.30)"; c.lineWidth = 1; c.stroke() }
    text(c, name, x, y + h * 0.225, h * 0.62, ask ? C.onInk : C.ink, "center", FACE.strong)
    return w
  }
  const paths = {}
  function icon(c, id, x, y, size, color, heavy) { // x, y = its middle, size = of the whole grid. heavy = a thicker line for very small ones
    const g = ICON[id] || ICON.dot, z = size / 24
    if (!root.Path2D) return
    const p = paths[id] || (paths[id] = { s: g.s && new Path2D(g.s), f: g.f && new Path2D(g.f) })
    c.save(); c.translate(x, y); c.scale(z, z); c.translate(-12, -12)
    c.strokeStyle = c.fillStyle = color || C.ink; c.lineWidth = heavy || g.w || 2; c.lineCap = c.lineJoin = "round"
    if (p.s) c.stroke(p.s)
    if (p.f) c.fill(p.f)
    c.restore()
  }

  // ---- words. No shouting: size and weight make things important, not capitals
  const KEEP = /^(PIT|EMP|RTS|GPS|SUV|RPM|ABS|HP|USA|ETK|BX|V\d+|I\d|\d.*)$/
  function calm(s) { // "SPIKES AHEAD" > "Spikes ahead"; what is not all in capitals stays as it is
    s = String(s === undefined || s === null ? "" : s)
    if (/[a-z]/.test(s) || !/[A-Z]{2}/.test(s)) return s.charAt(0).toUpperCase() + s.slice(1)
    return s.split(" ").map((w, i) => (KEEP.test(w.replace(/[^\w]/g, "")) ? w : i ? w.toLowerCase() : w.charAt(0) + w.slice(1).toLowerCase())).join(" ")
  }
  const commas = v => String(v).replace(/\B(?=(\d{3})+(?!\d))/g, ",")

  // ---- sums. Dollars in the career, points in freeplay: whoever gets the messages of the mode says which (unit), and everything on the page writes it the same way
  let UNIT = "$"
  const unit = u => (u === undefined ? UNIT : (UNIT = u === "points" ? "points" : "$"))
  const sum = (v, sign) => { v = Math.round(Number(v) || 0); const n = commas(Math.abs(v)), s = v < 0 ? "-" : sign && v > 0 ? "+" : ""; return UNIT === "points" ? s + n + " pts" : s + "$" + n } // sign: also a plus
  const sums = s => (UNIT === "points" && typeof s === "string" ? s.replace(/([-+\u2013]?)\$\s?(\d+(?:,\d{3})*(?:\.\d+)?)/g, "$1$2 pts") : s) // the same for a sentence somebody else wrote
  // A sum in the big letters with cells: the dollar in front or a small PTS behind it. x = its right end. Gives back how wide it is
  function cash(c, v, x, y, size, color, o) {
    o = o || {}
    v = Math.round(Number(v) || 0)
    const n = (v < 0 ? "-" : o.sign && v > 0 ? "+" : "") + (UNIT === "points" ? "" : o.mark ? "" : "$") + commas(Math.abs(v)), w = cashWide(v, size, o)
    if (c) {
      if (UNIT === "points") { text(c, "PTS", x, y, size * 0.6, o.mark || color, "right", FACE.race); digits(c, n, x - w + wide(n, size, FACE.race), y, size, color, "right", FACE.race) }
      else { digits(c, n, x, y, size, color, "right", FACE.race); if (o.mark) text(c, "$", x - wide(n, size, FACE.race) - 4, y, size * 0.92, o.mark, "right", FACE.race) }
    }
    return w
  }
  const cashWide = (v, size, o) => { const n = (v < 0 ? "-" : o && o.sign && v > 0 ? "+" : "") + (UNIT === "points" || o && o.mark ? "" : "$") + commas(Math.abs(Math.round(v))); return wide(n, size, FACE.race) + (UNIT === "points" ? size * 1.95 : o && o.mark ? size * 0.92 + 4 : 0) }

  // ---- the box of a part on the page, on whole pixels, and m = the transform for its canvas. Everything on the driving display stands straight: tilting it was tried
  // turned towards the middle in three versions and wanted none of them. Do not bring a tilt back
  function box(x, y, w, h) {
    const left = Math.round(x), top = Math.round(y)
    return { left, top, w: Math.ceil(w + x - left), h: Math.ceil(h + y - top), m: [1, 0, 0, 1, Math.max(0, x - left), Math.max(0, y - top)] }
  }

  // ---- pages. The parts every page is made of; a page only adds where they stand
  const u = n => "calc(" + n + " * var(--u, 1px))"
  const CSS = `
.bf { --page: ${C.page}; --panel: ${C.panel}; --raised: ${C.raised}; --high: ${C.high}; --glass: ${C.glass}; --glass-full: ${C.glassFull}; --line: ${C.line}; --line-high: ${C.lineHigh};
  --ink: ${C.ink}; --soft: ${C.soft}; --faint: ${C.faint}; --ghost: ${C.ghost}; --on-ink: ${C.onInk}; --on-accent: ${C.onAccent};
  --accent: ${C.accent}; --danger: ${C.danger}; --caution: ${C.caution}; --good: ${C.good}; --ice: ${C.ice};
  --r-small: ${u(R.small)}; --r-control: ${u(R.control)}; --r-panel: ${u(R.panel)}; --side: ${u(64)};
  --t-note: ${u(T.note)}; --t-small: ${u(T.small)}; --t-body: ${u(T.body)}; --t-lead: ${u(T.lead)}; --t-title: ${u(T.title)}; --t-big: ${u(T.big)}; --t-huge: ${u(T.huge)};
  --text: ${FACE.text}; --strong: ${FACE.strong}; --mark: ${FACE.mark}; --race: ${FACE.race}; --hot-down: linear-gradient(${HOT[0]}, ${HOT[1]} 45%, ${HOT[2]}); --lit: radial-gradient(ellipse 62% 190% at 9% 50%, rgba(255,122,47,.66), rgba(255,122,47,.26) 45%, rgba(255,122,47,0) 100%), rgba(244,246,248,.10); --lit-edge: inset 0 ${u(-2)} 0 0 rgba(255,122,47,.90), 0 ${u(10)} ${u(44)} rgba(255,122,47,.20); --lit-bad: radial-gradient(ellipse 80% 190% at 50% 50%, rgba(255,69,58,.66), rgba(255,69,58,.16) 100%), rgba(244,246,248,.10); --move: .16s; --ease: cubic-bezier(.2,.8,.2,1);
  color: var(--ink); font-family: var(--text); font-weight: 400; font-size: var(--t-body); line-height: 1.3; -webkit-font-smoothing: antialiased; user-select: none; -webkit-user-select: none; }
.bf *, .bf *::before, .bf *::after { box-sizing: border-box; }
.bf .bf-icon { width: 1.25em; height: 1.25em; flex: none; display: block; }
.bf .bf-num { font-family: var(--strong); font-variant-numeric: tabular-nums; white-space: nowrap; }
.bf .bf-num i { font-style: normal; display: inline-block; text-align: center; width: ${CELL}em; } .bf .bf-num i.p { width: ${THIN}em; }
.bf .bf-logo { font-family: var(--mark); text-transform: uppercase; line-height: 1; white-space: nowrap; width: max-content; transform: skewX(-9deg); transform-origin: 0 100%; font-size: ${u(66)}; }
.bf .bf-logo b { display: block; font-weight: 400; font-size: .3em; letter-spacing: .1em; } .bf .bf-logo strong { display: block; font-weight: 400; margin-top: .06em; color: transparent; background: var(--hot-down); -webkit-background-clip: text; background-clip: text; filter: drop-shadow(0 0 ${u(18)} rgba(255,90,40,.45)); }
.bf .bf-title { font-family: var(--race); font-weight: 400; font-size: ${u(32)}; line-height: 1.2; margin: 0; text-transform: uppercase; }
.bf .bf-sub { font-size: var(--t-body); color: var(--soft); margin: ${u(6)} 0 0; }
.bf .bf-group { font-size: var(--t-small); color: var(--soft); }
.bf .bf-key { display: inline-grid; place-items: center; font: 400 ${u(15)}/1 var(--strong); min-width: ${u(25)}; height: ${u(25)}; text-transform: capitalize; padding: 0 ${u(8)}; border-radius: var(--r-small); color: var(--ink); background: rgba(244,246,248,.15); box-shadow: inset 0 0 0 1px rgba(244,246,248,.30); }
.bf .bf-keys { display: flex; align-items: center; gap: ${u(24)}; font-size: var(--t-small); color: var(--soft); } .bf .bf-keys > * { display: flex; align-items: center; gap: ${u(8)}; white-space: nowrap; }
.bf .bf-panel { background: rgba(8,10,13,.74); border-radius: var(--r-panel); }
.bf .bf-dialog { background: radial-gradient(ellipse 70% 60% at 50% 0%, rgba(255,240,230,.10), rgba(255,240,230,0) 100%), rgba(12,14,18,.96); border-radius: var(--r-panel); box-shadow: 0 ${u(24)} ${u(80)} rgba(0,0,0,.6); padding: ${u(32)}; }
.bf .bf-btn { display: flex; align-items: center; justify-content: center; gap: ${u(10)}; height: ${u(52)}; padding: 0 ${u(22)}; border: 0; border-radius: var(--r-control); font: 400 var(--t-body)/1 var(--text); color: var(--ink); background: rgba(244,246,248,.08); white-space: nowrap; cursor: pointer; outline: none; }
.bf .bf-btn.main { font-family: var(--race); text-transform: uppercase; background: var(--accent); color: var(--on-accent); }
.bf .bf-btn.at { background: var(--lit); box-shadow: var(--lit-edge); } .bf .bf-btn.main.at { background: radial-gradient(ellipse 60% 120% at 50% 0%, #ffb27f, var(--accent) 100%); color: var(--on-accent); box-shadow: 0 0 ${u(56)} rgba(255,122,47,.55); } .bf .bf-btn.bad.at { background: var(--lit-bad); box-shadow: inset 0 ${u(-2)} 0 0 rgba(255,69,58,.9); }
.bf .bf-btn.off { opacity: .4; }
.bf .bf-tag { display: inline-flex; align-items: center; height: ${u(24)}; padding: 0 ${u(10)}; border-radius: ${u(12)}; font: 400 var(--t-note)/1 var(--text); color: var(--ink); background: rgba(244,246,248,.13); white-space: nowrap; }
.bf .bf-tag.new { background: var(--good); color: var(--on-ink); }
.bf .bf-bar { position: relative; height: ${u(6)}; border-radius: ${u(3)}; background: var(--ghost); overflow: hidden; } .bf .bf-bar > i { position: absolute; inset: 0 auto 0 0; background: var(--ink); }
.bf .bf-cash { font-family: var(--race); white-space: nowrap; } .bf .bf-up { color: var(--good); } .bf .bf-down { color: var(--danger); }
`

  root.BeamForSpeedStyle = { C, RGB, tint, R, T, FACE, fonts, ICON, svg, CSS, u, rr, panel, bar, face, text, width, fit, digits, wide, key, keyWide, HOT, rgbOf, light, ray, slab, pick, box, glow, steps, loud, icon, calm, commas, unit, sum, sums, cash, cashWide, CELL, THIN }
})(typeof window !== "undefined" ? window : globalThis)
