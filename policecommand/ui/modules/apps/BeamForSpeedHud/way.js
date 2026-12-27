// The way on the small map of Velocity UI, which draws only streets: our line is laid into its group of streets, so it turns, moves and zooms with them.
// Nothing of that mod is changed; without it this does nothing. The points come from lib/smallmap.lua, in metres of the world. The streets are drawn
// from a middle (cx, cy) that comes with the event velocityuiMinimapData.
// The small map of the game needs no help: it asks lib/smallmap.lua itself.
;(() => {
  const NS = "http://www.w3.org/2000/svg", GROUP = 'svg.minimap g[clip-path*="velo-mm-road-clip"] > g'
  const LINES = [["rgba(11,13,16,0.85)", 9], ["#ff7a2f", 5.5]] // dark edge, orange: the way to your goal
  const good = v => typeof v === "number" && isFinite(v)
  // points: [x, y, x, y, ...]
  function shape(points, cx, cy) {
    if (!points || points.length < 4 || !good(cx) || !good(cy)) return ""
    let d = ""
    for (let i = 0; i + 1 < points.length; i += 2) {
      if (!good(points[i]) || !good(points[i + 1])) return ""
      d += (i ? "L" : "M") + (points[i] - cx).toFixed(1) + " " + (points[i + 1] - cy).toFixed(1)
    }
    return d
  }
  function create() {
    let points = null, cx = null, cy = null, last = null, drawn = []
    const clear = () => { for (const p of drawn) p.remove(); drawn = []; last = null }
    function draw() {
      const d = shape(points, cx, cy)
      if (!d) { if (drawn.length) clear(); return }
      const group = document.querySelector(GROUP)
      if (!group) { drawn = []; last = null; return }
      if (!drawn.length || drawn[0].parentNode !== group || drawn[1] !== group.lastElementChild) { // the first time, or the map was made anew
        clear()
        drawn = LINES.map(([color, width]) => {
          const p = document.createElementNS(NS, "path")
          for (const [k, v] of [["fill", "none"], ["stroke", color], ["stroke-width", width], ["stroke-linecap", "round"], ["stroke-linejoin", "round"]]) p.setAttribute(k, v)
          group.appendChild(p)
          return p
        })
      }
      if (d !== last) { last = d; for (const p of drawn) p.setAttribute("d", d) }
    }
    return {
      feed(data) { points = data && Array.isArray(data.points) ? data.points : null; draw() },
      middle(data) { // comes again and again, also when nothing has changed
        if (!data || !good(data.cx) || !good(data.cy)) return
        cx = data.cx; cy = data.cy
        if (points || drawn.length) draw()
      },
      destroy() { points = null; clear() },
    }
  }
  window.BeamForSpeedWay = { create, shape }
})()
