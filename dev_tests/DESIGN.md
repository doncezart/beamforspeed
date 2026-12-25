# The look of Beam for Speed

One file holds it: `policecommand/ui/modules/apps/BeamForSpeedStyle/style.js` (window.BeamForSpeedStyle). A screen has no colour, font, corner or icon of its own.
See it all on one page: `dev_tests/design_preview.html`. Sizes are points: 1080 points = the height of the screen.

## Rules (light and depth, 24 Dec 2026)
1. **Every part has one lamp.** The light comes from the thing that matters: the needle, the number, the icon, the chosen row. It lies around it as a soft pool (`light`) and touches the lower edge of its surface as a thin line (`ray`).
   Never a glow around a whole box, never a coloured edge with nothing that shines on it.
2. **Containers are quiet.** A dark shade that fades out at its ends (`slab`), just dark enough to read white text in daylight. No outline, no texture, no stripes, no coloured fill.
3. **Colours are flat, and each has one job.** white = numbers, lit, full. orange = you, what is chosen, the thing to do. red = police against you, a loss. yellow = watch out, middle heat. green = a gain. ice = safe, hidden, nitrous.
   The only gradient on a letter is the logo.
4. **Chosen = lit.** Rows, buttons, cards: orange light from the left or from below plus the thin lit edge (`pick`, `--lit`, `--lit-edge`); the others stand in the shade. One chosen thing on a screen.
   While a key is held, flat orange fills the row from the left. Switched on but not chosen: a small orange dot or a check mark.
5. **The middle is far away.** On the driving display nothing is tilted (tried and removed on 25 Dec 2026). On pages the parts at the sides are turned towards the middle, 9 to 15 degrees. The middle card stands further back or is the big one. Pages are darker at the edges.
   The phone stays upright. Small text is never tilted so far that it looks like italics.
   In CSS: `perspective` on the box right around the tilted parts, no `preserve-3d` on a page: what leans away would lie behind the page and the mouse cannot reach it.
6. **The bottom middle is where things happen.** Driving: warnings in the middle, the switches of your car on the left wing with what is near above them, your powers on the right wing. Pages: the categories or the details of what is chosen.
   The wings are the ordinary soft slabs (`slab`), straight, as wide as what is in them. Tried and dropped: tilted, a blurred shade without a shape, a square column on a line. They sit right next to the round map and the speedometer (`BESIDE` in hud.js), not next to the middle. There is no damage indicator while driving: the owner had it removed (round Y).
7. **Letters.** Wide upright capitals (`FACE.race`, `--race`) for titles, names and big numbers. Leaning ones (`FACE.move`) only for the logo and the big moments: BUSTED, YOU GOT AWAY, 3 2 1. Everything one reads as a sentence: `--text`, normal case.
   Sizes: 14 note, 16 small, 19 body, 23 lead, 32 title. Nothing under 14. Numbers that change have a cell for each digit.
8. **Money is white,** a sum you just got is green, one you lose is red.
9. **One orange button at most** on a screen: the one that goes on (Start, Buy). Lit from above when it is chosen.
10. **Shape:** round corners, 5 keys, 8 rows and buttons, 14 cards. Instruments are circles.
11. **Edges:** 64 from the sides of a page, 48 for the driving display. What stands on the left starts on the same line on every page.
12. **Moving:** 160 ms, ease out, only transform and opacity. Nothing blinks except danger that hits within a second.
13. **Icons** come from the one set. The same thing has the same sign on the map, the phone, the garage and the menu.

## The driving display: every corner has one subject
- top left: voices (police radio)
- top middle: heat and units, right below it busted / escape. Below that what they want from you
- top right: you (money, the job / race / event, what you were paid)
- bottom left: around you (map; above it how close they are)
- bottom right: your car (instrument; above it short news)
- bottom middle: right now (warnings: PIT, EMP; left of it the switches of your car and above them who is near, right of it your powers; above it the key to press)

Ideas for features that do not exist yet, drawn by these rules: `dev_tests/concepts.html?s=risk|city` (the crew and the row of cards are in the game now, replay and scanner were turned down).
