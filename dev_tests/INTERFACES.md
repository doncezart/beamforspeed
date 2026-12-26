# Interfaces: how the parts of the mod talk to each other

Reference for the field names, messages and functions the modules share. Comments in the code point here. The sections stand in the order they were built, so where two disagree the later one counts.

- `W` = the world table that `beamforspeed/life.lua` hands to its modules every frame.
- `hud.*` = fields on the BeamForSpeedHud / PoliceChaseHud channels, from Lua to the display.
- LuaJIT 5.1, at most 200 locals per file. Rules live in plain `lib/*.lua` files without game calls, so they can be tested without the game: `python dev_tests/run_lua.py dev_tests/<test>.lua`.

## Police: shared shapes

**Unit** `u`: x,y,z,dx,dy (nose), speed, length, width, s,l (metres ahead / right of the suspect along its path), grip, offRoad, out, gone, joining, solo={job=...}, car (fleet kind), vehicle (name), contact, offroader, seat (1..8), team (1|2), lead (bool), officer (traits). NEW: `u.power` = {fast=0..1, offroad=0..1, heavy=0..1} from fleet.

**Names**: seats 1-4 = team Alpha, 5-8 = team Bravo. Name = 'Alpha 1' .. 'Alpha 4', 'Bravo 1' .. 'Bravo 4'. The lowest seat that is in use leads its team. A replacement in a seat takes over its name. Helicopter = 'Air 1'. The player = 'Command'.

**Radio**: `team:say(text, event, unit)`; event and unit optional. Stored in team.events as {time, text, event, seat, team}. Event ids:
pursuit, visual_lost, visual_back, catch_up, box, box_closed, box_broken, ram, pit, pit_worked, pit_failed, squeeze, passed, cutoff, block, other_way, around, stuck, back, disabled, joining, ahead, fell_back, give_way, roadblock_set, spikes_set, roadblock_passed, spikes_hit, spikes_missed, strip_clear, side_go, rolling_start, rolling_closed, funnel_start, stopped, moving, arrest, heat_up, heat_down, limping, offroad, air_on, air_visual, air_lost, escaped

**Hazards** `env.hazards` (list, made by `desk:hazards()`): {kind='strip'|'car', x,y,z (middle), dx,dy (unit vector ALONG the road, the way the suspect comes), half (half its extent ACROSS the road), gap = metres to the RIGHT of x,y (negative = left) where the free passage is, or nil if there is none, width = width of that passage, seat = unit that belongs to it or nil}.

**Driver command**: `policecommand_driver.drive(x,y,z,speed,push,{cars},{path},{walls},{road})`. cars: flat x,y,dx,dy,speed,length. path: flat x,y. walls: flat ax,ay,bx,by... lines the car must never drive over (spike strips), from `u.walls`. road: flat {x,y,dx,dy,left,right}: nearest point of the road's middle line, road direction, metres of road left and right of that line; empty = not near a road.

**roadblock.post(team, u, units, suspect, tracker, env, dt)** -> x,y,z,speed,push,text while the job lasts, or nil when finished (tactics then ends the solo job). Called by tactics for `u.solo.job=='post'` and `'gate'`. May set u.path. suspect: x,y,z,dx,dy,vx,vy,speed,length,width.

**officers.new(seat, random)** -> {id='careful'|'reckless'|'veteran'|'steady', word, speed, gap, contact, squeeze, brave} multipliers around 1 (brave 0..1). Neutral: all 1, brave 0.5.

**habits**: `new()`, `learn(h, suspect, tracker, units, env, dt)`, `guess(h)` -> {dodge=-1..1 (left..right), brakeCheck=0..1, turn=-1..1, offRoad=0..1, weave=0..1, sure=0..1} (one reused table), `words(h)` -> short sentences for the info window. Kept across chases of one session by boxTest, handed over as `env.habits`.

**rolling**: `plan(units, suspect, tracker, env)` -> plan or nil (needs 2+ free cars ahead on a road; wide road 3). `update(plan, units, suspect, tracker, env, dt)` sets plan.slots[u] = {s=,l=,speed=}, plan.phase ('gather'|'slow'|'hold'), plan.done, plan.why. Tactics drives the cars there.

**funnel.plan(graph, positions, nodes, x, y, speed, opts)** -> nil or {trap={x,y,z,dx,dy,d}, gates={{x,y,z,dx,dy,d,node}...}}: gates close side roads before the trap (dx,dy = nose direction the parked car should have). opts = {free=fn(x,y,z), seen=fn(x,y,z), cars=max gates}. Dispatch places the cars.

**Sight** (`lib/sight.lua`): the one rule for who sees whom, used by the chase, the search and the law (`W.sees`). `sight.game():sees(fx, fy, fz, ax, ay, az)`: one ray, and from 3.5 m of height difference on up to three looks at the ground, so a bridge above or below hides. Ask about the distance first. Test: `sight_test.lua`.

