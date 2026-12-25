// The loading screen of Beam for Speed. It covers the whole picture while the traffic and the police cars are made; beamforspeed/loading.lua says what stands on it.
// Plain DOM, no framework: the game page (ui/ui-vue/mods/beamforspeed/index.js) and the preview (dev_tests/bfs_preview.html?scene=load) use this file.
//
//   const screen = BeamForSpeedLoading.create(host, {fonts: "/ui/common/", heard: n => {}})
//   screen.feed({on, n, title, part 0..1, text, steps: [{text, state: "done" | "now" | "next"}], tip, image})   the whole state every time; {on: false}: away
//
// The game stutters while it is up, so nothing here is moved by a timer: everything that moves is a CSS animation of transform or opacity.
// Only small things move (the ring, the bar): the picture behind stands still, moving it over a whole wide screen is not cheap.
// Colours and type: BeamForSpeedStyle/style.js, the same page as the menus: logo at the top left, words and one orange bar at the bottom left. 1 em = 10 points here.
// It lets go by itself when no message comes for LOST ms, so a Lua that has died does not leave it standing.

;(function (root) {
  "use strict"

  const Z = root.BeamForSpeedStyle, LOST = 45000, SHOWN = 7 // ms; how many steps have room
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : [])
  const CSS = `
.bfsl { position: absolute; inset: 0; overflow: hidden; background: var(--page); opacity: 0; visibility: hidden; pointer-events: none; transition: opacity .5s ease-out, visibility 0s linear .5s; }
.bfsl.on { opacity: 1; visibility: visible; pointer-events: auto; transition: none; } /* at once: a fade would hang half way when the next frame takes seconds */
.bfsl-pic, .bfsl-shade { position: absolute; inset: 0; }
.bfsl-pic { width: 100%; height: 100%; opacity: 0; }
.bfsl-pic.there { opacity: .62; }
.bfsl-shade { background: linear-gradient(90deg, rgba(11,13,16,.94) 0%, rgba(11,13,16,.80) 34%, rgba(11,13,16,.30) 70%, rgba(11,13,16,.36) 100%), linear-gradient(0deg, rgba(11,13,16,.96) 0%, rgba(11,13,16,.72) 20%, rgba(11,13,16,0) 48%); }
.bfsl .bf-logo { position: absolute; left: var(--side); top: var(--side); }
.bfsl-steps { position: absolute; left: var(--side); bottom: 25em; width: 46em; }
.bfsl-step { display: flex; align-items: center; height: 3.6em; color: var(--faint); transition: color .16s ease-out; }
.bfsl-step span { font-size: 1.9em; line-height: 1.3; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.bfsl-step i { position: relative; flex: none; width: 2em; height: 2em; margin-right: 1.4em; }
.bfsl-step i::before { content: ""; position: absolute; left: .7em; top: .7em; width: .6em; height: .6em; border-radius: 50%; background: var(--faint); }
.bfsl-step.done { color: var(--soft); }
.bfsl-step.done i::before { left: .68em; top: .22em; width: .7em; height: 1.2em; border-radius: 0; background: none; border: solid var(--soft); border-width: 0 .2em .2em 0; transform: rotate(42deg); }
.bfsl-step.now { color: var(--ink); }
.bfsl-step.now i::before { left: 0; top: 0; width: 2em; height: 2em; background: none; border: .26em solid var(--ghost); border-top-color: var(--accent); animation: bfsl-turn 1.1s linear infinite; }
.bfsl-foot { position: absolute; left: var(--side); right: var(--side); bottom: 6.4em; }
.bfsl-line { position: relative; z-index: 1; display: flex; align-items: flex-end; justify-content: space-between; }
.bfsl-words { min-width: 0; padding-right: 3em; }
.bfsl .bf-title, .bfsl .bf-sub { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.bfsl .bf-sub { min-height: 1.3em; }
.bfsl-num { flex: none; display: flex; font: 400 4.6em/1 var(--race); }
.bfsl-num u { text-decoration: none; width: .93em; text-align: center; }
.bfsl-num s { text-decoration: none; margin-left: .06em; color: var(--soft); }
.bfsl .bf-bar { height: .5em; border-radius: .25em; margin-top: 1.8em; }
/* the end of the bar is the lamp of this page: it lights up the ground below and the words above it */
.bfsl-lamp { position: absolute; left: 0; right: 0; bottom: 4.4em; height: 0; transform: translateX(-100%); transition: transform .9s var(--ease); pointer-events: none; }
.bfsl-lamp::after { content: ""; position: absolute; right: -46em; top: -17em; width: 92em; height: 34em; background: radial-gradient(ellipse 50% 50% at 50% 50%, rgba(255,122,47,.42), rgba(255,122,47,.14) 40%, rgba(255,122,47,0) 100%); }
.bfsl .bf-bar > b { position: absolute; inset: 0; border-radius: .4em; background: var(--accent); transform: translateX(-100%); transition: transform .9s var(--ease); }
.bfsl-tip { height: 2.5em; margin-top: 1.8em; color: var(--soft); }
.bfsl-tip span { display: block; font-size: 1.9em; line-height: 1.3; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; animation: bfsl-in .3s ease-out; }
@keyframes bfsl-turn { to { transform: rotate(360deg); } }
@keyframes bfsl-in { from { opacity: 0; } to { opacity: 1; } }
`
  const el = (cls, tag, parent) => { const e = document.createElement(tag || "div"); if (cls) e.className = cls; if (parent) parent.appendChild(e); return e }

  function create(host, opts) {
    opts = opts || {}
    const style = el("", "style", host)
    style.textContent = Z.CSS + CSS
    Z.fonts(opts.fonts)
    const box = el("bf bfsl", "div", host), pic = el("bfsl-pic", "canvas", box)
    el("bfsl-shade", "div", box)
    el("bf-logo", "div", box).innerHTML = "<b>Beam for</b><strong>Speed</strong>"
    const steps = el("bfsl-steps", "div", box), foot = el("bfsl-foot", "div", box), line = el("bfsl-line", "div", foot), words = el("bfsl-words", "div", line)
    const title = el("bf-title", "div", words), text = el("bf-sub", "div", words), num = el("bfsl-num", "div", line), bar = el("bf-bar", "div", foot), fill = el("", "b", bar), lamp = el("bfsl-lamp", "div", foot)
    const tip = el("bfsl-tip", "div", foot)
    let on = false, timer = 0, was = {}, dead = false

    const put = (key, value, fn) => { if (was[key] !== value) { was[key] = value; fn(value) } } // only what changed
    function resize() { const px = Math.min((host.clientHeight || root.innerHeight) / 1080, (host.clientWidth || root.innerWidth) / 1500); box.style.fontSize = px * 10 + "px"; box.style.setProperty("--u", px + "px") }

    // The picture is painted once into a small canvas, so a large preview is not scaled again and again while the game is busy
    function paint(image) {
      const w = 1280, h = Math.round(w * Math.min(2, Math.max(0.2, (host.clientHeight || 9) / (host.clientWidth || 16)))), k = Math.max(w / image.naturalWidth, h / image.naturalHeight)
      if (!Number.isFinite(k)) return
      pic.width = w; pic.height = h
      const iw = image.naturalWidth * k, ih = image.naturalHeight * k
      pic.getContext("2d").drawImage(image, (w - iw) / 2, (h - ih) / 2, iw, ih)
      pic.classList.add("there")
    }
    function draw(d) {
      const part = Math.min(1, Math.max(0, Number(d.part) || 0))
      put("title", /^\s*(beam for speed)?\s*$/i.test(d.title || "") ? "Building the city" : String(d.title), /* the name of the mode stands above already */ v => { title.textContent = v })
      put("text", String(d.text || ""), v => { text.textContent = v })
      put("part", part, v => {
        fill.style.transform = lamp.style.transform = "translateX(" + ((v - 1) * 100).toFixed(2) + "%)"
        num.textContent = ""
        for (const ch of String(Math.floor(v * 100 + 0.001))) el("", "u", num).textContent = ch // a cell for each digit, so nothing moves about
        el("", "s", num).textContent = "%"
      })
      const all = list(d.steps).filter(s => s && s.text)
      // with many steps the ones around the current one
      const at = Math.max(0, all.findIndex(s => s.state === "now")), from = Math.max(0, Math.min(all.length - SHOWN, at - 3)), rows = all.slice(from, from + SHOWN)
      put("steps", rows.map(s => s.state + s.text).join("|"), () => {
        while (steps.children.length > rows.length) steps.lastChild.remove()
        rows.forEach((s, i) => { // rows stay the same elements, so the ring of the current one goes on turning
          let r = steps.children[i]
          if (!r) { r = el("bfsl-step", "div", steps); el("", "i", r); el("", "span", r) }
          const cls = "bfsl-step " + (s.state === "done" || s.state === "now" ? s.state : "next")
          if (r.className !== cls) r.className = cls
          if (r.lastChild.textContent !== String(s.text)) r.lastChild.textContent = String(s.text)
        })
      })
      put("tip", String(d.tip || ""), v => { tip.textContent = ""; if (v) { el("", "span", tip).textContent = "Tip: " + v } }) // a new element fades in
      put("image", String(d.image || ""), v => {
        pic.classList.remove("there")
        if (!v) return
        const image = new Image()
        image.onload = () => { if (was.image === v && !dead) paint(image) }
        image.src = v
      })
    }
    function away() {
      clearTimeout(timer)
      if (!on) return
      on = false
      box.classList.remove("on")
      if (opts.onShown) opts.onShown(false)
    }

    root.addEventListener("resize", resize)
    resize()
    return {
      feed(d) {
        if (dead || !d || typeof d !== "object") return
        if (!d.on) return away()
        if (!on) { on = true; was = {}; fill.style.transition = lamp.style.transition = "none"; draw(d); void fill.offsetWidth; fill.style.transition = lamp.style.transition = ""; box.classList.add("on"); if (opts.onShown) opts.onShown(true) }
        else draw(d)
        clearTimeout(timer)
        timer = setTimeout(away, opts.lost || LOST)
        if (opts.heard) opts.heard(Number(d.n) || 0)
      },
      resize,
      info: () => ({ on, part: was.part, text: was.text, tip: was.tip, steps: steps.children.length }),
      destroy() { away(); dead = true; root.removeEventListener("resize", resize); box.remove(); style.remove() },
    }
  }

  root.BeamForSpeedLoading = { create }
})(typeof window !== "undefined" ? window : globalThis)
