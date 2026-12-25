"""The radio script: every spoken line is edited HERE and nowhere else.

  python voice_lines/make_script.py                       writes 'Police voice lines.md' (to read), '.csv' (every clip) and takes/*.txt (to generate)
  python voice_lines/make_script.py --again am:stuck_1    puts single lines into an extra take, when one came out badly

PIECES are what a voice records. CLIPS are what the game plays: a callsign and a message put together offline by make_clips.py,
so "Alpha Two." is paid for once and used everywhere. A take that already has its .mp3 is never rewritten: only new or changed
lines go into a new take.
Rules: calm and short, callsign first, plain words, no jokes, no exclamation marks, the suspect is never he or she.
"""
import csv, json, pathlib, re, sys

HERE = pathlib.Path(__file__).parent
MAX_TAKE = 4300                   # characters in one take, ElevenLabs gets < 4500
SEPARATOR = "\n\n[pause]\n\n"
WARM_UP = "Radio check. Reading you clearly. Standing by."   # first line of every take, thrown away

VOICES = {  # what each voice is, for casting and for the page
 "cmd": ("Command operator", "Around 40, clear and level, medium pitch. The desk that passes on the player's orders: even pace, no emotion, every word easy to hear."),
 "al": ("Alpha lead (Alpha One)", "Mid 40s, low and steady, unhurried. Gives short orders like somebody who expects them to be followed; falls in tone at the end of every sentence."),
 "am": ("Alpha member (Alpha Two to Four)", "Around 30, neutral medium voice, a little quicker than the lead. Plain reports, hands on the wheel, no excitement."),
 "bl": ("Bravo lead (Bravo One)", "Late 30s, clearly different from Alpha lead: higher and drier, crisp consonants, brisk but calm."),
 "bm": ("Bravo member (Bravo Two to Four)", "Late 20s, slightly deeper or rougher than the Alpha member so the teams can be told apart. Matter-of-fact, short breaths between sentences."),
 "air": ("Air One (helicopter observer)", "Around 35, relaxed and precise, speaks slightly slower than the ground units and close to the headset microphone."),
 # 25 Dec 2026: more speakers. Cars three and four have their own voice now, and Command, both leads and the helicopter are two people who take turns
 "am3": ("Alpha Three", "Early 30s man, natural and even."), "am4": ("Alpha Four", "Young woman, neutral and clear."),
 "bm3": ("Bravo Three", "Around 40, articulate, a little drier."), "bm4": ("Bravo Four", "Young woman, plain and matter-of-fact."),
 "cmd2": ("Command operator, second shift", "Woman with a deeper, steady voice."), "al2": ("Alpha lead, second shift", "Deep baritone, clear and unhurried."),
 "bl2": ("Bravo lead, second shift", "Measured, precise man."), "air2": ("Air One, second shift", "Middle-aged man, smooth and calm."),
}
# who records what, and with which ElevenLabs model
CAST = {
 "cmd": ("XrExE9yKIg1WjnnlVkGX", "eleven_v4"), "al": ("TxWZERZ5Hc6h9dGxVmXa", "eleven_v4"), "am": ("sB7vwSCyX0tQmU24cW2C", "eleven_v4"),
 "bl": ("iiidtqDt9FBdT1vfBluA", "eleven_v4"), "bm": ("fvVBPXuE7f1iX3dZLKFy", "eleven_v4"), "air": ("XW70ikSsadUbinwLMZ5w", "eleven_v4"),
 "am3": ("7EzWGsX10sAS4c9m9cPf", "eleven_v3"), "am4": ("IbJQnL3ypDWWpYzKugFO", "eleven_v4"), "bm3": ("Gfpl8Yo74Is0W6cPUWWT", "eleven_v4"),
 "bm4": ("HuDndgzjGDEbDtv8yVvz", "eleven_v3"), "cmd2": ("6H1r4Tcvs5iefXXWRtbq", "eleven_v4"), "al2": ("HKFOb9iktHA85uKXydRT", "eleven_v4"),
 "bl2": ("44CMwb4cPyXxxMfAMljI", "eleven_v3"), "air2": ("gUABw7pXQjhjt0kNFBTF", "eleven_v3"),
}
SECOND = {"cmd": "cmd2", "al": "al2", "bl": "bl2", "air": "air2"}   # their clips have a b behind the number: cmd_copy_1b
MEMBERS = {("a", 3): "am3", ("a", 4): "am4", ("b", 3): "bm3", ("b", 4): "bm4"}
TEAMS = {"a": ("Alpha", "al", "am"), "b": ("Bravo", "bl", "bm")}
NUMBER = {1: "One", 2: "Two", 3: "Three", 4: "Four"}