**Search** (`lib/search.lua`, `chase.patrol`): runs while `chase.lost`. For the display `chase.search` = {active, suspicion = 0..1, x, y, radius, by = unit or nil} and per car `u.sight` = {range = m, half = radians}, nil outside a search. A searching car has `u.solo` = {job='search', line, node, pace = m/s, clue = place it goes to look at, pass = true: it happens to come by}. New radio event: `search_units` (Command, once per search).

**Limping suspect**: `suspect.limp` 0..1 (flat tyres, wheels off, engine weak), set by boxTest. A limping suspect makes the police try HARDER to disable it.

**Suspect AI messages from GE**: existing start/stop/setTarget/police plus `hazards({flat: kind(1 strip,2 car), x,y,dx,dy,half,gap or 99,width ...})` every ~0.3 s for hazards within 250 m that are in its line of sight.

**Display** (`lib/hudFeed.lua` -> `hud.js`): `i.search = chase.search` {active, suspicion 0..1, x, y, radius, by = unit, its id or name} and `u.sight` {range, half}, both may be nil. `hud.stop('busted')` shows the final screen for about 5 s; it may come right at the arrest or some seconds later. `gadgetView.flares(desk.strips, suspect)` every frame, `gadgetView.clearFlares()` when the chase is over.

## The display (Rounds E to H)

