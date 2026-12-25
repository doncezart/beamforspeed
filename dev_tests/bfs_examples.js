// Example data for the preview pages: what life.lua, races.lua, events.lua, lib/law.lua, lib/rewards.lua and lib/chasestats.lua send, in their own words.
window.BFS_EXAMPLES = (() => {
  const { max, min, floor } = Math, R = (name, value, note) => ({ name, value, note }), NEW = "New record"
  const paid = [{ text: "AIR TIME", value: 1.4, unit: "s", money: 12 }, { text: "NEAR MISS", value: 0.4, unit: "m", money: 9 }, { text: "DRIFT", value: 86, unit: "m", money: 25 }, { text: "THREADED", value: 0.3, unit: "m", money: 18 }, { text: "TRAFFIC WEAVE", value: 6, unit: "cars", money: 34 }, { text: "TOP SPEED", value: 262, unit: "km/h", money: 24 }]
  const rewards = t => { const n = max(0, floor((t - 0.3) / 0.35)), k = min(3, n); return { n: k + 3 * floor(n / 30), list: paid.slice(0, k), combo: k > 1 ? 1 + 0.2 * (k - 1) : 1 } }
  const longs = [{ text: "HANDBRAKE TURN", value: "180", unit: "degrees", money: 1240 }, { text: "TRAFFIC WEAVE", value: 14, unit: "cars", money: 780 }, { text: "LINKED DRIFT", value: 1486, unit: "ft", money: 2080 }]
  const FAST = { hp: 412, weight: 1480, top: 268, sprint: 4.3 }, SLOW = { hp: 78, weight: 910, top: 148, sprint: 14.2 }, MINE = { hp: 356, weight: 1610, top: 251, sprint: 5.2 }
  const him = () => ({ id: "r1", name: "Hirochi SBR4 TT", style: "Reckless", his: FAST, mine: MINE, go: "Race him", goKey: "T", kind: "Take the lead", kindKey: "U" })
  const combo = (t, n) => ({ mult: 1 + floor(t * 2) / 10 * 2, chain: 1 - (t * 0.4) % 1, items: [{ id: "speed", name: "HIGH SPEED", value: 24 + floor(t * 7), live: true }, { id: "wrong", name: "WRONG WAY", value: 12 + floor(t * 5), live: true }, { id: "near3", name: "CLOSE CALL", value: 8, live: false }, { id: "drift", name: "DRIFT", value: 140, live: false }].slice(0, min(n, 1 + floor(t * 1.6))) })
  const task = { // scene: t -> fields of the display's message
    drift: t => ({ rewards: { ...rewards(t), live: { text: "DRIFT", value: 42 + floor(t * 9), unit: "m", part: min(1, 0.35 + t * 0.06) } } }),
    paidjob: t => ({ rewards: rewards(t) }),
    longpay: t => ({ rewards: { n: t > 0.3 ? 3 : 0, list: t > 0.3 ? longs : [], combo: 2, live: { text: "WRONG SIDE", value: "17.0", unit: "s", part: 1 } } }),
    offer: () => ({ prompt: { text: "Race him: $340. Drop back to say no" } }),
    follow: t => ({ prompt: { text: "Stay on him and drive hard to race", part: min(1, 0.3 + t * 0.08) } }),
    flash: () => ({ prompt: { text: "Follow and flash to race", key: "N" } }),
    count: t => ({ race: { kind: "sprint", title: "SPRINT", text: "Be first at the finish", of: 2, prize: 340, left: 2400, leftText: "2.4 km", part: 0, countdown: 2 }, prompt: { text: "Race him: $340. Drop back to say no" } }),
    countgo: t => ({ race: { kind: "sprint", title: "SPRINT", text: "Be first at the finish", of: 2, place: 2, gap: -0.2, prize: 340, left: 2400, leftText: "2.4 km", part: 0.01, countdown: t < 0.9 ? 1 : undefined } }),
    race: t => ({ race: { kind: "sprint", title: "SPRINT", text: "Be first at the finish", place: 1, of: 2, gap: 1.2 + floor(t * 2) / 10, left: 1400, leftText: "1.4 km", part: 0.42, prize: 340 }, rewards: rewards(t) }),
    racebehind: () => ({ race: { kind: "run", title: "LONG RUN", text: "Checkpoint 2 of 4", place: 2, of: 2, gap: -12.8, left: 640, leftText: "640 m", part: 0.36, prize: 1480 } }),
    lead: () => ({ race: { kind: "lead", title: "TAKE THE LEAD", text: "Stay in front of him", place: 1, of: 2, gap: 0.8, left: 12, leftText: "12 s in front", part: 0.6, prize: 280 } }),
    outrun: () => ({ race: { kind: "outrun", title: "LOSE HIM", text: "Get 300 m away from him", left: 74, leftText: "74 s left", part: 0.35, prize: 320 } }),
    event: () => ({ event: { title: "Accident", text: "Hospital: 1.2 km", info: "You have the injured driver on board. Drive to the hospital before the time is up", left: 74, part: 0.4 } }),
    breakdown: () => ({ event: { title: "Breakdown", text: "Push it to the side of the road", part: 0.55 } }),
    eventbad: () => ({ event: { title: "Speed trap", text: "Get away from the speed trap: $1,240", tone: "bad" } }),
    convoy: t => ({ event: { title: "Bank convoy", text: "Loading: $" + (12400 + floor(t * 4) * 350).toLocaleString("en-US") + " of $24,000", part: min(1, 0.52 + t * 0.03), left: 21, tone: "bad" }, rewards: rewards(t) }),
    stopcalm: () => ({ stop: { text: "PULL OVER", fine: 180, part: 0.35, laws: ["Speeding 94 in 50"] } }),
    stop: () => ({ stop: { text: "PULL OVER", fine: 180, part: 0.35, laws: ["Speeding 94 in 50"] } }),
    stoplong: () => ({ stop: { text: "STAY WHERE YOU ARE", fine: 12480, part: 0.8, laws: ["Speeding 194 in 50", "Drove on the wrong side", "Left the scene of a crash", "Did not stop for the police"] } }),
    lawseen: t => ({ law: { n: 1 + (t > 0.3), text: "Ran a red light", seen: true } }),
    lawquiet: t => ({ law: { n: 1 + (t > 0.3), text: "Drove on the wrong side", seen: false } }),
    // Round W: the panel beside a racer's car (spot = where he is in the picture), a money transport, running rewards, the detector
    rival: () => ({ card: him(), spot: [1, 0.51, 0.425, 21] }), rivalleft: () => ({ card: { ...him(), name: "Autobello Piccolina", style: "Calm", his: SLOW, kind: "Any race" }, spot: [1, 0.36, 0.43, 14] }),
    rivalnear: t => ({ card: him(), spot: [1, 0.60 + 0.01 * Math.sin(t * 2), 0.47, 9] }), rivalfar: () => ({ card: him(), spot: [1, 0.515, 0.432, 41] }), rivaldock: () => ({ card: him(), spot: [2, 0, 0.4, 7] }), rivaldockr: () => ({ card: him(), spot: [3, 1, 0.4, 7] }),
    rivaldare: () => ({ card: { ...him(), dare: true, go: "Accept" }, spot: [1, 0.51, 0.425, 21] }), rivalplan: () => ({ card: { ...him(), go: "He is in", goKey: undefined, kindKey: undefined }, spot: [1, 0.51, 0.425, 21] }),
    rivalsolo: () => ({ card: { ...him(), mine: undefined }, spot: [1, 0.51, 0.425, 21] }), rivalcount: t => ({ card: him(), spot: [1, 0.51, 0.425, 21], race: t > 1 ? { kind: "sprint", title: "SPRINT", text: "Be first at the finish", of: 2, countdown: 3 } : undefined }),
    van: () => ({ target: { name: "Ferrum bank van", tier: 2, tiers: 4, reward: { lo: 8400, hi: 14200 }, guards: "2 cars behind it", armour: 0.6, heat: 4, how: "Ram it until the doors burst open", near: 0.9 } }),
    vanbig: () => ({ target: { name: "Federal reserve transport", tier: 4, tiers: 4, reward: { lo: 124000, hi: 288500 }, guards: "4 armed escorts, front and rear", armour: 1, heat: 9, how: "Ram it from behind until the doors burst open, then stay close", near: 1 } }),
    vansmall: () => ({ target: { name: "Cash van", tier: 1, tiers: 4, reward: { lo: 900, hi: 900 }, armour: 0.2, heat: 1, near: 0.2 } }),
    combo: t => ({ rewards: { ...rewards(t), ...combo(t, 3) } }), combobig: t => ({ rewards: { ...rewards(t), mult: 4.8, chain: 0.8, items: combo(9, 4).items } }), combosolo: t => ({ rewards: { n: 0, list: [], mult: 1, chain: 1, items: [{ id: "speed", name: "HIGH SPEED", value: 8 + floor(t * 6), live: true }] } }),
    combochase: t => ({ rewards: { ...rewards(t), ...combo(t, 4) }, prompt: { text: "Ram him off the road", key: "T" } }),
    laser: t => ({ detector: { kind: "laser", level: 0.85, left: max(0, 4 - t), speed: 174, limit: 90, text: "Slow down" } }), laserlow: () => ({ detector: { kind: "laser", level: 0.3, speed: 128, limit: 90, text: "Speed check ahead" } }),
    patrol: () => ({ detector: { kind: "patrol", level: 0.5, speed: 131, limit: 80, text: "Police ahead" } }), patrolfar: () => ({ detector: { kind: "patrol", level: 0.12, speed: 96, limit: 80, text: "Police ahead" } }),
    ask: t => ({ stop: { text: "PULL OVER", fine: 180, part: 0, laws: ["Speeding 94 in 50", "Ran a red light"] } }), asklaser: t => ({ stop: { text: "PULL OVER", fine: 180, part: 0, laws: ["Speeding 94 in 50"] }, detector: { kind: "laser", level: 0.6, speed: 131, limit: 80, text: "Slow down", left: 3 } }),
    racechase: t => ({ race: { kind: "sprint", title: "SPRINT", text: "Be first at the finish", place: 2, of: 2, gap: -2.4, left: 860, leftText: "860 m", part: 0.61, prize: 340 }, rewards: rewards(t), prompt: undefined }),
  }
  const chaseRows = [R("Damage to police", "$184,300", NEW), R("Top speed", "262 km/h"), R("Police cars disabled", "5", NEW), R("Time", "11:48"), R("Laws broken", "31"), R("Near misses", "14"), R("Highest heat", "8"), R("Distance", "24.6 km")]
  const results = {
    escaped: { how: "escaped", title: "YOU GOT AWAY", money: 4860, key: "T", rows: chaseRows, best: chaseRows.slice(0, 3), groups: [
      { name: "Driving", rows: [R("Time", "11:48"), R("Distance", "24.6 km"), R("Top speed", "262 km/h"), R("Average speed", "125 km/h")] },
      { name: "Laws broken", rows: [R("Speeding", "9"), R("Police cars hit", "7"), R("Red lights", "6"), R("Wrong side", "4"), R("Cars hit", "3"), R("Reckless driving", "2"), R("Fines due", "$7,240")] },
      { name: "Police", rows: [R("Highest heat", "8"), R("Police cars met", "14", "6 at once"), R("Police cars disabled", "5", NEW), R("Damage to police", "$184,300", NEW), R("Roadblocks passed", "3"), R("Spikes dodged", "2"), R("PITs survived", "4"), R("Powers used", "3")] },
      { name: "Traffic", rows: [R("Damage to traffic", "$23,800"), R("Drivers hit", "3"), R("Other damage", "$1,450")] },
      { name: "Style", rows: [R("Near misses", "14"), R("Longest drift", "118 m"), R("Longest jump", "46 m", NEW), R("Longest air time", "1.9 s"), R("Money from driving", "$310")] }] },
    busted: { how: "busted", title: "BUSTED", money: -3240, rows: [R("Laws broken", "12"), R("Damage to traffic", "$9,120"), R("Top speed", "187 km/h"), R("Time", "3:26"), R("Distance", "6.1 km"), R("Highest heat", "5")], best: [], groups: [
      { name: "Driving", rows: [R("Time", "3:26"), R("Distance", "6.1 km"), R("Top speed", "187 km/h"), R("Average speed", "107 km/h")] },
      { name: "Laws broken", rows: [R("Speeding", "4"), R("Red lights", "3"), R("Cars hit", "2"), R("Did not stop", "1"), R("Police cars hit", "1"), R("Wrong side", "1"), R("Fines due", "$2,960")] },
      { name: "Police", rows: [R("Highest heat", "5"), R("Police cars met", "6", "4 at once"), R("Damage to police", "$4,300"), R("Roadblocks passed", "1")] },
      { name: "Traffic", rows: [R("Damage to traffic", "$9,120"), R("Drivers hit", "2")] }] },
    fined: { how: "fined", title: "FINED", money: -180, rows: [R("Fine", "$180"), R("Laws broken", "1")], best: [], groups: [{ name: "Laws broken", rows: [R("Speeding", "1", "94 in 50")] }] },
    race: { how: "race", title: "SPRINT WON", money: 412, key: "T", best: [], groups: [{ name: "First at the finish", rows: [] }],
      rows: [R("Rival", "Vik", "reckless"), R("Distance", "2.4 km"), R("Time", "1:24.3"), R("Your top speed", "214 km/h"), R("His top speed", "206 km/h"), R("Biggest lead", "46 m"), R("Cars", "182 : 231 hp/t", "his is stronger"), R("Prize", "$412", "stronger car +$72")] },
    lost: { how: "race", title: "TAKE THE LEAD, NO WINNER", money: 0, best: [], groups: [{ name: "The police got in between", rows: [] }], rows: [R("Rival", "Konstantin", "calm"), R("Time", "0:41.7"), R("Your top speed", "168 km/h"), R("His top speed", "171 km/h")] },
    empty: { how: "escaped", title: "YOU GOT AWAY", money: 90, rows: [], groups: [], best: [] },
  }
  const many = n => Array.from({ length: n }, (_, i) => R(["Left the scene of a crash", "Speeding in a school zone", "Damaged property", "Drove on the wrong side of the road"][i % 4], (i * 7919 % 9000).toLocaleString("en-US"), i % 5 ? undefined : NEW))
  results.huge = { how: "escaped", title: "YOU GOT AWAY FROM EVERYBODY", money: 1284360, key: "SPACE", rows: [R("Damage to police", "$12,184,300", NEW), R("Top speed", "1,262 km/h", NEW), R("Police cars disabled", "1,105"), R("Time", "11:48:26")], best: [], groups: ["Driving", "Laws broken", "Police", "Traffic", "Style"].map((name, i) => ({ name, rows: many(9 + i * 3) })) }
  const STEPS = ["Reading the roads", "Patrol cars", "Traffic", "Racers", "Placing them on the map"]
  const load = t => { const part = min(0.97, 0.46 + t * 0.01), now = min(4, floor(part * 5)); return { on: true, n: 1 + floor(t * 2), title: "Building the city", part, text: "Building traffic: 7 of 12", steps: STEPS.map((text, i) => ({ text, state: i < now ? "done" : i === now ? "now" : "next" })), tip: "At heat 1 and 2 the police do not touch you. Pull over and it only costs a fine.", image: new URLSearchParams(location.search).get("image") || "" } }
  // the phone as beamforspeed/phone.lua fills it: list, off (rows that cannot be used), press (a key every 0.5 s), hold (the action key), call, police (its second page)
  const phone = (kind, t) => {
    const rows = (kind === "police" ? [["Heat 3", "They mean it", "police"], ["Heat 5", "Spike strips", "police"], ["Heat 7", "Roadblocks", "police"], ["Heat 10", "Everything they have", "police"], ["Back", "", "close"]] : [["Call the mechanic", "$250, repairs it at the garage", "mechanic"], ["Way to a garage", "1.2 km", "garage"], ["Way to a gas station", "420 m", "fuel"], ["Find a racer", "Nobody around", "race", 1], ["Start a chase", "Pick the heat", "police"], ["Another car", "Any car you have", "car"], ["Map", "", "map"], ["Put it away", "", "close"]]).map(r => ({ text: r[0], note: r[1], icon: r[2], off: kind === "off" && r[2] !== "close" || !!r[3] }))
    const n = kind === "press" ? floor(t / 0.5) : 0
    return { title: kind === "police" ? "Police" : "Phone", time: "14:05", key: "o", use: "t", hold: kind === "hold" ? (t * 1.4) % 1 : 0, rows, at: kind === "off" ? 4 : kind === "press" ? n % 8 + 1 : Number(new URLSearchParams(location.search).get("row")) || 1, n, say: kind === "call" ? "Mechanic: on my way, stay with the car" : undefined }
  }
  return { task, results, load, phone }
})()
