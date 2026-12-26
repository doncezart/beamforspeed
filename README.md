<div align="center">

# Beam for Speed

**Police chases and street racing for BeamNG.drive**

![An orange sports car chased by the police at night](policecommand/ui/modules/apps/BeamForSpeedStyle/pictures/title.jpg)

BeamNG.drive 0.41 · Beta · Apache 2.0

[Download](https://github.com/doncezart/beamforspeed/releases/latest) · [Install](#install) · [Keys](#keys) · [How it works](docs/How%20it%20works.md) · [Ideas](docs/Ideas.md) · [Contributing](CONTRIBUTING.md)

</div>

## Features

| | | |
|:-:|---|---|
| <img src="docs/icons/police.svg" width="32" alt=""> | **Police that work as a team** | PIT moves, boxing in, rolling roadblocks, spike strips, EMP, grappler, helicopter |
| <img src="docs/icons/heat.svg" width="32" alt=""> | **Ten heat levels** | From a traffic stop with a fine to heavy rammers coming head-on |
| <img src="docs/icons/search.svg" width="32" alt=""> | **They only know what they see** | Lose them behind houses, under trees or in a hideout |
| <img src="docs/icons/car.svg" width="32" alt=""> | **Living traffic** | Drivers who keep their lane, honk, make mistakes and call the police |
| <img src="docs/icons/race.svg" width="32" alt=""> | **Street races** | Seven kinds, against racers you meet on the road |
| <img src="docs/icons/nitro.svg" width="32" alt=""> | **Nitrous and four powers** | Oil, smoke, jammer, pulse |
| <img src="docs/icons/event.svg" width="32" alt=""> | **Road events** | Fourteen kinds, from a flat tyre to an armoured convoy you can rob |
| <img src="docs/icons/garage.svg" width="32" alt=""> | **Career** (beta) | Jobs, tuning, your own cars, a crew and ten rivals |
| <img src="docs/icons/radio.svg" width="32" alt=""> | **Police radio** | More than 2,000 clips in 14 voices |

## Game modes

| Mode | What you get |
|---|---|
| **Freeplay** | Any car, any map. You play for points |
| **Career** (beta) | Three saves. Start with a cheap car and earn dollars. Every car has its own heat |
| **Police RTS** | Planned: command the police from above |

**Arcade** allows everything. **Realistic** (Freeplay only) switches off resets, teleports and taking cars.

## Install

1. Download [**beam_for_speed.zip**](https://github.com/doncezart/beamforspeed/releases/latest/download/beam_for_speed.zip).
2. Put it into `%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods`. Do not unpack it.
3. Turn off the game's own traffic. The mod brings its own.
4. In the main menu, click **Beam for Speed**, then **Play**.

To update, replace the zip. What changed is on the [releases page](https://github.com/doncezart/beamforspeed/releases).

The first start takes longer, because the shapes of the traffic cars are read once.

> [!NOTE]
> Some sounds are missing here, because their licences do not allow sharing them. The mod runs without them. [CREDITS.md](CREDITS.md) lists them and explains how to add your own.

## Keys

| Key | Action |
|:-:|---|
| <kbd>G</kbd> hold | Nitrous |
| <kbd>T</kbd> hold | Do what the screen says: refuel, repair, respray, accept a job |
| <kbd>T</kbd> tap | Directions. Next to a racer: ask for a race |
| <kbd>Y</kbd> | Use the picked power |
| <kbd>U</kbd> | Pick the next power |
| <kbd>O</kbd> | Phone |
| <kbd>[</kbd> | Pick a switch of your car, such as ESC or 4WD |
| <kbd>]</kbd> | Change that switch |
| <kbd>K</kbd> | Beam for Speed window |
| <kbd>Shift</kbd> <kbd>K</kbd> | Road view: roads, car sizes and why the traffic brakes |

You can change them in the game's controls menu.

## Documentation

| Document | What is in it |
|---|---|
| [How it works](docs/How%20it%20works.md) | Every feature with its rules and numbers, and how the code is built |
| [Ideas](docs/Ideas.md) | What could come next |
| [Design](dev_tests/DESIGN.md) | How the screens look, and why |
| [Interfaces](dev_tests/INTERFACES.md) | The messages between the parts of the code |

## For developers

| Folder | Content |
|---|---|
| `policecommand/lua/ge/extensions/policecommand` | The police |
| `policecommand/lua/ge/extensions/beamforspeed` | The game mode |
| `policecommand/lua/vehicle` | What runs inside each car |
| `policecommand/ui` | Driving display, menus, garage |
| `dev_tests` | Tests, simulations and tools |
| `voice_lines`, `sounds` | Radio script and sound tools |

The rules are plain Lua files, so most tests run without the game. You need Windows, BeamNG.drive in the standard Steam folder, Python 3 and a LuaJIT `lua51.dll` (OBS Studio has one, or set `LUA51_DIR`).

To try a change, copy the folder `policecommand` into `mods/unpacked` and take the zip out of `mods`. A push to `main` that changes the mod makes a new [release](docs/How%20it%20works.md#releases) by itself.

```powershell
python dev_tests/run_lua.py dev_tests/tactics_test.lua
```

<details>
<summary>Which tests need more than this repository</summary>

58 of the 70 tests run with what is here. The others:

| Tests | What they need |
|---|---|
| `air`, `heat10`, `race_challenge`, `race_drive`, `races`, `traffic_bodies`, `traffic_jam` | Map data from your copy of the game: `make_roads.py`, `make_world.py`, `make_things.py` |
| `tuning` | A list of the game's car parts. There is no script for it yet |
| `beamforspeed`, `gadgets` | The missing sounds |
| `moves`, `traffic_city` | More than 100 seconds |

Known misses: `races_test` fails one check ("he turned off as well"), and `traffic_city_test` changes from run to run.

</details>

## Licence

[Apache License 2.0](LICENSE). You may use, change and share this project, also inside your own, **if you give credit**:

- Keep the licence and the credits in [NOTICE](NOTICE), with the link to this repository.
- Say in the files you changed that you changed them.

This is a fan project. BeamNG.drive, its cars, maps and names belong to BeamNG GmbH. Sources of voices, sounds and pictures: [CREDITS.md](CREDITS.md).
