"""The pictures of the menus, made smaller from the renders: python dev_tests/make_pictures.py [folder with the renders]
Only cut and made smaller, never coloured or sharpened. Small files: the browser of the game draws without the graphics card."""
import sys
from pathlib import Path
from PIL import Image
root = Path(__file__).resolve().parent.parent
src = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "beam-for-speed-renders"
out = root / "policecommand/ui/modules/apps/BeamForSpeedStyle/pictures"
CAR = (680, 640, 2480, 1990) # the four cars stand at the same place, so one cut fits all
JOBS = [ # name, render, cut (left, top, right, bottom) or None, width
    ("title", "hero", None, 2560), ("chase", "chase", None, 1920), ("build", "build", (300, 0, 3429, 1760), 960),
    ("freeplay", "freeplay", None, 1200), ("career", "career", None, 1200), ("police", "police", None, 1200),
    *((f"car_{n}", f"car-{r}", CAR, 1100) for n, r in (("covet", "covet"), ("bx", "200bx"), ("barstow", "barstow"), ("fullsize", "marshal")))]
out.mkdir(parents=True, exist_ok=True)
for name, render, cut, wide in JOBS:
    im = Image.open(src / f"{render}.png").convert("RGB")
    if cut: im = im.crop(cut)
    assert im.width >= wide, name # never enlarged
    im = im.resize((wide, round(im.height * wide / im.width)), Image.LANCZOS)
    im.save(out / f"{name}.jpg", quality=88, optimize=True, progressive=False, subsampling=0)
    print(f"{name:14s}{im.width}x{im.height}  {(out / f'{name}.jpg').stat().st_size // 1024} KB")
