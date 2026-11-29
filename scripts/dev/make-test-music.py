#!/usr/bin/env python3
"""Writes build/dev/music.wav: 8 seconds of tones from 60 Hz to 12 kHz with a pulsing beat, so every band moves
and peak caps rise and fall. The screenshot and benchmark scripts play it on a loop."""
import math, os, random, struct, sys, wave

out = sys.argv[1] if len(sys.argv) > 1 else "build/dev/music.wav"
os.makedirs(os.path.dirname(out), exist_ok=True)
rate, secs = 48000, 8
tones = [(60, 0.35), (120, 0.3), (250, 0.22), (500, 0.15), (1000, 0.12), (2000, 0.08), (4000, 0.05), (8000, 0.03), (12000, 0.015)]
random.seed(1)
frames = bytearray()
for i in range(rate * secs):
    t = i / rate
    beat = 0.55 + 0.45 * abs(math.sin(math.pi * 2 * t))
    v = sum(a * math.sin(2 * math.pi * hz * t) for hz, a in tones) * beat * 0.9 + random.uniform(-0.02, 0.02)
    frames += struct.pack("<h", max(-32767, min(32767, int(v * 32767))))
with wave.open(out, "wb") as f:
    f.setnchannels(1)
    f.setsampwidth(2)
    f.setframerate(rate)
    f.writeframes(bytes(frames))
print(out)