# ---------------------------------------------------------------- what the cars say about themselves and the suspect.
# event: (when it is said, [lines]). Said after the callsign: "Alpha Three. Roadblock in position."
REPORTS = {
 "pursuit": ("The chase begins", ["In pursuit. Vehicle is not stopping.", "Vehicle failed to stop. In pursuit."]),
 "visual_lost": ("Nobody sees the suspect", ["Visual lost.", "No visual on the suspect."]),
 "visual_back": ("The suspect is seen again", ["Visual on the suspect vehicle.", "Suspect in sight. Continuing."]),
 "box_closed": ("The box is closed", ["Box is closed. Reduce speed.", "Suspect is contained. Slow it down."]),
 "box_broken": ("The suspect gets out of the box", ["Suspect is out of the box.", "Box is open. Take positions again."]),
 "ram": ("A car bumps it from behind", ["Making contact from the rear.", "Contact from behind. Stand by."]),
 "pit": ("A car goes for a pit", ["Setting up for the pit.", "Moving in to pit. Keep clear."]),
 "pit_worked": ("The pit worked", ["The pit worked. Close in.", "Suspect has spun. Move in."]),
 "pit_failed": ("The pit did not work", ["The pit failed. Suspect still moving.", "No effect from the pit. Trying again."]),
 "passed": ("A car got past the suspect", ["Past the suspect. Taking the front.", "I'm through. Moving to the front."]),
 "cutoff": ("A car takes a side road to get ahead", ["Taking a side road to get ahead.", "Cutting across to get ahead."]),
 "block": ("A car stands across the road", ["Blocking the road.", "Across the road. In position."]),
 "other_way": ("A car goes round the other way", ["Going around the other way.", "Approaching from the other direction."]),
 "around": ("A car can not follow and looks for another way", ["No access here. Finding another route.", "Unable to follow. Going around."]),
 "stuck": ("A car is stuck", ["Stuck. Continue without me.", "Unable to move. Working on it."]),
 "back": ("A stuck car is free again", ["Moving again. Rejoining.", "Back in the pursuit."]),
 "disabled": ("A car is out", ["Vehicle disabled. Out of the pursuit.", "Vehicle is out of action."]),
 "joining": ("A fresh car joins", ["Joining the pursuit.", "On the way to the pursuit.", "Available. Joining from behind."]),
 "ahead": ("A car waits up ahead", ["Ahead of the suspect. In position.", "In position ahead. Standing by."]),
 "fell_back": ("A car is too far behind", ["Falling behind. Request a unit ahead.", "Unable to keep up. Continuing behind."]),
 "give_way": ("A slow car lets a faster one through", ["Moving over. Go ahead.", "Giving way to the faster unit."]),
 "roadblock_set": ("The roadblock stands", ["Roadblock in position.", "Roadblock is set. Standing by."]),
 "spikes_set": ("The spike strip is out", ["Spike strip in position.", "Spikes are down. Standing by."]),
 "roadblock_passed": ("The suspect got past the roadblock", ["Suspect is past the roadblock.", "Roadblock failed. Suspect still moving."]),
 "spikes_hit": ("The suspect drove over the spikes", ["Spikes effective. Tires are flat.", "Suspect hit the spikes. Tires down."]),
 "spikes_missed": ("The suspect got round the spikes", ["Suspect avoided the spikes.", "Spikes missed. Suspect still moving."]),
 "strip_clear": ("The strip is pulled off the road", ["Spikes removed. Road is clear.", "Strip is clear. Continue through."]),
 "side_go": ("A car comes in from the side", ["Coming in from the side.", "Moving in from a side road."]),
 "rolling_closed": ("The rolling roadblock is closed", ["Rolling roadblock set. Slowing.", "Road ahead is covered. Reducing speed."]),
 "stopped": ("The suspect stopped", ["Suspect has stopped. Close in.", "Suspect vehicle stopped. Hold it there."]),
 "suspect_stuck": ("The suspect wants to go and can not", ["Suspect is stuck. Moving in.", "Suspect can not get free. Close in."]),
 "knocked": ("A crew is knocked out by a hard hit", ["Heavy impact. We are out.", "Hard hit. Crew needs assistance."]),
 "moving": ("The suspect drives off again", ["Suspect is moving again.", "Suspect is driving off. Continuing."]),
 "arrest": ("Caught", ["Suspect in custody.", "Suspect detained. Scene is secure."]),
 "limping": ("The suspect's car is badly damaged", ["Suspect vehicle damaged. Press on.", "Suspect is losing speed. Stay with it."]),
 "offroad": ("The suspect leaves the road", ["Suspect has left the road.", "Suspect is going off road."]),
 "ack": ("Answer to an order or a report", ["Copy.", "Understood.", "Copy that."]),
}
BARE = {"pit_strike": ("The hit itself, no callsign, very short", ["Contact.", "Contact now."])}
# ---------------------------------------------------------------- what the team leaders order. Only the two lead voices record these.
LEAD = {
 "box": ("The leader calls for a box", ["Box it in. Take your positions.", "Box formation. Front, sides and rear.", "Close in and box it."]),
 "catch_up": ("The suspect is pulling away", ["Suspect pulling away. Close up.", "Losing distance. Increase speed."]),
 "squeeze": ("Two cars go left and right, whoever gets a gap passes", ["Split left and right. Take the first gap.", "Approach on both sides. Pass when clear."]),
 "rolling_start": ("Cars ahead form a moving roadblock", ["Form a rolling roadblock.", "Form a line ahead. Slow it down."]),
 "pit_go": ("The leader lets a member pit", ["Clear to pit. Others hold back.", "Go ahead with the pit. Give it room."]),
}
SPOTS = {"front": "Take the front.", "rear": "Take the rear.", "left": "Left side.", "right": "Right side."}
# ---------------------------------------------------------------- Command. Orders are also what the player will be able to give.
ORDERS = {  # name: (button text later, [lines], who can be told: g = ground, x = air)
 "box": ("Box it in", ["Box it in.", "Set up a box."], "g"),
 "pit_ok": ("Pit allowed", ["You are clear to pit.", "Authorized to pit. Use caution."], "g"),
 "pit_no": ("No pit", ["Do not pit.", "Negative on the pit."], "g"),
 "roadblock": ("Roadblock ahead", ["Set up a roadblock ahead.", "Block the road ahead."], "g"),
 "rolling": ("Rolling roadblock", ["Set up a rolling roadblock.", "Get ahead and slow it down."], "g"),
 "spikes": ("Spikes ahead", ["Deploy spikes ahead.", "Set a spike strip ahead."], "g"),
 "fall_back": ("Fall back", ["Fall back. Give it space.", "Drop back. Keep visual."], "g"),
 "hold": ("Hold position", ["Hold position.", "Hold there and wait."], "gx"),
 "search": ("Search the area", ["Search the area.", "Spread out and search the area."], "gx"),
 "pursue": ("Continue the pursuit", ["Continue the pursuit.", "Close the distance."], "gx"),
 "air": ("Air support to me", ["Support needed at my position.", "Move to my position."], "x"),
 "stand_down": ("Stand down", ["Stand down.", "End the pursuit. Stand down."], "gx"),
}
CALLS = {"a1": "Alpha One, Command.", "b1": "Bravo One, Command.", "alpha": "Alpha team, Command.", "bravo": "Bravo team, Command.",
         "all": "All units, Command.", "air": "Air One, Command."}
