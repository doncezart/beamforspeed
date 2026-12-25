# Builds the file people download: beam_for_speed.zip, ready for the mods folder of the game.
# Run: python dev_tests/make_release.py 0.1.0 [folder]     GitHub does it by itself, see .github/workflows/release.yml
# Only files that are in Git go in, so never the sounds that may not be shared.
import json, os, re, subprocess, sys, zipfile

NAME = 'beam_for_speed.zip'  # always the same, or an update would stand next to the old version in the mods folder
NEEDED = ['scripts/policecommand/modScript.lua', 'lua/ge/extensions/beamforspeed/main.lua', 'lua/ge/extensions/policecommand/boxTest.lua',
          'settings/inputmaps/keyboard_beamforspeed.json', 'ui/modules/apps/BeamForSpeedHud/app.json']
PAPERS = ['LICENSE', 'NOTICE', 'CREDITS.md']

version = sys.argv[1] if len(sys.argv) > 1 else ''
if not re.fullmatch(r'\d+\.\d+\.\d+', version): sys.exit('Usage: make_release.py 1.2.3 [folder]')
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
out = os.path.join(sys.argv[2] if len(sys.argv) > 2 else os.path.join('dev_tests', 'out'), NAME)
os.makedirs(os.path.dirname(out) or '.', exist_ok=True)

files = subprocess.run(['git', 'ls-files', '-z', 'policecommand'], capture_output=True, check=True).stdout.decode('utf-8').split('\0')
files = {f[len('policecommand/'):]: f for f in files if f}
missing = [f for f in NEEDED if f not in files]
if missing: sys.exit('Missing in the mod: ' + ', '.join(missing))
for path in files.values():
    if path.endswith('.json'):
        try: json.load(open(path, encoding='utf-8-sig'))
        except ValueError as e: sys.exit(f'{path} is no valid JSON: {e}')

with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for inside, path in sorted(files.items()): z.write(path, inside)
    for paper in PAPERS: z.write(paper, 'licenses/beam_for_speed/' + paper)
    z.writestr('licenses/beam_for_speed/VERSION.txt', version + '\n')
print(f'{out}: {len(files)} files, {os.path.getsize(out) / 1e6:.1f} MB, version {version}')
