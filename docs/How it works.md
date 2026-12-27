# How it works

Every feature of Beam for Speed with its rules and numbers, and which file does what. The numbers come from the code of December 2026.

> **Starting a new AI session?** Read [The mod in short](#the-mod-in-short), [How the code is built](#how-the-code-is-built) and the chapter you are going to change. Names in brackets after `Code:` are the constants and functions to search for. If a number here differs from the code, the code is right: correct this file.

Paths after `Code:` start in `policecommand/lua/`, or in `policecommand/` when they begin with `ui/`, `art/` or `settings/`.

## Contents

- [The mod in short](#the-mod-in-short)
- [Heat and the police response](#heat-and-the-police-response)
  - [How the police notice you](#how-the-police-notice-you)
  - [The traffic stop, heat 1 and 2](#the-traffic-stop-heat-1-and-2)
  - [Heat 1 to 10](#heat-1-to-10)
  - [How heat rises and falls](#how-heat-rises-and-falls)
  - [Heat of the car (career)](#heat-of-the-car-career)
  - [How a chase begins](#how-a-chase-begins)
  - [How a chase ends](#how-a-chase-ends)
  - [Fines and payouts](#fines-and-payouts)
  - [Result page and records](#result-page-and-records)
  - [What happens to police cars afterwards](#what-happens-to-police-cars-afterwards)
  - [Dispatch: who comes, who is replaced](#dispatch-who-comes-who-is-replaced)
  - [The police fleet](#the-police-fleet)
  - [Performance limits](#performance-limits)
- [Police tactics and abilities](#police-tactics-and-abilities)
  - [Teams, seats and leaders](#teams-seats-and-leaders)
  - [Officer characters](#officer-characters)
  - [Roles in front and behind](#roles-in-front-and-behind)
  - [The team plan](#the-team-plan)
  - [Aggression](#aggression)
  - [Strikes: PIT, ram, side push, head-on](#strikes-pit-ram-side-push-head-on)
  - [Turn ram](#turn-ram)
  - [Boxing in](#boxing-in)
  - [Squeeze](#squeeze)
  - [Rolling roadblock](#rolling-roadblock)
  - [Cutting you off and other solo jobs](#cutting-you-off-and-other-solo-jobs)
  - [Side road attack](#side-road-attack)
  - [Rammer](#rammer)
  - [Roadblocks](#roadblocks)
  - [Funnel](#funnel)
  - [Spike strips](#spike-strips)
  - [EMP](#emp)
  - [Grappler and net](#grappler-and-net)
  - [What they learn about you](#what-they-learn-about-you)
  - [Helicopter](#helicopter)
  - [Sight](#sight)
  - [Police in your smoke](#police-in-your-smoke)
  - [Search after losing sight](#search-after-losing-sight)
  - [Warnings and sounds](#warnings-and-sounds)
  - [How a police car drives](#how-a-police-car-drives)
  - [Getting unstuck and giving up](#getting-unstuck-and-giving-up)
  - [Hits and knocking out a crew](#hits-and-knocking-out-a-crew)
  - [Radio](#radio)
  - [Debug windows](#debug-windows)
  - [Road view](#road-view)
  - [Computer suspect for tests](#computer-suspect-for-tests)
  - [All abilities](#all-abilities)
- [The player: driving, powers, money, garages, screens](#the-player-driving-powers-money-garages-screens)
  - [Starting a game](#starting-a-game)
  - [Modes and rules](#modes-and-rules)
  - [Keys](#keys)
  - [Money and points from chases](#money-and-points-from-chases)
  - [Nitrous](#nitrous)
  - [The four powers](#the-four-powers)
  - [Fuel](#fuel)
  - [Garages](#garages)
  - [Exchanging insurance after a crash](#exchanging-insurance-after-a-crash)
  - [Taking and changing cars](#taking-and-changing-cars)
  - [Hideouts](#hideouts)
  - [Driving rewards](#driving-rewards)
  - [Radar detector and speed gun](#radar-detector-and-speed-gun)
  - [Switches of the car](#switches-of-the-car)
  - [Phone](#phone)
  - [Pages with cards](#pages-with-cards)
  - [The driving display](#the-driving-display)
  - [Pause menu, options and windows](#pause-menu-options-and-windows)
  - [Sounds](#sounds)
  - [Cameras](#cameras)
- [Street races](#street-races)
  - [The racers in the traffic](#the-racers-in-the-traffic)
  - [Finding a racer](#finding-a-racer)
  - [The card above the car](#the-card-above-the-car)
  - [Asking for a race](#asking-for-a-race)
  - [From yes to the start](#from-yes-to-the-start)
  - [All race kinds](#all-race-kinds)
  - [The route](#the-route)
  - [The prize](#the-prize)
  - [What ends a race early](#what-ends-a-race-early)
  - [Traffic and police during a race](#traffic-and-police-during-a-race)
  - [The race panel](#the-race-panel)
  - [The result page](#the-result-page)
  - [Keeping the race close](#keeping-the-race-close)
  - [How the opponent drives](#how-the-opponent-drives)
  - [Ordinary racers and career rivals](#ordinary-racers-and-career-rivals)
  - [The telemetry recorder](#the-telemetry-recorder)
- [Traffic, world and road events](#traffic-world-and-road-events)
  - [Traffic: who is on the map](#traffic-who-is-on-the-map)
  - [Loading](#loading)
  - [Performance steps](#performance-steps)
  - [Cars in the traffic](#cars-in-the-traffic)
  - [Driver types](#driver-types)
  - [Normal driving](#normal-driving)
  - [Reactions to a fast player](#reactions-to-a-fast-player)
  - [Reactions to sirens, crashes, smoke and oil](#reactions-to-sirens-crashes-smoke-and-oil)
  - [Drivers who help or hinder the police](#drivers-who-help-or-hinder-the-police)
  - [When you hit somebody](#when-you-hit-somebody)
  - [Search after a call](#search-after-a-call)
  - [Patrols and parked police](#patrols-and-parked-police)
  - [Aftermath: wrecks and tow trucks](#aftermath-wrecks-and-tow-trucks)
  - [Road events: general rules](#road-events-general-rules)
  - [All road events](#all-road-events)
  - [Small events in detail](#small-events-in-detail)
  - [Money transports](#money-transports)
  - [Places on the map](#places-on-the-map)
- [Career](#career)
  - [Saves](#saves)
  - [New career](#new-career)
  - [Money](#money)
  - [Jobs](#jobs)
  - [Own cars](#own-cars)
  - [Car heat](#car-heat)
  - [The ten rivals](#the-ten-rivals)
  - [Crew](#crew)
  - [Tuning garage](#tuning-garage)
  - [Menu screens](#menu-screens)
  - [What unlocks what](#what-unlocks-what)
- [How the code is built](#how-the-code-is-built)
  - [Where things live](#where-things-live)
  - [Who starts whom](#who-starts-whom)
  - [What happens every frame](#what-happens-every-frame)
  - [Messages to the screens](#messages-to-the-screens)
  - [File by file: the police](#file-by-file-the-police)
  - [File by file: the game mode](#file-by-file-the-game-mode)
  - [File by file: inside the cars](#file-by-file-inside-the-cars)
  - [Files the mod writes](#files-the-mod-writes)
  - [Tests and tools](#tests-and-tools)
  - [Limits of the game to know about](#limits-of-the-game-to-know-about)
  - [Design rules](#design-rules)
  - [Where to start for a change](#where-to-start-for-a-change)
  - [Releases](#releases)
  - [Not built yet](#not-built-yet)

## The mod in short

Beam for Speed is a police chase and street racing mod for BeamNG.drive 0.41. The player drives. The mod brings its own traffic, patrol cars, police, races, events, garages and money, and its own driving display and menus.

| Mode | State | What it is |
|---|---|---|
| Freeplay | Works | Any car, any map. Counts points from 0, nothing is saved except the last choice |
| Career | Beta | Three saves. Dollars, own cars, jobs, tuning, crew, ten rivals, heat that stays with each car |
| Police RTS | Not built | Command the police from above. Only a locked card in the menu |

| Rules | What they allow |
|---|---|
| Arcade | Everything the game allows |
| Realistic | Freeplay only. No resets, no teleports, no switching or taking cars, no other "fun" keys. A broken car needs the mechanic |

One round of play, in order:

1. **Loading.** All cars are made once, behind a loading screen. No car is made while you drive.
2. **Free driving.** Traffic, patrols, races, events, jobs, garages. Good driving pays small rewards.
3. **Trouble.** A patrol sees an offence, or somebody you hit calls the police. At heat 1 and 2 they want you to stop and pay.
4. **Chase.** From heat 3 they stop you by force. Heat climbs to 10.
5. **End.** You get away (money, police go back on patrol) or you are busted (a fine). A result page shows the numbers.

Words used in this guide:

| Word | Meaning |
|---|---|
| Heat | How badly the police want you in this chase, 1 to 10 |
| Car heat | Career only. What the police remember about one car, between chases |
| Unit | One police car in a chase |
| Alpha, Bravo | The two police teams, up to four cars each, with one leader |
| Command | The voice on the police radio that gives orders |
| Air 1 | The helicopter |
| Real car | A car with full physics |
| Copy | A light, rigid stand-in for a car that is further away |
| Racer | Somebody in the traffic you can race |
| Rival | One of the ten named racers of the career |

## Heat and the police response

Heat is a level from 1 to 10. It decides how many police cars come, which cars they are, and what they are allowed to do.

| Term | Meaning |
|---|---|
| Heat 1 and 2 | A traffic stop. They follow, never touch you, and you pay a fine |
| Heat 3 to 10 | A chase. They stop you by force. It ends with an arrest or an escape |
| Car heat | Career only. What the police remember about one car between chases, 0 to 10 |
| Tier | Heat in five steps, used to pick cars and tuning: heat 1 and 2 = tier 1, 3 and 4 = tier 2, 5 and 6 = tier 3, 7 and 8 = tier 4, 9 and 10 = tier 5 |
| Points | Behind the heat level is a number from 0 to 100. Points move, the level follows |

### How the police notice you

#### Patrol cars

| Rule | Value |
|---|---|
| Patrol cars on the whole map | One per 4.5 km of road, at least 5, at most 14. They keep 900 m apart |
| With full physics at the same time | 3 (cars of the police garage, lent to the traffic) |
| Next patrol near you after the last one left | 15 to 60 s, shorter by 7 % per car heat level |
| Chance that a second one comes along | 25 %, plus 5 % per car heat level. It stays 350 m from the first |
| How far a patrol sees | 100 m, plus 6 m per car heat level |
| Where a patrol looks | Driving: 69° to each side of its nose. Standing: 100° to each side. Closer than 22 m it notices you all round |
| Height difference | At most 12 m |
| Line of sight | Needed. Walls and hills block it. A patrol under a bridge does not see who drives over it, and the other way round |
| A patrol that is busy or has its siren on | Only notices offences with weight 3 or more, within 50 m |

- The fan in front of a patrol on the map is what it sees. The small circle around it is the 22 m.
- You get a risk warning from 120 m, or 6 s of travel, outside the circle.
- An offence that lasts (speeding, wrong side) is noticed as soon as a patrol looks. They look every 0.2 s.
- An offence of one moment (red light, crash) is still seen by somebody who looks within 0.7 s.
- After seeing something, a patrol needs 0.8 to 1.5 s to decide.

Code: `ge/extensions/beamforspeed/lib/law.lua` (RANGE, M.update), `ge/extensions/policecommand/lib/sight.lua` (M.sees), `ge/extensions/beamforspeed/traffic.lua` (patrol.watch, addPatrols)

#### Every offence

Weight is how serious it is. Levels are separated by a slash.

| Offence | When | Fine | Weight | How long you must do it | Counts again after |
|---|---|---|---|---|---|
| Speeding 1 | 20 % over the limit and at least 15 km/h over | $60 | 1 | 2 s | 30 s |
| Speeding 2 | 40 % over and at least 30 km/h over | $130 | 2 | 1.5 s | 30 s |
| Speeding 3 | 80 % over and at least 60 km/h over | $260 | 3 | 1.2 s | 30 s |
| Red light | Through it faster than 11 km/h | $120 | 1.5 | At once | 4 s |
| Wrong side of the road 1 / 2 | Faster than 29 km/h, not in junctions | $140 / $220 | 1.5 / 2.5 | 3.5 s / 9 s | 30 s |
| Reckless driving 1 / 2 | The reckless meter reaches 5 / 9 (see below) | $200 / $320 | 2 / 3 | See meter | 45 s |
| Street racing | In a race and 20 % over the limit (over 60 km/h where there is no limit) | $300 | 3 | 4 s | 60 s |
| Did not stop for the police | Heat 1 or 2, faster than 50 km/h, seen in the last 2 s. Also when you ignore or leave a stop | $200 | 2 | 12 s | 30 s |
| Hit a car 1 / 2 / 3 | Impact under 29 / under 58 / from 58 km/h, and it was your fault | $150 / $300 / $500 | 2 / 3 / 5 | At once | Same car within 5 s only if worse |
| Hit and run | You leave after a crash while somebody calls | $350 | 4 | At once | |
| Hit a police car 1 / 2 / 3 | Same impact steps | $400 / $550 / $700 | 6 / 7 / 9 | At once | Same car within 5 s only if worse |
| Damaged property 1 / 2 | You knock over things | $100 / $200 | 1 / 2 | At once | |
| Stole a car | In the code but never triggered. Taking a car only gives that car 6 points of car heat (career) | $500 | 5 | | |
| Robbery | The robbery event | $900 | 10 | At once | |
| Revving at the police | See below | $80 | 1 | About 5 s | 30 s |
| Known car 1 / 2 / 3 | A patrol recognises your car. Car heat 2 to 4 / 5 to 7 / 8 to 10 | $120 / $240 / $400 | 1 / 1.5 / 2 | See "Heat of the car" | |
| Anything else | | $100 | 1 | | |

**Speed limits.** A lower limit counts only after you have been in it for 2.5 s.

**Reckless meter.** It runs from 0 to 12 and falls by 0.5 per second.

| What you do | Per second |
|---|---|
| Slide sideways above 43 km/h | +1 |
| Wrong side above 72 km/h | +0.7 |
| In the air above 54 km/h | +0.8 |
| Also speeding level 2 / level 3 | +0.4 / +0.8 extra |

**Whose fault a crash is.** Yours if you were closing in at 5.4 km/h or more and at least 90 % as fast as the other car, or if you were on the wrong side. An impact under 11 km/h is a nudge and is ignored.

**Revving.**

1. You are within 25 m of a patrol that drives slower than 22 km/h, you drive slower than 15 km/h, and it can see you.
2. After about 1.8 s of revving: "The officer looks at you. Rev on and he comes after you".
3. At about 5 s it is an offence and the patrol comes after you.

Code: `ge/extensions/beamforspeed/lib/law.lua` (RULES, M.update, M.crime)

#### From offence to heat

All open offences are added up in a book. A repeated offence counts 50 % more each time, up to four times.

| Weight in the book | Heat it starts at |
|---|---|
| Under 3 | 1 |
| 3 to under 6 | 2 |
| 6 to under 9 | 3 |
| 9 and more | 4 |

- **Known car:** in the career a hot car starts higher. See "Heat of the car".
- **Stale book:** if no police came for 25 s, the book is emptied.
- **While you are at heat 1 or 2,** a worse book raises the heat one level at a time, at most every 15 s. Hitting a police car goes straight to heat 3 or 4.
- **From heat 3** the book no longer changes the heat. The chase does that itself.

Code: `ge/extensions/beamforspeed/lib/law.lua` (M.update), `ge/extensions/beamforspeed/life.lua` (M.wanted)

#### What a patrol forgives

| Case | What happens |
|---|---|
| Warning | Total weight 1.5 or less, no warning in the last 180 s: 50 % chance. Lights for 4 s, "Slow down. The police are watching", then 8 s in which small things are free. The book is cleared |
| After a stop or a chase | Offences with weight under 3 are free for 10 s. Your car is not recognised for 45 s |
| Small bumps | Under 11 km/h they never count |
| Short overtaking | The wrong side counts only after 3.5 s |

`M.REST` (30 s in which the officer who wrote the ticket forgives small things) is in the code but not used: nobody passes the officer to `law.paid`.

Code: `ge/extensions/beamforspeed/lib/law.lua` (M.rest, M.paid, M.CALM, M.REST)

#### Drivers and witnesses who call

A driver you hit can phone the police, and so can people who saw it. The clock, the chances, the insurance exchange and hit and run are in [When you hit somebody](#when-you-hit-somebody).

**Reports during a chase.** They only matter while the police have lost you, or have not seen you for 4 s.

| Who | How fast |
|---|---|
| Patrol | At once |
| Driver you hit | 2.5 to 4 s |
| Bystander within 70 m | 3.5 to 5.5 s |

| What a bystander reports | Chance |
|---|---|
| Speeding | 50 % |
| Wrong side | 35 % |
| Reckless driving, damaged property | 50 % |
| Serious crimes (weight 5 and more) | Always |

A report moves the search to that place and turns the escape clock back. How much is the weight / 8 x 160 %, so from weight 5 on it starts again at 0. The next report counts after 8 s, or at once if it is worse. The jammer blocks reports.

Code: `ge/extensions/beamforspeed/lib/law.lua` (calls and reports), `ge/extensions/policecommand/lib/search.lua` (Search:report)

#### The search after a call

Somebody called, but no patrol saw you. One or two patrols look for your car around the place of the crash. See [Search after a call](#search-after-a-call).

#### Speed gun

| Rule | Value |
|---|---|
| First one | After 45 to 90 s |
| Next ones | Every 90 to 180 s |
| Needs | You drive faster than 29 km/h, no chase, no event |
| Place | 400 to 1,300 m ahead, on the shoulder of a road with a limit of 58 km/h or more and 100 m of straight road before it. Up to 6 places are tried at a time |
| Car | 50 % a marked patrol, 50 % a hidden unmarked interceptor that is not on the map or the detector before it measures |
| Measures from | 250 m, the hidden one from 150 m |

1. You are too fast for 0.3 s: the laser is on you. The radar detector plays its laser sound.
2. You have 3 s to slow down.
3. Slow for 0.4 s: "Slow enough. You can go".
4. Still too fast: you are caught for speeding and the car comes after you.

- It loses you when it does not see you for 1.2 s (hidden: 2.5 s) or beyond 300 m. After 4 s it can measure again.
- It leaves after 240 s if you are more than 400 m away, or at once when you are more than 1,300 m away.
- With its normal eyes a speed gun car ignores everything with weight 3 or less.
- When a chase starts it becomes an ordinary patrol.

Code: `ge/extensions/beamforspeed/lib/speedtrap.lua` (whole file), `ge/extensions/beamforspeed/lib/detector.lua` (M.SOUND)

#### Other ways to start a stop or a chase

| Start | Heat |
|---|---|
| Phone, "Start a chase" | 3, 5, 7 or 10, your choice |
| Robbery event | Set by the kind of robbery |
| Debug window | 1 (traffic stop) or 3 (chase) |

Code: `ge/extensions/beamforspeed/phone.lua` (police), `ge/extensions/beamforspeed/lib/eventrobbery.lua` (police), `ge/extensions/beamforspeed/main.lua` (drawWindow)

### The traffic stop, heat 1 and 2

Nobody touches your car. No roadblocks, spikes, rammers or helicopter.

#### Step by step

1. The patrol that saw you turns on lights and siren and follows. At heat 1 it is one car, at heat 2 up to two.
2. The display shows PULL OVER, the fine and the reasons.
3. Drive slower than 3 km/h within 45 m of a police car for 0.5 s. The display changes to WAIT FOR THE OFFICER.
4. The officer needs 6 s. A police car must be within 22 m and you must stay under 3.6 km/h.
5. "Fined." The stop is over and the police car goes back on patrol.

#### The ticket

- The fine is the sum of all offences in the book. A repeated offence costs 50 % more each time, up to four times.
- At most $1,000, rounded down to $10.
- Career: never more than half of your money. Freeplay: the same number in points, and you can go below 0.
- If the sum is 0 it is "Just a warning this time".

#### If you do not stop

| What you do | What it costs |
|---|---|
| Ignore them: a police car within 70 m sees you and you drive faster than 32 km/h. The first time for 9 s, later for 16 s each | +9 heat points, "did not stop" in the book |
| Slow down before that | The timer runs back twice as fast |
| Drive off faster than 11 km/h after the officer has started (more than 10 % done) | +11 heat points, "did not stop" in the book |
| Drive off before that | No penalty, the wait starts again |
| Nearest police car more than 70 m away | The wait starts again |

- The panel moves aside when you drive on faster than 32 km/h.
- At heat 1 and 2 no car appears out of nowhere while one police car is with you. A replacement comes only from patrols within 700 m.
- If you turn round in the road, one car parks in front of your nose without touching you.
- **After busted** the police leave you alone for 10 s. The time counts from when you drive off. No patrol, speed gun or call starts a chase in it. Nothing on the display announces it.
- **Ramming ends that peace.** One hit of 8 m/s (29 km/h) or more on a police car, or a second one of 3 m/s (11 km/h) or more, and they come after you at once.
- **They give up** after 10 s without seeing you at heat 1 and after 20 s at heat 2, as long as the book weighs less than 6. A chase lasts at least 25 s, because the first cars have to turn round. The escape bar knows these times. This counts as an escape and pays like one.

#### How it becomes a real chase

- Heat points reach 20 (ignored and abandoned stops, time, speed).
- The book gets worse while you drive on.
- You hit a police car: heat 3 or 4 at once.
- If the heat later falls back to 2, they stop touching you, but you are arrested and not fined.

Code: `ge/extensions/policecommand/lib/pullover.lua` (M.LEVEL, M.IGNORED, M.LEFT, M.update), `ge/extensions/beamforspeed/lib/law.lua` (M.ticket, M.paid)

### Heat 1 to 10

#### The big table

"Chasing" is how many cars follow you. "In total" also counts cars that wait ahead, stand in a roadblock or in a side road.

| Heat | Name | Starts at points | Chasing | In total | Cars (see fleet list) | New at this level | Behaviour | Replacement for a lost car | Time between roadblocks |
|---|---|---|---|---|---|---|---|---|---|
| 1 | Routine stop | 0 | 1 to 2 | 2 | Ordinary patrol cars, factory power | Lights, PULL OVER panel | Calm, no contact | 12 s | None |
| 2 | Fleeing suspect | 10 | 2 | 2 | Same as heat 1 | People phone in where you are | Calm, no contact | 11 s | None |
| 3 | Reckless driver | 20 | 3 | 5 | Interceptors, unmarked interceptors, patrol SUVs, extended cab pickups, some patrol cars. Tuning and boost begin | Contact, ramming and pushing from the side, boxing in, rolling roadblock, roadblocks, cars that wait ahead, cars from side roads | Firm | 9 s | 65 s |
| 4 | Dangerous driver | 31 | 4 | 6 | Same as heat 3 | Sometimes two waiting interceptors (35 %) | Firm | 8 s | 48 s |
| 5 | Full pursuit | 42 | 5 | 7 | Pursuit cars (highway, muscle, sports, fast), heavy SUVs, vans, crew cab pickups. Ordinary patrol cars are replaced | PIT, spike strips, grappler, closed roads | Aggressive | 7 s | 34 s |
| 6 | Major pursuit | 54 | 5 | 8 | Same as heat 5 | Helicopter, roadblocks with two cars | Aggressive | 6 s | 30 s |
| 7 | Public danger | 66 | 6 | 10 | Supercar, custom and widebody interceptors, armoured 4x4 | EMP, funnel roadblocks, far cars are swapped for cars ahead sooner | Very aggressive | 5 s | 26 s |
| 8 | All units | 77 | 7 | 11 | Same as heat 7 | Side road cars hit harder | Very aggressive | 4 s | 23 s |
| 9 | Top priority | 88 | 7 | 12 | Same as heat 7 | Bridges and very narrow roads are blocked too | Hardest | 3 s | 20 s |
| 10 | Everything we have | 96 | 8 | 14 | Same as heat 7, plus the heavy ram unit | Head-on ram unit | Hardest | 2 s | 17 s |

- There is also a setting "Police cars at once", fixed at 10. Only the debug window changes it.
- Never more than 10 police cars are awake at the same time, wrecks and all, also where the table says more. More than that costs too many frames.
- The setting for how hard they try is fixed at "hard". Only the debug window changes it.
- A slow computer lowers the total. See "Performance limits".

Code: `ge/extensions/policecommand/lib/heat.lua` (M.LEVELS, M.NAMES, M.PLAN, M.BRIDGES)

#### Numbers per heat level

| Heat | Aggressiveness (fury) | Roadblocks that lunge at you | Side road car comes about every | Its top speed into you | Rest between spike strips | Reserve for roadblocks |
|---|---|---|---|---|---|---|
| 1 | 0 | None | None | None | None | 0 |
| 2 | 0 | None | None | None | None | 0 |
| 3 | 0.5 | 20 % | 70 s | 59 km/h | None | 0 |
| 4 | 0.5 | 35 % | 58 s | 59 km/h | None | 0 |
| 5 | 0.85 | 45 % | 48 s | 59 km/h | 110 s | 1 |
| 6 | 0.85 | 50 % | 42 s | 59 km/h | 100 s | 1 |
| 7 | 1.05 | 55 % | 36 s | 65 km/h | 90 s | 2 |
| 8 | 1.05 | 60 % | 31 s | 70 km/h | 78 s | 2 |
| 9 | 1.25 | 65 % | 27 s | 76 km/h | 66 s | 3 |
| 10 | 1.25 | 70 % | 24 s | 81 km/h | 60 s | 3 |

- **Fury** grows by up to 0.3 over the first 180 s of a chase. The maximum is 1.5. More fury means harder and quicker hits.
- **Boxing in:** the team tries for 22 s at "firm" and 11 s at "aggressive" before it changes the plan.
- **Slow vehicles in a side road** are slower: van 54 km/h, armoured 4x4 52 km/h, armoured truck and ram truck 45 km/h.
- **Reserve:** cars that stay in the garage for work up the road, once enough others chase (2 at heat 3 and 4, 3 at 5 and 6, 4 at 7 and 8, 5 at 9 and 10).

Code: `ge/extensions/policecommand/lib/heat.lua` (M.PLAN), `ge/extensions/policecommand/lib/tactics.lua` (STYLE, fury), `ge/extensions/policecommand/lib/support.lua`

#### When each ability unlocks

| Ability | From heat | First use and timing |
|---|---|---|
| Lights, siren, following | 1 | At once |
| Phone calls from people who see you | 2 | Every 24 s at heat 2, down to 7 s at heat 10, only while they have lost you |
| Bumping, pushing from the side | 3 | All the time |
| Boxing in, rolling roadblock | 3 | Needs at least 3 cars |
| Roadblock | 3 | First after 12 s, then the interval of the table x 0.8 to 1.3. Up to 2.5 times quicker when the team asks for help ahead |
| Interceptor that waits ahead | 3 | As often as all other roadblock kinds together. Two at once from heat 4 (35 %) |
| Car from a side road | 3 | First after 25 s, then the table x 0.8 to 1.3 |
| PIT | 5 | When a car with contact allowed is in position |
| Spike strips | 5 | First after 30 s, then the rest time x 0.9 to 1.15. One strip at a time |
| Grappler | 5 | |
| Helicopter | 6 | It leaves when the heat is back at 3 |
| Roadblock with two cars | 6 | |
| EMP | 7 | |
| Closed road | 5 | 45 % of the tries for a roadblock, when there is a fitting junction ahead. Never in a race |
| Funnel roadblock | 7 | 35 %, needs two free places |
| Blocked bridges and narrow roads | 9 | |
| Head-on ram unit | 10 | First after 20 s, then every 45 to 72 s. 35 % come as a pair |

No roadblocks, strips or side road cars while you drive under 32 km/h, are off the road, are lost, or the radio is jammed.

Code: `ge/extensions/policecommand/lib/support.lua`, `ge/extensions/policecommand/lib/dispatch.lua`, `ge/extensions/policecommand/lib/rammer.lua` (M.LEVEL), `ge/extensions/policecommand/lib/backup.lua`

### How heat rises and falls

A new chase starts 2 points above the start of its level (heat 1 starts at 0). The maximum is 100.

#### Every second

| Situation | Points per second |
|---|---|
| They see you | +0.05 |
| You drive faster than 101 km/h | +0.03 more |
| You drive faster than 151 km/h | +0.04 more (0.12 in total) |
| Under 47 km/h for more than 12 s | -0.3 |
| Nobody has seen you for 10 s | -0.6 |
| Nobody has seen you for 30 s | -1.5 |
| Wrong way on a one-way road, over 29 km/h | +0.06 more |
| Off the road, over 29 km/h | +0.03 more |

#### At once

| What you do | Points |
|---|---|
| Ram a police car, closing faster than 5 km/h | 1 plus 0.18 per m/s, at most 4 |
| Any other touch | +0.1 |
| A police car you touched in the last 8 s is out | +2.5 |
| Get past a roadblock (not when it only packs up) | +2 |
| Dodge a spike strip | +4 |
| Break out of a box | +1.5 |
| Drive against the traffic on a one-way road | +1 each time |
| Ignore a traffic stop | +9 |
| Leave a traffic stop | +11 |
| The law raises you | To the start of the next level, plus 1 |

- **Going down:** a level ends only when the points are 4 below its start.
- **Speed alone:** from heat 3 to 10 takes about 10 minutes at full speed. Rams, wrecks and roadblocks make it quicker.
- **Crew, insider:** takes 2, 2 or 3 levels off and stops roadblocks, strips and side road cars for 75, 90 or 105 s, by the level of the crew member.
- Each new level plays a sound.

Code: `ge/extensions/policecommand/lib/heat.lua` (M.update, M.add, M.ram), `ge/extensions/policecommand/boxTest.lua` (updateHeat, M.cool)

### Heat of the car (career)

The heat of a chase is gone when the chase ends. In the career each car also has its own heat, 0 to 10, which stays with it. A hot car is recognised by patrols and starts its chases at a higher heat. All numbers are in [Car heat](#car-heat).

### How a chase begins

1. The nearest patrols join: the one that saw you from up to 700 m, the second from up to 350 m, others from up to 160 m. At most 3 patrols become chase cars.
2. If no patrol is near, a car appears out of your sight, 220 to 640 m away on the road.
3. If there is no place for one after 45 tries: "No police car could get to you."

Help for the police at the start, so that a chase does not end before it began:

| Time | Rule |
|---|---|
| First 25 s | They know where you are until one car is really behind you |
| First 30 s | They see 430 m far. This falls to the normal 280 m by second 60 |
| First 45 s | You count as lost only after 14 s out of sight |

Normal sight in a chase: 280 m to the front, 70 m to the sides and back, always within 25 m. Forest takes away up to 80 %.

Code: `ge/extensions/beamforspeed/life.lua` (M.wanted), `ge/extensions/policecommand/boxTest.lua` (spawnUnits, hud.fromTheStreet)

### How a chase ends

| End | Rule | Money |
|---|---|---|
| Escaped | The escape clock runs out, or another way in the table below | You are paid |
| Busted | The arrest meter is full | You pay a fine |
| Fined | You waited for the officer at heat 1 or 2 | You pay the ticket |
| Over | The chase is stopped from outside, for example by leaving the mode | Nothing |

There is no own rule for a wrecked player car. It stands still, so the police arrest it. In Realistic you cannot reset it. In Arcade a reset is allowed; a jump of more than 80 m makes them lose you.

#### Arrest

- Only after you have driven faster than 22 km/h once in this chase.
- You stand still: under 18 km/h and within 5 m of one place, for 1.5 s.

| Police near you | Time until busted |
|---|---|
| 1 car within 25 m | 8 s |
| 2 cars within 25 m | 6 s |
| 3 or more within 25 m | 4.5 s |
| None within 25 m, one within 50 m, you have stood for 12 s | 15 s |

- Moving empties a full meter in 4 s.
- Nobody has to touch you.
- When it is full it is final. Driving off does not help. The money goes at once, the big screen comes after 1.5 s, the chase ends 9 s later.

#### Escape

You are lost when nobody has seen you for the "trail" time. Then the escape clock runs. The escape bar shows both as one: it starts to move 1.2 s after the last police car lost sight of you, and it is full when you are away.

| Heat | Trail: unseen until you are lost | Escape clock | A caller sees you every | Clock stands still after a call |
|---|---|---|---|---|
| 1 | 6 s | 47 s | Never | None |
| 2 | 6.5 s | 54 s | 24 s | 3 s |
| 3 | 7 s | 61 s | 20 s | 3 s |
| 4 | 8 s | 68 s | 17 s | 3.5 s |
| 5 | 9 s | 75 s | 15 s | 4 s |
| 6 | 10 s | 82 s | 13 s | 4.5 s |
| 7 | 11 s | 89 s | 11 s | 5 s |
| 8 | 12 s | 96 s | 9.5 s | 5.5 s |
| 9 | 13 s | 103 s | 8 s | 6 s |
| 10 | 14 s | 110 s | 7 s | 6.5 s |

- The clock uses the heat you have now. Heat falls while you hide, so the clock gets shorter.
- Callers only phone when you drive faster than 54 km/h on a road, or 90 km/h off it. Hide or drive calmly and nobody calls.
- The clock stands still while a police car thinks it sees something.
- Standing still for more than 2 s where nobody sees you makes it 1.2 times faster.
- Inside a hideout circle it is 2.5 times faster.
- At heat 1 and 2 they give up sooner, see "The traffic stop".

| Other ways to escape | Rule |
|---|---|
| Paint garage | Nobody, helicopter included, has seen you for 3 s before you drive in. Else "They saw you drive in" |
| Another car | They arrest the old car while you are already in another one |

Code: `ge/extensions/policecommand/lib/arrest.lua` (M.update), `ge/extensions/policecommand/lib/heat.lua` (M.SEARCH, M.giveUp), `ge/extensions/beamforspeed/lib/garage.lua` (M.UNSEEN), `ge/extensions/beamforspeed/lib/hideouts.lua` (M.FACTOR)

### Fines and payouts

| End | Sum |
|---|---|
| Escaped | $150 x highest heat, plus $2 per second (at most 900 s), rounded to $10. The maximum is $3,300 |
| Busted | $200 plus $100 x highest heat. Career: never more than half of your money |
| Fined | The ticket, at most $1,000. Career: never more than half of your money |

| Highest heat | Escape after 2 min | Escape after 5 min | Escape after 15 min or more | Busted |
|---|---|---|---|---|
| 1 | $390 | $750 | $1,950 | $300 |
| 2 | $540 | $900 | $2,100 | $400 |
| 3 | $690 | $1,050 | $2,250 | $500 |
| 4 | $840 | $1,200 | $2,400 | $600 |
| 5 | $990 | $1,350 | $2,550 | $700 |
| 6 | $1,140 | $1,500 | $2,700 | $800 |
| 7 | $1,290 | $1,650 | $2,850 | $900 |
| 8 | $1,440 | $1,800 | $3,000 | $1,000 |
| 9 | $1,590 | $1,950 | $3,150 | $1,100 |
| 10 | $1,740 | $2,100 | $3,300 | $1,200 |

- **Freeplay:** the same numbers in points. The full fine is taken and you can go below 0.
- **Crew, lawyer:** you pay 50 %, 35 % or 20 % of the fine, by the level of the lawyer. The lawyer takes a fee.
- Being busted also ends a running job, race or event as failed.
- The career is saved after every end.

Code: `ge/extensions/beamforspeed/lib/wallet.lua` (M.reward, M.fine, M.chase, HEAT_PAY), `ge/extensions/beamforspeed/lib/chasewatch.lua` (M.update)

### Result page and records

The page comes after the big screen: 5.6 s after BUSTED, 3.8 s after an escape. It stays 14 s. The action key opens it early and closes it. "Over" shows no page.

- **Title:** YOU GOT AWAY, BUSTED or FINED, with the money below.
- **Big numbers:** three or four. Escaped: time, top speed, police cars disabled, damage to police. Busted: time, top speed, highest heat, police cars disabled. Fined: top speed, laws broken, time.
- **Small lines:** up to 8 rows, the most unusual first, and up to 3 best values, in the groups Driving, Laws broken, Police, Traffic and Style.

| Value | Counts as a record from |
|---|---|
| Time | 60 s |
| Distance | 1 km |
| Top speed | 72 km/h |
| Highest heat | 2 |
| Damage to police | $5,000 |
| Damage to traffic | $5,000 |
| Police cars disabled | 1 |
| Laws broken | 5 |
| Fines due | $1,000 |
| Near misses | 3 |
| Longest jump | 30 m |
| Longest air time | 0.8 s |
| Longest drift | 30 m |
| Roadblocks passed | 1 |
| Spikes dodged | 1 |
| Money from driving (Freeplay: points) | $50 |

- Records are shown from your second chase on.
- Also counted, without a record: police cars met, spikes hit, powers used, grapplers torn off, PITs survived, helicopters shaken off, cars changed.
- **Damage in $:** price of the car x (damage / 12,000) to the power of 0.9. Prices: police car $52,000, racer $38,000, other car $19,000. Things: $0.60 per point of damage, at most $4,000 each.

Code: `ge/extensions/beamforspeed/lib/chasestats.lua` (LINES, M.EVENTS, LAWS), `ui/modules/apps/BeamForSpeedHud/result.js` (MAIN, STAY)

### What happens to police cars afterwards

Two go back on patrol, the others drive to the station, and wrecks are towed. See [Aftermath: wrecks and tow trucks](#aftermath-wrecks-and-tow-trucks).

### Dispatch: who comes, who is replaced

There are 14 places at most, in teams of up to four: Alpha, Bravo, Charlie, Delta. Each team has one careful, one steady, one veteran and one reckless officer. The leader is the veteran or the steady one.

#### Where a new car appears

| Place | Rule |
|---|---|
| Ahead of you | 40 % of the time, or when the team asks for it. At least 150 m or 7 s ahead, at most 480 m. You must drive faster than 22 km/h. At most 2 cars wait ahead |
| Behind you | 150, 190, 230, 280 or 340 m away, out of sight, already driving at 43 to 97 km/h |

#### When a car leaves the chase

| Reason | Rule |
|---|---|
| On its roof or side | 3 s |
| Knocked out by a hit | 9 g if you touched it in the last second, 16 g otherwise |
| No progress | 34 s. 6 s with a lost wheel or a dead engine. 1.7 times quicker when it does not move at all |
| Lame: does not get faster on a free road | 8 s |
| Too far behind | More than 350 m (210 m from heat 7), slower than you, unseen, for 12 s (5 s from heat 7). One comes from ahead instead. Then a break of 8 s (3 s) |
| Too many cars around you | More than 15 s and more than 200 m away |
| Old car for this heat | More than 130 m away, one every 20 s |
| Ordinary patrol car from heat 5 | More than 90 m away, one every 6 s |

- A car is never given up for "no progress" while you stand within 45 m of it.
- The place of a replacement is free again after the time in the big table.
- If the nearest car is more than 130 m away for 4 s and you drive faster than 50 km/h, one comes from ahead.
- A place where a car got stuck is avoided for 240 s, 11 m around it.
- A wreck that is unseen and more than 170 m away is repaired and goes back into the garage. If the garage is empty, 120 m is enough.
- From heat 3, patrol cars of the traffic are called in when the garage is empty.
- With a decoy out, the total number of cars is halved.

Code: `ge/extensions/policecommand/lib/dispatch.lua` (whole file), `ge/extensions/policecommand/lib/officers.lua`, `ge/extensions/policecommand/lib/fitness.lua`, `ge/extensions/policecommand/lib/trouble.lua`, `ge/extensions/policecommand/boxTest.lua` (retire)

### The police fleet

"Bar" means a push bar, bull bar or plough. Without one a car does not ram from behind, it only does PITs. Power and weight are as the car leaves the factory.

#### Patrol cars

| Car | Vehicle in the game | Heat | hp | kg | Role |
|---|---|---|---|---|---|
| Patrol car | Sunburst (`sunburst2`) | 1 to 4 | 145 | 1,401 | Most common patrol. No contact |
| Patrol saloon | `midsize` | 1 to 2 | 145 | 1,531 | Patrol. No contact |
| Old patrol saloon | `legran` | 1 to 2 | 136 | 1,671 | Patrol. No contact. Fourth in the list, so not used with 3 patrol cars |
| Old patrol car | `fullsize` | 1 to 6 | 223 | 1,971 | Patrol with bar |

#### Interceptors and pursuit cars

| Car | Vehicle in the game | Heat | hp | kg | Role |
|---|---|---|---|---|---|
| Interceptor | `bastion` | 3 to 10 | 369 | 2,186 | The standard chaser. Bar |
| Unmarked interceptor | `bastion` | 3 to 10 | 369 | 2,116 | Bar. Also the hidden speed gun |
| Highway pursuit car | `etkc` | 5 to 10 | 346 | 1,601 | Fast |
| Fast interceptor | `sunburst2` | 5 to 10 | 276 | 1,481 | Fast |
| Pursuit muscle car | `bluebuck` | 5 to 10 | 353 | 1,801 | Fast |
| Pursuit sports car | `bolide` | 5 to 10 | 263 | 1,381 | Fast |
| Pursuit supercar | `scintilla` | 7 to 10 | 661 | 1,531 | Very fast |
| Custom interceptor (from this mod) | `bastion` | 7 to 10 | 715 | 2,230 | Very fast, all-wheel drive, bar. 0 to 60 mph in 3.7 s, 306 km/h |
| Widebody interceptor (from this mod) | `sunburst2` | 7 to 10 | 600 | 1,480 | Very fast. 0 to 60 mph in 3.0 s, 288 km/h |

#### SUVs, pickups and heavy vehicles

| Car | Vehicle in the game | Heat | hp | kg | Role |
|---|---|---|---|---|---|
| Patrol SUV | `roamer` | 3 to 8 | 264 | 2,456 | Bar, side roads |
| Heavy SUV | `roamer` | 5 to 10 | 223 | 2,486 | Bar, side roads, roadblocks |
| Off-road SUV (from this mod) | `roamer` | 5 to 10 | 440 | 2,760 | Bar, off-road, side roads. 0 to 60 mph in 6.6 s, 209 km/h |
| Extended cab pickup (from this mod) | `pickup` | 3 to 10 | 290 | 2,460 | Bar, off-road. 0 to 60 mph in 8.2 s, 194 km/h |
| Crew cab pickup (from this mod) | `pickup` | 5 to 10 | 440 | 2,640 | Bar, off-road, side roads. 0 to 60 mph in 6.4 s, 216 km/h |
| Ranger pickup | `pickup` | 1 to 10, rare | 223 | 2,426 | Bar, off-road |
| Off-road 4x4 | `hopper` | 1 to 10, rare | 164 | 1,676 | Off-road, no contact |
| Police van | `van` | 5 to 10 | 223 | 2,701 | Slow. Roadblocks |
| Armoured 4x4 | `starlander` | 7 to 10 | 292 | 3,525 | Slow. Only roadblocks and side roads |
| Armoured truck | `md_series` | 9 to 10 | 356 | 8,106 | Slow. Roadblocks |
| Ram truck | `md_series` | 9 to 10 | 565 | 10,131 | Slow, plough. Side roads only |
| Heavy ram unit | `starlander` | 9 to 10 | 340 | 3,980 | Only comes head-on, at heat 10 |

- The armoured truck, the ram truck and the off-road 4x4 are not in the lists the city garage picks from. They are in the code but do not appear in Beam for Speed.
- If your car has more than 250 hp per tonne, the fastest cars (fast interceptor, supercar, custom, widebody) come one tier earlier and twice as often.

#### The garage

- 17 police cars are made while loading: 3 patrol cars and 14 for chases. No car is made during a chase. They are repaired and used again.
- The mix of the 14 depends on your car: "normal", or "strong" above 250 hp per tonne. The first six always include a ram unit, an off-road car and a heavy one.
- Spike strips: at most 1 long and 2 short ones.

#### Tuning

At heat 1 and 2 all cars are as they left the factory. From heat 3 they get more, so that they can follow you. There is no fixed top speed.

| | Heat 3 and 4 | Heat 5 and 6 | Heat 7 and 8 | Heat 9 and 10 |
|---|---|---|---|---|
| Power they get at least, hp per tonne | 180 | 220 | 280 | 330 |
| Or your car's hp per tonne times | 1.15 | 1.35 | 1.55 | 1.7 |
| Extra downforce, g | 0.14 | 0.22 | 0.32 | 0.42 |
| Boost while catching up, m/s² | 2 | 3 | 4 | 5 |

- The higher of the two power values is used. Your car counts up to 600 hp per tonne, and the bonus gets smaller above 250.
- The engine is multiplied at most by 3.6 (fast cars), 2.8 (others) or 3.4 (heavy ram unit, at least 300 hp per tonne).
- Slow trucks get 60 % of the power target and 80 % of the boost.
- The boost lasts 5 s, then rests for up to 5 s. While resting, a car that is far too slow keeps up to 60 % of it.

Code: `ge/extensions/policecommand/lib/fleet.lua` (M.KINDS, M.PATROL, CREWS, POOLS), `vehicle/extensions/policecommand/pursuit.lua` (M.setup, M.push)

### Performance limits

When the frame rate drops, the mod removes police cars and traffic in steps. See [Performance steps](#performance-steps).

- A chase then has at most 8, 6 or 5 police cars awake, wrecks and all, and one or two of those places stay free for roadblocks, strips and the rammer.
- Another window in front, or a frame limit you set yourself, does not count as a slow computer.
- No car vanishes in view.

| Memory | Rule |
|---|---|
| Per police car | 0.3 GB |
| Kept free | 1.1 GB |
| For all 17 cars | About 6.2 GB free |
| At least | 9 police cars, whatever the memory |

Code: `ge/extensions/beamforspeed/lib/pace.lua` (M.SLOW, M.FAST, M.TRAFFIC, M.POLICE), `ge/extensions/policecommand/lib/fleet.lua`

## Police tactics and abilities

Words used in this chapter:

| Word | Meaning |
|---|---|
| Heat | Heat level 1 to 10 |
| Tier | Heat divided by two, rounded up: 1 to 5. Gadgets, aggression and cars go by tier |
| Team level | How the team behaves: calm, firm or aggressive |
| Aggression | One number from 0 to 1.5 for how hard they attack. In the code: `fury` |
| Strike | One attack by one car: PIT, ram, side push or head-on |
| Solo job | A task one car does away from the pack: cut off, block, wait in a side road, stand in a roadblock |

All tactics are the same in Freeplay and Career, and with Arcade and Realistic rules.

### Teams, seats and leaders

Every police car in a chase has a seat. The seat gives it a name.

| Team | Seats | Names |
|---|---|---|
| Alpha | 1 to 4 | Alpha 1 to Alpha 4 |
| Bravo | 5 to 8 | Bravo 1 to Bravo 4 |
| Charlie | 9 to 12 | Charlie 1 to Charlie 4 |
| Delta | 13 to 14 | Delta 1 and Delta 2 |

- 14 cars at most have a seat at the same time.
- The leader of a team is the car with the lowest seat that still drives. When Alpha 1 is out, Alpha 2 leads.
- Orders about the whole plan come from the leader of the team that is closest to you.
- A new car takes a free seat and its name. The old car becomes "Alpha 2 (wreck)".
- Charlie and Delta have names but no recorded voices.
- The helicopter is Air 1. The dispatcher is Command.

Code: `ge/extensions/policecommand/lib/dispatch.lua` (TEAMS), `ge/extensions/policecommand/lib/tactics.lua` (Team:leader)

### Officer characters

Each team of four has all four characters. Seat 1 is experienced or steady, 50% each. The other three are shuffled. They are dealt once per session.

| Character | Catch-up speed | Following gap | Wants contact | Squeezes through gaps | PIT skill | Bravery |
|---|---|---|---|---|---|---|
| Careful | 95% | 120% | 85% | 85% | 95% | 0.2 |
| Steady | 100% | 100% | 100% | 100% | 100% | 0.5 |
| Experienced | 102% | 105% | 100% | 95% | 120% | 0.6 |
| Reckless | 107% | 85% | 120% | 120% | 90% | 0.9 |

- The numbers change which spot a car takes, how close it follows and how narrow a gap it uses.
- Careful officers only take risky jobs when nobody else fits.
- The character also changes which role a car picks. See the next section.
- A `patience` value exists for each character. It is in the code but not used.

Code: `ge/extensions/policecommand/lib/officers.lua` (KINDS table, M.deal), `ge/extensions/policecommand/lib/tactics.lua` (Team:cost)

### Roles in front and behind

From heat 3, each car near you picks a role every few seconds. This is why the cars do not all do the same thing.

Roles run while all of this is true:

- Aggression is above 0.
- You drive faster than 50 km/h. Once started, they go on down to 43 km/h.
- You are on the road and the police know where you are.
- No roadblock or strip is close ahead, and no rolling roadblock is running.
- The car is within 90 m of you and drives the same way.

#### Cars in front of you

| Role | Weight | Lasts | What it does | Who likes it | Who avoids it |
|---|---|---|---|---|---|
| block | 1.0 | 4 to 8 s | Stays in front of your nose and brakes | Reckless x1.3 | |
| lane | 1.0 | 5 to 9 s | Keeps one lane and gets slower. The gap shrinks from 14 m to 3 m. The other lane stays free | Careful x1.8 | Reckless x0.6 |
| check | 1.1 | 4 to 7 s | Drives along normally, then brakes hard after 1.5 to 3.5 s for 0.9 s, down to 25 to 41 km/h below your speed | Reckless x1.6 | Careful x0.4 |
| weave | 0.8 | 4 to 8 s | Swings from side to side, up to 2.6 m each way | Reckless x1.4 | Careful x0.6 |
| run | 0.8 | 4 to 7 s | Stays well ahead, 28 m plus more with speed, and waits | Experienced x1.5 | |
| decoy | 0.6 | 4 to 6 s | Moves over and lets you pass, then sits on your tail as hound | Experienced x1.6, careful x1.3 | |

#### Cars behind you

| Role | Weight | Lasts | What it does | Who likes it | Who avoids it |
|---|---|---|---|---|---|
| hound | 2.2 | 6 to 12 s | On your bumper. Rams and PITs | Reckless x1.3 | Careful x0.6 |
| shadow | 0.7 | 4 to 8 s | Hangs back 7 m plus more with speed, changes lane every 3.5 s | Careful x2 | Reckless x0.4 |
| feint | 1.1 | 5 to 9 s | Puts its nose beside your rear wheel, changes side every 1.4 to 2.6 s. 40% of feints are real attacks | Experienced x1.7 | |
| flank | 1.1 | 6 to 10 s | Drives beside you, then leans on your door | Steady x1.5 | |
| pass | 1.2 | 6 to 10 s | Goes past without touching you, at least 14 km/h faster, to work in front | Experienced x1.3, reckless x1.2 | Careful x0.6 |
| sprint | 0.8 | 6 to 9 s | Drops back at least 24 m, then comes in 18 km/h faster or more | Reckless x1.8 | Careful x0.3 |

Rules for the choice:

- A role that a colleague already has counts only 15%. So does the car's own last role.
- When nobody is hound, hound counts 2.5 times as much.
- lane, weave, decoy, flank, pass and feint need a wide enough road.
- pass is not used when more than one car is already ahead, or by a slow car.
- sprint is only for cars built for contact.
- With fewer than three cars, shadow, feint, run and decoy become block or hound.
- Only hound, a sprint in its run and a real feint may start a ram or a PIT.

Code: `ge/extensions/policecommand/lib/roles.lua` (FRONT, REAR, M.strikes, M.goal)

### The team plan

#### Team levels

| Team level | Heat | Contact | PIT | Patience with an open box |
|---|---|---|---|---|
| Calm | 1 to 2 | None | No | No limit |
| Firm | 3 to 4 | Rams, side pushes, head-on | No | 22 s |
| Aggressive | 5 to 10 | Everything | Yes | 11 s |

Other values that grow with the level:

| Value | Calm | Firm | Aggressive |
|---|---|---|---|
| Extra speed to catch up | 43 km/h | 47 km/h | 50 km/h |
| Closing speed | 7 km/h | 9 km/h | 12 km/h |
| Sideways speed when changing lane | 1.8 m/s | 2.2 m/s | 3 m/s |
| Gap it needs on the side to pass | 1.6 m | 1.2 m | 0.9 m |
| Gap in front of you | 4 m | 3 m | 2.5 m |
| Gap behind you | 4 m | 3 m | 2 m |
| Gap beside you | 1.2 m | 0.9 m | 0.7 m |

When your car limps, patience drops by up to half.

#### Plans

| Plan | What it is | Starts when | Ends when |
|---|---|---|---|
| follow | The traffic stop at heat 1 and 2. First car 4.5 to 16 m behind you, each further car 9 m more | The stop begins | You drive off, or the stop is over |
| chase | Close the distance | Nearest car is more than 70 m away for 1 s | Nearest car is within 40 m |
| box | Take places in front, behind and beside you | A car is within 40 m | The box is closed for 1 s, you stop, or patience runs out with nobody in front |
| press | The box is closed. Everybody slows down together | The box was closed for 1 s | You are out for 1.2 s, or you are below 7 km/h |
| pin | You stand. They surround you, 0.5 m off, or 1.5 m at heat 1 and 2 | You are slower than 11 km/h | You are faster than 16 km/h |
| rolling | Rolling roadblock | See its own section | See its own section |

- From heat 3 the plan is always box when they are close. PITs and rams run at the same time, as strikes.
- Plans called pit and ram also exist. They only run with aggression 0. At that level PIT and ram are not allowed, so they are in the code but in practice not used.
- Places are handed out again every 0.4 s. The code compares the time each car needs to each place and picks the best total. A car that keeps its place gets a bonus of 2.2 s.
- Places: front, rear, one side with 3 cars or more, both sides with 4 or more. Everybody else covers behind.
- When a roadblock or strip is close ahead, nobody starts a new plan. The cars behind drop back 40 m or more, or line up for the free lane.

Code: `ge/extensions/policecommand/lib/tactics.lua` (STYLE, Team:think, Team:decide, Team:odds, Team:assign, Team:slots), `ge/extensions/policecommand/lib/heat.lua` (PLAN)

### Aggression

| Heat | Base | After 3 minutes of chase |
|---|---|---|
| 1 to 2 | 0 | 0 |
| 3 to 4 | 0.5 | 0.8 |
| 5 to 6 | 0.85 | 1.15 |
| 7 to 8 | 1.05 | 1.35 |
| 9 to 10 | 1.25 | 1.5 (the limit) |

- It grows evenly by up to 0.3 over 180 s. Time while they have lost you does not count.
- A difficulty setting multiplies it: Normal 0.6, Hard 1, Ruthless 1.4. It is only in the Police Command debug window. The game itself always uses Hard.

What it changes, at the base value:

| Heat | Pause between two strikes | Attacks from this far behind | Same car again after a failed hit |
|---|---|---|---|
| 3 to 4 | 1.0 s | 12.5 m | 1.15 s |
| 5 to 6 | 0.65 s | 15.7 m | 0.56 s |
| 7 to 8 | 0.45 s | 17.5 m | 0.3 s |
| 9 to 10 | 0.25 s | 19.3 m | 0.3 s |

Code: `ge/extensions/policecommand/lib/tactics.lua` (Team:setFury, HEAT_FURY, Team:strikeRound)

### Strikes: PIT, ram, side push, head-on

#### When no strike starts

- Aggression is 0 (heat 1 and 2).
- You are slower than 18 km/h, or they have lost you.
- A front car has agreed to a box. Nobody spoils it.
- A car is just coming out of a side road.
- A roadblock or strip is close ahead, or spikes lie straight ahead within 520 m.
- A rolling roadblock is running.
- You crashed less than 1.5 s ago.

One car at a time works at your tail, and one at your side. Up to two can come head-on.

#### The four kinds

| Strike | Heat | Your speed | How it works | Ends |
|---|---|---|---|---|
| PIT | 5 | 32 to 130 km/h. From 25 km/h when the car is already beside your rear | Nose beside your rear wheel, then it turns in. It arrives 15 to 20 km/h faster than you, more when you are slow | After 1.4 to 2 s, or when you slide |
| Ram | 3 | More than 22 km/h | Into your tail, a bit off the middle | After 0.7 s |
| Side push | 3 | More than 18 km/h | Beside you, leans on your door towards the edge of the road | After 1.4 to 2 s |
| Head-on | 3 | Less than 50 km/h | A car that faces you within 30 m drives at your nose at up to 22 to 36 km/h | After 5 s, or when you do more than 61 km/h |

#### PIT rules

- Needs grip of at least half of dry asphalt, a road that is not too bendy, and room for a car beside you.
- In a bend it comes from the inside.
- A PIT gets more likely after boxes that failed, and less likely after PITs that failed.
- If you move over in front of the car, the PIT turns into a ram.
- It counts as worked when you slide more than 26 degrees or lose more than 40% of your speed.

#### Other rules

- A car without a bar in front does not ram. It does PITs and side pushes only.
- Cars not built for contact only attack with aggression above 0.7. That is always so from heat 5, and at heat 3 and 4 after 2 minutes of chase.
- Lining up takes 6 s at most.
- After a hit the car stays on your bumper for 12 s.
- Below 40 km/h nobody pushes you from behind, unless a car stands in front of your nose. It would only help you along.
- Nobody passes or attacks round the outside of a bend.

Code: `ge/extensions/policecommand/lib/tactics.lua` (Team:strikeRound, Team:strikeGoal, Team:strikeKind, Team:headOn)

### Turn ram

One car hits your side while you turn round in the road.

1. You drove more than 40 km/h in the last 8 s.
2. Now you are slow and stand across the road, or you roll backwards. They need 0.2 s to be sure.
3. A car 7 to 65 m away that points at you, with nobody in between, goes for your front wheel.
4. It hits with 36 km/h at heat 3, up to 50 km/h at full aggression. It never comes in faster than 94 km/h.
5. The next try comes 5 s after a hit, or 2 s after a miss.

At heat 1 and 2 nobody touches you. The car stops about 6.5 m in front of your nose instead.

How to avoid it: turn in a side road or on open ground, or when the cars behind are more than 65 m away.

Code: `ge/extensions/policecommand/lib/turnram.lua` (M.watch, M.pick, M.aim), `ge/extensions/policecommand/lib/tactics.lua` (Team:turnRound)

### Boxing in

The planned box from heat 3. One car in front, one beside, one behind.

| Needs | Value |
|---|---|
| Your speed | 32 to 223 km/h |
| Road width | 6.2 m or more, and straight |
| Cars | Two within 45 m behind you, and one that can take the front, at most 170 m away |
| First try | 12 to 22 s into the hard chase. Earlier when a good chance comes |

| Phase | What happens | Limit |
|---|---|---|
| Gather | Everybody goes to a place. If nobody can take the front, a car from ahead is requested | 18 s, 26 s while waiting for the front car |
| Close | The front car comes within 5 m, the side car is level, the rear car is within 9 m | 12 s |
| Hold | All three brake together, 2.6 m/s² or harder | Until you do less than 9 km/h (they win) or you are out |

- You are out when the front gap is more than 9 m or the side gap more than 7 m for 1.4 s, when you pass the front car, or when one of the three drops out.
- Breaking out adds 1.5 heat points.
- Nobody attacks you once the front car has agreed.
- The next try comes 14 to 36 s later.

How to beat it: move before the third car is in place, leave on the side without a car, or brake hard and turn.

Code: `ge/extensions/policecommand/lib/boxin.lua` (M.plan, M.update), `ge/extensions/policecommand/lib/tactics.lua` (Team:boxRound)

### Squeeze

Two cars try to pass you at once, one left and one right. Whoever gets a gap goes through.

- From heat 3, when nobody has been in front of you for 5 s and you drive more than 29 km/h.
- Two cars must be within 40 m.
- A gap is wide enough when it is the car's width plus 0.25 m.
- After 14 s without success they ask for a fresh car from ahead. The next squeeze comes after 6 to 8 s.

Code: `ge/extensions/policecommand/lib/tactics.lua` (Team:squeeze)

### Rolling roadblock

Two or three cars ahead of you drive side by side and get slower.

| Needs | Value |
|---|---|
| Heat | 3 |
| Your speed | 32 to 198 km/h |
| Road | 4.8 m or wider. Two cars close up to 9.7 m, three close up to 14.2 m. At least 110 m of known road |
| Grip | 0.3 or more |
| Cars | At least three in the chase. The blockers are 8 to 170 m ahead of you. One car stays behind you |

1. They line up within 12 s. After 20 s they give up.
2. They slow down at about 2.3 m/s².
3. They move sideways with you and close the gap you aim for. They use the side you usually dodge to.
4. Below 13 km/h they hold. After 6 s they stand.

It ends when you pass, leave the road for 1.2 s, fall more than 70 m back, when something blocks the road ahead, or when a blocker drops out. They wait 12 s before the next one. Heavy cars and calm officers are preferred.

How to beat it: use the verge, turn off, or pass before the cars are level.

Code: `ge/extensions/policecommand/lib/rolling.lua` (M.plan, M.update, TWO, THREE), `ge/extensions/policecommand/lib/tactics.lua` (Team:roll)

### Cutting you off and other solo jobs

| Job | Heat | What the car does |
|---|---|---|
| cutoff | 3 | Takes another road to reach a place ahead of you at least 1.2 s before you. Looks 320 m far, and further the longer nobody gets in front, up to 920 m. One car, two when six or more chase. Never the first car on your tail |
| block | 3 | You turned back towards it, 15 to 170 m away. It stands across the road. Two cars at most, 14 s at most. In 40% of cases it lets you pass and follows |
| lead | 3 | Got ahead of you. Drives slowly so that you catch up in about 7 s, then takes the front |
| intercept | 3 | An interceptor that has left its place and comes after you |
| road | 1 | Uses the road network because it is shorter than your trail |
| around | 1 | Your trail is too steep or a known bad place. Goes round by road |
| post | 3 | Stands in a roadblock |
| gate | 7 | Closes a side road for the funnel |
| side | 3 | Waits in a side road |
| ram | 10 | The rammer |
| rolling | 3 | Part of a rolling roadblock |
| search | all | Drives round and looks for you |
| free | all | Tries to get unstuck |

- A cutoff can use a roundabout the wrong way round.
- A block closes the middle of the road in 50% of cases, or one lane, 25% for each side.

Code: `ge/extensions/policecommand/lib/tactics.lua` (Team:soloCommand, Team:endSolo)

### Side road attack

A heavy vehicle waits in a side road and reaches the junction together with you.

| Item | Value |
|---|---|
| Heat | 3 |
| Timer by heat 3 to 10 | 70, 58, 48, 42, 36, 31, 27, 24 s, times 0.8 to 1.3 |
| Extra chance | From heat 4 it can also replace a roadblock |
| Place | 24 to 46 m up the side road, out of your sight. Junction at least 130 m or 5 s ahead |
| Limit | One at a time |
| Vehicles | Patrol SUV, heavy SUV, off-road SUV, police van, ranger pickup, extended cab pickup, crew cab pickup, armoured 4x4, armoured truck, ram truck |
| Aim | Into your side: 35% at heat 3 and 4, 60% from heat 5. Otherwise it blocks your lane |
| Top speed | 59 km/h, plus 5 km/h for each heat above 6. That is 81 km/h at heat 10. Heavy trucks reach 45 to 54 km/h at most |

1. It waits with lights and siren off.
2. The engine revs 5 s before you arrive.
3. It goes when the times match. A ram aims just behind your front axle.
4. Your other pursuers stay clear of the junction.

It only goes when you do more than 29 km/h and are on that road. It stops when a colleague is in the junction.

Warning: a dark horn sound before it moves, then "FROM THE LEFT" or "FROM THE RIGHT", with "It wants to hit your side" or "It wants to block you".

How to avoid it: brake hard before the junction, or turn off.

Code: `ge/extensions/policecommand/lib/dispatch.lua` (Dispatch:sideRoad, SIDE), `ge/extensions/policecommand/lib/support.lua` (M.sideStart, WAIT), `ge/extensions/policecommand/lib/tactics.lua` (Team:soloCommand)

### Rammer

A heavy armoured unit that comes head-on and aims for you all the way. Heat 10 only.

| Item | Value |
|---|---|
| First one | 20 s after heat 10 starts |
| Next ones | Every 45 to 72 s |
| Appears | 350 to 600 m ahead, out of sight |
| Speed | Starts at 130 km/h, up to 252 km/h |
| Two side by side | 35% of the time, on roads at least 9.2 m wide. They leave a gap of 3.7 m |
| Aim | It follows you across the road and aims for where you will be up to 0.8 s later. Of a pair only the one on your side does |
| Reaction to you | 0.12 to 0.28 s, sideways at up to 5.5 m/s |
| Last moment | It goes straight in the last 0.5 s |
| After you | Brakes 26 m behind you, then turns up as a normal pursuer or leaves unseen |

- The vehicle is the heavy ram unit: bull bar, armoured doors and glass, guards underneath and at the back, about 3,950 kg. If there is none: off-road SUV, crew cab pickup, heavy SUV, extended cab pickup, ranger pickup, patrol SUV, armoured 4x4 or van, in that order.
- Its crew survives the first hit up to 26 g.
- It does not come while a strip, a roadblock or a side road car is out.

Warning: "RAMMER AHEAD" with "It aims for you, swerve late" or "Two of them, go between", and the distance, 8 s before. It has no mark on the circle and no sound.

How to avoid it: swerve hard about a second before it hits you. Earlier it follows you. With two, drive through between them.

Code: `ge/extensions/policecommand/lib/rammer.lua` (M.plan, M.job, M.holds, WORDS), `ge/extensions/policecommand/lib/dispatch.lua` (Dispatch:rammer), `ge/extensions/policecommand/lib/fleet.lua` (HEADON)

### Roadblocks

#### Kinds

| Kind | What it does | After you pass |
|---|---|---|
| Static | One or more cars stand across part of the road | Backs up out of the way |
| Anticipating | A car waits at the side with its nose to the road. It drives forward and closes the gap about 0.8 s before you arrive. It aims for where you are heading and for the side you usually take | Drives on forward, off the road |
| Closed road | Two to four cars stand side by side across the whole road, right behind a junction. Nobody fits between them. See below | Packs up when you take another road |
| Interceptor | A fast car stands at 30 to 45 degrees in one lane. The other lane stays open. It starts 0.9 to 4.5 s before you pass and comes after you | Chases you |

- An anticipating car only moves when you head for the gap in front of its nose.
- Interceptors come as often as the other two kinds together. From heat 4, 35% are two cars, one on each side, 24 m apart.

| Heat | Pause between supports | Share of anticipating |
|---|---|---|
| 3 | 65 s | 20% |
| 4 | 48 s | 35% |
| 5 | 34 s | 45% |
| 6 | 30 s | 50% |
| 7 | 26 s | 55% |
| 8 | 23 s | 60% |
| 9 | 20 s | 65% |
| 10 | 17 s | 70% |

- A support is a roadblock, an interceptor, a strip or a side road car.
- The pause is multiplied by 0.8 to 1.3. It runs 2.5 times as fast when nobody gets in front of you.

#### Where they stand

- 170 to 620 m ahead, and at least 7 s away.
- Out of your sight when they are placed. Best behind a bend, a hill or a house.
- You always see it from at least 22 to 60 m, more at higher speed.
- Not close to a junction (30 m) if there is a better place.
- Roads narrower than 6.4 m, bridges and roads with walls on both sides only from heat 9. Interceptors may use them earlier.
- One car, or two from heat 6 on roads wider than 6 m.
- Cars turn up to 60 degrees across the road.
- The police cars behind you need 2.9 to 4.2 m to get through.
- You must be on the road, fleeing, in sight and faster than 32 km/h.

#### Closed road

- From heat 5, 45% of the tries for a roadblock. Never in a race.
- Across the road straight on, 7 to 26 m behind a junction that has at least one other road that leads somewhere.
- The other roads of the junction stay free. It is never at a roundabout.
- At least 150 m or 6 s ahead, out of sight when it is placed, and visible early enough to brake and turn.
- Two to four cars, by the width of the road. It is not built when there are fewer than two free places or the cars do not reach across.

#### When they leave

- You passed, or turned off.
- 80 s have gone by.
- They lost you for 15 s.
- Somebody pushed the car more than 3 m.
- You stopped in front of it. Then the cars come for you.

Engines rev 7 s before you arrive. Getting through adds 2 heat points.

Warning: "ROADBLOCK AHEAD", "ROAD CLOSED AHEAD, take another road" or "INTERCEPTOR AHEAD, it waits for you", from 220 m or 7 s (interceptor 6 s). No sound. The display never tells you if a roadblock is static or anticipating, and never shows the gap.

How to avoid it:

- Static: take the open side.
- Anticipating: brake late and go behind it.
- Interceptor: take the open lane fast.
- Closed road: take another road at the junction.

Code: `ge/extensions/policecommand/lib/roadblock.lua` (M.post, lunge, waitToIntercept, EARLY, LONGEST), `ge/extensions/policecommand/lib/support.lua` (M.block, M.pick, M.chaser, M.shut, M.across), `ge/extensions/policecommand/lib/dispatch.lua` (Dispatch:chaser, Dispatch:closedRoad)

### Funnel

Police cars close side roads before a roadblock, so that you drive into it.

- From heat 7, for 35% of the roadblocks, when at least two seats are free.
- The roadblock is 350 to 800 m ahead and at least 14 s away.
- Up to two side roads are closed. The cars stand 10 to 24 m up the side road and never on the main road.
- Dead ends shorter than 25 m are ignored. The search for side roads stops at roundabouts.
- The gates leave when the roadblock is over.

Warning: Command says on the radio that side roads are closing.

How to avoid it: take a track, a verge or open ground, or turn back.

Code: `ge/extensions/policecommand/lib/funnel.lua` (NEAR, FAR, GATE_FROM, GATE_TO), `ge/extensions/policecommand/lib/dispatch.lua` (Dispatch:funnel)

### Spike strips

| Item | Value |
|---|---|
| Heat | 5 |
| First strip | 30 s into the chase or later |
| Pause by heat 5 to 10 | 110, 100, 90, 78, 66, 60 s, times 0.9 to 1.15. A strip can also come as a support |
| Limit | One place at a time. The garage holds one long strip (7.9 m) and two short ones (3.9 m) |
| Place | 190 to 650 m ahead, at least 7 s away |
| Where | 18, 26 or 34 m behind a junction with another way out, or on a wide road |
| Free road | At least 3.2 m behind a junction, 3.6 m on a wide road. It closes 66% at most |
| Side | Your own side. 15% on the oncoming side |
| Holder | One car stands behind the outer end |

What it does: every tyre that rolls over it goes flat.

The strip is pulled in when:

- you passed it, turned off or stopped
- you are more than 700 m away
- they lost you for 12 s
- 75 s have gone by
- a police car would drive over it within 1 s

If nobody holds it, it disappears after 4 s.

Warning: sound of metal chains, "SPIKES AHEAD", the side and the distance, from 700 m. From 150 m a red light lies on the road over the strip, brightest at 60 m. Pale arrows show the free lane. At a roadblock there are no arrows. At night two red lamps mark the ends.

How to avoid it: drive through the free lane. Dodging a strip adds 4 heat points.

Police cars avoid their own strips and roadblocks. They look 230 m ahead, take the free lane when it is 0.3 m wider than the car, or stop 7 m before it.

Code: `ge/extensions/policecommand/lib/support.lua` (M.spikes, SETS, OPEN, COVER, BEHIND), `ge/extensions/policecommand/lib/dispatch.lua` (STRIPS_FROM, Dispatch:updateStrips), `ge/extensions/policecommand/lib/hazards.lua` (REACH), `ge/extensions/policecommand/gadgetView.lua` (M.flares)

### EMP

A bump from behind that turns off your engine.

| Item | Value |
|---|---|
| Heat | 7 |
| Who | Any car behind you that is not doing something else |
| Goes for it | Within 10 m behind you, at most 1.6 m out of line, for 4 s at most. You drive more than 18 km/h and not in a hard bend |
| Trigger | Its nose touches your tail. Only the first 0.3 s of a touch count. You must do more than 11 km/h |
| Effect | Engine and lights off for 2 s. Your car slows by 1.2 m/s² more. Nitrous does not work. Steering and brakes work |
| Pause after a hit | 30 s for that car, 20 s for the team |
| Pause after a miss | 16 s for that car, 9 s for the team |

- From heat 7 any fresh bump from behind can trigger it, also one from a ram, when the pauses are over.
- It does not work while the grappler or the net is on you.
- The engine comes back by itself. If the car was slow, it starts the engine again.
- Gadgets start 10 s into a chase. They stop while the police have lost you, during a traffic stop, and while your jammer is on.

Warning: blue sparks on the police car's push bar. A charging sound in six steps that gets higher, every 0.31 s. "EMP RIGHT BEHIND YOU, Do not let it bump you". The mark shows within 12 m.

After the hit: "NO POWER, Steering and brakes work" and the seconds left. Then "ENGINE IS BACK".

How to avoid it: keep distance behind you, change lane, brake or turn.

Code: `ge/extensions/policecommand/lib/gadgets.lua` (M.EMP, Gadgets:updateEmp), `vehicle/extensions/policecommand/gadgets.lua` (M.emp)

### Grappler and net

A net is thrown over one of your rear wheels. A strap ties you to the police car.

| Item | Value |
|---|---|
| Heat | 5 |
| Range | Its nose is 2 to 7 m behind your tail, at most 1.3 m out of line, with at most 18 km/h difference |
| Your speed | More than 32 km/h |
| Aim | 1.3 s. It forgives 0.4 s out of line |
| Flight | 0.35 s |
| Effect | That rear wheel locks within 0.3 s. The strap pulls you back with up to 0.26 g, while the police car brakes with up to 0.45 g. Below 36 km/h it pulls less and less |
| Lasts | 6 s at most, or until 12 m apart |
| Pause after a hit | 45 s for that car, 20 s for the team |
| Pause after a miss | 9 s for that car, 3 s for the team |

- While the wheel is locked, the differential sends all power to the other wheel on that axle. You can always drive on.
- The net stays on the wheel when the strap is gone. It falls off after 150 m or 10 s, both count together.
- If you tore the strap, only 12% of the net is left. If the police let go, 40% is left.
- A reset or a teleport removes it.

What tears the strap (it breaks at 100%):

| You do | Strain |
|---|---|
| Steer hard or pull away at an angle | Up to 100% in about 1 s |
| Change direction hard | 22% for each change |
| Nitrous | Up to 75% per second |
| Full throttle against the pull | Up to 15% per second |
| Brake until the strap is loose, then floor it | 50% |
| None of these | Heals 8% per second |

| Message | Meaning |
|---|---|
| GRAPPLER AIMING | Swerve out of line or change speed |
| NET COMING | It is in the air. Swerve now |
| NET ON YOUR WHEEL | Weave, floor it or use nitrous |
| NET STILL ON THE WHEEL | The strap is gone. Keep moving |
| WHEEL IS FREE | It is over |
| GRAPPLER MISSED | It did not hit |

Sounds: a ratchet while it aims, faster as it gets ready (every 0.95 s down to 0.5 s). Then a shot, a chain-link sound when it is on, and a crack when it is off.

Code: `ge/extensions/policecommand/lib/gadgets.lua` (M.GRAPPLER, M.NET, Gadgets:updateStrap, Gadgets:updateNet), `vehicle/extensions/policecommand/gadgets.lua` (M.net, M.pull), `ge/extensions/policecommand/gadgetView.lua` (M.draw)

### What they learn about you

They remember your last 12 cases of each habit. Newer ones count more. With few cases they are unsure and change little. The memory goes from one chase to the next.

| Habit | What counts | How they use it |
|---|---|---|
| Dodge side | You swerve 1.3 m or more on a straight road with police close | The front car already sits on that side. Passing cars take the other side. Rolling roadblocks close that side |
| Brake check | You brake hard with a car behind you, without a reason ahead | The car behind keeps 3 m more distance |
| Weaving | Four swings in a row | They expect it |
| Turn side | Which way you turn at junctions | Cutoffs go to that side |
| Leaving the road | You drive off the road | They expect it |
| Roadblock side | Which side you pass a roadblock on | Anticipating roadblocks aim there |

The debug window "What they have learned" shows it.

Code: `ge/extensions/policecommand/lib/habits.lua` (KEEP, FADE, DOUBT, DODGE)

### Helicopter

| Item | Value |
|---|---|
| Heat | Comes at 6. Stays until heat 3 or lower |
| Fuel | 300 s in the air, then 120 s away |
| Appears | 700 m away, in front of you or to the side |
| Top speed | 259 km/h |
| Height | About 13 m above the road, up to 17 m at speed. At least 10 m above ground and buildings and 5.5 m above trees |
| Place | 48 to 95 m ahead of you, up to 110 m when it has to fly high |
| Sees | 450 m by day, 320 m at night. It looks four times a second |

#### What it does

- As long as it sees you, all police cars know where you are.
- It reads the roads ahead and guesses your next turn.
- Every 45 to 75 s it may let you pass under it and overtake low over your roof. It needs a straight road and 50 to 180 km/h.
- When you are slow it hovers 46 m in front of you, nose to nose. After 15 s of standing it circles at 36 m.
- When you go into a tunnel it flies over and waits at the exit.
- When it does not see you but a police car does, it follows by radio.
- It is no real vehicle. You cannot hit it.

#### How it loses you

| Cover | It loses you after |
|---|---|
| Roof, bridge, tunnel or house in between | 1.25 s |
| A few trees | 3.5 s |
| Forest | 1.5 s |
| Too far away | 1.25 s |

- To see you again it needs a clear view for 0.5 s. After trees it needs 2.5 s or more.
- Standing still or creeping in a forest keeps you hidden.
- After losing you it watches the exit you should come out of. After that it flies circles from 45 m up to 260 m wide.

#### Searchlight

- Only at night, within 260 m.
- On you while it sees you. Otherwise it sweeps up to 18 m round the last place.
- It has no effect on your sight or your car.

Your jammer stops it from telling the others where you are.

Code: `ge/extensions/policecommand/lib/air.lua` (look, follow, predict, lose, M.thicket), `ge/extensions/policecommand/helicopter.lua` (LAMP_RANGE, makeLamp), `ge/extensions/policecommand/boxTest.lua` (updateAir, AIR_LEVEL, AIR_LEAVES)

### Sight

One rule decides if one car can see another. The chase, the search and the law use it.

- A line from 1 m above the police car to 0.7 m above yours must be free. Buildings, hills and tree trunks block it. Leaves do not, they count as cover.
- Closer than 4 m, on about the same level, they always see you.
- More than 12 m higher or lower: not seen, unless you are far enough away for a normal slope (12% of the distance).
- More than 3.5 m higher or lower: the code checks if one of you is on a bridge. A bridge deck hides you.

During a chase:

| Situation | How far they see |
|---|---|
| Ahead of the police car | 280 m. In the first 30 s of a chase 430 m, then it shrinks to 280 m within another 30 s |
| Behind the police car | 70 m |
| Within 25 m, same height | Always, unless smoke is in between |
| In a forest | Down to 20% of that |
| Through your smoke, more than 9 m away | Not at all |

One police car looks every 0.12 s, in turn.

Code: `ge/extensions/policecommand/lib/sight.lua` (M.sees, LEVEL, HIGH, DECK), `ge/extensions/policecommand/boxTest.lua` (updateHeat, FIRST)

### Police in your smoke

Your smoke power makes a white bank. Each cloud lasts 7 s.

- A police car in the smoke remembers the road for 0.45 s. Then it drives straight on.
- The brave ones keep 92% of their speed, the others brake down to 47 km/h. The chance to be brave is 10% + 60% x the bravery of the officer.
- After the smoke they need 0.35 s to find the road again.
- A car that only has smoke between itself and you drives at 82% of your speed and does not push.

Code: `ge/extensions/policecommand/lib/blind.lua` (M.drive)

### Search after losing sight

#### When they lose you

- Nobody has seen you for the time in the table. In the first 45 s of a chase it is at least 14 s.
- They know where they last saw you and which way you were driving. Nothing else.
- The whole team spreads out. Extra patrol cars appear.

| Heat | Counts as lost after | Search cars | Caller every | A caller helps for | They give up after | See you from |
|---|---|---|---|---|---|---|
| 1 | 6 s | 3 | Never | | 47 s | 135 m |
| 2 | 6.5 s | 3 | 24 s | 3 s | 54 s | 140 m |
| 3 | 7 s | 4 | 20 s | 3 s | 61 s | 145 m |
| 4 | 8 s | 4 | 17 s | 3.5 s | 68 s | 150 m |
| 5 | 9 s | 5 | 15 s | 4 s | 75 s | 155 m |
| 6 | 10 s | 5 | 13 s | 4.5 s | 82 s | 160 m |
| 7 | 11 s | 6 | 11 s | 5 s | 89 s | 165 m |
| 8 | 12 s | 6 | 9.5 s | 5.5 s | 96 s | 170 m |
| 9 | 13 s | 7 | 8 s | 6 s | 103 s | 175 m |
| 10 | 14 s | 7 | 7 s | 6.5 s | 110 s | 180 m |

Callers only phone when you drive more than 54 km/h on a road, or more than 90 km/h off the road.

#### Where they look

- The area starts with a radius of 120 m and grows by 5.5 m per second, up to 450 m. It is the circle on your map.
- Search cars appear 200 to 600 m from you, out of your sight, one per second, from different directions.
- Every fourth car watches the junctions just outside the area.
- Main roads are always checked. The small street you are in is checked with a chance of 12% at heat 1 up to 48% at heat 10.
- Every 25 s at heat 1, down to every 10 s at heat 10, one car is sent past you. This does not happen in a good hideout.
- They drive 49 to 68 km/h. In the first 8 s they drive up to 108 km/h.

#### How they notice you

A meter goes from 0 to 1. Full means the chase goes on.

- Search cars look 49 degrees to each side. Within 35 m they notice you all round.
- With a clear view within 20 m, or when they touch you, they find you at once.
- The closer you are, the faster the meter fills.

| Your situation | How fast the meter fills |
|---|---|
| Driving on the road | 100% |
| Faster than 72 km/h | 140% |
| Standing on the road | 80% |
| Driving off the road | 75% |
| Standing off the road | 35% |
| Deep in the woods | Up to half as fast again, and they see up to 75% less far |
| Helicopter sees you | Plus 0.8 per second. Standing 0.5, off the road 0.35 |

- Patrols of the ordinary traffic that only pass by see you the same way, 0.4 times as fast when you are in a good hideout. The one that finds you joins the chase. Before the search, while the police have just lost you, they see you within 130 m in front of them.
- Nobody sees you for 1.2 s: the meter drops by 0.18 per second.
- Above 0.3 they got a clue. One or two cars drive to that place, and the circle moves there with a radius of 90 m. The same place is not checked again for 50 s.
- While the meter is above 0, the clock for giving up stands still.
- Standing still where nobody sees you makes the clock run 20% faster. Hideouts make it run even faster.

A crime somebody reports starts the search again in a small circle at that place. If your car is reset somewhere else, they keep searching at the old place.

Code: `ge/extensions/policecommand/lib/search.lua` (M.CARS, M.rate, Search:look, M.every, M.exact), `ge/extensions/policecommand/lib/heat.lua` (SEARCH, M.giveUp, M.worthACall)

### Warnings and sounds

Marks stand on the circle of the display. Big words appear at the top, once for each danger.

| Danger | Mark shows | Big words | Sound |
|---|---|---|---|
| Rammer | No mark | RAMMER AHEAD, what to do and distance, 8 s before | None |
| Spike strip | 8 s before | SPIKES AHEAD, side and distance, from 700 m | `spikes` |
| Roadblock | 7 s before | ROADBLOCK AHEAD, distance | None |
| Closed road | 7 s before | ROAD CLOSED AHEAD, take another road, distance | None |
| Interceptor | 6 s before | INTERCEPTOR AHEAD, distance, it waits for you | None |
| Side road car | 4 s before | FROM THE LEFT or FROM THE RIGHT | `side`, before it moves |
| Block across the road | 6 s before | None | None |
| Ram, PIT or push | Within 9 m behind you | None | None |
| EMP | Within 12 m | EMP RIGHT BEHIND YOU | `emp_1` to `emp_6`, then `emp_hit` |
| Grappler | While it aims | GRAPPLER AIMING, NET COMING | `grapple`, `grapple_throw`, `net_on`, `net_off` |
| They lost you | | THEY LOST YOU, Stay out of sight | None |
| They found you | | THEY SEE YOU | None |

- A car hidden in a side road gives no warning until it is about to move.
- When several dangers come at once, the most urgent is shown first: EMP, grappler, side road, ram, spikes, block, roadblock, interceptor.
- The sound files are in `art/sound/policecommand_fx`. A missing file is silent.
- `block.ogg` is in the folder but not used.

#### States on the display

| State | Meaning |
|---|---|
| pullover | Traffic stop |
| pursuit | They see you |
| losing | Nobody has seen you for 1.8 s |
| searching | They lost you |
| cooldown | More than 60% of the give-up time is over |
| spotted | A caller has just told them where you are |
| busting | The arrest meter fills |
| busted | You are caught |

- Roadblocks show on the map when they are closer than 200 m or 7 s, at most 450 m.
- At most eight warnings are sent at a time.

Code: `ge/extensions/policecommand/lib/warnings.lua` (SOON, ORDER, Warnings:update), `ge/extensions/policecommand/lib/hudFeed.lua` (Feed:build)

### How a police car drives

The game side sends every police car a point, a speed, the way ahead, the other cars and the strips. The driver inside the car does the rest. If no order comes for 1 s, the car stops driving itself.

#### Power

The power, downforce and boost by heat are in [Tuning](#tuning).

- A strong car is never made weaker.
- The boost only works on nearly straight road, when the car is much too slow.
- From standing, a push of 5 m/s² helps for up to 2.5 s, up to 43 km/h.

#### Corners and the racing line

- Bends are taken with up to 8 m/s² on dry road, up to 9 on fast roads. Grip above 1.3 is not counted.
- If you drove through a bend faster, they trust that speed, up to 11.5 m/s².
- A known slippery place ahead counts before they reach it.
- The racing line starts wide, touches the inside and runs out wide. It keeps 2.1 m from the inside edge and 3.2 m from the outside edge. It covers 400 m of your trail and about 100 m ahead.
- They use the racing line when they catch up on a clear road. Close to you they follow their place in the plan.
- When the tyres hold less than expected, the car takes the next bends slower. It learns the grip back slowly.

#### Avoiding things

- Rays look for solid things ahead, 12 to 50 m far. Seen points are remembered for 2.5 s.
- Standing cars and strips are seen from up to 170 m, as far as it needs to stop.
- When its way is blocked it shifts sideways in steps of 0.3 m and takes the best free line. It leaves the road only when there is no other way.
- When standing cars close the whole road it waits up to 8 s, then tries anyway.
- It never drives over its own strips. It waits in front of them, or backs up for a run round them.
- Traffic: it starts to move over 4.2 s before a car, and keeps 1 to 1.5 m of space.

#### Turning round

| Situation | What it does |
|---|---|
| Target is more than 100 degrees off the nose | Turns round |
| 23 to 45 km/h, more than 120 degrees, enough room | Handbrake turn, 2 s at most |
| Open flat ground, 11.5 m or more | Full lock, forward and back |
| Narrow road | Brakes, moves to the outer edge, plans the turn in its head and drives it, 14 moves or 40 s at most |
| No room | Drives on at up to 36 km/h to a wider place, or backwards. After 12 s it turns anyway |

- Only one or two cars turn at a time within 130 m. The others make room for up to 6 s.
- After three failed tries at one place it goes somewhere else.

#### Letting faster cars pass

- A slower car behind you lets a clearly faster colleague pass on a straight, wide road.
- One pair at a time, 3 s between two, 10 s before the same pair, 7 s at most.

Code: `vehicle/extensions/policecommand/driver.lua` (M.drive, updateGFX), `vehicle/extensions/policecommand/driverCore.lua` (M.step, turnRound, quickTurn), `vehicle/extensions/policecommand/pursuit.lua` (M.setup, M.push, M.follow, M.kick), `vehicle/extensions/policecommand/senses.lua` (M.ray, M.work), `ge/extensions/policecommand/lib/raceline.lua` (M.update), `ge/extensions/policecommand/lib/roadnet.lua` (M.cornerSpeed), `ge/extensions/policecommand/lib/fleet.lua` (M.tune), `ge/extensions/policecommand/lib/priority.lua`

### Getting unstuck and giving up

A car is stuck when it wants to drive and stands for 1.6 s, or creeps within 3 m for 3.5 s.

1. It feels the space around it and picks the best of five ways: back with wheels turned one way, back the other way, straight back, forward one way, forward the other way.
2. It moves 4 m, up to 8.5 m after failures. A way that failed counts less for 8 s.
3. The second time, it drives to the most open side first.
4. The third time, it drives back the way it came, for up to 25 s.

| Bad progress | Result |
|---|---|
| 8 s | The team stops counting on it |
| 34 s | It is out |
| 6 s with a wheel off or a dead engine | It is out |
| 3 s much too slow with a free road | Others pass it |
| 8 s much too slow with a free road | It is out |

- Places where a car got stuck, rolled over or slid back are remembered for 240 s within 11 m. Others go round.
- Slopes that are too steep for the grip are avoided. Off-road vehicles climb more.

Code: `vehicle/extensions/policecommand/driverCore.lua` (WAYS, startEscape, escape, retrace), `ge/extensions/policecommand/lib/fitness.lua` (M.update), `ge/extensions/policecommand/lib/trouble.lua` (M.add, M.blocked)

### Hits and knocking out a crew

Each police car measures how fast its own speed changes within 0.1 s, in g.

| Hit | Result |
|---|---|
| Less than 6 g | Not reported |
| 9 g or more, and you touched it within the last second | The crew is out |
| 16 g or more from a wall or a colleague | The crew is out |
| Rammer, first hit below 26 g | It drives on, once |

- A heavy truck hardly feels a small car. A small car is thrown aside. So hit light cars hard.
- A car that is out stops, puts its hazard lights on and stays as a wreck. The others drive round it.
- If you touched it within the last 8 s, you get 2.5 heat points.
- A new car takes the seat after the waiting time of the heat level.
- During the first 2 s after a car is placed, hits are not measured.

Code: `vehicle/extensions/policecommand/driver.lua` (jolt, SPAN, HARD), `ge/extensions/policecommand/boxTest.lua` (M.jolt, KNOCK, KNOCK_SELF, retire), `ge/extensions/policecommand/lib/rammer.lua` (M.holds)

### Radio

#### Who speaks

| Clip name starts with | Who | Speakers |
|---|---|---|
| `cmd` | Command | 2 |
| `a1` | Alpha leader | 2 |
| `a2`, `a3`, `a4` | Alpha members | 1 each |
| `b1` | Bravo leader | 2 |
| `b2`, `b3`, `b4` | Bravo members | 1 each |
| `air` | Helicopter | 2 |

- Two speakers mean two shifts. The game picks one for a chase and the other one for the next.
- The second speaker's clips end in `b`.
- Charlie and Delta have no clips. A leader speaks for them about roadblocks and spikes. Their other news is only text.

#### Who answers whom

- A leader gives an order. A member answers.
- A member reports. The leader answers. Big news goes to Command.
- A leader or the helicopter reports. Command answers.
- When a member has become leader, Command gives the leader's orders, because the member has no clips for them.
- When the helicopter sees you, it reports what you do instead of the cars.
- After the order to box you in, the leader names the places: "Alpha Two, take the front."

#### When they stay quiet

- One clip at a time. 0.35 s of silence between two, 0.15 s before an answer.
- The radio is busy at most 38% of the last 30 s. Small news needs an even quieter radio. Weight 8 and more only needs the 38%.
- At most six lines wait. The least important one is dropped.
- The same car does not repeat the same news for 10 s. Another car does not say it for 4 s, unless its weight is 6 or more.
- News that is no longer true is dropped.
- No talk about plans while no car is within 60 m of you.
- Everything is silent while your jammer is on.

#### Radio news and their weight

A higher weight goes first. "Lives" is how long the line may wait.

| Event | Said by | Weight | Lives |
|---|---|---|---|
| arrest | The car | 10 | 12 s |
| escaped | Command | 10 | 12 s |
| pursuit | The car | 9 | 6 s |
| chase_on | Command | 9 | 8 s |
| visual_back | The car or Air 1 | 8 | 5 s |
| pit_strike | The car | 8 | 0.6 s |
| pit_worked | The car | 8 | 4 s |
| spikes_hit | The car or Air 1 | 8 | 5 s |
| stopped | The car or Air 1 | 8 | 4 s |
| suspect_stuck | The car or Air 1 | 8 | 4 s |
| moving | The car or Air 1 | 8 | 4 s |
| visual_lost | The car | 7 | 5 s |
| box_broken | The car or Air 1 | 7 | 4 s |
| disabled | The car | 7 | 6 s |
| knocked | The car | 7 | 6 s |
| roadblock_passed | The car or Air 1 | 7 | 4 s |
| air_on | Air 1 | 7 | 6 s |
| report | Command | 7 | 6 s |
| pit | The car | 6 | 3 s |
| pit_failed | The car | 6 | 4 s |
| box_closed | The car | 6 | 3 s |
| roadblock_set | The car | 6 | 5 s |
| spikes_set | The car | 6 | 5 s |
| spikes_missed | The car or Air 1 | 6 | 4 s |
| rolling_closed | The car | 6 | 4 s |
| crashed | The car | 6 | 6 s |
| heat_up | Command | 6 | 8 s |
| limping | The car or Air 1 | 6 | 6 s |
| air_visual | Air 1 | 6 | 5 s |
| air_lost | Air 1 | 6 | 5 s |
| box | Leader | 5 | 4 s |
| ram | The car | 5 | 3 s |
| search_units | Command | 5 | 6 s |
| stuck | The car | 5 | 5 s |
| strip_clear | The car | 5 | 4 s |
| rolling_start | Leader | 5 | 5 s |
| funnel_start | Command | 5 | 6 s |
| offroad | The car or Air 1 | 5 | 4 s |
| air_off | Air 1 | 5 | 6 s |
| catch_up | Leader | 4 | 4 s |
| squeeze | Leader | 4 | 4 s |
| passed | The car | 4 | 3 s |
| cutoff | The car | 4 | 5 s |
| block | The car | 4 | 4 s |
| other_way | The car | 4 | 5 s |
| joining | The car | 4 | 6 s |
| ahead | The car | 4 | 5 s |
| fell_back | The car | 4 | 5 s |
| side_go | The car | 4 | 3 s |
| around | The car | 3 | 5 s |
| heat_down | Command | 3 | 8 s |
| back | The car | 2 | 4 s |
| give_way | The car | 2 | 2.5 s |

These messages have no clip. They are only text: side push, several attacks in a row, turn ram, rammer, caller, and all EMP and grappler messages.

Orders for a commander exist too: box, PIT allowed, no PIT, roadblock, rolling roadblock, spikes, fall back, hold, search, continue, air support, stand down. They are recorded for the police mode, which is not available yet.

#### Clips and how they are made

- Files: `art/sound/policecommand/<who>_<event>_<number>.ogg`, with `b` at the end for the second speaker. Example: `a3_stuck_1.ogg`, `cmd_copy_1b.ogg`.
- There are about 2,290 clips.
- The game picks the version you have not heard for the longest time.
- `voice_lines/make_script.py` holds every spoken line. Change text only there.
- `voice_lines/make_clips.py` builds the clips:
  1. It joins the callsign and the message with a short breath.
  2. It adds the radio: narrow sound, static, crackle, short dropouts, a click at the start and a burst of static at the end. Command sounds cleaner. Air 1 has a rotor behind the voice.
  3. Car 2 of each team is made a little lower.
  4. It writes `lib/clipLengths.lua` with the length of each clip. The game plays only clips in that list.
- Volume follows the game's Intercom setting.

Code: `ge/extensions/policecommand/lib/voices.lua` (EVENTS, ORDERS, WORDS, Voices:news, Voices:update), `ge/extensions/policecommand/boxTest.lua` (updateVoices, playClip), `ge/extensions/policecommand/lib/clipLengths.lua`

### Debug windows

`minds.lua` draws two windows: "What the police think" and "What the suspect thinks". They show plans, timers, roles and what each car weighs up. They only read and never change anything. Officer characters are in `officers.lua`.

Code: `ge/extensions/policecommand/lib/minds.lua`

### Road view

`roadview.lua` draws what the traffic, the police and the racers know and want into the world. Shift+K opens it, or the button in the small window (K). It only reads and never changes anything. While it is off it costs nothing. It works while the game is paused and with the free camera: what counts is where the camera is.

| Switch | What it draws |
|---|---|
| Roads and lanes | Edges (blue), middle (yellow), every lane with an arrow. Red lanes: nobody drives in, because nobody comes out again |
| Coordinates, width and limit | Name, x, y, z and width at every node within 70 m. Length, width, limit and lanes of every piece |
| Junctions | Circle, stop lines, who is in it (green lines) and who is on the way (yellow lines) |
| Roads the traffic does not use, and why | Private, rough track, too narrow, or leads nowhere. Off at the start |
| Size of the cars | The box the calculations use, with width and length. Also you, the police and parked cars |
| Where they are going to drive | The way ahead with the strip each driver watches (car width plus 0.35 m on each side), the stop line, and the point a real car steers for (orange) |
| What they do and why | Speed, wanted speed and the reason, for example "bend", "car ahead #12", "junction: no room behind it" |
| Police | Where each unit steers, its speed and what limits it |
| Racer | His line, the gaps between cars with their width, and his own width without mirrors |
| Marks | A red mark where somebody braked harder than 2.2 m/s2, for 45 s |

Colours of a way: green speeds up, white steady, yellow slows down, red brakes hard, blue stands.

The window shows everything about the car in the middle of the picture. "Keep this car" holds on to it. Below is a list of the last hard brakings with place and reason. The same lines go into the game log, as "Road view: ...". A real car that slows down although nobody told it to is listed as "NOT TOLD TO", with the likely cause: it was hit, it has just turned from a copy into a real car, or it is the car itself: a gear change, a hill, no grip.

The reasons come from `Mind:think` in `trafficmind.lua`: `d.by` is what decides the speed now, `d.v0` the speed it wants at most.

Code: `ge/extensions/beamforspeed/roadview.lua`, `ge/extensions/beamforspeed/lib/trafficmind.lua` (Mind:think, lower), `ge/extensions/beamforspeed/traffic.lua` (M.inside)

### Computer suspect for tests

`fugitive.lua` and the files starting with `suspect` run inside a suspect car driven by the computer. They are for test chases without a player. They do nothing in a chase against you.

| File | Job |
|---|---|
| `fugitive.lua` | Leads the game's own AI. Takes the wheel only to turn round or get free |
| `suspectPlan.lua` | Changes the route the AI has planned: lane, speed, which roads to avoid |
| `suspectHazards.lua` | Finds the way past roadblocks, strips and cars |
| `suspectCorner.lua` | Keeps it on the road in bends. Plans with 83% of the grip |
| `suspectBreakout.lua` | Finds a way out when it is boxed in, or pushes the lightest car aside |

`watcher.lua` runs in every suspect car, also in yours. It only reads: pedals, damage, flat tyres, grip, and engine power for the police tuning. It never touches the controls.

Code: `vehicle/extensions/policecommand/fugitive.lua`, `vehicle/extensions/policecommand/suspectPlan.lua`, `vehicle/extensions/policecommand/suspectHazards.lua`, `vehicle/extensions/policecommand/suspectCorner.lua`, `vehicle/extensions/policecommand/suspectBreakout.lua`, `vehicle/extensions/policecommand/watcher.lua`

### All abilities

| Ability | Heat | Who | Warning | Effect | Counter |
|---|---|---|---|---|---|
| Traffic stop | 1 to 2 | One or two patrol cars | Lights behind you | They follow, no contact | Stop, or drive off and raise the heat |
| Block while you turn | 1 to 2 | Nearest car facing you | None | Stops in front of your nose | Turn with more distance |
| Turn ram | 3 | Nearest car facing you, 7 to 65 m away | None | Hits your front wheel at 36 to 50 km/h | Turn far away from them |
| Ram | 3 | Cars with a bar | Mark within 9 m | Pushes your tail | Change lane, accelerate |
| Side push | 3 | Car beside you | Mark within 9 m | Pushes you to the edge | Brake, it slides past |
| Head-on push | 3 | Cars facing you while you are slow | None | Pins your nose | Keep above 61 km/h |
| Brake check | 3 | Car in front | None | Brakes 25 to 41 km/h below your speed | Keep distance, change lane |
| Boxing in | 3 | Three cars | Radio | Slows you to a stop | Leave on the open side early |
| Squeeze | 3 | Two cars | Radio | One gets in front of you | Hold the middle |
| Rolling roadblock | 3 | Two or three cars ahead | Radio | Slows you to a stop | Verge, turn off |
| Cutoff | 3 | One car, two with six chasers | Radio, mark when it blocks | Gets ahead of you | Turn off |
| Static roadblock | 3 | One car, two from heat 6 | ROADBLOCK AHEAD | Closes part of the road | Open side |
| Anticipating roadblock | 3 | One car, two from heat 6 | ROADBLOCK AHEAD | Closes the gap 0.8 s before you | Brake late, go behind it |
| Closed road | 5 | Two to four cars side by side | ROAD CLOSED AHEAD | Closes the road straight on behind a junction | Take another road |
| Interceptor | 3 | One fast car, sometimes two from heat 4 | INTERCEPTOR AHEAD | Joins the chase at speed | Open lane, fast |
| Side road attack | 3 | One heavy vehicle | Horn, FROM THE LEFT or RIGHT | Hits your side or blocks your lane | Brake before the junction |
| PIT | 5 | Contact cars. All others too, once aggression is above 0.7 | Mark within 9 m | Spins your car | Brake, or steer into it |
| Spike strip | 5 | One car holds it | Metal sound, SPIKES AHEAD, red light | Flat tyres | Free lane |
| Grappler and net | 5 | A car 2 to 7 m behind you | Ratchet, GRAPPLER AIMING | Locks one rear wheel, pulls up to 6 s | Weave, nitrous, brake then floor it |
| Helicopter | 6 | Air 1 | You hear and see it | Everybody knows where you are | Tunnel, bridge, forest |
| EMP | 7 | A car within 10 m behind you | Rising sound, sparks, EMP RIGHT BEHIND YOU | No engine and lights for 2 s | Do not get bumped |
| Funnel | 7 | Up to two extra cars | Radio | Closes side roads before a roadblock | Leave the road, turn back |
| Rammer | 10 | One or two heavy units | RAMMER AHEAD | Aims for you, head-on hit | Swerve about a second before |
| Callers | 2 | People on the street | State "spotted" | The search moves to you | Drive below 54 km/h |
| Search cars | all | 3 to 7 cars | Circle on the map | Look for you | Stand still, off the road, under trees |

## The player: driving, powers, money, garages, screens

### Starting a game

#### Title screen

The game's main menu has a "Beam for Speed" tile. It opens the title screen.

| Page | What is on it |
|---|---|
| Home | Play, How to play, Main menu |
| Play | Freeplay, Career (Beta), Police RTS (locked, "Not available yet") |
| Freeplay | Change map, Change car, Arcade or Realistic, Start |
| Change car | Search, and the filters All, Cars, Trucks, Race, Police, Mods, Yours |
| Career | Three saves. Empty save: New game. Used save: Cars (with more than one car), Change map, Start over, Delete |
| Choose a map | Maps with enough roads first, then mod maps, then maps marked "Few roads" |
| Choose your first car | Career, new game only. Four start cars |
| How to play | The keys in three groups |

- Freeplay remembers the last map, car and rules.
- The title screen offers the mode played last first.
- Starting is refused while a game already runs, while the game still reads its car list, and while BeamNG's own career is active.
- A deleted save is copied to a side file first. A damaged save is loaded from its last good copy when there is one.
- The car starts at the saved place. In a new career game, in Freeplay and after a change of map it starts at a garage. A map without garages uses its own start point.

Code: `ui-vue/mods/beamforspeedmenu/menu.js` in ui/, `ge/extensions/beamforspeed/career.lua` (M.state, M.play, M.freeplay, M.newGame, M.remove, begin, placeCar)

#### Loading screen

It covers the picture while all cars are made. Keys are blocked, the car is held and the game sound is turned down.

| Step | Bar | What happens |
|---|---|---|
| Reading the roads | 0 to 5% | Waits up to 60 s for the road map |
| Police cars | 5 to 45% | Makes the police cars, text "Police cars: n of m" |
| Trucks | 45 to 50% | Makes the heavy trucks. Skipped when memory is low |
| Traffic | 50 to 100% | Makes the traffic, patrol cars included |

- The title is "Freeplay", "Career" or "Building the city".
- A tip changes every 9 s. Career has 13 tips. Freeplay leaves out the tips about money, prizes and jobs and has 3 of its own.
- In Realistic there is only one tip: "Realistic rules: no resets. If your car is broken, call the mechanic."
- The work may take 290 s, the screen 300 s. After that it closes by itself.
- It also closes when its page does not answer for 5 s at the start or 10 s later. Keys, car and sound always come back.

Code: `ge/extensions/beamforspeed/loading.lua` (M.show, M.set, close, M.TIPS, LONGEST, SILENT), `ge/extensions/beamforspeed/life.lua`

### Modes and rules

#### Freeplay and Career

| | Freeplay | Career |
|---|---|---|
| Counter | Points, "1,250 pts" | Dollars, "$1,250" |
| Start value | 0, every time | $1,500 in a new save |
| Below zero | Yes. Nothing is ever refused | No. You pay only what you have |
| Saved | Nothing, only the last map, car and rules | Money, car, place, records. Every 30 s |
| Car | Any, can be changed while driving | Your own cars |
| Jobs | Not offered | Yes |
| Tuning parts | Free | Cost money |
| Fuel, repair, respray, mechanic, fines | Taken from the points | Taken from the money |
| Busted fine | The full fine | Never more than half of your money |
| Most for one driving reward | 1,000 points | $120 |
| Rewards wear out | Only the same trick at the same place | Also too much of one kind, and too much of everything |
| Your cars, rivals, car heat | No | Yes |
| Phone: Start a chase, Another car | Yes | No |

- The career place file is written every 30 s, but not while the tuning garage is open. The money file is written when something changed, at most every 30 s, not in a chase or the tuning garage. Both are also written when you leave.
- Beam for Speed stops when BeamNG's own career starts.

#### Arcade and Realistic

| | Arcade | Realistic |
|---|---|---|
| Reset and recover | Yes | Blocked |
| Teleport | Yes | Blocked |
| Change or switch vehicle, vehicle menus | Yes | Blocked |
| Drive a car out of the traffic | Yes, with the game's own vehicle switch | Blocked |
| Physics controls, node grabber and other "fun" keys, AI controls | Yes | Blocked |
| Phone row "Another car" (Freeplay) | Yes | No |
| Broken car | Reset, garage or mechanic | Garage or mechanic |

- Prices, police, traffic and rewards are the same in both.
- Realistic blocks these action groups of the game: `vehicleTeleporting`, `resetPhysics`, `vehicleMenues`, `physicsControls`, `vehicleSwitching`, `funStuff`, `aiControls`.
- In Freeplay the pause menu can change the rules while driving. Career always runs with Arcade.
- A game started from the small window (K) uses the career save, and no rules are set. Nothing is blocked then.

Code: `ge/extensions/beamforspeed/rulebook.lua` (M.start, M.change, GROUPS), `ge/extensions/beamforspeed/lib/wallet.lua` (M.START, M.pay, M.most), `ge/extensions/beamforspeed/career.lua` (save, M.setRules)

### Keys

All keys can be changed in the game's controls menu.

| Key | Action name | What it does |
|---|---|---|
| G | `beamforspeed_nitrous` | Hold: nitrous |
| T | `beamforspeed_action` | Tap and hold, see below |
| Y | `beamforspeed_power` | Use the picked power |
| U | `beamforspeed_nextPower` | Pick the next power. Beside a racer: pick the kind of race |
| O | `beamforspeed_phone` | Open or close the phone |
| [ | `beamforspeed_nextControl` | Pick the next switch of the car |
| ] | `beamforspeed_control` | Change the picked switch |
| K | `beamforspeed_window` | Small window: start, leave, settings |
| Shift+K | `beamforspeed_roadView` | Road view: draws what the traffic knows and wants, see [Road view](#road-view) |
| none | `policecommand_toggleTestWindow` | Police test window. Needs Debug on |

#### The action key

Shorter than 0.25 s is a tap. The hold time starts after those 0.25 s.

| Hold it for | Time | When it works |
|---|---|---|
| Exchange insurance | 0.7 s | Stopped, 25 m or less from the car you hit |
| Repair, respray, job, tuning, your cars | 0.6 s | Stopped, inside the place |
| Refuel or charge | As long as you hold | Stopped at a pump that fits the car |
| Fuel delivery | 6 s | Tank empty and stopped |
| Quit a race | 0.9 s | In a race |

"Stopped" means slower than 4.3 km/h.

| Tap it | Result |
|---|---|
| In a repair garage | Next row of the menu |
| At a respray garage | Next colour |
| Beside a racer | Ask for the race |
| Anywhere else | Next target of the directions |

What the key looks at first, in this order:

1. The open phone.
2. The result page: the key closes it.
3. Somebody you have just hit, within 45 m.
4. A pump, garage or respray garage you are in.
5. The words of the running job.
6. A job offer. In a chase: "Lose the police first".
7. The fuel delivery.

During a garage visit or in the tuning garage, T, Y, U, O, [ and ] do nothing.

The action key does not take other people's cars. That is only possible with the game's own vehicle switch, in Arcade.

Code: `ge/extensions/core/input/actions/policecommand.json`, `settings/inputmaps/keyboard_beamforspeed.json` (in the mod folder), `ge/extensions/beamforspeed/main.lua` (M.action, findOffer, updateKey, tap, TAP, HOLD, STILL)

#### Directions

- Every tap leads to the nearest place of the next kind: gas station, repair garage, respray garage, job, off.
- Kinds the map does not have are left out. Only pumps that fit the car count.
- The picker shows the target now, its distance, and what the next tap brings. It stays 4 s after the last tap.
- The line on the road appears 0.25 s after the last tap. It uses the game's own route markers.
- The way is drawn on the small map too, as an orange line from your car on. That works on the game's own map and on the one of Velocity UI.
- Directions end within 12 m of the target.
- A running job owns the directions. A race or event does not take them from a job.

Code: `ge/extensions/beamforspeed/main.lua` (nextGuide, following, updateRoute, GUIDES, PICK, WAY)

### Money and points from chases

What an escape pays and what a bust or a ticket costs is in [Fines and payouts](#fines-and-payouts).

- In Career a crew member can give part of the fine back.
- The mode counts for the save: escapes, arrests, tickets, fines paid, driving rewards, highest heat, longest chase, distance, jobs done and failed, job money, money spent on fuel, money spent on repairs.

Code: `ge/extensions/beamforspeed/lib/wallet.lua` (M.reward, M.chase, M.ticket)

### Nitrous

Hold G. Every car has it. A full bar is 6 s at full push.

#### Filling

The bar fills only while you do not push. The rates add up.

| Source | Condition | Rate |
|---|---|---|
| Rolling | Faster than 11 km/h | 0.9% per s (110 s for a full bar) |
| Speed | From 90 km/h, growing evenly to 216 km/h | Up to 2.2% per s more |
| DRIFT | Faster than 32 km/h, sliding sideways faster than 14 km/h and more than 22% of the speed, more than half of the wheels on the ground | 6.25% per s more |
| ONCOMING | Wrong side of the road, faster than 54 km/h | 3.8% per s more |
| NEAR MISS | You drive 50 km/h or more, closing speed 29 km/h or more, the middle of the other car within 3.4 m to the side and 3.5 m ahead or behind, no contact | 5% once |

- The same car counts again after 5 s. Touching it also starts these 5 s.
- The word stands on the speedometer for 1.4 s.
- A full bar also comes with a crew mechanic's repair.

#### Empty and blocked

| State | What happens |
|---|---|
| Starting | Needs at least 7.5% in the bar |
| Ran empty | Nothing fills it for 5 s, near misses included |
| After running empty | Starts again once you let go of the key, or at 30% |
| In the air or no push possible | The bar is not used up |
| EMP hit, empty tank, garage visit, tuning garage | Blocked. No push and no filling. The display says "Off" for an EMP |

A grappler does not block it. Pushing helps to tear the strap.

#### Power

| Value | Combustion engine |
|---|---|
| Extra power | 65% of the car's power at 100 kW, falling to 40% at 500 kW |
| Limits | 40 kW at least, 260 kW at most |
| Extra torque | At most 75% of the engine's best torque, but never limited below 60 Nm |
| Kick at the start | Up to 35% more, gone within about a second. Full kick only after 2.5 s without nitrous |
| Rev limiter | Fades out over the last 5% of the revs |

- A car with its own nitrous kit keeps that kit.
- The torque limit of the engine is raised during the push, so the nitrous does not break it. It goes back 0.4 s later.
- Electric cars get 45% more motor torque. It fades near the top speed worked out from the car's power, between 137 and 414 km/h.

| Situation | Push |
|---|---|
| Less than half of the wheels on the ground | None |
| Car tilted far or on its roof | None |
| Rolling backwards, neutral or reverse gear | None |
| Brake pressed more than 30%, clutch more than 50% | None |
| Gear change | 30% |
| Steering | Full up to 25% steering, falling to 25% at 75% steering |
| Traction or stability control working | Reduced, 40% at least |

Short breaks of up to 0.6 s are bridged.

#### Flames, picture and sound

- Blue flames at up to 8 exhaust pipes, with two blue lights. Length 0.42 m at low speed to 1.30 m at 300 km/h.
- Orange pops at the start, and 0.06 s and 0.19 s after the end.
- No flames from a broken exhaust or under water. When the flame shapes cannot be made, the game's own particles are used.
- The view gets 11 degrees wider (130 at most) and shakes slightly, in every camera. Not in VR.
- The edges of the screen turn blue.

| Sound | When |
|---|---|
| `nitro_start`, `nitro_hit` | The push begins |
| `nitro_loop`, `nitro_body` | While it pushes, from the car |
| `nitro_end` | Only when the bar ran empty. Letting go is silent |
| `nitro_dry` | Key pressed and nothing happens |
| `nitro_full` | Full again after it was below 90%. Quiet. The display says "Nitrous recharged" |

Code: `ge/extensions/beamforspeed/lib/nitrous.lua` (M.update, M.near, M.note), `vehicle/extensions/beamforspeed/car.lua`, `vehicle/extensions/beamforspeed/bottle.lua`, `vehicle/extensions/beamforspeed/shove.lua`, `ge/extensions/beamforspeed/glow.lua`, `ge/extensions/core/cameraModes/beamforspeed.lua` (WIDER, SHAKE)

### The four powers

U picks, Y uses. You need to sit in a car.

| Power | Charges | One charge back after | Lasts | What it does |
|---|---|---|---|---|
| Oil | 2 | 24 s | Pours for 0.9 s | Cars behind you lose grip |
| Smoke | 2 | 30 s | Pours for 2.4 s | Police behind you see nothing |
| Jammer | 1 | 75 s | 12 s | The police radio is dead |
| Pulse | 1 | 55 s | At once | Police cars around you lose their engine and are pushed away |

- Charges come back one at a time. Refilling starts when the effect is over.
- It goes 2.5 times faster while a nitrous word is on the display: DRIFT, ONCOMING or NEAR MISS.
- Pressing Y while the picked power still works does nothing.
- All powers are free, in both modes.

#### Oil

- Patches with a radius of 2.6 m, one every 3.2 m, poured 0.8 m behind the car.
- They stay 28 s and fade over the last 4 s. At most 24 patches.
- A police car or civilian car faster than 14 km/h in a patch keeps 22% of its grip for 1.6 s.

#### Smoke

- Clouds with a radius of 6.5 m, 4 m high, one every 4.5 m. They stay 7 s. At most 64 clouds.
- A police car more than 9 m away cannot see you through a cloud. This starts the hiding.
- A police driver inside a cloud remembers the road for 0.45 s, then drives straight on. Careful ones brake down to 47 km/h. The brave ones keep 92% of their speed (chance: 10% + 60% x the bravery of the officer). They find the road again 0.35 s after the cloud.
- A police driver who only lost sight of you slows to 82% of your speed, 47 km/h at least, and does not push.
- Civilian drivers in smoke slow to 18 km/h and switch on the hazard lights.

#### Jammer

| Blocked for 12 s | Detail |
|---|---|
| New roadblocks, spike strips, cars from side roads | None is ordered. After the jammer they need at least 3 s more |
| EMP and grappler | None is started |
| Helicopter | It cannot report that it sees you |
| Radio | No voices |
| Witnesses and drivers you hit | Cannot report you during a chase |
| A running call to the police | Its clock stands still, and it is cut off after 6 s of jamming |

Police cars that see you keep chasing you.

#### Pulse

- Reach 17 m, up to 5 m higher or lower. Only police cars.
- Their engine is dead for 2.4 s.
- For 0.45 s they are pushed away. The push is strongest right beside you and half as strong at 17 m.
- Text: "One police car is dead for a moment" or "3 police cars are dead for a moment".
- An orange ring shows the reach for 0.55 s.

#### Sounds of the powers

`power_oil`, `power_smoke`, `power_jammer`, `power_pulse` when used, `power_empty` without a charge, `power_next` when picking, `power_ready` when a charge is back.

Code: `ge/extensions/beamforspeed/lib/powers.lua` (M.LIST, M.BONUS, M.OIL, M.SMOKE, M.PULSE, M.MOST), `ge/extensions/beamforspeed/powers.lua` (M.use, pulse), `ge/extensions/policecommand/lib/blind.lua` (M.drive), `ge/extensions/policecommand/boxTest.lua` (M.powers, hud.jammed), `ge/extensions/beamforspeed/lib/law.lua` (runCall, giveAway, JAMMED)

### Fuel

| Value | Number |
|---|---|
| Full tank | 28 minutes of hard driving. Slider in the K window: 10 to 60 minutes |
| Petrol and diesel | $1.60 per litre |
| Electricity | $0.45 per kWh |
| Empty to full | 9 s |
| "Fuel low" | 20% |
| "Fuel very low" | 8% |
| "Out of fuel" | 0.1%. The engine stops |

#### Gas stations

- The map's own stations are used. Pumps within 60 m of each other are one station.
- A map without stations gets up to 4 pumps beside its main roads, at least 500 m apart.
- Electric cars need an electric station. The pumps placed by the mod fit every car.
- Stop at the pump and hold T. Let go to stop. Fuel and price run together, you pay for what is in the tank.
- Career: it stops when the money is gone. The fuel already in the tank stays.
- The game's own refuel button is switched off and tells you to use the action key.
- A reset or new parts do not fill the tank.
- An engine that ran dry is started again after refuelling.

#### Delivery

- Offered when the tank is empty and you stand still.
- Hold T for 6 s. You get 10% of the tank. Text: "That gets you to the next pump".
- Price: $60 plus the price of that 10%. Career: at most what you have, so it also works without money.

Code: `ge/extensions/beamforspeed/lib/fuel.lua` (M.MINUTES, M.LITRE, M.KWH, M.FILL, M.CAN, M.CAN_TIME, M.CAN_FEE, M.pour), `ge/extensions/beamforspeed/main.lua` (pour, flush, showPump), `ge/extensions/beamforspeed/lib/places.lua` (M.STATION, M.PUMPS, M.APART), `vehicle/extensions/beamforspeed/shove.lua`

### Garages

- Up to 9 garages per map, at least 350 m apart: two repair garages for each respray garage.
- A map with room for only one garage gets one that does both.
- East Coast USA has a fixed list: 4 repair garages and 3 respray garages.
- You are in when you are within 6 m of the marker. The ring on the ground shows from 260 m, the name from 120 m. All of them are on the big map.
- A visit takes 1.4 s behind a black screen. The car is held.

#### Repair menu

Tap T: next row. Hold T: buy.

| Row | Price | What is fixed |
|---|---|---|
| Tyres | $50 per flat tyre, $150 per lost wheel | Tyres and wheels |
| Engine | $60 to $900 | Engine, radiator, intercooler, exhaust, turbo, supercharger, intake, oil pan |
| Drive | $40 to $450 | Brakes, suspension, steering, axles, differentials, shafts, hubs, gearbox, clutch |
| Body | $20 to $500 | Everything else |
| Everything | Sum of the rows, minus 12% when more than one kind is damaged | The whole car |
| Tuning | Opens the tuning garage | Not in a chase |
| Respray | $250 | Only in a garage that does both |
| Your cars | Opens your cars | Career only, not in a chase |

- Price of Engine, Drive and Body: lowest price + (highest price - lowest price) × damage share, rounded to $5.
- Damage under 2% costs nothing and is not offered.
- Body damage comes from the game's damage number: below 300 is whole, 45,000 is a wreck.
- A repair fixes only its own kind. The other damage stays on the car.
- The first row picked is Everything if you can pay for it, else the first row you can pay for. A whole car starts on Tuning.
- Repairs also work during a chase. They do not end it.

| Words in the menu | Damage |
|---|---|
| Light damage | Up to 25% |
| Damaged | More than 25% |
| Bad | More than 60% |
| Dead | Engine, 90% or more |
| "2 flat, 1 lost" | Tyres and wheels |
| Like new | Row Everything |

| Text while driving | When |
|---|---|
| Wheel lost | A wheel came off |
| Tyre burst | A tyre went flat |
| Engine dead | The engine does not work any more |

#### Respray

- $250. Tap T for the colour, hold T to buy.
- The 12 colours: Midnight blue, Racing red, Sunset orange, Taxi yellow, Forest green, Mint, Ice blue, Purple, Pearl white, Silver, Gun metal, Black. After them comes "surprise me", a random colour the car does not have.

| Situation | What the respray does |
|---|---|
| Chase, nobody saw you for the last 3 s | The chase ends as an escape, with the full money. "They have lost you" |
| Chase, somebody saw you | New colour only. "They saw you drive in" |
| No chase, the police look for the car | "Nobody looks for this car now" |
| Career, the car has heat | The car heat goes down, also when they saw you drive in |

#### Mechanic

- Phone, "Call the mechanic". Price: $150 plus the price of Everything. Career: at most what you have.
- The car is put at the nearest repair garage, whole.
- Not in a chase, not without a car, not on a map without a garage.
- It ends a running job: "The job is off. The mechanic took the car".

Code: `ge/extensions/beamforspeed/lib/garage.lua` (M.price, M.menu, M.first, M.shakesOff, M.COLORS, M.FROM, M.UPTO, M.TOGETHER, M.SPRAY, M.UNSEEN), `ge/extensions/beamforspeed/main.lua` (driveIn, work, updateVisit, M.PICKUP), `ge/extensions/beamforspeed/world.lua` (find, repair, tow, paint, draw), `vehicle/extensions/beamforspeed/mend.lua`, `vehicle/extensions/beamforspeed/kinds.lua`

### Exchanging insurance after a crash

Drive back to the driver you hit, stop within 25 m and hold T for 0.7 s. You pay, and nobody calls the police. Prices and chances are in [When you hit somebody](#when-you-hit-somebody).

### Taking and changing cars

- Arcade: switch into a traffic car with the game's own keys.
- A borrowed car you leave behind is removed when it is 380 m away, or 130 m away and out of sight. Not during a chase.
- A change of car ends the running reward chain. The result page counts it as "Cars changed".
- A new car starts with a full tank and gets its own nitrous help within 2 s. The nitrous bar is not refilled.
- On foot the city goes on, but powers, nitrous and garages do not work.
- Freeplay: "Another car" on the phone or "Change car" in the pause menu opens the game's vehicle selector.
- Career: your own cars are swapped in the garage, behind the black screen.

Code: `ge/extensions/beamforspeed/life.lua` (leftCars), `ge/extensions/beamforspeed/main.lua` (changeCar, swapCar), `ge/extensions/beamforspeed/career.lua` (M.changeCar)

### Hideouts

Places where the police give up faster. They only exist in a chase while the police have lost you.

| Value | Number |
|---|---|
| They look for you, or nobody saw you for | 3 s |
| Then the first one appears after | 4 s more |
| How many | 2 to 4 |
| Size | 28 m radius, 12 m up or down |
| Distance from you | 250 to 1,300 m |
| Distance from the place they last saw you | 350 m or more |
| Distance from every police car when it appears | 220 m or more |
| Distance between two hideouts | 350 m or more |
| Giving up while you are inside | 2.5 times faster |

- Inside, no police car comes by just by chance.
- They disappear at once when the police see you again or the chase ends.
- Good places: dead ends (3 points), rough roads (2 points), narrow roads (1 point). A place needs 2 points. Trees or a roof above give up to 4 more. A random part of up to 3 changes the choice each time.
- Never beside a road with a limit above 72 km/h, and never where no road leads.
- On the map: light blue circles. On the ring around the screen they always show, the nearest one brightest.
- Inside, the panel at the top says "LAYING LOW" and shows the time left. A thin light blue circle surrounds the screen.

`lib/hidingplace.lua` is something else: it finds the places where an unmarked police car hides with a speed gun.

Code: `ge/extensions/beamforspeed/lib/hideouts.lua` (M.score, M.update, FACTOR, RADIUS, WAIT), `ge/extensions/beamforspeed/life.lua` (hideAway), `ge/extensions/policecommand/boxTest.lua` (M.hideout)

### Driving rewards

Small money for good driving, dollars in Career and points in Freeplay. They run all the time: free driving, jobs, races and chases. Not in a garage and not after you are caught.

#### All rewards

Amounts are before the multiplier.

| Text | Condition | Amount |
|---|---|---|
| AIR TIME | 0.6 s or more in the air, take-off at 29 km/h or more, 8 m or more | 6 + 15 per second above 0.6 s. Most 55 |
| LONG JUMP | The same jump, 30 m or more | 6 + 0.3 per metre above 30 m. Most 40. Paid on top of AIR TIME |
| DRIFT | Slide angle 15 to 100 degrees, 32 km/h or more, 1 s and 15 m or more | 4 + points for length and angle. Most 70. Half when mostly off the road |
| LINKED DRIFT | A drift that changes sides (0.4 s on the new side) | DRIFT + 3 per change, 4 changes count. Same most of 70 |
| NEAR MISS | Gap under 1 m, you 43 km/h or more, closing speed 43 km/h or more | 5 to 10 for the gap, up to 7 for the speed |
| CLOSE CALL | Chasing police car, gap under 1.2 m, you 36 km/h or more, closing speed 29 km/h or more | 9 to 16.2 for the gap, up to 8 for the speed |
| THREADED | Between two cars, both gaps under 1.5 m, within 0.7 s, 43 km/h or more | 17 + up to 8 for the speed |
| TRAFFIC WEAVE | Overtake 5 different cars within 12 s at 79 km/h or more | 16 |
| HIGH SPEED | 200 km/h or more for 4 s | Per second, see below. Paid every 20 s and at the end |
| WRONG SIDE | 60 km/h or more on the wrong side for 4 s | Grows from 1.1 per second, most 50. Only 35% of it when you met nobody. Plus 3 per car met, most 16 |
| CLEAN RUN | Every 2 km without touching anything, at 79 km/h or more | 12, 15, 18, 21, then 24 each time. 30% of it when you are less than 500 m from the last point |
| HANDBRAKE TURN | Turn of 75 degrees or more | 9 |
| HANDBRAKE 180 | Turn of 150 degrees or more | 15 |
| FULL TURN | Turn of 330 degrees or more | 22 |
| J-TURN | Reverse for 0.5 s at 25 km/h or more, then turn 135 degrees or more | 18 |
| SLIPSTREAM | 2 to 18 m behind a car faster than 97 km/h, you 119 km/h or more, 3 s | Grows from 1.4 per second. Most 18 |
| TWO WHEELS | Exactly two wheels on the ground, 36 km/h or more, 1.5 s | 6 per second minus 1. Most 32 |

| HIGH SPEED from | Per second at the start |
|---|---|
| 200 km/h | 0.7 |
| 230 km/h | 1.0 |
| 260 km/h | 1.4 |
| 300 km/h | 2.0 |
| 350 km/h | 2.6 |

- "Grows": a second is worth twice as much after 15 s and three times after 30 s, never more. This is for HIGH SPEED, WRONG SIDE and SLIPSTREAM.
- A jump is paid 1.2 s after landing, when the car still drives 18 km/h or more, drives straight and took 800 damage or less.
- Turns need 36 km/h or more at the start and must be finished within 6.5 s and 50 m, driving straight at 25 km/h or more.
- Circles on one spot count only up to 2.5 times the distance from the start of the drift.
- A drift ends 0.8 s after the last slide. Spinning out for 0.4 s loses it.
- CLEAN RUN starts again after a touch or 4 s below 79 km/h. With imperial units the step is 1.5 miles.
- The same civilian car pays NEAR MISS or THREADED again after 120 s, the same chasing police car pays CLOSE CALL again after 45 s.

#### Chain and multiplier

| Event | Multiplier |
|---|---|
| Chain starts | ×1 |
| Another kind of reward joins | +0.25 |
| Every further NEAR MISS, CLOSE CALL or THREADED | +0.25 |
| Something is running (speed, wrong side, drift, two wheels, slipstream, air) | +0.02 per second for each |
| Highest | ×5 |
| Nothing for 6 s | Chain over, back to ×1 |

#### Limits

| Rule | Freeplay | Career |
|---|---|---|
| Most for one entry | 1,000 points | $120 |
| Same trick within 120 m and 240 s | ×0.55 for each earlier one | The same |
| One kind paid more than $40 in the last minutes | No effect | Falls, down to 5% at about $80 |
| Everything together more than $90 | No effect | Falls, down to 5% at about $230 |
| Less than 2 | Not paid | Not paid |

The Career counters fade over about 4 minutes.

#### Losing it

| Event | What is lost |
|---|---|
| Crash: more than 800 damage within half a second | Everything unpaid and the chain. 1 s break |
| Change of car | Everything unpaid and the chain |
| Reset, teleport, tuning garage | Everything unpaid. 1.5 s break. The chain can go on |

Code: `ge/extensions/beamforspeed/lib/rewards.lua` (M.update, done, pay, factorOf, chain, M.SPEEDS, M.MOST, M.MOST_FREE, M.STEP, M.CREEP, M.TOP), `ge/extensions/beamforspeed/life.lua` (tricks)

### Radar detector and speed gun

Every car has the detector. It costs nothing and cannot be switched off. It is silent in a chase, while police are on their way, and in the garage.

#### Patrol cars

- It answers to a patrol within 300 m that can see you and has a reason to care about you.
- It starts after 0.3 s and stops 1 s after the reason is gone.
- Beeps come every 1.0 s far away and speed up the closer you get, to every 0.24 s close by.
- There is no panel. The sign of the patrol on the ring around the screen flashes red and blue.

#### Speed gun

The rules are in [Heat, speed gun](#speed-gun). This is what you see and hear:

- Sound: the same beep, quicker the closer you get.
- Panel at the top: LASER, 18 lights, your speed and the limit.
  - From the moment a marked speed gun car can see you: "Speed gun ahead. Slow down". Calm, without blinking, when you are not too fast.
  - While it measures you: red, with the seconds left, "Speed gun. Slow down" or "Unmarked car. Slow down".
  - Afterwards it stays 2.5 s with the result: "Slow enough. You can go" or "Out of its sight".
- The hidden car is not on the map until it measures.

There is one sound for both, `detector_laser`. Only the speed gun has a panel.

### Switches of the car

They stand right of the map. [ picks, ] changes. Only what the car really has is shown, four at a time.

| Switch | States | What it is |
|---|---|---|
| ESC | On, Off, or the car's own steps such as Sport | Stability control |
| ABS | On, Off | Anti-lock brakes |
| DRIVE | 2WD, 4WD, 4 Low | Four wheel drive |
| RANGE | High, Low | Low range gearbox |
| DIFF F, DIFF C, DIFF R | Open, Locked, LSD, Viscous, Vector, Active | Front, centre and rear differential. Just DIFF when there is one |
| HUBS | On, Off | Wheel hubs |
| LAUNCH | On, Off | Launch control |
| MODE | The car's own names | Drive modes |

- Light blue: something special is on. Yellow: a help is off. White: normal.
- The switches use the same functions as the game's own buttons.
- The car is looked at every 0.2 s, so a change made in the game's menu shows too.

Code: `vehicle/extensions/beamforspeed/controls.lua` (look, modes, devices, brakes, launch), `ge/extensions/beamforspeed/cockpit.lua` (M.next, M.use, M.fields)

### Phone

- O opens and closes it. The game goes on.
- Tap T (under 0.22 s): next row. Hold T for 0.57 s in all: take the row.
- It closes after 12 s without a key, and after most choices.
- Rows that cannot be used are grey and say why. Distances are renewed every 0.5 s.

| Row | Note on the row | What it does | Greyed out when |
|---|---|---|---|
| Call the mechanic | Price | See Mechanic | No car, no garage on the map, chase |
| Way to a garage | Distance | Directions to the nearest repair garage | None on this map |
| Way to a gas station | Distance | Directions to the nearest pump that fits | None on this map |
| Find a racer | Distance | Directions to the nearest racer within 2,500 m, renewed every 4 s. Ends at 60 m: "There they are. Drive beside them and tap the action key" | Chase, nobody around |
| Start a chase | Pick the heat | Freeplay only. Opens the page Police | Chase |
| Another car | Any car you have | Freeplay, not in Realistic. Opens the vehicle selector | Chase |
| Call the crew | State of the crew | Opens the page Crew | |
| Rivals | State of the rivals | Career. Opens the page with the rivals | Chase |
| Map | | Opens the big map | |
| Put it away | | Closes the phone | |

A running job owns the directions, so the two "Way to" rows do nothing then.

| Page Police | Note |
|---|---|
| Heat 3 | Roadblocks |
| Heat 5 | Spike strips |
| Heat 7 | Up to 10 cars |
| Heat 10 | Everything they have |
| Back | |

The page Crew has one row for each crew member, "Choose the crew" (not in a chase) and "Back".

Code: `ge/extensions/beamforspeed/phone.lua` (first, police, crew, HOLD, TAP, AWAY), `ge/extensions/beamforspeed/main.lua` (M.phoneWorks)

### Pages with cards

`deck.lua` shows full pages made of cards: your cars, the car shop, the crew, the rivals.

- The game is paused while a page is open.
- Escape goes back one page or closes it.
- The same row of cards is used for the first car on the title screen.

Code: `ge/extensions/beamforspeed/deck.lua`, `modules/apps/BeamForSpeedDeck/deck.js` in ui/, `ge/extensions/beamforspeed/main.lua` (M.deckPages)

### The driving display

Two layers work together. `PoliceChaseHud` draws the instruments, the map and everything about the police. `BeamForSpeedHud` draws money, texts for the action key, garage, phone, races and rewards. The display is hidden while a menu is open. It uses km/h or mph as set in the game.

#### Where things are

| Place | What stands there |
|---|---|
| Bottom right | Speedometer |
| Bottom left | Map |
| Right of the map | Switches of the car. In a chase the helicopter, roadblock and distance panel above them |
| Left of the speedometer | Powers |
| Bottom middle | Directions, or the warning radar in a chase |
| Above the speedometer | Reasons why the heat went up, offences nobody saw |
| Top middle | Heat, chase bar, directions picker, detector, police stop, events, alerts |
| Top left | Police radio as text, small police stop panel |
| Top right | Money or points, car heat, race and job cards, paid rewards |
| Middle | Action text, pump panel, reward chain, countdown, result page |
| Left | Garage menu |
| Edge of the screen | Ring of marks |

#### Speedometer

| Part | What it shows |
|---|---|
| Outer ring | Revs. Without revs (electric): speed up to 320 km/h or 200 mph |
| Needle colour | Orange normal, yellow from 93% of the red line, red and flashing from 98.5%, light blue with nitrous |
| Middle | Gear |
| Below | Speed over the ground, not wheel speed |
| Bottom left arc | Nitrous, and the word DRIFT, ONCOMING, NEAR MISS or OFF |
| Bottom right arc | Fuel. Yellow when low, flashing red below 5% |

| Lamp, left to right | Lights when | Colour |
|---|---|---|
| Door | A door or flap is open | Yellow |
| Handbrake | On | Red |
| Brakes | Brakes overheated | Red |
| ABS | ABS works | Yellow |
| Traction control | It works | Yellow |
| Engine | Engine damage. Red: engine dead | Yellow, red |
| Oil | Hotter than 145 °C, or oil lost | Red |
| Coolant | Hotter than 118 °C, or overheated | Red |
| Battery | Ignition on, engine not running | Red |
| Lights | Low beam, high beam | Green, light blue |

The indicators are green arrows beside the unit. There is no picture of the car's damage. The three texts for tyre, wheel and engine and the garage menu tell it.

#### Map

- Round, turns with the car, N on the rim. A light cone shows where the camera looks.
- Range: 120 to 270 m by speed. Search: at least 185 m. With a search area or a hideout: 240 to 300 m.

| Mark | Meaning |
|---|---|
| White arrow | You |
| Red arrow with police lights | Police car in the chase. Flashing: it strikes |
| Red car with a broad front and a light beam | Rammer |
| Grey cross | Police car out of the chase |
| Red bar, zigzag, or both | Roadblock, spike strip, both |
| Red disc with a car | Interceptor that waits |
| Helicopter | White. Yellow with a light beam when it sees you |
| Red cones | What each police car sees while they search |
| Red dashed circle, "Last seen" | The area they search |
| Light blue circle | Hideout |
| Police lights with a circle | Patrol car. The circle is how far it notices things. Yellow or red with "!" when it may come for you |
| White signs | Gas, repair, paint shop, job, race, event |
| Orange signs | Where you are going |
| Red signs of the crew | Roadblocks and spike strips seen by the lookout |

Police cars just outside the map stand as arrows on its rim. Hideouts outside the map have their distance beside the rim.

#### Ring of marks

Marks stand near the edge of the screen in the direction they come from. Up is ahead.

| Mark | Shows from |
|---|---|
| Gas, garages, jobs | 300 m, clear from 100 m |
| Patrol cars | 250 m |
| Police cars in a chase | 150 m. Red triangles, bigger is closer. Dots: more cars in the same direction |
| Your target, races, job goal, nearest hideout | Any distance |
| Patrol that may come for you | Bigger, yellow. Red when it sees you |

At most 8 places are sent, the nearest within 1,500 m. Targets always stay in.

| Danger on the ring | Word | Shows from |
|---|---|---|
| EMP car | EMP | It lines up behind you, 12 m |
| Grappler car | Grappler | It aims |
| Spike strip | Spikes | 8 s before |
| Roadblock | Roadblock | 7 s before |
| Interceptor | Interceptor | 6 s before |
| Car from a side road | Side road | 4 s before, once it moves |
| Car that wants to push | Ram | 9 m |
| Car that cuts in | Cut off | It moves in front of you |

Yellow: it can happen. Red: it is on its way.

#### Chase panels

| Panel | What it shows |
|---|---|
| Heat | Number 1 to 10 and ten steps. White 1 to 3, yellow 4 to 7, red 8 to 10. State in words, number of police units |
| Chase bar | Left: Busted. Right: Escape |
| Chase bar in a search | Left side becomes an eye: "Hidden", "Watched" or the name of the unit that looks at you |
| Helicopter, roadblock, distance | Helicopter lit when it is there, sign of the next roadblock, distance to the nearest police car. Red under 25 m |
| Warning radar | Police cars within 45 m beside and behind you, from where the hit comes, its name, distance and closing speed |
| Radio | Who speaks and the text |
| Reasons for heat | "+points" and the reason, 5.2 s |

| State | When |
|---|---|
| TRAFFIC STOP | They want you to pull over |
| PULL OVER | Heat 1 or 2 |
| PURSUIT | They chase you |
| LOSING THEM | Nobody has seen you for 1.8 s |
| SEARCHING | They look for you |
| COOLDOWN | They are about to give up |
| LAYING LOW | You are in a hideout |
| SPOTTED | Somebody told them where you are |
| GET MOVING | You are about to be arrested |
| BUSTED | Arrested |
| YOU GOT AWAY | Escaped |

| Word on the warning radar | Second line |
|---|---|
| PIT LEFT, PIT RIGHT | Distance and closing speed |
| RAM, SIDE HIT, HEAD-ON, CLOSING FAST | Distance and closing speed |
| GRAPPLER | Swerve |
| NET ON WHEEL | What to do now, which wheel, how much the strap still holds |
| EMP | Keep away |
| NO POWER | Seconds until the power is back |
| POWER IS BACK | 1.3 s |

An EMP hit makes the whole display flicker and tear until the power is back. The bottom of the screen glows red when a hit is happening.

#### Police stop

- "PULL OVER", then "WAIT FOR THE OFFICER". With the fine, the offences and a bar.
- It stands in the middle first. When you drive on for 2.5 s it moves to the left edge and gets small. It gets brighter when you slow down.

#### Alerts

One line at a time at the top, for 2 to 5.2 s. At most three wait. Dangers go first. Old ones are dropped after 7 s.

| Alert | Colour |
|---|---|
| RAMMER AHEAD, SPIKES AHEAD, ROADBLOCK AHEAD, ROAD CLOSED AHEAD, INTERCEPTOR AHEAD, FROM THE LEFT, FROM THE RIGHT | Red |
| THEY LOST YOU | Green |
| THEY SEE YOU | Red |
| Offence with "Police saw it" | Red |
| Offence with "Somebody called it in" | Yellow |
| Texts of garages, jobs, fuel, powers | Green, red or light blue |

An offence nobody saw stands only as a dim line above the speedometer. Road events have their own quiet line, for 5 to 10.5 s.

#### Money, tasks and rewards

| Part | When |
|---|---|
| Money or points | Always. The change stands below it for 3 s: gains above $9, losses above $40 |
| Car heat | Career, when the car has any |
| Race card | Place, gap, progress, prize, key to quit |
| Job card | Goal, distance, clock. Red in the last 20 s |
| Paid rewards | The last 3, 4.5 s each |
| Reward chain | Multiplier, up to 4 entries, a line that runs out |
| Running reward | What it would pay now |
| Action text | What T does here. Fills up while you hold |
| Pump panel | Litres or kWh, cost, tank |
| Racer panel | Beside the racer's car |
| Countdown | 2, 1, GO before a race |

The racer panel compares his car with yours: power, 0 to 100 km/h, top speed, weight. It comes when you are within 60 m, drive the same way and nearly as fast (32 km/h difference) for 0.25 s. It goes at 75 m, or after 0.8 s with more than 48 km/h difference.

#### Speed effects

From 130 km/h the edges get darker and streaks run outwards, strongest at 320 km/h. With nitrous they turn blue. The middle of the screen stays clear.

#### End of a chase

1. BUSTED or YOU GOT AWAY fills the screen: chase time, highest heat, police cars wrecked. T skips it.
2. The result page follows 5.6 s after an arrest, 3.8 s after an escape. After a ticket or a race it comes at once.
3. It stays 14 s. T closes it. A new chase closes it too. Its time stops while a menu is open.

| Page | Big numbers |
|---|---|
| Escaped | Time, top speed, police cars disabled, damage to police |
| Busted | Time, top speed, highest heat, police cars disabled |
| Fined | Top speed, number of offences, time. The offences stand as a sentence |
| Race | Time, your top speed, his top speed |

The money stands above them. The small lines below can show:

| Group | Entries |
|---|---|
| Driving | Time, distance, top speed, average speed |
| Laws broken | Speeding, red lights, wrong side, reckless driving, street racing, did not stop, cars hit, hit and run, police cars hit, damaged property, stolen cars, robbery, revving at police, known car, fines due |
| Police | Highest heat, police cars met, police cars disabled, damage to police, roadblocks passed, spikes dodged, spikes hit, PITs survived, grapplers torn off, powers used, helicopters shaken off, cars changed |
| Traffic | Damage to traffic, drivers hit, other damage |
| Style | Near misses, longest drift, longest jump, longest air time, money from driving |

At most 4 lines with 5 entries. Values that beat your record are marked "New record".

Code: `modules/apps/PoliceChaseHud/hud.js` in ui/ (drawDial, drawMap, drawHeat, drawChase, drawCircle, drawRadar, drawDetector, drawStop, drawAlert, drawCard), `modules/apps/BeamForSpeedHud/hud.js`, `modules/apps/BeamForSpeedHud/result.js` (sort, MAIN), `modules/apps/BeamForSpeedStyle/style.js`, `ge/extensions/policecommand/lib/hudFeed.lua`, `ge/extensions/policecommand/lib/warnings.lua` (SOON), `ge/extensions/beamforspeed/lib/chasestats.lua` (M.result), `ge/extensions/beamforspeed/carcard.lua` (M.COMES, M.GOES)

### Pause menu, options and windows

#### Pause menu

The mod has its own tab, "Beam for Speed".

| Card | What is on it |
|---|---|
| Beam for Speed | Mode, map, time played, highest heat, money or points, rules |
| Buttons, Freeplay | Change car, Change rules, Back to the main menu |
| Buttons, Career | Save and go to the main menu |
| Keys | The keys as you have set them |
| Options | Debug |

The Options card is there without a running game too.

#### Debug

"Debug: show the Police Command window and its menu entry". Off: nothing of the police test window can be seen. The choice is kept for all games.

#### Small window (K)

| Entry | What it does |
|---|---|
| Start | Starts the mode on the loaded map with the career save |
| Points or Money, results | Numbers only |
| Minutes with a full tank | 10 to 60 |
| Jobs | Done, failed, earned |
| Give up the job | Ends the running job |
| Civilian traffic | On or off |
| Many cars, also far away | Copies of cars in the distance, on or off |
| Start a police chase | Heat 3 |
| Start a traffic stop | Heat 1 |
| Show what the AI thinks | The road view, on or off |
| Leave Beam for Speed | Back to the title screen, or just off when it was started here |

Code: `ge/extensions/beamforspeed/career.lua` (pausePage, M.getRun, M.setDebug, M.leave), `ge/extensions/beamforspeed/main.lua` (drawWindow), `ui-vue/mods/beamforspeedmenu/PauseCard.vue`, `KeysCard.vue` and `OptionsCard.vue` in ui/

### Sounds

The mod has no music. The files lie in `art/sound/`. A missing file is silent and causes no error. The public repository leaves some sounds out because of their licences, see CREDITS.md.

| Sound | When |
|---|---|
| `directions` | A tap picks the next directions |
| `refuel_start`, `refuel_loop`, `refuel_end` | Pump begins, runs, ends |
| `money` | A job is paid, a car is bought or sold |
| `part` | A part is fitted, a card is used |
| `cash` | Each bag of money in a robbery |
| `event_new` | A road event is offered |
| `heat_up` | The heat rises in a chase |
| `escaped`, `busted` | The chase ends |
| `nitro_...` | See Nitrous |
| `detector_...` | See Radar detector |
| `power_...` | See The four powers |
| `side` | A car is about to come out of a side road |
| `spikes` | Spike strip ahead |
| `emp_1` to `emp_6` | An EMP car charges, higher the closer it is |
| `emp_hit` | The EMP hit you |
| `grapple`, `grapple_throw` | The grappler aims, then throws |
| `net_on`, `net_off` | The net is on the wheel, or off again |

- Roadblocks, interceptors, pushes and cars that cut in have words but no sound.
- The police radio voices lie in `art/sound/policecommand`. The jammer silences them.
- Buying, the phone and the menus use sounds of the game.

In the sound folders but not used by the code: `count_tick`, `count_go`, `laser_blip`, `patrol_blip`, `cash_1` to `cash_8`, `block`.

Code: `ge/extensions/beamforspeed/main.lua` (ear, sound), `ge/extensions/beamforspeed/powers.lua` (sound), `ge/extensions/policecommand/lib/warnings.lua` (Warnings:update), `ge/extensions/policecommand/boxTest.lua` (hud.play, M.playWarning), `vehicle/extensions/beamforspeed/car.lua`

### Cameras

- The mod has no camera of its own to choose. All cameras of the game work.
- The only change is the wider view and the slight shake with nitrous.

Code: `ge/extensions/core/cameraModes/beamforspeed.lua`

## Street races

One opponent, rolling start, public roads, traffic and police stay active. Works in Freeplay and Career. A lost race against an ordinary racer costs nothing.

| Difference by mode | Freeplay | Career |
|---|---|---|
| Prize | Points | Money |
| Won races | Count for nothing else | Every won race counts toward unlocking the ten named rivals |
| Named rivals | Not available | Available from the phone |

Arcade and Realistic have the same race rules. Realistic blocks the game's reset and teleport keys. In Arcade a reset during a race loses it.

### The racers in the traffic

| Item | Value |
|---|---|
| Drivers on the map | 12 per km of road, 24 to 1000 in all |
| Racers | Every 14th driver |
| Reckless ones | 45% of the racers. The rest are calm |
| Racer car models loaded at once | 4 |
| Complete cars among them | Up to 4, by free memory: 2.4 GB for the first, 0.45 GB more for each further one |
| Small sport cars | Fill the places that are not complete cars |
| Same car twice near you | Never |

- You meet one regularly. When none was within 140 m for 25 to 55 s, one starts 330 to 700 m ahead of you, behind a house or a hill, on the road towards you. If you turn off, another one is sent. Not in a chase and not in a race.
- When a racer comes near you, the model that has not been used for the longest time is chosen. The final car name is known when the car is near.
- Every second complete car is picked between 0.7 and 1.6 times your hp per tonne, when your car's strength is known at loading. The others are random.
- Small sport cars get bright paint. Complete cars keep their own livery.
- Racers do not pull over for you or for sirens, and do not call the police.

#### Small sport cars

| Car (configuration) | hp per tonne |
|---|---|
| bx_sport_coupe | 200 |
| bx_sport_hatch | 195 |
| vivace_wide | 260 |
| vivace_sport | 220 |
| etkc_kc6 | 250 |
| sunburst2_sedan_wide | 290 |
| sunburst2_wagon_wide | 280 |
| sunburst2_sedan_aero | 230 |
| pessima_tuner | 240 |
| ardente_sport | 210 |
| bastion_sport | 260 |
| midsize_sport | 180 |
| etk800_high_wagon | 230 |
| etki_facelift | 200 |

#### Complete cars

| Folder | Configurations (hp per tonne) |
|---|---|
| sunburst2 | street_tuned (296), trackday_M (290), track_attack (470), rally_pro_asphalt (233) |
| midsize | race (285), custom (285) |
| bastion | street_tuned (331), hotlap (303) |
| etkc | race_DCT (294), kc6x_trackday_A (287), kc4_street_tuned_M (266), rennspecht_kr_A (378), kc8x_ttsport_plus_DCT (358) |
| fullsize | track (237) |
| sbr | custom (361), track (332), hillclimb (542) |
| etk800 | 846_ttSport_custom_DCT (437), rennspecht_8r_A (289) |
| etki | cool (338) |
| bx | track_M (332), runner_M (388) |
| vivace | ardente_tuned (317), hillclimb_SQ (472), race_SQ (251), asphalt_SQ (271), ardente_track (235), trackday_M (249) |
| covet | race (310), turbo_race (431), custom (281) |
| bolide | notte (403), race (577), topspeed (643) |
| scintilla | race (571), gts_corse (474), gtx (419), custom (593) |
| pessima | custom2 (333), hillclimb (388), race (241) |
| moonhawk | race (251) |
| bluebuck | track (251) |
| barstow | custom (286) |
| nine | nine_hotbeams (401) |
| wendover | hillclimb (374) |

The first complete car is always one from sunburst2, midsize, bastion, etkc or fullsize, because the police use the same models and their textures are already loaded.

#### The two temperaments

| | Calm | Reckless |
|---|---|---|
| Speed in normal traffic | 0.95 to 1.12 times the limit | 1.4 to 1.9 times the limit, overtakes |
| Asks you for a race | Never | Yes, see below |
| Engine against yours in a race | 95% to 105% | 105% to 115% |
| Prize | x1 | x1.1 |
| Heavy police | Gives up at heat 4 and higher, after 8 s in all | Never gives up |
| Driving | See "Driver styles" | See "Driver styles" |

#### How strong his car is in a race

- `strength = max(his own, min(yours x factor, his own x 2.8))` in hp per tonne. The factor is chosen once per racer, so the card stays the same.
- An ordinary racer is never made weaker. A 640 hp per tonne car stays that strong against a slow player.
- Unknown strength counts as 190 hp per tonne.

Code: `ge/extensions/beamforspeed/traffic.lua` (RACERS, FULL, chooseModels, populate, M.pickRacer, M.racer), `ge/extensions/beamforspeed/lib/trafficcrowd.lua` (M.RACERS, M.WILD), `ge/extensions/beamforspeed/races.lua` (matched, force, EVEN, MOST, SCARED)

### Finding a racer

- Drive around, or use the phone (O), row "Find a racer". It shows the distance to the nearest racer and leads you there.
- The phone sees racers up to 2500 m away. The place is updated every 4 s.
- Within 60 m the directions stop with "There they are. Drive beside them and tap the action key".
- The row is off during a chase and when nobody is around.

Code: `ge/extensions/beamforspeed/phone.lua` (first, AGAIN), `ge/extensions/beamforspeed/extras.lua` (M.racer), `ge/extensions/beamforspeed/traffic.lua` (M.watchRacers, M.MEET)

### The card above the car

#### When it is there

| Rule | Comes | Goes |
|---|---|---|
| Distance between the cars | 60 m or less | More than 75 m: at once |
| Speed difference | 32 km/h or less | More than 48 km/h for 0.8 s |
| Direction | About the same way as you | Other way for 0.8 s |
| Must hold for | 0.25 s | See above |

- He must also be somebody you can ask, see "Asking for a race".
- It is there while you are near, while he asks you, and while the race is being prepared. It is gone when the countdown phase starts.
- It is hidden during a police chase and while the phone menu covers it.

#### How it looks

- A straight, half transparent panel directly above the roof of the car, without a line. It gets smaller with the distance. If he is out of the picture it waits at the left or right edge with an arrow.
- It is fully visible up to 18 m and fades to 60% at 45 m.

#### What is on it

| Part | Content |
|---|---|
| Title | Name of his car (his name for a career rival) |
| Under it | "Calm", "Reckless" or "Wants to race" |
| Verdict | "faster than you", "slower than you" or "a match for you" (within 5%) |
| Bar | HIM against YOU. The verdict and bar use half 0 to 100 time and half top speed |
| Numbers | Power, 0 to 100 km/h, top speed, weight, for him and for you. The better one is bright. Imperial units: 0 to 60, mph, lb |
| Left key | "Race him" (T), "Accept" (T) when he asks, "He is in" after a yes |
| Right key | The race picker (U) |

The numbers are calculated from hp per tonne and weight with the same formula for both cars. They are not measured. His number already includes the engine he gets for the race. Unknown weight counts as 1400 kg.

#### The race picker

- U goes through: Any race, SPRINT, LONG RUN, CATCH HIM, TAKE THE LEAD, LOSE HIM, STAY ON HIM, TOP SPEED, and back to Any race.
- It works while you are near a racer, while one asks you, and right after a race. Elsewhere U picks the next power.
- The choice stays for the next racers too.
- If the road does not fit the choice, he races something else and you see "Not enough road for ... here. ... instead" or "No straight for TOP SPEED here. ... instead".

If the card cannot be shown, a line at the bottom says the same: "T, horn or headlights: race him".

Code: `ge/extensions/beamforspeed/carcard.lua` (M.COMES, M.GOES, M.stats, M.place), `ge/extensions/beamforspeed/races.lua` (M.draw, M.nextKind), `ui/modules/apps/BeamForSpeedHud/hud.js` (Rival)

### Asking for a race

#### Where you must be

| Rule | Value |
|---|---|
| He is in front of you | Up to 70 m |
| He is behind you | Up to 45 m |
| To the side | Up to 14 m, plus 0.35 m for every metre in front or behind |
| Direction | About the same as yours. Within 14 m almost any direction but oncoming |
| Height | Less than 6 m difference |

The nearest racer counts. The one you are already near is kept unless another is 12 m nearer.

#### Ways to ask

| Way | Note |
|---|---|
| Tap the action key (T) | Only when T has nothing else to do there, for example no pump or garage. It closes a result page first |
| Horn | Works at once |
| Headlights | Any change of the light switch |

Driving close, pushing or driving fast near him does not ask.

#### When it does not work

Racers have no mood: they never say no by chance. These are all the reasons:

| Message | Reason |
|---|---|
| "Finish what you are doing first" | You are in a job, a garage or an event |
| "Not with the police behind you" | A chase is on |
| "He cannot race right now" | His own car cannot be made real. After 3 s of trying he is not offered for 30 s |
| "No road for a race here" | No good road within 8 s: less than 700 m of road ahead, or no race fits |

After a race you can ask anybody again after 1 s. In the 5 s after a race, T, horn or headlights ask the same racer again at once.

#### Racers who ask you

1. Only reckless ones. He must be beside or behind you, you above 58 km/h, he not more than 7 km/h slower than you.
2. The chance is 50%, decided once per racer.
3. At least 700 m of road must lie ahead.
4. He flashes his headlights 3 times, then twice every 2.5 s. He stays about 9 m behind you for 6 s, then about 6 m in front.
5. You have 10 s: T, horn or headlights accept. U still changes the race.
6. He leaves without a message if you do not answer, get 150 m away, drop below 14 km/h, or a chase starts.

Code: `ge/extensions/beamforspeed/races.lua` (nearRacer, watch, begin, DARE, DARES), `ge/extensions/beamforspeed/lib/raceRules.lua` (M.NEAR)

### From yes to the start

| Phase | What happens | Time |
|---|---|---|
| Plan | He looks over up to 8.5 km of road, picks race and route, and his car is taken from the traffic. "He is in. Stay near him" | As short as the search takes. At most 8 s to find a road, 16 s until his car is there |
| Get ready | He flashes and honks. He drives at your speed, about 8 m behind you if you are in front, 11 m in front if he is | 2.4 s (CATCH HIM: 8 s) |
| Honks | Two short honks, 2 and 1 on the screen | 1.0 s and 0.5 s before the start |
| Start | One long honk (0.6 s) and GO. Rolling start, no stop | 0 |

- The start waits while you are more than 70 m apart, up to 8 s (45 s for a career rival), or while you stand. After the first honk nothing holds it.
- CATCH HIM does not wait. He drives off at race speed. If he is less than 70 m ahead at the start, the race becomes a SPRINT: "You did not wait. First at the finish wins".

#### What calls it off before the start

It costs nothing.

| Reason | Ordinary racer | Career rival | Message |
|---|---|---|---|
| More than 300 m apart (450 m in CATCH HIM) | 3 s | 60 s | "You left him behind. No race" |
| You are slower than 7 km/h | 6 s | 75 s | "You stopped. No race" |
| Hold T | 0.9 s | 0.9 s | "Race called off" |
| Another car | At once | At once | "Another car, no race" |
| On foot | At once | At once | "No race on foot" |
| Caught by the police | At once | At once | "No race, the police have you" |
| His car disappears | 1 s | 1 s | "He is gone" |

Code: `ge/extensions/beamforspeed/races.lua` (run, go, drop, ROADS, TAKES, TOGETHER, HOLD, DROPPED, STANDS), `ge/extensions/beamforspeed/lib/raceRules.lua` (M.COUNT, M.BEAT)

### All race kinds

"Base prize" is for equal cars, no traffic, a calm racer.

| Race | Goal | Road and time limit | You win | You lose | Base prize |
|---|---|---|---|---|---|
| SPRINT | Be first at the finish | About 1.4 to 4 km. Limit: metres / 14 + 25 s | Your front bumper is over the line first | He is first, or time is up | $120 + $130 per km ($300 to $640) |
| LONG RUN | All checkpoints, then the finish | About 4.5 to 8 km, 3 to 6 checkpoints. Limit: metres / 13 + 40 s | All checkpoints and first over the line | He is first, or time is up | $200 + $150 per km + $20 per checkpoint ($935 to $1,500) |
| CATCH HIM | Pass him before the finish | About 1.8 to 3.5 km, he gets up to 8 s. Limit: metres / 14 + 25 s | More than 5 m in front for 1.5 s | He reaches the finish, or time is up | $140 + $130 per km ($375 to $595) |
| TAKE THE LEAD | Pass him and stay in front | No finish, 90 s | In front for the needed time (18 s for equal cars), or in front when time is up | Behind when time is up, or he is gone | $160 + $6 per needed second ($270) |
| LOSE HIM | Get 300 m away | No finish, 120 s | In front of him and more than 300 m away (straight line) for 3 s | Time is up, or more than 150 m behind for 5 s | $320 |
| STAY ON HIM | Do not let him get away | No finish, 60 s for equal cars | You last the whole time | Your 6 s of slack are used up | $100 + $4 per second ($340) |
| TOP SPEED | Highest speed before the line | A wide straight. Limit: metres / 25 + 20 s | Your highest speed on the straight is higher | It is equal or lower | $140 + $60 per km (about $190 for 800 m) |

#### Extra rules by kind

- **SPRINT, LONG RUN, CATCH HIM:** more than 500 m further from the target than your nearest point loses: "You went the wrong way". It does not count while you are on the route.
- **SPRINT, LONG RUN, CATCH HIM:** more than 700 m apart by road and 420 m in a straight line for 8 s ends it. Behind: "He is gone", lost. In front with all checkpoints done: "He gave up", won (not in CATCH HIM).
- **SPRINT, LONG RUN:** two cars over the line in the same moment are separated by the calculated crossing time.
- **LONG RUN:** number of checkpoints = route metres / 1300, 3 to 6, evenly spaced. A checkpoint counts within 28 m, or when you pass it on the route.
- **TAKE THE LEAD:** the needed time is 13 to 25 s, longer when your car is better. Only more than 4 m in front counts. More than 200 m in front counts double. Behind him the time runs back twice as fast. It pauses while he is stuck. Lost when more than 350 m behind by road, or 700 m in a straight line, for 3 s.
- **STAY ON HIM:** the time is 45 to 75 s, longer when your car is better. You must be within 80 m. Outside, the slack goes down 1 s per second, 2 s per second beyond 200 m. Inside it fills at 0.4 s per second. An ordinary racer you asked has no nitrous here.
- **TOP SPEED:** speeds count from 20 m into the straight until each car's line crossing, while both are on it. After you cross, he has 3 s to cross too. More than 400 m behind also ends it.
- **Races without a finish:** if the road ends, TAKE THE LEAD is won when you are in front, STAY ON HIM is won after 40% of the time. Otherwise it is "The road ends here", no winner, no prize.

#### Which race he picks

With "Any race" the kind is drawn by weight. The kind of the last race is left out.

| Race | Needs | Weight |
|---|---|---|
| SPRINT | 1700 m of road | 2, more with traffic |
| LONG RUN | 4900 m | 1.6 |
| CATCH HIM | 2100 m, your car at least 10% stronger, he is in front | 1 to 2.5 |
| TAKE THE LEAD | 1200 m | 1.6 if he is in front, 0.7 if you are, 0.4 on a narrow road |
| LOSE HIM | 1200 m, your car at least 85% of his | 1.8 if you are in front, 0.8 if not, +0.4 on a winding road |
| STAY ON HIM | 1200 m, your car at most 140% of his, he is in front | 1.6 if yours is weaker than 90%, else 0.9, +0.6 on a very winding road |
| TOP SPEED | 800 m straight that starts within 500 m, cars between 60% and 170% | 2.6 |

A race you picked yourself has easier needs: SPRINT and CATCH HIM 1700 m, LONG RUN 3200 m, the three without a finish 1200 m, TOP SPEED a 600 m straight within 1500 m. If it does not fit, you get SPRINT, or TAKE THE LEAD on a short road.

If no good place for a finish is found, the race becomes TAKE THE LEAD (or STAY ON HIM if the last race was TAKE THE LEAD). A race you picked yourself, or a rival's race, is rather made shorter than replaced. If it still does not fit, a message says which race you get.

Code: `ge/extensions/beamforspeed/lib/raceRules.lua` (M.KINDS, M.weights, M.fit, M.length, M.new, M.update), `ge/extensions/beamforspeed/races.lua` (plan)

### The route

#### Planning

1. The mod searches the map's own AI road network from his car forward, up to 8.5 km, 250 road points per frame.
2. The cheapest way in time wins. A road counts with 1.3 times its limit, between 32 and 162 km/h. Roads narrower than 6 m count 20% slower. Every sharp turn costs extra time.
3. A finish is chosen at about the wanted distance. Good places are on wide roads, not at a junction, not back near the start, with at least 90 m of road behind.
4. About 200 to 300 m of road is added behind the finish to slow down.
5. Races without a finish use the longest easy way ahead. New road is added when less than 700 m is left.

#### What is avoided

- Private roads, tracks (drivability below 0.5), and roads narrower than 4.8 m.
- One-way streets the wrong way.
- Turns sharper than about 120 degrees.
- Turning off so soon that he could not brake for it.

In TOP SPEED the line stands before the end of the straight, with 320 to 560 m left to brake.

#### Checkpoints and finish on the screen

- Arrows on the road lead along his route, 150 m ahead and on past the next checkpoint, up to the finish. You may take another road.
- They lie on the smooth line of the race on the right side of the road, also round junctions. Off his route the arrows of the game lead you back.
- The orange line on the small map goes on to the finish as well.
- A white column of light, 1000 m high, stands over the next checkpoint or the finish. It fades when you are near.
- The finish has a black and white checkered band across the road, 5 m deep, laid when you are within 350 m.
- Over it stands a gate: two posts beside the road, a checkered beam 5.4 m above it and a sign. The gate has no collision.
- The map shows "Rival" and the next target.

Code: `ge/extensions/beamforspeed/lib/raceRoute.lua` (Net:search, Search:goal, Search:ahead, Net:route, Route:checkpoints, Net:further), `ge/extensions/beamforspeed/finishline.lua` (M.show, M.draw), `ge/extensions/beamforspeed/wayline.lua` (M.places, M.update), `ge/extensions/beamforspeed/races.lua` (showGoal, column, sameWay)

### The prize

`prize = base prize x car factor x traffic factor x temper`

| Factor | Rule |
|---|---|
| Car | (his hp per tonne / yours) ^ 1.1, between 0.35 and 2 |
| Traffic | 1 to 1.35, the most at 12 cars per km on the first 800 m of the route |
| Temper | Reckless 1.1, calm 1 |
| Limits | $40 to $1,500, rounded to $5 |

| His strength against yours | Car factor | 3 km SPRINT, no traffic, calm |
|---|---|---|
| 50% | 0.47 | $240 |
| 80% | 0.78 | $400 |
| 100% | 1.00 | $510 |
| 125% | 1.28 | $650 |
| 150% | 1.56 | $795 |
| 200% | 2.00 | $1,020 |

Changes at the end:

| Event | Effect |
|---|---|
| You put him out (you ran into him from behind, and he stopped within about 5 s) | Half |
| He backed out because of the police | Half |
| He did not finish (broken, stuck, lost, gone) | Half |
| Police are after you at the finish | x1.25, $1,500 at most |

Only one of the "half" rules applies. The police bonus is added on top. A career rival's stake is fixed and none of this changes it.

Code: `ge/extensions/beamforspeed/lib/raceRules.lua` (M.edge, M.prize, M.pay, M.HOT, M.DIRTY, M.MOST)

### What ends a race early

| You lose | When |
|---|---|
| "Busted" | The police catch you |
| "You left your car" | On foot or in another car |
| "You reset your car" | Reset, repair or teleport |
| "You wrecked your car" | More than 25,000 new damage and standing for 3 s |
| "You stopped" | Slower than 7 km/h for 12 s. The clock stands while he is in trouble |
| "You quit the race" | T held for 0.9 s. No result page |

| You win | When |
|---|---|
| "His car is broken" | A wheel is off or the engine is dead and he stands for 3 s, or his car drags and cannot get faster |
| "He is stuck on his roof" | On his roof or side for 5 s |
| "He is stuck" | He stands for 14 s, or moves less than 12 m in 14 s |
| "He lost his way" | Off his route for 10 s |
| "He is gone" | His car no longer exists for 1 s |
| "He backs out, too much police" | Calm driver, heat 4 or more, 8 s in all |

#### Contact

- Touching, pushing and ramming are allowed. There is no penalty in the race itself.
- If you hit him from behind and put him out, you still win, for half the prize.
- His car takes normal damage and is not repaired during the race.

Code: `ge/extensions/beamforspeed/lib/raceRules.lua` (M.update, M.STOOD, M.HURT, M.STRAY, M.GONE), `ge/extensions/beamforspeed/races.lua` (hisState, quit, playerJumped)

### Traffic and police during a race

- The amount of traffic is halved while a race is prepared or run.
- Other drivers can make room for him as they do for you.
- Street racing is an offence: $300. It is reported at the start and every 15 s. It also counts when you drive more than 20% over the limit for 4 s. Police must see it to act.
- A chase does not stop the race. He then stops covering his line and gets no easing.
- With a chase on at the end, no result page is shown.

Code: `ge/extensions/beamforspeed/life.lua` (QUIET, service.crime), `ge/extensions/beamforspeed/races.lua` (CRIME), `ge/extensions/beamforspeed/lib/law.lua` (M.RULES.racing)

### The race panel

| Part | Content |
|---|---|
| Title and prize | Race name and what it pays |
| Line | What to do now: "Be first at the finish", "Checkpoint 2 of 4", "Stay in front of him", "Pass him, then lose him", "Get closer" |
| Place | 1/2 or 2/2. In TOP SPEED the higher speed is first, in STAY ON HIM within 80 m is first |
| Gap | Seconds. + means you lead, up to 99 |
| Left | Distance to the next checkpoint or finish, or seconds |
| Bar | Progress: distance, time in front, or distance to 300 m |
| Bottom | "Hold: quit the race" with the action key. It fills while you hold it |

Before the start it shows the task, the distance, and the numbers 2 and 1.

Code: `ge/extensions/beamforspeed/races.lua` (M.fields, M.marks), `ge/extensions/beamforspeed/lib/raceRules.lua` (M.line), `ui/modules/apps/BeamForSpeedHud/hud.js` (drawTask, drawCount)

### The result page

- Title: race name with "won", "lost" or "no winner". Then the money and the reason.
- Big numbers: time, your top speed, his top speed. In TOP SPEED these are the speeds that counted.
- Small lines: distance, biggest lead (more than 5 m), both cars in hp per tonne with "his is stronger", "yours is stronger" or "even", and the prize with its note.
- It closes after 14 s or with T.
- He drives on for 5 s (0.5 s if he was out), then goes back into the traffic.

Code: `ge/extensions/beamforspeed/races.lua` (finish, COOL), `ui/modules/apps/BeamForSpeedHud/result.js`

### Keeping the race close

There is no classic rubber band. A racer who is behind never gets more engine, and nobody is moved in front of you. These helps exist:

| Help | Rule |
|---|---|
| Engine match | Before the start, see "How strong his car is in a race" |
| He eases off in front | Starts at a 12 s lead, full at 25 s: 8% less grip used in bends, 10% less braking, about 60% throttle |
| He risks more behind | From 1.5 s behind, full at 5.5 s: 5% more grip used in bends, more hurry, 15% smaller gaps |
| Not used | No easing and no extra risk in TOP SPEED, CATCH HIM or during a chase |

#### The safety net

If he hangs, he can be put back on the road. All of these must be true:

- He moved less than 12 m in more than 4 s, and is not broken or on his roof.
- He is at least 150 m behind you and you cannot see him or the new place.
- The new place is empty, still at least 150 m behind you, and at most 60 m further on.

He starts there at 40 km/h. It happens at most 4 times per race, 10 s apart. Also, an ordinary car that blocks him more than 200 m from you and out of sight can be removed.

`lib/pace.lua` is not about races. It watches the frame rate and thins out traffic.

Code: `ge/extensions/beamforspeed/lib/racePilot.lua` (M.EASE, M.drive), `ge/extensions/beamforspeed/races.lua` (watchHim, backOnTheRoad, HANGS, FAR_OFF, NETS)

### How the opponent drives

#### Who does what

| Layer | File | Job |
|---|---|---|
| Race | `races.lua` | Sends an order 20 times a second |
| Route | `lib/raceRoute.lua` | Road, width, lanes, racing line |
| Plan | `lib/racePlan.lua` | The way through the traffic |
| Head | `lib/racePilot.lua` | Speed, braking, place to aim at |
| Smooth curve | `lib/smoothWay.lua` | One curve from where he is to where he wants to be |
| Driver in the car | `vehicle/.../policecommand/driver.lua`, `driverCore.lua`, `pursuit.lua` | Steering, pedals, obstacles close by. Shared with the police |
| Racer in the car | `vehicle/.../beamforspeed/racer.lua` | Pedal feel, slides, engine, horn, lights, reports |

Two files with similar names are not part of this: `policecommand/lib/raceline.lua` and `pathframe.lua` make the line for police cars, and `vehicle/.../beamforspeed/helm.lua` steers a broken car you push in an event.

#### The line

1. The road points of the map are joined to a smooth curve with a point every 3 m.
2. A first racing line is laid on his own side of the road, a second one over the full width.
3. Where he can see that the other side is free, he moves over to the wide line and back before somebody comes.
4. He may cut up to 1.1 m over the inside edge where the ground is flat. The ground beside the road is checked up to 220 m ahead: a kerb of more than 10 cm, a rail or a wall counts as the end of it. Before such a place he is back on the road in good time.
5. The way he really drives is one curve that bends as little as possible, with 28 points. A new plan changes the curve, not the steering at once.

#### Driver styles

| Value | Calm | Reckless |
|---|---|---|
| Grip used in bends | 82% | 88% |
| Grip used for braking | 65% | 71% |
| Highest speed by limit | 3.2 x limit + 50 km/h | 4 x limit + 65 km/h |
| Highest speed ever | 317 km/h | 317 km/h |
| Counts on a free road past what he sees | 15 m | 45 m |
| A small mistake (7% too much corner grip for up to 3 s) | About every 90 s | About every 45 s |
| Air he wants beside a car | 0.5 m | 0.3 m |
| Time to spare with oncoming cars | 0.6 s | 0.35 s |
| Trust that others make room | 60% | 80% |
| Speed over a junction with cross traffic | 47 km/h | 65 km/h |

No mistakes happen in TOP SPEED or CATCH HIM.

#### Corner speed and braking

- Corner speed comes from the bend, the grip his tyres really show, and his style. In bends above 90 km/h he uses less of the grip, more so the faster the bend is.
- He also slows for crests, for quick left and right bends, and after a slide.
- He brakes once: off the pedal until about 70% of his braking is needed (90% above 216 km/h), then one press held as needed, then off. Behind traffic it starts at 65%.
- In a bend he brakes only with the grip the bend leaves.
- With wheels on grass he brakes softly and comes back gently.

#### Traffic

- He makes a plan 5 times a second. It looks 11 s ahead in steps of 0.5 s and tests lines 0.6 m apart, up to 7.2 m to each side.
- For every line it counts lost time, air to cars, the other side of the road, blind spots, junctions and the edge. Then it takes the cheapest.
- Several cars in a row become one overtaking move.
- **Same direction:** he passes left or right, or waits behind with a look to the side.
- **Oncoming:** he uses the other side only when there is time to be back. Passing where he cannot see costs him extra, less for a reckless one.
- **Gaps:** measured by car body, without 0.18 m of mirrors. 0.2 m is the least air. He drives through the middle of a narrow gap.
- **Crossing cars:** one that can still stop at the edge is expected to wait.
- He knows police cars and you do not make room, and keeps 0.5 m more from police cars.

#### Covering the line

On a straight, alone, with you 5 to 32 m behind, he may move up to 1.2 m in front of you once every 4 s. He leaves 2.6 m free on one side and does not close the door when you are beside him. Not in TOP SPEED, STAY ON HIM or a chase.

#### Stuck

| After | He does |
|---|---|
| 1.2 s nose to nose | Backs up for up to 3 s |
| 1.6 s | Uses up to 1.3 m of pavement |
| 8 s (2.5 s if he cannot back up) | Lets the driver in the car wriggle out |
| Off the route for 3 s | New route from where he is |

If you turn off in a race without a finish (not STAY ON HIM) and he is behind you within 260 m, he looks for a way after you.

#### Inside his car

- **Steering:** aims at the given place, compares how fast the car turns with how fast it should, and learns how sharply this car answers. It allows for a delay of about 0.1 s. In a slide the front wheels follow the direction of travel.
- **Gas:** no more than the wheels can take, less when a wheel spins or the back slides. No push from standing like the police have.
- **Brakes:** with ABS all of it in a straight line. Without ABS the pedal opens when a wheel locks.
- **Grip:** learned from slides, from 60% to 112% of the expected value.
- **Extra downforce:** his car is pressed onto the road at speed, full from 72 km/h: 0.65 g with real tyres, 0.3 g for the small sport cars. You do not get this.
- **Nitrous:** 2 m/s2, up to 5 s, then up to 5 s of rest. Only above 43 km/h, nearly straight, and when he wants to go at least 32 km/h faster.
- **Reports:** every 0.25 s grip, broken parts, wheel lock and spin, pedals, gear and engine speed.
- **End:** 3 s without an order and the car is an ordinary one again.

Code: `ge/extensions/beamforspeed/lib/racePilot.lua` (M.STYLES, cornerSpeed, stepOn, cover, M.drive), `ge/extensions/beamforspeed/lib/racePlan.lua` (M.STYLES, M.search), `ge/extensions/beamforspeed/lib/smoothWay.lua` (M.solve), `ge/extensions/beamforspeed/lib/raceRoute.lua` (Route:polish, Route:open), `vehicle/extensions/beamforspeed/racer.lua` (M.start, feet, press, catch, learn), `vehicle/extensions/policecommand/pursuit.lua` (M.follow, M.push, M.setup)

### Ordinary racers and career rivals

| | Ordinary racer | Career rival |
|---|---|---|
| How he comes | Is in the traffic | Called from the phone. His car appears out of sight and drives up to you |
| Race kind | Random or your choice | His own kind, or the nearest one that fits |
| Driving | Fixed by temperament | By skill, 0.55 to 0.94 |
| Engine | At least his own, about yours | 0.9 + 0.25 x skill times yours, so 104% to 114%. Raised up to x2.8, lowered down to 40% |
| Prize | Prize formula | Fixed stake |
| After the race | Can be asked again at once | Drives away and is removed out of sight |

What skill changes:

| Value | Formula | Skill 0.55 | Skill 0.94 |
|---|---|---|---|
| Grip used in bends | 0.71 + 0.19 x skill | 81% | 89% |
| Grip used for braking | 0.55 + 0.18 x skill | 65% | 72% |
| Throttle | All of it, like every racer | 100% | 100% |
| Easing off in front | 1 - 0.6 x skill of the normal amount | 67% | 44% |
| Limit part of the highest speed | Style value x (0.7 + 0.5 x skill) | x0.98 | x1.17 |

- Gaps, risk and mistakes still come from his style: "clean" drives as calm, "wild" as reckless. A clean rival also backs out at heat 4.
- The last rival on the list drives like an ordinary calm racer, the first a bit better than a wild one. Most of the difference between rivals is their engine.
- They use nitrous like ordinary racers, except in STAY ON HIM.

#### How a rival arrives

1. His car is made 160 to 380 m behind you on a road that leads to you, out of sight. If none is found, elsewhere at 155 m or more.
2. He drives to you. Within 60 m and going your way, or with you standing: "... is here", and the race is planned.
3. If you drive off another way he can start again from a new place out of sight.
4. After 120 s, or when a chase starts, he does not come. Nothing is lost.

Code: `ge/extensions/beamforspeed/races.lua` (M.challenge, bring, comes, startHim, BRING), `ge/extensions/beamforspeed/lib/racePilot.lua` (skilled), `vehicle/extensions/beamforspeed/racer.lua` (tame)

### The telemetry recorder

- It starts by itself with the mode and records all driving, not only races. There is no key or setting. It pauses when you stand for 3 s outside a race.
- Files: `beamforspeed/drives/drive_YYYY-MM-DD_HHMMSS.csv` in the game's user folder. Nothing is sent anywhere.
- It writes every 5 s. A new file starts at about 3 million characters. With 40 files in the folder it stops recording. Delete old files to go on. Nothing is deleted by the mod.

| Line | How often | Content after the time |
|---|---|---|
| M | New car or new file | Map, your hp per tonne, your weight |
| D | 10 per second | You: x, y, z, speed, direction x and y, gas, brakes, gear |
| R | Race start | Race kind, metres to the finish, his hp per tonne, road points of his route |
| H | 10 per second in a race | Him: x, y, speed, direction x and y, wanted speed, wanted braking (-1 = by himself), metres along and beside the road, metres off his line, planned shift, slide, grip, reason for his speed, gas, brakes, gear, engine speed |
| B | When it changes, and every 0.5 s | Who he brakes for: id, metres ahead, metres beside the middle, speed |
| C | Once per second | Other cars within 120 m of you: id, x, y, speed, direction x and y |
| E | Race end | Nothing |

Speeds are in m/s. The reasons in H are: free, bend, crest, town, slide, verge, told, traffic, junction, line, backing up.

`beamng.log` also has lines with "Race:": why a race started or ended, a report every 5 s, and every overtaking move.

Code: `ge/extensions/beamforspeed/telemetry.lua` (record, flush, FOLDER, FILES, LONGEST), `ge/extensions/beamforspeed/races.lua` (note, report)

## Traffic, world and road events

All of this runs the same in Freeplay and Career, and in Arcade and Realistic. The one difference: in Freeplay every `$` amount below is shown and booked as points.

### Traffic: who is on the map

Every driver is made once at the start and lives on the map until the mode ends. One "mind" steers all of them. A driver exists in one of three forms, depending on distance.

| Form | When | What it is |
|---|---|---|
| Point | Far away | Only a position that moves along the roads. All points are updated about every 0.5 s |
| Copy | From 830 m | A light shape without physics. You see it, it drives, it costs little |
| Real car | About 60 to 150 m, sooner when it is about to matter | A full BeamNG car with physics and damage |

| Number | Value |
|---|---|
| Drivers on the map | 12 per km of road, at least 24, at most 1000 |
| Copies around the player | Up to 130 |
| Real traffic cars at the same time | Up to 12, plus 3 spare when it is urgent |
| Real cars made at the loading screen | 18: 13 ordinary cars, 1 security van (events only), 4 racer cars |
| Police cars lent to traffic as patrols | 3 |
| A copy appears | Within 830 m |
| A copy is removed | Beyond 900 m |
| No copy appears or vanishes nearer than | 700 m. Exception: behind a house or hill from 330 m |
| Ring that is kept filled | 1500 m around the player, with drivers taken from beyond 1700 m |
| Room kept free around the player at the start or after a jump | 40 m |

#### Density

- Up to 12 cars per km of road near the player, limited by the 130 copies.
- Full density up to 72 km/h. It falls to 90 % at 198 km/h, or to 65 % in a chase.
- Half density during a race.
- The performance steps below lower it further.
- When fewer than 92 % of the wanted cars are there, new ones are filled in.

#### When a copy becomes a real car

- Every driver gets an urgency in seconds: distance, time until you could touch, police coming near. Racers and event cars count as more urgent. The driver you race is always real.
- The most urgent drivers get the real cars. In normal driving that is everybody within about 150 m.
- Up to 4 swaps at once when urgent, otherwise one every 0.05 s.
- A real car stays real for at least 5 s (1 s when another one is urgent).
- It becomes a copy again beyond 60 m, or beyond 30 m when out of view. Then it stays a copy for 12 s unless it is urgent.
- The copy rides on the real car for a moment, so the swap is not visible.
- A copy never turns solid inside the player's car. If you drive into one that has no real car, it is removed.

#### Real cars in a chase

| Police cars in the chase | Real traffic cars |
|---|---|
| 0 to 4 | 12 |
| 5 to 7 | 6 |
| 8 | 5 |
| 9 or 10 | 4 |
| 11 and more | 3 |

Each performance step takes off 1 more in a chase and 2 more outside a chase. There are never fewer than 2.

#### Special cases

- **Copies switched off:** only the real cars drive, so the streets are much emptier.
- **The game's own traffic is on:** this traffic stays off.
- **Fault:** after 20 faulty frames in a row the traffic switches itself off. The rest of the mod goes on.
- **Jump of more than 150 m (recover, teleport):** the streets there are filled at once.
- **Reset in place:** cars within 8 m, and cars that would hit you, are cleared away.
- **You take a traffic car:** it is yours. After you leave it, it is cleared beyond 380 m, or beyond 130 m when unseen, but not during a chase.
- **On foot:** the traffic goes on around you.
- **Night:** copies change to shapes with lights, two per frame.

Code: `ge/extensions/beamforspeed/traffic.lua` (COPIES, WAKE, SLEEP, CALM, RING, OUT), `ge/extensions/beamforspeed/lib/trafficcrowd.lua` (PER_KM, LEAST, MOST)

### Loading

| Progress | Step |
|---|---|
| 0 to 5 % | Reading the roads |
| 5 to 45 % | Police cars |
| 45 to 50 % | Trucks |
| 50 to 100 % | Traffic |

- Up to 14 cars settle at once behind the loading screen.
- Limits: 60 s of waiting for police cars, 165 s for the traffic, 290 s for everything. After that the game starts with what is there.
- Trucks need free memory: at least 2.55 GB, plus 0.5 GB for the first armoured 4x4 and 1.5 GB for the second. The tow truck comes first. A missing truck means the events that need it do not happen.
- The copies' shapes are saved in `/settings/beamforspeed/traffic/`. The first start on a computer is slower for that reason.
- If the map has no roads ready at the start, traffic and places are set up again when the roads arrive.

Code: `ge/extensions/beamforspeed/life.lua` (BASIC, start), `ge/extensions/beamforspeed/traffic.lua` (progress)

### Performance steps

The mod measures the frame rate over windows of 2 s and removes cars when it is too low.

| Rule | Value |
|---|---|
| Below 41 fps, two windows in a row | One step down |
| Below 31 fps, two windows in a row | Two steps down |
| Above 48 fps for 9 s | One step back up. The wait doubles, up to 120 s, when going up was too much |
| Pause between two steps | 6 s |
| Not measured | The first 15 s after loading, and while another window is in front |
| Frame limit set by you | Slow means below 85 % of it |

| Step | Traffic density | Police cars awake in a chase at most |
|---|---|---|
| 0 | 100 % | As planned |
| 1 | 90 % | 8 |
| 2 | 80 % | 6 |
| 3 | 68 % | 5 |

Traffic and police cars are also made lighter when they load. Weight, strength and engine stay the same:

- Parts nobody can see are left out.
- Lamps are cut to 1 per part of the light bar and 2 per other kind, without lamp shadows.
- Closed cars have no mirrors.
- Dashboards drawn by a web page are replaced by a stand-in.

Code: `ge/extensions/beamforspeed/lib/pace.lua`, `ge/extensions/beamforspeed/lib/slim.lua` (strip), `ge/extensions/beamforspeed/lib/screens.lua` (strip)

### Cars in the traffic

There are no trucks in ordinary traffic. Trucks exist only for events and towing.

| Model (simple_traffic) | Real cars made |
|---|---|
| `covet_base` | 3 |
| `bastion_base` | 3 |
| `pickup_d15` | 2 |
| `lansdale_facelift_mid` | 1 |
| `roamer_standard_facelift` | 1 |
| `midsize_dx` | 1 |
| `vivace_base` | 1 |
| `bastion_taxi` | 1, picked rarely, never two at once, own colours |
| `lansdale_facelift_security` | 1, events only |

Colours of ordinary cars, by weight:

| Colour | Weight |
|---|---|
| White | 5 |
| Black, dark grey, silver | 4 each |
| Dark blue | 3 |
| Dark red | 2 |
| Dark green, beige, blue, brown | 1 each, brown 0.5 |

Special vehicles:

| Vehicle | Used for |
|---|---|
| Tow truck (`h45_rollback`) | Police wrecks, event "Tow truck at work" |
| Armoured bank truck (`md_70_armored_bank`) | Bank convoys |
| Up to 2 armoured 4x4 | Federal convoy |

About 1 driver in 14 is a street racer in a bright sport car. 45 % of the racers are wild, the others calm. Racing itself is in another chapter.

Code: `ge/extensions/beamforspeed/traffic.lua`, `ge/extensions/beamforspeed/lib/trafficcrowd.lua`, `ge/extensions/beamforspeed/life.lua`

### Driver types

| Type | Share of ordinary drivers | What is different |
|---|---|---|
| Calm | 45 % | The normal driver |
| Nervous | 43 % | Keeps more distance, honks and brakes more |
| Helper | 6 % | May block you for the police |
| Fan | 6 % | May block the police for you, never honks at you |

| Value | Ordinary driver | Nervous | Calm racer | Wild racer | Patrol |
|---|---|---|---|---|---|
| Speed, share of the limit | 82 to 108 % | 82 to 108 % | 95 to 112 % | 140 to 190 % | 88 to 100 % |
| Time gap to the car in front | 1.0 to 1.6 s | 1.5 to 2.0 s | As ordinary | 0.6 to 0.9 s | As ordinary |
| Standing gap | 2 to 3.5 m | 2 to 3.5 m | As ordinary | 2 m | As ordinary |

- Each driver wanders up to 0.2 m inside the lane.
- A driver thinks every 0.1 s within 200 m of you, every 0.2 s within 400 m, every 0.35 s beyond.
- A real car gets a speed that goes up and down as fast as its driver wants to, at most 0.3 to 1.3 m/s away from what it drives. The game's own driver uses the full brake at 1 m/s too much, so a bigger step would be a hard stop.
- Whoever has to stop for a light or a junction keeps it in view until he may go.
- Helpers and fans carry a `notice` and `react` value: in the code but not used.

Code: `ge/extensions/beamforspeed/lib/trafficmind.lua`

### Normal driving

#### Roads

- Used: public roads with drivability 0.55 or better and at least 3.8 m wide. Narrow one-way slip roads from 2.8 m only where the road would otherwise be a dead end.
- Speed limits come from the map, kept between 25 and 119 km/h. No limit on the map means 50 km/h.
- Drivers mostly go straight on. Dead ends are chosen very rarely. Areas with no way out are avoided.
- The map gives points on its roads. Between them the road is a smooth curve, not a straight line. A long straight piece stays straight. On East Coast USA these curves are 0.12 m away from the roads the map draws, straight lines were 0.25 m away.
- A driver brakes for the real bend of the road, not for the angle at a point.
- He drives through the middle of his lane over the next 8 to 22 m, so a road that gets wider for a moment does not make him swing out. A piece under 45 m with extra lanes counts as such a wide place.
- Where two lanes become one he moves over only as far as there is room beside him.

#### Traffic lights and junctions

- Lights of the map are obeyed. Wild racers and urgent drivers ignore red.
- Junctions close together count as one.
- Who goes first:
  1. Police with a siren, from 130 m away.
  2. A fast player (over 58 km/h) who arrives within 3.5 s. 15 % of drivers do not look out for you.
  3. Whoever is already inside.
  4. Then first come, first served, with a bonus for the bigger road and a small personal patience.
- 1 to 3 more cars of the same road may follow in a row, within 6 s.
- Nobody enters without room to leave. After 25 s of waiting a driver alone may.
- Every lane has its own way through a junction. Two cars whose ways cross are not let in together.
- In front of a junction a driver also watches cars from other roads that go his way, and lets the one ahead go first.
- A blocked driver takes another exit after 7 to 12 s, or turns away after 20 to 45 s.
- Speed in a turn: 11 to 47 km/h. In bends: grip of 3 m/s², at least 12.6 km/h.

#### Overtaking

- Only wild racers and drivers in a hurry overtake moving cars. They use the next lane, or the oncoming lane when it is free and there is no bend or queue.
- Ordinary drivers only go round things that stand still. They see it up to 75 m ahead and swing round without stopping when there is room: 0.45 m between the cars, on their own side or over the middle when nobody comes. You count as standing after 1.2 s, close before a junction after 8 s.
- How fast they pass depends on how far they still have to move over.
- When that does not work (a queue, no room, somebody comes) they stop and wait for a gap: after about 0.4 s when it is clearly parked, otherwise after 3 s. They use their own side first, then the oncoming lane when nobody comes for 60 m (35 m after 14 s of waiting).
- At a wreck the two directions take turns: 2 to 4 cars per side, at most 14 s, then 9 s for the other side.

#### Jams

| Situation | What happens |
|---|---|
| Two cars nose to nose | One reverses up to 8 m |
| Car is pinned | Backs off 2.5 m, twice. After more than 3 tries in 40 s, or when it cannot move back either, it gives up |
| A car has given up | Hazard lights, and it rolls to the edge of the road, out of the junction. It tries to drive again up to three times, after 20, 30 and 40 s |
| Road blocked for 6 s | The driver turns round, in several moves if needed (at most 45 s) |
| Several cars wait for each other in a circle | One of them goes after 2.5 to 8 s |
| Hopeless for 40 to 60 s | Moved somewhere else when nobody sees it, or when more than 700 m away |

Code: `ge/extensions/beamforspeed/lib/trafficroads.lua`, `ge/extensions/beamforspeed/lib/trafficjunction.lua`, `ge/extensions/beamforspeed/lib/trafficmind.lua`

### Reactions to a fast player

**Starts when:** you drive over 61 km/h and are in a chase or over 135 % of the limit. Or you are in a race over 43 km/h. The other car is within 250 m and at most 5.8 s away. A race rival triggers the same.

Every driver throws the dice for himself. The result holds for 6 s. Many do nothing at all.

| Situation | Moves over | Way to the road edge | Notices it before you arrive | Eases off |
|---|---|---|---|---|
| Race rival | 85 % | By situation | By situation | By situation |
| Head-on, you are in his lane | 75 % | 75 to 100 % | 3.6 to 5.8 s | 85 % |
| You come from behind | 35 % | 60 to 100 % | 1.6 to 4.2 s | 30 % |
| You pass beside | 12 % | 25 to 95 % | 0.7 to 3.4 s | 30 % |

- Nervous drivers: 12 points more. Helpers and fans: always 80 %.
- Each one hesitates 0.2 to 1.2 s. 15 % react 1.1 s later still.
- They never move across the line you have chosen, and not right before a turn.

What "eases off" means:

| Situation | Ordinary | Nervous |
|---|---|---|
| Head-on | Slows to 25 km/h, honks 0.8 s | Slows to 11 km/h, honks 1.6 s |
| From behind | Slows to 80 % | Slows to 60 %, 40 % honk 0.6 s |
| Beside | Slows to 85 % | Slows to 85 % |

- Racers and the driver you race make no room. Patrols do not pull over for you.
- **Fair at high speed:** above 108 km/h the mod looks 450 m ahead. When two cars would meet exactly as you arrive, 65 % move aside or slow down. When two cars drive side by side, the rear one drops back for 2 s.

Code: `ge/extensions/beamforspeed/lib/trafficmind.lua` (seesPlayer, LATE)

### Reactions to sirens, crashes, smoke and oil

| Trigger | Reaction |
|---|---|
| Siren within 130 m | After 0.3 to 2 s the driver moves 60 to 100 % of the way to the edge |
| Siren nearer than 60 m | 75 % stop. The others slow to 60 % of the limit, at most 32 km/h |
| Siren nearer than 25 m | All stop, but not inside a junction |
| Siren gone | Drives on after 2.2 to 3.8 s |
| Crash seen ahead within 55 m | Stops 5 to 11 s at the edge with hazard lights |
| Smoke | 25 km/h before it, 18 km/h with hazard lights inside |
| Oil within 35 m | 22 km/h |

Code: `ge/extensions/beamforspeed/lib/trafficmind.lua`

### Drivers who help or hinder the police

| | Helper | Fan |
|---|---|---|
| Works for | The police | The player |
| Starts | In a chase, after 45 s or from heat 3 | In a chase |
| Position | You are 60 to 190 m behind him, closing by 22 km/h or more, at least 3 s away | You are more than 15 m past him, a police car with siren is 18 to 80 m behind |
| Does | Pulls into your path with hazard lights, at 45 % of your speed, at least 29 km/h | Moves in front of the police car, at least 32 km/h |
| Lasts | At most 8 s, or until you are 5 m past | 3.5 s |
| How often | One every 22 s | One every 22 s |
| Fair play | Always leaves at least 3.2 m free, not with others beside or oncoming | None |

Code: `ge/extensions/beamforspeed/lib/trafficmind.lua`

### When you hit somebody

This is the crash clock. The offences and fines belong to the law chapter.

#### What counts

- The touch is faster than 11 km/h.
- You drove into the other car. If the other driver hit you, nothing happens. On the wrong side of the road it is always your fault.
- Cars an event asks you to hit do not count: money transports and their guards, the hunted driver, the drunk driver, the broken-down car you are pushing, the stolen car (a thief calls nobody).

#### Step by step

1. The other car stops for 9 s with hazard lights. Without a crash clock it then drives at 60 % speed until 35 s after the crash. A badly damaged car stays as a wreck.
2. The panel `CRASH` appears with a countdown. While it runs, the other driver waits.
3. The panel says how likely a call is. More than 12 m away, the circle shows the mark "Insurance".
4. Within 45 m the key text appears. Stop within 25 m and hold the action key for 0.7 s.
5. You pay. The message is "Insurance exchanged. No police". Nobody calls, and police who saw only this crash write no ticket for it.
6. If the clock runs out first, the driver decides: "They are calling the police" or "They let it go".

#### The clock

| Rule | Value |
|---|---|
| Length | 30 s minus the crash speed in m/s, at least 12 s, at most 26 s |
| Stands still | While you stand within 40 m, for at most 20 s |
| Second crash while it runs | One clock for both. The shorter time and the higher chance count |

Examples: 20 km/h gives 24 s, 40 km/h gives 19 s, 65 km/h and more gives 12 s.

#### Chance that the driver calls

| Crash speed | Chance |
|---|---|
| 11 km/h | 10 % |
| 29 km/h | 35 % |
| 58 km/h | 80 % |
| 90 km/h and more | 100 % |

Values between are interpolated. The panel text:

| Chance | Text |
|---|---|
| Over 85 % | They will call the police |
| Over 40 % | They will probably call the police |
| Lower | They might call the police |

The panel turns red above 60 %.

#### Price of the exchange

`$40 + 1.4 x (crash speed in m/s) squared`, rounded to $10. All cars of one crash together cost at most $900. You never pay more than you have.

| Crash speed | Price |
|---|---|
| 20 km/h | $80 |
| 40 km/h | $210 |
| 60 km/h | $430 |
| 80 km/h | $730 |

#### Leaving the scene

- You count as gone when you are more than 100 m away, from 4 s after the crash.
- If the clock ends while you are gone, and somebody calls or a patrol saw it, "Left the scene of a crash" is added.
- The call then counts one heat level more, at most 3.

#### The call

| Rule | Value |
|---|---|
| Time until it reaches the police | 6 to 15 s |
| No line at first | 20 %, then another 5 to 8 s |
| Heat of the call | 1 below 29 km/h, 2 below 58 km/h, 3 from 58 km/h |
| Next call possible | 20 s after the last one |
| Your jammer runs 6 s during the call | The call ends |
| You hit the caller again at 36 km/h or more | The call ends |

Who cannot call: racers, patrols, wrecks, cars with damage of 20,000 or more, and a driver hit at 108 km/h or more. After a crash of 58 km/h or more a witness within 70 m calls instead, with a chance of 70 %.

A call does not start a chase. It starts a search at the place of the crash, see below.

#### Special cases

| Case | Result |
|---|---|
| You reset and the other car is gone from the place | Nobody waits, nobody calls |
| You reset and the other car is still there | The clock goes on |
| The other car was removed while you are within 100 m | Nobody calls |
| You recover or teleport to another place, or change cars | The matter is closed |
| A chase starts | The matter is closed |
| You hit a racer | No clock, no call |
| You hit somebody during a chase | No clock. That driver reports your position after 2.5 to 4 s, a witness after 3.5 to 5.5 s |

Code: `ge/extensions/beamforspeed/lib/law.lua` (touch, afterHit, startCall, settle, vanished, CALLS, PATIENCE, PRICE, WAIT), `ge/extensions/beamforspeed/life.lua` (claim, settle, reset), `ge/extensions/beamforspeed/main.lua` (findOffer, settle)

### Search after a call

- **Starts when:** a call gets through. The message names your car: "Somebody called the police. They look for a ... where it happened".
- **How long:** 90 s, plus 25 s per heat level.
- **Who:** 1 patrol, 2 from heat 2. Patrols within 2500 m come. If there is none, a new one appears 250 to 700 m away, unseen.
- **How:** they drive to the place with sirens at 1.25 times the speed, then search around it. The radius grows from 120 to 380 m. They stop 2 s to look.
- **You are found when:** a patrol has you within 95 m and in view for about 1.5 s. Nearer is faster. Every other patrol looks for you too. Your jammer prevents it.
- **Found:** a chase starts.
- **Not found:** "The police have stopped looking for you".
- **Ends at once:** a respray or another car.
- A new, worse crime replaces the running search.

Code: `ge/extensions/beamforspeed/lib/lookout.lua` (TIME, PER_HEAT, REACH, AROUND, SIGHT, LOOK), `ge/extensions/beamforspeed/life.lua` (lookFor, newLook)

### Patrols and parked police

Only the numbers. What patrols punish is in the law chapter.

| Rule | Value |
|---|---|
| Patrol drivers on the map | One per 4.5 km of road, 5 to 14 |
| Distance between them | At least 900 m |
| First patrol may come near you | 10 to 40 s after the start |
| Pause between two visits | 15 to 60 s, 7 % shorter per heat level of your car |
| Second patrol near you | 25 %, plus 5 % per heat level of your car. At least 350 m from the first |
| Most near you | 2 |
| Leaves again | From 200 m when unseen, or from 400 m |

- **Parked police cars** stand at the stations of the three known maps, 3 spaces per map. They are scenery: not solid, nobody inside. None within 14 m of a garage or of your start.
- **Speed gun cars** also stand beside fast roads. See the law chapter.

Code: `ge/extensions/beamforspeed/traffic.lua`, `ge/extensions/beamforspeed/life.lua` (PATROLS), `ge/extensions/beamforspeed/lib/aftermath.lua` (PARKING)

### Aftermath: wrecks and tow trucks

#### After a chase

- The first 2 police cars go back on patrol, then every second one. The others drive to the station and vanish into the garage.
- Wrecked police cars stay with hazard lights.

#### Tow truck

1. 6 s after the end of the chase it is called. It needs a tow truck in memory and you within 380 m of the wreck. One wreck at a time.
2. It comes from 220 to 650 m away.
3. It hooks up the wreck for 7 s, within 18 m.
4. The wreck vanishes when nobody sees it, or after 28 s when you are more than 25 m away.
5. It gives up after 90 s.

Without a tow truck a wreck is cleared when hidden and more than 170 m away, or beyond 380 m, or after 240 s when hidden.

#### Traffic wrecks

- A traffic car is a wreck when its damage grows by more than 1,200, or when it lies on its side.
- It stays with hazard lights. It is not towed.
- It is cleared beyond 400 m, or after 20 s when you are at least 200 m away and do not see it. The driver goes on somewhere else in a new car.

Code: `ge/extensions/beamforspeed/lib/aftermath.lua` (STAY, STATIONS), `ge/extensions/beamforspeed/traffic.lua`

### Road events: general rules

Events are small stories you meet by chance. All are optional: drive past and nothing happens.

| Rule | Value |
|---|---|
| First event | 20 s after the start |
| Between two starts | 25 to 60 s |
| At the same time | At most 3 |
| Placed | 750 to 1150 m away, out of view, usually around a point 980 m ahead of you |
| Between two events | At least 400 m |
| Same kind twice in a row | Never |
| Each kind has its own pause | See the table below. If you never met it, 60 s |
| Nothing new starts | During a race, a job, in a shop, or while you are in another event. In a chase only a breakdown may be placed |

A density setting from 0 to 2 (0 = no events) is in the code but not used. It is always 1.

#### On the screen

1. One quiet line at the top with a soft sound. It comes again after 40 s at the earliest.
2. After that only a mark on the circle.
3. When you take part: a panel at the top centre with title, task, bar, seconds left and a short explanation.
4. The final text stays 7 s. Messages come at least 5 s apart.

You take part in one event at a time. No key is needed: you start by stopping beside, touching or following.

#### When an event goes away

- You met it and are more than 700 m away.
- It is more than 1300 m away (money transports 2400 m).
- It is more than 850 m away and behind you.
- Its lifetime is over and you are more than 750 m away.

Event cars stay at least 4 s. They are removed beyond 700 m, or from 150 m when unseen for 2 s.

#### What cancels an event you are in

| Cause | Small events | Money transports |
|---|---|---|
| Police chase starts | Cancelled | Goes on |
| Jump of more than 150 m | Cancelled | Goes on |
| Change of car | Cancelled | Goes on |
| Busted | Cancelled | Money lost |
| An event car is missing for 4 s | Cancelled | Cancelled while the truck is needed |

Code: `ge/extensions/beamforspeed/lib/eventcore.lua` (FAR, SPOT, AHEAD, FORGET, BEHIND, AGAIN, APART, MOST, FIRST, LEAST, MORE), `ge/extensions/beamforspeed/events.lua` (mayHit, setDensity)

### All road events

A higher weight means the event is picked more often.

| Event | You see | You do | Reward | Police | Time limit | Weight | Pause |
|---|---|---|---|---|---|---|---|
| Traffic stop | Patrol with lights behind a car on the shoulder | Race past, rev or bump to lure the patrol away | $30 | The patrol comes after you | Leaves 60 to 130 s after you met it | 3 | 240 s |
| Breakdown | Car with hazard lights in the lane | Push it gently onto the right shoulder | $120 | None | 90 s | 3 | 200 s |
| Broken down | Car on the shoulder, flat tyre or open hood | Stop beside it for 5 s | $50 to $90 | None | None | 4 | 150 s |
| Stranded taxi | Taxi with hood up | Drive the passenger to the destination | $100 + $150 per km | A chase ends it | By distance | 2.5 | 420 s |
| Accident | Two crashed cars, sometimes a patrol | Drive the injured driver to the hospital | $140 + $180 per km | A chase ends it | By distance | 2 | 480 s |
| Tow truck at work | Tow truck with orange lights, broken car | Pass slower than 50 km/h | $20 | None | None | 1.5 | 400 s |
| Manhunt | Police chase another car | Stop that car | $350 | On your side | 120 s | 2.5 | 420 s |
| Drunk driver | Car that is too fast, then too slow | Box it in or ram it until the driver gives up | $250 | Take over at the end of the time | 180 s | 2 | 420 s |
| Stolen car | A car you are asked to watch | Follow it unnoticed for 25 s | $300, or $210 if noticed | None | 150 s | 2.5 | 480 s |
| Cash van | Security van alone | Rob it | $900 to $1,500 | Heat 3 at once | None | 1.7 | 900 s |
| Guarded cash van | Security van and patrol car | Rob it | $1,800 to $2,800 | Heat 3 at once, then 4 | None | 1.2 | 1100 s |
| Bank convoy | Bank truck, 1 or 2 patrol cars | Rob it | $4,000 to $6,500 | Heat 4 at once, then 5 | None | 0.9 | 1500 s |
| Heavy bank convoy | Bank truck between 2 patrol cars | Rob it | $8,500 to $13,000 | Heat 6 at once, then 7 | None | 0.5 | 1800 s |
| Federal convoy | Bank truck between 2 armoured 4x4 | Rob it | $18,000 to $28,000 | Heat 10 at once | None | 0.25 | 2400 s |

Code: `ge/extensions/beamforspeed/lib/eventkinds.lua` (PAY), `ge/extensions/beamforspeed/lib/eventrobbery.lua` (RULES)

### Small events in detail

#### Traffic stop

You lure the patrol away. Any of these within 60 m, while you are not in a chase:

- Pass at more than 140 % of the limit and at least 29 km/h over it.
- Slide more than 20 degrees at over 36 km/h.
- Use nitrous at over 54 km/h.
- Rev at a standstill for more than 2.2 s.

Or hit the stopped car at over 14 km/h, or the patrol at over 7 km/h.

Result: $30, the offence "Reckless driving" (level 2), and "The patrol lets him go and wants you now".

#### Breakdown

1. The offer comes within 60 m. The first gentle touch starts it.
2. Push from behind. The driver steers to the right.
3. It counts when the car is at least 2.6 m to the right (more on wide roads). Then the driver brakes and you get $120.

Fails when:

- You hit it at more than 32 km/h.
- Its damage grows by more than 4,000.
- It ends up more than 4 m to the left.
- You are more than 60 m away.
- It was pushed more than 150 m along the road.
- 90 s are over.

It may be placed during a chase, but only as an obstacle. You cannot earn money with it then.

#### Broken down

- 50 % flat tyre, 50 % engine trouble.
- Stop within 9 m, slower than 3 km/h, and stay 5 s. If you leave early you can start again.
- $50 to $90, in steps of $10.
- Fails when you hit the car at more than 11 km/h.

#### Stranded taxi and Accident

Both are rides with the same rules.

1. Stop within 9 m. The passenger gets in within 2.5 s.
2. Follow the route. The destination is 1.3 to 3.2 km away in a straight line. The road length is counted as 1.35 times that.
3. The clock allows 61 km/h on average, plus 25 s.
4. Stop within 12 m of the destination, slower than 5.4 km/h.

| | Stranded taxi | Accident |
|---|---|---|
| Pay | $100 + $150 per km | $140 + $180 per km |
| Destination | Destination | Hospital |
| Scene | One taxi | Two cars, 50 % with a patrol when one is free |

- A quick ride adds up to 25 %.
- Damage takes off up to 40 %. At 9,000 damage the passenger leaves.
- Hitting the broken car at more than 11 km/h before the ride ends the offer.
- A police chase ends the ride.

#### Tow truck at work

- Needs the tow truck in memory, and it must not be busy with a wreck.
- Pass within 25 m and stay below 50 km/h the whole time within 60 m. $20 when you are more than 75 m past.
- Any touch fails it.
- Too fast: no punishment. You can try again.

#### Manhunt

1. A patrol (250 to 760 m away) hunts a driver (350 to 760 m away). They come towards you with 1.8 and 1.7 times the normal speed.
2. You join by touching the car, by following within 70 m for more than 1 s, or when it nearly stands within 25 m.
3. Stop it: 3 hits of more than 14 km/h, or hold it below 5.4 km/h within 25 m for 2.5 s.

Fails when it is more than 220 m away for 10 s, or after 120 s. Nobody joins: over after 100 s.

#### Drunk driver

1. The car swings between 0.5 and 1.5 times the normal speed.
2. You join by touching it or by following within 45 m for more than 2 s.
3. It notices you after a hit of more than 5.4 km/h, or after 3 s close to it. Then it flees, up to 112 km/h.
4. Its will to go on drops:

| What you do | Effect |
|---|---|
| Hit over 7 km/h | 3 % per m/s of the hit, at most 30 % |
| Boxed in within 14 m, below 7 km/h | Gives up after 7 s |
| Stay within 40 m | Gives up after 100 s |
| Its damage is over 30,000 | Over at once |

Pays $250. Fails when it is more than 180 m away for 10 s, or after 180 s.

#### Stolen car

1. Join by following within 75 m for more than 2.5 s, or by a touch.
2. Stay 14 to 75 m behind for 25 s in total.
3. You are noticed after 5 s closer than 14 m, or after a touch. Then the car flees at up to 158 km/h. Now you may be up to 130 m behind, but the reward falls to $210.

Fails when it is more than 190 m away for 10 s, after 150 s, or after 3 hits. Hitting it counts as an ordinary crash with the crash clock.

Code: `ge/extensions/beamforspeed/lib/eventkinds.lua` (PAY, HELP, ABOARD, PACE, SPARE, DETOUR, ROUGH, WRECKED, SMASH, DRUNK)

### Money transports

Five tiers, one set of rules. The convoy drives a real route at 90 % of the limit, 27 m between the cars. Within 180 m a card shows tier, reward, armour, guards and heat.

- Only one at a time, and 300 s of pause after one you met.
- Without the bank truck only tier 1 and 2 come, 1.4 times as often.
- Lifetime 420 s. If the truck reaches its goal, the event is over.

#### Tiers

| | 1 Cash van | 2 Guarded cash van | 3 Bank convoy | 4 Heavy bank convoy | 5 Federal convoy |
|---|---|---|---|---|---|
| Loot | $900 to $1,500 | $1,800 to $2,800 | $4,000 to $6,500 | $8,500 to $13,000 | $18,000 to $28,000 |
| Guards | None | Patrol behind | Patrol behind, 35 % one in front | Patrol behind and in front | Armoured 4x4 behind and in front |
| Armour shown on the card | 20 % | 35 % | 55 % | 75 % | 100 % |
| Damage that wrecks it | 25,000 | 30,000 | 9,000 | 12,000 | 16,000 |
| Heat at once, when you attack it | 3 | 3 | 4 | 6 | 10 |
| Heat when you have the money | 3 | 4 | 5 | 7 | 10 |
| Loading time | 5 s | 6 s | 8 s | 11 s | 15 s |
| Bags | 5 | 6 | 8 | 11 | 14 |
| Fast job / slow job | 45 / 130 s | 50 / 140 s | 60 / 170 s | 65 / 180 s | 70 / 200 s |

If memory allows only one armoured 4x4, a patrol car drives in front of the Federal convoy.

#### Stages

| Stage | What happens | Goes on when |
|---|---|---|
| Drive | The convoy drives normally | Alarm: you hit the truck at over 7 km/h or a guard at over 9 km/h, or park across the road within 14 m of the standing truck for 3 s |
| Flee | The truck flees, the guards attack you, the police are called | Truck wrecked, driver gives up, truck on its side, or truck escapes |
| Dying | It is wrecked, it rolls out for at most 14 s | It stands |
| Collect | The doors open, a circle of light shows where to stand | Money loaded, or you leave |
| Carry | The money is in your car | You lose the police, or get busted |

#### Wrecking it

The bar shows the condition of the truck. It is its real damage, as the game counts it: the energy that went into bent metal.

- Only hits that bend something count. After three hits without a dent a text says so.
- The bank truck is armoured and hardly bends. A push from behind with 20 km/h does 60 damage, 43 km/h 1,200, 72 km/h 5,500. Its side at 65 km/h takes 3,300, its front at 58 km/h 6,100.
- The van is softer: 40 at 14 km/h, 500 at 29 km/h, 11,000 to 13,000 at 50 km/h.
- Walls and other cars it hits count the same way.
- A broken wheel or tyre takes 15 %. A dead engine takes all of it.
- Below 35 % it loses power.
- After 240 s of flight the engine overheats and the condition falls by itself, all of it within 80 s.

Other ways to open it:

- Hold it within 16 m, below 6.5 km/h. Tier 1 to 3: 3.5 s when it is almost wrecked, 6 s when it is whole. Tier 4 and 5 need up to 6.6 and 7.3 s. The driver gives up.
- It lies on its side or roof for 1.5 s.

It gets away when you are more than 380 m away for 12 s.

#### How the drivers fight

| Driver | Top speed |
|---|---|
| Bank truck | 130 km/h |
| Cash van | 144 km/h |
| Armoured guard | 151 km/h |
| Patrol guard | 166 km/h |

- The truck swerves into you, pushes you off the road, brakes in front of you, rams whatever is in its way, waits to get you beside it, and backs off to get free. The panel warns you of each move.
- All of them slow down when far ahead: full speed up to 90 m, 72 % at 200 m, 62 % at 320 m.

#### Guards

| | Patrol guard | Armoured guard |
|---|---|---|
| Damage that wrecks it | 60,000 | 15,000 |

- They stay with the truck while it runs. Afterwards, or when they lose it by more than 110 m, they come after you.
- Patrol guards become normal chase cars when the police arrive.
- They give up when you are more than 260 m away for 15 s.
- The offence "Robbery" comes with your first hit. Ramming the truck or its guards after that is no further offence.

#### The loot

`lowest + (highest - lowest) x (55 % speed + 30 % clean car + 15 % luck)`, rounded to $50.

- **Speed:** full at the fast time in the table, none at the slow time.
- **Clean car:** none left at 12,000 new damage on your car.

#### Loading and getting away

- The circle has a radius of 5.2 m, normally behind the doors. If there is a wall, it moves to the side or the front.
- Stay inside, slower than 29 km/h. The money comes in bag by bag.
- You have 45 s plus 3 times the loading time.
- Leaving with a part of it is allowed, from $50. More than 60 m away for 4 s ends the loading.
- The money is paid when the chase ends and you are free. Busted: all of it is lost.
- Nobody came after you: it is paid after 45 s and 600 m away, or after 240 s.

Code: `ge/extensions/beamforspeed/lib/eventrobbery.lua` (RULES, GUARDS, PIN, HOT, PATIENCE, score, open), `ge/extensions/beamforspeed/lib/eventgetaway.lua` (KINDS, EASE), `ge/extensions/beamforspeed/cashview.lua` (place, zone, bag), `vehicle/extensions/beamforspeed/getaway.lua`

### Places on the map

| Place | What it does | Where it counts as inside |
|---|---|---|
| Gas station | Refuel or charge | 4 to 9 m around each pump |
| Repair garage | Repairs, and the tuning garage | 6 m |
| Respray garage | New colour, $250 | 6 m |
| Garage | Both, on maps with a single garage | 6 m |

- Stop (below 4.3 km/h) and hold the action key.
- The circle shows the 8 nearest marks within 1500 m. Goals, hideouts and places you asked for always show.
- In the world: marker within 260 m, name within 120 m, rings at the pumps within 90 m. The places are on the big map too.
- Electric cars see only chargers, other cars only fuel pumps. Pumps the mod adds itself serve both.
- Prices, tuning and jobs are in other chapters.

#### Per map

| | East Coast USA | Italy, West Coast USA | Other maps |
|---|---|---|---|
| Gas stations | From the map | From the map | From the map. None: up to 4 pumps beside main roads, at least 500 m apart |
| Garages | Fixed list: 4 repair, 3 respray. One repair garage is the home where a new game starts | Found automatically | Found automatically |
| Police stations | 1 | Italy 3, West Coast 1 | Middle of the densest group of junctions (150 m square) |
| Parked police cars | 3 spaces | 3 spaces each | None |
| Hideouts, traffic, events | Yes | Yes | Yes, when the map has a road network for AI drivers |

How garages are found:

1. Garages of the map become repair garages, dealerships become respray garages.
2. Then the map's own garage list.
3. Then parking spaces less than 70 m from a road and at least 60 m from a police station.
4. If there are still fewer than 4, flat free spots beside quiet roads.

At most 9, at least 350 m apart. Those without a fixed role become two repair garages for every respray garage.

Code: `ge/extensions/beamforspeed/world.lua` (find, NAMES), `ge/extensions/beamforspeed/lib/places.lua` (KNOWN, GARAGES, PUMPS, APART, REACH, STATION), `ge/extensions/beamforspeed/lib/aftermath.lua` (STATIONS, PARKING)

## Career

Career is the mode with money, own cars, jobs, crew and rivals. It is marked "Beta" in the menu. It always runs with the Arcade rules: the Arcade / Realistic switch only works in Freeplay.

| Only in Career | Same in both modes |
|---|---|
| Money in $, saves, jobs, own cars, car heat, plates, rivals, prices in the tuning garage | Police, chases, races, events, powers, nitrous, crew (in Freeplay all eight are open and cost points) |

### Saves

- There are 3 save slots.
- Freeplay never writes a save.
- Career does not start while BeamNG's own career is active, while a game already runs, or while the game still reads its cars.

#### Files

All files are in `settings/beamforspeed/` in the game's user folder.

| File | What is in it |
|---|---|
| `save.json`, `save2.json`, `save3.json` | Money file of slot 1, 2, 3 |
| `career1.json`, `career2.json`, `career3.json` | Place file of slot 1, 2, 3, with a full copy of the money file |
| `cars/<save name>_<car id>.json` | Parts of one owned car, for example `cars/save_3.json` |
| `options.json` | Debug switch, last mode, last Freeplay choice (map, model, config, rules) |
| `maps.json` | Number of road points per map, learnt when a map is visited |
| `broken<n>.json` | A money file that could not be read, kept aside |
| `deleted_save<n>.json`, `deleted_career<n>.json` | The last deleted save of that slot |

#### Fields

| File | Fields |
|---|---|
| Money file | `version` (1), `money`, `stats`, `settings`, `car` {model, config}, `tuning` {[model] = {[part] = true}}, `record`, `cars` {list, now, last}, `crew` {with, uses}, `rivals` {beaten, tried, wins} |
| Money file, `stats` | `escaped`, `busted`, `fined`, `fines`, `tricks`, `bestHeat`, `longest`, `distance`, `jobs`, `jobsFailed`, `jobMoney`, `spentFuel`, `spentRepairs`, `cars` |
| Money file, `settings` | `minutes` (minutes with a full tank, 5 to 120), `color` |
| Money file, one car in `cars.list` | `id`, `model`, `name`, `file`, `picture`, `hp`, `kg`, `paid`, `points` (car heat), `plate`, `paint` (heat gained since the last new plates / new paint), `loose` (taken, not yours yet), `escaped`, `busted`, `top` (highest car heat level) |
| Place file | `version`, `map`, `rules`, `pos`, `dir`, `car` {model, name, picture, config}, `playTime`, `savedAt`, `wallet` (copy of the money file) |
| Car file | `model`, `file`, `parts`, `vars`, `paints`, `licenseName` |

`stats.cars` is in the code but not used.

#### When it saves

| What | When |
|---|---|
| Place file | 5 s after the start, then every 30 s, when you leave, when the map ends, when the mode is switched off. Not while the tuning garage is open |
| Money file | Every 30 s if something changed, but not during a chase and not in the tuning garage |
| Money file at once | After a job, a chase, a fine, a garage visit, when the tuning garage opens or closes, when the mode stops |

- The place is only taken over while the car stands upright. A car on its roof keeps the last good place.

#### Not saved

- Damage. The car is whole when you come back.
- Rest times of the crew.
- A running chase, race or job.

#### Broken saves

| State of a slot | Meaning | What happens |
|---|---|---|
| empty | No save | "New game" |
| ok | Both files are good | Plays |
| rescued | The money file is broken, the copy in the place file is good | The copy is written back, the broken file is kept as `broken<n>.json`. Note: "The save file was damaged. This is the last good copy." |
| broken | Nothing can be read | "This save cannot be read." Only Start over or Delete |

Other notes on a save card:

- "This car is not installed any more. You get a start car instead."
- "The map "x" is not installed any more. Pick another one."

#### Starting over and deleting

- **Start over** asks first. It writes a new game over the slot and keeps no copy.
- **Delete** asks first. It keeps one copy per slot (`deleted_...`). The car files stay on the disk until a new game starts in that slot.

Code: `ge/extensions/beamforspeed/career.lua`, `ge/extensions/beamforspeed/lib/career.lua` (SLOTS), `ge/extensions/beamforspeed/lib/wallet.lua` (START, STATS)

### New career

1. Pick an empty slot, or Start over on a used one.
2. Pick a map.
3. Pick the first car.
4. The map loads. You stand at a repair garage. If the map has none: a respray garage, then a gas pump, then the start point of the map. The car faces the road.

- Start money: **$1,500**.
- Nobody of the crew is with you at the start.
- BeamNG's own traffic is switched off.
- If the map does not load, you come back to the title page with a message.

#### First cars

| Car | Model / config | Power | Weight | 0 to 60 mph | Top speed | Drive | Text |
|---|---|---|---|---|---|---|---|
| Ibishu Covet | `covet` / `type_L_M` | 108 hp | 1,066 kg | 9.1 s | 205 km/h | Front | Light and nimble. Weak, but it turns where a police car cannot. |
| Ibishu 200BX | `bx` / `200bx_base_M` | 145 hp | 1,301 kg | 8.5 s | 222 km/h | Rear | Slides well, and sliding fills the nitrous. |
| Gavril Barstow | `barstow` / `291m` | 186 hp | 1,626 kg | 8.5 s | 204 km/h | Rear | Old V8. Strong and heavy, does not like corners |
| Gavril Grand Marshal, former police car | `fullsize` / `excop` | 223 hp | 1,881 kg | 8.2 s | 227 km/h | Rear | Heavy, so it takes hits and gives them back |

The facts are read from the game's own info files. The numbers in the code are only used when a file gives none.

Bars on the card (each 0.08 to 1):

| Bar | Formula |
|---|---|
| Top speed | (top speed in m/s - 45) / 25 |
| Acceleration | (12 - seconds to 60 mph) / 6 |
| Cornering | (grip in m/s² - 6.5) / 3.5 |
| Weight | (kg - 800) / 1300 |

#### Maps

| Map | Text |
|---|---|
| `west_coast_usa` | City, highway and hills. The best place to start. |
| `italy` | Villages, tight streets and a long coast road. |
| `east_coast_usa` | Small towns and fast country roads. |
| `utah` | Long desert roads with nowhere to hide. |
| `jungle_rock_island` | Narrow roads through the jungle. |
| `industrial` | Small. Tight corners between factories. |
| `automation_test_track` | Wide, fast roads and a race track. |
| `snowy_mountain` | Snow and mountain roads. |
| `johnson_valley` | Dirt tracks across the desert. |
| `driver_training` | A small training ground. |
| `small_island` | One small island, few ways out. |
| `hirochi_raceway` | A race track. Few roads to get lost on. |

Maps from mods come after these:

| Road points known | Shown as |
|---|---|
| 250 or more | plenty of roads |
| 40 to 249 | only a few roads |
| Never visited | Not tried yet |
| Under 40 | Last, under "Few roads" |

These also go under "Few roads": maps without traffic support and test maps (`gridmap_v2`, `smallgrid`, `derby`, `cliff`, `showroom_v2`, `garage_v2`, `template`, `autotest`, `glow_city`).

#### Coming back

- Continue uses the save with the newest date.
- Same map: you stand where you were, facing the same way.
- "Change map": you start at a garage of the new map. Car and money come along.
- More than one car in the save: "Cars" lets you pick which one to take before the map loads.
- Model not installed any more: you get the first start car that is installed.

Code: `ge/extensions/beamforspeed/lib/career.lua`, `ge/extensions/beamforspeed/career.lua` (newGame, firstPlace)

### Money

| Money in | How much |
|---|---|
| Getting away | $150 x heat + $2 per second of the chase (at most 900 s), rounded to 10 |
| Jobs | See Jobs |
| Rivals | See The ten rivals |
| Selling a car | 50 % of what was paid |
| Street races, tricks, events | See those chapters |

| Money out | How much |
|---|---|
| Busted | $200 + $100 x heat, at most half of your money |
| Traffic fine | $60 to $1,000, at most half of your money |
| Settling a crash with a driver | $40 + $1.40 x (crash speed in m/s)², rounded to 10, at most $900 for one crash |
| Mechanic by phone | $150 + repair |
| New plates | $150 + $90 x car heat level |
| Respray | $250 |
| Cars, papers, parts, crew, stakes, fuel, repairs | See the sections and chapters |

- Money never goes below $0.

All sums by heat are in [Fines and payouts](#fines-and-payouts).

Code: `ge/extensions/beamforspeed/lib/wallet.lua`, `ge/extensions/beamforspeed/lib/law.lua` (PRICE, PRICE_MOST, FINE_MOST)

### Jobs

Career only.

| Job | Risk text | Base pay | Per km of road | Time limit | Police |
|---|---|---|---|---|---|
| Courier | low risk | $100 | $160 | Road at 60 km/h + 30 s | No |
| Hot delivery | police will come | $300 | $450 | Road at 50 km/h + 120 s | Yes |
| Getaway | a sure chase | $900 | $150 | Road at 60 km/h + 60 s, only to the pickup | Yes |

Pay is rounded to $10. The distance is the way by road.

| Distance | Courier | Hot delivery | Getaway |
|---|---|---|---|
| 1 km | $260, 89 s | $750, 191 s | $1,050, 119 s |
| 2 km | $420, 149 s | $1,200, 262 s | $1,200, 179 s |
| 4 km | $740, 269 s | $2,100, 405 s | $1,500, 299 s |

#### Offers

- At most one offer of each kind at a time.
- An offer stands 100 to 2,000 m from you and at least 200 m from another offer.
- Its goal is 600 to 4,000 m away in a straight line.
- An offer goes when you are more than 3,000 m away.
- There are no offers during a chase or a job.
- Jobs with police are only offered when the police part of the mod is loaded.
- Places are at the side of public roads that are wide and good enough.

#### Taking a job

1. Drive within 8 m of the marker and stop (under 4 km/h).
2. The prompt shows pay, distance and risk.
3. Hold the action key (T) for about 0.85 s.
4. The other offers go. The route to the goal is shown.

| Text | Why you cannot take it |
|---|---|
| Lose the police first | A chase is on |
| The police are not there | Police job, the police part is missing |
| Turn traffic off for this job | Police job, BeamNG's own traffic is on |
| The police are busy | Police job, they are not free now |

#### Delivering

- Be within 8 m of the goal and slower than 5 km/h.

| Hint | Meaning |
|---|---|
| Stop here to deliver | You are in the circle but too fast |
| Not while they can see you | In a chase: no police may see you for 3 s first |
| The police are coming. Not now | They have been called and are on the way |

#### Hot delivery

1. The police are called when less than 70 % of the straight distance is left, or after 45 s.
2. The call only goes out while you drive on a road faster than 18 km/h.
3. The chase starts at heat 3, or higher when the car is known (see Car heat).
4. If nobody turns up, the call is repeated after 20 s, 3 calls in all.
5. Deliver unseen during the chase, or after you got away. Both give full pay.

- Nobody came after 3 calls, or the chase was switched off by hand: it pays at most what a courier job of that length pays.

#### Getaway

1. Reach the pickup in time.
2. Stand still for 3 s ("Wait for them"). Then: "They are in. Drive".
3. The police are called at once, same rules as above. There is no time limit any more.
4. The job is done the moment you escape, wherever you are.

- It pays the job and the normal escape money.
- A chase on the way to the pickup does not count for the job.
- It fails with "The police stopped you and took them" when a stop with a ticket ends the chase, with "Nobody came after you" after 3 calls, or "The chase was called off" when the chase was switched off by hand.

#### Damage

- Only damage that is added during the job counts. A repair does not take it back.
- You may change cars during a job.
- Deduction = pay x 60 % x damage / 15,000. It never takes more than 60 %. Under 2 % nothing is taken.
- At 40,000 damage the job fails.

| Damage added | Taken off |
|---|---|
| 2,500 | 10 % |
| 5,000 | 20 % |
| 7,500 | 30 % |
| 10,000 | 40 % |
| 15,000 to 39,999 | 60 % |
| 40,000 | Job failed |

#### How a job fails

| Text | Cause |
|---|---|
| Too late | The clock ran out |
| Busted | The police caught you |
| The parcel is destroyed | 40,000 damage, courier or hot delivery |
| You wrecked it | 40,000 damage, getaway |
| Nobody came after you | Getaway, 3 calls without a chase |
| The chase was called off | Getaway, chase ended by hand |
| The police stopped you and took them | Getaway, stopped and fined |
| The job is off. The mechanic took the car | You called the mechanic by phone |
| You gave up the job | Button in the settings window (K) |

- It also ends when your car is gone, when you leave the mode, or when you change the map.
- A failed job costs no money. It counts in `jobsFailed`.

Code: `ge/extensions/beamforspeed/lib/jobs.lua` (KINDS, update, finish), `ge/extensions/beamforspeed/main.lua` (findOffers, takeJob, updateJob, endJob)

### Own cars

- Your garage holds **12 cars**. A taken car that is not yours yet does not count.
- The page "Your cars" opens from the menu of every repair garage. Hold the action key for 0.6 s on the row "Your cars". It does not open during a chase.
- Time stands still on this page.

| What you can do | Price | Rules |
|---|---|---|
| Drive it | Repair of the car you leave, at most what you have | The cars are swapped behind a black screen. The other car comes whole, with the fuel it was parked with |
| New plates | $150 + $90 x car heat level | See Car heat |
| Sell it | You get 50 % of what was paid, rounded to 50 | Asks twice. Not the car you drive |
| Keep it | Papers, see below | Only for a taken car |
| Buy a car | See the list | Opens the page "Cars for sale" |

- The fuel level of every car is saved with it. The tank is as full as you left it.
- Parts and tuning do not raise the selling price.
- The four start cars cost nothing. They sell for: Covet $1,400, 200BX $2,100, Grand Marshal $2,600, Barstow $800.

Bars on the cards (at least 0.06):

| Bar | Formula |
|---|---|
| Speed | (hp per tonne - 60) / 460 |
| Agility | (2,200 - kg) / 1,250 |

#### Cars for sale

- "A new car is unknown to the police." It has 0 car heat.
- Buy asks once more. The answer has to come within 3.5 s.
- The new car goes to your garage. You do not sit in it yet.
- Cars that are not installed are left out.

| Model / config | Brand | Price | Power | Weight | Drive |
|---|---|---|---|---|---|
| `covet` / `type_L_M` | Ibishu | $2,800 | 108 hp | 1,066 kg | Front |
| `bx` / `200bx_base_M` | Ibishu | $4,200 | 145 hp | 1,301 kg | Rear |
| `fullsize` / `excop` | Gavril | $5,200 | 223 hp | 1,881 kg | Rear |
| `bx` / `200bx_gtz_M` | Ibishu | $7,800 | 215 hp | 1,316 kg | Rear |
| `vivace` / `vivace_230S_DCT` | Cherrier | $8,600 | 230 hp | 1,526 kg | Front |
| `pessima` / `GTz` | Ibishu | $9,400 | 232 hp | 1,436 kg | All |
| `hopper` / `sport_M` | Ibishu | $9,900 | 164 hp | 1,606 kg | Four |
| `covet` / `custom` | Ibishu | $11,500 | 311 hp | 1,106 kg | Front |
| `sunburst2` / `sport_RS_M` | Hirochi | $14,000 | 276 hp | 1,391 kg | All |
| `barstow` / `kingsnake` | Gavril | $15,500 | 338 hp | 1,751 kg | Rear |
| `bx` / `street_tuned_M` | Ibishu | $17,000 | 332 hp | 1,326 kg | Rear |
| `bastion` / `sport_gt_M` | Bruckell | $21,000 | 488 hp | 2,091 kg | Rear |
| `etkc` / `kc6_360_M` | ETK | $23,500 | 366 hp | 1,541 kg | Rear |
| `vivace` / `ardente_tuned` | Cherrier | $28,000 | 503 hp | 1,586 kg | All |
| `sbr` / `TT_AWD_S2_M` | Hirochi | $33,000 | 454 hp | 1,506 kg | All |
| `nine` / `nine_hotbeams` | Bruckell | $36,000 | 522 hp | 1,301 kg | Rear |
| `bastion` / `battlehawk_M` | Bruckell | $39,000 | 717 hp | 2,131 kg | Rear |
| `etkc` / `kc8x_ttsport_plus_DCT` | ETK | $47,000 | 603 hp | 1,686 kg | All |
| `bolide` / `390gt` | Civetta | $62,000 | 327 hp | 1,401 kg | Rear |
| `scintilla` / `gts` | Civetta | $94,000 | 661 hp | 1,526 kg | Rear |
| `bolide` / `topspeed` | Civetta | $118,000 | 805 hp | 1,251 kg | Rear |

#### Taken cars and papers

- Any car you get into that is not yours is a taken car: "Not yours yet".
- It starts with +6 car heat points.
- It is forgotten the moment you drive another car, with everything that was built into it.
- **Keep it** buys papers. The garage must have a free place.
- Papers = (value of the car)^1.3 / 400, rounded to 50, at least $600. A car without a known value counts as $30,000.

| Value in the game | Papers |
|---|---|
| $10,000 | $600 |
| $30,000 | $1,650 |
| $50,000 | $3,200 |
| $100,000 | $7,900 |

#### What a bust does to your car

- The car stays yours.
- You pay the fine.
- Its car heat is halved.
- A running job fails. A running race is lost.

#### Insurance

Own cars have no insurance. "Insurance" in this mod is only the talk with a driver you hit. See [When you hit somebody](#when-you-hit-somebody).

### Car heat

Car heat is how well the police know one car. It is not the heat of a chase. It stays with the car, is saved with it, and does not exist in Freeplay.

- 0 to 100 points. The level is points / 10.

| Level | Points | Name | Lowest heat of a new chase | A patrol needs to look for | Price of new plates |
|---|---|---|---|---|---|
| 0 | 0 to 9 | Unknown | no change | never | $150 |
| 1 | 10 to 19 | Noticed | 1 | never | $240 |
| 2 | 20 to 29 | Noticed | 2 | 9.1 s | $330 |
| 3 | 30 to 39 | Familiar | 2 | 8.2 s | $420 |
| 4 | 40 to 49 | Familiar | 3 | 7.2 s | $510 |
| 5 | 50 to 59 | Known | 4 | 6.3 s | $600 |
| 6 | 60 to 69 | Known | 4 | 5.3 s | $690 |
| 7 | 70 to 79 | Wanted | 5 | 4.4 s | $780 |
| 8 | 80 to 89 | Wanted | 6 | 3.4 s | $870 |
| 9 | 90 to 99 | Hunted | 7 | 2.5 s | $960 |
| 10 | 100 | Most wanted | 8 | 1.5 s | $1,050 |

The look time is the basic value. A close patrol is up to 1.5 times as quick. Breaking the law makes it 1.6 times as quick. Driving under 50 km/h makes it slower (x 0.6).

#### What makes a car hotter

| What | Points |
|---|---|
| An offence the police know of | Weight x 0.55 (half when the same offence goes on) |
| A chase, while they saw you in the last 5 s | 0.25 x chase heat per minute |
| Getting away | 0.8 x chase heat |
| A taken car | 6 |
| A car won from a rival | 25 |

| Offence | Weight (mild / bad / worst) |
|---|---|
| Speeding | 1 / 2 / 3 |
| Ran a red light | 1.5 |
| Drove on the wrong side | 1.5 / 2.5 |
| Reckless driving | 2 / 3 |
| Street racing | 3 |
| Did not stop for the police | 2 |
| Hit a car | 2 / 3 / 5 |
| Left the scene of a crash | 4 |
| Hit a police car | 6 / 7 / 9 |
| Damaged property | 1 / 2 |
| Robbery | 10 |
| Revving at the police | 1 |
| Broke the law (other) | 1 |
| Known car | 1 / 1.5 / 2 |

"Stole a car" (weight 5) is in the code but not used.

#### What makes a car cooler

| What | Points | Cost |
|---|---|---|
| Driving with nobody after you | 0.35 per minute | Free |
| Parked in the garage while you drive another car | 1.2 per minute | Free |
| A paid traffic fine | 4 | The fine |
| Busted | Half of all points | The fine |
| Busted with the Lawyer | A further 60 % of what is left | See Crew |
| Respray at a garage | Up to 25 | $250 |
| New plates | Up to 45 | $150 + $90 x level |
| Plate maker | 30 / 40 / 50 | See Crew |

- Paint and plates only help when the car has gained 4 points or more since the last time. Each has its own count.
- "The police have not seen the last colour yet, so this one changes nothing" and "They do not know these plates yet" mean it did not help.
- Paint in the tuning garage does **not** cool the car. Only a respray garage does.
- A respray also cools the car when the police saw you drive in. Only the chase does not end then.

#### What car heat changes

- **Start of a chase:** heat = the higher of the table value and (normal heat + level / 3, rounded down). At most 9.
- **Recognised:** from level 2 a patrol that looks long enough gives the order to stop: "They recognised your car". The stop is at heat 1. The fine is $120, from level 5 $240, from level 8 $400. It does not happen during a chase, in a garage, or right after a stop.
- **Range:** a patrol notices things 100 m away. From level 2 it is 6 m more for each level.
- **More patrols:** the pause between two patrols near you is 15 to 60 s. It is 7 % shorter for each level.
- **Second patrol:** the chance is 25 % + 5 % for each level.
- A message warns you from level 2 on: "The police know this car now. New plates or new paint help".

Code: `ge/extensions/beamforspeed/lib/carbook.lua` (NAMES, START, startHeat, cool, renew), `ge/extensions/beamforspeed/lib/law.lua` (RULES, recognise), `ge/extensions/beamforspeed/traffic.lua` (patrol)

### The ten rivals

Career only. You beat them from number 10 to number 1.

| No. | Name | Car (model / config) | Drive | Race | Street wins needed | Best heat needed | Stake | Car counts as | Cash if your garage is full |
|---|---|---|---|---|---|---|---|---|---|
| 10 | Mara Quill | Ibishu `bx` / `street_tuned_M` | Rear | Sprint | 2 | 2 | $600 | $14,000 | $7,000 |
| 9 | Dutch | Gavril `barstow` / `kingsnake` | Rear | Top speed | 4 | 3 | $1,000 | $15,000 | $7,500 |
| 8 | Sol | Hirochi `sunburst2` / `street_tuned` | All | Long run | 6 | 4 | $1,600 | $19,000 | $9,500 |
| 7 | Nell Harrow | Bruckell `nine` / `nine_hotrod_60s` | Rear | Sprint | 8 | 5 | $2,400 | $22,000 | $11,000 |
| 6 | Rook | ETK `etkc` / `kc4_street_tuned_M` | Rear | Catch | 10 | 5 | $3,500 | $26,000 | $13,000 |
| 5 | Idris Vane | Cherrier `vivace` / `ardente_tuned` | All | Long run | 13 | 6 | $5,000 | $28,000 | $14,000 |
| 4 | The Twins | Bruckell `bastion` / `street_tuned` | Rear | Sprint | 16 | 7 | $7,000 | $32,000 | $16,000 |
| 3 | Juno Reyes | Hirochi `sbr` / `custom` | All | Long run | 20 | 8 | $10,000 | $42,000 | $21,000 |
| 2 | Halden | ETK `etkc` / `rennspecht_kr_A` | All | Sprint | 24 | 9 | $15,000 | $52,000 | $26,000 |
| 1 | Vera Kade | Civetta `bolide` / `topspeed` | Rear | Long run | 30 | 10 | $25,000 | $90,000 | $45,000 |

| No. | Line | Text | Skill | Style | Power compared with your car | Stake of a rematch |
|---|---|---|---|---|---|---|
| 10 | Knows every side street | Light, quick and patient. Waits for your first mistake. | 0.55 | calm | x 1.04 | $150 |
| 9 | Lives on the long straights | All engine. Hard to pass on a straight, slow through a bend. | 0.58 | wild | x 1.05 | $250 |
| 8 | Best when it rains | Four driven wheels and no fear of a narrow road. | 0.63 | calm | x 1.06 | $400 |
| 7 | Built the car alone | An old body with far too much power. Starts better than anybody. | 0.66 | wild | x 1.07 | $600 |
| 6 | Never says a word | Goes first and dares you to catch up. | 0.70 | calm | x 1.08 | $900 |
| 5 | Owns the hill roads | Brakes late and is gone after every bend. | 0.74 | calm | x 1.09 | $1,250 |
| 4 | Nobody knows which one drives | Two tonnes and no patience. Leaves no room beside it. | 0.78 | wild | x 1.10 | $1,750 |
| 3 | Has never been caught | Races best with the police behind. | 0.83 | calm | x 1.11 | $2,500 |
| 2 | Used to race for money | A real racing driver. No mistakes to wait for. | 0.88 | calm | x 1.12 | $3,750 |
| 1 | Owns this city | The fastest car on the road, and the one everybody talks about. | 0.94 | wild | x 1.14 | $6,250 |

- Power means hp per tonne: yours x (0.9 + 0.25 x skill). The engine is made stronger (at most 2.8 times) or weaker to fit. A better car of yours makes the rival's car stronger too.
- "Best when it rains" and "Races best with the police behind" are only words. They change nothing.

#### Race kinds

| Kind | On the card | Road it needs |
|---|---|---|
| Sprint | SPRINT: Be first at the finish | 1,700 m |
| Top speed | TOP SPEED: Highest speed before the line wins | A 600 m straight that starts within 1,500 m |
| Long run | LONG RUN: All checkpoints, then the finish | 3,200 m |
| Catch | CATCH HIM: Pass him before the finish | 1,700 m |

If the road does not fit, it becomes a sprint. If there is less than 1,700 m but at least 1,200 m, it becomes TAKE THE LEAD.

#### Asking a rival

1. Phone, row "Rivals". The page "Rivals" opens.
2. Pick the card, then Challenge. A rival you have beaten has "Race again".

What has to be true:

- The rival before this one is beaten ("Beat number N first").
- Enough street races won. Every won race counts, also against rivals.
- Highest heat you have ever reached ("Reach heat N first").
- You have the stake in cash.
- You sit in a car, no chase, no job, no other race is on, and the traffic is switched on.
- The rival's car is installed.

For a rematch only the stake and the last two points count.

#### Before the start

1. The car is made out of your sight, about 160 to 450 m away, and drives to you. If there is no place, up to 900 m away.
2. Within 60 m: "X is here". It has 120 s to arrive.
3. Both cars get up to 45 s to be together. Then the race starts.

The race is off, and you keep your stake, when:

- A police chase starts while the rival is on the way.
- The rival does not arrive in time.
- You stand still for 75 s.
- You are more than 300 m away for 60 s (450 m in a Catch).

#### Winning and losing

| Result | What happens |
|---|---|
| First win | You get the stake and the car. The car has 25 heat points (level 2) and counts as bought for the value in the table |
| First win, garage full | You get the stake and half of the car's value in cash |
| Win against a beaten rival | You get 25 % of the first stake. No car |
| Loss | You pay the stake, never below $0. You can ask again at once |
| Off | Nobody pays |

- You lose when: the rival wins, you are busted, you reset the car, leave it, wreck it, stop for 12 s, drive 500 m the wrong way, or run out of time.
- A calm rival gives up when a chase of heat 4 or more has been on for 8 s. That counts as your win.
- The stake is always paid in full. The extra 25 % for police and the half pay of street races do not count here.
- After the race the rival drives off and is taken away out of your sight.
- The save keeps for each rival how often you won and lost.

Code: `ge/extensions/beamforspeed/lib/rivals.lua` (LIST, AGAIN, HOT, FULL, can), `ge/extensions/beamforspeed/rivalwork.lua`, `ge/extensions/beamforspeed/races.lua` (challenge, bring), `ge/extensions/beamforspeed/lib/raceRules.lua` (fit)

### Crew

Eight people you call by phone. You choose who comes along on the page "Crew" (phone, "Choose the crew", not during a chase). You call them with "Call the crew".

#### Rules

- You pay when the call works. A call that does not work costs nothing.
- Each person rests **200 s** after a call. This is not saved.

| Places | Needed |
|---|---|
| 2 | From the start |
| 3 | 5 escapes |
| 4 | 15 escapes |

| Trust level | Calls | Price |
|---|---|---|
| 1 | 0 to 3 | Full |
| 2 | 4 to 11 | 10 % less |
| 3 | 12 or more | 20 % less |

#### People

| Who | Price at level 1 / 2 / 3 | When | What it does | Level 1 / 2 / 3 | Opens with |
|---|---|---|---|---|---|
| Lookout | $350 / $320 / $280 | Any time | Marks roadblocks, spike strips and patrol cars up to 1,500 m away on the map. Hidden patrols stay hidden | 120 / 170 / 220 s | Open |
| Mechanic | $600 / $540 / $480 | Any time | Waits 350 to 900 m ahead for 240 s. Stop within 9 m: the whole car is repaired and the nitrous is full | 5 / 3.5 / 2 s of work | Open |
| Hacker | $700 / $630 / $560 | Any time | The police radio is dead: no roadblocks, no spike strips, no side cars, no calls | 20 / 27 / 35 s | 2 escapes |
| Decoy | $900 / $810 / $720 | Chase | Half of the police follow it. A search goes to a place 700 to 1,400 m behind you | 45 / 60 / 80 s | 3 escapes |
| Plate maker | $800 / $720 / $640 | No chase | New plates where you stand. Stand still. The car needs 5 heat points | -30 / -40 / -50 points | 4 escapes |
| Runner | $1,100 / $990 / $880 | Any time | Brings the car of your garage that the police know least. Stand still. The chase ends: "You got away!" No repair is charged | 5 / 4 / 3 s out of sight | 2 own cars |
| Lawyer | $500 / $450 / $400 | By himself, when busted | You get part of the fine back. The car's heat drops by a further 60 % | You pay 50 / 35 / 20 % of the fine | 2 busts |
| Insider | $1,500 / $1,350 / $1,200 | Chase, from heat 6 | Lowers the chase heat. No roadblocks, spike strips or side cars for 75 / 90 / 105 s | -2 / -2 / -3 heat | Best heat 6 |


#### Lawyer in numbers

- Money back = the part of the fine he saves, minus his price. Never below $0.

| Trust level | Money back only when the fine is over |
|---|---|
| 1 | $1,000 |
| 2 | about $692 |
| 3 | $500 |

Under that you pay the whole fine, he costs nothing, and the car heat still drops.

#### Freeplay

All eight are open. There are 4 places. Lookout, Mechanic, Hacker and Decoy are with you at the start. They cost points, not money.

Code: `ge/extensions/beamforspeed/lib/crew.lua` (PEOPLE, PLACES, TRUST, REST), `ge/extensions/beamforspeed/crewwork.lua` (DO)

### Tuning garage

#### Going in

1. Stop at a repair garage. Pick the row "Tuning" and hold the action key.
2. A damaged car has to be repaired first: "Your car is damaged", with Repair for $X or Drive on.
3. The car is built once behind a black screen, with up to 420 extra parts that are hidden.

- During a chase: "Tuning: lose the police first".
- A car that cannot be changed: "This car cannot be tuned".
- Each step may take 15 s, all of it 30 s. If something fails: "The garage had a problem. Your car is as it was."
- Freeplay: everything is free and no prices are shown.

#### Categories

19 categories in 3 groups. A category without choices for your car is hidden.

| Group | Category | Price when the part has no value of its own | Can be taken off |
|---|---|---|---|
| Looks | Paint | $250, each time | No |
| Looks | Vinyls | $400 | Yes |
| Looks | Bumpers | $350 | Yes |
| Looks | Hood | $350 | No |
| Looks | Spoiler | $250 | Yes |
| Looks | Body kit | $200 | Yes |
| Looks | Lights | $150 | Yes |
| Looks | Details | $60 | Yes |
| Looks | Wheels | $300 | No |
| Performance | Tyres | $120 | No |
| Performance | Engine | $1,200 | No |
| Performance | Turbo | $1,500 | No |
| Performance | Exhaust | $300 | No |
| Performance | Nitrous | $800 | Yes |
| Performance | Gearbox | $900 | No |
| Performance | Suspension | $400 | Yes |
| Performance | Brakes | $300 | Yes |
| Performance | Weight | $300 | Yes |
| Setup | Setup (sliders) | Free | No |

Police gear, licence plates, radio, fuel tank and slots the mod does not know are never shown.

#### Prices and what stays yours

- Price = the value in the game's part file, rounded to 10, $10 to $60,000. A value of 0 is free.
- Left and right, or front and rear, are one item. Their prices are added.
- Taking a part off is free. Nothing is paid back.
- Every part that was on the car when you came in, and every part you buy, is yours for that car **model** for ever. It shows "Yours" and is free to fit again, also on another car of the same model.
- Paint costs $250 every time.
- Looking costs nothing. You pay for the whole basket at once.

#### At once or loaded

| Part | How it shows |
|---|---|
| Parts that came along at the start | At once |
| Up to 30 kinds of wheels | At once |
| More than 30 kinds of wheels | 16 around the chosen one come along, 44 while you are in Wheels |
| Parts that did not come along | Loaded after you stay on one for 0.6 s, with a short dark screen ("FETCHING MORE PARTS") |
| Vinyls | Loaded each time ("PUTTING IT ON") |
| Engine, turbo, gearbox, nitrous | "Nothing to see from outside" |
| Some parts | "You will see it when you leave the garage" |

#### Sliders

- They are the car's own settings. Order: wheel alignment, suspension, wheels, brakes, transmission, differentials, engine, others.
- Ride height, camber and toe move while you drag. The rest works after you leave.
- One step is the car's own step, or 1/50 of the range.
- Left out: fuel, force feedback, headlight angle, steering centre, nitrous values.

#### Paint

- 24 colours: Arctic white, Silver, Steel grey, Graphite, Night black, Sand, Race red, Blood red, Burnt orange, Sunset, Taxi yellow, Lemon, Acid green, Grass, British green, Mint, Turquoise, Petrol, Sky, Rally blue, Midnight blue, Violet, Plum, Hot pink.
- 6 finishes: Gloss, Metallic, Pearl, Satin, Matte, Chrome.
- It does not lower car heat.

#### Bars

Each bar goes from 0 to 1. A gain is green, a loss is red.

| Bar | How it is computed |
|---|---|
| Top speed | (top speed in m/s - 30) / 75. Top speed comes from 85 % of the power against the air |
| Acceleration | 1.12 - (seconds from 0 to 100 km/h - 2) / 14. The time is simulated with power, weight and tyre grip |
| Handling | (grip - 0.5) / 0.9 x 0.75, + up to 0.17 for sport suspension, + (1,500 - kg) / 1,500 x 0.1 |
| Braking | (1.1 - (metres from 100 km/h to 0 - 26) / 48) x 0.7, + up to 0.3 for brake force |
| Toughness | (kg - 600) / 3,000, + up to 0.18 for a roll cage (full) or a heavy bumper, bullbar or stiffening (half) |

- Facts shown next to them: power in hp, weight in kg, 0 to 100 km/h in seconds.
- Power comes from the torque curve of the engine part, with turbo and supercharger.
- Sport suspension is guessed from the names of the parts.

#### Camera

- 11 views: car, side, front, hood, rear, exhaust, front wheel, rear wheel, engine, rear engine, inside. The category picks the view. A move takes 1.1 s.
- Drag with the mouse or use the right stick to turn it, from 2 degrees below to 65 degrees above. The mouse wheel or the triggers zoom, 0.55 to 1.8 times the distance.
- After 7 s without input it turns slowly by itself (2.2 degrees per second).
- The hood is see-through at Engine and Turbo.

#### Controls

| Action | Keyboard | Gamepad |
|---|---|---|
| Move | Arrow keys | D-pad |
| Take it | Enter | A |
| Back / leave | Esc | B |
| Undo (up to 60 steps) | Home | X |
| Next category | Up to the category row, then arrow keys | LB / RB |

Mouse: the first click shows a part, the second click takes it.

#### Leaving

- Nothing unpaid: you leave at once.
- Unpaid parts: Buy and leave, Leave without, or Stay. Too little money: "Not enough money".
- The car is built once more with only the paid parts. The fuel level stays.
- If the mode closes while you are inside, only paid parts stay.

Code: `ge/extensions/beamforspeed/tuning.lua`, `ge/extensions/beamforspeed/lib/tuningRules.lua`, `ge/extensions/beamforspeed/lib/tuningStats.lua` (of), `ge/extensions/beamforspeed/lib/tuningLoad.lua`, `ge/extensions/beamforspeed/lib/tuningCamera.lua`, `ui/modules/apps/BeamForSpeedGarage/garage.js`

### Menu screens

#### Where it opens

- A tile "Beam for Speed" in BeamNG's main menu, and a second button under More.

#### Pages

| Page | What is on it |
|---|---|
| Title | Play, How to play, Main menu |
| Play | Freeplay, Career (Beta), Police RTS (Not available yet) |
| Career | 3 save cards: car, map, play time, date, money, a note if something is wrong. An empty card says "New game" |
| Buttons on a save card | Cars (more than 1 car), Change map, Start over, Delete |
| Maps | "You start at a garage." With an old save: "Your car and money come with you." |
| First car | 4 cards with bars. "You start with $1,500.", button "Start with this car" |
| Your cars | "Which one do you take?" Buttons: Go on, Drive this one |
| How to play | List of the keys |
| Freeplay setup, car list | Freeplay only |

Esc or right click goes back. Mouse, wheel, keyboard and gamepad work on every page.

#### Pause menu

The pause menu has a tab "Beam for Speed":

- Mode, map, play time, highest heat, money, rules.
- "Save and go to the main menu". A running chase or job ends.
- The keys.
- Options: the Debug switch. It shows the Police Command window.

#### Pages while you drive

| Page | Opens from |
|---|---|
| Your cars, Cars for sale | Repair garage |
| Crew | Phone |
| Rivals | Phone |
| Tuning garage | Repair garage |
| Settings window | K: minutes with a full tank, job numbers, "Give up the job", traffic, start or stop a chase, Leave |

Time stands still on the card pages.

Code: `ui/ui-vue/mods/beamforspeedmenu/` (menu.js, career.js, Tile.vue, PauseCard, KeysCard, OptionsCard), `ui/modules/apps/BeamForSpeedDeck/deck.js`, `ge/extensions/beamforspeed/deck.lua`

### What unlocks what

There is no reputation and no XP. Parts, cars for sale, jobs and maps are open from the start.

| Unlock | Needs |
|---|---|
| Hacker | 2 escapes |
| Decoy | 3 escapes |
| Plate maker | 4 escapes |
| Runner | 2 own cars |
| Lawyer | 2 busts |
| Insider | Best heat 6 |
| Third crew place | 5 escapes |
| Fourth crew place | 15 escapes |
| Each rival | The rival before, street wins, best heat, stake |

Code: `ge/extensions/beamforspeed/lib/crew.lua` (open, places), `ge/extensions/beamforspeed/lib/rivals.lua` (can)

## How the code is built

### Where things live

| Folder | Runs in | What it does |
|---|---|---|
| `policecommand/lua/ge/extensions/policecommand` | Game engine Lua | The police: one chase from start to end |
| `policecommand/lua/ge/extensions/beamforspeed` | Game engine Lua | The game mode around it: traffic, races, events, money, career, garages |
| `.../lib` in both | Game engine Lua | The rules. Plain Lua without calls to the game, so tests can run them |
| `policecommand/lua/vehicle/extensions` | Inside each car | Drivers, nitrous, damage, switches |
| `policecommand/lua/vehicle/controller/beamforspeed` | Inside each car | `darkScreen.lua`, a cheap stand-in for dashboards drawn by web pages |
| `policecommand/ui/modules/apps` | The game's browser | The displays, plain JavaScript |
| `policecommand/ui/ui-vue/mods` | The game's browser | Small hooks that put those displays and pages into the game's own interface |
| `policecommand/vehicles` | Game data | Five police car builds, as lists of the game's own parts |
| `policecommand/art` | Game data | Models, pictures and sounds of the mod |
| `policecommand/settings/inputmaps` | Game data | The default keys |

The folder is called `policecommand` because the police came first. Everything the game loads depends on that name.

### Who starts whom

`policecommand/scripts/policecommand/modScript.lua` runs when the game loads the mod. It keeps six extensions alive across map changes:

| Extension | Job |
|---|---|
| `policecommand_boxTest` | Runs one chase. The name is old: it is the real chase runner, not only a test |
| `beamforspeed_main` | The game mode. Does nothing until it is started |
| `beamforspeed_career` | Title screen, saves, loading a map with the right car, pause menu page |
| `beamforspeed_loading` | The loading screen |
| `beamforspeed_tuning` | The tuning garage |
| `beamforspeed_deck` | The page with cards in a row: your cars, cars for sale, crew, rivals |

```
title screen (menu.js)
  career.lua            loads the map and the car, then main.start()
    main.lua            your car, nitrous, fuel, garages, jobs, the action key, saving
      owned.lua         own cars and car heat          (career)
      crewwork.lua      the crew                       (career)
      rivalwork.lua     the ten rivals                 (career)
      phone.lua         the phone
      cockpit.lua       car switches, where your car is on the screen
      glow.lua          nitrous flames
      extras.lua        passes everything on to the city
        powers.lua      oil, smoke, jammer, pulse
        life.lua        the city: law, patrols, crashes, chase start and end, result page
          traffic.lua   every civilian and patrol car
          races.lua     street races
          events.lua    road events
          boxTest.lua   the police chase
```

`boxTest.lua` in turn uses `tactics.lua` (what the team does), `dispatch.lua` (which cars come, roadblocks, strips), `gadgets.lua` and `gadgetView.lua` (EMP, grappler), `air.lua` and `helicopter.lua`, `search.lua`, `voices.lua` and `hudFeed.lua`.

### What happens every frame

1. `beamforspeed_main.onUpdate` runs the mode: garages, key, nitrous, phone, then `extras.update`.
2. `extras.update` reads your car and the police cars, then calls `life.update`. That moves traffic, law, races and events.
3. `policecommand_boxTest.onUpdate` runs the chase: positions, tactics, dispatch, gadgets, helicopter, radio.
4. Orders go to cars as text with `queueLuaCommand`. The driver inside the car works on its own between two orders.
5. Cars answer the same way: they call back into `beamforspeed_main`, `beamforspeed_races`, `beamforspeed_events` or `policecommand_boxTest`.
6. `onPreRender` places flames and panels after physics, so they do not lag behind the car.

`main.lua` looks around five times a second and sends the display 20 messages a second.

Nearly every part is called through a guard (`safely` or `try`). A fault is written to the log once and the rest goes on.

### Messages to the screens

| Message | From | Read by |
|---|---|---|
| `BeamForSpeedHud` | main.lua | The driving display: money, nitrous, fuel, race, event, phone, powers |
| `PoliceChaseHud`, `PoliceChaseRoads` | boxTest.lua | The chase display: map, heat, radio, warnings |
| `BeamForSpeedResult` | life.lua | The page after a chase or a race |
| `BeamForSpeedLoading` | loading.lua | The loading screen |
| `BeamForSpeedGarage` | tuning.lua | The tuning garage |
| `BeamForSpeedDeck` | deck.lua | The page with cards |

The field names are listed in [INTERFACES.md](../dev_tests/INTERFACES.md).

### File by file: the police

Folder `policecommand/lua/ge/extensions/policecommand`.

| File | What it decides |
|---|---|
| `boxTest.lua` | Starts, runs and ends a chase. Owns the units. Every outside call goes through it |
| `helicopter.lua` | Draws and moves Air 1 |
| `gadgetView.lua` | Game side of the gadgets: calls into cars, net, strap, light on the road, warning sounds |
| `lib/tactics.lua` | The brain of the team: picks a play, gives every unit a job |
| `lib/dispatch.lua` | How many cars, which ones, where they join, when roadblocks, strips, funnels and rammers come |
| `lib/heat.lua` | Heat points, the ten levels and what each level allows |
| `lib/fleet.lua` | The list of police vehicles and when each may come |
| `lib/support.lua` | Where help from ahead goes: cars, roadblocks, strips, cars in side roads |
| `lib/backup.lua` | Where a fresh car joins, out of sight |
| `lib/roles.lua` | What a car close to you has in mind right now |
| `lib/priority.lua` | Which car is right for what, and who lets whom past |
| `lib/boxin.lua` | Boxing in |
| `lib/rolling.lua` | The rolling roadblock |
| `lib/rammer.lua` | The heavy head-on unit |
| `lib/turnram.lua` | Hits you while you turn round |
| `lib/funnel.lua` | Closes side roads before a trap |
| `lib/roadblock.lua` | What cars in a roadblock do |
| `lib/hazards.lua` | Where the free passage past a roadblock or strip is |
| `lib/gadgets.lua` | Rules of EMP and grappler |
| `lib/warnings.lua` | What is about to hit you, for ears and eyes |
| `lib/habits.lua` | Learns how you drive during the chase |
| `lib/officers.lua` | The four characters behind the wheel |
| `lib/sight.lua` | One rule for all: can somebody in one car see another car |
| `lib/blind.lua` | What smoke does to a police driver |
| `lib/search.lua` | The search after you are out of sight |
| `lib/air.lua` | How the helicopter flies and what it sees |
| `lib/pullover.lua` | The traffic stop at heat 1 and 2 |
| `lib/arrest.lua` | The meter that ends in an arrest |
| `lib/fitness.lua` | Is this police car still any use |
| `lib/trouble.lua` | Places where police cars got stuck |
| `lib/surface.lua` | What the police know about grip |
| `lib/voices.lua`, `lib/clipLengths.lua` | The radio: who says what, and how long each clip is |
| `lib/hudFeed.lua` | Turns the chase into the message for the display |
| `lib/pathframe.lua` | Your path as a coordinate system: metres ahead, metres to the side |
| `lib/roadnet.lua`, `lib/roadline.lua` | The map's roads as a network, and a "keep straight on" route |
| `lib/raceline.lua` | The racing line through bends |
| `lib/history.lua`, `lib/minds.lua`, `lib/windowStyle.lua` | Debug windows |

### File by file: the game mode

Folder `policecommand/lua/ge/extensions/beamforspeed`.

| File | What it decides |
|---|---|
| `main.lua` | The mode itself |
| `rulebook.lua` | Freeplay or career, arcade or realistic |
| `career.lua`, `lib/career.lua` | Saves, maps, start cars, options |
| `loading.lua` | Loading screen |
| `world.lua`, `lib/places.lua` | Pumps, garages, their markers, which car can be taken |
| `lib/wallet.lua` | Money, points, statistics |
| `lib/fuel.lua`, `lib/garage.lua` | Prices of fuel, repair and respray |
| `lib/smallmap.lua` | The way on the small map |
| `lib/nitrous.lua`, `glow.lua` | The nitrous bar, its flames |
| `powers.lua`, `lib/powers.lua` | The four powers |
| `phone.lua`, `cockpit.lua`, `carcard.lua`, `cashview.lua`, `finishline.lua` | Phone, switches, panel at a racer, robbery view, finish gate |
| `extras.lua`, `life.lua` | The city: connects traffic, law, races, events and the chase |
| `lib/law.lua` | Offences, witnesses, fines, calls to the police |
| `lib/lookout.lua`, `lib/speedtrap.lua`, `lib/hidingplace.lua`, `lib/detector.lua` | Police that only have a description, speed guns, hidden cars, radar detector |
| `lib/aftermath.lua` | What police cars and wrecks do after a chase |
| `lib/hideouts.lua` | Hideouts during a search |
| `lib/rewards.lua`, `lib/chasestats.lua`, `lib/chasewatch.lua` | Small rewards, statistics and records, noticing how a chase ended |
| `lib/carwords.lua` | How the police describe your car |
| `traffic.lua` and `lib/traffic*.lua` | The traffic: who lives where, how they drive, junctions, copies |
| `events.lua` and `lib/event*.lua` | The road events |
| `races.lua`, `lib/raceRules.lua`, `lib/raceRoute.lua` | Races: asking, kinds, prizes, routes |
| `lib/racePilot.lua`, `lib/racePlan.lua`, `lib/smoothWay.lua` | How an opponent drives |
| `lib/jobs.lua` | Jobs |
| `owned.lua`, `lib/carbook.lua` | Own cars and car heat |
| `crewwork.lua`, `lib/crew.lua` | The crew |
| `rivalwork.lua`, `lib/rivals.lua` | The ten rivals |
| `tuning.lua` and `lib/tuning*.lua` | The tuning garage |
| `deck.lua` | The page with cards |
| `lib/pace.lua`, `lib/meter.lua`, `lib/slim.lua`, `lib/screens.lua` | Frame rate: fewer cars, measuring, lighter cars |
| `telemetry.lua` | Records how you and your opponent drive |

### File by file: inside the cars

Folder `policecommand/lua/vehicle/extensions`.

| File | In which car | What it does |
|---|---|---|
| `policecommand/driver.lua`, `driverCore.lua` | Police, racers | Gets a point and a speed, drives there without hitting things |
| `policecommand/pursuit.lua` | Police, racers | Throttle, brake and steering |
| `policecommand/senses.lua` | Every driven car | Solid things around it, grip, ground |
| `policecommand/gadgets.lua` | Hit cars | What EMP and grappler do |
| `policecommand/watcher.lua` | Your car | Only reads: pedals and damage |
| `policecommand/fugitive.lua`, `suspect*.lua` | A computer suspect | Test chases without a player |
| `beamforspeed/car.lua`, `bottle.lua`, `shove.lua` | Your car | Nitrous, fuel use, what the car reports |
| `beamforspeed/mend.lua`, `kinds.lua` | Your car | Damage by kind, repairing one kind |
| `beamforspeed/controls.lua` | Your car | ESC, ABS, 4WD, differentials and other switches |
| `beamforspeed/racer.lua` | An opponent | Race driving |
| `beamforspeed/getaway.lua`, `helm.lua` | Event cars | The fleeing truck, the car you push |

### Files the mod writes

All in the game's user folder (`current`).

| File | What is in it |
|---|---|
| `settings/beamforspeed/save.json`, `save2.json`, `save3.json` | Career slots 1 to 3: money, statistics, records, bought parts, own cars, crew, rivals |
| `settings/beamforspeed/career1.json` to `career3.json` | The same slots: map, place, car with parts and paint, rules, time played, a copy of the money file |
| `settings/beamforspeed/cars/` | One file per own car in the garage |
| `settings/beamforspeed/deleted_*.json`, `broken*.json` | The last deleted save of a slot, and files that could not be read |
| `settings/beamforspeed/options.json` | Debug switch, last mode, last Freeplay choice |
| `settings/beamforspeed/maps.json` | How many roads each map turned out to have |
| `settings/beamforspeed/traffic/` | Shapes of the traffic cars, made at the first start |
| `policecommand/boxtest_*.json` | A recording of each chase: positions, jobs, heat, frame rate |
| `beamforspeed/drives/drive_*.csv` | A recording of your driving and your opponent's, 10 times a second, at most 40 files |

Nothing is sent anywhere.

### Tests and tools

You need Windows, Python 3, a LuaJIT `lua51.dll` (the one from OBS Studio is used unless `LUA51_DIR` names another folder) and BeamNG.drive in the standard Steam folder.

| What | How |
|---|---|
| One test | `python dev_tests/run_lua.py dev_tests/law_test.lua` |
| Pictures of the menu | `node dev_tests/menu_shots.mjs <folder> 1920x1080 home,play` |
| Pictures of the driving display | `node dev_tests/hud_shots.mjs <folder>` |
| Pictures of the tuning garage | `node dev_tests/garage_shots.mjs <folder> 1920x1080` |
| Pictures of the card pages | `node dev_tests/deck_shots.mjs <folder> 1920x1080` |
| A race against traffic on a real map | `dev_tests/race_drive_test.lua` |
| A whole chase without the game | `dev_tests/chase_sim.lua`, `dev_tests/fast_sim.lua` |
| Reading a recorded chase | `dev_tests/chase_trace.py`, `chase_where.py`, `pursuit_stats.py` |
| Radio clips | Edit `voice_lines/make_script.py`, then `split_takes.py`, then `make_clips.py` |
| Map data for the tests | `dev_tests/make_roads.py`, `make_world.py`, `make_things.py` |

`dev_tests/mock_game.lua` stands in for the game. Some tests need map data or sounds that are not in this repository, see the [readme](../README.md#for-developers).

### Limits of the game to know about

- Lua is LuaJIT 5.1: at most 200 local variables per file.
- The Lua compiler is switched off in the police and traffic files. It was measured faster that way.
- Making a car stutters the game. All cars are made during loading and hidden, not created and deleted.
- The game's browser draws without the graphics card. Few layers, only `transform` and `opacity` move.
- Car widths given by the game include the mirrors.
- Real cars answer the wheel late and turn less than ordered. Tests must include a dead time.
- A dashboard drawn by a web page costs a browser of its own per car. Police and traffic cars get a dark one.
- Resetting a car repairs it. The mod puts the other damage back after a partial repair.

### Design rules

Decisions that shaped the mod. Keep them when you change something.

**Police**
- They act on what they can see. A call sends them to the place of the crime, not to you.
- Every danger is announced before it hits.
- Who rams from a side road is heavy and has a bullbar.
- Spike strips are wide, never the whole road, and mostly on your side.
- Heat rises slowly. Heat 10 must feel like heat 10.
- No name tags above police cars.
- The radio is calm and professional. Command orders a leader, the leader orders the members. "pit" is spoken as a word. No talk about boxing in when nobody is near you.

**Races and traffic**
- Opponents brake once and progressively, go through gaps by real width, take risks and use the full power of the car.
- One smooth line for the whole route. No fixes for single places on the map.
- Never start a race by pushing or following. The player asks.
- People in the traffic react like people: mostly not at all, and each in their own way.
- Somebody who was stopped by the police does not drive on.
- Nothing on the screen may wait for ever. Every wait has an end.

**Events and screens**
- Events are optional. One quiet line in the top middle, never an order.
- No texts that something is nearby. Texts only for what the key does right here.
- On the driving display nothing is tilted, there is no damage indicator, and the bottom panels stand next to the round dials.
- Every screen uses the shared design in `BeamForSpeedStyle/style.js`. The rules are in [DESIGN.md](../dev_tests/DESIGN.md).
- No chase replay and no police scanner.

**Speed of the game**
- More police or traffic must never cost frames. Check the `Frame rate, last minute` and `Time of a frame in ms` lines in the game's log.

### Where to start for a change

| You want to change | Start in |
|---|---|
| What happens at a heat level | `policecommand/lib/heat.lua`, then `lib/fleet.lua` and `lib/dispatch.lua` |
| A police move | `policecommand/lib/tactics.lua` and the file of the move |
| A gadget | `policecommand/lib/gadgets.lua`, `gadgetView.lua`, vehicle `policecommand/gadgets.lua` |
| What counts as a crime, and fines | `beamforspeed/lib/law.lua` |
| Prizes and money | `lib/wallet.lua`, `lib/rewards.lua`, `lib/raceRules.lua`, `lib/jobs.lua`, `lib/garage.lua` |
| How opponents drive | `lib/racePlan.lua`, `lib/racePilot.lua`, `lib/smoothWay.lua`, vehicle `racer.lua` |
| How traffic drives | `lib/trafficmind.lua`, `lib/trafficjunction.lua` |
| A new road event | `lib/eventkinds.lua`, rules of the fields at the top of `lib/eventcore.lua` |
| A rival or crew member | `lib/rivals.lua`, `lib/crew.lua` |
| The driving display | `ui/modules/apps/BeamForSpeedHud/hud.js`, in a chase `PoliceChaseHud/hud.js` |
| The menus | `ui/ui-vue/mods/beamforspeedmenu/menu.js` |
| A radio line | `voice_lines/make_script.py` and `policecommand/lib/voices.lua` |

After a change: run the test with the same name as the file, copy `policecommand` into `mods/unpacked`, restart the game.

### Releases

GitHub makes a release by itself: every push to `main` that changes `policecommand/` builds `beam_for_speed.zip` and publishes it as the next version (0.1.0, 0.1.1, ...). The notes list the commits since the last one.

- Another number, or a release without a change: on GitHub, Actions, Release, Run workflow, and type the version.
- A push without a release: put `[skip ci]` into the commit message.
- The zip holds only files that are in Git, so never the sounds listed in `CREDITS.md`.
- Build one yourself: `python dev_tests/make_release.py 0.0.0`.

Code: `.github/workflows/release.yml`, `dev_tests/make_release.py`

### Not built yet

- The Police RTS mode: commanding the police from above.
- Missions with a story.
- 3D models for the grappler and the net. They are drawn as lines.
