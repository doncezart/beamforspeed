# Three laser sounds that cannot be taken for the patrol beep. Each file: 2 s of the patrol beep, then 2.5 s of the laser. python dev_tests/laser_choices.py
import subprocess, numpy as np
R = 44100; D = 'policecommand/art/sound/beamforspeed/'
def load(f): return np.frombuffer(subprocess.run(['ffmpeg', '-v', 'error', '-i', D + f + '.ogg', '-ac', '1', '-ar', str(R), '-f', 'f32le', '-'], capture_output=True).stdout, np.float32).copy()
def save(name, a): subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(R), '-ac', '1', '-i', '-', '-c:a', 'libmp3lame', '-b:a', '192k', name], input=np.clip(a, -1, 1).astype(np.float32).tobytes(), check=True)
def soft(a, n=0.004): k = int(R * n); a[:k] *= np.linspace(0, 1, k); a[-k:] *= np.linspace(1, 0, k); return a
def tone(freq, wave=0.35):  # freq per sample; a little of the 3rd harmonic
    p = 2 * np.pi * np.cumsum(freq) / R; return np.sin(p) + wave * np.sin(3 * p)
def n(s): return int(R * s)
def warble():  # low - high - low - high, without a pause
    t = np.arange(n(0.24)) / R; return soft(tone(np.where((t * 1000 // 60) % 2 == 0, 700.0, 1050.0)))
def rasp():  # a rough buzz, as real detectors do for a laser
    t = np.arange(n(0.24)) / R; return soft(tone(np.full(len(t), 520.0), 0.6) * (0.35 + 0.65 * (np.sin(2 * np.pi * 45 * t) > 0)))
def chirp():  # two quick sweeps upwards
    one = soft(tone(np.linspace(500, 1500, n(0.1)))); return np.concatenate([one, np.zeros(n(0.02)), one, np.zeros(n(0.02))])
beep = load('detector_beep'); level = np.sqrt((load('detector_laser') ** 2).mean())
def row(s, every, length):
    a = np.zeros(n(length) + len(s))
    for i in range(int(length / every)): a[n(i * every):n(i * every) + len(s)] += s
    return a
for name, f in (('1 warble', warble), ('2 rough buzz', rasp), ('3 double sweep', chirp)):
    s = f(); s = s * level / np.sqrt((s ** 2).mean())
    save('laser-beep-choices/' + name + '.mp3', np.concatenate([row(beep, 0.5, 2), np.zeros(n(0.6)), row(s, max(0.24, len(s) / R), 2.4)]) * 1.6)
s = load('detector_laser'); save('laser-beep-choices/0 now.mp3', np.concatenate([row(beep, 0.5, 2), np.zeros(n(0.6)), row(s, 0.24, 2.4)]) * 1.6)
