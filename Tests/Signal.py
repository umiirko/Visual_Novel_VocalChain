"""Logic Pro에서 삽입 시험에 쓸 낮은 레벨의 좌우 교대 스윕."""
import math
import struct
import wave

with wave.open('build/waifu-test.wav', 'wb') as out:
    rate = 48000
    out.setparams((2, 2, rate, 0, 'NONE', ''))
    for channel in range(2):
        frames = bytearray()
        phase = 0
        for i in range(rate * 4):
            t = i / rate
            phase += 2 * math.pi * 80 * 100 ** (t / 4) / rate
            sample = int(2000 * math.sin(phase) * min(1, t * 20, (4 - t) * 20))
            frames.extend(struct.pack('<hh', sample * (1 - channel), sample * channel))
        out.writeframes(frames)
