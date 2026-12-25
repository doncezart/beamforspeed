"""Cuts the picked Epidemic files into the sounds of the game: python sounds/make_sounds.py
Reads sounds/epidemic/ES_*.wav (untouched), writes policecommand/art/sound/... and sounds/all_sounds.wav (one after the other, to listen to).
Every sound: name: (folder, loudness, length of the fade at the end, [layer, ...]); a layer: (file, from s, to s, starts at s, dB against the others)."""
import subprocess, sys
from pathlib import Path
import numpy as np
R = 44100
root = Path(__file__).resolve().parent.parent
FX, CAR = "policecommand_fx", "beamforspeed"
VALVE = "Fire, Ignite, Fast Flame Up, Large Flame"
S = {  # loudness: the loudest tenth of a second as the ear hears it, dB. The radio voices are at -1.5; they all compete with an engine
 "spikes":        (FX, -5, .12, [("Chains, Movement, Medium, Drop", .215, 1.63, 0, 0)]),
 "side":          (FX, -5, .5, [("Designed, Braam, Short, Stab, Dark 02", .044, 2.4, 0, 0)]),
 "emp_hit":       (FX, -4, .4, [("Scifi, Impact, Energy, Electric Pulse", 0, 1.07, 0, 0), ("Electricity, Zap, Blast, Impact", .018, 1.95, 0, -2), ("Electricity, Zap, Spark, Shock", 0, .9, 0, -3)]),
 "grapple":       (FX, -9, .05, [("Mechanical, Ratchet, Crank", .008, .72, 0, 0)]),
 "grapple_throw": (FX, -5, .3, [("Guns, Misc, Underwater, Gun Shot, Harpoon 03", .058, 1.1, 0, 0)]),
 "net_on":        (FX, -5, .2, [("Metal, Impact, Fence, Chainlinked", .08, .95, 0, 0)]),
 "net_off":       (FX, -5, .15, [("Weapons, Whip, Bull Whip", .1, .65, 0, 0)]),
 "power_oil":     (FX, -7, .06, [("Liquid & Mud, Movement, Soapy", .035, .86, 0, 0)]),
 "power_smoke":   (FX, -7, .5, [("Air, Burst, Water Pressure, Spray Bottle", .62, 3.5, 0, 0)]),
 "power_jammer":  (FX, -9, .12, [("User Interface, Glitch, Radio Interference", 0, .65, 0, 0), ("Communications, Static, Walkie Talkie", .035, 1.9, 0, -2)]),
 "power_pulse":   (FX, -4, .3, [("Magical, Telekinesis, Blast 02", .11, 1.6, 0, 0)]),
 "power_next":    (FX, -13, .02, [("User Interface, Click, UI Buttons, Simple", 0, .18, 0, 0)]),
 "power_empty":   (FX, -11, .05, [("Games, Video, Error, Notification 04", .006, .3, 0, 0)]),
 "power_ready":   (FX, -14, .2, [("User Interface, Misc, Completions", 0, .8, 0, 0)]),
 "directions":    (CAR, -13, .03, [("User Interface, Click, UI Buttons, Type, Zap", 0, .22, 0, 0)]),
 "heat_up":       (CAR, -6, .4, [("Designed, Stinger, Bass Impact", 0, 1.6, 0, 0)]),
 "busted":        (CAR, -4, .6, [("Vehicles, Siren, Police, Fixed Distance", 1.28, 2.45, 0, -3), ("Doors, Prison, Metal Bar Gate", .54, 2.9, .5, 0)]),
 "escaped":       (CAR, -7, .4, [("Musical, Sample, Buff, Power Up", .015, 2.1, 0, 0)]),
 "money":         (CAR, -8, .3, [("Cash Register, Kaching", 0, 2.25, 0, 0)]),
 "part":          (CAR, -8, .08, [("Tools, Power, Mini Drill", 0, .5, 0, 0)]),
 "nitro_start":   (CAR, -5, .2, [(VALVE, .055, 1.2, 0, 0)]),
 "nitro_end":     (CAR, -7, .5, [("Air, Burst, Bus, Air Burst", .075, .75, 0, -2), ("Air, Burst, Factory Valve", 0, 1.9, 0, -2), ("Air, Hiss, Steam Release, Machinery", 0, 1.8, 0, -2), ("Air, Burst, Air, Burst, Compressor", 0, .7, 0, 0)]),
 "nitro_dry":     (CAR, -9, .04, [("Guns, Mechanism, Handgun, Dry Fire", 0, .19, 0, 0), ("Guns, Mechanism, Handgun, Dry Fire", 0, .396, .2, 0)]),
 "nitro_full":    (CAR, -14, .2, [("User Interface, Misc, Completions", 0, .8, 0, 0)]),
}
# the nitrous while it burns: gas, rushing air and flame, each a loop of its own: (file, from s, length s, s that its end blends into its beginning, times)
LOOP = [("Air, Hiss, Gas Leak, Release, Large", 2.0, 7.0, .4, 1), ("Aircraft, Jet, Designed, Consistent Cockpit", 10.0, 7.0, .4, 1), ("Flamethrower, Designed, Crackle, Sharp 02", 1.2, 3.5, .3, 2)]