**Permanent display.** While Beam for Speed runs, the big display (speedometer, map, circle) is always there; the chase parts (heat bar, radar of cops, police radio) only during a chase. `policecommand_boxTest.showDisplay(yes)` (the car side calls it with true at the start of the mode and false at the end, every ~1 s is fine too). Outside a chase boxTest builds the feed with `input.idle = true` and only suspect (= the player's car), damage, damageStart, now, real, paused, hideStock; every other field nil. `roads` go on as usual. hudFeed must cope and pass `idle` on.

**Warnings** (main, `lib/warnings.lua`): `input.warnings` = list of {kind, level = 0..1 (1 = it happens now), eta = s or nil, x, y (where it comes from), id (unit id or nil)}. Kinds: 'emp', 'grapple', 'ram' (lines up to push or PIT you), 'side' (comes out of a side road), 'spikes', 'block' (roadblock), 'chaser' (interceptor waiting), 'cutoff'. hudFeed turns x, y into an angle and passes them to the screen. The same list makes the sounds.

**Alerts** (top centre, one small quiet line since Round F, one at a time, about 2 s, queue of at most 3, newer danger beats older news): both channels may send `alert = {n = running number, text = 'SPIKES AHEAD', sub = 'Right side, 300 m' or nil, tone = 'danger'|'bad'|'good'|'info'}`; the display shows it once per new n. Police side: main puts `input.alert` into hudFeed. Beam for Speed side: the car side puts `alert` into its own table (replaces the old `tell` text).

**BeamForSpeedHud channel** (car side -> display):
- `nitro` = {left 0..1, on, blocked, word or nil}; `fuel` = {left 0..1, electric, low}
- `lamps` = {engine = 0|1|2 (check engine: 0 fine, 1 damaged, 2 dead), oil, coolant (true = too hot), battery, brakes (true = damaged or overheated), handbrake, lights = 0|1|2, abs, tc (true = working right now), left, right (indicators), door} - only what the game really knows
- `tyres` = {fl, fr, rl, rr} each 0 fine, 1 flat, 2 gone
- `parts` = {tyres, engine, drive (gearbox, shafts, brakes, suspension), body} each 0..1 damage
- `marks` = up to 8 places for the circle: {kind = 'fuel'|'repair'|'spray'|'job'|'goal', x, y}, nearest first; the display turns them into angles with the position and heading that the big display gets
- the garage menu: `menu` = {title, rows = {{name, price, hint, can}}, pick = number} while the player stands in a repair garage, or nil

**Settled at the end of Round E**
- `lamps.left/right` say "on" the whole time; the display blinks them with the game's own `signal_L/R`. `lamps.door` also covers hood and trunk. `lamps` and `tyres` are nil until the car has reported.
- `lib/warnings.lua` also plays the sounds (`art/sound/policecommand_fx`, made by `sounds/make_sounds.py`) and writes the alerts. `boxTest` calls it as `hud.warn`; between chases `hud.quiet` feeds the display.
- Side attack: while `solo.job == 'side'` is less than 6 s from the junction, `team.sideAt` is fresh and the others make room (`Team:command`, text "Making room"); no new strikes in that time.
- `dev_tests/mock_seeds.sh`: the simulated game with four different dice. Lines "luck"/"none" may miss in one run, but not in all.

## Powers, traffic, garage, menu entry (Round G)

**BeamForSpeedHud channel, new** (CAR sends, DISPLAY draws; every field may be missing)
- `route` = {n = running number that goes up with each tap, now = {kind, name, dist}, next = {kind, name, dist} or {kind = 'off'}, left = 0..1 (time left in which another tap goes to `next`), or nil when the picker is closed}. A tap must reach the screen in the same frame: CAR sends at once on a tap, DISPLAY draws at once.
- `marks` = one entry per PLACE, not per pump. DISPLAY: a place shows from 300 m, faint, and grows stronger until 100 m. Exception: what the player asked directions to, and the goal of a job, always show.
- `nitro.on` and the speed from the police display drive the effects at the edge of the screen (DISPLAY).
- `powers` = list of {id, name, icon = 'oil'|'smoke'|'jammer'|'pulse'|'spikes'|'ghost', ready = 0..1, count, on = bool, pick = bool}, `powersKey` = key name (main sends)
**threat 'hooked'** (hudFeed): `lv` = how much the strap has left, 1..0, and `tip` = what to do now ('WEAVE', 'BRAKE', 'NITROUS') (main sends, DISPLAY draws)
**traffic.lua**: `M.start(o)`, `M.stop()`, `M.update(dtReal, dtSim, S)` with S = {me = {id, x, y, z, dx, dy, speed}, chase = bool, cops = {{id, x, y, z, dx, dy, speed, siren}}, clouds = {{x, y, r}} (smoke), oil = {{x, y, r}}, keep = {[id] = true} (cars it must not touch)}; `M.cars()` = list of {id or nil, x, y, z, dx, dy, speed, length, width} of all real cars near the player, the same table every time; `M.info()` for the test window; `M.onCrash(fn)`
**career.lua**: `M.enter()` starts the game mode from the main menu: map, car, money, garage, then `beamforspeed_main.start()`
**tuning.lua**: `M.open(place)`, `M.close()`, `M.isOpen()`, `M.update(dtReal)`; it asks `o.money()`, `o.pay(amount, what)`, `o.say(text, tone)` given by `M.setup(o)`; CAR calls `open` from a garage

## Powers on the display (Round H)

**What is sent about the powers** (does not change): `powers` = list of {id, name, icon, ready = 0..1, count, on, pick}, `powersKey`. New from the main: `powersN` = a number that goes up with every press of the "next power" key (DISPLAY shows the alert when it changes, not when `pick` changes by itself), `powersNextKey` = its key name, and each power has `max` (how many there are when full)
**The picker for directions**: `route` as in Round G, only drawn in the centre at the top now

## W, the world as life.lua hands it over every frame (Round J)

`W.time`, `W.me` = {id, x, y, z, dx, dy, vx, vy, vz, speed (m/s), length, width, damage, slide (rad between nose and way), air (true = no wheel on the ground), ratio (hp per tonne, nil = not known), nitro (bool)}, `W.cars` = `traffic.cars()`, `W.cops` = {{id, x, y, z, dx, dy, speed, siren, patrol (bool: not in a chase), out}}, `W.road` = `traffic.road(...)` for the player or nil, `W.chase` = {on, heat 1..10, unseen (s), caught}, `W.busy` = nil or 'race'|'job'|'event'|'shop' (somebody has the player's attention: start nothing new), `W.touching` = list of ids the player's car touches now.
Services in `o` at `start(o)`: `o.say(text, tone)`, `o.earn(amount, why)`, `o.pay(amount, why)` -> bool, `o.guide(x, y, z, name)` / `o.guide(nil)` (directions on the display), `o.crime(kind, x, y, z, witnessIds)` (LAW decides what follows), `o.wanted(heat, why)` (police come at once), `o.busy(name or nil)` -> false if somebody else is busy, `o.traffic` = traffic.lua, `o.random`.

## traffic.lua (Round J)

Keeps: start, stop, update(dtReal, dtSim, S), isOn, isReady, isOurs, onCrash, clear, arrive, info. New or changed:
- **Population**: spread over ALL roads of the map at the start (about 10 per km of road, 700 at most). Each driver has a stable `key` and lives until the mode ends. Far from the player (> 750 m) it only moves along its road a few times per second and costs next to nothing; within 750 m it has a copy; about 150 m before anybody could touch it, it is a real car. Nothing pops up: copies appear only beyond 700 m, whatever the rays say. After the player was put somewhere else (jump > 150 m) everything around is simply there at once, 40 m round the player are free. Wrecks: stay until the player is 400 m away, then that driver goes on somewhere far off as a new car.
- `M.progress()` -> 0..1, text ('Reading the roads', 'Building traffic: 7 of 12'...). At the start the loading screen is up (`o.screen = true`): making cars may take as long as it needs, no "stand still" rule, no black screen of its own.
- `M.cars()` -> list of {key, id (nil = copy), x, y, z, dx, dy, speed, length, width, kind, model, real}; all within 750 m. kind = 'civil' | 'patrol' | 'racer' | 'actor'
- **Patrols**: `M.lend(list)` with {{id, car (fleet kind), length, width}}: police cars, hidden, that traffic may use as the real bodies of `kind = 'patrol'` drivers. Copies are made of them like of the other cars. About one patrol per 2 km of road, at least 6 drivers for 3-4 bodies. They keep to the law and carry no siren
- `M.take(key)` -> id, x, y, z, dx, dy, speed: this driver becomes a real car now (if it is not) and leaves the traffic: its body belongs to the caller. nil when no body is free. `M.giveBack(id, kind)` -> key: a car that stands or drives there goes on as a driver from where it is
- `M.goTo(key, x, y, z, {speed = factor, reckless = bool, urgent = bool, done = fn(key)})` drives there over the road network, near or far from the player; `M.free(key)` = drives about again. `M.vanish(key)`: gone as soon as the player is > 400 m away or cannot see it at > 200 m
- `M.park({model or id, x, y, z, dx, dy, look = {hazards = bool, hood = bool, flat = 'FL' or nil, beacon = bool}, kind = 'actor'})` -> key: somebody who stands there, a copy from afar and a real car nearby, `look` on both as far as it is possible. Others drive round it
- `M.spot({near = {x, y}, min, max, where = 'shoulder'|'lane'|'road', straight = bool, out = bool (out of the player's sight)})` -> x, y, z, dx, dy, width, or nil. `M.road(x, y, z, dx, dy)` -> one table used again {on, limit (m/s), against (bool), width, dist, junction, red (bool: just went over a red light)}
- `M.nearest(kind, x, y, max)` -> entry of cars(). `M.racer(key)` -> {style = 'calm'|'wild', model, ratio}. Racers: about 1 in 14 drivers, sport models of simple_traffic with bright paints. Wild ones drive 1.4 to 1.9 times the limit and overtake
- `M.tell(key, text)` = queueLuaCommand to its real car if there is one

## Loading screen, result page and marks (Round J)

- `beamforspeed/loading.lua`: `M.show(title)`, `M.set(part 0..1, text, steps)`, `M.hide()`, `M.isUp()`; steps = {{text, state = 'done'|'now'|'next'}}. Covers the whole picture, keys do nothing under it, and it never gets stuck: the display not answering for 5 s or 180 s in all means a way out, with a log line
- BeamForSpeedHud channel, new fields (life.lua sends, every one may be missing):
 `rewards` = {n = running number, list = {{text = 'DRIFT', value = 120, unit = '3.2 s', money = 25}} (the newest three), combo = 1..n, live = {text, value, unit, part 0..1} or nil (still going on)}
 `race` = {kind, title = 'SPRINT', text = 'Be first at the bridge', place, of, gap (s, + = you lead), left (m or s), leftText, part 0..1, prize, countdown or nil}
 `event` = {title, text, left, part, tone, x, y} (what the player is in the middle of), `prompt` = {text, key} (a chance: 'Follow and flash to race')
 `stop` = {text = 'PULL OVER', fine = 180, part 0..1, laws = {'Speeding 94 in 50'}} (heat 1 and 2: police want the player to stop), `law` = {n, text = 'Ran a red light', seen = bool}
- **Result page** after a chase, a separate event `BeamForSpeedResult` {on, how = 'escaped'|'busted'|'fined'|'race', title, money, rows = {{name, value, note}}, groups = {{name, rows}}, best = {{name, value}}}: beautiful, readable in 5 s, does not stop the game, goes away with a key, by itself after 14 s, or when the next chase starts
- Marks on the circle: new kinds 'race', 'event', 'patrol' (patrol only within 250 m)

## races.lua (Round J)

`M.start(o)`, `M.stop()`, `M.update(W, dt)`, `M.fields(hud)`, `M.isRunning()`, `M.onBusted()`. Follow a racer (within 45 m, his way) while driving recklessly (fast, close, wrong side, drifting) for about 4 s: he takes the challenge. A calm one can say no. Types at least: sprint through traffic to a point, overtake and lead for x s, get away from him (outrun), stay on him (tail), top speed duel, long run with checkpoints. Which one depends on the place, the road and both cars. Prize from the type, the length, the traffic and the difference in hp per tonne (weak car against strong pays a lot, the other way round little). Stake optional. The rival drives with his own rubber: a fair opponent, may crash, may lose the way, no teleports, police may chase both. `traffic.take` gives his car, `giveBack` returns it

## events.lua (Round J)

`M.start(o)`, `M.stop()`, `M.update(W, dt)`, `M.fields(hud)`, `M.needs()` -> list of full vehicles to make on the loading screen {{model, config, what}}, `M.stock(what, id)`. At least: somebody pulled over by a patrol, broken down in the lane, flat tyre or open hood on the shoulder, bank convoy to rob, and eight or more ideas of your own, of which at least five are built. One to three around at any time, made beyond 700 m or out of sight, met by chance, never announced from far away unless that belongs to it. Small ones pay little, the convoy pays well and brings heat 4 or more

## Law, rewards, statistics (Round J)

Plain rules, no game calls. `law.new(random)`, `law.update(l, W, dt)` -> list of new offences {kind, text, fine, weight, x, y, seenBy = 'patrol'|'witness'|nil}. Speeding (from 20 % and 15 km/h over the limit, in three steps), red light, wrong side, hitting a car, hit and run, hitting a police car, street racing, reckless driving. A patrol sees it within 120 m in front of it, 40 m otherwise, with free sight (`W.sees(cop)` given by life.lua). Drivers who were hit, or saw a bad crash, may call the police: takes 6 to 15 s, the caller has to be able to, one can be out of reach first. `law.call(l)` -> {x, y, z, heat, why} when a call gets through. `law.crime(l, kind, x, y, z)` for others
`rewards.new()`, `rewards.update(r, W, dt)` -> list of finished {text, value, unit, money}, `rewards.live(r)`: air time with a good landing, drift, near miss, high speed held (200 km/h and more), wrong side, two wheels, long clean drive, close pass between two cars, handbrake turn, jump distance... combo, no farming, about $5 to $80 each and a sum that stays far below one good escape. Paid only after success (a crash loses the running one)
`chasestats.new()`, `.update(s, W, dt)`, `.offence(s, o)`, `.hit(s, {kind = 'cop'|'civil'|'thing', damage})`, `.event(s, what)`, `.result(s, how)` -> rows for the result page, `.total(save, s)` for lifetime records: time, distance, top speed, average, top heat, laws broken by kind with counts, fines due, damage to police and to traffic in dollars, police cars disabled, civilians hit, roadblocks passed, spikes dodged, near misses, longest jump, longest drift, money

## Between the modules (Round K)

- `traffic.prop({car = 'cruiser', x, y, z, dx, dy})` -> handle: a parked car that is only scenery, a copy for good, never real, no driver. `traffic.unprop(handle)`. life.lua parks police cars at the station with it.
- `traffic.cars()` entries keep `kind = 'patrol'`. A body with police paint is never a civilian, a civilian never has police paint.
- W.race = key of the rival (or of the racer being asked) while a race is being arranged or run: MINDS never lets that driver pull over, stop for the player, be robbed of its body or be sent away. RACES sets it through `traffic.keepFor(key, true/false)`, MINDS offers that.
- Display data the main sends in BeamForSpeedHud: `look` = heading of the camera (rad, same sense as `me` heading in the map data, already on the feed); marks of kind 'patrol' carry `range` (m, how far it notices things), `sees` (true: has a free view of the player now), `id`, `vx`, `vy` (m/s); all moving marks carry `id`, `vx`, `vy`; `risk` = {text = 'Speeding', near = 0..1} or nil: the player is doing something and a patrol is close enough to notice.

## Between the modules (Round L)

- Search area (15). POLICE: `getChase().lookout = {x, y, r, since}` while they have lost the suspect, nil when they see it: x, y = where it was last seen (moves only when somebody sees or hears it again), r grows slowly from about 120 to about 450 m with what the suspect could have driven. Most cars search inside it, some outside. hudFeed passes it on as `hud.lookout`, the map draws a red dashed circle with a "last seen" mark in the middle.
- Hideouts (7). marks of kind 'hideout' `{x, y, r, inside}` in the marks of BeamForSpeedHud (cold blue circle), 2 to 4 at a time, only while they search. `policecommand_boxTest.hideout(factor)`: POLICE multiplies the speed of the escape timer with it (1 = none, about 2.5 inside a hideout), and no car searches a hideout on purpose. The old "cooldown" circle around the last place goes away.
- Law (9). `hud.law.seen` is true only when a police car or an officer saw it; new `hud.law.by` = 'police' | 'witness' | nil. The display writes "Police saw it" only for 'police', "Somebody called it in" for 'witness', nothing otherwise.
- `hud.risk` = {text, near}, as in Round K, but earlier: `range` of a patrol grows with the player's speed (main).
- Speed (12): `hud.v` = speed over ground in m/s from the car itself, sent by main; the speedometer shows this one and never the wheels.
- Phone. `hud.phone = nil | {title, rows = {{text, note, icon, off}}, at = 1.., time = '14:05', say}`; DISPLAY draws it: slides up from the bottom centre, an old mobile phone (own drawing), rows as a list, the chosen one marked, `off` rows grey. Icons by name: mechanic, garage, fuel, race, police, car, map, close.
- Fade (mechanic). `hud.fade = 0..1`: DISPLAY draws a black sheet over everything of the HUD's page.
- Start. `beamforspeed_main.start({file = ..., mode = 'freeplay' | 'career', rules = 'arcade' | 'realistic'})`; MENU calls it through career.lua and keeps `mode` and `rules` in what it saves about the running game. main.lua enforces them. Freeplay has no money, no jobs, everything is free; nothing of it is written into a career save.
- Debug (16). `beamforspeed_career.debug()` -> true when the player ticked "Debug" on the BeamForSpeed page; saved in `settings/beamforspeed/options.json`. POLICE: the Police Command window (ImGui), its key and its menu entry are there only when that says true. The mod's chase does not depend on it.
- Wrecks. POLICE makes knocked out cars usable again (hidden, repaired, out of the player's sight) without a tow truck, so that heat 10 really has its cars. `getUnits()` keeps `car` = kind; the new unit has kind 'ram' (Starlander), mark `ram = true`.

## Lasting heat, garage, crew, rivals (Round S)

- `lib/carbook.lua` + `owned.lua`: the garage of the career (12 cars) and the heat of each car (0 to 10, 100 points). It grows with what the police know of, cools slowly, new plates and paint take some off once. `extras.known(level)`: patrols recognise it, more of them come, a chase begins at `carbook.startHeat`. The parts of parked cars: `settings/beamforspeed/cars/<save>_<id>.json`; `owned.wipe(save)` when a new game begins in a slot.
- `lib/crew.lua` + `crewwork.lua`: eight people, called over the phone. `P/boxTest.lua`: `M.decoy`, `M.cool`, `M.ahead`.
- `lib/rivals.lua` (rules, list) + `rivalwork.lua` (game): ten rivals, career only. Out: `races.challenge(c)`. Back: `races.outcome()` -> {id, how} once after EVERY race, polled by main through extras and life. The stake is paid by rivalwork, never by races.lua. His car comes with 25 points of heat; no room = money.
- `deck.lua` (extension `beamforspeed_deck`) + `BeamForSpeedDeck/deck.js`: one page with cards for cars, dealer, crew, rivals. In the title menu `menu.js` puts the same deck.js into its pages 'cars' (first car) and 'own' (cars of a save) with `clear: true`. A page = {title, sub, cards, at}; a card = {id, name, line, picture or icon + tone, n, big, text, rows, bars, heat, heatPart, heatName, tag, lock, dim, actions = {{id, text, price, off, sure}}}.
- `career.play(slot, map, 'car<id>')` changes the car of a save before it loads.

## Switches of the car and the pose (Round W)

- `beamforspeed/cockpit.lua` (`beamforspeed_main.cockpit`) + vehicle `beamforspeed/controls.lua`: `hud.controls = {{id, name, state, tone = '' | 'on' | 'off', pick}}` (only what this car has, {} = nothing), `hud.controlsKey`, `hud.controlsNextKey`. Keys: actions `beamforspeed_control` (]) and `beamforspeed_nextControl` ([). The car says it by itself when something changes; it stops 6 s after the last `hello`.
- Event `BeamForSpeedPose` [clock, x, y, heading, camera, vx, vy], with every picture from `onPreRender`, x, y = middle of the box of the car. Not sent while nothing moves. For 250 ms after one the `me` and `look` of the big messages do not move the map.
- `hud.race.quit = {key, part = 0..1 while held}`: a small line at the bottom of the race card.
- The game draws its pages without the graphics card. So: nothing big that is blurred, filtered, scaled or turned by the browser, nothing full-screen that fades, empty canvases hidden. Measure with `node dev_tests/hud_perf.mjs`.

## BeamForSpeedHud channel (Round W)

**New on the BeamForSpeedHud channel** (all may be missing)
- `unit` = 'points' | nil. In Freeplay everything that is a sum of money is points: the display writes "1,250 pts" and never "$", negative sums as "-350 pts" in the tone "bad". The result page and other pages get the same `unit`. In Career it stays "$" (POLICE sends, DISPLAY draws)
- `rewards` keeps its fields and gets `mult` = 1 .. (the multiplier now, one decimal), `chain` = 0..1 (time left until the row ends), `items` = list of at most 4 {id, name, value, live = bool} (POLICE sends, DISPLAY draws)
- `detector` = {kind = 'laser' | 'patrol', level = 0..1 (1 = right there), left = seconds until he comes after you or nil, speed = km/h now, limit = km/h, text = short} or nil (POLICE sends, DISPLAY draws; the beeps are played by POLICE)
- `stop` keeps its fields and gets `phase` = 'ask' (just now, in the middle) | 'aside' (he drives on: small, at the edge) (POLICE sends when known; DISPLAY may do it by time and speed alone)
- `target` = card of a money transport the player is near: {name, tier, tiers, reward = {lo, hi}, guards = text, armour = 0..1, heat, how = short text, near = 0..1} or nil (main sends, DISPLAY draws)
- `event.part` of a robbery is how much of the truck is LEFT, `event.partName` = 'Condition' (main)
- `card` positions of the panels above the cars: sent by `carcard.lua` with the pose of every picture (DISPLAY on both sides)

**Display, as built (Round W)**
- `BeamForSpeedPose` has four more while a panel stands beside a racer's car: p[7] = 1 in the picture | 2 out of it to the left | 3 to the right, p[8], p[9] = place of his roof 0..1 from the left and the top, p[10] = m away. `hud.card` = {id, name, style, his, mine, kind, kindKey, go, goKey, dare}. Both from `carcard.lua`: `set`, `place`, `fields`, `sees`, `interest`
- `races.interested()` = key of the racer the player shows interest in, or false
- `BeamForSpeedStyle`: `unit(u)`, `sum(v, sign)`, `sums(sentence)`, `cash(c, v, x, y, size, color, {sign, mark})`. No screen writes a "$" by itself, the garage and the career saves excepted
- Tests: `node dev_tests/hud_w_test.mjs`, `carcard_test.lua`, `carcard_glue_test.lua` (the panel with the real races.lua)

## Fuel, events, revs (Round X)

**New between them**
- `hud.fuel` = {title, part = 0..1 the tank now, litres = bought so far, cost = so far, price = per litre, key = 'T', on = he holds it, full = bool, broke = bool} | nil while he stands at a pump (POLICE sends with every change, DISPLAY draws). Letting go of the key stops at once and what was filled is kept and paid for
- Sounds: `ear('refuel_start')`, `ear('refuel_loop')` (a loop of 2.0 s: POLICE plays it again every 2.0 s while it runs), `ear('refuel_end')`, `ear('event_new')` (played by the main)
- `hud.news` with `kind = 'event'` for the alert of a random event: main passes it as `say(text, tone, {kind = 'event', title = ..})`; POLICE hands the third value on unchanged, DISPLAY draws it at the top, small and calm
- `W.me.revs` = {level = 0..1, time = s he has been revving while standing or slower than 15 km/h, 0 when not} (POLICE measures, events.lua reads it for the event "take the patrol off somebody": revving next to the patrol makes him come after the player)

**Notes on the fields**
- `hud.fuel` is already the fuel gauge of the dial (main.lua sets `hud.fuel.left / electric / low` with every message). Do NOT replace that table: put the fields of the pump INTO it (`hud.fuel.title, part, litres, cost, price, key, on, full, broke`) and set them to nil when he leaves the pump, or send them apart as `hud.pump`. The display takes both. The panel is there as long as `title` or `litres` is there. For an electric car `litres` = kWh and `price` = per kWh (`electric = true` changes the words). While the panel is there the ordinary `hud.prompt` is not drawn
- Interceptor (point 10), wrong in Lua: `lib/hudFeed.lua`, `add(site.strips and site.strips[1] and 'both' or 'block', ...)` sends a waiting interceptor (`site.kind == 'chaser'`) as `k = 'block'`, and `warnings()` then adds a second warning 'block' from `ahead`. Wanted: `k = 'chaser'` for such a site in `blocks`, `ahead.k = 'chaser'`, and `kind = ahead.k == 'spikes' and 'spikes' or ahead.k == 'chaser' and 'chaser' or 'block'`. The display knows `k = 'chaser'` everywhere. Until then it only recognises an interceptor once its warning 'chaser' is there
- Alert of an event: `hud.alert.kind = 'event'` and `hud.alert.title` (the third value of say) are enough. `hud.news = {n, kind = 'event', title, text}` works as well

**As built**
- `hud.fuel` holds the gauge as before and, only while he stands at a pump, `title, part, litres, cost, price, key, on, full, broke`. `litres` and `cost` start at 0 at every new station
- `W.me.revs` = {level, time} is there with every frame. Breaks up to 0.9 s count as one row, 0 from 15 km/h on. Without any event a patrol within 25 m comes at heat 1 after about 4 to 6 s of it (`provoke` in life.lua)
- `W.cops[i].secret` = true: an unmarked car that hides. Do not show it and do not talk about it
- A call to the police with no chase on starts no chase any more: `lookFor` in life.lua sends patrols to the place of the crime (lib/lookout.lua). `service.wanted(...)` works as before

## Round Z

- hud.event {title, text, info, left, part, x, y}: drawn by PoliceChaseHud (drawEvent), one line top centre, info for 8 s. No card in BeamForSpeedHud any more.
- hud.passed = true: the player has driven on, the words of the offer go. hud.beeps = 0..1: the detector beeps for a patrol, its sign flashes.
- hud.detector only while a speed gun measures (kind laser). Sound: detector_laser.
- After the arrest boxTest sends the idle display at once (try.busted and hud.always), so the game's own gauges do not come up.
- pursuit.lua learns `answers` (how much steering this car needs), racers only.

## Round AA

- main.lua eventWay with via: no column of the game (clearPathOnReachingTarget = false), races.lua draws its own at race.target.
- trafficmind.lua mood(): what a driver makes of a fast car, thrown anew each time (moves, much, swift, look, wait, eases).

## Round AB

- `traffic.raceReady(key)`: may this racer be asked for a race? Only when a body of his own model is free for him. races.lua asks every 0.5 s and offers no card and no prompt otherwise. `traffic.ownBody(d)` gets him that body: whoever sits in it moves to a copy or is put somewhere else. `anyBody` lends a racer's car to an ordinary driver only while no racer of that model is out.
- races.lua: he agreed but no car came within `NO_CAR` (3 s) -> "He cannot race right now", 30 s pause. Never wait without an end.
- `law.vanished(l)`: the case ends without cost and without a call. life.lua `otherGone(h)`: the car he hit no longer exists, or stands more than 120 m from the spot, for 0.7 s while the player is still near or has reset.
- senses.lua `groundAt`: what is overhead (a bridge) is not a wall.
- racePlan: `halts(c)` and `meets(c, me)`: a car that will stop at its side road is not a car in the way. racePilot: cars on another level (3 m) are not in the way.
- racer.lua `drags()`: full gas and no gain -> `race.drags` -> the race ends, "His car is broken".
- telemetry: `B,t,id,s,l,v` = the car he brakes for. Copies are written as `c<key>`.
- Radio: clip names may end in `b` (`cmd_copy_1b`): the second speaker for cmd, a1, b1 and air. voices.lua picks one per chase, the other one in the next. voice_lines/fetch_takes.py saves takes from tool answers.

## Round AC

- lib/smoothWay.lua: `solve(E, P, W, lo, hi, from, slope, long, h, K)`: the way a rival really takes, one least-squares curve from where his car is and how it moves over to the line he wants. K = how much the line under it bends (from the AI roads of the map), so the whole way bends little, not only the part beside the line. `M.at(E, x)` reads it.
- racePilot.lua `M.WAY`: least / most = s to get over, part = share of the free grip, from = m/s from which it counts, sees = how fast the plan learns where he really is, late = s until his car answers the wheel (0.25; the recordings say 0.3-0.5 s and half as strong above 70 km/h), near / wide = how much the place half as far ahead counts in narrow bends, round / by = K. While this runs the old hand smoothing (HANDS, PULL, CUT) is off. FROM, TO, FOLLOW = 0.7, 0.1, 0.65 (0.8 was too late: he braked in the bend and ran wide). round = 0: K is off, with it he cut off the road in bends. learn = 3: what the car turns less than asked is asked for on top (`p.more`).
- racePlan.lua `plan.A[k], plan.B[k]`: room to the left and right between the cars at every step of the plan.
- roadnet `Line:place(x, y, from, to, wide)`: wide was cut off at 40 m; a rival further out in a field got no orders.
- life.lua `otherAt(h)`: the hit driver is known by his key only, never by the body of the car (bodies are reused); the mark stays where the crash was.

## Round AD

- Radar: one sound, detector_laser, from every 1.0 s far away to every 0.24 s close by. No steady tone. Panel still only for a real speed gun.
- The racer swung from side to side at 2 Hz (48 % of one recorded race): Round AC's `learn = 3`, `late = 0.25`, `near = 1` together with the driver's own correction in pursuit.lua steerFast. Now late 0.1, near 0.25, learn 0.5 from what was missing over 0.5 s (`calm`, `p.lack`).
- The gas: bend load is judged without the wobble of the car, only when it wobbles (`shaky` in racer.lua feet() and pursuit.lua follow(), racers only). Always judging it so made him 7 km/h slower.
- race_drive_test.lua: DEAD = dead time at the wheel in s. The car as it is in the game: STEER=.45 DEAD=.08 LATE=.15 (LATE=.25 alone hides swinging). Check also .06/.08/.8, .1/.15/.65, .14/.12/.5. Output has wag (swinging) and coast / lifts (gas).

## What a patrol sees, jams (Round AG)
- `law.faces(c, x, y)`: patrols only see in front of them (`M.fan(c)`: FAN driving, FAN_STILL standing, half angles in rad), and all round within `M.NEAR` m. Marks of kind 'patrol' carry `h, fan, near` for the display.
- `policecommand_boxTest.freed()`: the busted page is closed, so the arrest ends now and does not wait for its own time.
- `law.letGo(l)`: the peace after busted ends early in `touch()`: one hit of M.RAMS or two of M.SHOVES on a police car.
- `Mind:roll(d)`: a real car that gave up (`Mind:pinned`) rolls to the edge. traffic.lua `drive()` gives it the speed. `d.tryAgain`: then it drives on if it can.
- `Mind:across`: `stands` = somebody who waits on another road with his body in our way. Real cars only.
- driverCore.lua `offTheRoad(e, cmd, v)`: a police car beside the road at speed slows down, unless it shall go there.
