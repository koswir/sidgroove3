#!/usr/bin/env python3
"""Podglad audio sidgroove2.prg: uruchamia program w emulatorze C64 (CPU + CIA + NMI),
zbiera zapisy do SID z dokladnoscia do cyklu i renderuje je PRZYBLIZONYM modelem SID.
Sample: w trybie D418 glosnosc mnozy CALE wyjscie (glosy 1-2 tez - tak jest na SID),
w trybach PWM/PWDC probka jest sygnalem glosu 3 (bez nosnej PWM).
Uzycie: python3 tools/render2.py [sekundy] [smode] [wyjscie.wav]
"""
import os
import sys
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from c64v2 import C64, CYC_FRAME, PAL_HZ  # noqa: E402
from render_wav import Voice  # noqa: E402

SR = 44100
CHUNK = 64                       # probki wyjscia na migawke rejestrow


def simulate(seconds, smode, setup=None):
    m = C64()
    m.mem[m.syms['smode']] = smode
    if setup:
        setup(m)
    m.frames(5)
    m.press(4)                   # F1 play
    t0 = m.now()
    m.run(int(seconds * PAL_HZ))
    return m, t0


def render(m, t0, seconds, smode):
    n = int(seconds * SR)
    log = [(c - t0, r, v) for c, r, v in m.sid_log]
    regs = [0] * 32
    # stan poczatkowy
    i = 0
    while i < len(log) and log[i][0] < 0:
        regs[log[i][1]] = log[i][2]
        i += 1
    nch = n // CHUNK
    voices = [Voice(1), Voice(2)]
    dry = np.zeros(nch * CHUNK)
    wet = np.zeros(nch * CHUNK)
    fc = np.zeros(nch * CHUNK)
    q = np.zeros(nch * CHUNK)
    route = np.zeros(nch * CHUNK, int)
    # sygnal sampli: zero-order hold z czasow zapisow
    if smode == 0:
        sel = [(c, v) for c, r, v in log if r == 0x18]
    elif smode == 1:
        sel = [(c, v) for c, r, v in log if r == 0x10]
    else:
        lo, sel = 0, []
        for c, r, v in log:
            if r == 0x10:
                lo = v
            elif r == 0x11:
                sel.append((c, (v << 8 | lo) >> 4))
    tc = np.array([c for c, _ in sel] or [0])
    tv = np.array([v for _, v in sel] or [0])
    ts = np.arange(nch * CHUNK) * PAL_HZ / SR
    idx = np.clip(np.searchsorted(tc, ts, side='right') - 1, 0, None)
    smp = tv[idx].astype(float)
    if smode == 0:
        vol = (smp.astype(int) & 15) / 15.0
        digi = np.ones_like(vol)                     # glos 3: staly poziom (test + puls)
    else:
        vol = np.full_like(smp, (regs[0x18] & 15 or 15) / 15.0)
        digi = (smp - 128) / 128.0 if smode == 1 else (smp - 128) / 128.0
        digi = -digi if smode == 1 else digi         # PWM: polaryzacja odwrocona
    for k in range(nch):
        tend = (k + 1) * CHUNK * PAL_HZ / SR
        while i < len(log) and log[i][0] < tend:
            regs[log[i][1]] = log[i][2]
            i += 1
        s = slice(k * CHUNK, (k + 1) * CHUNK)
        for v in range(2):
            sig = voices[v].render(regs[v * 7:v * 7 + 7], CHUNK)
            if regs[0x17] & (1 << v):
                wet[s] += sig
            else:
                dry[s] += sig
        if smode and regs[0x17] & 4:
            wet[s] += digi[s] * 1.5
        elif smode:
            dry[s] += digi[s] * 1.5
        fc[s] = 30 + ((regs[0x16] << 3) | (regs[0x15] & 7)) * 5.8
        q[s] = 0.7 + (regs[0x17] >> 4) / 15 * 2.5
        route[s] = regs[0x18] >> 4 & 7
    low = band = 0.0
    out_f = np.empty_like(wet)
    F = 2 * np.sin(np.pi * np.minimum(fc, SR / 6) / SR)
    Qi = 1 / q
    for j in range(len(wet)):
        high = wet[j] - low - Qi[j] * band
        band += F[j] * high
        low += F[j] * band
        r = route[j]
        out_f[j] = (low if r & 1 else 0) + (band if r & 2 else 0) + (high if r & 4 else 0)
    if smode == 0:
        mix = (dry + out_f + digi * 1.5) * vol      # D418: glosnosc mnozy wszystko
        mix -= np.convolve(mix, np.ones(2048) / 2048, 'same')   # usun skladowa stala
    else:
        mix = (dry + out_f) * vol
    mix = mix / max(1e-9, np.abs(mix).max()) * 0.9
    return (mix * 32767).astype(np.int16)


def main():
    sec = float(sys.argv[1]) if len(sys.argv) > 1 else 6
    smode = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    out = sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(HERE), 'preview2_%d.wav' % smode)
    m, t0 = simulate(sec, smode)
    pcm = render(m, t0, sec, smode)
    with wave.open(out, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print('zapisano %s (%.1f s), NMI: %d' % (out, len(pcm) / SR, m.n_nmi))


if __name__ == '__main__':
    main()
