"""Stand-in takes, so the voice tools can be tested without spending anything on real voices.

Beeps (one per word) or, with speech=True, the plain Windows voice. Pauses are uneven on purpose, like the real thing.
Everything goes into a temp folder: <temp>/policecommand_fake_voices/{takes,clean,sound}. Used by the --fake switch of
split_takes.py and make_clips.py.
"""
import json, pathlib, subprocess, tempfile, wave, zlib
import numpy as np
import make_script

FOLDER = pathlib.Path(tempfile.gettempdir()) / "policecommand_fake_voices"
R = 44100

def write_wav(path, x):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())

def beeps(lines, rng):
    out = [np.zeros(R // 3)]
    for text in lines:
        for sentence in filter(None, (s.strip() for s in text.split("."))):
            for word in sentence.split():
                n = int(R * (0.06 + 0.05 * len(word))); t = np.arange(n) / R
                shape = np.minimum(1, np.minimum(np.arange(n), np.arange(n)[::-1]) / (R * 0.012))
                f = 110 + zlib.crc32(word.lower().encode()) % 90
                out += [0.3 * shape * sum(np.sin(2 * np.pi * f * k * t) / k for k in (1, 3, 5, 8, 13)), np.zeros(int(R * 0.03))]
            out.append(np.zeros(int(R * rng.uniform(0.2, 0.45))))
        out.append(np.zeros(int(R * rng.uniform(0.7, 1.6))))
    x = np.concatenate(out)
    return x + rng.standard_normal(len(x)) * 0.0006

def windows_voice(lines, rng, path, voice):
    ssml = "".join(f'{t}<break time="{int(rng.uniform(700, 1700))}ms"/>' for t in lines)
    who = "Zira" if voice in ("cmd", "bl") else "David"
    ssml = f'<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US"><voice name="Microsoft {who} Desktop">{ssml}</voice></speak>'
    text = path.with_suffix(".ssml"); text.write_text(ssml, encoding="utf-8")
    subprocess.run(["powershell", "-NoProfile", "-Command", "Add-Type -AssemblyName System.Speech; $s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
                    f"$s.SetOutputToWaveFile('{path}'); $s.SpeakSsml([IO.File]::ReadAllText('{text}')); $s.Dispose()"], check=True)
    text.unlink()

def make(speech=False, skip=None, voices=None):
    """skip: (voice, line number) leaves one line out of a take, as a careless voice would."""
    takes = FOLDER / "takes"
    pieces, _ = make_script.build()
    make_script.write_takes(takes, pieces, fresh=True)      # written over the last test run
    for f in sorted(takes.glob("*.json")):
        voice = f.stem.split("_")[0]
        if voices and voice not in voices: continue
        rng = np.random.default_rng(zlib.crc32(f.stem.encode()))
        lines = [t for _, t in json.loads(f.read_text(encoding="utf-8"))]
        if skip and skip[0] == voice: del lines[skip[1]]
        lines.insert(0, make_script.WARM_UP)
        if speech: windows_voice(lines, rng, f.with_suffix(".wav"), voice)
        else: write_wav(f.with_suffix(".wav"), beeps(lines, rng))
    return FOLDER
