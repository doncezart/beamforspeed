"""Cuts the long takes from ElevenLabs into single clean lines.

  1. Paste takes/<voice>_<n>.txt into ElevenLabs, save the result as takes/<voice>_<n>.mp3 (same name).
  2. python voice_lines/split_takes.py            -> clean/<voice>/<line>.wav
  3. python voice_lines/make_clips.py             -> the radio clips for the mod

It cuts at the long silences and listens to the result with the local speech recogniser (Parakeet, processor only, capped), so
a line that was skipped or a pause that was too short does not shift everything behind it. Lines that do not sound like their
text go to clean/_doubtful/<voice>/ and are not used; the command to record them again is printed. Listen to them: when one is
fine after all, move it to clean/<voice>/. Nothing in clean/<voice>/ is ever deleted, only replaced by a better recording.

  --no-listen      silences only, no speech recognition
  --fake           test run with beeps in a temp folder; --fake --speech uses the Windows voice and really listens
  names like al_1  only these takes
"""
import os, difflib, json, pathlib, re, subprocess, sys
import numpy as np
import make_script, fake_takes

HERE = pathlib.Path(__file__).parent
AI = pathlib.Path(os.environ.get("ASR_TOOLS", "asr"))   # folder with envs/asr (speech recogniser) and tools/capped.py; without it the lines are only cut, not checked
EAR = AI / "envs/asr/Scripts/python.exe"
R, STEP = 44100, 441                                # sound is measured in steps of 10 ms
SHORTEST = 0.30                                     # s; a shorter silence is never the end of a line
SAME = 0.72                                         # how much a line has to sound like its text, 0..1

def load(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(R), "-f", "f32le", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.float32).astype(np.float64)

def silences(x):
    """-> [(from, till)] in seconds, and where the sound starts and ends"""
    n = len(x) // STEP
    level = 10 * np.log10(np.mean(x[:n * STEP].reshape(n, STEP) ** 2, axis=1) + 1e-12)
    voice, floor = np.percentile(level[level > level.max() - 40], 80), np.percentile(level, 3)
    loud = np.flatnonzero(level > max(voice - 34, min(floor + 8, voice - 18)))
    jumps = np.flatnonzero(np.diff(loud) > 12)      # more than 0.12 s
    return [((loud[j] + 1) / 100, loud[j + 1] / 100) for j in jumps], loud[0] / 100, (loud[-1] + 1) / 100

NUMBERS = {"1": "one", "2": "two", "3": "three", "4": "four"}
def words(text): return [NUMBERS.get(w, w) for w in re.findall(r"[a-z']+|\d", text.lower().replace("tyre", "tire").replace("-", " "))]

def stretches(x):
    """The take in pieces of up to about 15 s, parted in the middle of long silences."""
    gaps, first, last = silences(x)
    out, start = [], max(0, first - 0.3)
    for a, b in gaps:
        if b - a > 0.5 and (a - start > 12): out.append([start, (a + b) / 2]); start = (a + b) / 2
    return out + [[start, last + 0.3]]

def listen(path, x, heard):
    """-> [(word, from, till)] or None when there is no recogniser on this machine"""
    if not (EAR.exists() and (AI / "tools/capped.py").exists()): return None
    if not heard.exists() or heard.stat().st_mtime < path.stat().st_mtime:
        heard.parent.mkdir(exist_ok=True)
        small, parts = heard.with_suffix(".16k.wav"), heard.with_suffix(".parts")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", str(small)], check=True)
        parts.write_text(json.dumps(stretches(x)), encoding="utf-8")
        done = subprocess.run([sys.executable, str(AI / "tools/capped.py"), "--cpu", "15", "--ram-mb", "5000", "--timeout", "600", "--", str(EAR), str(HERE / "listen.py"), str(small), str(parts), str(heard)],
                              capture_output=True, text=True)
        small.unlink(); parts.unlink()
        if done.returncode or not heard.exists(): print("  speech recognition did not work:", (done.stdout + done.stderr)[-400:]); return None
    return [(part, a, b) for w, a, b in json.loads(heard.read_text(encoding="utf-8")) for part in words(w)]

