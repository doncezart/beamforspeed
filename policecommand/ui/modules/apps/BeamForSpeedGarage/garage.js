// The screen of the tuning garage of Beam for Speed. The car itself is drawn by the game behind it: this page is see-through.
// Plain JavaScript without any framework: the game page (ui/ui-vue/mods/beamforspeedgarage/index.js) and the preview (dev_tests/garage_preview.html)
// use this file. It only defines window.BeamForSpeedGarage. What it is fed with comes from beamforspeed/tuning.lua, send().
//
//   const g = BeamForSpeedGarage.create(element, {fonts: "/ui/common/", send: (name, ...values) => {}, sound: name => {}})
//   g.feed({kind: "state" | "list" | "mark" | "load" | "paid" | "no" | "close", ...})   g.nav("focus_l", 1)   g.pad(true)   g.destroy()
//
// Colours, type, shapes and the shared icons come from window.BeamForSpeedStyle (load it first; the rules: dev_tests/DESIGN.md).
// Sizes are points, 1080 points = the height of the screen: 12u in the CSS below means 12 points.
//
// The page: title and car top left, money and basket top right, the parts at the left, the figures of the car at the right,
// the categories in one row at the bottom with the basket at its end, the keys under it. The middle belongs to the car.

;(function (root) {
  "use strict"

  const { min, max, round, floor, abs } = Math
  const Style = root.BeamForSpeedStyle
  const clamp = (v, a, b) => (v < a ? a : v > b ? b : v)
  const list = v => (Array.isArray(v) ? v : v && typeof v === "object" ? Object.keys(v).sort((a, b) => a - b).map(k => v[k]) : [])
  const cash = v => String(round(abs(v))).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  const esc = s => String(s === undefined || s === null ? "" : s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c])
  // numbers that run: every digit has a cell of the same width
  const digits = s => String(s).split("").map(c => `<i class="${/\d/.test(c) ? "d" : "p"}">${c}</i>`).join("")
  const pt = n => `calc(${n} * var(--u))` // so many points

  // The signs of the categories, drawn like the shared ones: 24 x 24, line 2, round ends. s = line, f = filled. What the game shows elsewhere too is taken from there
  const ICONS = {
    paint: Style.ICON.spray, pay: Style.ICON.cart, check: Style.ICON.check,
    vinyl: { s: "M6 4h12a2 2 0 0 1 2 2v8l-6 6H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z M20 14h-4a2 2 0 0 0-2 2v4 M8 13.500 13.500 8" },
    bumpers: { s: "M3 7.500h18l-1 7.300a2.500 2.500 0 0 1-2.500 2.200h-11A2.500 2.500 0 0 1 4 14.800Z M9 12.500h6" },
    hood: { s: "M4.500 19.500 6.200 8A3.500 3.500 0 0 1 9.700 5h4.600a3.500 3.500 0 0 1 3.500 3l1.700 11.500Z M10 10v4.500 M14 10v4.500" },
    spoiler: { s: "M3 5v4.500 M21 5v4.500 M3 7h18 M8 7v6.500 M16 7v6.500 M3.500 19c2-3.500 4.800-5.200 8.500-5.200s6.500 1.700 8.500 5.200" },
    body: { s: "M4.800 16.500H3v-3.700l3.200-1.100L9 7.500h6l3.200 4.200 2.800 1v3.800h-1.800 M9.700 16.500h4.600 M7.200 14.300a2.200 2.200 0 1 0 .01 0Z M16.800 14.300a2.200 2.200 0 1 0 .01 0Z" },
    lights: { s: "M12.500 5.500c5 0 8 2.600 8 6.500s-3 6.500-8 6.500c-1.500-4.200-1.500-8.800 0-13Z M8.200 7.500 3.500 6.200 M7.500 12h-4 M8.200 16.500l-4.700 1.300" },
    details: { s: "M4 7.500a2 2 0 0 1 2-2h8.500c3.300 0 5.500 2.200 5.500 5.500v1.500a2.500 2.500 0 0 1-2.500 2.500H8.500A4.500 4.500 0 0 1 4 10.500Z M9.500 15v2.500a2 2 0 0 0 2 2h3" }, // a mirror
    wheels: { s: "M12 3a9 9 0 1 0 .01 0Z M12 3.500v6 M20.300 9.300l-5.900 1.900 M17.100 19 13.500 14 M6.900 19l3.600-5 M3.700 9.300l5.900 1.900", f: "M12 9.200a2.800 2.800 0 1 0 .01 0Z" },
    tyres: { s: "M9 3h6a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3H9a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3Z M9.500 7 12 8.800 14.500 7 M9.500 11.500l2.500 1.800 2.500-1.800 M9.500 16l2.500 1.800 2.500-1.800" },
    engine: { s: "M6.500 10H9l1.500-2h4.300l2.200 2.500h1.500V9H21v8h-2.500v-1.500H17L15 18H9.800l-3.300-2.700Z M3 9.800v6 M3 12.800h3.500 M9.800 4.800h5.700 M12.600 4.800V8" },
    turbo: { s: "M20.500 4.500H11.500a8 8 0 1 0 8 8V9.500h1Z M11.500 9.700a2.800 2.800 0 1 0 .01 0Z" },
    exhaust: { s: "M2.500 6.500h1.200a2 2 0 0 1 2 2V10 M7.700 10h7.600a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H7.700a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2Z M17.300 15h4.200 M20 11.500c1.400-1.200-.4-2.300 1-3.500" },
    nitrous: { s: "M8 10.500a4 4 0 0 1 8 0V19a2 2 0 0 1-2 2h-4a2 2 0 0 1-2-2Z M12 6.500V3.200 M9.500 3.200h5 M8 13.500h8" },
    gearbox: { s: "M5.500 5v14 M12 5v14 M18.500 5v7h-13" },
    suspension: { s: "M7.500 3.500h9 M7.500 20.500h9 M12 3.500V6l4.500 1.500-9 3 9 3-9 3L12 18v2.500" },
    brakes: { s: "M11.500 4.500a8 8 0 1 0 8 8 M11.500 10a2.500 2.500 0 1 0 .01 0Z M15 3.200A9.500 9.500 0 0 1 20.800 9l-3.700 1.300a5.600 5.600 0 0 0-3.400-3.400Z" },
    weight: { s: "M8.800 8.500a3.200 3.200 0 1 1 6.400 0 M6.500 8.500h11L20 20H4Z" },
    setup: { s: "M4 7.500h7 M17 7.500h3 M14 4.700a2.800 2.800 0 1 0 .01 0Z M4 16.500h3 M13 16.500h7 M10 13.700a2.800 2.800 0 1 0 .01 0Z" },
  }
  const icon = id => { const g = ICONS[id] || ICONS.details; return `<svg class="bf-icon" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${g.s ? `<path d="${g.s}"/>` : ""}${g.f ? `<path d="${g.f}" fill="currentColor" stroke="none"/>` : ""}</svg>` }
  const GROUPS = { LOOKS: "Looks", POWER: "Performance", SETUP: "" } // Setup is alone in its group: its own name says it all

  const COLORS = [ // name, r, g, b
    ["Arctic white", 0.963, 0.968, 0.972], ["Silver", 0.805, 0.822, 0.839], ["Steel grey", 0.579, 0.604, 0.629], ["Graphite", 0.381, 0.396, 0.422], ["Night black", 0.148, 0.153, 0.169], ["Sand", 0.805, 0.743, 0.629],
    ["Race red", 0.872, 0.169, 0.169], ["Blood red", 0.596, 0.123, 0.169], ["Burnt orange", 0.929, 0.492, 0.123], ["Sunset", 1, 0.644, 0.169], ["Taxi yellow", 0.977, 0.805, 0.169], ["Lemon", 0.968, 0.953, 0.351],
    ["Acid green", 0.674, 0.929, 0.232], ["Grass", 0.278, 0.674, 0.317], ["British green", 0.123, 0.396, 0.278], ["Mint", 0.604, 0.893, 0.781], ["Turquoise", 0.169, 0.762, 0.768], ["Petrol", 0.123, 0.481, 0.542],
    ["Sky", 0.533, 0.781, 0.953], ["Rally blue", 0.169, 0.47, 0.861], ["Midnight blue", 0.123, 0.218, 0.447], ["Violet", 0.513, 0.278, 0.762], ["Plum", 0.481, 0.169, 0.435], ["Hot pink", 0.968, 0.335, 0.674],
  ]
  const FINISH = [["Gloss", .1, .22], ["Metallic", .75, .32], ["Pearl", .45, .15], ["Satin", .5, .55], ["Matte", .05, .85], ["Chrome", 1, .04]]
  const COLS = 6
  const css = c => "rgb(" + [c[1], c[2], c[3]].map(v => round(255 * clamp(v, 0, 1))).join(",") + ")"

  const BARS = [["speed", "Top speed"], ["accel", "Acceleration"], ["handling", "Handling"], ["brakes", "Braking"], ["tough", "Toughness"]]
  const NOTES = { load: "Hold still a moment: this one is being fetched", later: "You will see it when you leave the garage", vinyl: "Fit it to see it on the car", none: "Nothing to see from outside" }

  const HIGH = 48, SHOWN = 10 // one row, and how many are to be seen
  const SLIDE = 56, LABEL = 36, MOST = 596 // the setup page: one slider, the name of a group, and how high the list may get

  const STYLE = `
.bfsg{--lift:rgba(244,246,248,.10);--lift-high:rgba(244,246,248,.18);--dim:rgba(244,246,248,.86);position:absolute;inset:0;overflow:hidden;cursor:default;outline:none}
.bfsg i{font-style:normal}
.bfsg button{all:unset;box-sizing:border-box;cursor:pointer}.bfsg button::before{content:none!important} /* the game draws an orange frame there around what it thinks has the focus */
.bfsg .keys .bf-key{text-transform:none}
.bfsg .shade{position:absolute;inset:0;pointer-events:none;background:radial-gradient(ellipse 58% 70% at 50% 50%,rgba(8,10,13,0) 40%,rgba(8,10,13,.62) 88%,rgba(8,10,13,.84) 112%),linear-gradient(0deg,rgba(8,10,13,.86),rgba(8,10,13,0) 26%)} /* the car stands in the light, the edges are close and dark */
.bfsg .ui{position:absolute;inset:0;perspective:1600u;perspective-origin:50% 48%}

.bfsg .brand{position:absolute;left:var(--side);top:56u}
.bfsg .money{position:absolute;right:var(--side);top:56u;text-align:right;white-space:nowrap}
.bfsg .money .now{font:400 30u/1.25 var(--race)}.bfsg .money .now i{width:auto}.bfsg .money .now i.p{width:auto;padding:0 .05em}
.bfsg .money .less{margin-top:6u;color:var(--soft);opacity:0;transition:opacity var(--move)}.bfsg .money .less.on{opacity:1}
.bfsg .money .less b{font-family:var(--strong);font-weight:400;color:var(--ink);margin-left:8u}.bfsg .money .less.short b{color:var(--caution)}
.bfsg .money.no .now{animation:bfsg-no .5s}
@keyframes bfsg-no{0%,100%{transform:none}15%{transform:translateX(-10u);color:var(--danger)}35%{transform:translateX(8u)}55%{transform:translateX(-6u)}75%{transform:translateX(4u);color:var(--danger)}}

.bfsg .panel{position:absolute;left:var(--side);top:152u;width:464u;transform:rotateY(9deg);transform-origin:0 50%;transition:opacity var(--move),transform var(--move) var(--ease)}
.bfsg .panel.off{opacity:0;transform:translateX(-12u) rotateY(16deg);pointer-events:none}
.bfsg .sheet{padding:24u 12u 12u}
.bfsg .head{display:flex;align-items:baseline;justify-content:space-between;margin:0 12u 16u}
.bfsg .head h2{margin:0;font:400 20u/1.3 var(--race);text-transform:uppercase}
.bfsg .head span{font-size:var(--t-small);color:var(--soft)}
.bfsg .tabs{overflow:hidden;margin-bottom:12u}
.bfsg .tabs div{display:flex;width:max-content;transition:transform var(--move) var(--ease)}
.bfsg .tab{height:36u;padding:0 12u;border-radius:var(--r-control);font-size:var(--t-small);line-height:36u;color:var(--soft);white-space:nowrap}
.bfsg .tab:hover{color:var(--ink)}.bfsg .tab.is{color:var(--ink);background:var(--lift-high)}
.bfsg .list{position:relative}
.bfsg .rows{position:relative;overflow:hidden}
.bfsg .rail{position:absolute;left:0;right:0;top:0;transition:transform var(--move) var(--ease)}
.bfsg .row{position:absolute;left:0;right:0;height:${HIGH - 2}u;display:flex;align-items:center;gap:10u;padding:0 12u;border-radius:var(--r-control);cursor:pointer}
.bfsg .row:hover{background:rgba(244,246,248,.05)}
.bfsg .row .name{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.bfsg .row .name.long{font-size:var(--t-small);line-height:1.2;white-space:normal;display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2}
.bfsg .row .inch,.bfsg .row .tag{font-size:var(--t-small);color:var(--soft);white-space:nowrap}
.bfsg .row .cost{font-family:var(--strong);font-variant-numeric:tabular-nums;white-space:nowrap}
.bfsg .row.poor .cost{color:var(--faint)}
.bfsg .row.chosen{background:var(--lift)}.bfsg .row .bf-icon{margin:0 -2u 0 -4u}
.bfsg .row.at{background:var(--lit);box-shadow:var(--lit-edge)}
.bfsg .row.at .inch,.bfsg .row.at .tag,.bfsg .row.at small,.bfsg .row.at.poor .cost,.bfsg .row.sl.at .t small{color:var(--dim)}
.bfsg .bar{position:absolute;right:-8u;width:4u;top:0;border-radius:2u;background:var(--lift-high)}
.bfsg .note{display:inline-flex;align-items:center;gap:10u;height:36u;margin-top:8u;padding:0 14u;border-radius:18u;font-size:var(--t-small);background:var(--glass);opacity:0;transition:opacity var(--move)}
.bfsg .note.on{opacity:1}
.bfsg .note::before{content:"";width:8u;height:8u;border-radius:50%;background:var(--ice)}
.bfsg .note.load::before{background:none;width:14u;height:14u;border:2u solid var(--ghost);border-top-color:var(--accent);animation:bfsg-turn .8s linear infinite}
@keyframes bfsg-turn{to{transform:rotate(360deg)}}

.bfsg .finish{display:grid;grid-template-columns:repeat(3,1fr);gap:4u;padding:4u;border-radius:12u;background:var(--lift);margin:0 12u 24u}
.bfsg .finish button{height:36u;line-height:36u;text-align:center;border-radius:var(--r-control);font-size:var(--t-small);color:var(--soft)}
.bfsg .finish button:hover{color:var(--ink)}
.bfsg .finish .is{background:var(--lift-high);color:var(--ink)}.bfsg .finish .at,.bfsg .finish .at:hover{background:var(--lit);box-shadow:var(--lit-edge);color:var(--ink)}
.bfsg .grid{display:grid;grid-template-columns:repeat(6,48u);justify-content:space-between;row-gap:20u;margin:0 12u}
.bfsg .sw{display:grid;place-items:center;height:48u;border-radius:50%;cursor:pointer;box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
.bfsg .sw.at{outline:3u solid var(--ink);outline-offset:4u;box-shadow:inset 0 0 0 1px rgba(255,255,255,.22),0 0 34u 8u rgba(255,240,230,.32)}
.bfsg .colour{display:flex;justify-content:space-between;margin:24u 12u 12u}.bfsg .colour b{font-family:var(--strong);font-weight:400}

.bfsg .group{position:absolute;left:12u;height:${LABEL}u;display:flex;align-items:flex-end;padding-bottom:6u}
.bfsg .row.sl{display:block;height:${SLIDE - 2}u;padding:7u 12u 0}
.bfsg .sl .t{display:flex;justify-content:space-between;align-items:baseline}
.bfsg .sl .t b{font-weight:400}.bfsg .sl .t small{font:400 var(--t-small)/1 var(--text);color:var(--soft);margin-left:6u}.bfsg .sl .t .deg{font-size:inherit;margin-left:1u}
.bfsg .sl .line{position:relative;height:4u;margin:9u 0 0}
.bfsg .sl .line::before{content:"";position:absolute;inset:0;border-radius:2u;background:currentColor;opacity:.2}
.bfsg .sl .line::after{content:"";position:absolute;left:0;right:0;top:-12u;bottom:-10u}
.bfsg .sl .line i{position:absolute;top:0;bottom:0;left:0;border-radius:2u;background:currentColor}
.bfsg .sl .line s{position:absolute;top:-4u;width:2u;height:12u;margin-left:-1u;border-radius:1u;background:currentColor;opacity:.5}
.bfsg .sl .line b{position:absolute;top:-6u;width:16u;height:16u;margin-left:-8u;border-radius:50%;background:currentColor}

.bfsg .stats{position:absolute;right:var(--side);top:152u;width:360u;padding:24u 24u 20u;transform:rotateY(-11deg);transform-origin:100% 50%;transition:opacity var(--move)}
.bfsg .stats.off{opacity:0}
.bfsg .stats h2{margin:0 0 16u;font:400 20u/1.3 var(--race);text-transform:uppercase}
.bfsg .stat{margin-bottom:16u}
.bfsg .stat span{display:flex;justify-content:space-between;font-size:var(--t-small);color:var(--soft);margin-bottom:6u}
.bfsg .stats em{font:400 var(--t-small)/1.3 var(--strong);font-variant-numeric:tabular-nums}
.bfsg .stat .bf-bar i,.bfsg .stat .bf-bar b{position:absolute;inset:0;transform-origin:0 0;transition:transform .28s var(--ease)}
.bfsg .stat .bf-bar b.bf-up{background:var(--good)}.bfsg .stat .bf-bar b.bf-down{background:var(--danger)}.bfsg .stat .bf-bar{height:5u}
.bfsg .facts{margin-top:24u}
.bfsg .fact{display:grid;grid-template-columns:1fr auto 92u;align-items:baseline;height:32u}
.bfsg .fact span{font-size:var(--t-small);color:var(--soft)}
.bfsg .fact b{text-align:right;font-weight:400;font-family:var(--strong);font-variant-numeric:tabular-nums}
.bfsg .fact small{font:400 var(--t-small)/1 var(--text);color:var(--soft);margin-left:5u}

.bfsg .cats.bf-panel{background:linear-gradient(90deg,rgba(8,10,13,0),rgba(8,10,13,.72) 9%,rgba(8,10,13,.72) 91%,rgba(8,10,13,0))}
.bfsg .cats{position:absolute;left:50%;transform:translateX(-50%) rotateX(5deg);transform-origin:50% 100%;max-width:calc(100% - 2 * var(--side));bottom:97u;display:flex;padding:36u 40u 10u;transition:opacity var(--move)}
.bfsg .cats:empty{display:none}
.bfsg .cat{position:relative;width:120u;min-width:0;height:76u;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:8u;border-radius:var(--r-control);color:var(--soft)}
.bfsg .cat .bf-icon{width:28u;height:28u}
.bfsg .cat span{font-size:var(--t-note);line-height:1.2;white-space:nowrap}
.bfsg .cat:hover{color:var(--ink);background:rgba(244,246,248,.05)}
.bfsg .cat.is{color:var(--ink);background:radial-gradient(ellipse 60% 60% at 50% 100%,rgba(244,246,248,.22),rgba(244,246,248,0) 100%)}
.bfsg .cat.at{color:var(--ink);background:radial-gradient(ellipse 74% 100% at 50% 104%,rgba(255,122,47,.80),rgba(255,122,47,.22) 55%,rgba(255,122,47,0) 100%);box-shadow:inset 0 -3u 0 0 var(--accent),0 14u 50u rgba(255,122,47,.28)}
.bfsg .cat.at .bf-icon{filter:drop-shadow(0 0 10u rgba(255,170,110,.75))}
.bfsg .cat.new::after{content:"";position:absolute;right:9u;top:9u;width:8u;height:8u;border-radius:50%;background:var(--good);box-shadow:0 0 14u 3u rgba(61,220,132,.6)}
.bfsg .cat.first{margin-left:20u}
.bfsg .cat .g{position:absolute;left:12u;top:-25u;font-size:var(--t-note);line-height:1.2;color:var(--soft);white-space:nowrap;pointer-events:none}
.bfsg .cat.pay{flex:none;width:136u;margin-left:20u}
.bfsg .cat.pay b{font:400 19u/28u var(--race);white-space:nowrap}
.bfsg .cat.pay.none{color:var(--faint)}.bfsg .cat.pay.none.at{color:var(--ink)}
.bfsg .cat.pay.full{background:var(--accent);color:var(--on-accent)}
.bfsg .cat.pay.full.at{background:radial-gradient(ellipse 60% 120% at 50% 0%,#ffb27f,var(--accent) 100%);box-shadow:0 0 56u rgba(255,122,47,.6)}
.bfsg .keys{position:absolute;left:var(--side);bottom:48u;height:25u}
.bfsg .keys p{margin:0;gap:4u}.bfsg .keys p span:last-child{margin-left:4u}

.bfsg .veil{position:absolute;inset:0;background:rgba(8,10,13,.62);display:grid;place-items:center;opacity:0;pointer-events:none;transition:opacity var(--move)}
.bfsg .veil.on{opacity:1;pointer-events:auto}
.bfsg.asking .panel,.bfsg.asking .stats,.bfsg.asking .cats{opacity:0;pointer-events:none}
.bfsg .card{width:576u}
.bfsg .card p{margin:8u 0 0;color:var(--soft)}
.bfsg .card ul{list-style:none;margin:24u 0 0;padding:0}
.bfsg .card li{display:flex;justify-content:space-between;gap:16u;height:32u;line-height:32u}.bfsg .card li span{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
.bfsg .card li b{font-family:var(--strong);font-weight:400;font-variant-numeric:tabular-nums}
.bfsg .card li.more{color:var(--soft)}
.bfsg .card li.sum{margin-top:12u;padding-top:12u;height:auto;border-top:1px solid var(--line);font:400 21u/32u var(--race)}
.bfsg .card .do{display:flex;gap:16u;margin-top:32u}.bfsg .card .do .bf-btn{flex:1 1 auto;padding:0 16u}
.bfsg .card .do .bf-btn:not(.main):not(.at):not(.off):hover{background:rgba(244,246,248,.16)}

.bfsg .bought{position:absolute;left:50%;top:152u;display:flex;align-items:center;gap:20u;padding:20u 48u 20u 34u;background:radial-gradient(ellipse 60% 150% at 18% 50%,rgba(61,220,132,.42),rgba(61,220,132,0) 100%),rgba(8,10,13,.84);transform:translate(-50%,0);opacity:0;pointer-events:none}
.bfsg .bought.on{animation:bfsg-got 1.9s var(--ease)}
.bfsg .bought .bf-icon{width:48u;height:48u;color:var(--good)}
.bfsg .bought b{display:block;font:400 27u/1.25 var(--race);text-transform:uppercase}.bfsg .bought span{display:block;color:var(--soft);margin-top:2u}
@keyframes bfsg-got{0%{opacity:0;transform:translate(-50%,12u)}10%,82%{opacity:1;transform:translate(-50%,0)}100%{opacity:0;transform:translate(-50%,0)}}

.bfsg .black{position:absolute;inset:0;background:var(--page);opacity:0;pointer-events:none;transition:opacity .3s}
.bfsg .black.on{opacity:1;pointer-events:auto}
.bfsg .black .bf-logo{position:absolute;left:var(--side);top:var(--side)}
.bfsg .black section{position:absolute;left:var(--side);bottom:var(--side);right:var(--side)}
.bfsg .black section span{display:block;white-space:nowrap;color:var(--soft);margin-top:6u}
.bfsg .black .bf-bar{margin-top:18u;height:8u}.bfsg .black .bf-bar i{width:100%;background:var(--accent);transform:scaleX(0);transform-origin:0 0;transition:transform .2s linear}
@media (prefers-reduced-motion:reduce){.bfsg *,.bfsg *::before{animation-duration:.01s!important;transition-duration:.01s!important}.bfsg .bought.on{animation-duration:1.9s!important}}
`.replace(/(-?\d*\.?\d+)u\b/g, (all, n) => pt(n))
  const TIPS = ["Lighter cars stop sooner and turn better.", "Good tyres help more than any brake.", "What you bought once for this car stays yours.", "You only pay when you buy. Looking is free.", "Bigger wheels need other tyres: they come with them."]

  function create(host, opts) {
    opts = opts || {}
    const say = opts.send || (() => {}), sound = opts.sound || (() => {})
    const box = document.createElement("div")
    box.className = "bf bfsg"
    box.tabIndex = -1
    box.innerHTML = `<style>${Style.CSS}${STYLE}</style><div class="ui"><div class="shade"></div>
<div class="panel off"></div><div class="stats bf-panel off"></div><div class="cats bf-panel"></div>
<div class="veil"><div class="card bf-dialog"></div></div>
<div class="brand"><h1 class="bf-title">Garage</h1><p class="bf-sub"></p></div><div class="money"><div class="now bf-num"></div><div class="less"></div></div><div class="keys bf-keys"></div></div>
<div class="bought bf-panel">${icon("check")}<div><b>Bought</b><span></span></div></div>
<div class="black on"><div class="bf-logo"><b>Beam for</b><strong>Speed</strong></div><section><b class="bf-title"></b><span></span><div class="bf-bar"><i></i></div></section></div>`
    host.appendChild(box)
    const $ = q => box.querySelector(q)
    const el = { name: $(".brand .bf-sub"), money: $(".money"), now: $(".money .now"), less: $(".money .less"), panel: $(".panel"), stats: $(".stats"), cats: $(".cats"), keys: $(".keys"), veil: $(".veil"), card: $(".card"), black: $(".black"), word: $(".black section b"), tip: $(".black section span"), load: $(".black .bf-bar i"), bought: $(".bought"), price: $(".bought span") }

    let S = null, L = null, M = null // state, list, mark: what Lua said last
    let zone = "cats", tile = 0, part = 0, row = 0, askAt = 0, finish = 1, swatch = 6, onFinish = false, pad = false
    let money = null, dead = false, raf = 0, last = 0, wasCat = null, wasSlot = null, dialog = "", tipAt = 0
    const held = {}, stick = { x: 0, y: 0, lr: 0, ud: 0, subtab_l: 0, subtab_r: 0 }

    function resize() {
      const W = host.clientWidth || root.innerWidth, H = host.clientHeight || root.innerHeight
      box.style.setProperty("--u", min(H / 1080, W / 1860) + "px") // narrower than that, and the names under the signs would touch
      slideTabs()
    }

    const cats = () => (S ? list(S.cats) : [])
    const items = () => (L ? list(L.items) : [])
    const item = () => items()[part]
    const options = () => (item() ? item()._o || (item()._o = list(item().options)) : [])
    const open = () => S && !S.black && S.phase === "look"
    const isPaint = () => L && L.cat === "paint", isSetup = () => L && L.cat === "setup"

    // ---- drawing -------------------------------------------------------------------------------------------------

    function drawMoney() { el.now.innerHTML = "$" + digits(cash(money || 0)) }

    function drawCats() {
      const all = cats(), any = all.some(c => c.changed), lines = S && S.bill ? list(S.bill.lines).length : 0, total = S && S.bill ? S.bill.total : 0
      let group = null, html = ""
      all.forEach((c, i) => {
        const first = c.group !== group, name = first ? (GROUPS[c.group] === undefined ? Style.calm(c.group) : GROUPS[c.group]) : ""
        html += `<button class="cat${first && group ? " first" : ""}${c.id === S.cat ? " is" : ""}${zone === "cats" && i === tile ? " at" : ""}${c.changed ? " new" : ""}" data-cat="${i}">${name ? `<div class="g">${esc(name)}</div>` : ""}${icon(c.id)}<span>${esc(c.name)}</span></button>`
        group = c.group
      })
      // the basket: looks like one more category until something is in it, then it is the one orange thing
      if (all.length) html += `<button class="cat pay${any ? " full" : " none"}${zone === "cats" && tile === all.length ? " at" : ""}" data-cat="${all.length}">${any && total > 0 && !S.free ? `<b>$${cash(total)}</b>` : icon(any ? "check" : "pay")}<span>${any ? (lines ? (S.free ? "Keep " : "Buy ") + lines + (lines === 1 ? " part" : " parts") : "Keep it") : "Nothing new"}</span></button>`
      el.cats.innerHTML = html
      const cost = S && !S.free && total > 0
      if (cost) el.less.innerHTML = `In the basket<b>$${cash(total)}</b>`
      el.less.classList.toggle("on", !!cost)
      el.less.classList.toggle("short", !!cost && total > S.money)
    }

    const head = (title, side) => `<div class="head"><h2>${esc(title)}</h2>${side ? `<span>${esc(side)}</span>` : ""}</div>`

    function drawPanel() {
      const c = cats().find(c => c.id === (S && S.cat))
      el.panel.classList.toggle("off", !L || !c)
      if (!L || !c) return
      if (isPaint()) return drawPaint()
      if (isSetup()) return drawSetup()
      const it = item(), all = items()
      let html = head(c.name, !it ? "" : all.length > 1 ? `${part + 1} of ${all.length}` : it.name.toLowerCase() === c.name.toLowerCase() ? "" : it.name)
      if (it) {
        if (all.length > 1) html += `<div class="tabs"><div>${all.map((t, i) => `<button class="tab${i === part ? " is" : ""}" data-slot="${i}">${esc(t.name)}</button>`).join("")}</div></div>`
        html += `<div class="list"><div class="rows" style="height:${pt(HIGH * min(SHOWN, options().length))}"><div class="rail"></div></div></div>`
      }
      el.panel.innerHTML = `<div class="sheet bf-panel">${html}</div><div class="note"><span></span></div>`
      slideTabs(); drawRows(); drawNote()
    }

    let tabsAt = 0
    function slideTabs() { // the chosen place on the car is always to be seen; where the row goes on, it fades out
      const tabs = el.panel.querySelector(".tabs")
      if (!tabs) return
      const line = tabs.firstChild, on = line.querySelector(".is"), wide = tabs.clientWidth, most = max(0, line.offsetWidth - wide)
      line.style.transition = "none"; line.style.transform = `translateX(${-min(tabsAt, most)}px)`; void line.offsetWidth; line.style.transition = ""
      tabsAt = on ? clamp(on.offsetLeft + on.offsetWidth / 2 - wide / 2, 0, most) : 0
      line.style.transform = `translateX(${-tabsAt}px)`
      tabs.style.webkitMaskImage = most ? `linear-gradient(90deg,${tabsAt > 1 ? "transparent,#000 14%" : "#000"},${tabsAt < most - 1 ? "#000 86%,transparent" : "#000"})` : ""
    }

    let top = 0
    function drawRows() { // only the rows one can see: there are cars with 450 wheels
      const rail = el.panel.querySelector(".rail")
      if (!rail) return
      const o = options(), it = item()
      const here = row
      if (here < top + 1) top = here - 1
      if (here > top + SHOWN - 2) top = here - SHOWN + 2
      top = clamp(top, 0, max(0, o.length - SHOWN))
      const from = max(0, floor(top) - 3), to = min(o.length, floor(top) + SHOWN + 3)
      let html = ""
      for (let i = from; i < to; i++) {
        const p = o[i], chosen = i + 1 === it.chosen, fitted = i + 1 === it.fitted, own = p.own || fitted, name = String(p.name)
        const cost = chosen ? `<span class="tag">${fitted ? "Fitted" : "Chosen"}</span>${icon("check")}` : own ? `<span class="tag">${name === "None" ? "" : "Yours"}</span>` : S && S.free ? "" : `<span class="cost">$${cash(p.price)}</span>`
        html += `<div class="row${chosen ? " chosen" : ""}${zone === "parts" && i === here ? " at" : ""}${!own && !chosen && S && p.price > S.money ? " poor" : ""}" style="top:${pt(i * HIGH)}" data-row="${i}"><span class="name${name.length > (p.inch ? 27 : 31) ? " long" : ""}">${esc(name)}</span>${p.inch ? `<span class="inch">${esc(p.inch)}"</span>` : ""}${cost}</div>`
      }
      rail.innerHTML = html
      rail.style.transform = `translateY(${pt(-top * HIGH)})`
      drawBar(top, SHOWN, o.length, HIGH * SHOWN)
    }
    function drawBar(at, seen, all, high) { // where one is in a long list
      const side = el.panel.querySelector(".list")
      let bar = side.querySelector(".bar")
      if (all <= seen) { if (bar) bar.remove(); return }
      if (!bar) { bar = document.createElement("div"); bar.className = "bar"; side.appendChild(bar) }
      const h = max(32, high * seen / all)
      bar.style.height = pt(h)
      bar.style.transform = `translateY(${pt((high - h) * at / (all - seen))})`
    }

    function drawNote() {
      const n = el.panel.querySelector(".note")
      if (!n) return
      const see = zone === "parts" && M ? M.see : "", words = see === "later" && S.cat === "vinyl" ? NOTES.vinyl : NOTES[see]
      n.className = "note" + (words ? " on " + see : "")
      if (words) n.firstChild.textContent = words
    }

    function drawPaint() {
      const now = L.paint || null, at = zone === "parts"
      const same = c => now && abs(now[0] - c[1]) + abs(now[1] - c[2]) + abs(now[2] - c[3]) < .02
      const named = at ? COLORS[swatch] : COLORS.find(same)
      el.panel.innerHTML = `<div class="sheet bf-panel">${head("Paint")}
<div class="finish">${FINISH.map((f, i) => `<button class="${i === finish ? "is" : ""}${at && onFinish && i === finish ? " at" : ""}" data-finish="${i}">${f[0]}</button>`).join("")}</div>
<div class="grid">${COLORS.map((c, i) => `<div class="sw${at && !onFinish && i === swatch ? " at" : ""}${same(c) ? " is" : ""}" style="background:${css(c)};color:${c[1] * .3 + c[2] * .6 + c[3] * .1 > .6 ? "var(--on-ink)" : "var(--ink)"}" data-sw="${i}">${same(c) ? icon("check") : ""}</div>`).join("")}</div>
<div class="colour"><span>${named ? esc(named[0]) : "Any colour"}</span>${S && S.free ? "" : `<b>$${cash(250)}</b>`}</div></div>`
    }

    function slides() { return L ? L._s || (L._s = list(L.sliders)) : [] }
    function drawSetup() {
      const s = slides()
      row = clamp(row, 0, max(0, s.length - 1))
      let y = 0, group = null, html = ""
      const tops = []
      s.forEach((v, i) => {
        if (v.group !== group) { html += `<div class="group bf-group" style="top:${pt(y)}">${esc(Style.calm(v.group))}</div>`; y += LABEL; group = v.group }
        tops[i] = y
        const k = x => clamp((x - v.from) / (v.to - v.from), 0, 1) * 100, a = k(v.value), b = k(v.was)
        html += `<div class="row sl${zone === "parts" && i === row ? " at" : ""}" style="top:${pt(y)}" data-row="${i}"><div class="t"><span>${esc(v.title)}</span><b class="bf-num">${v.value < 0 && Number(v.value.toFixed(v.digits)) < 0 ? "−" : ""}${digits(abs(v.value).toFixed(v.digits))}<small${v.unit === "°" ? ' class="deg"' : ""}>${esc(v.unit)}</small></b></div><div class="line" data-line="${i}"><i style="width:${a}%"></i>${abs(a - b) > .5 ? `<s style="left:${b}%"></s>` : ""}<b style="left:${a}%"></b></div></div>`
        y += SLIDE
      })
      const high = min(y, MOST)
      top = clamp((tops[row] || 0) - 270, 0, max(0, y - high))
      if (!el.panel.querySelector(".rows.setup")) el.panel.innerHTML = `<div class="sheet bf-panel">${head("Setup", "Free")}<div class="list"><div class="rows setup"><div class="rail"></div></div></div></div>`
      const rail = el.panel.querySelector(".rail")
      rail.innerHTML = html
      rail.style.transform = `translateY(${pt(-top)})`
      const fade = (yes, side) => yes ? `linear-gradient(to ${side},transparent,#000 7%)` : "linear-gradient(#000,#000)"
      rail.parentNode.style.cssText = `height:${pt(high)};-webkit-mask-image:${fade(top > 2, "bottom")},${fade(top < y - high - 2, "top")};-webkit-mask-composite:source-in;mask-composite:intersect`
      drawBar(top, high, y, high)
    }

    function drawStats() {
      const st = (M && M.stats) || (S && S.stats)
      el.stats.classList.toggle("off", !st)
      if (!st) return
      const a = st.now, b = st.new, sign = (d, s) => (d > 0 ? "+" : "−") + s
      let html = "<h2>Your car</h2>"
      for (const [id, name] of BARS) { // white = what stays, green = what is won, red = what is lost
        const x = clamp(a.bars[id] || 0, 0, 1), y = clamp(b.bars[id] || 0, 0, 1), d = round(y * 100) - round(x * 100), c = y > x ? "bf-up" : "bf-down"
        html += `<div class="stat"><span>${name}<em class="${c}">${d ? sign(d, abs(d)) : ""}</em></span><div class="bf-bar"><i style="transform:scaleX(${min(x, y)})"></i><b class="${c}" style="transform:translateX(${min(x, y) * 100}%) scaleX(${abs(y - x)})"></b></div></div>`
      }
      const fact = (name, x, y, unit, digitsAfter, lower) => {
        const p = Math.pow(10, digitsAfter), d = round(y * p) / p - round(x * p) / p, words = v => (digitsAfter ? v.toFixed(digitsAfter) : cash(v))
        return `<div class="fact"><span>${name}</span><em class="${(d > 0) !== !!lower ? "bf-up" : "bf-down"}">${abs(d) > 1e-9 ? sign(d, words(abs(d))) : ""}</em><b>${words(round(y * p) / p)}<small>${unit}</small></b></div>`
      }
      html += `<div class="facts">${fact("Power", a.power / 745.7, b.power / 745.7, "hp", 0)}${fact("Weight", a.kg, b.kg, "kg", 0, true)}${fact("0-100 km/h", a.time, b.time, "s", 1, true)}</div>`
      if (el.stats._h !== html) { // keep the bars, so that they slide
        const parts = ".bf-bar i,.bf-bar b", was = [...el.stats.querySelectorAll(parts)].map(n => n.getAttribute("style"))
        el.stats._h = html
        el.stats.innerHTML = html
        const next = el.stats.querySelectorAll(parts)
        if (was.length === next.length) {
          const goal = [...next].map(n => n.getAttribute("style"))
          next.forEach((n, i) => n.setAttribute("style", was[i]))
          void el.stats.offsetWidth
          next.forEach((n, i) => n.setAttribute("style", goal[i]))
        }
      }
    }

    const CAP = { // what stands on the keys
      keys: { ok: ["Enter"], back: ["Esc"], lr: ["←", "→"], ud: ["↑", "↓"], tab: null, cam: ["Mouse"], undo: ["Home"] },
      pad: { ok: ["A"], back: ["B"], lr: ["D-pad"], ud: ["D-pad"], tab: ["LB", "RB"], cam: ["Right stick"], undo: ["X"] },
    }
    function drawKeys() {
      const k = pad ? CAP.pad : CAP.keys, l = []
      if (S && S.ask) l.push([k.lr, "Answer"], [k.ok, "Choose"], [k.back, S.ask.what === "repair" ? "Drive on" : "Stay"])
      else {
        if (zone === "cats") {
          const pay = tile === cats().length
          l.push([k.lr, "Category"])
          if (!pay || cats().some(c => c.changed)) l.push([k.ok, !pay ? "Open" : S && S.bill && S.bill.total > 0 && !S.free ? "Buy" : "Keep"])
          l.push([k.back, "Leave"])
        }
        else if (isPaint()) l.push([k.lr, "Colour"], [k.ok, "Choose"], [k.back, "Back"])
        else if (isSetup()) l.push([k.ud, "Setting"], [k.lr, "Change"], [k.back, "Back"])
        else { l.push([k.ud, "Part"]); if (items().length > 1) l.push([k.lr, "Place on the car"]); l.push([k.ok, "Choose"], [k.back, "Back"]) }
        if (k.tab && zone !== "cats") l.push([k.tab, "Category"])
        l.push([k.cam, "Look around"])
        if (S && S.undo) l.push([k.undo, "Undo"])
      }
      const html = l.map(([a, b]) => `<p>${a.map(c => `<i class="bf-key">${c}</i>`).join("")}<span>${b}</span></p>`).join("")
      if (el.keys._h !== html) { el.keys._h = html; el.keys.innerHTML = html }
    }

    function choices() {
      if (!S || !S.ask) return []
      if (S.ask.what === "repair") return [["pay", S.free ? "Repair it" : "Repair for $" + cash(S.ask.price), S.free || S.ask.can], ["drop", "Drive on", true]]
      return S.ask.price > 0 && !S.free ? [["pay", "Buy and leave", S.ask.can], ["drop", "Leave without", true], ["stay", "Stay", true]] : [["pay", "Keep it", true], ["drop", "Leave without", true], ["stay", "Stay", true]]
    }
    function drawAsk() {
      const a = S && S.ask
      el.veil.classList.toggle("on", !!a)
      box.classList.toggle("asking", !!a || (!!S && S.phase === "ask"))
      if (!a) { dialog = ""; return }
      const c = choices(), id = a.what + a.price
      if (dialog !== id) { dialog = id; askAt = max(0, c.findIndex(x => x[2])) }
      const lines = a.what === "leave" && S.bill ? list(S.bill.lines) : [], sum = v => (S.free ? "" : `<b>$${cash(v)}</b>`)
      el.card.innerHTML = (a.what === "repair"
        ? `<h3 class="bf-title">Your car is damaged</h3><p>${a.can || S.free ? "It has to be repaired before new parts go on." : "It has to be repaired before new parts go on, and you are $" + cash(a.price - S.money) + " short."}</p>`
        : `<h3 class="bf-title">${a.price > 0 && !S.free ? "Not paid yet" : "Keep the changes?"}</h3><p>${S.free ? "These parts are on the car now." : a.price > 0 ? (a.can ? "These parts are on the car, but they are not yours yet." : "You are $" + cash(a.price - S.money) + " short for what is on the car.") : "Your changes cost nothing."}</p>`)
        + (lines.length ? `<ul>${lines.slice(0, 6).map(l => `<li><span>${esc(l.name)}</span>${sum(l.price)}</li>`).join("")}${lines.length > 6 ? `<li class="more"><span>and ${lines.length - 6} more</span></li>` : ""}${S.free ? "" : `<li class="sum"><span>Total</span>${sum(a.price)}</li>`}</ul>` : "")
        + `<div class="do">${c.map((x, i) => `<button class="bf-btn${x[2] ? (i ? "" : " main") : " off"}${i === askAt ? " at" : ""}" data-ask="${i}">${esc(x[1])}</button>`).join("")}</div>`
    }

    function drawBlack() {
      const on = !S || !!S.black, far = v => { el.load.style.transform = `scaleX(${v})` }
      if (on && !el.black.classList.contains("on")) { tipAt = (tipAt + 1) % TIPS.length; el.tip.textContent = TIPS[tipAt]; el.load.style.transition = "none"; far(0); void el.load.offsetWidth; el.load.style.transition = "" }
      el.black.classList.toggle("on", on)
      if (S && S.word) el.word.textContent = Style.calm(S.word)
      if (S && on) far(clamp(S.load || 0, 0, 1))
    }

    function draw() { if (!S) return; el.name.textContent = S.car || ""; drawCats(); drawPanel(); drawStats(); drawKeys(); drawAsk(); drawBlack() }
    // ---- what the player does ------------------------------------------------------------------------------------

    function look() {
      if (isPaint() || isSetup() || !item()) return
      say("look", item().n, zone === "parts" ? row + 1 : 0)
    }
    function paint(done) {
      const c = COLORS[swatch], f = FINISH[finish]
      say("paint", c[1], c[2], c[3], f[1], f[2], done)
      if (done) { L.paint = [c[1], c[2], c[3]]; sound("ok") }
    }
    function toCat(i) {
      tile = clamp(i, 0, cats().length)
      const c = cats()[tile]
      sound("move")
      if (c && c.id !== S.cat) { S.cat = c.id; L = null; M = null; say("cat", c.id) }
      drawCats(); drawKeys()
    }
    function enter() {
      if (tile === cats().length) return buy()
      if (!L || !(items().length || isPaint() || isSetup())) return
      zone = "parts"
      sound("ok")
      if (isPaint()) onFinish = false
      else if (isSetup()) row = 0
      else row = max(0, (item().chosen || 1) - 1)
      M = null
      drawCats(); drawPanel(); drawKeys(); look()
    }
    function away() { // back to the row of categories, and the part one only looked at comes off again
      zone = "cats"; M = null
      sound("back")
      if (isPaint()) say("noPaint")
      else look()
      drawCats(); drawPanel(); drawStats(); drawKeys()
    }
    function buy() {
      if (!cats().some(c => c.changed)) return
      say("pay")
    }
    function move(dx, dy) {
      if (!S) return
      if (S.ask) { const n = choices().length; if (dx || dy) { askAt = (askAt + (dx || dy) + n) % n; sound("move"); drawAsk() } return }
      if (!open()) return
      if (zone === "cats") {
        if (dx) toCat((tile + dx + cats().length + 1) % (cats().length + 1))
        else if (dy < 0) enter()
        return
      }
      if (isPaint()) {
        if (onFinish) {
          if (dx) finish = (finish + dx + FINISH.length) % FINISH.length
          else if (dy > 0) { if (finish < 3) finish += 3; else onFinish = false }
          else if (finish >= 3) finish -= 3
        } else if (dy < 0 && swatch < COLS) onFinish = true
        else swatch = clamp(swatch + dx + dy * COLS, 0, COLORS.length - 1)
        sound("move"); drawPaint(); paint(false)
        return
      }
      if (isSetup()) {
        const s = slides()[row]
        if (dy) { row = clamp(row + dy, 0, slides().length - 1); sound("move") }
        else if (s) slide(s, s.value + dx * s.step * (s.to > s.from ? 1 : -1))
        drawSetup()
        return
      }
      if (dx && items().length > 1) return toSlot(dx)
      if (dy && options().length) {
        const n = options().length, was = row
        row = held.fast ? clamp(row + dy, 0, n - 1) : (row + dy + n) % n
        if (row !== was) { M = null; sound("move"); drawRows(); drawNote(); look() }
      }
    }
    function toSlot(d) {
      part = (part + d + items().length) % items().length
      wasSlot = item().name
      row = max(0, (item().chosen || 1) - 1); top = row - 3; M = null
      sound("move"); drawPanel(); look()
    }
    function slide(s, v) {
      v = clamp(round(v / s.step) * s.step, min(s.from, s.to), max(s.from, s.to))
      if (abs(v - s.value) < 1e-9) return
      s.value = v
      say("slide", s.name, v)
    }
    function ok() {
      if (!S) return
      if (S.ask) { const c = choices()[askAt]; if (c && c[2]) { sound("ok"); say("leave", c[0]) } else no() ; return }
      if (!open()) return
      if (zone === "cats") return enter()
      if (isPaint()) return paint(true), drawPaint()
      if (isSetup()) return
      if (item()) { sound("ok"); say("choose", item().n, row + 1) }
    }
    let backAt = -1e9
    function back() {
      const t = root.performance.now()
      if (t - backAt < 180) return // one key can mean "back" and "menu" at once
      backAt = t
      if (!S || S.black) return
      if (S.ask) return S.ask.what === "repair" ? say("leave", "drop") : say("leave", "stay")
      if (zone === "parts") return away()
      say("leave")
    }
    function no() { el.money.classList.remove("no"); void el.money.offsetWidth; el.money.classList.add("no"); sound("no") }

    // names as the menus of the game call them. value 1 = down, 0 = up, or how far a stick is pushed. true = it was for us
    const STEP = { focus_l: [-1, 0], focus_r: [1, 0], focus_u: [0, -1], focus_d: [0, 1] }
    function nav(name, value) {
      if (dead) return false
      const down = typeof value !== "number" || value > 0.5
      if (STEP[name]) {
        if (down) { if (!held[name]) { held[name] = { at: root.performance.now(), next: 380 }; held.fast = false; move(...STEP[name]) } } else delete held[name]
        wake()
      } else if (name === "focus_lr" || name === "focus_ud") { stick[name === "focus_lr" ? "lr" : "ud"] = value; wake() }
      else if (name === "rotate_h_cam") { stick.x = abs(value) > .12 ? value : 0; wake() }
      else if (name === "rotate_v_cam") { stick.y = abs(value) > .12 ? value : 0; wake() }
      else if (name === "subtab_l" || name === "subtab_r") { stick[name] = value > .12 ? value : 0; wake() } // the triggers: away, nearer
      else if (!down) { /* let go */ }
      else if (name === "ok") ok()
      else if (name === "back" || name === "menu") back()
      else if (name === "tab_l" || name === "tab_r") {
        if (open() && !S.ask) { if (zone === "parts") away(); toCat((tile + (name === "tab_r" ? 1 : -1) + cats().length) % cats().length) }
      } 
      else if (name === "action_3" || name === "action_2") { if (open() && !S.ask && S.undo) { sound("back"); say("undo") } }
      else return name === "context" || name === "action_4" || name === "details" || name === "camera" || name === "logs"
      return true
    }

    function frame(t) {
      raf = 0
      if (dead) return
      const dt = clamp((t - last) / 1000, 0, .1)
      last = t
      let busy = false
      for (const [a, minus, plus] of [["lr", "focus_l", "focus_r"], ["ud", "focus_d", "focus_u"]]) { // the left stick as if it were keys. Up is +
        const v = stick[a], want = v < -.55 ? minus : v > .55 ? plus : null
        for (const n of [minus, plus]) {
          if (want === n && !stick[n]) { stick[n] = true; nav(n, 1) } else if (want !== n && stick[n]) { stick[n] = false; nav(n, 0) }
        }
      }
      for (const n in STEP) {
        const h = held[n]
        if (!h) continue
        busy = true
        if (t - h.at > h.next) { h.at = t; h.next = isSetup() && STEP[n][0] ? 40 : 85; held.fast = true; move(...STEP[n]) }
      }
      const away = stick.subtab_l - stick.subtab_r
      if (stick.x || stick.y || away) { busy = true; say("orbit", stick.x * -110 * dt, stick.y * 70 * dt, Math.exp(away * 1.2 * dt)) }
      if (S && !S.free && money !== S.money) {
        money = money === null || abs(S.money - money) < 2 ? S.money : money + (S.money - money) * (1 - Math.exp(-9 * dt))
        drawMoney()
        busy = true
      }
      if (busy) raf = root.requestAnimationFrame(frame)
    }
    function wake() { if (!raf && !dead) { last = root.performance.now(); raf = root.requestAnimationFrame(frame) } }

    // ---- the mouse -----------------------------------------------------------------------------------------------

    let drag = null
    function hit(e, name) { const n = e.target.closest && e.target.closest("[data-" + name + "]"); return n ? Number(n.dataset[name]) : null }
    function onLine(e, i) { const s = slides()[i], r = el.panel.querySelector(`[data-line="${i}"]`).getBoundingClientRect(); slide(s, s.from + clamp((e.clientX - r.left) / r.width, 0, 1) * (s.to - s.from)); drawSetup() }
    box.addEventListener("pointerdown", e => {
      setPad(false)
      if (!S || S.black) return
      if (S.ask) { const i = hit(e, "ask"); if (i !== null) { askAt = i; drawAsk(); ok() } return }
      if (!open()) return
      let i
      if ((i = hit(e, "cat")) !== null) {
        if (i === cats().length) { if (zone === "parts") away(); tile = i; drawCats(); return buy() }
        if (zone === "parts") away()
        toCat(i); want = true
        if (L) { want = false; enter() }
      } else if ((i = hit(e, "slot")) !== null) { if (items().length > 1) { zone = "parts"; toSlot(i - part); drawCats(); drawKeys() } }
      else if ((i = hit(e, "finish")) !== null) { zone = "parts"; finish = i; onFinish = true; drawPaint(); drawCats(); drawKeys(); paint(false) }
      else if ((i = hit(e, "sw")) !== null) { const again = zone === "parts" && swatch === i && !onFinish; zone = "parts"; swatch = i; onFinish = false; paint(true); drawPaint(); drawCats(); drawKeys(); void again }
      else if ((i = hit(e, "row")) !== null) {
        const same = zone === "parts" && row === i
        zone = "parts"; row = i
        if (isSetup()) { const l = hit(e, "line"); if (l !== null) { drag = { line: l }; onLine(e, l) } drawSetup(); drawCats(); drawKeys(); return }
        drawRows(); drawCats(); drawKeys()
        if (same) ok() // the first click shows it, the second one takes it
        else { M = null; drawNote(); sound("move"); look() }
      } else drag = { x: e.clientX, y: e.clientY }
      if (drag) { try { box.setPointerCapture(e.pointerId) } catch (err) { /* a pen that has gone */ } }
    })
    box.addEventListener("pointermove", e => {
      if (!drag) return
      if (drag.line !== undefined) return onLine(e, drag.line)
      const k = 170 / (host.clientHeight || 1080)
      say("orbit", (drag.x - e.clientX) * k, (e.clientY - drag.y) * k * .6, 1)
      drag.x = e.clientX; drag.y = e.clientY
    })
    const drop = () => { drag = null }
    box.addEventListener("pointerup", drop); box.addEventListener("pointercancel", drop)
    box.addEventListener("wheel", e => {
      if (!open() || S.ask) return
      e.preventDefault()
      if (e.target.closest && e.target.closest(".panel")) { if (zone === "parts" && !isPaint()) move(0, e.deltaY > 0 ? 1 : -1) }
      else say("orbit", 0, 0, e.deltaY > 0 ? 1.08 : 1 / 1.08)
    }, { passive: false })

    function setPad(yes) { if (pad !== yes) { pad = yes; drawKeys() } }

    // ---- what Lua says -------------------------------------------------------------------------------------------

    let want = false // open the category as soon as its list is here
    function feed(d) {
      if (dead || !d || typeof d !== "object") return
      if (d.kind === "state") {
        const old = S
        S = d
        S.money = d.free ? Infinity : Number(d.money) || 0 // freeplay: everything is free, so no balance and no prices
        el.money.style.display = d.free ? "none" : ""
        if ((!old || old.phase !== "look") && d.phase === "look" && zone === "cats") tile = max(0, cats().findIndex(c => c.id === d.cat))
        if (d.free) money = null
        else if (money === null) { money = S.money; drawMoney() } else wake()
        if (d.stats) M = M && { ...M, stats: d.stats }
        draw()
      } else if (d.kind === "list") {
        const slot = wasSlot, cat = wasCat
        L = d
        wasCat = d.cat
        const n = items().findIndex(i => i.name === slot)
        if (cat !== d.cat) { part = 0; row = 0; top = 0 } else if (n >= 0) part = n
        part = clamp(part, 0, max(0, items().length - 1))
        wasSlot = item() ? item().name : null
        if (item() && !isPaint() && !isSetup()) { if (zone !== "parts") { row = max(0, (item().chosen || 1) - 1); top = row - 3 } row = clamp(row, 0, max(0, options().length - 1)) }
        drawPanel(); drawKeys()
        if (want) { want = false; if (zone === "cats") enter() } else if (zone === "parts") look()
      } else if (d.kind === "mark") {
        if (item() && d.item && (d.item !== item().n || d.option !== row + 1)) return // about a part one has left already
        M = d
        drawNote(); drawStats()
      } else if (d.kind === "load") { if (S) { S.load = d.load; if (d.word) S.word = d.word; drawBlack() } }
      else if (d.kind === "paid") {
        el.price.textContent = d.total > 0 && !(S && S.free) ? "$" + cash(d.total) : "It is yours"
        el.bought.classList.remove("on"); void el.bought.offsetWidth; el.bought.classList.add("on")
      } else if (d.kind === "no") no()
      else if (d.kind === "close") { S = L = M = null; money = null; zone = "cats"; tile = part = row = 0; drawBlack(); if (opts.onClose) opts.onClose() }
    }

    root.addEventListener("resize", resize)
    resize()
    Style.fonts(opts.fonts, slideTabs) // the names get another width with their own letters
    el.tip.textContent = TIPS[0]
    return {
      feed, nav, pad: setPad, element: box,
      info: () => ({ zone, tile, part, row, state: S, list: L, mark: M }),
      destroy() { dead = true; if (raf) root.cancelAnimationFrame(raf); root.removeEventListener("resize", resize); box.remove() },
    }
  }

  root.BeamForSpeedGarage = { create }
})(typeof window !== "undefined" ? window : globalThis)
