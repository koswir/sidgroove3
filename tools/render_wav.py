#!/usr/bin/env python3
"""Podglad audio: uruchamia sidgroove.prg w emulatorze 6502, zbiera zapisy do SID
ramka po ramce i renderuje je PRZYBLIZONYM modelem SID do WAV.
To nie jest reSID - prawdziwe brzmienie uslyszysz w VICE / na C64.
Uzycie: python3 tools/render_wav.py [wyjscie.wav]
"""
import os
import sys
import wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from test_sidgroove import build  # noqa: E402
from c64sim import C64  # noqa: E402

SR = 44100
CLOCK = 985248
SPF = SR // 50
ATT_MS = [2, 8, 16, 24, 38, 56, 68, 80, 100, 250, 500, 800, 1000, 3000, 5000, 8000]


def frames_from_sim(script, nframes):
    prg, syms = build()
    c = C64(prg, syms)
    c.run_frames(2)
    regs = []
    for f in range(nframes):
        for k in script.get(f, []):
            c.keys.append(k)
        c.run_frames(1)
        regs.append(list(c.sid))
    return regs


class Voice:
    def __init__(self, seed):
        self.phase = 0
        self.env = 0.0
        self.state = 'rel'
        self.gate = 0
        self.noise = 0.0
        self.rng = np.random.default_rng(seed)

    def render(self, r, n):
        freq = r[0] | (r[1] << 8)
        pw = (r[2] | (r[3] << 8)) & 0xfff
        ctrl, ad, sr = r[4], r[5], r[6]
        if ctrl & 8:                                   # bit test
            self.phase = 0
        inc = freq * CLOCK / SR
        ph = (self.phase + inc * np.arange(1, n + 1)) % (1 << 24)
        if not ctrl & 8:
            self.phase = ph[-1]
        acc12 = ph / 4096.0                            # 0..4095
        out = np.zeros(n)
        if ctrl & 0x10:
            t = acc12 * 2
            out = np.where(t < 4096, t, 8191 - t)
        elif ctrl & 0x20:
            out = acc12
        elif ctrl & 0x40:
            out = np.where(acc12 >= pw, 4095.0, 0.0)
        elif ctrl & 0x80:
            # szum: nowa probka przy kazdym przejsciu bitu 19 akumulatora
            steps = np.floor(ph / (1 << 19)).astype(np.int64)
            change = np.concatenate(([0], np.diff(steps) != 0)).cumsum()
            vals = self.rng.uniform(0, 4095, change[-1] + 1)
            vals[0] = self.noise
            out = vals[change]
            self.noise = out[-1]
        else:
            out = np.full(n, 2048.0)
        # ADSR (liniowy atak, wykladniczy decay/release)
        g = ctrl & 1
        if g and not self.gate:
            self.state = 'att'
        if not g:
            self.state = 'rel'
        self.gate = g
        a_step = 1.0 / (ATT_MS[ad >> 4] / 1000 * SR)
        d_k = np.exp(-5.0 / (3 * ATT_MS[ad & 15] / 1000 * SR))
        r_k = np.exp(-5.0 / (3 * ATT_MS[sr & 15] / 1000 * SR))
        sus = (sr >> 4) / 15.0
        env = np.empty(n)
        e, st = self.env, self.state
        for i in range(n):
            if st == 'att':
                e += a_step
                if e >= 1:
                    e, st = 1.0, 'dec'
            elif st == 'dec':
                e = sus + (e - sus) * d_k
            else:
                e *= r_k
            env[i] = e
        self.env, self.state = e, st
        return (out - 2048) / 2048 * env


def render(regs):
    voices = [Voice(1), Voice(2), Voice(3)]
    dry = np.zeros(len(regs) * SPF)
    filt_in = np.zeros(len(regs) * SPF)
    fc_arr = np.zeros(len(regs) * SPF)
    q_arr = np.zeros(len(regs) * SPF)
    for f, r in enumerate(regs):
        s = slice(f * SPF, (f + 1) * SPF)
        routing = r[0x17] & 7
        for v in range(3):
            sig = voices[v].render(r[v * 7:v * 7 + 7], SPF)
            if routing & (1 << v):
                filt_in[s] += sig
            else:
                dry[s] += sig
        cut11 = (r[0x16] << 3) | (r[0x15] & 7)
        fc_arr[s] = 30 + cut11 * 5.8
        q_arr[s] = 0.7 + (r[0x17] >> 4) / 15 * 2.5
    # filtr dolnoprzepustowy (state variable, Chamberlin)
    low = band = 0.0
    out_f = np.empty_like(filt_in)
    F = 2 * np.sin(np.pi * np.minimum(fc_arr, SR / 6) / SR)
    Qi = 1 / q_arr
    for i in range(len(filt_in)):
        high = filt_in[i] - low - Qi[i] * band
        band += F[i] * high
        low += F[i] * band
        out_f[i] = low
    mix = (dry + out_f) / 3
    mix = mix / max(1e-9, np.abs(mix).max()) * 0.9
    return (mix * 32767).astype(np.int16)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(HERE), 'preview.wav')
    bar = 97
    script = {0: [0x85]}                                     # F1 play
    for i in range(30):                                      # takty 3-4: cutoff w gore
        script.setdefault(2 * bar + i * 6, []).append(0x56)
    script.setdefault(4 * bar, []).append(0x4d)              # takt 5: akord dur
    for i in range(25):                                      # takty 5-6: cutoff w dol
        script.setdefault(4 * bar + 10 + i * 6, []).append(0x43)
    script.setdefault(6 * bar, []).extend([0x4d, 0x53, 0x53])  # takt 7: moll + wiecej swingu
    nframes = 8 * bar + 30
    regs = frames_from_sim(script, nframes)
    pcm = render(regs)
    with wave.open(out, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("zapisano %s (%.1f s)" % (out, len(pcm) / SR))


if __name__ == '__main__':
    main()
