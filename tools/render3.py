#!/usr/bin/env python3
"""Audio preview of sidgroove3.prg: runs it in the C64 model and renders the SID writes with
the APPROXIMATE SID model of render2.py (no real filter / combined waveform behaviour).
Usage: python3 tools/render3.py [seconds] [smode 0=418 1=PWM] [out.wav]"""
import os
import sys
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from c64v2 import C64, PAL_HZ  # noqa: E402
from render2 import render, SR  # noqa: E402


def main():
    sec = float(sys.argv[1]) if len(sys.argv) > 1 else 6
    smode = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    out = sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(HERE), 'preview3_%s.wav' %
                                                            ('418', 'pwm')[smode])
    m = C64('sidgroove3.asm')
    m.mem[m.syms['GLOB'] + 2] = smode
    m.frames(30)
    m.press(4)
    t0 = m.now()
    m.run(int(sec * PAL_HZ))
    pcm = render(m, t0, sec, smode)
    with wave.open(out, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print('written %s (%.1f s)' % (out, len(pcm) / SR))


if __name__ == '__main__':
    main()