COMMAND_ALL = {  # after "All units, Command."
 "pursuit": ("Answer when the chase begins", ["Pursuit in progress. Respond.", "Pursuit in progress. Stand by."]),
 "heat_up": ("The heat goes up", ["Response level raised.", "Raising the response level."]),
 "heat_down": ("The heat goes down", ["Response level lowered.", "Lowering the response level."]),
 "escaped": ("The suspect got away", ["Suspect has escaped.", "Contact lost. Pursuit ended."]),
 "funnel_start": ("Side roads are closed before a trap", ["Side roads closing ahead.", "Closing the side roads."]),
}
COMMAND_REPLY = {  # answers, no address: they follow right after a report
 "copy": ("Any report", ["Copy.", "Command copies.", "Received."]),
 "disabled": ("Answer to a car that is out", ["Copy, unit disabled.", "Copy. Remain with your vehicle."]),
 "arrest": ("Answer when it is caught", ["Copy, suspect in custody. All units stand by.", "Copy. Pursuit ended. Remain on scene."]),
 "roadblock_set": ("Answer", ["Copy, roadblock in place."]),
 "spikes_set": ("Answer", ["Copy, spikes in place."]),
 "spikes_hit": ("Answer", ["Copy, spikes effective."]),
 "pit_go": ("A leader wants to pit", ["Copy. You are clear to pit.", "Copy. Authorized to pit."]),
}
AIR = {
 "air_on": ("The helicopter arrives", ["On scene. Observing.", "Overhead. Taking over the commentary."]),
 "air_visual": ("It sees the suspect", ["Visual on the suspect vehicle.", "Suspect in sight from above."]),
 "air_lost": ("It lost the suspect", ["Visual lost.", "No visual. Searching."]),
 "air_off": ("It leaves", ["Leaving the area."]),
 "ack": ("Answer to an order", ["Copy.", "Understood."]),
 "enroute": ("Answer when it is called over", ["Copy. On the way.", "Moving to your position."]),
 "visual_back": ("Seen again", ["Suspect located. Visual confirmed."]),
 "box_broken": ("Commentary", ["Suspect is out of the box."]),
 "roadblock_passed": ("Commentary", ["Suspect is past the roadblock."]),
 "spikes_hit": ("Commentary", ["Suspect hit the spikes. Tires down."]),
 "spikes_missed": ("Commentary", ["Suspect went around the spikes."]),
 "stopped": ("Commentary", ["Suspect vehicle has stopped.", "Suspect is stationary."]),
 "suspect_stuck": ("Commentary", ["Suspect vehicle is stuck."]),
 "moving": ("Commentary", ["Suspect is moving again.", "Suspect is driving off."]),
 "offroad": ("Commentary", ["Suspect has left the road.", "Suspect is off road, still moving."]),
 "limping": ("Commentary", ["Suspect vehicle is damaged and slowing."]),
}