def read(name):
    found = [f for f in (root / "sounds/epidemic").glob("*.wav") if f.name.startswith("ES_" + name)]
    assert len(found) == 1, (name, found)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(found[0]), "-ac", "1", "-ar", str(R), "-f", "f32le", "-"], capture_output=True, check=True, timeout=30).stdout
    return np.frombuffer(raw, "<f4").astype(float)
def loud(y):
    f = np.fft.rfftfreq(len(y), 1 / R); g = 1 / (1 + (90 / np.maximum(f, 1)) ** 6) / (1 + (f / 12000) ** 6)
    w = np.fft.irfft(np.fft.rfft(y) * g * (1 + 0.6 / (1 + (1500 / np.maximum(f, 1)) ** 6)), len(y))
    k = min(len(w), R // 10); c = np.cumsum(np.concatenate([[0], w * w])); return 10 * np.log10(max((c[k:] - c[:-k]).max() / k, 1e-12))
def edge(y, out_):
    y = y.copy(); a, r = int(.002 * R), int(out_ * R); y[:a] *= np.linspace(0, 1, a); y[-r:] *= np.cos(np.linspace(0, np.pi / 2, r)) ** 2; return y
def level(y, want):  # up to the loudness; what would stick out is rounded off
    y = y / np.quantile(np.abs(y), .995); gain = .5 # a single click must not keep the rest quiet
    for _ in range(60):
        z = .92 * np.tanh(y * gain); off = want - loud(z)
        if abs(off) < .1 or (gain >= 5 and off > 0): break
        gain = min(5, gain * 10 ** (off * .8 / 20))
    return z
def layers(ls):
    y = np.zeros(1)
    for name, a, b, at, db in ls:
        x = read(name)[int(a * R):int(b * R)]; x = edge(x, min(.12, len(x) / R / 4)); x = x * 10 ** ((db - loud(x)) / 20)
        i = int(at * R); n = max(len(y), i + len(x)); z = np.zeros(n); z[:len(y)] += y; z[i:i + len(x)] += x; y = z
    return y
def faster(x, k, n): return np.interp(np.arange(n) * k, np.arange(len(x)), x) # n samples of x, played k times as fast
def charge():
    """The EMP fills up: a camera flash charging, and a taser whose crackle gets higher. Six pieces, each .42 s, a new one every .31 s."""
    flash, taser = read("Communications, Camera, Flash, Charge"), read("Electricity, Zap, Taser Gun 05"); out = {}
    n, hop = int(.42 * R), int(.31 * R); e = np.ones(n); a = int(.05 * R); r = n - hop
    e[:a] = np.sin(np.linspace(0, np.pi / 2, a)); e[-r:] = np.cos(np.linspace(0, np.pi / 2, r))
    for i in range(6):
        w = faster(flash[int((.5 + i * .125) * R):], 1 + .07 * i, n); z = faster(taser[int((.15 + i * .5) * R):], .8 * 2 ** (i * .17), n)
        out[f"emp_{i+1}"] = (w * 10 ** (-loud(w) / 20) + z * 10 ** ((-1 - loud(z)) / 20)) * e
    return out
def circle(name, a, long, mix, times):
    x = read(name)[int(a * R):][:int(long * R) + int(mix * R)]; m = int(mix * R); assert len(x) == int(long * R) + m, name
    w = np.linspace(0, np.pi / 2, m); y = x[m:].copy(); y[-m:] = y[-m:] * np.cos(w) + x[:m] * np.sin(w) # its end runs into what stood before its beginning
    return np.tile(y * 10 ** (-loud(y) / 20), times)
def shape(y, gain): # a filter that goes round the loop, so the seam stays whole. gain: function of the frequency
    return np.fft.irfft(np.fft.rfft(y) * gain(np.fft.rfftfreq(len(y), 1 / R)), len(y))
def under(hz, steep=4): return lambda f: 1 / np.sqrt(1 + (f / hz) ** (2 * steep))
def over(hz, steep=4): return lambda f: 1 - under(hz, steep)(f)
def turn(n, times, at=0): return np.sin(2 * np.pi * (np.arange(n) * times / n + at)) # a slow wave that fits into the loop a whole number of times
def deep(name, a, long, mix, k): # a loop of the same recording, played k times as fast (k < 1: that much lower)
    n, m = int(long * R), int(mix * R); x = faster(read(name)[int(a * R):], k, n + m)
    w = np.linspace(0, np.pi / 2, m); y = x[m:].copy(); y[-m:] = y[-m:] * np.cos(w) + x[:m] * np.sin(w); return y
def even(y, s=.35, much=.7): # takes out most of the ups and downs that are slower than s, all round the loop
    n = len(y); e = np.sqrt(np.maximum(shape(y * y, lambda f: np.exp(-(f * s) ** 2)), 1e-9)); return y * (e.mean() / e) ** much
def rms(y): return y / np.sqrt((y * y).mean())
def nitro():
    """The nitrous, all from the three recordings of LOOP. nitro_loop: gas, air and flame, without the sharp hiss, always moving a little.
    nitro_body: the same three far down, the weight under it; car.lua lets it grow while the nitrous burns. nitro_hit: the first blow."""
    gas, air, fire = (circle(*l) for l in LOOP); n = len(gas)
    sharp = lambda f: 1 / (1 + (f / 6500) ** 2) ** .7                       # less and less above 6 kHz
    fire = even(fire, .5, .5)
    y = gas * (.80 + .22 * turn(n, 3)) + air * (1.0 + .20 * turn(n, 2, .3)) + 1.15 * fire * (1 + .15 * turn(n, 5, .6))
    y = shape(y, lambda f: sharp(f) * over(70, 2)(f) * (1 + .2 * np.exp(-(np.log2(np.maximum(f, 1) / 420) / 1.1) ** 2)))
    dark = shape(y, under(1500, 1)); m = .5 + .5 * turn(n, 4, .15)            # a slow wah: brighter, darker
    loop = rms(y * (.55 + .45 * m) + dark * .55 * (1 - m))
    long = 5.3                                                              # another length than nitro_loop: together they never repeat
    low = [rms(shape(deep(name, a, long, .5, k), lambda f: under(cut, 3)(f) * over(32, 3)(f))) for (name, a, *_), k, cut in zip(LOOP, (.30, .30, .38), (210, 170, 300))]
    k = len(low[0]); body = .55 * low[0] + 1.0 * low[1] + 1.1 * even(low[2], .5, .6) * (1 + .2 * turn(k, 7))
    body = rms(np.tanh(1.1 * rms(body)))                                    # a little rough, so small speakers have something of it too
    h = int(.55 * R); t = np.arange(h) / R
    boom = rms(shape(deep(LOOP[2][0], LOOP[2][1], .55, .05, .30), under(180, 3))) * np.exp(-(t / .17) ** 1.5)
    burst = rms(shape(gas[:h] + 1.2 * fire[:h], lambda f: sharp(f) * over(90, 2)(f))) * np.exp(-(t / .12) ** 1.2)
    return loop, body, edge(1.5 * boom + burst, .12)
def strike(hz, s, soft=.0025): # a small bar of metal that is struck: the tone, its own overtones that die away sooner, and the touch of the hammer
    n = int(s * R); t = np.arange(n) / R
    y = sum(a * np.exp(-t / d) * np.sin(2 * np.pi * hz * k * t) for k, a, d in ((1, 1, .16), (2, .22, .10), (2.76, .20, .055), (5.40, .07, .022)))
    return y * np.minimum(1, t / soft)
def count():
    """The countdown of a race: the same short tone on 3, 2 and 1, an octave higher and longer on the start. Only these: python sounds/make_sounds.py count"""
    def tone(hz, s, decay):
        t = np.arange(int(s * R)) / R; y = np.sin(2 * np.pi * hz * t) + .30 * np.sin(4 * np.pi * hz * t) + .12 * np.sin(6 * np.pi * hz * t) + .35 * np.sin(np.pi * hz * t)
        return edge(y * np.exp(-t / decay) * np.minimum(1, t / .003), s * .4)
    return {"count_tick": (tone(587.3, .26, .16), -9), "count_go": (tone(1174.7, .75, .38), -7)}
def blips():
    """The detector since Round Z: a short, low double knock, like two fingers on a table, and three rising ones when a speed gun points at the car. Nothing whistles.
    Only these: python sounds/make_sounds.py blips"""
    def knock(hz, s=.055):
        n = int(s * R); t = np.arange(n) / R; e = np.minimum(1, t / .0015) * np.exp(-t / .016)
        e[-220:] *= np.linspace(1, 0, 220)
        return (np.sin(2 * np.pi * hz * t) + .42 * np.sin(6 * np.pi * hz * t) + .16 * np.sin(10 * np.pi * hz * t)) * e
    gap = lambda s: np.zeros(int(s * R))
    out = {"patrol_blip": (np.concatenate([knock(784), gap(.03), knock(784)]), -13), "laser_blip": (np.concatenate([knock(784), gap(.018), knock(1046), gap(.018), knock(1397)]), -11)}
    return {k: y * 10 ** ((want - loud(y)) / 20) for k, (y, want) in out.items()}
def write(folder, name, y, stereo, quality=5):
    assert np.isfinite(y).all() and np.abs(y).max() < .95, name
    p = root / "policecommand/art/sound" / folder; p.mkdir(parents=True, exist_ok=True)
    raw = (np.repeat(y.astype("<f4")[:, None], 2, 1) if stereo else y.astype("<f4")).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(R), "-ac", "2" if stereo else "1", "-i", "-", "-c:a", "libvorbis", "-q:a", str(quality), str(p / f"{name}.ogg")], input=raw, check=True, timeout=30)
    e = np.abs(y) > np.abs(y).max() * .1
    print(f"{name:14s}{len(y)/R:6.2f} s  loudness {loud(y):6.1f}  peak {20*np.log10(np.abs(y).max()):5.1f} dB  starts after {np.argmax(e)/R*1000:4.0f} ms  last tenth {20*np.log10(np.sqrt((y[-R//10:]**2).mean())/np.sqrt((y**2).mean())+1e-9):5.1f} dB")

