// Cards in a row, the chosen one in front: your cars, cars for sale, the crew, the rivals. One look for all of them.
// Plain JavaScript without any framework: the game page (ui/ui-vue/mods/beamforspeeddeck/index.js), the title menu and the preview
// (dev_tests/deck_preview.html) use this file. It only defines window.BeamForSpeedDeck. What it is fed with comes from beamforspeed/deck.lua.
//
//   const d = BeamForSpeedDeck.create(element, {fonts: "/ui/common/", send: (name, ...values) => {}, sound: name => {}, clear: true = nothing dark behind it})
//   d.feed({kind: "page", page, title, sub, cards, at, money, free, canBack, with})   d.feed({kind: "done" | "no" | "close"})   d.nav("focus_l", 1)   d.pad(true)   d.destroy()
//   card = {id, name, line, picture or icon + tone, n (a big number), tag, lock, dim, big, text, note, rows: [[label, value]], bars: [[label, 0..1, text, tone]],
//           heat, heatPart, heatName, after, actions: [{id, text, price, gain, off = why not, sure = asks once more}]}
//   It sends: ("act", card id, action id), ("back")
//
// Colours, type, shapes and icons come from window.BeamForSpeedStyle (load it first; the rules: dev_tests/DESIGN.md). 1080 points = the height of the screen, 12u below = 12 points.

