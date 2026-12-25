# Credits and what is not in here

**BeamNG.drive** is made by BeamNG GmbH. This is a fan-made mod. It is not made, supported or endorsed by BeamNG. No files of the game are in this repository: the police cars in `policecommand/vehicles` are only lists of the game's own parts. The pictures are renders of the game's cars, made in the game.

**Radio voices.** Generated with ElevenLabs from the script in `voice_lines/`, then made to sound like a radio with `voice_lines/make_clips.py`. They are not recordings of real police officers.

**Sounds in this repository**

| Sound | Where it comes from |
|---|---|
| `count_*`, `detector_*`, `event_new`, `laser_blip`, `patrol_blip` | Calculated, nothing recorded |
| `refuel_*` | Generated with ElevenLabs |
| `art/helicopter/rotor_loop.wav` and the helicopter itself | Calculated by `dev_tests/make_helicopter.py` |

**Sounds that are missing here.** Some sounds of the mod are cut from licensed libraries whose files may not be passed on. They are left out, and the mod stays silent where they would play:

- `policecommand_fx/`: spike strip, side attack, EMP, grappler, net and your four powers
- `beamforspeed/`: nitrous, money, heat up, busted, escaped, directions, new part

You can put in your own: an `.ogg` with the same name in the same folder is enough. The names are in `sounds/make_sounds.py`.
