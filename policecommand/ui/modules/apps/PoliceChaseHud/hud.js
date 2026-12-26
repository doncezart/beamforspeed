// The one display: the instrument (speed, revs, gear, nitrous, fuel, lamps), the map, the circle with what comes from where, heat, alerts,
// EMP effect. In Beam for Speed it is there all the time (idle = no chase), else only during a chase.
// Plain JavaScript without any framework: the game page (index.js, app.vue) and the preview (dev_tests/hud_preview.html) use this file.
// It only defines window.PoliceChaseHud. What it is fed with comes from lib/hudFeed.lua, see there.
//
//   const hud = PoliceChaseHud.create(element, {fonts: "/ui/common/", onShown: shown => {}})
//   hud.feed(data)      about 20 times a second          hud.roads(list)       the streets around the car
//   hud.streams(data)   the game's engineInfo, electrics
//   hud.car(data)       what Beam for Speed sends about the car and the places around: nitrous, fuel, lamps, tyres, parts, marks, alert; {on: false}: none
//                       and the picker for directions (route), the powers (powers, powersKey, powersN, powersNextKey), fx = how strong the effects at the edge are,
//                       the police want you to pull over (stop), a law was broken (law), what the player is in the middle of (event: its place on the circle)
//                       look = where the camera looks (rad, like h), marks of kind patrol with range, fan (rad to each side of h, none = all round), near (m on every side), sees, id, h, vx, vy, risk = {text, near}: a patrol car may come after you for that
//                       marks of kind hideout {x, y, r, inside}: they do not look there and the time runs faster. v = speed over ground (m/s), only used while the
//                       game's own electrics.airspeed (the same, every frame) is missing. law = {n, text, by = 'police' | 'witness' | nil}
//   data.lookout        {x, y, r} while they have lost the player: where it was last seen and how far around it they look
//                       clk (both messages) = the game's os.clock() when it was sent: evens out messages that come late
//   hud.result(true)    the page with the result of the chase is up (BeamForSpeedHud/result.js): the final screen here stays away
//   hud.units("metric" | "imperial")   hud.allow(false) while a menu is open   hud.destroy()
//   hud.fx(false)       no effects of speed at the edge of the screen; 0..1 = how strong, true = 1
//
// Every part is its own small canvas and is only drawn again when it changed. Sizes are in points: 1080 points = the height of the screen.