# ---------------------------------------------------------------- more wordings, 25 Dec 2026: behind the first ones, so their numbers stay
def more(table, lines):
    for name, extra in lines.items():
        row = table[name]
        table[name] = (row[0], row[1] + extra) + row[2:]
more(REPORTS, {
 "pursuit": ["Driver refuses to stop. Pursuing.", "Vehicle is running. In pursuit."],
 "visual_lost": ["Suspect is out of sight.", "Lost sight of the vehicle."],
 "visual_back": ["Vehicle in view again.", "Contact. Suspect is ahead."],
 "box_closed": ["All sides covered. Slowing down.", "Box is tight. Bring the speed down."],
 "box_broken": ["Suspect broke through the box.", "Lost the box. Regroup."],
 "ram": ["Bumping the vehicle.", "Pushing from behind."],
 "pit": ["Lining up for the pit.", "In position to pit. Give me room."],
 "pit_worked": ["Good pit. Block the vehicle.", "Suspect has turned around. Close in."],
 "pit_failed": ["Suspect held it. Setting up again.", "The pit did not take. Going again."],
 "passed": ["Got by. I have the front.", "Ahead of the suspect now."],
 "cutoff": ["Using a parallel road.", "Taking a shorter way round."],
 "block": ["Road is blocked at my position.", "Parked across both lanes."],
 "other_way": ["Coming from the opposite side.", "Taking the road from the far end."],
 "around": ["Way is blocked. Turning back.", "Can't get through. Rerouting."],
 "stuck": ["Can't get the vehicle free.", "Held up here. Go on ahead."],
 "back": ["Free again. Catching up.", "Vehicle is clear. Continuing."],
 "disabled": ["Car won't go on. Send a tow.", "We have lost the vehicle. Crew is fine."],
 "joining": ["Close by. Joining you.", "Responding. Coming up behind."],
 "ahead": ["Waiting ahead. Ready.", "Set up down the road. Ready."],
 "fell_back": ["Losing ground. Still following.", "Suspect is faster. Dropping back."],
 "give_way": ["Pass me now.", "Making room. Come through."],
 "roadblock_set": ["Road is closed. Units in place.", "Block is ready. Send it our way."],
 "spikes_set": ["Strip is out. Stay clear.", "Spikes ready on the road."],
 "roadblock_passed": ["Suspect found a gap. Still running.", "Vehicle went past the block."],
 "spikes_hit": ["Direct hit on the spikes.", "Tires are gone. Keep following."],
 "spikes_missed": ["Went around the strip.", "No hit on the spikes."],
 "strip_clear": ["Strip is off the road. Go through.", "Spikes are up. You are clear."],
 "side_go": ["Entering from the side.", "Coming out of the side street."],
 "rolling_closed": ["Lanes covered. Slowing it down.", "We have both lanes. Easing off."],
 "stopped": ["Vehicle is at a stop. Box it in.", "It has stopped. Cover all sides."],
 "suspect_stuck": ["Suspect vehicle can't move.", "It is stuck. Take positions."],
 "knocked": ["Bad impact. Car is finished.", "We took a hard one. Out of service."],
 "moving": ["On the move again.", "It is rolling. Stay with it."],
 "arrest": ["One in custody. No injuries.", "Arrest made. Vehicle is secure."],
 "limping": ["Heavy damage on the suspect.", "It won't last long. Stay close."],
 "offroad": ["Vehicle is off the pavement.", "It has left the roadway."],
 "ack": ["Received.", "Clear."],
})
more(BARE, {"pit_strike": ["Hitting it.", "Turning in."]})
more(LEAD, {
 "box": ["Get around it. Box formation.", "Take your sides. Close the box."],
 "catch_up": ["Gap is growing. Push up.", "Stay on it. Close the gap."],
 "squeeze": ["One on each side. Go when you can.", "Use both sides. First through leads."],
 "rolling_start": ["Get in front and hold the lanes.", "Line up ahead. Bring it down slowly."],
 "pit_go": ["You have the pit. Others stay wide.", "Start the pit when ready. Others back."],
})
more(ORDERS, {
 "box": ["Surround the vehicle."], "pit_ok": ["The pit is approved."], "pit_no": ["Hold off on the pit."], "roadblock": ["Close the road ahead."],
 "rolling": ["Take the lanes in front."], "spikes": ["Get a strip out ahead."], "fall_back": ["Ease off. Keep it in view."], "hold": ["Stay where you are."],
 "search": ["Check the side roads."], "pursue": ["Stay on the vehicle."], "air": ["Need eyes over my position."], "stand_down": ["Break off. Return to patrol."],
})
more(COMMAND_ALL, {
 "pursuit": ["Vehicle is fleeing. Respond.", "Suspect is fleeing. Move in."], "heat_up": ["More units assigned.", "Stepping up the response."],
 "heat_down": ["Scaling back.", "Fewer units needed."], "escaped": ["Suspect is gone. Stand by.", "We have lost it. Resume patrol."],
 "funnel_start": ["Closing off the exits.", "Exits ahead are being closed."],
})
more(COMMAND_REPLY, {
 "copy": ["Copy that.", "Understood.", "Noted."], "disabled": ["Received. Tow is on the way.", "Understood. Help is coming."],
 "arrest": ["Received. All units, secure the scene.", "Understood. Pursuit is over."], "roadblock_set": ["Received. Hold the block.", "Copy. Stay behind your vehicles."],
 "spikes_set": ["Received. Units, mind the strip.", "Copy, strip is out."], "spikes_hit": ["Received. Tires are down.", "Copy. Keep the pressure on."],
 "pit_go": ["Approved. Pick your spot.", "Go ahead with the pit."],
})
more(AIR, {
 "air_on": ["Above you now. Camera is on.", "In the area. I have the road."], "air_visual": ["I have the vehicle.", "Target on camera."],
 "air_lost": ["It went under cover.", "Lost it below. Looking."], "air_off": ["Heading back to base.", "Breaking off. Returning."],
 "ack": ["Copy that.", "Received."], "enroute": ["On my way over.", "Turning toward you now."],
 "visual_back": ["I have it again.", "Back on camera."], "box_broken": ["It slipped out of the box.", "Box is open. It is running."],
 "roadblock_passed": ["It got through the block.", "Past the block, still running."], "spikes_hit": ["Good hit. Tires are down.", "It ran over the strip."],
 "spikes_missed": ["It avoided the strip.", "Strip missed. Still at speed."], "stopped": ["It is standing still.", "No movement from the vehicle."],
 "suspect_stuck": ["It can't get away from there.", "Vehicle is wedged in."], "moving": ["It is rolling again.", "Movement. It is leaving."],
 "offroad": ["It is crossing open ground.", "It has left the pavement."], "limping": ["Heavy damage. It is slowing.", "It is losing speed. Damage visible."],
})