def link(): # a pickup sound, one for every bag of money. Cut to the sound alone, and nothing else done to it but its loudness
    y = take("link/gta_item_pickup.wav"); k = R // 200; e = np.array([np.abs(y[i:i + k]).max() for i in range(0, len(y) - k, k)])
    loud_ = np.nonzero(e > .0025)[0]; a, b = max(0, loud_[0] * k - 40), (loud_[-1] + 2) * k
    print(f"cash: the sound is {a/R:.3f} to {b/R:.3f} s of {len(y)/R:.2f} s"); return {"cash": y[a:b]}
def pump():
    """A fuel pump: the nozzle goes in and the trigger clicks, the motor hums and it runs, the trigger lets go. Out of one recording made with ElevenLabs.
    refuel_loop is 2.0 s and a bit: played again every 2.0 s, its end fades out under its own beginning. Only these: python sounds/make_sounds.py pump"""
    y = take("eleven/pump_a.mp3"); at = lambda a, b: y[int(a * R):int(b * R)].copy()
    lap = int(.12 * R); x = at(2.0, 4.0 + .12); w = np.sin(np.linspace(0, np.pi / 2, lap)); x[:lap] *= w; x[-lap:] *= w[::-1]
    e = np.abs(y); a = int(.26 * R); a += int(np.argmax(e[a:a + R // 4] > .03)) - 60; b = int(6.75 * R); b += int(np.argmax(e[b:b + R // 2] > .12)) - 60
    print(f"pump: starts at {a/R:.3f} s, ends at {b/R:.3f} s"); return {"refuel_start": y[a:a + int(.62 * R)], "refuel_loop": x, "refuel_end": y[b:b + int(.75 * R)]}
def take(name): # any file as numbers, one channel
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(root / "sounds" / name), "-ac", "1", "-ar", str(R), "-f", "f32le", "-"], capture_output=True, check=True, timeout=30).stdout
    return np.frombuffer(raw, "<f4").astype(float)
def fresh():
    """Something is going on nearby: one soft touch on a wooden bar and its fifth, low and short. It tells, it does not call. Only this: python sounds/make_sounds.py fresh"""
    n = int(.62 * R); t = np.arange(n) / R; y = np.zeros(n)
    for when, hz, a in ((0, 523.25, 1), (.105, 783.99, .72)):
        m = n - int(when * R); q = np.arange(m) / R
        y[int(when * R):] += a * np.minimum(1, q / .004) * (np.sin(2 * np.pi * hz * q) * np.exp(-q / .13) + .10 * np.sin(2 * np.pi * hz * 4 * q) * np.exp(-q / .03))
    return {"event_new": edge(y, .15)}

if __name__ == "__main__":
    only = {"link", "pump", "fresh"} & set(sys.argv)
    for name, y in link().items() if not only or "link" in only else ():
        write(CAR, name, .7 * np.tanh(2.2 * y / np.abs(y).max()) / np.tanh(2.2), True)
    if not only or "pump" in only:
        for (name, y), want in zip(pump().items(), (-15, -22, -15)): write(CAR, name, level(y if name == "refuel_loop" else edge(y, .10), want), True)
    if not only or "fresh" in only:
        for name, y in fresh().items(): write(CAR, name, level(y, -21), True)
    if only: sys.exit()
    for name, y in blips().items(): write(CAR, name, np.concatenate([y, np.zeros(R // 50)]), True)
    for name, (y, want) in count().items(): write(CAR, name, level(y, want), True)
    if {"blips", "count"} & set(sys.argv): sys.exit()
    listen = []
    for name, (folder, want, out_, ls) in S.items():
        y = level(edge(layers(ls), out_), want); write(folder, name, y, folder == FX or not name.startswith("nitro")); listen += [y, np.zeros(R // 2)]
    for i, (name, y) in enumerate(charge().items()): y = level(y, -12.5 + i * .7); write(FX, name, y, True); listen.append(y[:int(.31 * R)])
    loop, body, hit = nitro(); listen.append(np.zeros(R // 2))
    for name, y, want in (("nitro_loop", loop, -6.5), ("nitro_body", body, -10), ("nitro_hit", hit, -4)):
        y = level(y, want)
        assert name == "nitro_hit" or abs(y[0] - y[-1]) < 4 * np.abs(np.diff(y)).std(), "the loop would click"
        write(CAR, name, y, False, 9 if name == "nitro_body" else 5); listen += [y] * (1 if name == "nitro_hit" else 2)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(R), "-ac", "1", "-i", "-", str(root / "sounds/all_sounds.wav")], input=np.concatenate(listen).astype("<f4").tobytes(), check=True, timeout=30)
