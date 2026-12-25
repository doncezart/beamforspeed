"""Puts the clean lines (voice_lines/clean/<voice>/<line>.wav) together and turns them into police-radio clips for the mod.

  python voice_lines/make_clips.py            every clip whose pieces are there; the others are skipped and counted
  python voice_lines/make_clips.py a2_ cmd_   only clips whose name starts like that
  python voice_lines/make_clips.py --fake     test run in a temp folder (with what split_takes.py --fake left there)

First the callsign and the message become one natural transmission, evenly loud, with the short breath a person leaves between them.
Then the radio:
hand-held microphone (bumps, breath, a voice that comes and goes), an overdriven narrow band, static under the voice that swells in
the gaps, crackles and a few very short dropouts, the key click at the start and the burst of static when the button is let go.
Command sits at a desk: same radio, but steadier and cleaner. Air One has a headset and a faint rotor behind the voice.
The noise is different for every file and the same every time you run it. The clean lines are kept.
"""
import functools, pathlib, re, subprocess, sys, zlib
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from scipy.signal import butter, resample_poly, sosfilt
import fake_takes, make_script, split_takes

R = 44100
HERE = pathlib.Path(__file__).parent
ROUGH = {"cmd": 0.4, "air": 0.55}                   # how bad the radio is; 0.8 in a car
SHIFT = {"2": 0.97}                                  # car 2 of each team, a little lower than the recording

def band(x, lo, hi, order=4): return sosfilt(butter(order, [lo, hi], "band", fs=R, output="sos"), x)
def low(x, f, order=2): return sosfilt(butter(order, f, "low", fs=R, output="sos"), x)
def rms(x): return float(np.sqrt(np.mean(x * x) + 1e-12))
def slow(rng, n, f):  # smooth random movement, about -1 to 1
    x = low(rng.standard_normal(n + R), f)[R:]
    return x / (np.abs(x).max() + 1e-9)
def envelope(x, f=12): return np.sqrt(np.maximum(0, low(x * x, f)))

def rotor(rng, n):  # blades: soft thumps of noise, about 14 a second
    beat = (0.5 + 0.5 * np.sin(2 * np.pi * 14.2 * np.arange(n) / R + rng.uniform(0, 6))) ** 3
    x = band(rng.standard_normal(n), 380, 1100, 2) * (0.25 + beat)
    return x / rms(x)