def build():
    """-> pieces {voice: {id: text}}, clips [{name, who, voice, event, when, text, parts}]"""
    pieces, clips = {v: {} for v in VOICES}, []

    def piece(voice, key, text):
        assert pieces[voice].get(key, text) == text, (voice, key)
        pieces[voice][key] = text
        return key

    def clip(who, voice, event, n, when, parts):
        clips.append({"name": f"{who}_{event}_{n}", "who": who, "voice": voice, "event": event, "when": when, "parts": parts,
                      "text": " ".join(pieces[voice][p] for p in parts)})

    def call(voice, team, number, n):   # recorded twice, so two lines in a row do not start with the very same sound
        k = (n - 1) % 2 + 1
        return piece(voice, f"call_{team}{number}_{k}", f"{TEAMS[team][0]} {NUMBER[number]}.")

    for team, (word, lead, member) in TEAMS.items():
        for number in NUMBER:
            who, voice = f"{team}{number}", lead if number == 1 else MEMBERS.get((team, number), member)
            for event, (when, lines) in REPORTS.items():
                for n, text in enumerate(lines, 1): clip(who, voice, event, n, when, [call(voice, team, number, n), piece(voice, f"{event}_{n}", text)])
            for event, (when, lines) in BARE.items():
                for n, text in enumerate(lines, 1): clip(who, voice, event, n, when, [piece(voice, f"{event}_{n}", text)])
        who = team + "1"
        clip(who, lead, "ack", len(REPORTS["ack"][1]) + 1, "Answer to an order", [piece(lead, "ack_team", f"{word} copies.")])
        for event, (when, lines) in LEAD.items():
            for n, text in enumerate(lines, 1): clip(who, lead, event, n, when, [call(lead, team, 1, n), piece(lead, f"{event}_{n}", text)])
        for spot, text in SPOTS.items(): piece(lead, "spot_" + spot, text)
        for s in (2, 3, 4):
            for spot in SPOTS: clip(who, lead, f"spot_{s}{spot}", 1, "Hands out the places", [call(lead, team, s, 1), "spot_" + spot])
            for other in (2, 3, 4):
                for side in ("left", "right"):
                    if other != s: clip(who, lead, f"spot_{s}front_{other}{side}", 1, "Hands out the places", [call(lead, team, s, 1), "spot_front", call(lead, team, other, 2), "spot_" + side])
    for to, text in CALLS.items(): piece("cmd", "to_" + to, text)
    for order, (when, lines, can) in ORDERS.items():
        for to in CALLS:
            if ("x" if to == "air" else "g") not in can: continue
            for n, text in enumerate(lines, 1): clip("cmd", "cmd", f"order_{order}_{to}", n, "Order: " + when, ["to_" + to, piece("cmd", f"order_{order}_{n}", text)])
    for event, (when, lines) in COMMAND_ALL.items():
        for n, text in enumerate(lines, 1): clip("cmd", "cmd", event, n, when, ["to_all", piece("cmd", f"{event}_{n}", text)])
    for event, (when, lines) in COMMAND_REPLY.items():
        for n, text in enumerate(lines, 1): clip("cmd", "cmd", event, n, when, [piece("cmd", f"{event}_{n}", text)])
    for event, (when, lines) in AIR.items():
        for n, text in enumerate(lines, 1):
            k = piece("air", f"call_air_{(n - 1) % 2 + 1}", "Air One.")
            clip("air", "air", event, n, when, [k, piece("air", f"{event}_{n}", text)])
    for first, second in SECOND.items():            # the same lines once more by somebody else
        pieces[second] = dict(pieces[first])
        clips += [dict(c, name=c["name"] + "b", voice=second) for c in clips if c["voice"] == first]
    return pieces, clips

