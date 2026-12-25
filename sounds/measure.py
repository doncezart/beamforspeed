"""How the picked files look: python sounds/measure.py  -> length, loudness, and where the sound really starts and ends"""
import subprocess, numpy as np
from pathlib import Path
R=44100
for f in sorted(Path('sounds/epidemic').glob('*.wav')):
    x=np.frombuffer(subprocess.run(['ffmpeg','-v','error','-i',str(f),'-ac','1','-ar',str(R),'-f','f32le','-'],capture_output=True).stdout,'<f4')
    w=441; e=np.sqrt(np.convolve(x*x,np.ones(w)/w,'same'))[::w]; d=20*np.log10(np.maximum(e,1e-6)); p=d.max()
    line=''.join(' .:-=+*#@'[int(np.clip((v-p)/6+8,0,8))] for v in d[:len(d)//10*10].reshape(-1,10).max(1)[:80])
    print(f'{f.name[3:48]:46s}{len(x)/R:6.2f}s pk{20*np.log10(abs(x).max()):6.1f} |{line}|')