def match(script, heard):
    """Lays the heard words along the script. script: [(word, line)] -> {line: [indexes of heard words]}"""
    n, m, seen = len(script), len(heard), {}
    def alike(a, b):
        if (a, b) not in seen: seen[a, b] = 1.0 if a == b else difflib.SequenceMatcher(None, a, b).ratio()
        return seen[a, b]
    best = np.zeros((n + 1, m + 1)); best[:, 0] = -0.4 * np.arange(n + 1); best[0] = -0.4 * np.arange(m + 1)
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            best[i, j] = max(best[i - 1, j - 1] + 2 * alike(script[i - 1][0], heard[j - 1][0]) - 1, best[i - 1, j] - 0.4, best[i, j - 1] - 0.4)
    found, i, j = {}, n, m
    while i and j:
        s = alike(script[i - 1][0], heard[j - 1][0])
        if best[i, j] == best[i - 1, j - 1] + 2 * s - 1:
            if s > 0.7: found.setdefault(script[i - 1][1], []).append(j - 1)
            i, j = i - 1, j - 1
        elif best[i, j] == best[i - 1, j] - 0.4: i -= 1
        else: j -= 1
    return {k: sorted(v) for k, v in found.items()}

def alike(said, text):
    """0..1. The number in a callsign has to be heard: better no clip than the wrong car."""
    for n in NUMBERS.values():
        if (n in text) != (n in said): return 0.0
    if said and set(said) <= set(text) and len(said) >= len(text) / 2: return 1.0
    much = min(1, (len(text) + 1) / max(1, len(said)))   # said twice, or with a neighbour stuck to it
    return difflib.SequenceMatcher(None, "".join(said), "".join(text)).ratio() * much

def split(x, lines, heard):
    """lines: texts in order. -> for each line (from, till, how alike 0..1 or None, what was heard) or None when it is not there, and a remark"""
    gaps, first, last = silences(x)
    count, note = len(lines), ""
    fences = [(-1, first, first)]                   # (line, where its sound certainly starts, where it certainly ends)
    if heard:
        found = match([(w, i) for i, t in enumerate(lines) for w in words(t)], heard)
        for i, t in enumerate(lines):
            got = found.get(i, [])
            if len(got) >= max(1, 0.6 * len(words(t))): fences.append((i, heard[got[0]][1], heard[got[-1]][1] + 0.1))   # the end of a word is not to be trusted: the full stop comes late
    fences.append((count, last, last))
    cuts = {0: (first, first), count: (last, last)} # cuts[i]: the silence in front of line i
    lost, used = set(), -1
    for (a, _, start), (b, end, _) in zip(fences, fences[1:]):
        inner = [k for k in range(a + 1, b + 1) if 0 < k < count]
        # heard words are timed a little early, so the silence may seem to lie behind the start of the next word. Never use one twice
        room = sorted((g for g in gaps if max(start, used) < (g[0] + g[1]) / 2 < end + 0.3), key=lambda g: g[0] - g[1])
        take = [g for g in room[:len(inner)] if g[1] - g[0] >= (0.12 if heard and len(inner) == 1 else 0.2 if heard else SHORTEST)]   # both neighbours were heard: a short pause will do
        if not heard and inner:
            longest = [g[1] - g[0] for g in room]
            if len(longest) > len(inner) and longest[len(inner)] > 0.8 * longest[len(inner) - 1]:
                note = f"pauses are hard to tell apart (shortest used {longest[len(inner) - 1]:.2f} s, longest unused {longest[len(inner)]:.2f} s)"
        if len(take) < len(inner):                  # a line is missing in here, and nobody can say which: keep only what was heard
            lost.update(range(a + 1, b))
            if a >= 0 and b < count and not take: lost.update((a, b))
            take = ([take[0]] + [take[-1]] * len(inner))[:len(inner)] if take else [(start, end)] * len(inner)
        for k, g in zip(inner, sorted(take)): cuts[k], used = g, max(used, g[1])
    near = {}                                       # which line a heard word belongs to: the closest one, the times are only roughly right
    for w, a, _ in heard or []:
        away = lambda i: max(cuts[i][1] - a - 0.1, a + 0.1 - cuts[i + 1][0], 0)
        near.setdefault(min(range(count), key=away), []).append(w)
    out = []
    for i, t in enumerate(lines):
        start, end = cuts[i][1], cuts[i + 1][0]
        if i in lost or end - start < 0.12: out.append(None); continue
        same, said = None, []
        if heard:
            said = near.get(i, [])
            same = alike(said, words(t))
        # a little air on both sides for soft first and last letters, never into the neighbour
        out.append((max(0, start - min(0.07, (cuts[i][1] - cuts[i][0]) / 2 or 0.07)), end + min(0.13, (cuts[i + 1][1] - cuts[i + 1][0]) / 2 or 0.13), same, " ".join(said)))
    long_ones = sum(g[1] - g[0] >= 0.65 for g in gaps) + 1
    return out, note or (f"{long_ones} stretches between long pauses, expected {count}" if not heard and long_ones != count else "")

