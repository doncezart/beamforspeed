"""Saves finished ElevenLabs takes as takes/<voice>_<n>.mp3. Reads the links out of saved tool answers (the files or folders given), so nobody copies them by hand.
A take is known by its voice and its text. Files that are there are left alone."""
import json, pathlib, re, sys, urllib.request
import make_script
TAKES = make_script.HERE / "takes"
plain = lambda t: re.sub(r"\s+", " ", t).strip()
def objects(o):
    if isinstance(o, dict):
        yield o
        for v in o.values(): yield from objects(v)
    elif isinstance(o, list):
        for v in o: yield from objects(v)
    elif isinstance(o, str) and "elevenlabsusercontent" in o and o.lstrip()[:1] in "[{":
        try: yield from objects(json.loads(o))
        except ValueError: pass
found = {}
for place in map(pathlib.Path, sys.argv[1:]):
    for f in [place] if place.is_file() else [p for p in place.rglob("*") if p.is_file()]:
        text = f.read_text(encoding="utf-8", errors="ignore")
        if "elevenlabsusercontent" not in text: continue
        for line in text.splitlines() if f.suffix == ".jsonl" else [text]:
            if "elevenlabsusercontent" not in line: continue
            try: data = json.loads(line)
            except ValueError: continue
            for o in objects(data):
                voice = o.get("voice") if isinstance(o.get("voice"), dict) else None
                if voice and o.get("url") and o.get("prompt"): found[voice["voice_id"], plain(o["prompt"])] = o["url"]
for f in sorted(TAKES.glob("*.txt")):
    if make_script.audio(f): continue
    url = found.get((make_script.CAST[f.stem.split("_")[0]][0], plain(f.read_text(encoding="utf-8"))))
    if not url: print("no take yet:", f.stem); continue
    assert url.startswith("https://elevenlabsusercontent.com/"), url
    data = urllib.request.urlopen(url, timeout=60).read()
    f.with_suffix(".mp3").write_bytes(data); print("saved", f.stem, len(data) // 1024, "KB")