def seconds(text): return 0.25 + len(text) / 16     # a calm radio voice, roughly; the button noises come on top

def check(pieces, clips):
    assert len({c["name"] for c in clips}) == len(clips), "two clips with one name"
    for voice, lines in pieces.items():
        for key, text in lines.items():
            assert not re.search(r"!|\bPIT\b|\bPit\b|\b(he|him|his|she|her|guy|buddy|dude)\b", text), (voice, key, text)
            assert re.fullmatch(r"[A-Za-z',. ]+", text) and text.endswith("."), (voice, key, text)
    for c in clips: assert seconds(c["text"]) <= 3.5, (c["name"], c["text"], round(seconds(c["text"]), 1))

def in_order(lines):
    """Callsigns are spread between the messages: said one after the other they would sound like counting."""
    calls, rest = [k for k in lines if k.startswith(("call_", "to_"))], [k for k in lines if not k.startswith(("call_", "to_"))]
    calls.sort(key=lambda k: (k[-1], k))            # the two versions of a callsign far apart
    out, step = [], max(1, len(rest) // (len(calls) + 1))
    for i, k in enumerate(rest):
        out.append(k)
        if i % step == step - 1 and calls: out.append(calls.pop(0))
    return out + calls

def audio(path): return next((path.with_suffix(e) for e in (".mp3", ".wav", ".ogg", ".flac", ".m4a") if path.with_suffix(e).exists()), None)

def take_files(folder, voice): return sorted(folder.glob(voice + "_*.json"), key=lambda p: int(p.stem.split("_")[1]))

def write_takes(folder, pieces, again=(), fresh=False):
    """takes/<voice>_<n>.txt to paste, and a .json with the same lines and their names, for split_takes.py."""
    folder.mkdir(parents=True, exist_ok=True)
    out = []
    for voice, lines in pieces.items():
        todo, number = dict(lines), 0
        for f in [] if fresh else take_files(folder, voice):
            if not audio(f):
                if again: number = max(number, int(f.stem.split("_")[1]))
                else: f.unlink(); f.with_suffix(".txt").unlink(missing_ok=True)   # never generated: written again below
                continue
            number = max(number, int(f.stem.split("_")[1]))
            for key, text in json.loads(f.read_text(encoding="utf-8")):
                if todo.get(key) == text: del todo[key]
        if again:
            for a in again: assert a.split(":")[1] in pieces[a.split(":")[0]], "no such line: " + a
            todo = {a.split(":")[1]: lines[a.split(":")[1]] for a in again if a.split(":")[0] == voice}
        parts, size = [[]], len(WARM_UP) + 60
        # speakers who say the same get the same take, so its text is written once; what only one of them says comes last, between a few messages
        own = [k for k in in_order(todo) if k.startswith(("call_", "to_")) or k == "ack_team"] if len(todo) > 100 and not voice.startswith("cmd") else []
        shared = [k for k in in_order(todo) if k not in own]
        if own:
            mix, shared = shared[-len(own):], shared[:-len(own)]
            order = shared + [None] + [k for pair in zip(own, mix) for k in pair]
        else: order = shared
        for key in order:
            if key is None: parts.append([]); size = len(WARM_UP) + 60; continue
            size += len(SEPARATOR) + len(lines[key])
            if size > MAX_TAKE: parts.append([]); size = len(WARM_UP) + 60 + len(SEPARATOR) + len(lines[key])
            parts[-1].append([key, lines[key]])
        for part in parts:
            if not part: continue
            number += 1
            text = ("[calm, flat, professional police dispatcher voice] " if voice.startswith("cmd") else "[calm, flat, professional police radio voice] ") + SEPARATOR.join([WARM_UP] + [t for _, t in part]) + "\n"
            f = folder / f"{voice}_{number}.txt"
            f.write_text(text, encoding="utf-8", newline="\n")
            f.with_suffix(".json").write_text(json.dumps(part, indent=0), encoding="utf-8")
            out.append((voice, f.name, len(part), len(text)))
    return out

def write_page(pieces, clips):
    md = ["# Police voice lines", "", f"{sum(map(len, pieces.values()))} recorded lines in {len(VOICES)} voices become {len(clips)} radio clips. "
          "Edit the lines in `make_script.py`, this page is written by it. The spreadsheet lists every clip.", "",
          "The player is Command. Command orders a team, the team's leader answers and directs the members, the members report. "
          "Everybody says their own callsign first; Command names who is meant first. Calm, short, plain words.", "", "## The voices", ""]
    md += [f"- **{name}** ({len(pieces[v])} lines): {what}" for v, (name, what) in VOICES.items()]
    say = lambda lines: " / ".join(f'"{t}"' for t in lines)
    md += ["", "## Orders from Command", "", "Said after \"Alpha One, Command.\", \"Bravo One, Command.\", \"Alpha team, Command.\", \"Bravo team, Command.\", \"All units, Command.\" or \"Air One, Command.\"", ""]
    md += [f"- **{when}**: {say(lines)}" for when, lines, _ in ORDERS.values()]
    md += ["", "## Command to everybody", "", "Said after \"All units, Command.\"", ""] + [f"- **{when}**: {say(lines)}" for when, lines in COMMAND_ALL.values()]
    md += ["", "## Command answers", ""] + [f"- **{when}** (`{e}`): {say(lines)}" for e, (when, lines) in COMMAND_REPLY.items()]
    md += ["", "## Team leaders to their members", "", "Said after \"Alpha One.\" or \"Bravo One.\"", ""] + [f"- **{when}**: {say(lines)}" for when, lines in LEAD.values()]
    md += [f"- **Hands out the places**: \"Alpha Two. {SPOTS['front']} Alpha Three. {SPOTS['left']}\" and every other mix of car and place"]
    md += ["", "## Reports from the cars", "", "Said after the car's own callsign, \"Alpha Three.\"", ""] + [f"- **{when}**: {say(lines)}" for when, lines in REPORTS.values()]
    md += [f"- **{when}**: {say(lines)}" for when, lines in BARE.values()] + ["- **Leader answers for the team**: \"Alpha copies.\" / \"Bravo copies.\""]
    md += ["", "## The helicopter", "", "Said after \"Air One.\"", ""] + [f"- **{when}** (`{e}`): {say(lines)}" for e, (when, lines) in AIR.items()]
    (HERE / "Police voice lines.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    with open(HERE / "Police voice lines.csv", "w", encoding="utf-8-sig", newline="") as fh:
        w = csv.writer(fh); w.writerow(["Voice", "File name", "Line", "When it plays", "Recorded pieces"])
        w.writerows([VOICES[c["voice"]][0], c["name"], c["text"], c["when"], " + ".join(c["parts"])] for c in clips)

def main():
    again = sys.argv[sys.argv.index("--again") + 1:] if "--again" in sys.argv else ()
    pieces, clips = build()
    check(pieces, clips)
    write_page(pieces, clips)
    for voice, name, lines, size in write_takes(HERE / "takes", pieces, again): print(f"{name:10s} {lines:3d} lines {size:5d} characters")
    for v, lines in pieces.items(): print(f"{VOICES[v][0]:36s} {len(lines):3d} lines, {sum(map(len, lines.values())):4d} spoken characters")
    print(len(clips), "clips")

if __name__ == "__main__": main()
