"""Every speaker of the radio once, one after the other -> voice_lines/new_voices_sample.mp3"""
import pathlib, subprocess
HERE = pathlib.Path(__file__).parent
SOUND = HERE.parent / "policecommand/art/sound/policecommand"
names = """cmd_pursuit_1 a1_pursuit_1 a2_visual_back_1 a3_spikes_hit_1 a4_pit_worked_1 b1_roadblock_set_1 b2_spikes_hit_1 b3_pit_worked_1 b4_visual_back_1 air_air_visual_1
cmd_pursuit_1b a1_pursuit_1b b1_roadblock_set_1b air_air_visual_2b""".split()
files = [SOUND / (n + ".ogg") for n in names]
args = sum((["-i", str(f)] for f in files), [])
gaps = "".join(f"[{i}:a]apad=pad_dur=0.6[a{i}];" for i in range(len(files)))
subprocess.run(["ffmpeg", "-v", "error", "-y", *args, "-filter_complex", gaps + "".join(f"[a{i}]" for i in range(len(files))) + f"concat=n={len(files)}:v=0:a=1", "-q:a", "3", str(HERE / "new_voices_sample.mp3")], check=True)
print("ok")