;(function (root) {
  "use strict"

  const { min, max, round, abs } = Math
  const Style = root.BeamForSpeedStyle
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.keys(v).sort((a, b) => a - b).map(k => v[k]) : [])
  const cash = v => Style.sum(abs(v)) // dollars, or points in freeplay
  const esc = s => String(s === undefined || s === null ? "" : s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c])
  const url = s => String(s).split("/").map(encodeURIComponent).join("/")
  const TONES = { ink: "ink", good: "good", blue: "ice", ice: "ice", accent: "accent", caution: "caution", danger: "danger" }
  const heatTone = l => (l >= 8 ? "danger" : l >= 4 ? "caution" : "ink")
  // where a card stands: middle, turn, size, light. By how far it is from the chosen one
  const PLACE = [[0, 0, 1, 1], [400, 24, .86, .6], [690, 32, .76, .38], [900, 38, .66, 0]]
  const WAIT = 340, AGAIN = 130, SURE = 3500

  const STYLE = `
.bfsd{position:absolute;inset:0;overflow:hidden;cursor:default;outline:none;transition:opacity .16s}
.bfsd i{font-style:normal}.bfsd h2,.bfsd h3,.bfsd p{margin:0;font-weight:400}
.bfsd button{all:unset;box-sizing:border-box;cursor:pointer}.bfsd button::before{content:none!important}
.bfsd .shade{position:absolute;inset:0;background:radial-gradient(ellipse 64% 70% at 50% 42%,rgba(8,10,13,.70),rgba(8,10,13,.95) 100%)}.bfsd.clear .shade{display:none}
.bfsd .top{position:absolute;left:var(--side);top:56u;max-width:900u}
.bfsd .purse{position:absolute;right:var(--side);top:56u;text-align:right;white-space:nowrap}
.bfsd .purse b{font:400 30u/1.25 var(--race)}
.bfsd .with{display:flex;gap:10u;justify-content:flex-end;align-items:center;margin-top:12u;font-size:var(--t-small);color:var(--soft)}
.bfsd .with span{display:grid;place-items:center;width:36u;height:36u;border-radius:50%;background:rgba(244,246,248,.10);font-size:20u}
.bfsd .with small{display:block;font-size:var(--t-small)}
.bfsd .stage{position:absolute;left:0;right:0;top:168u;height:560u;perspective:1500u;perspective-origin:50% 46%}
.bfsd .card{position:absolute;left:50%;top:0;width:430u;height:540u;margin-left:-215u;border-radius:var(--r-panel);overflow:hidden;background:#0c0e12;cursor:pointer;transition:transform .2s var(--ease);will-change:transform}
.bfsd .card::before{content:"";position:absolute;inset:0;z-index:3;background:#08090c;opacity:var(--dark,0);pointer-events:none}
.bfsd .card.at{cursor:default;box-shadow:inset 0 -3u 0 0 var(--accent),0 24u 120u rgba(255,122,47,.34)}
.bfsd .card.at::after{content:"";position:absolute;inset:0;background:radial-gradient(ellipse 80% 40% at 50% 104%,rgba(255,122,47,.5),rgba(255,122,47,0) 100%);pointer-events:none}
.bfsd .pic{position:relative;height:330u;background:#12151a center/cover no-repeat;overflow:hidden}
.bfsd .pic.lamp{display:grid;place-items:center;font-size:120u;color:var(--c);background:radial-gradient(ellipse 52% 60% at 50% 52%,var(--g),transparent 100%),#0c0e12}
.bfsd .pic .num{position:absolute;left:24u;top:16u;font:400 92u/1 var(--race);text-shadow:0 2u 24u rgba(0,0,0,.8)}
.bfsd .dim .pic::before{content:"";position:absolute;inset:0;background:rgba(20,23,28,.62)}
.bfsd .hot{position:absolute;right:16u;top:16u;display:flex;align-items:center;gap:8u;height:34u;padding:0 14u 0 10u;border-radius:17u;background:rgba(8,10,13,.82);font:400 18u/1 var(--race);color:var(--c)}
.bfsd .hot .bf-icon{width:20u;height:20u}
.bfsd .card .tag{position:absolute;left:16u;bottom:16u;height:28u;border-radius:14u;padding:0 12u;font-size:var(--t-small);background:rgba(8,10,13,.82)}.bfsd .card .tag.on::before{content:"";width:8u;height:8u;border-radius:50%;background:var(--accent);margin-right:8u}
.bfsd .t{position:relative;z-index:1;padding:20u 24u}
.bfsd .t h3{font:400 26u/1.25 var(--race);text-transform:uppercase;overflow:hidden;display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2}.bfsd .t h3.long{font-size:21u}
.bfsd .t p{margin-top:8u;color:var(--soft);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.bfsd .t .big{position:absolute;left:24u;top:142u;font:400 26u/1.2 var(--race)}
.bfsd .t .lock{display:flex;gap:8u;align-items:center;color:var(--caution)}
.bfsd .deck{position:absolute;left:0;right:0;top:744u;height:148u;display:flex;justify-content:center;align-items:center;gap:52u;background:linear-gradient(90deg,rgba(8,10,13,0) 6%,rgba(8,10,13,.66) 24%,rgba(8,10,13,.66) 76%,rgba(8,10,13,0) 94%)}
.bfsd .deck .say{max-width:440u;line-height:1.35}.bfsd .deck .say.wide{max-width:900u;text-align:center}
.bfsd .deck .say small{display:block;margin-top:6u;font-size:var(--t-small);color:var(--soft)}
.bfsd .fact span{display:block;font-size:var(--t-small);color:var(--soft);margin-bottom:6u;white-space:nowrap}.bfsd .fact b{font:400 22u/1.2 var(--race);white-space:nowrap}
.bfsd .line{width:230u}.bfsd .line div:first-child{display:flex;justify-content:space-between;gap:16u;font-size:var(--t-small);color:var(--soft);margin-bottom:10u;white-space:nowrap}.bfsd .line div em{font-style:normal;color:var(--ink)}
.bfsd .lines{display:grid;grid-template-rows:auto auto;grid-auto-flow:column;gap:14u 40u}
.bfsd .heat{width:300u}.bfsd .heat div:first-child{display:flex;justify-content:space-between;align-items:baseline;margin-bottom:10u;font-size:var(--t-small);color:var(--soft)}.bfsd .heat b{font:400 20u/1.2 var(--race);color:var(--c)}
.bfsd .ten{display:flex;gap:4u}.bfsd .ten i{position:relative;flex:1;height:8u;border-radius:3u;background:var(--ghost);overflow:hidden}.bfsd .ten i::after{content:"";position:absolute;inset:0;background:var(--c);transform-origin:0 0;transform:scaleX(var(--p))}
.bfsd .ten i.off::after{opacity:.35}
.bfsd .do{position:absolute;left:0;right:0;top:908u;display:flex;justify-content:center;gap:16u}
.bfsd .do .bf-btn{min-width:230u;padding:0 26u;height:56u;cursor:pointer;transition:opacity var(--move)}
.bfsd .do .bf-btn em{font-style:normal;font-family:var(--race);font-size:19u}.bfsd .do .bf-btn .plus{color:var(--good)}
.bfsd .do .bf-btn.off{opacity:1;color:var(--faint);cursor:default}.bfsd .do .bf-btn.off em{color:var(--soft);font:400 var(--t-small)/1 var(--text)}
.bfsd .do .bf-btn.main.off{background:rgba(244,246,248,.08);color:var(--soft);text-transform:none;font-family:var(--text);box-shadow:none}
.bfsd .do .bf-btn.sure{background:var(--accent);color:var(--on-accent);box-shadow:0 0 56u rgba(255,122,47,.55)}.bfsd .do .sure .plus{color:inherit}
.bfsd .do.no{animation:bfsd-no .4s}@keyframes bfsd-no{0%,100%{transform:none}20%{transform:translateX(-9u)}50%{transform:translateX(7u)}75%{transform:translateX(-4u)}}
.bfsd .keys{position:absolute;left:var(--side);right:var(--side);bottom:40u;justify-content:flex-start}.bfsd .keys .many{margin-left:auto}
.bfsd .purse.done b{animation:bfsd-done .6s}@keyframes bfsd-done{30%{color:var(--accent)}}
`.replace(/(-?[\d.]+)u\b/g, "calc($1 * var(--u))")

  function create(host, opts) {
    opts = opts || {}
    const doc = host.ownerDocument, box = doc.createElement("div"), css = doc.createElement("style")
    css.textContent = (opts.clear ? "" : Style.CSS) + STYLE // clear: inside another page of ours, the shared part is there already
    box.className = "bf bfsd" + (opts.clear ? " clear" : "")
    box.innerHTML = `<div class="shade"></div><div class="top"><h1 class="bf-title"></h1><p class="bf-sub"></p></div><div class="purse"></div><div class="stage"></div><div class="deck"></div><div class="do"></div><div class="bf-keys keys"></div>`
    box.prepend(css)
    host.appendChild(box)
    const $ = s => box.querySelector(s), stage = $(".stage"), sound = n => opts.sound && opts.sound(n), send = (...v) => opts.send && opts.send(...v)
    let data = null, cards = [], els = [], at = 0, act = 0, low = false, pad = false, sure = null, sureOff = 0, dead = false, held = null, timer = 0
    const stick = {}

    function resize() { if (box.clientHeight) box.style.setProperty("--u", min(box.clientHeight / 1080, box.clientWidth / 1700) + "px") }
    const tone = t => { const k = TONES[t] || "ink"; return `--c:var(--${k});--g:rgba(${Style.RGB[k]},.30)` }
    const actions = () => list(cards[at] && cards[at].actions)

    function drawCard(c) {
      const el = doc.createElement("div"), hot = c.heat >= 1
      el.className = "card" + (c.dim || c.lock ? " dim" : "")
      const pic = c.picture ? `<div class="pic" style="background-image:url('${esc(url(c.picture))}')">` : `<div class="pic lamp" style="${tone(c.tone)}">${Style.svg(c.icon || "car")}`
      el.innerHTML = pic + (c.n ? `<span class="num">${esc(c.n)}</span>` : "") + `</div>` + (hot ? `<div class="hot" style="${tone(heatTone(c.heat))}">${Style.svg("heat")}${esc(c.heat)}</div>` : "") +
        `<div class="t"><h3 class="${String(c.name).length > 22 ? "long" : ""}">${esc(c.name)}</h3><p class="${c.lock ? "lock" : ""}">${esc(c.lock || c.line)}</p>${c.big ? `<div class="big">${esc(c.big)}</div>` : ""}</div>`
      if (c.tag) el.querySelector(".pic").insertAdjacentHTML("beforeend", `<span class="bf-tag tag on">${esc(c.tag)}</span>`)
      return el
    }
    function place() {
      els.forEach((el, i) => {
        const d = i - at, far = min(3, abs(d)), [x, turn, size, light] = PLACE[far], s = d < 0 ? -1 : 1
        el.classList.toggle("at", d === 0)
        el.style.transform = `translateX(calc(${x * s} * var(--u))) translateZ(calc(${-40 * far} * var(--u))) rotateY(${-turn * s}deg) scale(${size})`
        el.style.opacity = far > 2 ? 0 : 1
        el.style.pointerEvents = far > 2 ? "none" : ""
        el.style.setProperty("--dark", d ? 1 - (light || .3) : 0) // a dark sheet over it. A filter makes the browser draw the card a second time, in every picture
        el.style.zIndex = 9 - far
      })
    }
    function drawDeck() {
      const c = cards[at]
      if (!c) { $(".deck").innerHTML = ""; return }
      const facts = list(c.rows).map(list), bars = list(c.bars).map(list)
      let h = c.text || c.note ? `<div class="say ${facts.length || bars.length ? "" : "wide"}">${esc(c.text || "")}${c.note ? `<small>${esc(c.note)}</small>` : ""}</div>` : ""
      h += facts.map(r => `<div class="fact"><span>${esc(r[0])}</span><b>${esc(r[1])}</b></div>`).join("")
      if (bars.length) h += `<div class="lines">${bars.map(b => `<div class="line"><div><span>${esc(b[0])}</span>${b[2] ? `<em>${esc(b[2])}</em>` : ""}</div><div class="bf-bar"><i style="width:${round(100 * max(0, min(1, b[1])))}%;${b[3] ? `background:var(--${TONES[b[3]] || "ink"})` : ""}"></i></div></div>`).join("")}</div>`
      if (typeof c.heat === "number") {
        let ten = ""
        for (let i = 0; i < 10; i++) ten += `<i class="${typeof c.after === "number" && i >= c.after ? "off" : ""}" style="--p:${i < c.heat ? 1 : i === c.heat ? c.heatPart || 0 : 0}"></i>`
        h += `<div class="heat" style="${tone(heatTone(c.heat))}"><div><span>Car heat</span><b>${c.heat} ${esc(c.heatName || "")}</b></div><div class="ten">${ten}</div></div>`
      }
      $(".deck").innerHTML = h
    }
    function drawDo() {
      const l = actions()
      act = max(0, min(l.length - 1, act))
      $(".do").innerHTML = l.map((a, i) => {
        const ask = sure === a.id, mark = (i === act && (low || l.length === 1 || i === 0)), money = a.off ? `<em>${esc(a.off === true ? "" : a.off)}</em>` : a.price && !(data && data.free) ? `<em>${cash(a.price)}</em>` : a.gain ? `<em class="plus">+${cash(a.gain)}</em>` : ""
        return `<button class="bf-btn${i === 0 ? " main" : ""}${a.off ? " off" : ""}${ask ? " sure" : ""}${mark && (low ? i === act : i === 0) ? " at" : ""}" data-act="${i}">${esc(ask ? "Sure? Once more" : a.text)}${ask ? money : money}</button>`
      }).join("")
    }
    function drawKeys() {
      const k = pad ? { ok: "A", back: "B", lr: "D-pad", ud: "Down" } : { ok: "Enter", back: "Esc", lr: "← →", ud: "↓" }, l = [], n = actions()
      if (cards.length > 1 && !low) l.push([k.lr, "Look around"])
      if (low) l.push([k.lr, "Choose"])
      if (n[act] && !n[act].off) l.push([k.ok, n[act].text])
      if (n.length > 1 && !low) l.push([k.ud, "More"])
      l.push([k.back, data && data.canBack ? "Back" : "Close"])
      $(".keys").innerHTML = l.map(([a, b]) => `<span><b class="bf-key">${esc(a)}</b>${esc(b)}</span>`).join("") + (cards.length > 1 ? `<span class="many bf-num">${at + 1} of ${cards.length}</span>` : "")
    }
    function details() { drawDeck(); drawDo(); drawKeys() }
    function drawPage() {
      Style.unit(data.unit || "$")
      $(".bf-title").textContent = data.title || ""
      $(".bf-sub").textContent = data.sub || ""
      const w = data.with
      $(".purse").innerHTML = (data.free && data.unit !== "points" || data.money === undefined ? "" : `<b>${Style.sum(data.money || 0)}</b>`) + (w ? `<div class="with"><div>${esc(w.title)}${w.more ? `<small>${esc(w.more)}</small>` : ""}</div>${list(w.list).map(p => `<span style="${tone(p.tone)};color:var(--c)" title="${esc(p.name)}">${Style.svg(p.icon)}</span>`).join("")}</div>` : "")
      stage.replaceChildren(...(els = cards.map(drawCard)))
      place()
      details()
    }
    function calm() { sure = null; clearTimeout(sureOff) }
    function go(i, quiet) {
      i = max(0, min(cards.length - 1, i))
      if (i === at) return
      at = i; act = 0; low = false; calm()
      if (!quiet) sound("move")
      place(); details()
    }
    function no() { const d = $(".do"); d.classList.remove("no"); void d.offsetWidth; d.classList.add("no"); sound("no") }
    function run(i) {
      const a = actions()[i]
      if (!a) return
      act = i
      if (a.off) { calm(); drawDo(); return no() }
      if (a.sure && sure !== a.id) {
        calm(); sure = a.id
        sureOff = setTimeout(() => { if (!dead) { sure = null; drawDo() } }, SURE)
        sound("move")
        return drawDo()
      }
      calm()
      sound("ok")
      send("act", cards[at].id, a.id)
      if (!dead) drawDo()
    }

    function feed(d) {
      if (dead || !d) return
      if (d.kind === "page") {
        const same = data && data.page === d.page
        data = d; cards = list(d.cards)
        const to = typeof d.at === "string" ? cards.findIndex(c => c.id === d.at) : (d.at || 1) - 1
        const keepAct = same && to === at
        at = max(0, min(cards.length - 1, to < 0 ? at : to))
        if (!keepAct) { act = 0; low = false }
        calm()
        drawPage()
      } else if (d.kind === "no") no()
      else if (d.kind === "done") { const p = $(".purse"); p.classList.remove("done"); void p.offsetWidth; p.classList.add("done") }
      else if (d.kind === "close") box.style.opacity = 0
    }

    function press(name) {
      const n = actions().length
      if (name === "focus_l" || name === "focus_r") {
        const s = name === "focus_l" ? -1 : 1
        if (low) { const to = max(0, min(n - 1, act + s)); if (to !== act) { act = to; calm(); sound("move"); drawDo(); drawKeys() } } else go(at + s)
      } else if (name === "tab_l" || name === "tab_r") go(at + (name === "tab_l" ? -1 : 1))
      else if (name === "focus_d") { if (!low && n > 1) { low = true; act = 1; calm(); sound("move"); drawDo(); drawKeys() } }
      else if (name === "focus_u") { if (low) { low = false; act = 0; calm(); sound("move"); drawDo(); drawKeys() } }
      else if (name === "ok") run(low ? act : 0)
      else if (name === "back" || name === "menu") {
        sound("back")
        if (sure) { calm(); drawDo() } else if (low) { low = false; act = 0; drawDo(); drawKeys() } else send("back")
      } else return false
      return true
    }
    function let_() { held = null; clearTimeout(timer) }
    function nav(name, value) {
      if (dead) return false
      if (name === "focus_lr" || name === "focus_ud") {
        for (const [n, want] of name === "focus_lr" ? [["focus_l", value < -.5], ["focus_r", value > .5]] : [["focus_u", value > .5], ["focus_d", value < -.5]])
          if (!!stick[n] !== want) { stick[n] = want; nav(n, want ? 1 : 0) }
        return true
      }
      if (!value) { if (held === name) let_(); return true }
      if (held === name) return true
      let_()
      const ok = press(name)
      if (ok && !dead && /^focus_[lr]$/.test(name)) {
        held = name
        const again = () => { if (dead || held !== name) return; press(name); timer = setTimeout(again, AGAIN) }
        timer = setTimeout(again, WAIT)
      }
      return ok
    }

    box.addEventListener("click", e => {
      const b = e.target.closest("[data-act]"), c = e.target.closest(".card")
      if (b) { low = +b.dataset.act > 0; act = +b.dataset.act; run(act); if (!dead) drawKeys() } else if (c) go(els.indexOf(c))
    })
    let rolled = 0
    box.addEventListener("wheel", e => { const t = Date.now(); if (t - rolled > 90 && abs(e.deltaY || e.deltaX) > 2) { rolled = t; go(at + ((e.deltaY || e.deltaX) > 0 ? 1 : -1)) } }, { passive: true })
    const watcher = new ResizeObserver(resize) // it may be made before it is on the screen
    watcher.observe(box)
    resize()
    if (opts.fonts) Style.fonts(opts.fonts)
    return {
      feed, nav, element: box, pad: yes => { if (pad !== yes) { pad = yes; if (data) drawKeys() } },
      info: () => ({ at, act, low, sure, page: data && data.page, n: cards.length }), // for dev_tests
      destroy() { dead = true; let_(); clearTimeout(sureOff); watcher.disconnect(); box.remove() },
    }
  }

  root.BeamForSpeedDeck = { create }
})(window)
