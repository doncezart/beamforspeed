// The title screen of Beam for Speed. Plain DOM and no game calls: what it needs is handed in, so it can be opened in any browser
// (dev_tests/menu_preview.html). Screen.vue puts it into the game.
//
// window.BeamForSpeedMenu.create(host, {freeplay(choice), play(slot, map, car), newGame(slot, map, car, sure), remove(slot), cars(from), close(), typing(yes), sound(name)})
//   freeplay, play and newGame return a promise of {ok, text, ask, needMap, wait}. wait: not now, ask again in a moment. choice = {map, model, config, rules}
//   remove: {ok, text, slots, last}. cars: {ready, part, models, next, text}, all cars in portions, see beamforspeed/career.lua
//   The returned object: setState(s), nav(command), blur(), destroy(). commands: up down left right ok back
//
// The pages: home > play (three modes) > free (map, car, rules, start) > maps, garage > garage of one car
//                                     > slots (career: three saves) > maps > cars (the first car)
//
// How it looks: dev_tests/DESIGN.md. Every page has the same skeleton: title at 64, what it is about from 176 on, the keys at the bottom left. Cards stand
// in three, two or four columns of the same field, so going from page to page only the content changes. Sizes are points, --u says how big one is.
//
// How it moves: a press changes everything at once, the picture only follows. Every page is built once and kept while others lie on it. Where its
// buttons are is measured once too, so a press never asks the browser for the layout. Only transform and opacity are animated, never anything else.
// The browser of the game draws without the graphics card: every picture in which something big fades, turns or has a filter costs the processor 20 ms and more.
// So large things change at once, only small ones move, and a page that is left is gone in the same picture. dev_tests/hud_perf.mjs with MENU= measures it.
;(() => {
  "use strict"

  const LOOK = window.BeamForSpeedStyle, { u, svg } = LOOK // colours, type, shapes and icons: none of its own here
  const CSS = `
.bfsm { position: absolute; inset: 0; overflow: hidden; background: var(--page); outline: none; contain: strict; transition: opacity .15s ease-out; }
.bfsm.away { opacity: 0; }
.bfsm h2, .bfsm h3, .bfsm p { margin: 0; font-weight: 400; }
.bfsm button { color: inherit; font: inherit; background: none; border: 0; padding: 0; margin: 0; text-align: left; cursor: pointer; outline: none; display: block; }
.bfsm-bg, .bfsm-bg i, .bfsm-shade, .bfsm-shade::after { position: absolute; inset: 0; }
.bfsm-fade i { position: absolute; inset: 0; background: center / cover no-repeat; opacity: 0; transition: opacity .22s ease-out; }
.bfsm-fade i.on { opacity: 1; }
.bfsm-shade { background: radial-gradient(ellipse 62% 78% at 58% 52%, rgba(8,10,13,.10), rgba(8,10,13,.62) 70%, rgba(8,10,13,.86) 100%), linear-gradient(90deg, rgba(8,10,13,.66), rgba(8,10,13,0) 46%); } /* the middle stays open: it is far away, the edges are close and dark */
.bfsm-shade::after { content: ""; opacity: 0; background: radial-gradient(ellipse 60% 70% at 50% 46%, rgba(8,10,13,.52), rgba(8,10,13,.86) 100%); }
.bfsm.deep .bfsm-shade::after { opacity: 1; }

.bfsm main { position: absolute; inset: 0; transition: opacity var(--move) ease-out; }
/* depth is given by the box right around the tilted parts, never by preserve-3d: in one shared space a part that leans away lies behind the page and the mouse cannot reach it */
.bfsm-page { perspective: ${u(1700)}; perspective-origin: 50% 46%; position: absolute; inset: 0; padding: ${u(64)} var(--side) 0; }
.bfsm-page.out { pointer-events: none; }
.bfsm-page > * { max-width: ${u(2432)}; }
.bfsm-page > .bf-logo { font-size: var(--t-huge); margin-left: ${u(-6)}; }
.bfsm-head { height: ${u(112)}; }
.bfsm-head .bf-title { display: flex; align-items: center; gap: ${u(12)}; }
.bfsm-go { position: relative; }

.bfsm-rows { position: relative; }
.bfsm-cur { position: absolute; left: 0; top: 0; pointer-events: none; background: var(--lit); box-shadow: var(--lit-edge); border-radius: var(--r-control); transition: transform var(--move) var(--ease); }
.bfsm .bfsm-row { width: 100%; height: ${u(52)}; margin-bottom: ${u(8)}; padding: 0 ${u(18)}; display: flex; align-items: center; justify-content: space-between; gap: ${u(16)}; border-radius: var(--r-control); }
.bfsm-row > span { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; padding: .1em 0; }
.bfsm .bfsm-row { color: var(--soft); } .bfsm .bfsm-row.on { color: var(--ink); }
.bfsm-list { width: ${u(440)}; margin-top: ${u(64)}; transform: rotateY(12deg); transform-origin: 0 50%; }
.bfsm .bfsm-list .bfsm-row { height: ${u(66)}; padding: 0 ${u(26)}; font-family: var(--race); text-transform: uppercase; font-size: ${u(22)}; }

.bfsm-cards { position: relative; display: grid; gap: ${u(24)}; grid-template-columns: repeat(3, 1fr); }
.bfsm .bfsm-card { width: 100%; border-radius: var(--r-panel); }
.bfsm-card > .in { height: 100%; display: flex; flex-direction: column; overflow: hidden; border-radius: inherit; background: rgba(12,14,18,.86); }
.bfsm-card > .in::after, .bfsm-cell > .in::after { content: ""; position: absolute; inset: 0; border-radius: inherit; background: rgba(8,10,13,.28); }
.bfsm-card.on > .in::after, .bfsm-cell.on > .in::after { display: none; }
.bfsm-card::after, .bfsm-cell::after { content: ""; position: absolute; inset: 0; border-radius: inherit; background: radial-gradient(ellipse 80% 46% at 50% 104%, rgba(255,122,47,.62), rgba(255,122,47,.18) 50%, rgba(255,122,47,0) 100%); box-shadow: inset 0 ${u(-3)} 0 0 var(--accent), 0 ${u(18)} ${u(80)} rgba(255,122,47,.30); display: none; pointer-events: none; }
.bfsm-card.on::after, .bfsm-cell.on::after { display: block; }
.bfsm-card section { flex: 1; display: flex; flex-direction: column; padding: ${u(24)}; }
.bfsm-card h3, .bfsm-show h3 { font-family: var(--race); text-transform: uppercase; font-size: ${u(21)}; line-height: 1.4; }
.bfsm-card p, .bfsm-show p { color: var(--soft); margin-top: ${u(4)}; }
.bfsm-cut { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.bfsm-pic { position: relative; flex: none; background: var(--raised) center / cover no-repeat; display: grid; place-items: center; color: var(--faint); }
.bfsm-pic > .bf-icon { font-size: ${u(40)}; }

.bfsm .bfsm-mode { height: ${u(712)}; }
.bfsm-mode .bfss { height: ${u(592)}; flex: none; }
.bfsm-mode h3 { display: flex; align-items: center; justify-content: space-between; }
.bfsm-mode.no .bfss { opacity: .6; }

.bfsm-setup { grid-template-columns: 1fr 1fr; }
/* three cards of the same kind stand in a half circle around you: the ones at the sides turn to the middle, and the middle is further away. Pages with parts of different kinds are straight */
.bfsm-cards { perspective: ${u(1700)}; perspective-origin: 50% 46%; }
.bfsm-cards:not(.bfsm-setup) > :first-child { transform: rotateY(9deg); transform-origin: 0 50%; }
.bfsm-cards:not(.bfsm-setup) > :last-child { transform: rotateY(-9deg); transform-origin: 100% 50%; }
.bfsm-cards:not(.bfsm-setup) > :not(:first-child):not(:last-child) { transform: translateZ(${u(-88)}); }
.bfsm .bfsm-pickcard { height: ${u(616)}; }
.bfsm-pickcard .bfsm-pic { height: ${u(496)}; }
.bfsm-pickcard section { flex-direction: row; align-items: center; justify-content: space-between; gap: ${u(24)}; height: ${u(120)}; }
.bfsm-pickcard section > div { min-width: 0; }
.bfsm-pickcard em { font-style: normal; flex: none; display: flex; align-items: center; gap: ${u(8)}; color: var(--soft); }
.bfsm-rules { display: flex; align-items: center; gap: ${u(24)}; margin-top: ${u(8)}; }
.bfsm-rules > p { color: var(--soft); flex: 1; }
.bfsm-seg { display: flex; gap: ${u(4)}; padding: ${u(4)}; height: ${u(52)}; border-radius: var(--r-control); background: rgba(8,10,13,.66); }
.bfsm .bfsm-seg > .bfsm-go { height: 100%; padding: 0 ${u(24)}; border-radius: var(--r-small); color: var(--soft); white-space: nowrap; }
.bfsm .bfsm-seg > .yes { background: rgba(244,246,248,.12); color: var(--ink); }
.bfsm-seg > .yes::before { content: ""; position: absolute; left: ${u(10)}; top: 50%; width: ${u(6)}; height: ${u(6)}; margin-top: ${u(-3)}; border-radius: 50%; background: var(--accent); box-shadow: 0 0 ${u(12)} ${u(2)} rgba(255,122,47,.7); }
.bfsm .bfsm-seg > .on { background: var(--lit); box-shadow: var(--lit-edge); color: var(--ink); }
.bfsm-rules .bfsm-seg, .bfsm .bfsm-begin { height: ${u(64)}; }
.bfsm-rules .bfsm-seg > .bfsm-go { width: ${u(168)}; text-align: center; }
.bfsm .bfsm-begin { margin-top: ${u(8)}; width: 100%; text-align: center; font-size: var(--t-lead); }

.bfsm-slots .bfsm-card { height: ${u(560)}; }
.bfsm-slots .bfsm-pic { height: ${u(327)}; }
.bfsm-slots .bf-cash { font-size: var(--t-big); line-height: 1; margin-top: auto; }
.bfsm-card .warn { color: var(--caution); }
.bfsm-minis { display: flex; gap: ${u(8)}; margin-top: ${u(16)}; }
.bfsm .bfsm-minis > .bf-btn { flex: 1; padding: 0; }
.bfsm-empty { height: 100%; display: grid; place-items: center; align-content: center; gap: ${u(16)}; font-size: var(--t-lead); }
.bfsm-empty .bf-icon { font-size: ${u(38)}; }

.bfsm-page > .bfsm-deck { position: absolute; inset: 0; max-width: none; }
.bfsm-bars { margin-top: auto; display: grid; grid-template-columns: auto 1fr; gap: ${u(16)} ${u(20)}; align-items: center; font-size: var(--t-small); color: var(--soft); }

.bfsm-choose { display: grid; grid-template-columns: repeat(3, 1fr); gap: ${u(24)}; }
.bfsm-maps { position: relative; height: ${u(712)}; overflow: hidden; }
.bfsm-roll { transition: transform var(--move) var(--ease); will-change: transform; }
.bfsm-maps .bfsm-roll { width: calc(100% - ${u(20)}); }
.bfsm-thumb { position: absolute; right: 0; top: 0; width: ${u(4)}; height: 100%; border-radius: ${u(2)}; background: var(--ghost); overflow: hidden; }
.bfsm-thumb i { position: absolute; left: 0; top: 0; width: 100%; border-radius: ${u(2)}; background: var(--soft); transition: transform var(--move) var(--ease); }
.bfsm-show { grid-column: 2 / 4; height: ${u(712)}; border-radius: var(--r-panel); overflow: hidden; background: rgba(12,14,18,.86); }
.bfsm-show .bfsm-pic { height: ${u(592)}; }
.bfsm-cap { padding: ${u(24)}; contain: strict; height: ${u(120)}; }

.bfsm-find { position: relative; display: grid; grid-template-columns: repeat(3, 1fr); gap: ${u(24)}; margin-bottom: ${u(16)}; }
.bfsm-find .bfsm-seg { justify-self: start; grid-column: 2 / 4; }
.bfsm-search { height: ${u(52)}; padding: 0 ${u(18)}; display: flex; align-items: center; gap: ${u(12)}; border-radius: var(--r-control); background: rgba(8,10,13,.66); cursor: text; }
.bfsm-search.on { background: var(--lit); box-shadow: var(--lit-edge); }
.bfsm-search input { font: inherit; flex: 1; min-width: 0; border: 0; outline: 0; padding: 0; background: none; color: inherit; user-select: text; -webkit-user-select: text; }
.bfsm-search input::placeholder { color: inherit; opacity: .62; }
.bfsm-page > .bfsm-grid { position: relative; margin-left: ${u(-8)}; width: calc(100% + ${u(36)}); max-width: ${u(2468)}; overflow: hidden; }
.bfsm-grid .bfsm-thumb { top: ${u(8)}; height: calc(100% - ${u(16)}); }
.bfsm .bfsm-cell { position: absolute; height: ${u(225)}; border-radius: var(--r-control); }
.bfsm-cell > .in { height: 100%; overflow: hidden; border-radius: inherit; background: rgba(12,14,18,.86); }
.bfsm-cell .bfsm-pic { height: ${u(157)}; }
.bfsm-cell section { padding: ${u(9)} ${u(14)} 0; }
.bfsm-cell h3 { font-family: var(--strong); font-size: var(--t-body); line-height: 1.3; }
.bfsm-cell p { font-size: var(--t-small); line-height: 1.3; color: var(--soft); }
.bfsm-none { position: absolute; left: ${u(8)}; top: ${u(24)}; font-size: var(--t-lead); }
.bfsm-grid .bf-bar { position: absolute; left: ${u(8)}; top: ${u(76)}; width: ${u(420)}; }
.bfsm-grid .bf-bar > i { inset: 0; background: var(--accent); transform-origin: 0 0; transform: scaleX(0); transition: transform .2s ease-out; }

.bfsm-help { display: grid; grid-template-columns: repeat(3, 1fr); gap: ${u(24)}; }
.bfsm-help > div > div { display: grid; grid-template-columns: ${u(56)} 1fr; gap: ${u(16)}; margin-top: ${u(32)}; }
.bfsm-help .bf-group { padding-bottom: ${u(16)}; box-shadow: inset 0 -1px 0 var(--line-high); }
.bfsm-help .bf-key { height: ${u(36)}; min-width: ${u(36)}; font-size: var(--t-body); justify-self: start; }
.bfsm-help .bf-icon { font-size: ${u(28)}; margin: ${u(1)} 0 0 ${u(1)}; }
.bfsm-help h3 { font-family: var(--strong); font-size: var(--t-lead); line-height: ${u(36)}; }
.bfsm-help p { color: var(--soft); margin-top: ${u(4)}; }

.bfsm-ask { position: absolute; inset: 0; background: rgba(8,10,13,.72); display: grid; place-items: center; }
.bfsm-ask section { width: ${u(600)}; }
.bfsm-ask p { color: var(--soft); margin: ${u(12)} 0 ${u(32)}; }
.bfsm-ask nav { position: relative; display: grid; grid-template-columns: 1fr 1fr; gap: ${u(12)}; }

.bfsm-foot { position: absolute; left: var(--side); bottom: ${u(48)}; transition: opacity .15s ease-out; }
.bfsm-foot .none { display: none; }
.bfsm-note { position: absolute; right: var(--side); top: ${u(64)}; max-width: ${u(720)}; display: flex; align-items: center; gap: ${u(12)}; padding: ${u(14)} ${u(20)}; background: radial-gradient(ellipse 60% 160% at 6% 50%, rgba(255,69,58,.42), rgba(255,69,58,0) 100%), rgba(8,10,13,.92); border-radius: var(--r-control); }
.bfsm-note .bf-icon { color: var(--danger); }
.bfsm-wait { position: absolute; left: var(--side); bottom: ${u(48)}; height: ${u(25)}; display: flex; align-items: center; gap: ${u(12)}; opacity: 0; transition: opacity .2s ease-out; }
.bfsm-wait i { width: ${u(20)}; height: ${u(20)}; border-radius: 50%; border: ${u(3)} solid var(--ghost); border-top-color: var(--accent); }
.bfsm-wait.yes i, .bfsm.busy .bfsm-wait i { animation: bfsmTurn .9s linear infinite; }
@keyframes bfsmTurn { to { transform: rotate(1turn); } }
.bfsm.busy { pointer-events: none; }
.bfsm.busy main { opacity: .35; }
.bfsm.busy .bfsm-wait, .bfsm-wait.yes { opacity: 1; }
.bfsm.busy .bfsm-foot { opacity: 0; }
.bfsm.still, .bfsm.still *, .bfsm.still *::after { transition-duration: 1ms !important; } .bfsm.still .bfsm-wait i { animation: none; }
`

  const esc = v => String(v == null ? "" : v).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`)
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : []) // an empty Lua table arrives as {}
  const dollars = v => "$" + Math.floor(Number(v) || 0).toLocaleString("en-US")
  const url = p => (p ? `url("${encodeURI(p).replace(/"/g, "%22")}")` : "")
  const pic = (p, sign) => `<div class="bfsm-pic" ${p ? `style='background-image:${url(p).replace(/'/g, "%27")}'` : ""}>${p ? "" : svg(sign)}</div>` // without a picture its sign stands there
  const row = (what, name, side, value) => `<button class="bfsm-go bfsm-row" data-do="${what}" ${value === undefined ? "" : `data-v="${esc(value)}"`}><span>${esc(name)}</span>${side ? `<small class="bf-tag">${esc(side)}</small>` : ""}</button>`
  const CUR = `<i class="bfsm-cur"></i>`
  const button = (what, name, n, more = "") => `<button class="bfsm-go bf-btn ${more}" data-do="${what}" ${n === undefined ? "" : `data-v="${n}"`}>${name}</button>`
  const head = (title, text, tag) => `<div class="bfsm-head"><h2 class="bf-title">${title}${tag ? `<span class="bf-tag">${tag}</span>` : ""}</h2>${text === undefined ? "" : `<p class="bf-sub" data-say>${text}</p>`}</div>`
  const mark = (el, yes) => { el.classList.toggle("on", yes); el.classList.toggle("at", yes) } // "at" is the word of the style file for a selected button
  const SCENES = window.BeamForSpeedScenes || { css: "" } // a missing picture is no reason to stop
  const MODES = [
    { id: "freeplay", name: "Freeplay", art: "freeplay", text: "Any car, any map. Drive for points." },
    { id: "career", name: "Career", art: "career", tag: "Beta", text: "Start with a cheap car. Earn money and build it up." },
    { id: "rts", name: "Police RTS", art: "rts", tag: "Not available yet", no: true, text: "Command the police from above." },
  ]
  const RULES = [
    { id: "arcade", name: "Arcade", text: "Everything is allowed: reset, teleport, take cars from the traffic." },
    { id: "realistic", name: "Realistic", text: "No resets, no teleports, no taking cars. If your car is broken, call the mechanic." },
  ]
  const CHIPS = [["all", "All"], ["car", "Cars"], ["truck", "Trucks"], ["race", "Race"], ["police", "Police"], ["mod", "Mods"], ["own", "Yours"]]
  // does this car (m) or its version (c) belong to what is picked above the list?
  const fits = (chip, m, c) => chip === "all" || (chip === "car" ? m.t !== "Truck" : chip === "truck" ? m.t === "Truck" : chip === "own" ? !!c.own : chip === "mod" ? !!(m.mod || c.mod) : c.tag === chip)
  const LEAST = 278, GAP = 24, CELL_H = 249, RIM = 8, SIDE = 28, UNDER = 105, PITCH = 60 // the list of cars: how narrow a tile may get, the space between, a row; the edge for the ring, for the bar at the right, the room for the keys. PITCH: a row in the list of maps

  function create(host, api) {
    const root = document.createElement("div")
    root.className = "bfsm bf"
    root.tabIndex = 0
    root.innerHTML = `<style>${LOOK.CSS}${CSS}${SCENES.css}</style><div class="bfsm-bg bfsm-fade"><i></i><i></i></div><div class="bfsm-shade"></div><main></main>
      <div class="bfsm-foot bf-keys"><span class="none"><kbd class="bf-key">Enter</kbd>Choose</span><span class="none"><kbd class="bf-key">Esc</kbd><b style="font-weight:400"></b></span></div><div class="bfsm-wait"><i></i>Loading</div>`
    host.appendChild(root)
    const main = root.querySelector("main"), waitEl = root.querySelector(".bfsm-wait"), [canChoose, canLeave] = root.querySelectorAll(".bfsm-foot span"), leaveText = canLeave.querySelector("b")
    const calm = window.matchMedia ? window.matchMedia("(prefers-reduced-motion: reduce)") : { matches: false }

    let state = null, busy = false, dead = false, leaving = 0, noteTimer = 0, noteEl = null, slow = 0
    let where = []                       // the pages that lie on top of each other: back takes the last one away. Each keeps its element
    let box = null                       // a question over the page; it has buttons like a page
    const chosen = {}                    // for a new game or a save without a map: {slot, map, sure}
    let free = {}                        // what freeplay starts with: {map, model, config, car, version, carPicture, rules}
    let fleet = null, fleetPart = 0, fleetTask = null, fleetBad = false // all cars, read when somebody first wants to see them

    const top = () => where[where.length - 1]
    const slot = n => list(state && state.slots).find(s => s.n === n)
    const played = s => s && s.money != null
    const sound = name => { try { api.sound && api.sound(name) } catch (e) { /* a missing sound is no reason to stop */ } }

    // ---- moving
    const EASE = "cubic-bezier(.2,.8,.2,1)"
    let unit = 1 // how many px a point is
    function current(el, other) { // where it is right now, when it is still on its way: the next move starts there
      const on = el.getAnimations()
      if (!on.length) return other
      const s = getComputedStyle(el), at = { opacity: s.opacity, transform: s.transform }
      for (const a of on) a.cancel()
      return at
    }
    function enter(el, x, y, ms = 160) { // it is there at once, faint, and comes the last bit
      const from = current(el, { opacity: 0.12, transform: `translate(${x * unit}px, ${y * unit}px)` })
      if (!calm.matches) el.animate([from, { opacity: 1, transform: "none" }], { duration: ms, easing: EASE })
    }
    function leave(el, x, y, ms = 130) {
      const from = current(el, { opacity: 1, transform: "none" })
      if (calm.matches) return el.remove()
      el.animate([from, { opacity: 0, transform: `translate(${x * unit}px, ${y * unit}px)` }], { duration: ms, easing: "ease-out", fill: "forwards" }).onfinish = () => el.remove()
    }

    // two layers, one fades into the other. While somebody runs through a list only the last picture is loaded
    function fader(layers) {
      let wanted = null, layer = 0, timer = 0
      const show = (path, soon) => {
        path = path || null
        if (path === wanted) return
        wanted = path
        clearTimeout(timer)
        timer = setTimeout(async () => {
          const image = new Image()
          if (path) { image.src = encodeURI(path); try { await image.decode() } catch (e) { path = null } }
          if (dead || wanted !== path && path) return
          layer = 1 - layer
          layers[layer].style.backgroundImage = url(path)
          layers[layer].classList.toggle("on", !!path)
          layers[1 - layer].classList.remove("on")
        }, soon ? 0 : 110)
      }
      show.empty = () => !wanted
      return show
    }
    const background = fader(root.querySelectorAll(".bfsm-bg i"))
    const homePicture = () => { if (SCENES.title) return SCENES.title; const now = state.mode !== "career" && list(state.maps).find(m => m.name === free.map && m.picture) ? null : slot(state.last), mine = !now && list(state.maps).find(m => m.name === free.map); if (mine && mine.picture) return mine.picture; return now && now.mapPicture || (list(state.maps).find(m => m.picture) || {}).picture }

    const PAGES = {
      home() {
        return { html: `<div class="bf-logo"><b>Beam for</b><strong>Speed</strong></div><div class="bfsm-rows bfsm-list" data-box>${CUR}
          ${row("modes", "Play")}${row("help", "How to play")}${row("close", "Main menu")}</div>` }
      },
      play() {
        return { deep: true, first: MODES.some(m => m.id === state.mode) ? state.mode : "freeplay", html: `${head("Play", "Choose how you want to play.")}<div class="bfsm-cards bfsm-modes" data-box>${MODES.map(m =>
          `<button class="bfsm-go bfsm-card bfsm-mode ${m.no ? "no" : ""}" data-do="mode" data-v="${m.id}"><div class="in">${SCENES[m.art] || `<div class="bfss"></div>`}<section><h3>${m.name}${m.tag ? `<span class="bf-tag">${m.tag}</span>` : ""}</h3><p>${m.text}</p></section></div></button>`).join("")}</div>` }
      },
      free() {
        const m = list(state.maps).find(e => e.name === free.map), rule = RULES.find(r => r.id === free.rules) || RULES[0]
        const card = (what, change, picture, sign, title, text) => `<button class="bfsm-go bfsm-card bfsm-pickcard" data-do="${what}"><div class="in">${pic(picture, sign)}<section><div><h3 class="bfsm-cut">${esc(title)}</h3><p class="bfsm-cut">${esc(text)}</p></div><em>${change}${svg("right")}</em></section></div></button>`
        return { deep: true, first: "begin", html: `${head("Freeplay", "No money and no career. Your saves are not touched.")}<div class="bfsm-cards bfsm-setup" data-box>
          ${card("pickmap", "Change map", m && m.picture, "map", m ? m.title : "Choose a map", m ? m.note : "")}${card("pickcar", "Change car", free.carPicture, "car", free.car || "Choose a car", free.version || "")}
          <div class="bfsm-rules"><div class="bfsm-seg">${RULES.map(r => `<button class="bfsm-go bfsm-rule ${rule === r ? "yes" : ""}" data-do="rule" data-v="${r.id}">${r.name}</button>`).join("")}</div><p>${rule.text}</p></div>
          ${button("begin", "Start", undefined, "main bfsm-begin")}</div>` }
      },
      garage(p) { // every car there is, or (p.model) every version of one
        const m = p.model
        return { deep: true, first: "find", html: `${head(m ? esc(m.name) : "Choose a car", "")}<div class="bfsm-find" data-box>
          <div class="bfsm-go bfsm-search" data-do="find">${svg("search")}<input type="text" placeholder="Search" maxlength="60" spellcheck="false" autocomplete="off"></div>
          <div class="bfsm-seg">${CHIPS.map(([id, name]) => `<button class="bfsm-go" data-do="chip" data-v="${id}">${name}</button>`).join("")}</div></div>
          <div class="bfsm-grid"><div class="bfsm-roll"></div><div class="bfsm-thumb"><i></i></div><p class="bfsm-none"></p><div class="bf-bar"><i></i></div></div>` }
      },
      slots() {
        const cards = list(state.slots).map(s => {
          const start = `<div><button class="bfsm-go bfsm-card" data-do="slot" data-v="${s.n}"><div class="in">`
          if (s.state === "empty") return `${start}<div class="bfsm-empty">${svg("plus")}New game</div></div></button></div>`
          return `${start}${pic(s.carPicture || s.mapPicture, "car")}<section><h3 class="bfsm-cut">${esc(s.car || (played(s) ? "No car yet" : "Damaged save"))}</h3>
            <p class="bfsm-cut">${esc([s.mapTitle || (played(s) ? "No map chosen yet" : ""), s.time].filter(Boolean).join(", "))}</p>${s.note ? `<p class="warn">${esc(s.note)}</p>` : s.day ? `<p>Saved ${esc(s.day)}</p>` : ""}
            ${played(s) ? `<div class="bf-cash">${dollars(s.money)}</div>` : ""}</section></div></button><div class="bfsm-minis">${played(s) && list(s.cars).length > 1 ? button("own", "Cars", s.n) : ""}${played(s) ? button("move", "Change map", s.n) : ""}${button("over", "Start over", s.n)}${button("remove", "Delete", s.n, "bad")}</div></div>`
        }).join("")
        return { deep: true, first: String(state.last), html: `${head("Career", "It is not polished yet: some things can still break or change. Choose a save to go on.", "Beta")}<div class="bfsm-cards bfsm-slots" data-box>${cards}</div>` }
      },
      maps(p) { // a list, and beside it the map that is marked
        const maps = list(state.maps), rows = (some, side) => some.map(m => row("map", m.title, side, m.name)).join("")
        return { deep: true, html: `${head("Choose a map", p.mode === "load" ? "Your car and money come with you." : "You start at a garage.")}<div class="bfsm-choose">
          <div class="bfsm-maps"><div class="bfsm-rows bfsm-roll" data-box>${CUR}${rows(maps.filter(m => m.good && !m.mod))}${rows(maps.filter(m => m.good && m.mod), "Mod")}${rows(maps.filter(m => !m.good), "Few roads")}
          ${maps.length ? "" : "<p>No maps were found</p>"}</div><div class="bfsm-thumb"><i></i></div></div>
          <div class="bfsm-show"><div class="bfsm-pic bfsm-fade">${svg("map")}<i></i><i></i></div><div class="bfsm-cap"><h3 class="bfsm-cut"></h3><p class="bfsm-cut"></p></div></div></div>`, first: p.mode === "free" ? free.map : chosen.map || p.mode !== "new" && (slot(chosen.slot) || {}).map }
      },
      cars() { // the first car of a new game
        const cards = list(state.cars).map(c => { const b = c.bars || {}; return { id: c.id, name: c.name, picture: c.picture, line: `${c.hp} hp, ${{ FWD: "front", RWD: "rear", AWD: "all" }[c.drive] || c.drive} wheel drive`, text: c.text,
          bars: [["Top speed", b.speed || 0], ["Acceleration", b.push || 0], ["Cornering", b.turn || 0], ["Weight", b.weight || 0]], actions: [{ id: "start", text: "Start with this car" }] } })
        return { deep: true, html: `<div class="bfsm-deck"></div>${cards.length ? "" : "<p>No start car is installed.</p>"}`, deck: { page: { title: "Choose your first car", sub: `You start with ${dollars(state.start)}.`, cards }, act: DO.car } }
      },
      own(p) { // which of his cars a save goes on with
        const s = slot(p.slot) || {}, cards = list(s.cars), at = cards.findIndex(c => c.tag) + 1
        return { deep: true, html: `<div class="bfsm-deck"></div>`, deck: { page: { title: "Your cars", sub: "Which one do you take?", cards, at: at || 1 }, act: card => { chosen.slot = p.slot; chosen.map = null; start(() => api.play(p.slot, null, card)) } } }
      },
      help() {
        const k = state.keys || {}, key = n => ({ lbracket: "[", rbracket: "]" }[n] || n), line = (name, title, text) => `<div>${name[0] === "<" ? name : `<div><kbd class="bf-key">${esc(key(name))}</kbd></div>`}<section><h3>${title}</h3><p>${text}</p></section></div>`
        const part = (title, lines) => `<div><h2 class="bf-group">${title}</h2>${lines.join("")}</div>`
        return { deep: true, html: `${head("How to play", "It saves by itself. The keys can be changed in the controls of the game.")}<div class="bfsm-help">
          ${part("Powers", [line(k.power || "y", "Use your power", "Oil, smoke, jammer or pulse"), line(k.nextPower || "u", "Next power", "They come back by themselves"), line(k.nitrous || "g", "Hold: nitrous", "Speed, slides and near misses fill it up")])}
          ${part("On the road", [line(k.action || "t", "Hold: action", "Refuel, repair, respray. In Career also accept a job"), line(k.action || "t", "Tap: directions", "The way to gas or a garage"), line(svg("money"), "Money", "Get away from the police and do jobs")])}
          ${part("Car and menus", [line(k.control || "]", "Car controls", `ESC, 4WD, differentials. Next one: ${esc(key(k.nextControl || "["))}`), line(k.window || "k", "Settings", "Your numbers and options"), line("esc", "Leave", "Pick Beam for Speed in the pause menu. It saves")])}</div>` }
      },
    }

    // ---- a page or a question: its element, its buttons, and where each of them is
    // a page that is the row of cards every other screen has too: BeamForSpeedDeck/deck.js. It looks after itself, here it only gets the keys
    const DECK = { up: "focus_u", down: "focus_d", left: "focus_l", right: "focus_r", ok: "ok", back: "back" }
    function makeDeck(p, d) {
      const deck = window.BeamForSpeedDeck.create(p.el.querySelector(".bfsm-deck"), { clear: true, sound: name => { if (name === "move") sound("focus"); else if (name === "ok") sound("press") }, // back() has its own
        send: (name, card) => { if (busy || dead || leaving) return; if (name === "back") back(); else if (name === "act") d.act(card) } })
      deck.feed({ kind: "page", page: p.name, free: true, canBack: true, ...d.page })
      return deck
    }
    function build(p, className, html) {
      p.el = document.createElement("div")
      p.el.className = className
      p.el.innerHTML = html
      p.items = [...p.el.querySelectorAll("[data-do]")]
      p.cur = p.el.querySelector(".bfsm-cur"); p.box = p.el.querySelector("[data-box]"); p.sel = null
      p.roll = p.el.querySelector(".bfsm-roll"); p.thumb = p.el.querySelector(".bfsm-thumb i"); p.at = 0; p.grid = null
      const layers = p.el.querySelectorAll(".bfsm-show i"); p.picture = layers.length ? fader(layers) : null
      if (p.name === "garage") { p.grid = makeGrid(p); p.roll = p.thumb = null } // it looks after its own list
    }
    function measure(p) { // once per page, and again when the size of the window changes
      p.size = unit
      p.spots = p.items.map(e => { // where it stands on the page: a card that is turned measures from itself, so all the steps up are added
        let x = 0, y = 0
        for (let n = e; n && n !== p.box && n !== p.el; n = n.offsetParent) { x += n.offsetLeft; y += n.offsetTop }
        return { x, y, w: e.offsetWidth, h: e.offsetHeight }
      })
      if (p.grid) p.grid.measure()
      if (p.roll) { p.seen = Math.round((p.roll.parentNode.clientHeight / unit + 8) / PITCH); p.thumb.parentNode.style.display = p.items.length > p.seen ? "" : "none"; p.thumb.style.height = Math.min(1, p.seen / Math.max(1, p.items.length)) * 100 + "%" }
      if (p.cur) { p.cur.style.display = p.spots.length ? "" : "none"; p.curSize = "" }
    }
    function place(p, jump) { // the marker and the list go to what is chosen; from wherever they are now
      if (p.grid) { if (p.grid.on) p.grid.place(jump); return }
      if (!p.cur) return // cards and buttons show it themselves
      const i = p.items.indexOf(p.sel), s = p.spots[i]
      if (!s) return
      const size = s.w + "x" + s.h
      if (size !== p.curSize) { p.curSize = size; p.cur.style.width = s.w + "px"; p.cur.style.height = s.h + "px" }
      const moved = [p.cur, p.roll, p.thumb].filter(Boolean)
      if (jump) for (const e of moved) e.style.transition = "none"
      p.cur.style.transform = `translate3d(${s.x}px, ${s.y}px, 0)`
      if (p.roll) roll(p, Math.max(Math.min(p.at, i), i + 1 - p.seen))
      if (jump) { void p.cur.offsetWidth; for (const e of moved) e.style.transition = "" }
    }
    function roll(p, to) { // to = the row that is at the top. A list only stops at whole rows, so nothing is ever cut in half
      p.at = Math.max(0, Math.min(p.items.length - p.seen, to))
      p.roll.style.transform = `translate3d(0, ${-p.at * PITCH * unit}px, 0)`
      p.thumb.style.transform = `translate3d(0, ${p.at / Math.max(1, p.items.length) * p.roll.parentNode.clientHeight}px, 0)`
    }
    let turned = 0 // the wheel: a notch is a row, small steps of a touchpad are added up
    function rowsOf(d) { turned = turned * d < 0 ? d : turned + d; if (Math.abs(turned) < 60) return 0; const n = Math.sign(turned); turned = 0; return n }

    const now_ = () => box || top()
    function show(p, dir) { // dir: 1 = one deeper, -1 = back, 0 = the first one
      const made = p.el ? null : PAGES[p.name](p)
      if (made) { if (p.deck) p.deck.destroy(); p.deck = null; build(p, `bfsm-page bfsm-p-${p.name}`, made.html); p.deep = !!made.deep; if (made.deck) p.deck = makeDeck(p, made.deck) }
      p.el.classList.remove("out")
      if (p.el.parentNode !== main) main.prepend(p.el) // else it was still on its way out
      if (made || p.size !== unit) measure(p)
      root.classList.toggle("deep", p.deep)
      const want = p.focus || made && made.first
      const el = p.sel || p.items.find(e => want && (e.dataset.v === want || e.dataset.do === want)) || p.items.find(e => !e.classList.contains("off")) || p.items[0]
      if (p.sel) { place(p, true); tell(p) } else setFocus(el, true, true)
      if (p.name === "home") background(homePicture(), background.empty()) // the pages after it keep the picture that is there
      canChoose.classList.toggle("none", !p.items.length); canLeave.classList.toggle("none", !!p.deck) // the cards name their own keys
      leaveText.textContent = where.length > 1 ? "Back" : "Main menu"
      p.since = performance.now()
      const title = p.el.querySelector(".bfsm-head, .bf-logo") // the page is there at once, only its title comes in from the side one goes to: a whole page that fades is 20 ms of drawing per picture
      if (title) enter(title, dir * 16, dir ? 0 : 8)
    }
    function hide(p) { p.el.classList.add("out"); p.el.remove() }

    // ---- focus: one thing is always marked, by keys, by gamepad or by the mouse
    function setFocus(el, quiet, jump) {
      const p = now_()
      if (!p || !el || el === p.sel) return
      if (p.grid) {
        if (el.dataset.do !== "find") p.grid.blur()
        if (el.dataset.i !== undefined) return p.grid.pick(+el.dataset.i, quiet, jump)
        p.grid.on = false
      }
      if (p.sel) mark(p.sel, false)
      p.sel = el
      mark(el, true)
      if (!quiet) sound("focus")
      place(p, jump)
      tell(p, jump)
    }

    const say = (el, text, jump) => { if (el.textContent !== text) { el.textContent = text; if (!jump && !calm.matches) { for (const a of el.getAnimations()) a.cancel(); el.animate([{ opacity: 0.35 }, { opacity: 1 }], { duration: 160, easing: "ease-out" }) } } }
    function tell(p, jump) { // words that belong to what is marked
      const v = p.sel && p.sel.dataset.v
      if (p.name === "maps") {
        const m = list(state.maps).find(e => e.name === v), [title, text] = p.el.querySelector(".bfsm-cap").children
        say(title, m ? String(m.title || "") : "", jump); say(text, m ? String(m.note || "") : "", jump)
        p.picture(m && m.picture, jump)
      } else if (p.grid) p.grid.tell()
    }

    // ---- all cars
    const wait = ms => new Promise(ok => setTimeout(ok, ms))
    async function readFleet() { // in portions, so that neither the game nor this page stops. The game needs some seconds the first time
      const found = []
      let from = 1, silent = 0
      while (!dead) {
        let r = null
        try { r = await api.cars(from) } catch (e) { /* counts as silent */ }
        if (dead) return
        if (!r || r.text) { if (r || ++silent > 4) return void (fleetBad = true); await wait(400); continue }
        silent = 0
        if (r.ready) { found.push(...list(r.models)); from = r.next || 0; fleetPart = 0.8 + 0.2 * (from ? from / Math.max(1, r.total) : 1) } else fleetPart = 0.8 * (Number(r.part) || 0)
        if (r.ready && !from) break
        const p = top()
        if (p && p.grid) p.grid.loading()
        if (!r.ready) await wait(150)
      }
      for (const m of found) {
        m.c = list(m.c); m.find = String(m.name).toLowerCase()
        for (const c of m.c) c.find = m.find + " " + String(c.n).toLowerCase() + (c.s ? " " + c.s : "")
      }
      fleet = found.filter(m => m.c.length)
    }
    function wantFleet() {
      if (fleet || fleetTask) return
      fleetBad = false; fleetPart = 0
      fleetTask = readFleet().catch(() => { fleetBad = true }).then(() => { fleetTask = null; if (!dead) for (const p of where) if (p.grid) p.grid.fill(true) })
    }
    const versionPic = (m, c) => (c.p ? `/vehicles/${m.k}/${c.k}.${c.p}` : m.pic)

    // The list of cars. There can be thousands: only what is on the screen and a row around it exists, the place of each one is known by its number
    function makeGrid(p) {
      const box = p.el.querySelector(".bfsm-grid"), rollEl = box.querySelector(".bfsm-roll"), thumb = box.querySelector(".bfsm-thumb"), none = box.querySelector(".bfsm-none"), bar = box.querySelector(".bf-bar"), input = p.el.querySelector("input")
      const cells = new Map()
      let show = [], cols = 6, wide = 0, seen = 3, at = 0, typed = "", pictures = 0 // cols x seen tiles are on the screen, at = the row at the top
      const rows = () => Math.ceil(show.length / cols)
      const g = { on: false, sel: -1, chip: p.model && p.chip || "all" }
      const name = e => (e.c && !p.model ? `${e.m.name} ${e.c.n}` : e.c ? e.c.n : e.m.name)
      function sub(e) {
        if (!e.c) return e.n === 1 ? "1 version" : e.n + " versions"
        return [e.c.hp ? e.c.hp + " hp" : "", e.c.own ? "yours" : e.c.mod || e.m.mod ? "mod" : ""].filter(Boolean).join(", ") || " "
      }
      function render() {
        const first = Math.max(0, at - 1) * cols, last = Math.min(show.length, (at + seen + 1) * cols)
        for (const [i, el] of cells) if (i < first || i >= last) { el.remove(); cells.delete(i) }
        for (let i = first; i < last; i++) if (!cells.has(i)) {
          const e = show[i], el = document.createElement("button"), path = e.c ? versionPic(e.m, e.c) : e.m.pic
          el.className = "bfsm-go bfsm-cell" + (g.on && i === g.sel ? " on" : "")
          el.dataset.do = e.c ? "version" : "model"; el.dataset.i = i
          el.style.width = wide + "px"; el.style.left = RIM * unit + (i % cols) * (wide + GAP * unit) + "px"; el.style.top = (RIM + Math.floor(i / cols) * CELL_H) * unit + "px"
          el.innerHTML = `<div class="in"><div class="bfsm-pic">${path ? "" : svg("car")}</div><section><h3 class="bfsm-cut">${esc(e.c && !p.model ? e.m.name : name(e))}</h3><p class="bfsm-cut">${esc(e.c && !p.model ? [e.c.n, sub(e)].filter(s => s.trim()).join(", ") : sub(e))}</p></section></div>`
          cells.set(i, el); rollEl.appendChild(el)
        }
        clearTimeout(pictures) // whoever runs through the list does not load every picture on the way
        pictures = setTimeout(() => { for (const [i, el] of cells) if (!el.dataset.pic) { el.dataset.pic = 1; const e = show[i], path = e.c ? versionPic(e.m, e.c) : e.m.pic; if (path) el.querySelector(".bfsm-pic").style.backgroundImage = url(path) } }, 60)
      }
      function scroll(to) {
        at = Math.max(0, Math.min(rows() - seen, to))
        rollEl.style.transform = `translate3d(0, ${-at * CELL_H * unit}px, 0)`
        const all = Math.max(1, rows()), high = thumb.clientHeight, long = Math.max(0.06, Math.min(1, seen / all))
        thumb.style.visibility = all > seen ? "" : "hidden"
        thumb.firstChild.style.height = long * 100 + "%"
        thumb.firstChild.style.transform = `translate3d(0, ${all > seen ? at / (all - seen) * high * (1 - long) : 0}px, 0)`
        render()
      }
      g.wheel = d => { const n = rowsOf(d); if (n) scroll(at + n) }
      g.place = jump => {
        const moved = [rollEl, thumb.firstChild], row = Math.floor(g.sel / cols)
        if (jump) for (const e of moved) e.style.transition = "none"
        scroll(Math.max(Math.min(at, row), row + 1 - seen))
        if (jump) { void rollEl.offsetWidth; for (const e of moved) e.style.transition = "" }
      }
      g.pick = (i, quiet, jump) => {
        if (!show.length) return
        g.blur()
        i = Math.max(0, Math.min(show.length - 1, i))
        if (g.on && g.sel === i && p.sel === cells.get(i)) return
        if (p.sel) mark(p.sel, false)
        g.on = true; g.sel = i
        place(p, jump)
        p.sel = cells.get(i)
        mark(p.sel, true)
        if (!quiet) sound("focus")
        g.tell()
      }
      g.step = (dx, dy) => { // false: over the top, to the search and the types
        if (!show.length) return false
        const to = g.sel + dx + dy * cols
        if (dy < 0 && to < 0) return false
        if (dy > 0 && to >= show.length) { if (Math.floor(g.sel / cols) < rows() - 1) g.pick(show.length - 1); return true }
        if (to >= 0 && to < show.length) g.pick(to)
        return true
      }
      g.at = i => show[i]
      g.tell = () => {
        const e = g.on && show[g.sel]
        say(p.el.querySelector("[data-say]"), e ? (p.model ? e.c.n : e.c ? `${e.m.name} ${e.c.n}` : e.m.name) + (e.m.mod ? `, from the mod ${e.m.mod}` : "") : !fleet ? "" : `${show.length} ${p.model || show.some(s => s.c) ? "version" : "car"}${show.length === 1 ? "" : "s"} to choose from`, true)
      }
      g.typing = () => document.activeElement === input
      g.type = () => input.focus({ preventScroll: true })
      g.blur = () => { if (g.typing()) { input.blur(); root.focus({ preventScroll: true }) } }
      input.addEventListener("focus", () => api.typing && api.typing(true))
      input.addEventListener("blur", () => api.typing && api.typing(false))
      input.addEventListener("input", () => { typed = input.value; g.fill() })
      g.loading = () => { bar.firstChild.style.transform = `scaleX(${fleetPart})` }
      g.chipTo = id => { g.chip = id; g.fill() }
      g.fill = arrived => {
        for (const e of p.items) if (e.dataset.do === "chip") e.classList.toggle("yes", e.dataset.v === g.chip)
        const words = typed.toLowerCase().split(/\s+/).filter(Boolean), all = text => words.every(w => text.includes(w))
        show = []
        for (const m of p.model ? [p.model] : fleet || []) {
          const some = m.c.filter(c => fits(g.chip, m, c))
          if (!some.length) continue
          if (p.model) for (const c of some) { if (all(c.find)) show.push({ m, c }) }
          else if (all(m.find)) show.push({ m, n: some.length }) // also with nothing typed
          else for (const c of some) if (all(c.find)) show.push({ m, c })
        }
        for (const el of cells.values()) el.remove()
        cells.clear()
        none.textContent = fleetBad ? "The cars could not be read. Go back and try again." : !fleet && !p.model ? "Reading all cars. The first time this takes a moment" : show.length ? "" : "No car like that"
        bar.style.display = fleet || p.model || fleetBad ? "none" : ""
        g.sel = -1; at = 0
        if (g.on || arrived && !g.typing() && p.sel === p.items[0]) { // the car it would start with is marked
          const mine = show.findIndex(e => e.m.k === free.model && (!e.c || e.c.k === free.config))
          if (show.length) { g.on = false; g.pick(Math.max(0, mine), true, true) } else { g.on = false; setFocus(p.items[0], true, true) }
        } else scroll(0)
        g.tell()
      }
      g.measure = () => {
        box.style.height = ""
        const room = p.el.clientHeight / unit - box.offsetTop / unit - UNDER - RIM, across = box.clientWidth / unit - RIM - SIDE
        cols = Math.max(2, Math.floor((across + GAP) / (LEAST + GAP) + 0.02)); wide = (across - (cols - 1) * GAP) / cols * unit
        seen = Math.max(1, Math.floor((room + GAP) / CELL_H + 0.02)); box.style.height = (seen * CELL_H - GAP + 2 * RIM) * unit + "px"
        for (const el of cells.values()) el.remove()
        cells.clear()
        if (g.on) { g.place(true); p.sel = cells.get(g.sel) } else scroll(at)
      }
      return g
    }

    function move(dx, dy) {
      const p = now_(), all = p.items, at = all.indexOf(p.sel)
      if (p.grid) {
        if (p.grid.on) { if (!p.grid.step(dx, dy)) setFocus(all[0]); return }
        if (dy > 0) return p.grid.pick(p.grid.sel < 0 ? 0 : p.grid.sel)
        if (dy < 0) return
      }
      if (!all.length) return
      if (at < 0) return setFocus(all[0])
      const a = p.spots[at], ax = a.x + a.w / 2, ay = a.y + a.h / 2
      let best = -1, bestScore = Infinity
      p.spots.forEach((b, i) => {
        const x = b.x + b.w / 2 - ax, y = b.y + b.h / 2 - ay, along = x * dx + y * dy, across = Math.abs(x * dy) + Math.abs(y * dx), score = along + across * 3
        if (i !== at && along >= 2 && score < bestScore) { best = i; bestScore = score }
      })
      if (best < 0) { // past the end: round to the other side, in a list of one column or one row
        const line = all.map((e, i) => i).filter(i => (dy ? Math.abs(p.spots[i].x - a.x) < a.w / 2 : Math.abs(p.spots[i].y - a.y) < a.h / 2))
        if (line.length > 1) best = dx + dy > 0 ? line[0] : line[line.length - 1]
      }
      setFocus(all[best])
    }

    // ---- what happens
    function go(p) { const old = top(); where.push(p); sound("open"); hide(old, 1); show(p, 1) }

    function closeBox(quick) { const b = box; box = null; b.el.style.pointerEvents = "none"; leave(b.el, 0, 0, quick ? 90 : 130) }

    function back() {
      if (busy) return
      if (box) { sound("back"); return closeBox() }
      sound("back")
      if (top().grid && top().grid.typing()) return top().grid.blur() // the first one only ends the typing
      if (where.length > 1) { const old = where.pop(); hide(old, -1); return show(top(), -1) }
      if (leaving) return
      root.classList.add("away")
      leaving = setTimeout(() => { leaving = 0; root.classList.remove("away") }, 3000) // still here: the game did not take the page away
      api.close && api.close()
    }

    function note(text) {
      clearTimeout(noteTimer)
      if (noteEl) { leave(noteEl, 0, 0); noteEl = null }
      if (!text) return
      const n = noteEl = document.createElement("div")
      n.className = "bfsm-note"
      n.innerHTML = svg("event") + "<span></span>"
      n.lastChild.textContent = text
      root.appendChild(n)
      enter(n, 0, -8)
      noteTimer = setTimeout(() => note(), 7000)
    }

    function ask(title, text, yes, no, then) {
      box = { then }
      build(box, "bfsm-ask", `<section class="bf-dialog"><h2 class="bf-title">${esc(title)}</h2><p>${esc(text)}</p><nav data-box>${button("no", esc(no))}${button("yes", esc(yes), undefined, "bad")}</nav></section>`)
      root.appendChild(box.el)
      measure(box)
      setFocus(box.items[0], true, true) // on No, so that a hasty key does no harm
      enter(box.el, 0, 0, 150)
    }

    async function start(call) {
      if (busy) return
      busy = true
      root.classList.add("busy")
      note()
      let r
      do {
        if (r) await wait(300)
        try { r = await call() } catch (e) { r = { ok: false, text: "The game did not answer." } }
      } while (r && r.wait && !dead) // it is still reading the cars
      if (dead) return
      if (r && r.ok) return // the map is loading now: this page stays quiet until it is taken away
      busy = false
      root.classList.remove("busy")
      note(r && r.text || (r && r.needMap ? "" : "The game did not answer."))
      if (r && r.needMap && top().name !== "maps") go({ name: "maps", mode: "load" })
    }

    const continueSlot = n => {
      const s = slot(n)
      chosen.slot = n; chosen.map = null
      if (!played(s)) return note(s && s.note || "This save is empty.")
      if (!s.map) return go({ name: "maps", mode: "load" })
      start(() => api.play(n))
    }

    const beginNew = n => { chosen.slot = n; chosen.map = null; go({ name: "maps", mode: "new" }) }

    // back to a page that lies further down, drawn anew
    function backTo(name, focus) {
      const old = where.pop()
      while (where.length > 1 && top().name !== name) { const p = where.pop(); if (p.el) p.el.remove() }
      hide(old, -1)
      again(top(), focus, -1)
    }
    function again(p, focus, dir) { if (p.el) p.el.remove(); p.el = p.sel = null; p.focus = focus; show(p, dir || 0); p.focus = null }

    function takeCar(m, c) {
      free.model = m.k; free.config = c.k; free.car = m.name; free.version = c.n; free.carPicture = versionPic(m, c)
      backTo("free", "begin")
    }

    const DO = {
      modes: () => go({ name: "play" }),
      mode(v) {
        if (v === "freeplay") { background((list(state.maps).find(m => m.name === free.map) || {}).picture, true); return go({ name: "free" }) }
        if (v === "career") return go({ name: "slots" })
        const tag = top().sel.querySelector(".bf-tag")
        if (!calm.matches) tag.animate([{ transform: "scale(1)" }, { transform: "scale(1.22)" }, { transform: "scale(1)" }], { duration: 320, easing: "ease-out" })
      },
      pickmap: () => go({ name: "maps", mode: "free" }),
      pickcar() { go({ name: "garage" }); wantFleet(); top().grid.fill(true) },
      rule(v) {
        free.rules = v
        for (const e of top().items) if (e.dataset.do === "rule") e.classList.toggle("yes", e.dataset.v === v)
        say(top().el.querySelector(".bfsm-rules p"), RULES.find(r => r.id === v).text)
      },
      begin() {
        if (!free.map) return go({ name: "maps", mode: "free" })
        start(() => api.freeplay({ map: free.map, model: free.model, config: free.config, rules: free.rules }))
      },
      find: () => top().grid.type(),
      chip(v) { top().grid.chipTo(v) },
      model() {
        const g = top().grid, e = g.at(g.sel), some = e.m.c.filter(c => fits(g.chip, e.m, c))
        if (some.length === 1) return takeCar(e.m, some[0])
        go({ name: "garage", model: e.m, chip: g.chip }); top().grid.fill(true)
      },
      version() { const g = top().grid, e = g.at(g.sel); takeCar(e.m, e.c) },
      own: v => go({ name: "own", slot: Number(v) }),
      move: v => { chosen.slot = Number(v); chosen.map = null; go({ name: "maps", mode: "load" }) },
      help: () => go({ name: "help" }),
      close: () => back(),
      slot(v) {
        const n = Number(v), s = slot(n)
        chosen.sure = false
        if (!s || s.state === "empty") return beginNew(n)
        continueSlot(n)
      },
      over(v) {
        const n = Number(v), s = slot(n)
        ask("Start over?", played(s) ? `${s.car || "The car"} and ${dollars(s.money)} will be gone for good.` : "This save cannot be read. It will be replaced.", "Start over", "Keep it", () => { chosen.sure = true; beginNew(n) })
      },
      remove(v) {
        const n = Number(v), s = slot(n)
        ask("Delete this save?", played(s) ? `${s.car || "The car"} and ${dollars(s.money)} will be gone.` : "This save cannot be read.", "Delete", "Keep it", async () => {
          let r = null
          busy = true
          try { r = await api.remove(n) } catch (e) { /* says so below */ }
          if (dead) return
          busy = false
          if (!r || !r.ok) return note(r && r.text || "The game did not answer.")
          state.slots = r.slots; state.last = r.last
          if (top().name === "slots") again(top(), String(n))
        })
      },
      map(v) {
        if (top().mode === "free") { free.map = v; return backTo("free", "begin") }
        chosen.map = v
        if (top().mode === "new") return go({ name: "cars" })
        start(() => api.play(chosen.slot, v))
      },
      car: v => start(() => api.newGame(chosen.slot, chosen.map, v, chosen.sure === true)),
      no: () => back(),
      yes() { const then = box.then; closeBox(true); then() },
    }

    // A double click, or a key the game passes on late, must not take the first thing on the page it has just opened
    const PICKS = { map: 1, car: 1, model: 1, version: 1, slot: 1 }, TWICE = 450 // ms
    function press(el) {
      if (busy || dead || leaving || !el) return
      if (PICKS[el.dataset.do] && performance.now() - now_().since < TWICE) return
      setFocus(el, true)
      sound("press")
      DO[el.dataset.do] && DO[el.dataset.do](el.dataset.v)
    }

    // One press can come more than once: from the browser ("key"), from the game's menu keys ("game") and, for back, from the scope too ("scope").
    // One of each kind is one press; two of the same kind are two
    const open = {}
    function nav(command, from = "game") {
      if (dead || !state) return
      const at = performance.now(), recent = open[command] = (open[command] || []).filter(p => at - p.at < 90), same = recent.find(p => !p.from.includes(from))
      if (same) { same.from.push(from); return }
      recent.push({ from: [from], at })
      if (busy || leaving) return
      if (!box && top().deck) {
        if (command === "ok" && at - top().since < TWICE || !DECK[command]) return
        top().deck.nav(DECK[command], 1)
        return void (top().deck && top().deck.nav(DECK[command], 0))
      }
      if (command === "up") move(0, -1)
      else if (command === "down") move(0, 1)
      else if (command === "left") move(-1, 0)
      else if (command === "right") move(1, 0)
      else if (command === "ok") press(now_().sel || now_().items[0])
      else if (command === "back") back()
    }

    const KEYS = { ArrowUp: "up", ArrowDown: "down", ArrowLeft: "left", ArrowRight: "right", Enter: "ok", " ": "ok", Escape: "back", Backspace: "back" }
    const onKey = e => {
      const g = state && !box && !busy && top().grid
      if (g && g.typing()) { // letters belong to the search field; what leaves it is for us
        if (e.key === "Enter" || e.key === "ArrowDown") { e.preventDefault(); e.stopPropagation(); return nav("down", "key") }
        if (e.key !== "Escape") return e.stopPropagation()
      } else if (g && e.key.length === 1 && e.key !== " " && !e.ctrlKey && !e.altKey && !e.metaKey) { setFocus(top().items[0], true); g.type(); return e.stopPropagation() } // just start typing
      const c = KEYS[e.key]; if (!c || e.ctrlKey || e.altKey || e.metaKey) return; e.preventDefault(); e.stopPropagation(); if (!e.repeat || c !== "ok" && c !== "back") nav(c, "key")
    }
    const mine = e => { const el = e.target.closest && e.target.closest("[data-do]"); return el && state && (now_().items.includes(el) || now_().grid && el.dataset.i !== undefined && now_().el.contains(el)) ? el : null }
    let mouseX = -1, mouseY = -1
    const onMove = e => { // a list that moves under a mouse that lies still must not take the marker with it
      if (e.clientX === mouseX && e.clientY === mouseY) return
      mouseX = e.clientX; mouseY = e.clientY
      const el = mine(e)
      if (el && !busy && el !== now_().sel) setFocus(el)
    }
    const onClick = e => { if (e.target.tagName !== "INPUT") root.focus({ preventScroll: true }); press(mine(e)) }
    const onContext = e => { e.preventDefault(); if (state) back() }
    const onWheel = e => { const p = state && now_(), d = e.deltaMode ? e.deltaY * 32 : e.deltaY; if (p && p.grid) p.grid.wheel(d); else if (p && p.roll) { const n = rowsOf(d); if (n) roll(p, p.at + n) } }
    root.addEventListener("keydown", onKey)
    root.addEventListener("mousemove", onMove)
    root.addEventListener("click", onClick)
    root.addEventListener("contextmenu", onContext)
    root.addEventListener("wheel", onWheel, { passive: true })

    // everything is measured in points: 1 px on a screen of 1920 x 1080
    let lastW = 0, lastH = 0
    const again_ = () => { for (const p of where) p.size = null; if (state) for (const p of [top(), box]) if (p && p.el) { measure(p); place(p, true) } }
    const fit = () => {
      const w = root.clientWidth, h = root.clientHeight
      root.classList.toggle("still", calm.matches)
      if (!w || !h || lastW === w && lastH === h) return
      lastW = w; lastH = h; unit = Math.max(0.35, Math.min(w / 1920, h / 1080))
      root.style.setProperty("--u", unit + "px")
      again_()
    }
    LOOK.fonts("/ui/common/", () => { if (!dead) again_() }) // with other letters the buttons are of another width
    const watcher = new ResizeObserver(fit)
    watcher.observe(root)
    fit()
    root.focus({ preventScroll: true })
    slow = setTimeout(() => { if (!state) waitEl.classList.add("yes") }, 350) // the first look at all maps takes the game a moment

    return {
      root, nav,
      setState(s) {
        if (dead) return
        clearTimeout(slow); waitEl.classList.remove("yes")
        for (const p of where) { if (p.deck) p.deck.destroy(); if (p.el) p.el.remove() }
        if (box) { box.el.remove(); box = null }
        where = []
        state = s && typeof s === "object" ? s : null
        if (!state) return note("Beam for Speed did not answer. Go back and try again.")
        busy = false
        root.classList.remove("busy")
        free = Object.assign({ rules: "arcade" }, state.free)
        where = [{ name: "home" }]
        show(top(), 0)
        note(state.message)
      },
      blur() { const p = state && top(); if (p && p.grid) p.grid.blur() },
      destroy() {
        this.blur()
        dead = true
        for (const p of where) if (p.deck) p.deck.destroy()
        for (const t of [noteTimer, leaving, slow]) clearTimeout(t)
        watcher.disconnect()
        root.remove()
      },
    }
  }

  window.BeamForSpeedMenu = { create }
})()
