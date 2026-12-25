"""Local speech recognition for split_takes.py (Parakeet on the processor). Runs in the env Tools/AI/envs/asr, is started by split_takes.py.
Usage: listen.py <16 kHz mono wav> <stretches.json: [[from, till], ...] in seconds> <out.json: [[word, from, till], ...]>"""
import json, os, sys, wave
os.environ["HF_HUB_OFFLINE"] = "1"                  # never downloads anything
import numpy as np, onnx_asr, onnxruntime as rt

options = rt.SessionOptions()
options.intra_op_num_threads, options.inter_op_num_threads = 4, 1
options.add_session_config_entry("session.intra_op.allow_spinning", "0")    # waiting threads must not burn processor time
model = onnx_asr.load_model("nemo-parakeet-tdt-0.6b-v3", quantization="int8", sess_options=options, providers=["CPUExecutionProvider"]).with_timestamps()
with wave.open(sys.argv[1]) as w: x = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float32) / 32768
out = []
for start, end in json.load(open(sys.argv[2])):
    r = model.recognize(x[int(start * 16000):int(end * 16000)], sample_rate=16000)
    fresh = True
    for token, t in zip(r.tokens or [], r.timestamps or []):
        if token.startswith(" ") or fresh: out.append([token.strip(), start + t, start + t + 0.1])
        else: out[-1][0] += token; out[-1][2] = start + t + 0.1
        fresh = False
json.dump(out, open(sys.argv[3], "w", encoding="utf-8"))