def main():
    names = [a for a in sys.argv[1:] if not a.startswith("--")]
    fake, speech, root = "--fake" in sys.argv, "--speech" in sys.argv, HERE
    if fake: root = fake_takes.make(speech, voices=[n.split("_")[0] for n in names])
    wanted, _ = make_script.build()
    again, good = [], 0
    takes = [f for v in make_script.VOICES for f in make_script.take_files(root / "takes", v) if make_script.audio(f) and (not names or f.stem in names)]
    if not takes: return print("No recorded takes in", root / "takes")
    for f in takes:                                 # a later take replaces the same line from an earlier one
        voice = f.stem.split("_")[0]
        part = json.loads(f.read_text(encoding="utf-8"))
        sound = make_script.audio(f)
        x = load(sound)
        heard = None if "--no-listen" in sys.argv or fake and not speech else listen(sound, x, root / "takes/heard" / (f.stem + ".json"))
        cut, note = split(x, [make_script.WARM_UP] + [t for _, t in part], heard)
        print(f"{f.stem}: {len(x) / R:.0f} s, {len(part)} lines, " + (f"{len(heard)} words heard" if heard else "not listened to") + (", CHECK: " + note if note else ""))
        for (key, text), c in zip(part, cut[1:]):
            if wanted[voice].get(key) != text: continue          # changed in the script since
            ok = c and (c[2] is None or c[2] >= SAME)
            spot = {True: root / "clean" / voice, False: root / "clean/_doubtful" / voice}
            for place in spot.values(): place.mkdir(parents=True, exist_ok=True)
            if ok: (spot[False] / (key + ".wav")).unlink(missing_ok=True)
            if c:
                y = x[int(c[0] * R):int(c[1] * R)].copy(); k = min(len(y) // 4, R // 125)
                y[:k] *= np.linspace(0, 1, k); y[-k:] *= np.linspace(1, 0, k)
                fake_takes.write_wav(spot[bool(ok)] / (key + ".wav"), y)
            again = [a for a in again if a != f"{voice}:{key}"]
            if not ok and (spot[True] / (key + ".wav")).exists(): print(f"  {key}: the new one is doubtful, the one in clean/{voice} stays in use"); ok = True
            if ok: good += 1
            else: again.append(f"{voice}:{key}"); print(f"  {key}: \"{text}\" " + (f"sounds like \"{c[3]}\"" if c else "was not found"))
    print(f"{good} lines cut into {root / 'clean'}")
    if again: print("Record again with:\n  python voice_lines/make_script.py --again " + " ".join(again))

if __name__ == "__main__": main()