;(function (root) {
  "use strict"

  // colours, type, corners and the signs of all screens: BeamForSpeedStyle/style.js. Nothing here has a look of its own
  const Z = root.BeamForSpeedStyle, { C, RGB, tint, rr, bar, digits, text, width, fit, calm, slab, light, ray, steps, loud } = Z
  const INK = C.ink, SOFT = C.soft, FAINT = C.faint, GHOST = C.ghost, EDGE = C.line, ACCENT = C.accent, RED = C.danger, AMBER = C.caution, GREEN = C.good, ICE = C.ice, BLUE = C.blue
  const STRONG = Z.FACE.strong, RACE = Z.FACE.race, MOVE = Z.FACE.move, DARK = a => tint("dark", a), LIGHT = a => tint("ink", a)
  const TAU = Math.PI * 2, RAD = Math.PI / 180
  const { sin, cos, min, max, abs, floor, round, sqrt, pow, random, exp, hypot, PI } = Math
  const clamp = (v, a, b) => (v < a ? a : v > b ? b : v)
  const near = (a, b, rate, dt) => a + (b - a) * (1 - exp(-rate * dt)) // moves a towards b, the same at every frame rate
  const turn = (a, b, rate, dt) => a + (((b - a + PI) % TAU + TAU) % TAU - PI) * (1 - exp(-rate * dt))
  const font = Z.face
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : []) // an empty Lua table arrives as {}

  const STATUS = {
    pullover: ["Pull over", INK], pursuit: ["Pursuit", INK], losing: ["Losing them", ICE], searching: ["Searching", ICE],
    cooldown: ["Cooldown", ICE], spotted: ["Spotted", RED], busting: ["Get moving", RED], busted: ["Busted", RED], escaped: ["You got away", ICE],
  }
  const heatTone = l => (l >= 8 ? RED : l >= 4 ? AMBER : INK) // white, yellow, red: the same everywhere a heat is shown
  const mix = (a, b, t) => "rgb(" + a.map((v, i) => round(v + (b[i] - v) * t)).join() + ")"
  const watched = v => (v < 0.5 ? mix([244, 246, 248], [255, 197, 61], v * 2) : mix([255, 197, 61], [255, 69, 58], v * 2 - 1)) // suspicion: white, yellow, red

  // -------------------------------------------------------------------------------------------------------------------------------
  // Drawing helpers
  // -------------------------------------------------------------------------------------------------------------------------------

  const panel = (c, x, y, w, h, r, line) => Z.panel(c, x, y, w, h, r, C.glass, line) // what stands over the game
  function band(c, x, y, r1, r2, from, to) {
    c.beginPath(); c.arc(x, y, r2, from, to); c.arc(x, y, r1, to, from, true); c.closePath()
  }
  function disc(c, x, y, r, fill, line) { // an instrument
    c.beginPath(); c.arc(x, y, r, 0, TAU); c.fillStyle = fill || C.glass; c.fill()
    if (line !== null) { c.beginPath(); c.arc(x, y, r - 0.5, 0, TAU); c.strokeStyle = line || EDGE; c.lineWidth = 1; c.stroke() }
  }
  const clock = t => floor(t / 60) + ":" + String(floor(t % 60)).padStart(2, "0")

  const icon = {
    car(c, x, y, w, h, fill, line) { // from above, nose up
      c.beginPath()
      c.moveTo(x - w * 0.34, y - h / 2); c.quadraticCurveTo(x, y - h * 0.56, x + w * 0.34, y - h / 2)
      c.lineTo(x + w / 2, y - h * 0.34); c.lineTo(x + w / 2, y + h * 0.4); c.lineTo(x + w * 0.4, y + h / 2)
      c.lineTo(x - w * 0.4, y + h / 2); c.lineTo(x - w / 2, y + h * 0.4); c.lineTo(x - w / 2, y - h * 0.34); c.closePath()
      if (fill) { c.fillStyle = fill; c.fill() }
      if (line) { c.strokeStyle = line; c.lineWidth = 1.4; c.stroke() }
    },
    arrow(c, x, y, s, fill) {
      c.beginPath(); c.moveTo(x, y - s); c.lineTo(x + s * 0.72, y + s * 0.8); c.lineTo(x, y + s * 0.42); c.lineTo(x - s * 0.72, y + s * 0.8); c.closePath()
      c.fillStyle = fill; c.fill()
    },
    heli(c, x, y, s, color, spin) { // from above, nose up
      c.save(); c.translate(x, y); c.strokeStyle = c.fillStyle = color; c.lineCap = "round"
      c.beginPath(); c.ellipse(0, -s * 0.1, s * 0.3, s * 0.5, 0, 0, TAU); c.fill()
      c.lineWidth = s * 0.17; c.beginPath(); c.moveTo(0, s * 0.2); c.lineTo(0, s); c.moveTo(-s * 0.26, s * 0.95); c.lineTo(s * 0.26, s * 0.95); c.stroke()
      c.translate(0, -s * 0.1); c.rotate(spin || 0.7); c.lineWidth = s * 0.13
      c.beginPath(); c.moveTo(-s, 0); c.lineTo(s, 0); c.moveTo(0, -s); c.lineTo(0, s); c.stroke()
      c.restore()
    },
    eye(c, x, y, s, open, color) { // open: 0 nearly shut, 1 wide open
      const h = s * (0.34 + 0.72 * open), lid = () => { c.beginPath(); c.moveTo(x - s, y); c.quadraticCurveTo(x, y - h * 1.5, x + s, y); c.quadraticCurveTo(x, y + h * 1.5, x - s, y); c.closePath() }
      c.save(); lid(); c.clip(); c.fillStyle = color; c.beginPath(); c.arc(x, y, s * 0.40, 0, TAU); c.fill()
      c.fillStyle = C.page; c.beginPath(); c.arc(x, y, s * 0.16, 0, TAU); c.fill(); c.restore()
      lid(); c.strokeStyle = color; c.lineWidth = s * 0.17; c.lineJoin = "round"; c.stroke()
    },
    lights(c, x, y, s, beat) { // the light bar of a police car. beat: undefined = calm, 0 or 1 = which side is bright
      const h = s * 0.42, part = (from, to, color, dim) => { c.globalAlpha = all * (dim ? 0.38 : 1); c.fillStyle = color; c.beginPath(); c.moveTo(x + from, y - h); c.lineTo(x + to, y - h); c.lineTo(x + to, y + h); c.lineTo(x + from, y + h); c.closePath(); c.fill() }
      const all = c.globalAlpha === undefined ? 1 : c.globalAlpha, e = s + 1.8
      c.fillStyle = "rgba(11,13,16,.86)"; c.beginPath(); c.moveTo(x - e + 1.5, y - h - 1.8); c.lineTo(x + e - 1.5, y - h - 1.8); c.lineTo(x + e, y - h - 0.3); c.lineTo(x + e, y + h + 1.8); c.lineTo(x - e, y + h + 1.8); c.lineTo(x - e, y - h - 0.3); c.closePath(); c.fill()
      part(-s, -s * 0.16, RED, beat === 1); part(s * 0.16, s, BLUE, beat === 0); part(-s * 0.16, s * 0.16, INK, beat !== undefined)
      c.globalAlpha = all
    },
    bang(c, x, y, s, color) { // an exclamation mark with a dark edge
      const shape = () => { c.beginPath(); c.moveTo(x - s * 0.26, y - s); c.lineTo(x + s * 0.26, y - s); c.lineTo(x + s * 0.15, y + s * 0.34); c.lineTo(x - s * 0.15, y + s * 0.34); c.closePath(); c.moveTo(x + s * 0.24, y + s * 0.78); c.arc(x, y + s * 0.78, s * 0.24, 0, TAU) }
      c.lineJoin = "round"; c.strokeStyle = "rgba(11,13,16,.85)"; c.lineWidth = 3; shape(); c.stroke(); c.fillStyle = color; shape(); c.fill()
    },
    rams(c, x, y, s, a, color) { // two arrows that run along a
      c.save(); c.translate(x, y); c.rotate(a); c.strokeStyle = color; c.lineWidth = s * 0.28; c.lineCap = c.lineJoin = "round"
      for (const k of [-0.62, 0.24]) { c.beginPath(); c.moveTo(-s * 0.8, s * (k - 0.3)); c.lineTo(0, s * (k + 0.42)); c.lineTo(s * 0.8, s * (k - 0.3)); c.stroke() }
      c.restore()
    },
    rammer(c, x, y, s, color) { // a heavy front with its bar, coming at you
      c.fillStyle = color
      c.beginPath(); c.moveTo(x - s * 0.62, y - s * 0.95); c.lineTo(x + s * 0.62, y - s * 0.95); c.lineTo(x + s * 0.78, y - s * 0.42); c.lineTo(x + s, y - s * 0.3); c.lineTo(x + s, y + s * 0.4); c.lineTo(x - s, y + s * 0.4); c.lineTo(x - s, y - s * 0.3); c.lineTo(x - s * 0.78, y - s * 0.42); c.closePath(); c.fill()
      c.fillRect(x - s * 0.9, y + s * 0.3, s * 0.36, s * 0.5); c.fillRect(x + s * 0.54, y + s * 0.3, s * 0.36, s * 0.5)
      c.fillStyle = "rgba(11,13,16,.92)"
      c.beginPath(); c.moveTo(x - s * 0.46, y - s * 0.76); c.lineTo(x + s * 0.46, y - s * 0.76); c.lineTo(x + s * 0.56, y - s * 0.42); c.lineTo(x - s * 0.56, y - s * 0.42); c.closePath(); c.fill()
      for (const k of [-0.42, 0.24]) c.fillRect(x + s * k, y - s * 0.2, s * 0.18, s * 0.6)
      c.fillRect(x - s * 0.42, y + s * 0.02, s * 0.84, s * 0.15)
    },
    side(c, x, y, s, a, color) { // a car that comes out from the side
      c.save(); c.translate(x, y); c.rotate(a + PI); icon.car(c, 0, s * 0.28, s * 0.9, s * 1.4, color)
      c.strokeStyle = color; c.lineWidth = s * 0.24; c.beginPath(); c.moveTo(-s * 0.6, -s * 0.72); c.lineTo(0, -s * 1.12); c.lineTo(s * 0.6, -s * 0.72); c.stroke(); c.restore()
    },
  }

  // Signs on a grid of 24 x 24, one line width (2) for all: s = drawn as a line, f = filled (holes stay open). The lamps look like the ones in every car
  const RINGED = "M18.6 12A6.6 6.6 0 1 1 5.4 12A6.6 6.6 0 1 1 18.6 12Z M4.42 5.18A10.2 10.2 0 0 0 4.42 18.82 M19.58 5.18A10.2 10.2 0 0 1 19.58 18.82"
  const LAMP_BOWL = "M13.4 5.2c5 0 8.2 2.8 8.2 6.8s-3.2 6.8-8.2 6.8c-1-4-1-9.6 0-13.6Z"
  const SIGN = {
    engine: { s: "M8.6 5.4h6.6 M11.9 5.4v3.4 M6.2 11.4 8.8 8.8h6l2.6 2.6v4.2l-2.6 2.8H9.2l-3-2.8Z M2.4 9.6v7 M2.4 13.1h3.8", f: "M17.4 11.9h1.7V9.6h3.5v8.2h-3.5v-2.3h-1.7Z" },
    oil: { s: "M6.4 10.4h7.8l6.2-3-5.4 9.4H6.4Z M8.4 7h4 M10.4 7v3.4 M6.4 12.8 1.8 10.2v-1.8", f: "M21.5 11.6c1 1.5 1.5 2.3 1.5 3.1a1.5 1.5 0 0 1-3 0c0-.8.5-1.6 1.5-3.1Z" },
    coolant: { s: "M12 2.6v11 M12 3.6h3.8 M12 7h3.8 M12 10.4h3.8 M1.8 14.8q1.6-1.8 3.2 0t3.2 0 M15.8 14.8q1.6-1.8 3.2 0t3.2 0 M1.8 20.4q1.7-1.8 3.4 0t3.4 0 3.4 0 3.4 0 3.4 0 3.4 0", f: "M14.9 15.2A2.9 2.9 0 1 1 9.1 15.2A2.9 2.9 0 1 1 14.9 15.2Z" },
    battery: { s: "M2.8 8h18.4v11H2.8Z M6 13.5h4 M14 13.5h4 M16 11.5v4", f: "M5 4.4h4.4V8H5Z M14.6 4.4H19V8h-4.4Z" },
    brakes: { s: RINGED + " M12 8.6v3.8", f: "M13.3 15.3A1.3 1.3 0 1 1 10.7 15.3A1.3 1.3 0 1 1 13.3 15.3Z" },
    handbrake: { s: RINGED + " M10.5 15.4V8.7h2.1a2.1 2.1 0 0 1 0 4.2h-2.1" },
    abs: { s: "M4.8 7.2A8.7 8.7 0 0 1 19.2 7.2 M4.8 16.8A8.7 8.7 0 0 0 19.2 16.8 M3.2 4.6A11.3 11.3 0 0 0 3.2 19.4 M20.8 4.6A11.3 11.3 0 0 1 20.8 19.4", t: "M4.3 15 6.6 9l2.3 6 M5.2 13h2.8 M10.6 9v6h1.9a1.65 1.65 0 0 0 0-3.3h-1.9 M12.3 11.7a1.35 1.35 0 0 0 0-2.7h-1.7 M19.4 9.9c-.5-.6-1.1-.9-1.9-.9-1 0-1.7.5-1.7 1.4 0 2 3.8 1.1 3.8 3.1 0 1-.8 1.5-1.9 1.5-.9 0-1.6-.3-2.1-1" },
    tc: { s: "M9 16.4c-5 1.2 1.4 3.4-3.8 5.4 M18.8 16.4c-5 1.2 1.4 3.4-3.8 5.4", f: "M7.6 2.2h8.8l1.7 4.3 1.5 1.3v6.4h-3v-1.8H7.4v1.8h-3V7.8l1.5-1.3Z M8.9 4.1l-1 2.6h8.2l-1-2.6Z M6.1 8.8v1.7h2.7V8.8Z M15.2 8.8v1.7h2.7V8.8Z" },
    lights: { s: LAMP_BOWL + " M9.6 6.2 2.6 8.4 M9.1 10.1l-7 2.2 M9.1 14l-7 2.2 M9.6 17.9l-7 2.2" },
    beam: { s: LAMP_BOWL + " M9.6 6.2h-7 M9.1 10.1h-7 M9.1 13.9h-7 M9.6 17.8h-7" },
    door: { s: "M8.3 3.2c2.2-.8 5.2-.8 7.4 0l1 2.6v13l-1 2.2c-2.2.6-5.2.6-7.4 0l-1-2.2v-13Z M7.8 9.4c2.6-1.1 5.8-1.1 8.4 0 M8.2 17.2h7.6 M7.3 10.6l-5.1 3.8 M16.7 10.6l5.1 3.8" },
    // the player's powers
    p_oil: { f: "M12 1.8c4.2 5.4 7 9 7 12.9a7 7 0 0 1-14 0c0-3.9 2.8-7.5 7-12.9Z" }, // a drop
    p_smoke: { f: "M6.6 19.4a5 5 0 0 1-.7-9.95A6.7 6.7 0 0 1 18.7 9.3a5.1 5.1 0 0 1-.5 10.1Z" }, // a cloud
    p_jammer: { f: "M14.8 1.4 4.4 13.7h6.2L8.8 22.6 19.6 9.9h-6.5Z" }, // the sign for electricity
    p_pulse: { s: "M1.6 12.8h4.7L9.4 4.6l5 15 2.9-6.8h5.1", w: 2.8 }, // a heartbeat
    p_spikes: { s: "M2.4 20h19.2", f: "M2.6 17.6 5.7 5.2l3.1 12.4Z M8.9 17.6 12 5.2l3.1 12.4Z M15.2 17.6l3.1-12.4 3.1 12.4Z" },
    p_ghost: { f: "M12 2.4a7.6 7.6 0 0 1 7.6 7.6v11.4l-2.6-2-2.5 2-2.5-2-2.5 2-2.5-2-2.6 2V10A7.6 7.6 0 0 1 12 2.4Z M10.6 10.4a1.6 1.6 0 1 0-3.2 0a1.6 1.6 0 1 0 3.2 0Z M16.6 10.4a1.6 1.6 0 1 0-3.2 0a1.6 1.6 0 1 0 3.2 0Z" },
    off: { s: "M5.6 5.6l12.8 12.8 M18.4 5.6 5.6 18.4" },
    // what the police can do
    d_grapple: { s: "M12 2.6v11.4a4 4 0 0 1-8 0 M12 14a4 4 0 0 0 8 0 M1.900 15.700 4 13.600l2.100 2.100 M17.900 15.700 20 13.600l2.100 2.100" },
    d_block: { s: "M2.800 7.500h18.400v7H2.800Z M6.500 14.500V20 M17.500 14.500V20 M9.800 7.500l-3.600 7 M15.300 7.500l-3.600 7 M20.800 7.500l-3.600 7" },
    d_chaser: { s: "M4.800 12.200l2-5.200h10.400l2 5.200 M3.400 12.200h17.200v6H3.400Z M6.400 18.200v2.600 M17.600 18.200v2.600", f: "M8.200 2.200h7.600v2.600H8.200Z M5.600 13.900h3.400v2.300H5.600Z M15 13.900h3.400v2.300H15Z" }, // the front of a police car: lights on the roof, headlights on
    d_cutoff: { s: "M5 20.500V9.500h12.500 M13 4.500l5 5-5 5", w: 2.4 },
  }
  SIGN.d_emp = SIGN.p_jammer; SIGN.d_spikes = SIGN.p_spikes
  if (root.Path2D) for (const id in SIGN) for (const k of ["s", "t", "f"]) if (SIGN[id][k]) SIGN[id][k] = new Path2D(SIGN[id][k])
  function sign(c, id, x, y, size, color) { // size = of the whole grid; ABS has thinner lines for its letters, or they run together
    const g = SIGN[id], z = size / 24
    if (!g) return
    c.save(); c.translate(x, y); c.scale(z, z); c.translate(-12, -12)
    c.strokeStyle = c.fillStyle = color; c.lineWidth = g.w || 2; c.lineCap = c.lineJoin = "round"
    if (g.s) c.stroke(g.s)
    if (g.t) { c.lineWidth = 1.5; c.stroke(g.t) }
    if (g.f) c.fill(g.f, "evenodd")
    c.restore()
  }
  const LAMPS = ["door", "handbrake", "brakes", "abs", "tc", "engine", "oil", "coolant", "battery", "lights"] // from left to right
  const LIT = { door: AMBER, handbrake: RED, brakes: RED, abs: AMBER, tc: AMBER, engine: [AMBER, RED], oil: RED, coolant: RED, battery: RED, lights: [GREEN, ICE] } // as in every car
  const lampColor = (id, on) => (Array.isArray(LIT[id]) ? LIT[id][clamp(on, 1, 2) - 1] : LIT[id])

  // -------------------------------------------------------------------------------------------------------------------------------
  // Small helpers without a screen: the tests use them directly
  // -------------------------------------------------------------------------------------------------------------------------------

  const wrap = a => ((a % TAU) + TAU) % TAU
  const apart = (a, b) => abs(((a - b + PI) % TAU + TAU) % TAU - PI)
  // the direction of a place seen from the car: 0 ahead, + to the right
  const bearing = (x, y, h, tx, ty) => { const a = Math.atan2(tx - x, ty - y) - h; return Math.atan2(sin(a), cos(a)) }

  // Moves what overlaps on the circle apart. items: {a = where it belongs, half = half its size, pri = how firmly it stays}, all in radians.
  // The place comes back as p. The list is put in order.
  const G = []
  function spread(items) {
    const n = items.length
    for (let i = 0; i < n; i++) items[i].p = wrap(items[i].a)
    for (let i = 1; i < n; i++) { // nearly in order already, so this is quick and makes no garbage
      const it = items[i]
      let k = i - 1
      while (k >= 0 && items[k].p > it.p) { items[k + 1] = items[k]; k-- }
      items[k + 1] = it
    }
    if (n < 2) return items
    // cut the circle where the most room is, then it is a line. On it every group that overlaps stands around its common middle (exact, no trial and error)
    let cut = 0, most = -1
    for (let i = 0; i < n; i++) { const free = (i ? items[i].p - items[i - 1].p : items[0].p - items[n - 1].p + TAU); if (free > most) { most = free; cut = i } }
    let groups = 0, off = 0
    for (let k = 0; k < n; k++) {
      const it = items[(cut + k) % n], turned = cut + k >= n ? TAU : 0
      if (k) off += items[(cut + k - 1) % n].half + it.half
      it.off = off
      let mass = it.pri || 1, mean = it.p + turned - off, from = k
      while (groups && G[groups - 1].mean > mean) { const g = G[--groups]; mean = (mean * mass + g.mean * g.mass) / (mass + g.mass); mass += g.mass; from = g.from }
      const g = G[groups] || (G[groups] = {})
      g.mean = mean; g.mass = mass; g.from = from; groups++
    }
    for (let i = 0; i < groups; i++) for (let k = G[i].from, end = i + 1 < groups ? G[i + 1].from : n; k < end; k++) { const it = items[(cut + k) % n]; it.p = G[i].mean + it.off }
    return items
  }

  // police cars close together become one mark: the nearest one leads, n = how many. list: {a, d}
  function merge(cars, reach) {
    cars.sort((a, b) => a.d - b.d)
    for (let i = 0; i < cars.length; i++) {
      const u = cars[i]
      u.n = 1; u.lead = null
      for (let k = 0; k < i; k++) if (!cars[k].lead && apart(cars[k].a, u.a) < reach) { u.lead = cars[k]; cars[k].n++; break }
    }
    return cars
  }

  // the words at the top: one at a time, at most three wait, danger goes first
  // kind "event": something came up that he may do, no hurry. It stays about twice as long, because it is read while driving, and lets everything else go first
  function Alerts() {
    const last = {}, wait = [] // how long the words stay: as long as it takes to read them with one eye on the road
    const stays = a => a.event ? clamp(4500 + 85 * (a.title.length + a.text.length + a.sub.length), 9000, 16000) : clamp(1500 + 42 * (a.text.length + a.sub.length), 2000, 5200)
    let cur = null, ends = 0, gap = 0
    const danger = a => a.tone === "danger"
    return {
      push(from, a, t) {
        if (!a || a.n === undefined || a.n === null || !a.text || last[from] === a.n) return false
        last[from] = a.n
        const it = { text: Z.sums(calm(a.text)), sub: a.sub ? Z.sums(String(a.sub)) : "", tone: a.tone || "info", at: t, id: from + a.n, event: a.kind === "event", title: a.title ? Z.sums(calm(a.title)) : "" }
        if (danger(it)) {
          const k = wait.findIndex(w => !danger(w))
          wait.splice(k < 0 ? wait.length : k, 0, it)
          if (cur && !danger(cur)) ends = min(ends, t)
        } else if (it.event) wait.push(it)
        else { const k = wait.findIndex(w => w.event); wait.splice(k < 0 ? wait.length : k, 0, it) }
        while (wait.length > 3) { const k = wait.findIndex(w => !danger(w)); wait.splice(k < 0 ? 0 : k, 1) }
        return true
      },
      at(t) {
        if (cur && t - cur.from > 900 && wait.length) ends = min(ends, cur.from + stays(cur) * (cur.event ? 0.85 : 0.6)) // somebody waits: a little quicker
        if (cur && t >= ends) { cur = null; gap = t + 110 }
        while (wait.length && t - wait[0].at > (wait[0].event ? 12000 : 7000)) wait.shift() // old news
        if (!cur && wait.length && t >= gap) { cur = wait.shift(); cur.from = t; ends = t + stays(cur) }
        return cur
      },
      drop(t, taken) { // he has taken it: its words go. The chance is behind him: he may still read them to the end
        if (cur && cur.event) ends = min(ends, max(t, cur.from + (taken ? 1500 : stays(cur) * 0.85)))
        for (let i = wait.length - 1; i >= 0; i--) if (wait[i].event) wait.splice(i, 1)
      },
      skip(from, n) { last[from] = n }, // it is said somewhere else already
      forget(from) { delete last[from] },
      clear() { cur = null; wait.length = 0 },
      size: () => wait.length,
    }
  }

  // -------------------------------------------------------------------------------------------------------------------------------
  // Motion. Messages come 10 to 20 times a second and never quite evenly, the picture is drawn 60 times. So nothing is drawn where a message said it was, but
  // where it is NOW: last place + speed x time since then. The map, the car and all marks use this, with the same clock, so they cannot come apart.
  // -------------------------------------------------------------------------------------------------------------------------------

  // The game stamps its messages (clk, s on its own clock). The quickest message shows how far apart the two clocks are; what comes later than that was on its way longer.
  // Gives back when the message was true, in ms on our clock. Without a stamp: now
  function Clock() {
    let off = null, at = 0
    return (sent, t) => {
      if (!Number.isFinite(sent)) return t
      const d = t - sent * 1000
      off = off === null || abs(d - off) > 400 ? d : min(d, off + (t - at) * 0.01)
      at = t
      return sent * 1000 + off
    }
  }
  const signed = a => (a = wrap(a), a > PI ? a - TAU : a) // -PI..PI
  const AHEAD = 0.35 // s: nobody is drawn further ahead than this when messages stay away

  // n = what the message says {x, y, h, v or vx, vy}, true at `at`. pace = how fast the game runs, 1 = normal, less in slow motion
  function take(o, n, at, t, pace) {
    const has = o.pt !== undefined, dt = has ? (at - o.pt) / 1000 : 0, h = Number(n.h) || 0, given = Number.isFinite(n.vx) && Number.isFinite(n.vy)
    // the same place once more while it is moving: the sender has not looked again yet, so this is old news
    if (has && n.x === o.px && n.y === o.py && dt < 0.6 && hypot(o.ux, o.uy) > 1 && n.v === o.nv && n.vx === o.nx && n.vy === o.ny) return
    let ux = 0, uy = 0
    if (given) { ux = n.vx * pace; uy = n.vy * pace } else if (Number.isFinite(n.v)) { ux = sin(h) * n.v * pace; uy = cos(h) * n.v * pace }
    if (!given && dt > 0.015 && dt < 0.7 && hypot(n.x - o.px, n.y - o.py) < 40) { // no direction in the message: from place to place. It may slide or reverse
      const mx = (n.x - o.px) / dt, my = (n.y - o.py) / dt
      if (!Number.isFinite(n.v)) { ux = o.known ? (o.ux + mx) / 2 : mx; uy = o.known ? (o.uy + my) / 2 : my; o.known = true }
      else if (hypot(mx - ux, my - uy) > 3 + n.v * 0.3) { ux = mx; uy = my }
    }
    const w = dt > 0.004 && dt < 0.4 ? clamp(signed(h - o.ph) / dt, -3, 3) : 0
    const was = has ? [o.px + o.ux * ageOf(o, t) + o.ex, o.py + o.uy * ageOf(o, t) + o.ey, headingOf(o, t)] : null
    o.w = has ? (o.w || 0) * 0.4 + w * 0.6 : 0
    o.px = n.x; o.py = n.y; o.ph = h; o.ux = ux; o.uy = uy; o.nv = n.v; o.nx = n.vx; o.ny = n.vy; o.pt = at; o.ex = o.ey = o.eh = 0
    if (!was) return
    const age = ageOf(o, t), ex = was[0] - o.px - ux * age, ey = was[1] - o.py - uy * age
    if (hypot(ex, ey) < 40) { o.ex = ex; o.ey = ey; o.eh = signed(was[2] - headingOf(o, t)) } // what was wrong fades out; a jump is a jump
  }
  const ageOf = (o, t) => clamp((t - o.pt) / 1000, 0, AHEAD)
  const headingOf = (o, t) => o.ph + (o.w || 0) * min(ageOf(o, t), 0.15) + o.eh
  function put(o, t, dt, still) { // where it is drawn in this frame: sx, sy, sh
    if (o.pt === undefined) return
    if (still) o.pt += dt * 1000
    const k = Math.exp(-dt * (o.often ? 26 : 11)), age = ageOf(o, t)
    o.ex *= k; o.ey *= k; o.eh *= k
    o.sx = o.px + o.ux * age + o.ex; o.sy = o.py + o.uy * age + o.ey; o.sh = headingOf(o, t)
  }

  // Places of the same kind close together are one place: a gas station has several pumps. It stands in the middle of them.
  const SAME = { both: "repair" }
  function places(marks, reach) {
    const out = []
    for (const p of marks) {
      if (!p || typeof p !== "object" || !MARK[p.kind]) continue
      if (!Number.isFinite(p.x) || !Number.isFinite(p.y)) { out.push({ kind: p.kind, dist: Number(p.dist) || 0, angle: Number(p.angle) || 0, asked: !!p.asked, n: 1 }); continue }
      if (p.id !== undefined && p.id !== null || p.vx !== undefined || p.kind === "patrol" || p.kind === "hideout") { out.push({ ...p, asked: !!p.asked, n: 1 }); continue } // somebody who drives about, not a place
      const kind = SAME[p.kind] || p.kind
      let one = null
      for (const o of out) {
        if (o === one || !o.all || (SAME[o.kind] || o.kind) !== kind || !o.all.some(q => hypot(q.x - p.x, q.y - p.y) < reach)) continue
        if (!one) { one = o; o.all.push(p) } else { one.all.push(...o.all); one.asked = one.asked || o.asked; o.all = null } // it was the link between two groups
      }
      if (!one) out.push((one = { kind: p.kind, all: [p] }))
      one.asked = one.asked || !!p.asked
    }
    return out.filter(o => o.all !== null).map(o => {
      if (o.all) { o.n = o.all.length; o.x = o.all.reduce((a, q) => a + q.x, 0) / o.n; o.y = o.all.reduce((a, q) => a + q.y, 0) / o.n; delete o.all }
      return o
    })
  }
  // how clearly a place shows: not at all from 300 m, faint inside, fully from 100 m
  const PATROL = 250 // m: a patrol car shows from there
  const showing = d => (d >= 300 ? 0 : 0.14 + 0.76 * pow(clamp((300 - d) / 200, 0, 1), 1.4))
  const target = o => (o && typeof o === "object" && o.kind ? { kind: String(o.kind), name: o.name ? String(o.name) : "", dist: Number.isFinite(o.dist) ? o.dist : null } : null)

  // A power: have = how many can be used now, max = how many there are when full, part = how far the next one is (0..1), wait = s until then, if sent.
  // ready counts towards the next one while some are missing; without a count, ready = 1 means it can be used.
  function power(p) {
    const ready = p.ready === undefined ? 1 : clamp(Number(p.ready) || 0, 0, 1), counted = Number.isFinite(p.count), have = counted ? max(0, floor(p.count)) : ready >= 1 ? 1 : 0
    const most = Number.isFinite(p.max) && p.max >= 1 ? max(floor(p.max), have) : max(1, have)
    return { id: String(p.id || p.icon), name: String(p.name || ""), icon: String(p.icon || p.id), have, max: most, counted, part: have >= most || ready >= 1 ? 0 : ready, wait: Number.isFinite(p.wait) && p.wait > 0 ? p.wait : null, on: !!p.on, pick: !!p.pick }
  }

  // the event the player is in the middle of has its place on the circle, also when the list of places does not have it
  function withEvent(marks, e) {
    if (!e || typeof e !== "object" || !Number.isFinite(e.x) || !Number.isFinite(e.y)) return marks
    const own = marks.find(m => m && m.kind === "event" && hypot(m.x - e.x, m.y - e.y) < 60)
    return marks.filter(m => !(m && m.kind === "event" && hypot(m.x - e.x, m.y - e.y) < 60)).concat({ ...(own || { kind: "event", x: e.x, y: e.y }), asked: true })
  }

  const KEYS = { LBRACKET: "[", RBRACKET: "]", SEMICOLON: ";", APOSTROPHE: "'", BACKSLASH: "\\", SLASH: "/", COMMA: ",", PERIOD: ".", MINUS: "-", EQUALS: "=", TILDE: "~" } // as they stand on the keyboard
  const keyWord = k => (k ? KEYS[String(k).toUpperCase()] || String(k).toUpperCase() : "")
  // what Beam for Speed sends, the new names and the old ones, in one shape
  function carState(d) {
    const N = d.nitro, F = d.fuel, num = v => clamp(Number(v) || 0, 0, 1), T = d.tyres, P = d.parts, some = o => o && typeof o === "object" && Object.keys(o).length
    return {
      nitro: N && typeof N === "object" ? { left: num(N.left), on: !!N.on, blocked: !!N.blocked, word: N.word || "" } : { left: num(N), on: !!d.push, blocked: !!d.blocked, word: d.word || "" },
      fuel: F && typeof F === "object" ? { left: num(F.left === undefined ? F.part === undefined ? d.full : F.part : F.left), electric: !!F.electric, low: !!F.low } : { left: d.full === undefined ? 1 : num(d.full), electric: !!d.electric, low: !!d.warn },
      lamps: some(d.lamps) ? d.lamps : null,
      tyres: some(T) ? { FL: Number(T.fl) || 0, FR: Number(T.fr) || 0, RL: Number(T.rl) || 0, RR: Number(T.rr) || 0 } : null,
      parts: some(P) ? { tyres: num(P.tyres), engine: num(P.engine), drive: num(P.drive), body: num(P.body) } : null,
      v: Number.isFinite(d.v) ? abs(d.v) : null,
      marks: places(withEvent(d.marks ? list(d.marks) : list(d.arrows), d.event), 60),
      look: Number.isFinite(d.look) ? d.look : null, risk: some(d.risk) && !(d.risk.near <= 0) ? { text: d.risk.text ? String(d.risk.text) : "", near: d.risk.near === undefined ? 1 : num(d.risk.near) } : null,
      stop: some(d.stop) ? { text: calm(d.stop.text || "Pull over"), fine: d.free && d.unit !== "points" ? 0 : Number(d.stop.fine) || 0, part: num(d.stop.part), aside: d.stop.phase === "aside", laws: list(d.stop.laws).filter(Boolean).map(l => String((l && l.text) || l)) } : null,
      event: some(d.event) && d.event.title && typeof d.event.title === "string" && !(some(d.race) && d.race.title) ? d.event : null, // in a race the race has the word
      beeps: Number.isFinite(d.beeps) ? clamp(d.beeps, 0, 1) : null, // the detector beeps for a patrol, 0 far to 1 near: its sign on the circle flashes
      detector: some(d.detector) ? { kind: d.detector.kind === "laser" ? "laser" : "patrol", level: num(d.detector.level), left: Number.isFinite(d.detector.left) ? max(0, d.detector.left) : null, speed: Number(d.detector.speed) || 0, limit: Number(d.detector.limit) || 0, text: d.detector.text ? String(d.detector.text) : "", calm: !!d.detector.calm } : null,
      route: some(d.route) && target(d.route.now) ? { n: Number(d.route.n) || 0, now: target(d.route.now), next: target(d.route.next), left: num(d.route.left) } : null,
      powers: list(d.powers).filter(p => p && typeof p === "object" && (p.icon || p.id)).slice(0, 6).map(power),
      controls: list(d.controls).filter(p => p && typeof p === "object" && p.id && p.name).slice(0, 12).map(p => ({ id: String(p.id), name: loud(p.name), state: String(p.state || ""), tone: p.tone || "", pick: !!p.pick })),
      controlsKey: keyWord(d.controlsKey), controlsNextKey: keyWord(d.controlsNextKey), // the switches of the car (beamforspeed/cockpit.lua)
      powersKey: d.powersKey ? String(d.powersKey).toUpperCase() : "", powersNextKey: d.powersNextKey ? String(d.powersNextKey).toUpperCase() : "", powersN: Number.isFinite(d.powersN) ? d.powersN : null, key: d.key ? String(d.key).toUpperCase() : "",
    }
  }

  const RADAR = 45 // m, the same as in hudFeed.lua
  const mark24 = id => (c, a, col) => sign(c, id, 0, 0, 21, col)
  const KIND = { // the dangers on the circle: the word, the sign
    emp: ["EMP", mark24("d_emp")], grapple: ["Grappler", mark24("d_grapple")], spikes: ["Spikes", mark24("d_spikes")], block: ["Roadblock", mark24("d_block")], cutoff: ["Cut off", mark24("d_cutoff")],
    ram: ["Ram", (c, a, col) => icon.rams(c, 0, 0, 8.5, a, col)], side: ["Side road", (c, a, col) => icon.side(c, 0, 0, 7.5, a, col)], rammer: ["Rammer", (c, a, col) => icon.rammer(c, 0, 0, 10.5, col)],
    chaser: ["Interceptor", mark24("d_chaser")],
  }
  // Places: white signs. What the player is on the way to is orange, a hideout is light blue
  const placeSign = kind => (c, col) => Z.icon(c, kind, 0, 0, 17, col, 2.4)
  const MARK = { patrol: (c) => icon.lights(c, 0, 0, 8) }
  for (const kind of ["fuel", "repair", "both", "spray", "job", "goal", "hideout", "race", "event", "mechanic"]) MARK[kind] = placeSign(kind)
  const SEEN = { roadblock: "d_block", strip: "d_spikes" } // what the lookout sees (beamforspeed/crewwork.lua)
  for (const kind in SEEN) { const draw = mark24(SEEN[kind]); MARK[kind] = (c, col) => draw(c, 0, col) }
  const placeTone = (p, way) => (p.kind === "hideout" ? ICE : SEEN[p.kind] ? RED : p.kind === "goal" || p.asked || way ? ACCENT : INK)

  // -------------------------------------------------------------------------------------------------------------------------------
  // One part of the display: a canvas in a fixed place
  // -------------------------------------------------------------------------------------------------------------------------------

  // place: {left | right | centre, top | bottom | middle} in points
  const spare = root.document ? document.createElement("canvas") : null
  function Layer(host, part, w, h, place, slide) {
    const el = document.createElement("canvas")
    el.part = part // its name, for the tests
    el.style.cssText = "position:absolute;pointer-events:none;display:none;opacity:0;will-change:transform,opacity;" // display: none as long as it is not to be seen, or the browser keeps a picture of it for the graphics card
    host.appendChild(el)
    const me = { el, c: el.getContext("2d"), w, h, shown: 0, want: 0, key: null, jx: 0, jy: 0, zoom: 1, fade: 1, torn: null } // jx, jy, zoom, fade: moved, smaller and dimmer than usual, around its middle
    let unit = 1, lastStyle = ""
    me.resize = (S, dpr, W, H) => {
      const f = place.fit || 1, Z_ = S * f // fit: smaller on narrow screens
      unit = S
      const x = place.left !== undefined ? place.left * S : place.right !== undefined ? W - place.right * S - w * Z_ : W / 2 - (w * Z_) / 2 + (place.centre || 0) * S
      const y = place.top !== undefined ? place.top * S : place.bottom !== undefined ? H - place.bottom * S - h * Z_ : H * place.middle - (h * S) / 2
      const o = Z.box(x, y, w * Z_, h * Z_)
      el.width = Math.ceil(o.w * dpr); el.height = Math.ceil(o.h * dpr)
      el.style.width = el.width / dpr + "px"; el.style.height = el.height / dpr + "px"
      el.style.left = o.left + "px"; el.style.top = o.top + "px"
      lastStyle = ""
      me.scale = Z_ * dpr
      me.base = [o.m[0] * me.scale, o.m[1] * me.scale, o.m[2] * me.scale, o.m[3] * me.scale, o.m[4] * dpr, o.m[5] * dpr] // from points to its pixels
      me.key = null
    }
    // draws again when key is another one than last time; key = undefined: always
    me.draw = (key, paint) => {
      if (me.shown <= 0.004 && !me.want) return
      if (key !== undefined && key === me.key) return
      me.key = key
      const c = me.c
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, el.width, el.height)
      c.setTransform(...me.base)
      paint(c)
    }
    me.move = (dt, all) => {
      const target = me.want * all
      me.shown = near(me.shown, target, target > me.shown ? 14 : 8, dt)
      if (abs(me.shown - target) < 0.004) me.shown = target
      const off = (1 - me.shown) * unit
      const style = (me.shown * me.fade).toFixed(3) + "|" + ((slide ? slide[0] * off : 0) + me.jx * unit).toFixed(1) + "|" + ((slide ? slide[1] * off : 0) + me.jy * unit).toFixed(1) + "|" + (me.zoom === 1 ? "" : " scale(" + me.zoom.toFixed(3) + ")")
      if (style !== lastStyle) {
        lastStyle = style
        const [o, x, y, z] = style.split("|")
        el.style.display = Number(o) > 0 ? "" : "none"
        el.style.opacity = o; el.style.transform = "translate(" + x + "px," + y + "px)" + z
      }
    }
    // EMP: strips of the picture are torn to the side and get a red or blue shadow of what is bright in them
    me.tear = () => {
      if (!me.torn || me.shown < 0.05) return
      const c = me.c, W = el.width, H = el.height
      if (spare.width < W) spare.width = W
      if (spare.height < H) spare.height = H
      const g = spare.getContext("2d")
      c.setTransform(1, 0, 0, 1, 0, 0)
      for (const t of me.torn) {
        const y = floor(t.y * H), h = max(2, floor(t.h * me.scale)), dx = t.dx * me.scale
        g.globalCompositeOperation = "copy"; g.drawImage(el, 0, y, W, h, 0, 0, W, h)
        c.clearRect(0, y, W, h); c.drawImage(spare, 0, 0, W, h, dx, y, W, h)
        g.globalCompositeOperation = "multiply"; g.fillStyle = t.red ? "#ff2a3c" : "#2a9dff"; g.fillRect(0, 0, W, h)
        g.globalCompositeOperation = "destination-in"; g.drawImage(c.canvas, -dx, y, W, h, 0, 0, W, h)
        c.globalCompositeOperation = "lighter"; c.globalAlpha = 0.8; c.drawImage(spare, 0, 0, W, h, dx * 1.6, y, W, h)
        c.globalCompositeOperation = "source-over"; c.globalAlpha = 1
      }
      me.key = null
    }
    return me
  }

  function create(host, opts) {
    opts = opts || {}
    const now = opts.now || (() => performance.now())
    const box = document.createElement("div")
    box.className = "police-chase-hud"
    box.style.cssText = "position:absolute;inset:0;overflow:hidden;pointer-events:none;user-select:none;contain:strict;"
    host.appendChild(box)

    const pane = (css, coarse) => { // coarse = in how many steps it comes and goes: every step paints the whole screen anew
      const el = document.createElement("div")
      el.style.cssText = "position:absolute;pointer-events:none;opacity:0;will-change:opacity;" + css + "display:none;"
      box.appendChild(el)
      el._o = 0
      el.set = o => { o = o < 0.004 ? 0 : round(o * (coarse || 200)) / (coarse || 200); if (o !== el._o) { if (!o || !el._o) el.style.display = o ? "" : "none"; el._o = o; el.style.opacity = o } }
      return el
    }
    // laying low: the circle the marks stand on is a thin blue line then, open at the top and the bottom
    const calmFx = pane("left:50%;top:50%;border-radius:50%;box-sizing:border-box;border:1px solid " + tint("ice", 0.8) + ";-webkit-mask-image:linear-gradient(180deg,transparent 18%,#000 38%,#000 66%,transparent 84%);mask-image:linear-gradient(180deg,transparent 18%,#000 38%,#000 66%,transparent 84%);")
    // the effects of speed, behind everything else
    const sides = (css, coarse) => { const two = [-1, 1].map(k => pane("top:0;bottom:0;width:24%;" + (k < 0 ? "left:0;" : "right:0;") + css(k), coarse)); return { set(o) { two[0].set(o); two[1].set(o) } } } // the middle stays free: it costs, see below
    const rim = (rgb, a) => k => "background:radial-gradient(ellipse 128% 100% at " + (k < 0 ? 128 : -28) + "% 47%," + a.map(([o, p]) => "rgba(" + rgb + "," + o + ") " + p + "%").join() + ");"
    const shadeFx = sides(rim("3,5,8", [[0, 58], [0.08, 68], [0.22, 78], [0.40, 88], [0.58, 97], [0.74, 108]]), 24)
    const blueFx = sides(rim("50,138,255", [[0, 62], [0.03, 73], [0.09, 84], [0.18, 94], [0.30, 106]]), 24)
    // The game's browser paints with the processor, not with the graphics card: every see-through layer as big as the screen costs some milliseconds in every
    // picture, a stretched one three times as much. So the streaks have two strips at the sides, one pixel for one pixel, and nothing in the middle
    const fxEls = [-1, 1].map(side => {
      const el = document.createElement("canvas")
      el.style.cssText = "position:absolute;pointer-events:none;opacity:0;display:none;will-change:opacity;" + (side < 0 ? "left:0;" : "right:0;")
      box.appendChild(el)
      return { side, el, c: el.getContext("2d") }
    })
    let fxO = "0.00"
    const fxShow = o => { const s = (round(o * 25) / 25).toFixed(2); if (s !== fxO) { fxO = s; for (const f of fxEls) { f.el.style.opacity = s; f.el.style.display = o >= 0.02 ? "" : "none" } } }
    // glow on the edges of the screen where the danger comes from
    const glowAt = (where, size) => [RGB.danger, RGB.caution, RGB.ice].map(rgb =>
      pane(where + "background:radial-gradient(" + size + ",rgba(" + rgb + ",.62),rgba(" + rgb + ",.20) 45%,rgba(" + rgb + ",0) 72%);"))
    const glow = {
      0: glowAt("left:18%;right:18%;bottom:0;height:20%;", "ellipse 50% 100% at 50% 100%"),
      "-1": glowAt("left:0;bottom:0;width:26%;height:52%;", "ellipse 100% 100% at 0% 82%"),
      1: glowAt("right:0;bottom:0;width:26%;height:52%;", "ellipse 100% 100% at 100% 82%"),
    }
    const zapShade = pane("inset:0;background:radial-gradient(ellipse 72% 72% at 50% 50%,rgba(3,10,30,.30) 30%,rgba(10,48,140,.52) 80%,rgba(70,160,255,.70) 100%);")
    const zapLines = pane("inset:-10% 0;background:repeating-linear-gradient(0deg,rgba(150,215,255,.17) 0 1px,rgba(0,8,20,.13) 1px 4px);")
    const zapFlash = pane("inset:0;background:radial-gradient(circle at 50% 60%,rgba(235,248,255,.95),rgba(120,195,255,.75) 60%,rgba(60,140,255,.6));")
    const endShade = pane("inset:0;background:rgba(11,13,16,.72);")
    const beacon = [pane("inset:0;background:radial-gradient(ellipse 58% 95% at 0% 42%,rgba(255,40,30,.60),rgba(255,40,30,0) 100%);"), pane("inset:0;background:radial-gradient(ellipse 58% 95% at 100% 42%,rgba(40,110,255,.60),rgba(40,110,255,0) 100%);")]
    const arcs = document.createElement("canvas")
    arcs.width = 960; arcs.height = 540
    arcs.style.cssText = "position:absolute;inset:0;width:100%;height:100%;pointer-events:none;opacity:0;display:none;"
    box.appendChild(arcs)

    // Every corner has one subject. 48 from the edges, 40 from the top. In the middle of the bottom, where the eyes are: the controls of your car (left wing), where you are going or what is about to hit you (middle), your powers (right wing).
    // At the top in the middle: heat, and below it how the chase stands.
    const EDGE_ = 48, WING = 64, SLOT = 320, BIG = 150 // the two round instruments: how big
    const ASIDE = { y: 168, w: 316, h: 66 } // the wish of the police at the side: below the radio
    const L = {}
    const layer = (part, ...rest) => (L[part] = Layer(box, part, ...rest))
    const WIDE = 384, BESIDE = EDGE_ + 2 * BIG + 16 - 2 /* the wings stand next to the two round instruments, 16 away from them */, wingL = { left: BESIDE, bottom: EDGE_ - 2 }, wingN = { left: BESIDE, bottom: EDGE_ - 2 }, // N = the police: above the controls, or in their place when the car has none
      wingR = { right: BESIDE, bottom: EDGE_ - 2 }
    layer("map", 330, 358, { left: EDGE_ - 15, bottom: EDGE_ - 2 }, [-24, 0])
    layer("dial", 336, 304, { right: EDGE_ - 2, bottom: EDGE_ - 2 }, [24, 0])
    layer("near", 300, WING + 2, wingN, [0, 12])
    layer("controls", WIDE, WING + 2, wingL, [0, 12])
    layer("powers", 300, WING + 2, wingR, [0, 12])
    layer("state", SLOT, WING + 2, { bottom: EDGE_ - 2, centre: 0 }, [0, 12])
    layer("news", 330, 104, { right: EDGE_, bottom: EDGE_ + 2 * BIG + 14 }, [12, 0])
    layer("heat", 640, 90, { top: 34, centre: 0 }, [0, -12])
    layer("chase", 640, 60, { top: 110, centre: 0 }, [0, -12])
    layer("alert", 760, 70, { top: 0, centre: 0 }, [0, -6])
    layer("event", 760, 66, { top: 0, centre: 0 }, [0, -4])
    layer("pick", 640, 76, { top: 0, centre: 0 }, [0, 0])
    layer("stop", 480, 86, { top: 0, centre: 0 }, [0, -8])
    layer("aside", ASIDE.w, ASIDE.h, { top: ASIDE.y, left: EDGE_ }, [0, 0])
    layer("detector", 480, 66, { top: 0, centre: 0 }, [0, -8])
    layer("radio", 560, 112, { top: 40, left: EDGE_ }, [-12, 0])
    layer("radar", 320, 198, { bottom: EDGE_ - 2, centre: 0 }, [0, 12])
    layer("card", 1000, 320, { middle: 0.46, centre: 0 }, [0, 0])
    const layers = Object.values(L)
    let dims = null // what the layers were measured with last

    // what we know
    let D = null, fedAt = -1e9, imperial = false, allowed = true, dead = false, shown = false, raf = 0, last = 0
    let me = null, cars = new Map(), air = null, streets = null, streetsN = 0
    const engine = { rpm: 0, max: 0, gear: "", speed: 0, at: -1e9 }
    let needle = 0
    let status = "", statusAt = 0, level = 0, levelAt = -1e9, levelUp = true, heatFill = 0, bust = 0, esc = 0
    let radio = null, radioAt = -1e9, news = [], threat = null, threatAt = -1e9, zapEnd = -1e9, zapFrom = 0, zapTotal = 2, zapOver = -1e9, zapping = false
    let closeAt = -1e9 // when a police car was last close enough for the radar
    let ending = null, endAt = -1e9, bustedAt = -1e9, zoom = 200, arcAt = 0, jitterAt = 0, torn = false, lit = 0
    let suspicion = 0, shade = 0, area = null, cardAt = -1e9
    let dens = [], inside = false, low_ = 0 // the hideouts, each stays the same one; whether the player is in one that counts; 0..1 the blue light for it
    let car = null, electrics = null, nitro = 0, full = 0, push = 0, warn = [], radioRoom = 430
    let guide = null, guideTold = false, routeN = null, routeLeft = 0, powersN = null, picker = "", pickOpen = false, pickAt = -1e9, keyName = "T", hookTip = "", hookAt = -1e9
    let fxPower = 1, fxLevel = 0, fxBlue = 0
    let lawN = null, resultOn = false, told = false /* the page with the numbers has followed: the big screen does not come back */, stopPart = 0
    const alerts = Alerts()

    Z.fonts(opts.fonts, () => { layers.forEach(l => { l.key = null }); for (const m of marks.values()) m.pic = null; drawFace.key = null; if (radio) radio.lines = null })

    function resize() {
      const W = box.clientWidth || root.innerWidth, H = box.clientHeight || root.innerHeight
      if (!W || !H) return
      const S = min(H / 1080, W / 1500) * (opts.scale || 1), dpr = root.devicePixelRatio || 1
      wingN.fit = wingR.fit = wingL.fit = clamp((W / S / 2 - BESIDE - SLOT / 2 - 8) / WIDE, 0.55, 1) // between the round instruments and what is in the middle
      dims = [S, dpr, W, H]
      for (const l of layers) l.resize(S, dpr, W, H)
      sizeFx(W, H)
      half = H / S / 2; wideHalf = W / S / 2; ringR = min(half, wideHalf) - 26
      const room = clamp(wideHalf - 260 - 16 - EDGE_ - 80, 200, 430) // between the left edge and the panel in the middle
      if (room !== radioRoom) { radioRoom = room; if (radio) radio.lines = null }
      for (const m of marks.values()) sizeMark(m)
      for (const m of pool) sizeMark(m)
      calmFx.style.width = calmFx.style.height = round(ringR * 2 * S) + "px"; calmFx.style.margin = -round(ringR * S) + "px 0 0 " + -round(ringR * S) + "px"
      drawFace.key = null
    }
    root.addEventListener("resize", resize)

    // -----------------------------------------------------------------------------------------------------------------------------
    // Heat, status, busted and escape
    // -----------------------------------------------------------------------------------------------------------------------------

    const HEATTOP = 34, heatEnd = HEATTOP + 74, CHASETOP = 110, chaseEnd = CHASETOP + 52 // where they end, in points from the top
    const chaseOn = () => status === "pursuit" || status === "spotted" || status === "busting"
    function drawHeat(t) {
      if (D && D.idle) return // it only fades out
      const h = D && D.heat, n = D && D.count ? D.count.on : 0, X = 60, W = 520, x0 = X + 96
      const st = STATUS[status] || STATUS.pursuit
      const changing = t - levelAt < 2600
      const flash = changing && t - levelAt < 900 && floor((t - levelAt) / 110) % 2 === 0
      const beat = floor(t / 260) % 2, chased = chaseOn()
      const stopping = car && car.stop && (status === "pursuit" || status === "pullover" || status === "spotted") // the words are on the panel below it
      const left = inside && D && Number.isFinite(D.escIn) ? clock(max(0, D.escIn)) : ""
      const key = [status, inside, left, stopping, h ? h.l : 0, heatFill.toFixed(2), n, changing, flash, chased ? beat : 2].join()
      L.heat.draw(key, c => {
        const lv = h ? h.l : 0, tone = heatTone(lv)
        slab(c, X, 0, W, 70, { side: 0 })
        if (chased && n) { light(c, X + W - 78, 26, 84, BLUE, beat ? 0.10 : 0.62, 0.42); light(c, X + W - 40, 26, 84, RED, beat ? 0.62 : 0.10, 0.42) } // how many of them there are stands in the light of their own lamps
        const num = h ? String(lv) : "\u2013", big = () => text(c, num, X + 50, 43, lv > 9 ? 33 : 43, flash ? INK : tone, "center", RACE)
        if (lv >= 4) { light(c, X + 50, 34, 66, tone, flash ? 0.7 : 0.36, 0.5); Z.glow(c, tone, flash ? 20 : 10, big) } else big()
        text(c, "HEAT", X + 50, 60, 12.5, SOFT, "center", STRONG)
        // the state in words, and how many of them
        const label = loud(inside ? "Laying low" : stopping ? "Traffic stop" : changing && h && h.n && status !== "busted" ? h.n : st[0])
        const color = inside ? ICE : stopping ? INK : changing ? (levelUp ? tone : ICE) : st[1]
        const end = X + W - 26, side = left ? 0 : width(c, String(n), 19, RACE) + 50, size = fit(c, label, 20, end - x0 - max(side, 64) - 16, RACE)
        text(c, label, x0, 32, size, color, "left", RACE)
        if (left) digits(c, left, end, 32, 19, INK, "right", RACE) // the time that is left, it runs faster in here
        else { const w = text(c, n === 1 ? "UNIT" : "UNITS", end, 31.5, 13, SOFT, "right", STRONG); text(c, String(n), end - 6 - w, 32, 19, INK, "right", RACE) }
        // ten steps, each in the colour of its heat
        const all = end - x0, now_ = min(10, lv + heatFill), at = x0 + all * now_ / 10
        if (lv >= 4) light(c, at, 50, 56, tone, 0.34, 0.34)
        steps(c, x0, 45, all, 9, 10, now_ / 10, i => (i >= lv ? LIGHT(0.55) : flash && i === lv - 1 ? INK : heatTone(i + 1)), { gap: 5 })
      })
    }

    // How the chase stands, right below the heat: to the left the arrest, to the right the escape, one line for both
    function drawChase() {
      L.chase.want = D && !D.idle && !ending && status !== "busted" && status !== "escaped" ? 1 : 0
      if (!L.chase.want) return
      const Q = D.search && bust < 0.01 ? D.search : null
      L.chase.draw([bust.toFixed(3), esc.toFixed(3), Q ? suspicion.toFixed(3) + Q.by : ""].join(), c => {
        const X = 60, W = 520, mid = X + W / 2, name = Q ? (suspicion < 0.03 ? "Hidden" : Q.by ? calm(Q.by) : "Watched") : "Busted", danger = Q ? suspicion : bust, col = Q ? watched(suspicion) : RED, free = Q ? 24 : 6, len = W / 2 - 26 - free, y = 35
        slab(c, X, 0, W, 50, { side: 0, dark: 0.76 })
        c.save(); rr(c, X, 0, W, 50, 10); c.clip() // the light stays on the panel
        if (danger > 0.01) light(c, mid - free - len * danger, y, 100, col, 0.20 + 0.45 * danger, 0.6)
        if (esc > 0.01) light(c, mid + free + len * esc, y, 100, ICE, 0.20 + 0.45 * esc, 0.6)
        c.restore()
        bar(c, mid - free, y - 3, -len, 7, danger, col); bar(c, mid + free, y - 3, len, 7, esc, ICE)
        if (Q) icon.eye(c, mid, y, 12, suspicion, suspicion > 0.03 ? col : SOFT) // hide and seek: how close somebody is to finding you, and who
        else { c.fillStyle = SOFT; c.fillRect(mid - 1, y - 7, 2, 15) }
        text(c, loud(name), X + 26, 21, fit(c, loud(name), 14, len - 6, STRONG), danger > 0.01 ? col : SOFT, "left", STRONG)
        text(c, "ESCAPE", X + W - 26, 21, 14, esc > 0.01 ? ICE : SOFT, "right", STRONG)
      })
    }
    // The middle of the bottom without a chase: where you are going
    function drawMiddle(t) {
      const chase = D && !D.idle && !ending && status !== "busted" && status !== "escaped", goal = !chase && !pickOpen && !ending && me && car && way && way.d >= 25 ? way : null
      const board = L.radar.want && (threat && t - threatAt < 350 || zapping || t - zapOver < 1300) // the warning has this place then
      L.state.want = !board && goal ? 1 : 0
      if (!L.state.want) return
      const mid = SLOT / 2, a = goal.x !== undefined ? bearing(me.sx, me.sy, me.sh, goal.x, goal.y) : goal.angle, tone = placeTone(goal, true), far = short(goal.d), name = PLACE[goal.kind] || calm(goal.kind)
      L.state.draw([name, far, round(a * 40)].join(), c => {
        const w1 = width(c, name, 18, STRONG), w2 = width(c, far, 18, RACE), all = 34 + w1 + 16 + w2, x = mid - all / 2
        slab(c, x - 30, 8, all + 60, 48, { side: 0, color: tone, at: x + 11, a: 0.30 })
        c.save(); c.translate(x + 11, 32); c.rotate(a); icon.arrow(c, 0, 0, 12, tone); c.restore()
        text(c, name, x + 34, 38.5, 18, INK, "left", STRONG); text(c, far, x + 34 + w1 + 16, 38.5, 18, tone, "left", RACE)
      })
    }
    // A wing: the soft slab every part of the display has, straight, as wide as what is in it, with its lamp and the line below it. The line ends where the slab ends.
    // Also tried: tilted, as a shade without a shape and as a column. This one is the best of them
    const PAD = 14, CAP = 24
    function wing(c, x, w, at, color, a) { slab(c, x, 6, w, 54, { side: 0, color, at, a }) }
    // The switches of the car: what it is and how it stands, the picked one is the lamp. Four at a time, the picked one is always among them
    const CELLS = 4, stood = new Map()
    let first = 0
    function drawControls(t) {
      const P = car && car.controls, n = P ? P.length : 0
      L.controls.want = n && !ending ? 1 : 0
      const low = L.controls.want ? EDGE_ - 2 + 62 * wingL.fit : EDGE_ - 2
      if (low !== wingN.bottom) { wingN.bottom = low; if (dims) L.near.resize(...dims) }
      if (!L.controls.want) return
      const at = max(0, P.findIndex(p => p.pick)), many = min(CELLS, n)
      first = clamp(first, max(0, at - many + 1), min(at, n - many))
      const seen = P.slice(first, first + many), flare = p => { const o = stood.get(p.id); if (!o) stood.set(p.id, { state: p.state, at: -1e9 }); else if (o.state !== p.state) { o.state = p.state; o.at = t } return clamp(1 - (t - stood.get(p.id).at) / 420, 0, 1) }
      L.controls.draw([car.controlsKey, car.controlsNextKey, first, n].join() + seen.map(p => "|" + p.name + p.state + p.tone + p.pick + flare(p).toFixed(1)).join(""), c => {
        const wide = k => (k ? Z.keyWide(c, k, CAP) + 8 : 0), a = n > 1 ? wide(car.controlsNextKey) : 0, b = wide(car.controlsKey), cw = min(76, (WIDE - 4 - 2 * PAD - a - b) / many), w = 2 * PAD + a + b + cw * many, x1 = 2 // it begins next to the map
        const x0 = x1 + PAD + a, mid = i => x0 + cw * (i + 0.5), on = at - first
        wing(c, x1, w, mid(on), ACCENT, 0.42)
        if (a) Z.key(c, car.controlsNextKey, x1 + PAD + (a - 8) / 2, 33, CAP)
        if (b) Z.key(c, car.controlsKey, x1 + w - PAD - (b - 8) / 2, 33, CAP)
        seen.forEach((p, i) => {
          const f = flare(p), x = mid(i)
          if (f > 0) light(c, x, 34, 52, INK, (0.4 * f).toFixed(3)) // it has just been switched
          text(c, p.name, x, 26, fit(c, p.name, 13, cw - 5, STRONG), p.pick ? INK : SOFT, "center", STRONG)
          text(c, p.state, x, 45, fit(c, p.state, 16, cw - 5, STRONG), p.tone === "off" ? AMBER : p.tone === "on" ? ICE : INK, "center", STRONG)
        })
        if (n > many) for (let i = 0; i < n; i++) { c.beginPath(); c.arc(x0 + cw * many / 2 + (i - (n - 1) / 2) * 7, 54, i === at ? 1.9 : 1.4, 0, TAU); c.fillStyle = i === at ? INK : GHOST; c.fill() } // there are more
      })
    }
    let closest = 1e9
    function drawNear(t) { // the left wing: the helicopter, the roadblock, how close the nearest one is
      L.near.want = D && !D.idle && !ending && status !== "busted" && me ? 1 : 0
      if (!L.near.want) return
      const block = list(D.blocks)[0], up = air && !air.leaving, some = closest < 1e8, hot_ = closest < 25
      const u = imperial ? (closest > 300 ? "mi" : "ft") : closest >= 1000 ? "km" : "m"
      const v = !some ? "" : imperial ? (closest > 300 ? (closest / 1609).toFixed(1) : String(round(closest * 3.281))) : closest >= 1000 ? (closest / 1000).toFixed(1) : String(round(closest))
      L.near.draw([v, u, hot_, up && floor(t / 33), up && air.sees && t % 1200 > 500, block && block.k].join(), c => {
        wing(c, 2, 296, 222, hot_ ? RED : undefined, 0.42)
        icon.heli(c, 38, 33, 14, up ? (air.sees ? (t % 1200 > 500 ? AMBER : INK) : INK) : LIGHT(0.20), up ? t / 60 : 0.7)
        sign(c, !block ? "d_block" : block.k === "spikes" ? "d_spikes" : block.k === "chaser" ? "d_chaser" : "d_block", 84, 33, 28, block ? RED : LIGHT(0.20))
        if (!some) return void text(c, "NOBODY NEAR", 276, 38, 14, SOFT, "right", STRONG)
        const w2 = width(c, u, 17), w1 = Z.wide(v, 32, RACE)
        text(c, u, 276, 45, 17, SOFT, "right")
        digits(c, v, 276 - w2 - 7, 45, 32, hot_ ? RED : INK, "right", RACE)
        icon.arrow(c, 276 - w2 - 7 - w1 - 18, 34, 10, RED)
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The police radio
    // -----------------------------------------------------------------------------------------------------------------------------

    function drawRadio(t) {
      const age = t - radioAt
      const stay = radio ? 2600 + radio.text.length * 38 : 0
      L.radio.want = radio && age < stay && !ending ? 1 : 0
      if (!radio) return
      const wave = age < min(stay, 1500 + radio.text.length * 30) ? floor(t / 70) : -1
      L.radio.draw(radio.id + "/" + wave + "/" + radioRoom, c => {
        if (!radio.lines) { // two lines, three when the window is narrow: it stays left of the panel in the middle
          const most = radioRoom < 400 ? 3 : 2
          const words = radio.text.split(" "), lines = [""]
          for (const w of words) {
            const test = lines[lines.length - 1] ? lines[lines.length - 1] + " " + w : w
            if (width(c, test, 19) > radioRoom && lines.length < most) lines.push(w)
            else lines[lines.length - 1] = test
          }
          while (width(c, lines[lines.length - 1], 19) > radioRoom + 6) lines[lines.length - 1] = lines[lines.length - 1].replace(/.…?$/, "").trimEnd() + "…"
          radio.lines = lines
          radio.w = max(...lines.map(l => width(c, l, 19)), width(c, radio.who, 16))
        }
        const h = 40 + radio.lines.length * 24
        slab(c, 0, 0, radio.w + 104, h, { color: wave < 0 ? undefined : ACCENT, at: 44, a: 0.26 })
        for (let i = 0; i < 5; i++) { // the voice
          const v = wave < 0 ? 4 : 5 + 17 * abs(sin(wave * 1.9 + i * 2.3) * cos(wave * 0.7 + i))
          rr(c, 28 + i * 7, h / 2 - v / 2, 3.5, v, 1.7); c.fillStyle = wave < 0 ? FAINT : ACCENT; c.fill()
        }
        text(c, loud(radio.who), 72, 25, 13, SOFT, "left", RACE)
        radio.lines.forEach((l, i) => text(c, l, 72, 50 + i * 24, 19, INK))
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // Map
    // -----------------------------------------------------------------------------------------------------------------------------

    const MX = 165, MY = 206, MR = BIG
    let mapAt = -1e9, mapLook = 9 // when the map was painted last, and with which look
    // The streets are painted once onto a bigger picture of the surroundings, north up. Every frame only turns and moves that picture. Painted again when the
    // car comes near its edge, when the map has zoomed (the lines keep their width) or when new streets have come. Before, every frame painted every street
    const sheet = { el: document.createElement("canvas"), c: null, of: null, x: 0, y: 0, k: 0, z: 0, half: 0, n: 0 }, SPARE = 74 // points beyond the edge of the map
    function groundFor(k) {
      const z = L.map.scale, G = sheet, g = G.k ? k / G.k : 0
      if (G.of === streets && G.z === z && g > 0.90 && g < 1.11 && hypot(me.sx - G.x, me.sy - G.y) * G.k < SPARE - 4 - (g < 1 ? (MR - 14) * (1 / g - 1) : 0)) return G
      const half_ = Math.ceil((MR - 14 + SPARE) * z), size = half_ * 2
      if (G.el.width !== size) { G.el.width = G.el.height = size; G.c = G.el.getContext("2d") }
      G.of = streets; G.x = me.sx; G.y = me.sy; G.k = k; G.z = z; G.half = half_; G.n++
      const c = G.c, m = k * z
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, size, size)
      c.setTransform(m, 0, 0, -m, half_ - me.sx * m, half_ + me.sy * m); c.lineCap = "round"; c.lineJoin = "round"
      c.strokeStyle = "rgba(0,0,0,.55)"; c.lineWidth = 7 / k; c.stroke(streets[2])
      c.strokeStyle = "rgba(210,222,232,.20)"; c.lineWidth = 1.6 / k; c.stroke(streets[0])
      c.strokeStyle = "rgba(210,222,232,.36)"; c.lineWidth = 2.6 / k; c.stroke(streets[1])
      c.strokeStyle = "rgba(222,232,240,.52)"; c.lineWidth = 4 / k; c.stroke(streets[2])
      return G
    }
    // what is the same in every frame: the dark pool with the light in the middle, the rim, and the cone of the camera
    const still_ = {}
    function plate(name, l, w, h, paint) { // l = painted for this layer, as big as it is and lying the same way; else w, h points
      const z = L.map.scale, key = name + z + (l ? l.base : "")
      if (still_[name] && still_[name].key === key) return still_[name]
      const el = document.createElement("canvas"); el.width = l ? l.el.width : Math.ceil(w * z); el.height = l ? l.el.height : Math.ceil(h * z); el.key = key
      const c = el.getContext("2d"); if (l) c.setTransform(...l.base); else c.setTransform(z, 0, 0, z, 0, 0)
      paint(c)
      return (still_[name] = el)
    }
    function drawMap(t, dt) {
      if (!me) return
      const O = D && !ending && placed(D.lookout) && D.lookout.r > 0 ? D.lookout : null
      zoom = near(zoom, clamp(110 + me.v * 2.7, O || dens.length ? 240 : D && D.search ? 185 : 120, O || dens.length ? 300 : 270), 0.8, dt) // m from the middle to the edge
      const k = (MR - 16) / zoom
      if (D && D.idle && !ending && !dens.length && me.v < 0.3 && t - mapAt < 100 && t > mapAt && L.map.key !== null && abs((look ? look.sh || 0 : 9) - mapLook) < 0.002) return // he stands and nothing is going on: ten pictures a second will do
      mapAt = t; mapLook = look ? look.sh || 0 : 9
      L.map.draw(undefined, c => {
        const flat = el => { c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(el, 0, 0); c.restore() }
        flat(plate("pool", L.map, 0, 0, c => {
          const deep = c.createRadialGradient(MX, MY, 0, MX, MY, MR) // a dark pool without a rim
          deep.addColorStop(0, "rgba(14,17,21,.80)"); deep.addColorStop(0.8, "rgba(8,10,13,.72)"); deep.addColorStop(1, "rgba(8,10,13,.30)")
          disc(c, MX, MY, MR, deep, null); light(c, MX, MY, 96, INK, 0.13) // you are the lamp on it
          c.strokeStyle = LIGHT(0.30); c.lineWidth = 1.4; c.beginPath(); c.arc(MX, MY, MR - 1, 0, TAU); c.stroke()
        }))
        c.save(); c.beginPath(); c.arc(MX, MY, MR - 14, 0, TAU); c.clip()

        const ch = cos(me.sh), sh = sin(me.sh)
        const at = (x, y) => { const rx = x - me.sx, ry = y - me.sy; return [MX + (rx * ch - ry * sh) * k, MY - (rx * sh + ry * ch) * k] }
        c.lineCap = "round"; c.lineJoin = "round"
        if (streets) {
          const G = groundFor(k), z = L.map.scale, m = k / G.k, dx = (me.sx - G.x) * G.k * z, dy = (me.sy - G.y) * G.k * z // where the car is on that picture
          c.save(); c.translate(MX, MY); c.transform(m * ch / z, -m * sh / z, m * sh / z, m * ch / z, 0, 0); c.drawImage(G.el, -G.half - dx, -G.half + dy); c.restore()
        }
        // What is not on the map is not drawn on it: it fades out at the edge, and a mark on the ring says where it is as long as it is near
        const rims = [], IN = MR - 14
        const place = (x, y, color, size, always, head) => { // how much of it can be seen here, 0..1. head = the way a police car goes: its arrow on the ring turns with it
          const far = hypot(x - MX, y - MY), edge = clamp((far - IN + 8) / 12, 0, 1)
          // the nearer to the edge of the map, the stronger: nothing at 2.5 times its size, all of it at the edge
          const rim = edge * (always ? 1 : head !== undefined ? clamp((2.5 - far / IN) / 1.5, 0, 1) : clamp((1.6 - far / IN) / 0.5, 0, 1))
          if (color && rim > 0.03) rims.push([Math.atan2(y - MY, x - MX), rim, color, size || 1, head])
          return clamp((IN + 4 - far) / 12, 0, 1)
        }
        // hide and seek: where they look for you, and what each of them can see
        const Q = D && D.search
        if (O) { // most of them look in here. It opens from the place where they last saw the car and is gone at once when they see it again
          if (!area || hypot(O.x - area.x, O.y - area.y) > 400) area = { x: O.x, y: O.y, r: O.r, show: 0 }
          area.x = near(area.x, O.x, 3, dt); area.y = near(area.y, O.y, 3, dt); area.r = near(area.r, O.r, 3, dt); area.show = min(1, area.show + dt / 0.9)
          const o = 1 - pow(1 - area.show, 3), [x, y] = at(area.x, area.y), r = max(6, area.r * k * (0.35 + 0.65 * o)), far = hypot(x - MX, y - MY)
          if (far < IN + r) {
            const g = c.createRadialGradient(x, y, 0, x, y, r); g.addColorStop(0, "rgba(255,69,58," + (0.10 * o).toFixed(3) + ")"); g.addColorStop(0.7, "rgba(255,69,58," + (0.13 * o).toFixed(3) + ")"); g.addColorStop(1, "rgba(255,69,58," + (0.25 * o).toFixed(3) + ")")
            c.beginPath(); c.arc(x, y, r, 0, TAU); c.fillStyle = g; c.fill()
            const n = max(12, round(TAU * r / 15)), dash = TAU * r / n // whole dashes, so there is no seam where the circle closes
            c.setLineDash([dash * 0.55, dash * 0.45]); c.lineDashOffset = -t / 160; c.lineCap = "butt"; c.strokeStyle = "rgba(255,69,58," + (0.9 * o).toFixed(3) + ")"; c.lineWidth = 1.8; c.stroke(); c.setLineDash([]); c.lineCap = "round"
          }
          area.mark = far < IN - 6 ? o : 0; area.sx = x; area.sy = y
          if (far > IN + r - 6) rims.push([Math.atan2(y - MY, x - MX), o * clamp((far - IN - r + 6) / 12, 0, 1), RED, 1.45])
        } else area = null
        // where nobody looks: cold blue
        for (const h of dens) {
          h.show = near(h.show, h.gone ? 0 : 1, h.gone ? 8 : 4, dt); h.lit = near(h.lit, h.inside ? 1 : 0, 6, dt)
          const [x, y] = at(h.x, h.y), r = max(9, h.r * k) * (0.6 + 0.4 * h.show), far = hypot(x - MX, y - MY)
          h.sx = x; h.sy = y; h.far = far
          if (far > IN + r) continue
          const g = c.createRadialGradient(x, y, 0, x, y, r), a = h.show
          g.addColorStop(0, "rgba(116,199,255," + (a * (0.12 + 0.16 * h.lit)).toFixed(3) + ")"); g.addColorStop(1, "rgba(116,199,255," + (a * (0.28 + 0.18 * h.lit)).toFixed(3) + ")")
          c.beginPath(); c.arc(x, y, r, 0, TAU); c.fillStyle = g; c.fill(); c.strokeStyle = "rgba(116,199,255," + (a * 0.95).toFixed(3) + ")"; c.lineWidth = 1.6 + 0.8 * h.lit; c.stroke()
        }
        for (const u of cars.values()) if (u.see && u.s !== "out" && u.s !== "ko") {
          const [x, y] = at(u.sx, u.sy), a = u.sh - me.sh - PI / 2, r = u.see * k, f = u.fan || 0.5
          if (hypot(x - MX, y - MY) > IN + r) continue
          const it = Q && Q.by && Q.by === u.n && suspicion > 0.03, rgb = it ? watched(max(0.4, suspicion)).slice(4, -1) : RGB.danger
          const g = c.createRadialGradient(x, y, 2, x, y, r); g.addColorStop(0, "rgba(" + rgb + "," + (it ? 0.72 : 0.46) + ")"); g.addColorStop(0.75, "rgba(" + rgb + "," + (it ? 0.38 : 0.20) + ")"); g.addColorStop(1, "rgba(" + rgb + "," + (it ? 0.16 : 0.05) + ")")
          c.fillStyle = g; c.beginPath(); if (f < 3.1) c.moveTo(x, y); c.arc(x, y, r, a - f, a + f); c.closePath(); c.fill()
          c.strokeStyle = "rgba(" + rgb + "," + (it ? 0.75 : 0.28) + ")"; c.lineWidth = 1; c.stroke()
        }
        if (!Q && (status === "searching" || status === "cooldown" || status === "losing")) { // a rough idea of it when nothing better is known
          for (const u of cars.values()) if (u.s !== "out" && u.s !== "ko") {
            const [x, y] = at(u.sx, u.sy), a = u.sh - me.sh - PI / 2, r = min(75 * k, 70)
            const g = c.createRadialGradient(x, y, 2, x, y, r); g.addColorStop(0, "rgba(255,69,58,.50)"); g.addColorStop(1, "rgba(255,69,58,0)")
            c.fillStyle = g; c.beginPath(); c.moveTo(x, y); c.arc(x, y, r, a - 0.55, a + 0.55); c.fill()
          }
        }
        // patrol cars: how far they notice things, brighter while one can see you
        if (car) for (const p of car.marks) if (p.kind === "patrol" && p.track) { // no range: he does not care at the moment, no circle
          const o = p.track, alarm = p === riskCop
          o.show = near(o.show, 1, 5, dt); o.lit = near(o.lit, alarm ? 1 : p.sees ? 0.75 : 0, 7, dt)
          const [x, y] = at(p.x, p.y), r = (Number(p.range) || 0) * k, far = hypot(x - MX, y - MY)
          if (r < 4 || far > IN + r) continue
          const rgb = alarm ? (riskSeen ? RGB.danger : RGB.caution) : RGB.ink, g = c.createRadialGradient(x, y, r * 0.35, x, y, r), a = o.show
          g.addColorStop(0, "rgba(" + rgb + "," + (a * (0.02 + 0.05 * o.lit)).toFixed(3) + ")"); g.addColorStop(1, "rgba(" + rgb + "," + (a * (0.07 + 0.15 * o.lit)).toFixed(3) + ")")
          c.beginPath()
          if (p.fan > 0 && p.fan < 3.1) { const w = o.sh - me.sh - PI / 2, f = p.fan; c.arc(x, y, r, w - f, w + f); c.arc(x, y, min(r, (Number(p.near) || 0) * k), w + f, w - f + TAU); c.closePath() } // where he looks, and a small round behind his back
          else c.arc(x, y, r, 0, TAU)
          c.fillStyle = g; c.fill()
          c.strokeStyle = "rgba(" + rgb + "," + (a * (0.26 + 0.52 * o.lit)).toFixed(3) + ")"; c.lineWidth = 1 + 0.6 * o.lit; c.stroke()
        }
        if (look && look.sh !== undefined) { // the way the camera looks
          const el = plate("cone", null, 188, 100, c => {
            c.translate(94, 95)
            const g = c.createRadialGradient(0, 0, 6, 0, 0, 92)
            g.addColorStop(0, "rgba(235,244,252,.12)"); g.addColorStop(0.45, "rgba(235,244,252,.065)"); g.addColorStop(1, "rgba(235,244,252,0)")
            c.fillStyle = g
            for (const f of [0.54, 0.49, 0.43, 0.36, 0.28]) { c.beginPath(); c.moveTo(0, 0); c.arc(0, 0, 92, -PI / 2 - f, -PI / 2 + f); c.closePath(); c.fill() } // five on top of each other: soft at the sides
          })
          const a = look.sh - me.sh, z = L.map.scale
          c.save(); c.translate(MX, MY); c.rotate(a); c.scale(1 / z, 1 / z); c.drawImage(el, -94 * z, -95 * z); c.restore()
        }
        if (area && area.mark) { // the last place, small and upright
          const x = area.sx, y = area.sy
          c.globalAlpha = area.mark; c.strokeStyle = "rgba(0,0,0,.7)"; c.lineWidth = 4
          const cross = () => { c.beginPath(); c.arc(x, y, 5, 0, TAU); for (const [a, b] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { c.moveTo(x + a * 5, y + b * 5); c.lineTo(x + a * 9, y + b * 9) } c.stroke() }
          c.lineCap = "butt"; cross(); c.strokeStyle = RED; c.lineWidth = 2; cross(); c.lineCap = "round"
          const ty = y > MY ? y - 14 : y + 23 // towards the middle, there it is not cut off by the rim
          if (hypot(x - MX, y - MY) > 34 && hypot(abs(x - MX) + 25, ty - MY) < IN) { // and not over the player's own arrow
            c.font = font(14); c.textAlign = "center"; c.lineJoin = "round"; c.lineWidth = 3; c.strokeStyle = DARK(0.8); c.strokeText("Last seen", x, ty); text(c, "Last seen", x, ty, 14, INK, "center")
          }
          c.globalAlpha = 1
        }
        closest = 1e9
        const flash = floor(t / 200) % 2
        for (const u of cars.values()) {
          const gone = u.s === "out" || u.s === "ko"
          const d = hypot(u.sx - me.sx, u.sy - me.sy)
          if (!gone && u.s !== "block") closest = min(closest, d)
          const [x, y] = at(u.sx, u.sy)
          if (u.s === "block" && list(D && D.blocks).some(b => hypot(b.x - u.sx, b.y - u.sy) < 22)) continue // the roadblock sign says it
          const seen = place(x, y, gone ? null : RED, u.big ? 1.2 : 1, false, u.sh - me.sh)
          if (seen <= 0) continue
          c.save(); c.translate(x, y); c.rotate(u.sh - me.sh); c.globalAlpha = seen
          if (u.ram && !gone) { // the heavy one: a light on the line it keeps, a broad front and a tail
            const far = clamp((u.v || 0) * 3, 40, 150) * k, g = c.createLinearGradient(0, -8, 0, -8 - far)
            g.addColorStop(0, "rgba(255,69,58,.62)"); g.addColorStop(1, "rgba(255,69,58,0)"); c.fillStyle = g; c.fillRect(-3.5, -8 - far, 7, far)
            const body = () => { c.beginPath(); c.moveTo(-8.5, -9); c.lineTo(8.5, -9); c.lineTo(8.5, -4.5); c.lineTo(5, -3); c.lineTo(5, 9); c.lineTo(-5, 9); c.lineTo(-5, -3); c.lineTo(-8.5, -4.5); c.closePath() }
            body(); c.lineJoin = "round"; c.strokeStyle = "rgba(0,0,0,.75)"; c.lineWidth = 4; c.stroke(); c.fillStyle = RED; c.globalAlpha = seen * (flash ? 0.75 : 1); c.fill(); c.globalAlpha = seen
            c.fillStyle = "rgba(11,13,16,.85)"; c.fillRect(-3.4, -1.6, 6.8, 2.6)
          } else if (gone) { c.strokeStyle = "rgba(244,246,248,.45)"; c.lineWidth = 2; c.beginPath(); c.moveTo(-4, -4); c.lineTo(4, 4); c.moveTo(4, -4); c.lineTo(-4, 4); c.stroke() }
          else {
            icon.arrow(c, 0, 0, u.big ? 13 : 11.5, "rgba(0,0,0,.75)")
            icon.arrow(c, 0, 0, u.big ? 10.5 : 9, u.s === "strike" && flash ? INK : RED)
            icon.lights(c, 0, 10.5, 4.6, floor(t / 160 + (Number(u.id) || 0) * 0.37) % 2) // behind the triangle, not in step with each other
            if (u.s === "launch" && flash) { c.strokeStyle = RED; c.lineWidth = 1.6; c.beginPath(); c.arc(0, 0, 13, 0, TAU); c.stroke() }
          }
          c.restore()
        }
        for (const b of list(D && D.blocks)) {
          if (b.k === "chaser") { // an interceptor that waits: a car, not a barrier. Once it is on its way it is a police car like the others
            let off = false
            for (const u of cars.values()) if (u.s !== "block" && hypot(b.x - u.sx, b.y - u.sy) < 22) off = true
            const [x, y] = at(b.x, b.y), seen = off ? 0 : place(x, y, RED, 1.2)
            if (seen > 0) { c.save(); c.globalAlpha = seen; c.translate(x, y); disc(c, 0, 0, 13, C.glassFull, RED); sign(c, "d_chaser", 0, -0.5, 18, RED); c.restore() }
            continue
          }
          const [x, y] = at(b.x, b.y), w = max(16, (b.w || 4) * 2 * k), seen = place(x, y, RED, 1.2)
          if (seen <= 0) continue
          c.save(); c.globalAlpha = seen; c.translate(x, y); c.rotate((b.h || 0) - me.sh)
          if (b.k !== "spikes") { rr(c, -w / 2 - 2, -5, w + 4, 10, 5); c.fillStyle = DARK(0.75); c.fill(); rr(c, -w / 2, -3, w, 6, 3); c.fillStyle = RED; c.fill() }
          if (b.k !== "block") { c.strokeStyle = b.k === "both" ? INK : RED; c.lineWidth = 2; c.lineJoin = "round"; c.beginPath(); for (let i = 0; i <= 6; i++) c.lineTo(-w / 2 + (w * i) / 6, (b.k === "both" ? 9 : 0) + (i % 2 ? -3.4 : 3.4)); c.stroke() }
          c.restore()
        }
        if (air) {
          const [x, y] = at(air.sx, air.sy)
          c.globalAlpha = place(x, y, air.sees ? AMBER : INK, 1.2, false, air.sh - me.sh)
          if (air.sees && c.globalAlpha > 0) { // its light on you
            const g = c.createLinearGradient(x, y, MX, MY); g.addColorStop(0, tint("caution", 0.45)); g.addColorStop(1, tint("caution", 0.10))
            const a = Math.atan2(MY - y, MX - x), n = 13
            c.fillStyle = g; c.beginPath(); c.moveTo(x, y); c.lineTo(MX - sin(a) * n, MY + cos(a) * n); c.arc(MX, MY, n, a + PI / 2, a - PI / 2, true); c.closePath(); c.fill()
          }
          c.save(); c.translate(x, y); c.rotate(air.sh - me.sh); icon.heli(c, 0, 0, 13, "rgba(0,0,0,.7)", t / 60); icon.heli(c, 0, 0, 11, air.sees ? AMBER : INK, t / 60); c.restore()
          c.globalAlpha = 1
        }
        if (car) for (const p of car.marks) { // garages, pumps, jobs
          if (!p || !MARK[p.kind] || p.x === undefined || p.y === undefined) continue
          const [x, y] = at(p.x, p.y)
          const far = hypot(x - MX, y - MY)
          if (p === riskCop && far > IN - 8) place(x, y, riskSeen ? RED : AMBER, 1.1, true, p.track && hypot(p.track.vx || 0, p.track.vy || 0) > 1 ? Math.atan2(p.track.vx, p.track.vy) - me.sh : undefined) // he may be far outside of the map
          if (far > IN + 8) { p.mx = undefined; continue }
          c.save(); c.translate(x, y); p.mx = x - MX; p.my = MY - y
          if (p.track && p.kind !== "patrol") c.globalAlpha = clamp(far / 26, 0.3, 1) // right beside you: it must not hide your own arrow
          if (p.kind === "patrol") {
            icon.lights(c, 0, 0, 9, p === riskCop && car.beeps !== null ? floor(t / (330 - 190 * car.beeps)) % 2 : undefined)
            if (p === riskCop) c.globalAlpha = riskPulse(t), icon.bang(c, 0, -15, 7.5, riskSeen ? RED : AMBER)
            c.restore(); continue
          }
          if (p.kind === "hideout" && p.inside) { c.restore(); continue } // the player is in it: his own arrow is enough
          const tone = placeTone(p, p === way)
          disc(c, 0, 0, 12, C.glassFull, tone === INK ? C.lineHigh : tone); MARK[p.kind](c, tone); c.restore()
        }
        // hideouts outside of the map: a wedge on the ring and how far it is. Two in nearly the same direction: only the nearer one gets its number
        for (const h of dens) if (!h.gone && h.far > IN - 4) {
          const a = Math.atan2(h.sy - MY, h.sx - MX), d = hypot(h.x - me.sx, h.y - me.sy)
          rims.push([a, h.show, ICE, 1.45])
          if (dens.some(o => o !== h && !o.gone && o.far > IN - 4 && o.far < h.far && apart(Math.atan2(o.sy - MY, o.sx - MX), a) < 0.42)) continue
          const s = short(d), x = MX + cos(a) * (IN - 24), y = MY + sin(a) * (IN - 14) + 4.5
          c.globalAlpha = h.show; c.font = font(14); c.textAlign = "center"; c.lineJoin = "round"; c.lineWidth = 3.4; c.strokeStyle = DARK(0.8); c.strokeText(s, x, y); text(c, s, x, y, 14, ICE, "center"); c.globalAlpha = 1
        }
        icon.arrow(c, MX, MY, 15, "rgba(0,0,0,.65)"); icon.arrow(c, MX, MY, 12, INK)
        if (risk && !riskCop && D && D.idle) icon.bang(c, MX + 17, MY - 13, 7.5, AMBER) // nobody said where he is
        c.restore()

        // the ring around it, north turns with the car
        if (low_ > 0.01) { band(c, MX, MY, MR - 14, MR, 0, TAU); c.fillStyle = tint("ice", 0.30 * low_); c.fill("nonzero") }
        c.strokeStyle = SOFT; c.lineWidth = 1.6; c.lineCap = "butt"; c.beginPath()
        for (let i = 1; i < 12; i++) { const a = i * TAU / 12 - me.sh - PI / 2, k = cos(a), l = sin(a), len = i % 3 ? 5 : 9; c.moveTo(MX + k * (MR - 1), MY + l * (MR - 1)); c.lineTo(MX + k * (MR - 1 - len), MY + l * (MR - 1 - len)) }
        c.stroke()
        const na = -me.sh - PI / 2, nx = MX + cos(na) * (MR - 9), ny = MY + sin(na) * (MR - 9)
        disc(c, nx, ny, 10, C.glassFull, null); text(c, "N", nx, ny + 5, 14, INK, "center", STRONG)
        for (const [a, alpha, color, size, head] of rims) { // just outside the map: a small wedge on the ring that points there, or the arrow of a police car, the same as on the map
          if (head !== undefined) {
            c.save(); c.translate(MX + cos(a) * (MR - 8), MY + sin(a) * (MR - 8)); c.rotate(head); c.globalAlpha = alpha
            icon.arrow(c, 0, 0, 11 * size, "rgba(0,0,0,.85)"); icon.arrow(c, 0, 0, 8.5 * size, color); c.restore()
            continue
          }
          c.save(); c.translate(MX + cos(a) * (MR - 7), MY + sin(a) * (MR - 7)); c.rotate(a); c.scale(size, size); c.globalAlpha = alpha
          c.beginPath(); c.moveTo(6.5, 0); c.lineTo(-4.5, -6.5); c.lineTo(-2, 0); c.lineTo(-4.5, 6.5); c.closePath()
          c.strokeStyle = "rgba(0,0,0,.85)"; c.lineWidth = 3; c.lineJoin = "round"; c.stroke(); c.fillStyle = color; c.fill(); c.restore()
        }

      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // Speed, revs, gear, state of the car
    // -----------------------------------------------------------------------------------------------------------------------------

    // One thin ring around one middle, as big as the map: the revs run over the top, nitrous (left) and fuel (right) close it at the bottom.
    // Inside: the lamps on one half circle over the gear, the gear in the middle, the speed below it. Nothing is drawn that says nothing.
    const TX = 184, TY = 152, TR = BIG, SR = 143, HUB = 29, A0 = 150 * RAD, A1 = 390 * RAD // TR = where it ends, SR = the ring
    const N0 = 102 * RAD, N1 = 143.5 * RAD, F0 = 78 * RAD, F1 = 36.5 * RAD // both fill upwards from the bottom
    const NR = 110, LR = 77, LSTEP = 20, LSIZE = 22 // the half circle of the lamps: how far out, degrees from one to the next, size of a lamp
    const RING = 5
    const face = document.createElement("canvas")
    function scaleOf() { // what the ring counts: revs, or speed when there are none to show
      if (engine.max > 500) {
        const top = engine.max > 13000 ? Math.ceil(engine.max / 2000) * 2 : Math.ceil((engine.max + 300) / 1000)
        return { top, step: engine.max > 13000 ? 2 : 1, minor: 2, red: engine.max / 1000, value: engine.rpm / 1000 }
      }
      const v = ground * (imperial ? 2.23694 : 3.6)
      return { top: imperial ? 200 : 320, step: imperial ? 20 : 40, minor: 2, red: 1e9, value: v }
    }
    const truthy = v => v === true || Number(v) > 0
    const lampNow = {}
    function readLamps() { // from the mode, or from what the game itself sends about the car
      const l = car && car.lamps, e = electrics
      for (const id of LAMPS) lampNow[id] = 0
      lampNow.left = lampNow.right = 0
      if (l) {
        for (const id in lampNow) lampNow[id] = typeof l[id] === "number" ? clamp(round(l[id]), 0, 2) || 0 : l[id] ? 1 : 0
        // the mode says "on" the whole time; the game's own signal blinks together with its clicking
        const lit = performance.now() % 760 < 400
        if (lampNow.left) lampNow.left = e && e.signal_L !== undefined ? (truthy(e.signal_L) ? 1 : 0) : lit ? 1 : 0
        if (lampNow.right) lampNow.right = e && e.signal_R !== undefined ? (truthy(e.signal_R) ? 1 : 0) : lit ? 1 : 0
      } else if (e) {
        lampNow.engine = truthy(e.checkengine) ? 1 : 0; lampNow.oil = truthy(e.oil) ? 1 : 0; lampNow.handbrake = truthy(e.parkingbrake) ? 1 : 0
        lampNow.lights = truthy(e.highbeam) ? 2 : truthy(e.lowbeam) ? 1 : 0; lampNow.abs = truthy(e.absActive) ? 1 : 0; lampNow.tc = truthy(e.tcsActive) ? 1 : 0
        lampNow.left = truthy(e.signal_L) ? 1 : 0; lampNow.right = truthy(e.signal_R) ? 1 : 0
      }
      let key = ""
      for (const id in lampNow) key += lampNow[id]
      return key
    }

    function drawFace(S, key) { // everything that hardly ever changes, painted once
      key = [S.top, S.step, S.red, L.dial.base, !!car, key].join()
      if (key === drawFace.key) return
      drawFace.key = key
      face.width = L.dial.el.width; face.height = L.dial.el.height
      const c = face.getContext("2d"), z = L.dial.scale
      c.setTransform(...L.dial.base)
      const deep = c.createRadialGradient(TX, TY, 0, TX, TY, TR) // a dark pool without a rim
      deep.addColorStop(0, "rgba(16,19,24,.84)"); deep.addColorStop(0.82, "rgba(8,10,13,.78)"); deep.addColorStop(1, "rgba(8,10,13,.42)")
      disc(c, TX, TY, TR, deep, null)
      const line = (from, to, color, w, back) => { c.strokeStyle = color; c.lineWidth = w; c.beginPath(); c.arc(TX, TY, SR, from, to, !!back); c.stroke() }
      const redAt = A0 + (A1 - A0) * min(1, S.red / S.top)
      c.lineCap = "butt"
      line(A0, redAt, LIGHT(0.16), RING)
      if (S.red < S.top) line(redAt, A1, tint("danger", 0.60), RING)
      if (car) { line(N0, N1, GHOST, 5); line(F0, F1, GHOST, 5, true) }
      c.lineCap = "round"
      const n = round(S.top / S.step) * S.minor, small = S.top / S.step > 11
      for (let i = 0; i <= n; i++) {
        const v = (i * S.step) / S.minor, a = A0 + (A1 - A0) * (v / S.top), big = i % S.minor === 0, red = v >= S.red - 0.001
        c.strokeStyle = red ? tint("danger", 0.85) : LIGHT(big ? 0.60 : 0.28); c.lineWidth = big ? 2.4 : 1.3
        const r2 = SR - 6, r1 = r2 - (big ? 11 : 6)
        c.beginPath(); c.moveTo(TX + cos(a) * r1, TY + sin(a) * r1); c.lineTo(TX + cos(a) * r2, TY + sin(a) * r2); c.stroke()
        if (big && S.top - v > -0.001) text(c, String(round(v)), TX + cos(a) * NR, TY + sin(a) * NR + 5.6, v > 99 || small ? 12 : 15, red ? RED : LIGHT(0.62), "center", RACE)
      }
      // the lamps: one half circle over the gear, each one upright and on whole pixels. What is off is only a hint of where it would light up
      LAMPS.forEach((id, i) => {
        const a = (270 + (i - (LAMPS.length - 1) / 2) * LSTEP) * RAD, x = round((TX + cos(a) * LR) * z) / z, y = round((TY + sin(a) * LR) * z) / z, on = lampNow[id]
        sign(c, id === "lights" && on === 2 ? "beam" : id, x, y, LSIZE, on ? lampColor(id, on) : "rgba(244,246,248,.075)")
      })
      for (const [id, k] of [["left", -1], ["right", 1]]) if (lampNow[id]) { // the indicators stand beside the unit
        const x = TX + k * 40, y = TY + 114
        c.beginPath(); c.moveTo(x + k * 9, y); c.lineTo(x - k * 1, y - 8); c.lineTo(x - k * 1, y - 3.5); c.lineTo(x - k * 8, y - 3.5); c.lineTo(x - k * 8, y + 3.5); c.lineTo(x - k * 1, y + 3.5); c.lineTo(x - k * 1, y + 8); c.closePath()
        c.fillStyle = GREEN; c.fill()
      }
    }

    // The speed over ground, never what the wheels do. The game sends it with every frame; without that the messages have it, and between two of them it goes on as before
    const pace_ = { v: 0, a: 0, at: -1e9, off: 0 }
    let ground = 0, shownSpeed = 0
    function speedSaid(v, at, t) {
      const dt = (at - pace_.at) / 1000, was = pace_.v + pace_.a * clamp((t - pace_.at) / 1000, 0, 0.2) + pace_.off
      if (dt <= 0.004) return
      pace_.a = dt < 0.4 ? pace_.a * 0.4 + clamp((v - pace_.v) / dt, -40, 40) * 0.6 : 0
      pace_.v = v; pace_.at = at
      pace_.off = dt < 0.4 ? was - v - pace_.a * clamp((t - at) / 1000, 0, 0.2) : 0
      if (abs(pace_.off) > 12) pace_.off = 0
    }
    function readSpeed(t, dt) {
      if (t - engine.at < 400) ground = engine.speed
      else { pace_.off *= exp(-9 * dt); ground = max(0, pace_.v + (D && D.paused ? 0 : pace_.a) * clamp((t - pace_.at) / 1000, 0, 0.2) + pace_.off) }
      const v = ground * (imperial ? 2.23694 : 3.6)
      if (abs(v - shownSpeed) > 0.62) shownSpeed = round(v) // does not flicker between two numbers
      if (v < 0.5) shownSpeed = 0
    }

    function drawDial(t, dt) {
      readSpeed(t, dt)
      const S = scaleOf(), v = clamp(S.value / S.top, 0, 1)
      needle = near(needle, v, 22, dt)
      if (abs(needle - v) < 0.0006) needle = v
      const N = car && car.nitro, F = car && car.fuel
      nitro = near(nitro, N ? N.left : 0, 16, dt); if (N && abs(nitro - N.left) < 0.002) nitro = N.left
      full = near(full, F ? F.left : 0, 10, dt); if (F && abs(full - F.left) < 0.002) full = F.left
      push = near(push, N && N.on && !N.blocked ? 1 : 0, N && N.on ? 14 : 6, dt); if (push < 0.01) push = 0
      const glitch = zapping && t - zapFrom < 420 && floor(t / 55) % 2 === 0
      const speed = glitch ? floor(random() * 899 + 100) : min(999, shownSpeed)
      const gear = glitch ? "#" : engine.gear || "N"
      const soon = S.value > S.red * 0.93, over = S.value > S.red * 0.985, wink = over && floor(t / 70) % 2 === 0
      const slow = floor(t / 300) % 2
      const lk = readLamps()
      const low = F && (F.low || F.left < 0.12), dry = F && F.left < 0.05
      drawFace(S, lk)
      L.dial.draw([needle.toFixed(3), speed, gear, soon, over, wink, zapping, imperial, N ? nitro.toFixed(3) + N.blocked + N.word : "", F ? full.toFixed(3) + low + (dry ? slow : "") + F.electric : "", push && push.toFixed(2) + floor(t / 45) % 9, drawFace.key].join(), c => {
        c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(face, 0, 0); c.restore()
        const a = A0 + (A1 - A0) * needle, arc = (from, to, color, w, back) => { c.strokeStyle = color; c.lineWidth = w; c.beginPath(); c.arc(TX, TY, SR, from, to, !!back); c.stroke() }
        c.lineCap = "butt"
        // the needle is the lamp of this instrument: it lights up the face around it, and the numbers it comes close to
        const blue = zapping || push > 0.3, tip = blue ? ICE : over ? (wink ? INK : RED) : soon ? AMBER : ACCENT, power = 0.26 + 0.20 * needle + (blue ? 0.12 : 0)
        c.save(); c.beginPath(); c.arc(TX, TY, TR - 1, 0, TAU); c.clip()
        light(c, TX + cos(a) * 112, TY + sin(a) * 112, 118, tip, power); light(c, TX, TY, 78, tip, 0.16 + 0.10 * needle)
        c.restore()
        const small = S.top / S.step > 11
        for (let v = 0; v <= S.top + 0.001; v += S.step) {
          const b = A0 + (A1 - A0) * (v / S.top), k = 1 - abs(b - a) / 0.62
          if (k > 0.03) text(c, String(round(v)), TX + cos(b) * NR, TY + sin(b) * NR + 5.6, v > 99 || small ? 12 : 15, v >= S.red - 0.001 ? tint("danger", k) : LIGHT(k.toFixed(2)), "center", RACE)
        }
        if (needle > 0.003) { // the lit part of the scale
          const paint = blue ? ICE : over ? tip : soon ? AMBER : INK
          c.globalAlpha = 0.16; arc(A0, a, paint, 15); c.globalAlpha = 1; arc(A0, a, paint, RING)
        }
        c.lineCap = "butt"
        if (N) { // nitrous left
          const blue = N.blocked || nitro < 0.05 ? FAINT : ICE, end = N0 + (N1 - N0) * nitro, at = 95.6 * RAD
          if (nitro > 0.004) {
            if (push) { c.globalAlpha = push * (0.22 + 0.05 * sin(t / 45)); arc(N0, end, ICE, 11); c.globalAlpha = 1 }
            arc(N0, end, blue, 5)
          }
          Z.icon(c, "nitro", TX + cos(at) * (SR - 2) - 1, TY + sin(at) * (SR - 2) - 1, 18, blue, 2.4)
          const word_ = N.blocked ? "Off" : push > 0.3 ? "" : N.word && loud(N.word)
          if (word_) text(c, word_, TX, TY + 50, 12.5, N.blocked ? SOFT : ICE, "center", RACE) // what fills it up
        }
        if (F) { // fuel right
          const tone = dry ? (slow ? INK : RED) : low ? AMBER : INK, at = 84.4 * RAD, x = TX + cos(at) * (SR - 2), y = TY + sin(at) * (SR - 2)
          if (full > 0.004) arc(F0, F0 + (F1 - F0) * full, tone, 5, true)
          if (F.electric) sign(c, "d_emp", x + 1, y - 1, 16, tone); else Z.icon(c, "fuel", x + 2, y - 1, 17, tone, 2.4)
        }
        // the needle starts at the rim of the gear
        c.save(); c.translate(TX, TY); c.rotate(a)
        const shaft = c.createLinearGradient(HUB, 0, SR - 4, 0), dim = "rgba(" + Z.rgbOf(tip) + ",.22)"
        shaft.addColorStop(0, dim); shaft.addColorStop(0.54, dim); shaft.addColorStop(0.66, tip); shaft.addColorStop(1, tip) // clear where the lamps are, so it never hides one
        c.fillStyle = shaft
        const blade = w => { c.beginPath(); c.moveTo(HUB + 1, -3 - w); c.lineTo(SR + 2, -1.1 - w); c.lineTo(SR + 2, 1.1 + w); c.lineTo(HUB + 1, 3 + w); c.closePath(); c.fill() }
        c.globalAlpha = 0.20; blade(4); c.globalAlpha = 1; blade(0); c.restore()
        // the gear, in the very middle
        c.strokeStyle = tip; c.lineWidth = 1.6; c.beginPath(); c.arc(TX, TY, HUB, 0, TAU); c.stroke()
        const big = gear.length > 2 ? 15 : gear.length > 1 ? 21 : 32
        text(c, gear, TX - big * 0.04, TY + big * 0.36, big, over ? RED : soon ? AMBER : INK, "center", RACE)
        // speed
        digits(c, speed, TX, TY + 97, 49, INK, "center", RACE)
        text(c, imperial ? "MPH" : "KM/H", TX, TY + 117, 13, SOFT, "center", STRONG)
      })
    }

    // what pushed the heat up, above the dial
    function drawNews(t) {
      news = news.filter(n => t - n.at < 5200)
      L.news.want = news.length && !ending ? 1 : 0
      if (!news.length) return
      const rows = news.slice(-3)
      L.news.draw(rows.map(n => n.id + ":" + n.p + ":" + min(1, (t - n.at) / 220).toFixed(1) + (t - n.at > 4700 ? ((5200 - (t - n.at)) / 500).toFixed(1) : "")).join(), c => {
        rows.forEach((n, i) => {
          const age = t - n.at, y = 104 - (rows.length - i) * 34 + 4
          c.globalAlpha = min(1, age / 220) * clamp((5200 - age) / 500, 0, 1) * (i === rows.length - 1 ? 1 : 0.72)
          const law = n.p === null, add = law ? 24 : width(c, "+" + n.p, 17, RACE) + 12, size = fit(c, n.why, 17, 286 - add), w = width(c, n.why, size) + add + 34, x_ = (1 - min(1, age / 220)) * 26
          c.save(); c.translate(x_, 0)
          slab(c, 326 - w - 14, y, w + 14, 30, { side: 1, color: law ? undefined : AMBER, a: 0.24 })
          if (law) icon.eye(c, 326 - 26, y + 15, 9, 0, SOFT) // a law was broken and nobody saw it
          else text(c, "+" + n.p, 326 - 17, y + 21, 17, AMBER, "right", RACE)
          text(c, n.why, 326 - 17 - add, y + 20.8, size, law ? SOFT : INK, "right")
          c.restore()
          c.globalAlpha = 1
        })
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The picker, centre top, where the alerts are and above them: directions (route) or the powers, whichever key was tapped last.
    // It is there with the tap, in the same frame. What is picked stands in the middle part, what the next tap brings on the right.
    // -----------------------------------------------------------------------------------------------------------------------------

    const PLACE = { race: "Race", event: "Event", patrol: "Patrol", fuel: "Fuel", repair: "Repair garage", both: "Repair garage", spray: "Paint shop", job: "Job", goal: "Your job", off: "No directions" }
    const PICKH = 74, PICKSTAY = 1250 // points; ms after the last tap until it fades
    const topOf = () => max(37, roof + 40) // where the words at the top stand
    const PICKW = 480
    // the count as short bars: full ones are ready, the one that comes back fills up
    function pips(c, p, x, y, w, h, tone, back) {
      const n = clamp(round(p.max), 1, 6), gap = 3, one = (w - gap * (n - 1)) / n
      for (let i = 0; i < n; i++) { const part = i < p.have ? 1 : i === p.have ? p.part : 0; bar(c, x + i * (one + gap), y, one, h, part, tone, back) }
    }
    const stateOf = p => (p.on ? "active" : p.have > 0 ? (p.max > 1 || p.have > 1 ? p.have + " of " + max(p.max, p.have) : "ready") : p.wait !== null ? "ready in " + Math.ceil(p.wait) + " s" : "recharging " + floor(p.part * 100) + "%")

    function drawPick(t, dt) {
      const R = car && car.route, P = car && car.powers
      if (picker === "route" && !R || picker === "power" && (!P || !P.length || t - pickAt > PICKSTAY)) pickOpen = false
      L.pick.want = pickOpen && !ending ? 1 : 0
      if (pickOpen && L.pick.want) L.pick.shown = 1 // it is there at once and only fades when it goes
      if (L.pick.shown > 0.004) L.pick.jy = topOf() // before the alerts: they make room
      if (!pickOpen) return
      const k = clamp((t - pickAt) / 120, 0, 1), slide = (1 - k) * (1 - k) * (1 - k) * 26 // the new one comes from where it stood as the next one
      if (picker === "route") {
        routeLeft = near(routeLeft, R.left, 18, dt)
        const far = o => (!o || o.kind === "off" || o.dist === null ? "" : short(o.dist)), d1 = far(R.now), d2 = far(R.next)
        L.pick.draw(["r", R.now.kind, R.now.name, d1, R.next ? R.next.kind + R.next.name : "", d2, slide.toFixed(1), round(routeLeft * 230), keyName].join("|"), c => {
          const mark = (o, x, y, z, col) => {
            c.save(); c.translate(x, y); c.scale(z, z)
            if (MARK[o.kind]) MARK[o.kind](c, col); else sign(c, "off", 0, 0, 15, SOFT)
            c.restore()
          }
          const name = R.now.name || PLACE[R.now.kind] || R.now.kind, N2 = R.next
          frameOf(c, routeLeft, slide, () => {
            mark(R.now, 116, 33, 1.7, R.now.kind === "hideout" ? ICE : ACCENT)
            text(c, name, 142, d1 ? 31 : 41, fit(c, name, 23, 200, STRONG), INK, "left", STRONG)
            if (d1) text(c, d1, 142, 51, 16, SOFT)
          }, N2 && (() => {
            const label = N2.kind === "off" ? N2.name || "Switch off" : N2.name || PLACE[N2.kind] || N2.kind
            Z.key(c, keyName, 378, 33, 24); mark(N2, 412, 33, 1.1, SOFT)
            text(c, label, 432, d2 ? 30 : 38.5, fit(c, label, 16, 114), SOFT)
            if (d2) text(c, d2, 432, 48, 14, SOFT)
          }))
        })
        return
      }
      const n = P.length, i = max(0, P.findIndex(p => p.pick)), p = P[i], after = n > 1 ? P[(i + 1) % n] : null, prior = n > 2 ? P[(i + n - 1) % n] : null
      const id = q => (q ? q.id + q.name + q.have + "/" + q.max + "/" + round(q.part * 50) + q.on + (q.wait === null ? "" : Math.ceil(q.wait)) : "")
      L.pick.draw(["p", id(p), id(after), id(prior), slide.toFixed(1), car.powersNextKey].join("|"), c => {
        const can = p.have > 0 || p.on, tone = p.on ? ACCENT : can ? INK : SOFT, near_ = (q, x) => { const ok = q.have > 0; sign(c, powerSign(q), x, 28, 26, ok ? SOFT : LIGHT(0.26)); pips(c, q, x - 14, 46, 28, 4, SOFT) }
        frameOf(c, null, slide, () => {
          sign(c, powerSign(p), 262, 33, 44, p.on ? ACCENT : can ? INK : FAINT)
          const name = calm(p.name || p.id), s = stateOf(p)
          text(c, name, 298, 31, fit(c, name, 23, 134, STRONG), tone, "left", STRONG)
          text(c, s, 298, 51, 16, SOFT)
          if (p.max > 1) pips(c, p, 298 + width(c, s, 16) + 10, 43, 17 * min(6, p.max), 6, INK)
        }, after && (() => { near_(after, 478); if (car.powersNextKey) Z.key(c, car.powersNextKey, 522, 33, 24) }), prior && (() => near_(prior, 158)))
      })
    }
    // the panel of the picker, always the same size so nothing moves about while tapping
    function frameOf(c, left, slide, main, next, prior) {
      slab(c, 60, 3, PICKW + 40, PICKH - 6, { side: 0, dark: 0.74, color: ACCENT, at: 80 + PICKW / 2, a: 0.22 })
      c.save(); rr(c, 80, 3, PICKW, PICKH - 6); c.clip()
      c.translate(0, left === null ? 4 : 0) // in the middle when there is no bar below it
      c.save(); c.translate(slide, 0); main(); c.restore()
      if (next) next()
      if (prior) prior()
      if (left !== null) bar(c, 98, PICKH - 14, PICKW - 36, 4, left, SOFT) // the time in which a tap still goes on
      c.restore()
    }
    function openPick(what, t, still) { // a tap: on the screen now, not with the next frame and not after what the alerts still have to say
      picker = what; pickAt = still ? -1e9 : t; pickOpen = true
      if (!shown) return
      drawPick(t, 0.001); L.pick.move(0.001, 1)
      if (L.detector.shown > 0) { drawDetector(t, 0.001); L.detector.move(0.001, 1) }
      if (L.stop.shown > 0) { drawStop(t, 0.001); L.stop.move(0.001, 1) }
      if (L.alert.shown > 0) { drawAlert(t); L.alert.move(0.001, 1) } // it makes room in the same moment
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The player's powers: the right wing. Icon, how many, and below it the bars. What is picked is the lamp
    // -----------------------------------------------------------------------------------------------------------------------------

    const POWERS = { oil: 1, smoke: 1, jammer: 1, pulse: 1, spikes: 1, ghost: 1 }, before = new Map(), powerSign = p => (POWERS[p.icon] ? "p_" + p.icon : "p_pulse")
    function drawPowers(t) {
      const P = car && car.powers
      L.powers.want = P && P.length && !ending ? 1 : 0
      if (!L.powers.want) return
      let key = car.powersKey + "," + car.powersNextKey
      for (const p of P) {
        const o = before.get(p.id)
        if (o) {
          if (p.have < o.have || p.on && !o.on) { if (t - o.flash > 700) o.flash = t } // it was used
          else if (p.have > o.have) o.full = t
          o.have = p.have; o.on = p.on
        } else before.set(p.id, { have: p.have, on: p.on, flash: -1e9, full: -1e9 })
        const b = before.get(p.id)
        key += "|" + p.id + p.icon + p.have + "/" + p.max + p.on + p.pick + round(p.part * 50) + "," + (t - b.flash < 420 ? round((t - b.flash) / 16) : t - b.full < 420 ? "f" + round((t - b.full) / 16) : "")
      }
      L.powers.draw(key, c => {
        const K = car.powersKey, cap = K ? Z.keyWide(c, K, CAP) + 8 : 0, cw = min(58, (296 - 2 * PAD - cap) / P.length), w = 2 * PAD + cap + cw * P.length, x1 = 298 - w, x0 = x1 + PAD, at = i => x0 + cap + cw * (i + 0.5), chosen = P.findIndex(p => p.pick), can_ = chosen >= 0 && (P[chosen].have > 0 || P[chosen].on)
        wing(c, x1, w, chosen < 0 ? x1 + w / 2 : at(chosen), can_ ? ACCENT : undefined, 0.42)
        if (K) Z.key(c, K, x0 + (cap - 8) / 2, 33, CAP)
        P.forEach((p, i) => {
          const x = at(i), b = before.get(p.id), can = p.have > 0, used = clamp((t - b.flash) / 420, 0, 1), again = clamp((t - b.full) / 420, 0, 1), flare = max(0.6 * (1 - used), 0.4 * (1 - again))
          const tone = p.on ? ICE : p.pick && can ? ACCENT : can ? INK : LIGHT(0.30)
          if (p.on) light(c, x, 30, 48, ICE, 0.5)
          if (flare > 0.004) light(c, x, 30, 56, INK, flare.toFixed(3)) // used, or ready again
          sign(c, powerSign(p), x - (p.counted ? 9 : 0), 28, p.pick ? 27 : 23, tone)
          if (p.counted) text(c, String(p.have), x + 14, 33.5, 15, tone, "center", RACE)
          pips(c, p, x - 17, 46, 34, 3.5, tone, GHOST)
        })
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // Speed at the edge of the screen: it gets darker there, soft streaks run outwards, a blue light with nitrous. The middle and the
    // instruments stay clear. The page cannot blur the game's picture; a streak is a small soft picture that is stretched.
    // -----------------------------------------------------------------------------------------------------------------------------

    const streaks = [], FX = { wide: 0.21, from: 0.04, to: 0.62 } // what the strips cover: parts of the width and of the height, between the panels at the top and the map
    let fxOn = false, fxW = 1920, fxH = 1080
    function sizeFx(W, H) { // in pixels of the page
      fxW = W; fxH = H
      for (const f of fxEls) { f.el.width = round(W * FX.wide); f.el.height = round(H * (FX.to - FX.from)); f.el.style.top = round(H * FX.from) + "px" }
    }
    // one soft streak, its bright end to the right
    const fxLine = [[255, 255, 255], [116, 199, 255]].map(rgb => {
      const k = document.createElement("canvas"), g = k.getContext("2d")
      k.width = 128; k.height = 8
      for (let y = 0; y < 8; y++) {
        const f = g.createLinearGradient(0, 0, 128, 0), o = pow(sin(((y + 0.5) / 8) * PI), 2)
        f.addColorStop(0, "rgba(" + rgb + ",0)"); f.addColorStop(0.7, "rgba(" + rgb + "," + (0.8 * o).toFixed(3) + ")"); f.addColorStop(1, "rgba(" + rgb + ",0)")
        g.fillStyle = f; g.fillRect(0, y, 128, 1)
      }
      return k
    })
    const born = (s, r) => { // to the left and to the right
      s.a = (random() - 0.5) * 1.05 + (random() < 0.5 ? PI : 0)
      s.r = r; s.o = 0.35 + 0.65 * random(); s.w = 3 + 3.4 * random() * random(); s.l = 0.7 + 0.6 * random(); s.x = cos(s.a); s.y = sin(s.a)
      return s
    }
    for (let i = 0; i < 40; i++) streaks.push(born({}, 0.55 + random() * 0.8))
    const ramp = v => { v = clamp(v, 0, 1); return v * v * (3 - 2 * v) }
    function drawFx(t, dt) {
      const kmh = me && me.v ? me.v * 3.6 : 0, on = D && !D.paused && !zapping && !ending && status !== "busted"
      const fast = ramp((kmh - 130) / 190), boost = push * ramp(kmh / 110) // nothing at walking pace
      fxLevel = near(fxLevel, on ? fxPower * min(1, 0.5 * fast + boost * (0.34 + 0.3 * fast)) : D && D.paused ? fxLevel : 0, on ? 3 : 7, dt)
      fxBlue = near(fxBlue, on ? fxPower * boost : D && D.paused ? fxBlue : 0, 5, dt)
      if (fxLevel < 0.006 && fxBlue < 0.006) {
        if (fxOn) { fxOn = false; fxLevel = fxBlue = 0; shadeFx.set(0); blueFx.set(0); fxShow(0) }
        return
      }
      fxOn = true
      shadeFx.set(min(0.9, fxLevel * 1.05)); blueFx.set(fxBlue * 0.55)
      if (D && D.paused) return
      const run = (0.35 + 1.5 * min(1, kmh / 300) + 0.9 * fxBlue) * dt, many = round(streaks.length * min(1, 0.25 + fxLevel)), blue = fxLine[fxBlue > 0.35 ? 1 : 0], z = fxH / 540
      for (const f of fxEls) { f.c.setTransform(1, 0, 0, 1, 0, 0); f.c.clearRect(0, 0, f.el.width, f.el.height) }
      const y0 = fxH * FX.from, tall = fxH * (FX.to - FX.from), wide = fxW * FX.wide
      for (let i = 0; i < many; i++) {
        const s = streaks[i]
        s.r += run * s.r * s.r * 1.1 // quicker the further out, like things that pass by
        if (s.r > 1.45) born(s, 0.55 + random() * 0.12)
        const f = fxEls[s.x < 0 ? 0 : 1], len = (0.10 + 0.34 * fxLevel) * s.r * s.l, dx = s.x * fxW * 0.5, dy = s.y * fxH * 0.5, n = hypot(dx, dy), w = s.w * s.r * (0.8 + 0.5 * fxLevel) * z
        const x = fxW / 2 + dx * s.r, y = fxH * 0.47 + dy * s.r, ey = y + dy * len, edge = min(min(y, ey) - y0, y0 + tall - max(y, ey)) // it fades before it comes to the end of the strip
        const inner = (abs(x - fxW / 2) - (fxW / 2 - wide)) / (wide * 0.5)
        const o = s.o * clamp((s.r - 0.55) * 4, 0, 1) * clamp(edge / (tall * 0.16), 0, 1) * clamp(inner, 0, 1)
        if (o < 0.01) continue
        f.c.setTransform((dx * len) / 128, (dy * len) / 128, (-dy / n) * w / 8, (dx / n) * w / 8, x - (f.side < 0 ? 0 : fxW - f.el.width), y - y0)
        f.c.globalAlpha = o; f.c.drawImage(i % 3 ? fxLine[0] : blue, 0, -4)
      }
      fxShow(min(0.78, fxLevel * 0.92))
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The circle: as high as the screen, never drawn itself. Small marks stand on it in the direction they come from, ahead is up.
    // Every mark is a small canvas that is only moved, and painted again when its picture changes. It takes the place of the old radar.
    // -----------------------------------------------------------------------------------------------------------------------------

    const SW = 176, SH = 116, NEAR = 150 // size of a mark's canvas; m from where a police car shows
    const marks = new Map(), pool = [], ringList = [], cops = []
    let lastSh = null, half = 540, wideHalf = 960, ringR = 514, roof = 0, sky = 0 /* where the marks begin: below the panels at the top, and below the detector */, sill = 0, tick = 0
    function mark(key, type) {
      let m = marks.get(key)
      if (!m) {
        m = pool.pop()
        if (!m) {
          const el = document.createElement("canvas")
          el.style.cssText = "position:absolute;left:0;top:0;pointer-events:none;opacity:0;will-change:transform,opacity;"
          box.insertBefore ? box.insertBefore(el, L.map.el) : box.appendChild(el)
          m = { el, c: el.getContext("2d"), style: "" }
          sizeMark(m)
        }
        m.key = key; m.type = type; m.alpha = 0; m.at = m.way = m.was = m.pas = undefined; m.r = undefined; m.pic = null; m.lead = null; m.want = 0; m.lw = type === "cop" ? 0 : 44; m.px = m.py = undefined
        marks.set(key, m)
      }
      m.tick = tick
      return m
    }
    // the mark of a place stays the same one as long as the place does, however the list is ordered
    function placeMark(p) {
      if (p.track && p.track.named) { const m = mark(p.kind + ":" + p.id, "place"); m.kind = p.kind; m.px = p.x; m.py = p.y; return m }
      if (p.x !== undefined) for (const m of marks.values()) if (m.type === "place" && m.kind === p.kind && !String(m.key).includes(":") && m.tick !== tick && m.px !== undefined && hypot(m.px - p.x, m.py - p.y) < 60) { m.px = p.x; m.py = p.y; m.tick = tick; return m }
      let n = 1
      while (marks.has(p.kind + n) && (marks.get(p.kind + n).tick === tick || p.x !== undefined)) n++
      const m = mark(p.kind + n, "place")
      m.kind = p.kind; m.px = p.x; m.py = p.y
      return m
    }
    function sizeMark(m) {
      const S = L.map.scale || 1, dpr = root.devicePixelRatio || 1
      m.el.width = Math.ceil(SW * S); m.el.height = Math.ceil(SH * S); m.el.style.width = (SW * S) / dpr + "px"; m.el.style.height = (SH * S) / dpr + "px"
      m.unit = S / dpr; m.pic = null
    }
    // how much of the circle a mark needs: at the top and bottom its words lie along the circle
    const room = (m, size) => { const k = cos(m.a); return (abs(k) > 0.5 ? max(size, (m.lw * 0.5 + 5) / abs(k)) : size) / (k > 0.74 ? min(ringR, half - sky) : ringR) }
    const short = m => (imperial ? (m < 300 ? round(m * 3.281 / 10) * 10 + " ft" : (m / 1609.3).toFixed(1) + " mi") : m < 1000 ? round(m / 10) * 10 + " m" : (m / 1000).toFixed(1) + " km")

    // Which patrol car could come after the player for what he does: one that sees him, else the nearest. It stays the same one for a moment, so nothing flickers
    let riskSeen = false, riskFrom = -1e9
    const riskPulse = t => (riskSeen ? 0.62 + 0.38 * sin(t / 62) : 0.84 + 0.16 * sin(t / 260)) // he sees it: quick. He is only near: calm. It is never gone in between
    function findRisk(t) {
      const had = riskCop
      riskCop = null; riskSeen = false
      if (!risk || !D || !D.idle || !car || t - riskAt > 700) { if (t - riskAt > 700) risk = null; return }
      let least = 1e9
      for (const p of car.marks) if (p.kind === "patrol" && p.track) {
        const d = hypot(p.x - me.sx, p.y - me.sy) + (p.sees ? 0 : 1000) - (p.track === risk.track ? 40 : 0)
        if (d < least) { least = d; riskCop = p }
      }
      if (riskCop) { risk.track = riskCop.track; riskSeen = risk.near > 0.95 || !!riskCop.sees && risk.near > 0.6; if (!had) riskFrom = t }
      else riskSeen = risk.near > 0.95
    }

    let way = null // the place the player asked directions to: the nearest of that kind, unless the mode says which one
    function findWay() {
      way = null
      if (!car || !me) return
      let least = 1e9
      for (const p of car.marks) {
        p.d = p.x !== undefined ? hypot(p.x - me.sx, p.y - me.sy) : p.dist
        if (guide && (SAME[p.kind] || p.kind) === (SAME[guide] || guide) && p.d < least) { way = p; least = p.d }
      }
      if (car.marks.some(p => p.asked && p.kind !== "hideout" && !SEEN[p.kind])) way = null // hideouts come and go by themselves, they are nobody's directions
      if (way && least < 25 && !guideTold) guide = way = null // there
    }

    function drawCircle(t, dt) {
      tick++
      ringList.length = 0; cops.length = 0
      const live = D && me && !(ending && ending.how === "busted") && status !== "busted"
      if (live) {
        // dangers
        const W = warn
        for (let i = 0; i < W.length; i++) {
          const w = W[i], K = KIND[w.k]
          if (!K) continue
          const m = mark("w" + w.k + (w.id !== undefined && w.id !== null ? w.id : ""), "danger"), u = w.id !== undefined && w.id !== null && cars.get(w.id)
          m.a = u && u.sx !== undefined ? bearing(me.sx, me.sy, me.sh, u.sx, u.sy) : Number(w.a) || 0
          m.kind = w.k; m.lv = clamp(Number(w.l) || 0, 0, 1); m.d = Number(w.d) || 0; m.half = room(m, 24); m.pri = 6
          m.want = w.k === "rammer" ? 1 : 0.42 + 0.58 * m.lv
          if (w.k === "rammer") m.half = room(m, 30)
          ringList.push(m)
        }
        // police cars that come close; one that is about to do something has its danger mark already
        if (!D.idle) for (const u of cars.values()) {
          if (u.s === "out" || u.s === "ko" || u.s === "block" || u.sx === undefined) continue
          const d = hypot(u.sx - me.sx, u.sy - me.sy)
          if (d > NEAR) continue
          let told = false
          for (let i = 0; i < W.length; i++) if (W[i].id === u.id && KIND[W[i].k]) told = true
          if (told) continue
          if (L.radar.want && d < RADAR && cos(bearing(me.sx, me.sy, me.sh, u.sx, u.sy)) < -0.85) continue // right behind: it is on the radar at the bottom
          const m = mark(u.id, "cop"); m.a = bearing(me.sx, me.sy, me.sh, u.sx, u.sy); m.d = d; cops.push(m)
        }
        merge(cops, 5.5 * RAD)
        for (let i = 0; i < cops.length; i++) {
          const m = cops[i], c = clamp(1 - (m.d - 6) / (NEAR - 6), 0, 1)
          m.close = c; m.half = (8 + 11 * c) / ringR; m.pri = 3; m.want = m.lead ? 0 : min(1, c * 5) * (0.30 + 0.65 * c * c)
          if (!m.lead) ringList.push(m)
        }
        // places on the map
        if (car) {
          const P = car.marks
          let den = null // the nearest hideout is the clearest, however far it is
          for (const p of P) if (p.kind === "hideout" && (!den || p.d < den.d)) den = p
          for (const p of P) {
            const d = p.d, hide = p.kind === "hideout", always = p.kind === "goal" || p.kind === "race" || p.asked || p === way || p === den, want = p.inside ? 0 : hide ? (p === den ? 0.92 : 0.5) : always ? 0.92 : p.kind === "patrol" ? showing(d + 300 - PATROL) : showing(d)
            if ((!want || d < 12) && p !== riskCop) continue
            const m = placeMark(p), alarm = p === riskCop
            m.risk = alarm ? (riskSeen ? 2 : 1) : 0; m.beat = alarm && car.beeps !== null ? floor(t / (330 - 190 * car.beeps)) % 2 : undefined; m.tone = placeTone(p, p === way)
            m.a = p.x !== undefined ? bearing(me.sx, me.sy, me.sh, p.x, p.y) : p.angle
            m.kind = p.kind; m.d = d; m.half = room(m, alarm ? 25 : 19); m.pri = alarm ? 5 : always ? 2 : 1; m.want = alarm ? 1 : want
            ringList.push(m)
          }
        }
      }
      // the radar stands where the bottom of the circle is: marks from right behind step to its side, and a danger it already names stays short
      const low = L.radar.want
      for (const m of ringList) m.way = m.a // where it really is, before anything pushes it aside
      for (const m of ringList) {
        m.mute = false
        if (!low) continue
        if (m.type === "danger" && threat && t - threatAt < 350) for (const w of warn) if (w.k === m.kind && cars.get(w.id) && cars.get(w.id).n === threat.n && m.key === "w" + w.k + w.id) m.mute = true
        if (m.mute && cos(m.a) < -0.85) m.want = 0 // the sign at the bottom says the same
        if (-cos(m.a) * ringR > half - 280 && abs(sin(m.a)) * ringR < 200) { const a = PI - Math.asin(200 / ringR); m.a = sin(m.at === undefined ? m.a : m.at) < 0 ? -a : a }
      }
      spread(ringList)
      // The heat bar stands where the top of the circle would be: there the marks pass below it, on a straight line that meets the circle on both sides
      roof = near(roof, !D || D.idle ? 0 : (L.chase.want ? chaseEnd : heatEnd) + 26, 9, dt)
      sky = L.detector.want ? near(sky, detY + DETH + 24, 9, dt) : L.event.want ? near(sky, eventY + eventH + 26, 9, dt) : L.alert.want && roof < 8 ? near(sky, alertY + 88, 9, dt) /* without a chase the words stand where the marks are: these make room */ : abs(sky - roof) < 1 ? roof : near(sky, roof, 9, dt)
      sill = near(sill, L.near.want && L.controls.want ? EDGE_ + 2 * WING + 48 : L.near.want || L.powers.want || L.controls.want || L.state.want ? EDGE_ + WING + 42 : 0, 9, dt) // and above what stands at the bottom
      const flash = floor(t / 170) % 2
      const swing = me && lastSh !== null ? signed(me.sh - lastSh) : 0 // the car turns: the whole circle turns with it at once, only the rest is smoothed
      lastSh = me ? me.sh : null
      const talk = D && D.idle && (L.alert.shown > 0.3 || pickOpen || L.stop.want) // no heat bar: the words stand where the top of the circle is, so the marks behind them step back
      for (const m of marks.values()) {
        const gone = m.tick !== tick
        const p = gone ? m.at : m.lead ? m.lead.p !== undefined ? m.lead.p : m.a : m.p
        // What the car passes moves along the circle quickly. Smoothed, a mark would trail behind by up to 40 points; so it moves as far as its direction did, and only what is left (it steps aside for another one) is smoothed
        const from = m.type === "cop" && m.lead ? m.a : m.way, real = gone || from === undefined || m.was === undefined ? -swing : signed(from - m.was)
        const moved = gone || m.pas === undefined || abs(real) > 0.4 ? (abs(real) > 0.4 ? -swing : real) : clamp(signed(p - m.pas), -abs(real) - 0.003, abs(real) + 0.003)
        m.was = gone ? undefined : from; m.pas = gone ? undefined : p
        m.at = m.at === undefined || m.alpha < 0.02 ? p : turn(m.at + moved, p, 13, dt)
        if (talk && !gone && cos(m.at) > 0.78) m.want *= pickOpen ? 0 : m.risk ? 0.9 : 0.25
        m.hush = !!(talk && m.risk && cos(m.at) > 0.78) // its number would stand behind the words
        m.alpha = near(m.alpha, gone ? 0 : m.want, gone || m.want < m.alpha ? 9 : 7, dt)
        if (m.alpha < 0.01 && (gone || !m.want)) {
          if (gone) { marks.delete(m.key); pool.push(m) }
          if (m.style !== "0") { m.style = "0"; m.el.style.opacity = "0" }
          continue
        }
        const s = sin(m.at), k = cos(m.at)
        let r = k > 0.05 ? min(ringR, (half - sky) / k) : k < -0.05 ? min(ringR, (half - sill) / -k) : ringR
        for (let n = 0; n < 30; n++) { // the map and the instrument reach into the circle only on narrow screens
          const x = wideHalf + s * r, y = half - k * r
          if (y > half * 2 - 434 && x < 378 || y > half * 2 - 434 && x > wideHalf * 2 - 378) r -= 9; else break
        }
        m.flat = r < ringR - 1 && k > 0 // below the heat bar: the words go straight down
        m.r = m.r === undefined ? r : near(m.r, r, 14, dt)
        paintMark(m, t, flash)
        const fresh = clamp((t - riskFrom) / 420, 0, 1)
        const grow = m.risk && !gone ? (1 + 0.32 * (1 - fresh) * (1 - fresh)) * (riskSeen ? 1.06 + 0.06 * sin(t / 62) : 1 + 0.025 * sin(t / 260)) : m.kind === "rammer" && m.type === "danger" ? 1.1 + 0.16 * m.lv + 0.05 * sin(t / (m.lv > 0.6 ? 62 : 150)) : m.type === "danger" ? 0.82 + 0.3 * m.lv + 0.07 * m.lv * sin(t / (m.lv > 0.75 ? 62 : 150)) : 1
        const in_ = m.type === "danger" && m.kind === "rammer" ? 16 : m.risk ? 4 : 0 // room for the arrow outside of it
        const x = (wideHalf + s * (m.r - in_) - SW / 2) * m.unit, y = (half - k * (m.r - in_) - SH / 2) * m.unit
        const style = "translate(" + x.toFixed(1) + "px," + y.toFixed(1) + "px)" + (m.type === "cop" ? " rotate(" + m.at.toFixed(3) + "rad)" : grow !== 1 ? " scale(" + grow.toFixed(3) + ")" : "")
        const o = (m.risk && !gone ? m.alpha * (riskSeen ? 0.86 + 0.14 * sin(t / 62) : 0.94 + 0.06 * sin(t / 260)) : m.alpha).toFixed(2)
        if (m.style !== style) { m.style = style; m.el.style.transform = style }
        if (m.o !== o || m.el.style.opacity === "0") { m.o = o; m.el.style.opacity = o }
      }
    }

    function paintMark(m, t, flash) {
      if (m.tick !== tick && m.pic) return // it only fades out
      const danger = m.type === "danger", cop = m.type === "cop"
      const turned = cop ? 0 : round(m.at * 5), flat = m.flat, far = danger ? (m.kind === "block" || m.kind === "spikes" || m.kind === "rammer" ? short(m.d) : "") : cop ? "" : short(m.d)
      const pic = cop ? "c" + round(m.close * 12) + "," + min(4, m.n) : (danger ? m.kind + round(m.lv * 16) + !!m.mute : m.kind + m.tone + (m.risk ? "!" + m.risk + (m.beat === undefined ? "" : "b" + m.beat) : "")) + (m.risk || m.kind === "rammer" ? "@" + round(m.at * 24) + (m.hush ? "h" : "") : "") + "," + turned + flat + "," + far
      if (pic === m.pic) return
      m.pic = pic
      const c = m.c, z = m.unit * (root.devicePixelRatio || 1)
      c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, m.el.width, m.el.height); c.setTransform(z, 0, 0, z, (SW / 2) * z, (SH / 2) * z)
      if (cop) { // a red triangle that points to the car, bigger the closer it is
        const w = 6 + 6 * m.close, h = 5.5 + 5 * m.close
        c.beginPath(); c.moveTo(0, -h - 1); c.lineTo(w, h); c.lineTo(-w, h); c.closePath()
        c.lineJoin = "round"; c.strokeStyle = "rgba(11,13,16,.62)"; c.lineWidth = 3.2; c.stroke(); c.fillStyle = RED; c.fill()
        for (let i = 1; i < min(4, m.n); i++) { c.fillStyle = "rgba(11,13,16,.6)"; c.beginPath(); c.arc((i - min(4, m.n) / 2) * 7, h + 6, 2.8, 0, TAU); c.fill(); c.fillStyle = INK; c.beginPath(); c.arc((i - min(4, m.n) / 2) * 7, h + 6, 1.8, 0, TAU); c.fill() } // a dot for each of the others
        return
      }
      const a = turned / 5, up = cos(a), ix = flat ? 0 : -sin(a) * clamp((0.8 - abs(up)) / 0.25, 0, 1), iy = flat || up > 0.55 ? 1 : up < -0.55 ? -1 : up / 0.55 // towards the middle, at the top and bottom straight below or above
      m.lw = 0
      const say = (s, size, color, shift) => { // the text stands on the inner side
        const w = width(c, s, size), x = ix * (23 + w / 2), y = iy * (m.kind === "rammer" ? 36 : 30) + shift
        m.lw = max(m.lw, w)
        c.font = font(size); c.textAlign = "center"; c.lineJoin = "round"; c.lineWidth = 3; c.strokeStyle = DARK(0.7)
        c.strokeText(s, x, y + size * 0.36); text(c, s, x, y + size * 0.36, size, color, "center")
      }
      const point = (r, col, n) => { c.lineJoin = "round"; for (let i = 0; i < (n || 1); i++) { // small arrows outside of the mark that point to where it is
        c.save(); c.rotate(m.at); c.translate(0, -r - i * 5.5); c.beginPath(); c.moveTo(-6 + i, 3.4); c.lineTo(0, -2.6); c.lineTo(6 - i, 3.4); c.lineCap = "round"; c.strokeStyle = "rgba(11,13,16,.7)"; c.lineWidth = 5; c.stroke(); c.strokeStyle = col; c.lineWidth = 2.6; c.stroke(); c.restore() } }
      if (danger) {
        const heavy = m.kind === "rammer", R = heavy ? 19 : 16
        const col = m.lv < (heavy ? 0.35 : 0.55) ? AMBER : RED, K = KIND[m.kind] // yellow: it could happen. Red: it is on the way
        disc(c, 0, 0, R, C.glassFull, C.lineHigh)
        if (m.lv > 0.02) { c.strokeStyle = col; c.lineWidth = 3; c.lineCap = "round"; c.beginPath(); c.arc(0, 0, R - 0.5, -PI / 2, -PI / 2 + TAU * m.lv); c.stroke() }
        K[1](c, a, col)
        if (heavy) point(25, col)
        const words = (m.lv > 0.45 || heavy) && !m.mute, both = words && far, stack = both ? 8.5 : 0
        if (words) say(K[0], 16, INK, -stack)
        if (far) say(far, 14, words ? SOFT : INK, stack)
      } else if (m.risk) { // it could come after you for what you do now
        const col = m.risk > 1 ? RED : AMBER // yellow: he is near. Red: he sees it
        disc(c, 0, 0, 19, C.glassFull, null); c.strokeStyle = col; c.lineWidth = 3; c.beginPath(); c.arc(0, 0, 18.5, 0, TAU); c.stroke()
        if (m.beat === undefined) icon.bang(c, 0, -4, 9.6, col), icon.lights(c, 0, 12, 6)
        else { // it beeps: his lights flash, red and blue in turn, and light up the whole sign
          c.globalAlpha = 0.34; c.fillStyle = m.beat ? BLUE : RED; c.beginPath(); c.arc(0, 0, 17, 0, TAU); c.fill(); c.globalAlpha = 1
          icon.lights(c, 0, 0, 11, m.beat)
        }
        point(25, col)
        if (!m.hush) say(far, 14, INK, 2 * iy)
      } else {
        disc(c, 0, 0, 14, C.glass, m.tone === INK ? C.lineHigh : m.tone)
        MARK[m.kind](c, m.tone); say(far, 14, INK, -3 * iy)
      }
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // What comes from behind
    // -----------------------------------------------------------------------------------------------------------------------------

    const RX = 160, RY = 40, RR = 82, BOARD = 64
    const NAMES = { ram: "Ram", swipe: "Side hit", head: "Head-on", fast: "Closing fast", grappler: "Grappler", hooked: "Net on wheel", emp: "EMP" }
    const HINT = { grappler: "Swerve", hooked: "Break free", emp: "Keep away" }
    const spot = d => 26 + 40 * clamp((d - 5) / (RADAR - 5), 0, 1) // m to points on the radar
    const WHEEL = { FL: "front left", FR: "front right", RL: "rear left", RR: "rear right" }

    function drawRadar(t, dt) {
      const T = D && D.threat
      if (T) { threat = T; threatAt = t }
      const live = threat && t - threatAt < 350
      const zapped = zapping || t - zapOver < 1300
      let any = false
      const spots = []
      if (me) for (const u of cars.values()) {
        const rx = u.sx - me.sx, ry = u.sy - me.sy, sh = sin(me.sh), ch = cos(me.sh)
        const right = rx * ch - ry * sh, back = -(rx * sh + ry * ch), d = hypot(right, back)
        if (d > RADAR + 6 || u.s === "ko" || u.s === "out") continue
        const ang = Math.atan2(back, right) // 90 degrees = right behind
        if (back < -4 && ang < -0.5 && ang > -PI + 0.5) continue
        any = true
        spots.push({ u, ang, d, r: spot(d) })
      }
      if (any && status !== "busted") closeAt = t
      L.radar.want = (live || zapped || t - closeAt < 700) && status !== "busted" && !ending ? 1 : 0
      const now_ = live && threat.ph === "now", tone = now_ ? RED : AMBER, rgb = now_ ? RGB.danger : RGB.caution
      const hooked = live && threat.k === "hooked", flash = now_ && !hooked && floor(t / 90) % 2 === 0 // hooked lasts for seconds: nothing blinks, there is something to read
      if (!hooked) hookTip = ""
      else if ((threat.tip || HINT.hooked) !== hookTip) { hookTip = threat.tip || HINT.hooked; hookAt = t }
      const mid = live ? 90 - (threat.side || 0) * 48 : 90

      L.radar.draw(undefined, c => {
        const from = -24 * RAD, to = 204 * RAD
        c.beginPath(); c.arc(RX, RY, RR, from, to); c.closePath(); c.fillStyle = "rgba(8,10,13,.76)"; c.fill()
        c.save(); c.beginPath(); c.arc(RX, RY, RR, 0, TAU); c.clip()
        if (live) { // the sector it comes from
          const g = c.createRadialGradient(RX, RY, 12, RX, RY, RR); g.addColorStop(0, "rgba(" + rgb + ",.05)"); g.addColorStop(1, "rgba(" + rgb + "," + (flash ? 0.6 : 0.36) + ")")
          c.fillStyle = g; c.beginPath(); c.moveTo(RX, RY); c.arc(RX, RY, RR, (mid - 27) * RAD, (mid + 27) * RAD); c.fill()
        }
        c.strokeStyle = "rgba(244,246,248,.13)"; c.lineWidth = 1
        for (const m of [10, 25]) { c.beginPath(); c.arc(RX, RY, spot(m), from, to); c.stroke() }
        c.restore()
        c.lineCap = "butt"; c.strokeStyle = LIGHT(0.34); c.lineWidth = 1.5; c.beginPath(); c.arc(RX, RY, RR - 1, from, to); c.stroke()
        if (live) { c.strokeStyle = tone; c.lineWidth = 4; c.beginPath(); c.arc(RX, RY, RR - 2, (mid - 27) * RAD, (mid + 27) * RAD); c.stroke() }
        if (live) { // arrows that run towards you
          const a = mid * RAD, speed = now_ ? 260 : 520
          for (let i = 0; i < 3; i++) {
            const p = 1 - ((t / speed + i / 3) % 1), r = 24 + p * 42
            c.save(); c.translate(RX + cos(a) * r, RY + sin(a) * r); c.rotate(a + PI / 2)
            c.globalAlpha = sin(p * PI) * 0.95; c.strokeStyle = tone; c.lineWidth = 2.6; c.lineCap = "round"; c.lineJoin = "round"
            c.beginPath(); c.moveTo(-9, -4); c.lineTo(0, 4); c.lineTo(9, -4); c.stroke(); c.restore()
          }
        }
        for (const s of spots) {
          const x = RX + cos(s.ang) * s.r, y = RY + sin(s.ang) * s.r, it = live && s.u.n === threat.n
          c.save(); c.translate(x, y); c.rotate(s.u.sh - me.sh)
          icon.car(c, 0, 0, s.u.big ? 13 : 11, s.u.big ? 21 : 17, "rgba(0,0,0,.6)")
          icon.car(c, 0, 0, s.u.big ? 11 : 9, s.u.big ? 18.5 : 14.5, it ? (flash ? INK : tone) : s.d < 12 ? RED : SOFT)
          c.restore()
        }
        icon.car(c, RX, RY, 15, 31, INK)
        c.fillStyle = DARK(0.75); c.fillRect(RX - 5, RY - 7, 10, 4); c.fillRect(RX - 5, RY + 8, 10, 3)

        // the words below it
        const py = RY + RR + 10, board = w => slab(c, RX - w / 2, py, w, BOARD, { side: 0, dark: 0.90, color: live ? tone : ICE, a: now_ ? 0.60 : 0.40 })
        if (zapping) {
          const left = max(0, (zapEnd - t) / 1000)
          board(236); sign(c, "d_emp", RX - 88, py + 27, 26, ICE)
          text(c, "NO POWER", RX - 68, py + 34, 18, INK, "left", RACE)
          digits(c, left.toFixed(1), RX + 100, py + 35, 21, INK, "right")
          bar(c, RX - 100, py + 48, 200, 6, 1 - left / zapTotal, ICE)
        } else if (t - zapOver < 1300) {
          board(236); text(c, "POWER IS BACK", RX, py + 40, 19, INK, "center", RACE)
        } else if (hooked) { // what to do now, as big as it gets, and how much the strap still has
          const left = clamp(threat.lv === undefined ? 1 : Number(threat.lv) || 0, 0, 1), w = 260, x = RX - w / 2 + 18, bw = w - 36, tip = loud(hookTip)
          board(w)
          text(c, NAMES.hooked, x, py + 20, 14, SOFT)
          if (WHEEL[threat.wheel]) text(c, WHEEL[threat.wheel], x + bw, py + 20, 14, SOFT, "right")
          const pop = 1 + 0.12 * max(0, 1 - (t - hookAt) / 160)
          c.save(); c.translate(RX, py + 45); c.scale(pop, pop); text(c, tip, 0, 0, fit(c, tip, 24, bw, RACE, 15), INK, "center", RACE); c.restore()
          bar(c, x, py + 53, bw, 5, left, left < 0.35 ? GREEN : AMBER)
        } else if (live) {
          const k = threat.k, sideName = threat.side < 0 ? " left" : threat.side > 0 ? " right" : ""
          const name = loud(k === "pit" ? "PIT" + sideName : k === "swipe" ? NAMES.swipe + sideName : NAMES[k] || "Watch out")
          board(min(300, max(210, width(c, name, 25, RACE) + 56)))
          text(c, name, RX, py + 32, fit(c, name, 25, 250, RACE), now_ ? (flash ? INK : tone) : INK, "center", RACE)
          // distance, and how fast it comes closer or what to do about it: one line in the middle
          const d = String(round((threat.d || 0) * (imperial ? 3.281 : 1))), cv = round((threat.c || 0) * (imperial ? 2.237 : 3.6)), u = imperial ? "ft" : "m"
          const fast = !HINT[k] && cv > 0 ? "+" + min(199, cv) : "", more = fast ? (imperial ? "mph" : "km/h") : HINT[k] || ""
          const w1 = Z.wide("00", 17), w2 = width(c, u, 16), w3 = fast ? Z.wide("+000", 17) : 0, w4 = more ? width(c, more, 16) : 0
          let x = RX - (w1 + 5 + w2 + (more ? 16 : 0) + w3 + (fast ? 5 : 0) + w4) / 2
          digits(c, d, x + w1, py + 52, 17, INK, "right"); text(c, u, x + w1 + 5, py + 52, 16, SOFT)
          x += w1 + 5 + w2 + 16
          if (fast) digits(c, fast, x + w3, py + 52, 17, tone, "right")
          if (more) text(c, more, x + w3 + (fast ? 5 : 0), py + 52, 16, fast ? SOFT : INK)
        }
      })

      // light at the edge of the screen: only in the moment it hits
      const hit = live && now_ && !(D && D.idle)
      lit = near(lit, hit ? (hooked ? 0.22 : 0.6 + 0.2 * sin(t / 60)) : 0, 16, dt)
      if (hit) { glow.which = threat.k === "emp" ? 2 : 0; glow.side = threat.side || 0 }
      for (const s of [-1, 0, 1]) for (let i = 0; i < 3; i++) glow[s][i].set(s === (glow.side || 0) && i === (glow.which || 0) ? lit : 0)
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The words at the top: one small quiet line. What is about to hit the car stands at the bottom, not here
    // Above them: the police want the player to stop
    // -----------------------------------------------------------------------------------------------------------------------------

    // A radar detector: a row of lights that fills the nearer it gets, the speed and what is allowed, the seconds he still has. The first light that is on goes with the beeps
    const DETH = 62
    let detY = 37, detK = 0
    const under = () => topOf() + (L.pick.shown > 0.04 ? PICKH + 4 : 0) // below the picker
    const lower = () => (L.detector.want || L.detector.shown > 0.3 ? max(under(), detY + DETH + 66) : under()) // what stands below the detector makes room, also for the marks of the circle in between
    function drawDetector(t, dt) {
      const X = car && car.detector
      L.detector.want = X && !ending && status !== "busted" ? 1 : 0
      if (!L.detector.want) return
      const y = L.pick.shown > 0.04 ? under() : max(37, roof - 18); L.detector.jy = detY = L.detector.shown < 0.05 || y >= detY ? y : near(detY, y, 12, dt)
      detK = L.detector.shown < 0.05 ? X.level : near(detK, X.level, 9, dt)
      const N = 18, on = clamp(Math.ceil(detK * N), 1, N), beat = floor(t / (1100 - 940 * detK) * 2) % 2, limit = round(X.limit / (imperial ? 1.609 : 1)), speed = shownSpeed > 0 ? shownSpeed : round(X.speed / (imperial ? 1.609 : 1)), secs = X.left === null ? null : Math.ceil(X.left)
      const hot_ = !X.calm && (detK > 0.66 || secs !== null), over = limit > 0 && speed > limit
      L.detector.draw([X.kind, X.text, X.calm, on, beat, limit, speed, secs, round(detK * 20), imperial].join("|"), c => {
        const x = 20, w = 440, E = x + w - 20, tone = i => (X.calm ? INK : i >= N * 0.66 ? RED : i >= N * 0.33 ? AMBER : INK), lamp = X.calm ? undefined : hot_ ? RED : detK > 0.33 ? AMBER : undefined
        slab(c, x, 2, w, DETH - 3, { side: 0, dark: 0.72, color: lamp, at: x + 74 + (w - 160) * detK, a: 0.10 + 0.28 * detK })
        if (X.kind === "laser") Z.icon(c, "laser", x + 34, 31, 27, hot_ ? RED : INK, 2); else icon.lights(c, x + 34, 31, 12, detK > 0.33 ? beat : undefined)
        const from = x + 62, right = secs === null ? E : E - 46, name = X.kind === "laser" ? "LASER" : "PATROL"
        const nw = text(c, name, from, 27, 15, INK, "left", RACE), sp = String(speed), lim = limit > 0 ? "/ " + limit + (imperial ? " mph" : " km/h") : imperial ? "mph" : "km/h"
        const lw = text(c, lim, right, 27, 14, SOFT, "right"), sw = digits(c, sp, right - lw - 5, 27, 18, over ? (hot_ ? RED : AMBER) : INK, "right")
        if (X.text) { const s = Z.sums(calm(X.text)), room = right - lw - sw - 22 - from - nw - 10; text(c, s, from + nw + 10, 26.5, fit(c, s, 14.5, room), SOFT) }
        const gap = (right - from - 9) / (N - 1)
        for (let i = 0; i < N; i++) {
          const lit_ = i < on, lead = i === on - 1
          c.beginPath(); c.arc(from + 4.5 + i * gap, 44, lit_ ? 4.2 : 3.2, 0, TAU); c.globalAlpha = lit_ ? (lead && !beat && !X.calm ? 0.35 : 1) : 1; c.fillStyle = lit_ ? tone(i) : LIGHT(0.16); c.fill()
        }
        c.globalAlpha = 1
        if (secs !== null) { c.fillStyle = LIGHT(0.16); c.fillRect(E - 36, 14, 1, 36); digits(c, String(secs), E - 4, 43, 28, RED, "right", RACE) }
      })
    }

    // The police want the player to stop (heat 1 and 2): what to do, what it costs and why. part = how much of it is done.
    // It asks in the middle. Whoever drives on has seen it: it moves to the side, small and quiet, and wakes up a little when he brakes after all
    let stopY = 37, stopH = 84
    const slow = { on: false, wait: 0, k: 0, v: 0, brakes: 0, awake: 0 } // k = 0 in the middle, 1 at the side
    function stopAside(S, t, dt) {
      const v = car.v !== null ? car.v : me ? me.v || 0 : 0
      if (!slow.on) Object.assign(slow, { on: true, wait: 0, k: 0, v, brakes: 0, awake: 0 })
      if (dt > 0.002) { slow.brakes = near(slow.brakes, (slow.v - v) / dt, 5, dt); slow.v = v }
      const obeys = v < 2 || slow.brakes > 1.5 || S.part > 0.02
      slow.wait = obeys ? max(0, slow.wait - dt) : slow.wait + dt
      if (S.aside || slow.wait >= 2.5 || slow.k > 0) slow.k = min(1, slow.k + dt / 0.65)
      slow.awake = near(slow.awake, slow.k >= 1 && (v < 2 || slow.brakes > 3 || S.part > 0.02) ? 1 : 0, 7, dt)
      const k = slow.k, e = k * k * k * (k * (6 * k - 15) + 10), dx = EDGE_ + ASIDE.w / 2 - wideHalf, dy = ASIDE.y + ASIDE.h / 2 - (stopY + 43), small_ = ASIDE.w / 480, a = L.stop, b = L.aside // both go the same way, one fades into the other
      a.jx = dx * e; a.jy = stopY + dy * e; a.zoom = 1 + (small_ - 1) * e; a.fade = 1 - clamp((e - 0.35) / 0.4, 0, 1)
      b.jx = -dx * (1 - e); b.jy = -dy * (1 - e); b.zoom = (1 + (1 / small_ - 1) * (1 - e)) * (1 - 0.10 * e * (1 - slow.awake)); b.fade = clamp((e - 0.25) / 0.4, 0, 1) * (1 - 0.28 * e * (1 - slow.awake))
      b.want = k > 0 ? 1 : 0; if (k > 0 && b.shown < 1 && k < 1) b.shown = 1
      if (k > 0) b.draw([S.text, S.fine, S.laws.join("|"), stopPart.toFixed(3), slow.awake > 0.5].join("/"), c => {
        const w = ASIDE.w, h = ASIDE.h, fine = S.fine > 0 ? Z.sum(S.fine) : "", right = w - 22, money = fine ? width(c, fine, 15, STRONG) + 12 : 0, title = loud(S.text)
        slab(c, 0, 0, w, h, { side: -1, dark: 0.66, color: ACCENT, at: 20, a: slow.awake > 0.5 ? 0.42 : 0.16 })
        text(c, title, 18, 25, fit(c, title, 15, right - 18 - money, RACE), INK, "left", RACE)
        if (fine) text(c, fine, right, 25, 15, SOFT, "right", STRONG)
        if (S.laws.length) { const line = S.laws[0] + (S.laws.length > 1 ? " and " + (S.laws.length - 1) + " more" : ""); text(c, line, 18, 45, fit(c, line, 14, right - 18), SOFT) }
        bar(c, 18, h - 11, right - 18, 4, stopPart, ACCENT)
      })
    }
    function drawStop(t, dt) {
      const S = car && car.stop
      L.stop.want = S && !ending && status !== "busted" ? 1 : 0
      if (!L.stop.want) { slow.on = false; L.aside.want = 0; return }
      const y = lower()
      L.stop.jy = stopY = L.stop.shown < 0.05 || y >= stopY ? y : near(stopY, y, 12, dt)
      stopPart = S.part < stopPart ? S.part : near(stopPart, S.part, 12, dt)
      stopH = S.laws.length ? 86 : 64
      stopAside(S, t, dt)
      L.stop.draw([S.text, S.fine, S.laws.join("|"), stopPart.toFixed(3)].join("/"), c => {
        const title = calm(S.text), fine = S.fine > 0 ? Z.sum(S.fine) : "", x = 20, w = 440, high = stopH - 4
        slab(c, x, 3, w, high, { side: 0, color: ACCENT, at: x + 20 + (w - 40) * stopPart, a: 0.16 + 0.24 * stopPart })
        const money = fine ? width(c, fine, 21, RACE) : 0
        text(c, loud(title), x + 20, 33, fit(c, loud(title), 20, w - 64 - money - (fine ? 44 : 0), RACE), INK, "left", RACE)
        if (fine) { text(c, fine, x + w - 20, 34, 21, INK, "right", RACE); text(c, "Fine", x + w - 28 - money, 34, 16, SOFT, "right") }
        if (S.laws.length) { // as many as fit, and how many more there are
          let n = S.laws.length, line
          do line = S.laws.slice(0, n).join(", ") + (n < S.laws.length ? " and " + (S.laws.length - n) + " more" : ""); while (width(c, line, 16) > w - 40 && --n > 0)
          if (!n) line = S.laws[0]
          text(c, line, x + 20, 57, fit(c, line, 16, w - 40), SOFT)
        }
        bar(c, x + 20, 3 + high - 17, w - 40, 6, stopPart, ACCENT) // how much of it is done
      })
    }

    const TONE = { danger: RED, bad: RED, warn: AMBER, good: GREEN, info: ICE }
    // The event he is in the middle of: one quiet line in the middle, where its offer stood. What it is about stands below it for some seconds, then only the line is left.
    // No panel that glows, nothing red: nobody has to do an event
    const ABOUT = 8000
    let eventY = 37, eventH = 0, eventW = 0, eventIs = "", eventInfo = "", infoAt = -1e9
    function drawEvent(t, dt) {
      const E = car && car.event
      L.event.want = E && !ending && status !== "busted" ? 1 : 0
      if (!L.event.want) { eventH = 0; if (L.event.shown < 0.04) eventIs = eventInfo = ""; return }
      const y = lower() + (L.stop.shown > 0.04 && slow.k < 0.4 ? stopH + 6 : 0); L.event.jy = eventY = L.event.shown < 0.05 || y >= eventY ? y : near(eventY, y, 12, dt)
      const info = E.info ? Z.sums(calm(E.info)).replace(/\.$/, "") : "", title = calm(E.title), line = E.text ? Z.sums(calm(E.text)) : ""
      if (title !== eventIs) { eventIs = title; eventW = 0; eventInfo = "" }
      if (info !== eventInfo) { eventInfo = info; infoAt = t }
      const say = info && t - infoAt < ABOUT ? info : "", left = Number.isFinite(E.left) ? max(0, E.left) : null, clock_ = left === null ? "" : floor(left / 60) + ":" + String(floor(left % 60)).padStart(2, "0"), part = Number.isFinite(E.part) ? round(clamp(E.part, 0, 1) * 150) / 150 : -1
      eventH = say ? 56 : 34
      L.event.draw([title, line, say, clock_, part, E.partName].join("|"), c => {
        let s = 15
        const w1 = width(c, title, s, STRONG), wc = clock_ ? 58 : 0, fits = () => 38 + w1 + (line ? 21 + width(c, line, s) : 0) + wc + 18
        while (fits() > 730 && s > 12) s -= 0.5
        let z = 14
        while (say && width(c, say, z) > 700 && z > 11) z -= 0.5
        const need = Math.ceil(max(fits(), say ? width(c, say, z) + 36 : 0) / 24) * 24
        if (need > eventW || need < eventW - 48) eventW = need // the numbers in it change all the time: it does not breathe with them
        const w = eventW, x = 380 - w / 2, base = 19 + s * 0.35
        rr(c, x, 2, w, eventH, 9); c.fillStyle = DARK(0.46); c.fill()
        Z.icon(c, "event", x + 21, 19, 14, SOFT, 2.6)
        text(c, title, x + 36, base, s, SOFT, "left", STRONG)
        if (line) { c.fillStyle = LIGHT(0.22); c.fillRect(x + 36 + w1 + 10, 12, 1, 14); text(c, line, x + 36 + w1 + 21, base, s, INK) }
        if (clock_) digits(c, clock_, x + w - 16, base, 15, left <= 15 ? AMBER : SOFT, "right")
        if (say) text(c, say, 380, 46, z, SOFT, "center")
        if (part >= 0) { c.fillStyle = LIGHT(0.12); c.fillRect(x + 16, eventH - 1, w - 32, 2); c.fillStyle = LIGHT(0.55); c.fillRect(x + 16, eventH - 1, (w - 32) * part, 2) }
      })
    }

    let alertY = 37
    function drawAlert(t) {
      const A = ending ? null : alerts.at(t)
      L.alert.want = A ? 1 : 0
      if (!A) return
      const y = lower() + (L.stop.shown > 0.04 && slow.k < 0.4 ? stopH + 6 : 0) + (eventH ? eventH + 8 : 0) // the picker has the place at the top: the words stand below it as long, then go back up
      L.alert.jy = alertY = L.alert.shown < 0.05 || y >= alertY ? y : near(alertY, y, 12, 0.016)
      L.alert.draw(A.id, c => {
        if (A.event) { // small and calm: its sign, what it is, and what there is to do. No lamp that lights up the panel, nothing blinks
          const name = A.title || A.text, more = A.title ? A.text : "", todo = A.sub // the line below: what he can do
          let s = 15
          const all = () => 16 + 18 + 10 + width(c, name, s, STRONG) + (more ? 21 + width(c, more, s) : 0) + 16
          while (all() > 720 && s > 12) s -= 0.5
          let z = 15
          while (todo && width(c, todo, z) + 60 > 740 && z > 11.5) z -= 0.5
          const w = max(all(), todo ? width(c, todo, z) + 60 : 0), x = 380 - w / 2, w1 = width(c, name, s, STRONG), base = 21 + s * 0.35
          rr(c, x, 4, w, todo ? 57 : 34, 10); c.fillStyle = DARK(0.62); c.fill()
          Z.icon(c, "event", x + 25, 21, 16, INK, 3.6)
          text(c, name, x + 44, base, s, INK, "left", STRONG)
          if (more) { c.fillStyle = LIGHT(0.28); c.fillRect(x + 44 + w1 + 10, 14, 1, 14); text(c, more, x + 44 + w1 + 21, base, s, todo ? INK : SOFT) }
          if (todo) text(c, todo, x + 44, 50, z, SOFT)
          return
        }
        let size = 17, w1, w2
        const measure = () => { w1 = width(c, A.text, size, STRONG); w2 = A.sub ? width(c, A.sub, size - 1) + 12 : 0; return w1 + w2 }
        while (measure() > 690 && size > 12) size--
        const w = w1 + w2, x = 380 - w / 2
        slab(c, x - 20, 3, w + 40, 36, { side: 0 }) // words only: no lamp, no colour
        text(c, A.text, x, 21 + size * 0.35, size, INK, "left", STRONG)
        if (A.sub) text(c, A.sub, x + w1 + 12, 21 + size * 0.35, size - 1, SOFT)
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // Hit by an EMP
    // -----------------------------------------------------------------------------------------------------------------------------

    function bolt(c, x, y, a, len, w) {
      let px = x, py = y
      const steps = max(4, floor(len / 16))
      c.lineWidth = w; c.beginPath(); c.moveTo(px, py)
      for (let i = 0; i < steps; i++) {
        a += (random() - 0.5) * 1.1
        px += cos(a) * (len / steps); py += sin(a) * (len / steps); c.lineTo(px, py)
        if (w > 1.2 && random() < 0.16) { c.stroke(); bolt(c, px, py, a + (random() - 0.5) * 1.8, len * 0.35, w * 0.5); c.lineWidth = w; c.beginPath(); c.moveTo(px, py) }
      }
      c.stroke()
    }
    function drawZap(t) {
      if (zapping && t >= zapEnd) { zapping = false; zapOver = t }
      const age = t - zapFrom
      const power = zapping ? max(0.36, 1 - age / 900) : 0
      zapFlash.set(zapping && age < 260 ? (1 - age / 260) * 0.85 : t - zapOver < 160 ? 0.18 * (1 - (t - zapOver) / 160) : 0)
      zapShade.set(zapping ? 0.62 + 0.38 * power - (floor(t / 47) % 5 === 0 ? 0.3 : 0) : 0)
      zapLines.set(zapping ? 0.4 + 0.6 * power : 0)
      const c = arcs.getContext("2d")
      if (zapping && t - arcAt > 58) {
        arcAt = t
        c.clearRect(0, 0, 960, 540); c.lineCap = "round"
        const n = random() < power ? 2 + floor(random() * 4 * power) : random() < 0.35 ? 1 : 0
        for (let i = 0; i < n; i++) {
          const e = floor(random() * 4), x = e === 0 ? 0 : e === 1 ? 960 : random() * 960, y = e === 2 ? 0 : e === 3 ? 540 : random() * 540
          const a = Math.atan2(270 - y, 480 - x) + (random() - 0.5) * 1.3, len = (130 + random() * 260) * (0.4 + power)
          c.strokeStyle = "rgba(214,240,255,.98)"; c.shadowColor = "#2f8cff"; c.shadowBlur = 16
          bolt(c, x, y, a, len, 2 + 1.6 * power)
        }
        if (random() < power) { // and around the car itself
          c.strokeStyle = "rgba(190,228,255,.9)"
          for (let i = 0; i < 3; i++) { const a = random() * TAU; bolt(c, 480 + cos(a) * 60, 340 + sin(a) * 34, a + (random() - 0.5) * 2, 40 + random() * 70, 1.6) }
        }
        arcs.style.display = ""; arcs.style.opacity = 1
      } else if (!zapping && arcs.style.opacity !== "0") { arcs.style.opacity = "0"; arcs.style.display = "none" }
      if (zapping && t - jitterAt > 62) { // parts jump about, wild at first, then just a little: it has to stay readable
        jitterAt = t
        for (const l of layers) {
          const hit = random() < 0.25 + 0.55 * power
          l.jx = hit ? (random() - 0.5) * (4 + 26 * max(0, power - 0.36)) : 0
          l.jy = hit ? (random() - 0.5) * (1 + 8 * max(0, power - 0.36)) : 0
          l.torn = null
          if (random() < 0.25 + 0.75 * power) {
            l.torn = []
            for (let i = 0, n = 1 + floor(random() * 5 * power); i < n; i++) l.torn.push({ y: random() * 0.94, h: 3 + random() * 20, dx: (random() - 0.5) * (6 + 60 * max(0, power - 0.3)), red: random() < 0.5 })
          }
        }
      } else if (!zapping && torn) { torn = false; for (const l of layers) { l.jx = l.jy = 0; l.torn = null } }
      if (zapping) torn = true
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // The end: busted or away
    // -----------------------------------------------------------------------------------------------------------------------------

    // The arrest opens it at once; the numbers follow when the chase is over (or after a moment, should that message stay away).
    const END = { busted: ["BUSTED", "They got you"], escaped: ["YOU GOT AWAY", "The police lost you"] }
    const STAY = 5200 // ms
    function drawCard(t) {
      const what = ending ? ending.how : status === "busted" && t - bustedAt < 6000 ? "busted" : null
      const show = END[what], age = max(0, t - cardAt), open_ = show && !resultOn && !told && t >= cardAt && t - (ending ? endAt : bustedAt) < (ending ? STAY : 5700)
      L.card.want = open_ ? 1 : 0
      const fade = open_ ? clamp(age / 260, 0, 1) : max(0, shade - 0.04)
      endShade.set(fade * (ending && ending.how === "escaped" ? 0.55 : 1)) // who got away is still driving
      shade = fade
      const turnOn = i => (what === "busted" ? fade * max(0, sin(t / 210 + i * PI)) * (0.35 + 0.65 * clamp(1.6 - age / 2200, 0, 1)) : 0) // like the lights of the cars around you
      beacon.forEach((b, i) => b.set(turnOn(i)))
      if (!show) return
      const src = ending || {}, h = D && D.heat, top = ending ? src.top || src.level : h && (h.top || h.l), down = (ending ? src.down : D && D.count && D.count.down) || 0
      const since = t - min(cardAt + 2500, ending ? max(cardAt + 350, endAt) : 1e15)
      const out = v => 1 - pow(1 - clamp(v, 0, 1), 3), ease = out(age / 420), rise = out(since / 380), count = out((since - 80) / 750)
      const time = clock(((ending ? src.t : D && D.t) || 0) * count)
      L.card.draw([what, ease.toFixed(3), rise.toFixed(3), count.toFixed(3), top, down, time, car ? keyName : ""].join(), c => {
        const mid = 500, [title, sub] = show, z = 1.06 - 0.06 * ease // it settles into place
        c.globalAlpha = ease
        const bad = what === "busted", size = bad ? 124 : 76, lamp = bad ? RED : ICE
        c.save(); c.translate(mid, 112); c.globalAlpha = ease // the word is a sign that is switched on: white, and its light falls on everything around it
        light(c, 0, -size * 0.34, 480, lamp, 0.50, 0.16); c.scale(z, z)
        Z.glow(c, lamp, 34, () => text(c, title, 0, 0, size, lamp, "center", MOVE)); Z.glow(c, lamp, 10, () => text(c, title, 0, 0, size, bad ? "#ffe9e6" : "#f1faff", "center", MOVE)); c.restore()
        ray(c, mid - 330, mid + 330, 124, mid, lamp, 0.9 * ease, 2)
        text(c, loud(sub), mid, 154, 18, SOFT, "center", STRONG)
        if (rise <= 0) return
        c.globalAlpha = rise
        const y = 236 + 8 * (1 - rise), cell = (x, value, name, col) => { digits(c, value, x, y, 36, col || INK, "center", RACE); text(c, loud(name), x, y + 27, 13, SOFT, "center", STRONG) }
        cell(mid - 200, time, "Chase time")
        cell(mid, top ? round(top * count) : "\u2013", "Highest heat", heatTone(top || 0))
        cell(mid + 200, round(down * count), down === 1 ? "Police car wrecked" : "Police cars wrecked")
        c.fillStyle = LIGHT(0.18); for (const k of [-100, 100]) c.fillRect(mid + k, y - 28, 1.5, 54)
        if (car) { // the key goes on to the page with everything on it
          const a = "Press", b = "to see the full result", wa = width(c, a, 17), wk = Z.keyWide(c, keyName, 26), x = mid - (wa + wk + width(c, b, 17) + 18) / 2
          text(c, a, x, y + 72, 17, SOFT); Z.key(c, keyName, x + wa + 9 + wk / 2, y + 66, 26); text(c, b, x + wa + wk + 18, y + 72, 17, SOFT)
        }
      })
    }

    // -----------------------------------------------------------------------------------------------------------------------------
    // Every frame
    // -----------------------------------------------------------------------------------------------------------------------------

    // Moving marks of the mode (patrol cars, rivals, an event on wheels) come as a new list each time: here each of them stays the same one
    const clockOf = Clock(), tracks = [], MOVES = { patrol: 1, race: 1, event: 1, goal: 1 }
    let pace = 1, look = null, risk = null, riskAt = -1e9, riskCop = null
    const paceNow = () => (pace > 0.8 ? 1 : pace)
    function follow(list, at, t) {
      for (const o of tracks) o.used = false
      for (const p of list) {
        if (p.x === undefined || !(MOVES[p.kind] || p.vx !== undefined)) continue
        const named = p.id !== undefined && p.id !== null
        let own = null, least = 40
        for (const o of tracks) {
          if (o.used || o.kind !== p.kind || named !== o.named) continue
          if (named) { if (o.id === p.id) { own = o; break } } else { const d = hypot(o.sx - p.x, o.sy - p.y); if (d < least) { least = d; own = o } }
        }
        if (!own) tracks.push((own = { kind: p.kind, id: p.id, named, lit: 0, show: 0 }))
        own.used = true; take(own, p, at, t, paceNow()); if (own.sx === undefined) { own.sx = p.x; own.sy = p.y }
        p.track = own
      }
      for (let i = tracks.length - 1; i >= 0; i--) if (!tracks[i].used) tracks.splice(i, 1)
    }

    function setStatus(st, t) {
      if (st === status) return
      status = st; statusAt = t
      if (st === "busted") { bustedAt = cardAt = t; told = false }
    }

    // One fault in a drawing must never stop the picture: it is told once, and the next frame starts afresh
    let faults = 0
    function frame() {
      if (dead) return
      raf = root.requestAnimationFrame(frame) // asked for first, so that whatever goes wrong below there is a next one
      try { paintAll() } catch (e) {
        if (faults++ < 3 && root.console) root.console.error("PoliceChaseHud: " + (e && e.stack || e))
        for (const l of layers) l.key = null
      }
    }
    function paintAll() {
      const t = now(), dt = clamp((t - last) / 1000, 0.001, 0.1)
      last = t
      if (ending && t - endAt > 5900 && D) { forget(); setStatus(D.idle ? "" : D.st || "pursuit", t) } // the final screen is over, the drive goes on
      const fresh = t - fedAt < 1500 || (ending && t - endAt < 5900)
      const on = allowed && fresh && (D || ending)
      if (on !== shown) { shown = !!on; if (opts.onShown) opts.onShown(shown) }
      const all = on ? 1 : 0
      if (D && me) {
        const still = D.paused
        put(me, t, dt, still)
        for (const u of cars.values()) put(u, t, dt, still)
        if (air) put(air, t, dt, still)
        if (look) put(look, t, dt, still)
        for (const o of tracks) put(o, t, dt, still)
        if (car) for (const p of car.marks) if (p.track) { p.x = p.track.sx; p.y = p.track.sy }
        findRisk(t)
      }
      findWay()
      const h = D && D.heat
      heatFill = near(heatFill, h ? h.p : 0, 6, dt); if (h && abs(heatFill - h.p) < 0.004) heatFill = h.p
      bust = near(bust, D ? D.bust || 0 : 0, 9, dt); esc = near(esc, D ? D.esc || 0 : 0, 9, dt)
      if (bust < 0.002) bust = 0
      if (esc < 0.002) esc = 0
      suspicion = near(suspicion, D && D.search ? D.search.sus || 0 : 0, 10, dt); if (suspicion < 0.004) suspicion = 0
      inside = !!D && !D.idle && !ending && (status === "searching" || status === "cooldown") && dens.some(h => h.inside && !h.gone)
      low_ = near(low_, inside ? 1 : 0, 5, dt); if (low_ < 0.004) low_ = 0
      calmFx.set(on ? low_ * 0.55 : 0)
      for (let i = dens.length - 1; i >= 0; i--) if (dens[i].gone && dens[i].show < 0.02) dens.splice(i, 1)
      const running = D && (!ending || resultOn || ending.how === "escaped")
      L.heat.want = running && !D.idle && !ending ? 1 : 0; L.map.want = running && me ? 1 : 0; L.dial.want = running ? 1 : 0
      drawZap(t); drawHeat(t); drawChase(); drawRadio(t); drawMap(t, dt); drawDial(t, dt); drawFx(t, dt); drawPowers(t); drawControls(t); drawNear(t); drawNews(t); drawCircle(t, dt); drawRadar(t, dt); drawMiddle(t); drawPick(t, dt); drawDetector(t, dt); drawStop(t, dt); drawEvent(t, dt); drawAlert(t); drawCard(t)
      let visible = 0
      for (const l of layers) { l.tear(); l.move(dt, all); visible = max(visible, l.shown) }
      if (!on) for (const m of marks.values()) m.el.style.opacity = m.style = "0"
      if (!on) { shadeFx.set(0); blueFx.set(0); fxShow(0); for (const s of [-1, 0, 1]) glow[s].forEach(g => g.set(0)); for (const p of [zapShade, zapLines, zapFlash, endShade, ...beacon]) p.set(0); arcs.style.opacity = "0"; arcs.style.display = "none" }
      if (!on && visible <= 0) { // nothing to do any more until the next message
        if (raf) root.cancelAnimationFrame(raf)
        raf = 0
        if (ending && t - endAt > 5900) clear()
        return
      }
    }
    function wake() { if (!raf && !dead) { last = now(); raf = root.requestAnimationFrame(frame) } }

    function forget() { // the chase, not the car and not the streets
      cars.clear(); air = null; ending = null; status = ""; level = 0; warn = []
      news = []; radio = null; threat = null; zapping = false; bust = esc = heatFill = suspicion = 0; lit = 0; area = null
      zapOver = zapEnd = bustedAt = cardAt = levelAt = threatAt = closeAt = -1e9
      feed.done.clear(); alerts.forget("police")
    }
    function clear() { forget(); alerts.clear(); D = null; me = null; streets = null }

    // -----------------------------------------------------------------------------------------------------------------------------
    // What comes in
    // -----------------------------------------------------------------------------------------------------------------------------

    const placed = o => !!o && Number.isFinite(o.x) && Number.isFinite(o.y)
    function feed(d) {
      if (!d || typeof d !== "object") return
      const t = now()
      if (d.on === false) { // the chase is over
        if (END[d.how]) {
          if (ending) return
          if (!(d.how === "busted" && status === "busted" && t - bustedAt < 5000)) { cardAt = t; told = false } // else it is open already and only gets its numbers
          ending = d; endAt = t; status = d.how; D = null; zapEnd = min(zapEnd, t); wake()
        }
        else if (d.how === "stopped" || !d.how) { fedAt = -1e9; D = null; ending = null; wake() }
        return
      }
      if (ending && ending.how === "busted" && d.st === "busted" && t - endAt < 5900) return // a late one
      if (ending && !d.idle) forget() // the next one has started
      else if (d.idle && !ending && D && !D.idle) forget() // over without a final screen
      fedAt = t
      D = d
      d.blocks = list(d.blocks).filter(placed)
      warn = list(d.warn).filter(w => w && w.k)
      waiting(d)
      // the same car somewhere else (put back on the road, a wreck that comes as a fresh car): it is there at once and does not slide over the map
      const jump = (o, n) => { if (o.x !== undefined && (hypot(n.x - o.x, n.y - o.y) > 40 || o.n !== n.n)) o.pt = undefined }
      const at = clockOf(d.clk, t)
      if (placed(d.me)) {
        const n = d.me; me = me || {}; jump(me, n)
        const dt = me.pt === undefined ? 0 : (at - me.pt) / 1000, vv = (n.vx || 0) ** 2 + (n.vy || 0) ** 2
        if (!d.paused && vv > 16 && dt > 0.02 && dt < 0.5) pace = near(pace, clamp(((n.x - me.px) * n.vx + (n.y - me.py) * n.vy) / vv / dt, 0, 1.3), 4, dt) // slow motion shows in the way that was driven
        if (!car || car.v === null) speedSaid(abs(n.v || 0), at, t)
        if (t - poseAt > 250 || me.pt === undefined) me.often = false, take(me, n, at, t, paceNow()) // else the pose of this very frame is known already
        const { x, y, h, vx, vy, v } = me; Object.assign(me, n); if (t - poseAt <= 250) Object.assign(me, { x, y, h, vx, vy, v })
         me.h = me.h || 0; me.v = me.v || 0
      }
      alerts.push("police", d.alert, t)
      const seen = new Set()
      for (const u of list(d.units)) {
        if (!placed(u)) continue
        const o = cars.get(u.id) || {}
        jump(o, u)
        o.big = o.see = o.fan = o.ram = undefined
        take(o, u, at, t, paceNow())
        cars.set(u.id, Object.assign(o, u)); o.h = o.h || 0; seen.add(u.id)
      }
      for (const id of [...cars.keys()]) if (!seen.has(id)) cars.delete(id)
      if (placed(d.air)) { air = air || {}; jump(air, d.air); take(air, d.air, at, t, 1); Object.assign(air, { leaving: false }, d.air); air.h = air.h || 0 } else air = null
      if (d.heat && d.heat.l) {
        if (level && d.heat.l !== level) { levelAt = t; levelUp = d.heat.l > level }
        level = d.heat.l
      }
      if (!ending) setStatus(d.idle ? "" : d.st || "pursuit", t)
      if (d.radio && (!radio || radio.id !== d.radio.id)) { radio = { id: d.radio.id, who: String(d.radio.who || "Police"), text: String(d.radio.text || "") }; radioAt = t }
      for (const n of list(d.news)) {
        if (!n) continue
        const old = news.find(o => o.id === n.id)
        const why = String(n.why || "")
        if (old) { if (old.p !== n.p) old.p = n.p } else if (!(feed.done || (feed.done = new Set())).has(n.id)) { feed.done.add(n.id); news.push({ id: n.id, why: why.charAt(0).toUpperCase() + why.slice(1), p: n.p, at: t }) }
      }
      if (d.zap && d.zap.left > 0) {
        zapTotal = d.zap.total || 2; zapEnd = t + d.zap.left * 1000
        if (!zapping) { zapping = true; zapFrom = t - max(0, zapTotal - d.zap.left) * 1000 }
        if (d.paused) zapFrom = t - max(0, zapTotal - d.zap.left) * 1000
      } else if (zapping) { zapping = false; zapOver = t }
      wake()
    }
    feed.done = new Set()

    // Where the car is and where it and the camera look, with every frame of the game: [clock, x, y, heading, camera, vx, vy]. With 15 messages a second the
    // heading had to be guessed for 70 ms and more, so the map and the circle came after the car in every bend. The big message only says the rest now
    let poseAt = -1e9
    function pose(p) {
      if (!Array.isArray(p) || !me || !D || !Number.isFinite(p[1]) || !Number.isFinite(p[2]) || !Number.isFinite(p[3])) return
      const t = now(), at = clockOf(p[0], t), n = { x: p[1], y: p[2], h: p[3], vx: Number(p[5]) || 0, vy: Number(p[6]) || 0 }
      n.v = hypot(n.vx, n.vy)
      if (me.pt !== undefined && hypot(n.x - me.x, n.y - me.y) > 40) me.pt = undefined
      if (me.pt === undefined || at > me.pt + 1) { take(me, n, at, t, paceNow()); Object.assign(me, n) }
      if (Number.isFinite(p[4])) { look = look || {}; if (look.pt === undefined || at > look.pt + 1) take(look, { x: 0, y: 0, h: p[4] }, at, t, 1) } else look = null
      poseAt = t; me.often = true; if (look) look.often = true
    }

    function findDens(list) { // a hideout stays the same one from message to message, so it can come and go softly
      for (const h of dens) h.gone = true
      for (const p of list) if (p.kind === "hideout" && p.x !== undefined) {
        let h = dens.find(o => hypot(o.x - p.x, o.y - p.y) < 30)
        if (!h) dens.push((h = { x: p.x, y: p.y, show: 0, lit: 0, sx: 0, sy: 0, far: 0 }))
        h.r = Number(p.r) > 0 ? Number(p.r) : 25; h.inside = !!p.inside; h.gone = false
      }
    }
    // what Beam for Speed says about the car, its places and its news
    let oldNote = null
    function carFeed(d) {
      if (!d || typeof d !== "object") return
      const had = !!car
      if (d.on) Z.unit(d.unit || "$") // dollars or points, for all sums on the page
      car = d.on ? carState(d) : null
      findDens(car ? car.marks : [])
      if (!car) { look = risk = riskCop = null; tracks.length = 0; lawN = null; alerts.forget("car"); oldNote = null; guide = null; guideTold = false; routeN = powersN = null; pickOpen = false; before.clear(); return }
      const at = clockOf(d.clk, now())
      follow(car.marks, at, now())
      if (car.v !== null) speedSaid(car.v, at, now())
      if (now() - poseAt < 250) { /* the camera comes with every frame */ } else if (car.look === null) look = null; else take(look = look || {}, { x: 0, y: 0, h: car.look }, at, now(), 1)
      if (car.risk) { risk = car.risk; riskAt = now() }
      if (d.fx !== undefined) setFx(d.fx)
      if (car.key) keyName = car.key
      const R = car.route
      if (d.guide !== undefined) { guide = d.guide ? String(d.guide) : null; guideTold = true } // else what was picked last
      else if (R && !guideTold) guide = R.now.kind === "off" ? null : R.now.kind
      if (!R) routeN = null
      else if (R.n !== routeN) { // a tap: on the screen now, not with the next frame and not after what the alerts still have to say
        const t = now(), first = routeN === null
        routeN = R.n; routeLeft = R.left
        if (d.alert && d.alert.n !== undefined && d.alert.tone !== "danger" && d.alert.tone !== "bad") alerts.skip("car", d.alert.n) // the picker says it already
        openPick("route", t, first)
      }
      const n = car.powersN
      if (n !== null) { // the first number only says where the counting starts, unless it is the very first press
        if (car.powers.length && (powersN === null ? had && n === 1 : n > powersN)) openPick("power", now())
        powersN = n
      }
      const law = d.law
      if (!law && lawN === null) lawN = 0 // from now on every law is news; one that is there in the very first message is not
      if (law && typeof law === "object" && law.text && law.n !== undefined && law.n !== lawN) {
        if (had && lawN !== null) {
          const words = String(law.text), t = now()
          // seen or called in: one quiet line at the top, that is how a chase begins. Not seen: only a dim line where the reasons for the heat stand. In a chase they know anyway
          if (car.stop || D && !D.idle && !(D.t < 4)) { /* it is on the plate, or part of the result */ }
          else if (law.by === "police" || law.by === "witness") alerts.push("law", { n: law.n, text: words, sub: law.by === "police" ? "Police saw it" : "Somebody called it in", tone: law.by === "police" ? "bad" : "warn" }, t)
          else news.push({ id: "law" + law.n, why: words.charAt(0).toUpperCase() + words.slice(1), p: null, at: t })
        }
        lawN = law.n
      }
      if (!had) { nitro = car.nitro.left; full = car.fuel.left; if (d.noteId !== undefined && !d.note) oldNote = d.noteId }
      if (d.news && typeof d.news === "object" && d.news.kind === "event") alerts.push("event", d.news, now())
      if (d.passed || car.event) alerts.drop(now(), !!car.event)
      if (d.alert && car.event && typeof d.alert.text === "string" && String(car.event.text || "").startsWith(d.alert.text)) alerts.skip("car", d.alert.n) // it stands in the line of the event already
      else if (d.alert) alerts.push("car", d.alert, now())
      else if (d.note && d.noteId !== undefined && d.noteId !== oldNote) { oldNote = d.noteId; alerts.push("car", { n: "note" + d.noteId, text: d.note }, now()) } // the old way
    }

    // An interceptor that waits is no roadblock. When the message calls it one (k "block") but its own warning says better, the warning is right, and it stays so for this chase
    let posts = []
    function waiting(d) {
      if (d.idle || !placed(d.me)) { posts = []; return }
      const far = b => hypot(b.x - d.me.x, b.y - d.me.y), known = b => posts.some(p => hypot(p.x - b.x, p.y - b.y) < 8)
      for (const w of warn) if (w.k === "chaser") { let best = null, off = 25; for (const b of d.blocks) if (b.k === "block" && abs(far(b) - w.d) < off) { best = b; off = abs(far(b) - w.d) } if (best && !known(best)) posts.push({ x: best.x, y: best.y }) }
      for (const b of d.blocks) if (b.k === "block" && known(b)) b.k = "chaser"
      if (warn.some(w => w.k === "block")) { const c = d.blocks.filter(b => b.k === "chaser"); if (c.length) warn = warn.filter(w => w.k !== "block" || !c.some(b => abs(far(b) - w.d) < 12)) } // and not both signs for one place
    }

    function setFx(v) { fxPower = v === false ? 0 : v === true ? 1 : clamp(Number(v) || 0, 0, 1) }

    function roads(flat) {
      flat = list(flat)
      if (!flat.length || !root.Path2D) return
      const p = [new Path2D(), new Path2D(), new Path2D()]
      for (let i = 0; i + 4 < flat.length; i += 5) { const to = p[flat[i + 4]] || p[1]; to.moveTo(flat[i], flat[i + 1]); to.lineTo(flat[i + 2], flat[i + 3]) }
      streets = p; streetsN = flat.length / 5
    }

    function streams(s) {
      if (!s) return
      const i = s.engineInfo, e = s.electrics
      if (i) {
        engine.max = Number(i[1]) || 0; engine.rpm = max(0, Number(i[4]) || 0)
        const g = i[5]
        if (i[13] === "manual" || typeof g === "number") engine.gear = g == 0 ? "N" : g == -1 ? "R" : g < -1 ? "R" + -g : String(g)
        else if (typeof g === "string" && g) engine.gear = g
      }
      if (e) {
        electrics = e
        if (Number.isFinite(e.airspeed)) { engine.speed = abs(e.airspeed); engine.at = now() } // over ground, whatever the wheels do
        if (e.gear !== undefined && e.gear !== null && (!i || i[13] !== "manual")) engine.gear = String(e.gear)
      }
    }

    resize()
    return {
      feed, pose, roads, streams, car: carFeed, fx: setFx,
      result(yes) { resultOn = !!yes; if (yes) told = true },
      units(system) { imperial = system === "imperial"; shownSpeed = -9 },
      allow(yes) { allowed = yes !== false; wake() },
      reset: clear, resize,
      info: () => ({ shown, faults, sheets: sheet.n, onMap: car ? car.marks.filter(p => p.mx !== undefined).map(p => ({ kind: p.kind, x: p.mx, y: p.my })) : [], // on the map: from its middle, in points
        pose: me && me.sx !== undefined ? { x: me.sx, y: me.sy, h: me.sh, look: look ? look.sh : null } : null, streets: streetsN, status, cars: cars.size, ending: ending ? ending.how : null, idle: !!(D && D.idle), fx: { level: fxLevel, blue: fxBlue }, route: pickOpen && picker === "route" ? { n: routeN, now: car.route.now, next: car.route.next, opacity: L.pick.shown } : null,
        power: pickOpen && picker === "power" ? { ...car.powers.find(p => p.pick), opacity: L.pick.shown } : null,
        // where things are, in points: from the side and from the bottom to the middle, and how far they reach
        dial: { side: EDGE_ - 2 + 336 - TX, bottom: EDGE_ - 2 + 304 - TY, r: TR, reach: TR }, map: { side: EDGE_ - 15 + MX, bottom: EDGE_ - 2 + 358 - MY, r: MR },
        top: { heat: L.heat.want ? [HEATTOP, heatEnd] : null, chase: L.chase.want ? [CHASETOP, chaseEnd] : null, pick: L.pick.shown > 0.05 ? [L.pick.jy + 3, L.pick.jy + PICKH - 3] : null, detector: L.detector.shown > 0.05 ? [L.detector.jy + 2, L.detector.jy + DETH - 1] : null, stop: L.stop.shown * L.stop.fade > 0.05 ? [L.stop.jy + 3, L.stop.jy + stopH - 1] : null, event: L.event.shown > 0.05 ? [L.event.jy + 2, L.event.jy + 2 + eventH] : null, alert: L.alert.shown > 0.05 ? [L.alert.jy + 3, L.alert.jy + 39] : null }, aside: L.aside.shown > 0.05 ? { k: slow.k, awake: slow.awake, opacity: L.aside.shown * L.aside.fade } : null, tip: hookTip, alert: L.alert.want ? alerts.at(now()).text : null, marks: [...marks.values()].map(m => ({ key: m.key, type: m.type, at: m.at, alpha: m.alpha, lead: !!m.lead })) }),
      destroy() { dead = true; if (raf) root.cancelAnimationFrame(raf); root.removeEventListener("resize", resize); if (shown && opts.onShown) opts.onShown(false); box.remove() },
    }
  }

  root.PoliceChaseHud = { create, Clock, take, put, bearing, spread, merge, Alerts, carState, places, showing, sign, SIGN }
})(typeof window !== "undefined" ? window : globalThis)