def radio(voice, rng, who):
    k, desk = ROUGH.get(who, 0.8), who == "cmd"
    loud = np.flatnonzero(np.abs(voice) > 0.012)
    voice = voice[max(0, loud[0] - R // 50): loud[-1] + R // 12]
    voice = voice / (np.abs(voice).max() + 1e-9)
    lead, tail = int(R * 0.13), int(R * 0.10)       # button down before the first word, up after the last
    v = np.concatenate([np.zeros(lead), voice, np.zeros(tail)])
    n = len(v)
    env = envelope(v); env /= env.max() + 1e-9
    # microphone: held by hand in a moving car, so the distance to the mouth changes and it rubs and bumps
    v = v * (1 + 0.28 * k * slow(rng, n, 1.6))
    v = v + 0.05 * k * band(rng.standard_normal(n), 250, 900, 2) * np.clip(slow(rng, n, 5), 0, 1) ** 2 * 3
    for t in rng.uniform(0.1, 0.95, int(round(k * n / R * 0.9))):
        i, m = int(t * n), int(R * 0.05)
        m = min(m, n - i)
        v[i:i + m] += 0.35 * k * np.exp(-np.arange(m) / (R * 0.009)) * np.sin(2 * np.pi * rng.uniform(180, 330) * np.arange(m) / R)
    # radio: narrow band, everything pushed to one loudness, then overdriven
    v = band(v, 380, 2900)
    v = v / (envelope(v, 18) + 0.09)
    if who == "air": v = v + 0.13 * rotor(rng, n)
    v = np.tanh(v * (1.5 + 1.3 * k)) + 0.12 * k * np.abs(np.tanh(v * 2))
    v = np.round(v * 40) / 40                       # coarse digital grit
    # reception: static that fills the gaps between words, crackles, dropouts
    hiss = band(rng.standard_normal(n), 500, 3600); hiss /= rms(hiss)
    v = v * (1 - 0.18 * k * np.clip(slow(rng, n, 9), 0, 1))
    v = v + hiss * (0.05 + 0.10 * k * (1 - env) + 0.05 * k * np.clip(slow(rng, n, 3), 0, 1))
    crack = np.zeros(n)
    for i in rng.integers(0, n, int(28 * k * n / R)): crack[i] = rng.uniform(-1, 1) * 9
    v = v + band(crack, 700, 3400, 2)
    for t in rng.uniform(0.2, 0.9, int(round(1.2 * k * n / R * 0.8))):
        i, m = int(t * n), int(R * rng.uniform(0.012, 0.03))
        v[i:i + m] = hiss[i:i + m][:len(v[i:i + m])] * 0.35
    v = band(v, 330, 3200)
    v /= rms(v)
    # key click and the burst of static when the button is let go
    def burst(sec, lo, hi, level, shape):
        m = int(R * sec); b = band(rng.standard_normal(m + 2000), lo, hi)[2000:]
        return b / rms(b) * level * shape(np.linspace(0, 1, m))
    click = burst(0.05, 700, 3400, 1.3, lambda t: np.exp(-t * 6)) 
    tail = burst(0.17 if desk else 0.26, 600, 3500, 0.95, lambda t: np.where(t < 0.72, 1, np.exp(-(t - 0.72) * 22)))
    pop = burst(0.02, 400, 2600, 1.5, lambda t: np.exp(-t * 5))
    y = np.concatenate([click, v, tail, pop, np.zeros(int(R * 0.03))])
    y = np.tanh(y / rms(y) * 0.2 * 1.15) / 1.15
    return y * min(1.0, 0.89 / np.abs(y).max())

def loud(y):
    """As loud as a radio in the car has to be: squeezed into a small range, just below the ceiling."""
    e = envelope(y, 5)                                # slowly, so that the hard letters stay hard
    y = y / np.maximum(e, 0.10) * 0.30
    y = np.tanh(y * 1.15)
    return y / np.abs(y).max() * 0.92

@functools.lru_cache(maxsize=None)
def even(path):
    """Without the silence around it, and as loud as every other line."""
    x = split_takes.load(path)
    e = envelope(x, 30); on = np.flatnonzero(e > e.max() * 0.03)
    x = x[max(0, on[0] - R // 50): on[-1] + R // 25]
    e = envelope(x, 30)
    return x / rms(x[e > e.max() * 0.15]) * 0.1

def transmission(clip, clean):
    """The pieces of one clip as one take, or None when a piece is missing."""
    files = [clean / clip["voice"] / (p + ".wav") for p in clip["parts"]]
    if not all(f.exists() for f in files): return None
    out = []
    for i, f in enumerate(files):
        x = even(f).copy()
        k = min(len(x) // 4, R // 200)
        x[:k] *= np.linspace(0, 1, k); x[-k:] *= np.linspace(1, 0, k)
        if i: out.append(np.zeros(int(R * (0.10 if clip["parts"][i - 1].startswith(("call_", "to_")) else 0.24))))
        out.append(x)
    y, shift = np.concatenate(out), SHIFT.get(clip["who"][1:], 1.0)
    return y if shift == 1.0 else resample_poly(y, 100, round(100 * shift))

def one(job):
    c, clean, out = job
    voice = transmission(c, clean)
    if voice is None: return None
    y = loud(radio(voice, np.random.default_rng(zlib.crc32(c["name"].encode())), c["who"]))
    both = np.repeat(y.astype(np.float32), 2)         # the same left and right, so the game plays it in your head and not from a place
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-threads", "1", "-f", "f32le", "-ar", str(R), "-ac", "2", "-i", "-", "-ar", "24000", "-c:a", "libvorbis", "-q:a", "1", str(out / (c["name"] + ".ogg"))],
                   input=both.tobytes(), check=True)
    return len(y) / R, 20 * np.log10(rms(y)), c["name"]

def main():
    only = tuple(a for a in sys.argv[1:] if not a.startswith("--"))
    game = HERE.parent / "policecommand"
    clean, out, table = HERE / "clean", game / "art/sound/policecommand", game / "lua/ge/extensions/policecommand/lib/clipLengths.lua"
    if "--fake" in sys.argv:
        clean, out, table = (fake_takes.FOLDER / n for n in ("clean", "sound", "clipLengths.lua"))
        if not clean.exists(): return print("First: python voice_lines/split_takes.py --fake")
    out.mkdir(parents=True, exist_ok=True)
    _, clips = make_script.build()
    lengths = dict(re.findall(r"(\w+) = ([\d.]+)", table.read_text(encoding="utf-8"))) if table.exists() else {}
    made, missing = [], []
    todo = [c for c in clips if not only or c["name"].startswith(only)]
    with ProcessPoolExecutor(4) as pool:              # four at once, so that the computer stays usable
        for c, done in zip(todo, pool.map(one, [(c, clean, out) for c in todo], chunksize=20)):
            if done is None: missing.append(c["name"]); continue
            lengths[c["name"]] = f"{done[0]:.2f}"
            made.append(done)
    # the game does not say how long a clip is
    known = {c["name"] for c in clips}
    there = sorted(f.stem for f in out.glob("*.ogg"))
    table.write_text("-- Seconds, written by voice_lines/make_clips.py\nif jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)\nreturn {\n" + "".join(f"  {n} = {lengths[n]},\n" for n in there if n in lengths) + "}\n", encoding="utf-8")
    if made: print(f"{len(made)} clips, {min(made)[0]:.1f} to {max(made)[0]:.1f} s, average {sum(m[0] for m in made) / len(made):.1f} s, longest {max(made)[2]}, loudness {min(m[1] for m in made):.1f} to {max(m[1] for m in made):.1f} dB")
    if missing: print(f"{len(missing)} clips skipped, a piece is missing: " + ", ".join(missing[:12]) + (" ..." if len(missing) > 12 else ""))
    old = [n for n in there if n not in known]
    if old: print("Not in the script any more, can be taken out of the mod: " + ", ".join(n + ".ogg" for n in old))
    print(f"Folder: {out}, {sum(f.stat().st_size for f in out.glob('*.ogg')) / 1e6:.1f} MB")

if __name__ == "__main__": main()
