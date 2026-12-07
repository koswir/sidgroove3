#!/usr/bin/env python3
"""Podglad padow tak, jak zagra je C64 (8 kHz, trzymanie probki).

pady_petle.wav     kazdy pad zapetlony ~3 s (8 bit), slychac czy sklejenie jest czyste
amen_pad_mix.wav   amen + pad zmiksowane w jeden strumien (wersja B), 4 takty w 170 BPM,
                   progresja Cm - Ab - Bb - Gm z przestrajaniem padu jak na C64
                   (wskaznik 8.8 stalopozycyjny), najpierw 8 bit, potem 4 bit.
"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from wav2c64 import read_wav, process, quantize, preview, write_wav  # noqa: E402
from amen_audition import PATTERN, SLICES, BPM  # noqa: E402

ROOT = os.path.dirname(HERE)
RATE = 8000
STEP = RATE * 60 / BPM / 4
PAD_LEVEL = 0.7          # pad troche ciszej niz amen (wbudowane w dane padu)


def load(name, bits, loop, level=1.0):
    x, sr = read_wav(os.path.join(ROOT, 'samples', name))
    y = process(x, sr, RATE, 1.5, loop=loop) * level
    return quantize(y, bits).astype(np.int32)


def amen_stream(bits, bars):
    sl = {s: load('cw_amen04_170_%s.wav' % s, bits, False) for s in SLICES}
    mid = 1 << (bits - 1)
    n = int(STEP * 16 * bars)
    out = np.full(n, mid, np.int32)
    hits = [(int(i * STEP), s) for i, s in enumerate(PATTERN * bars) if s]
    for k, (start, s) in enumerate(hits):
        end = hits[k + 1][0] if k + 1 < len(hits) else n
        seg = sl[s][:end - start]
        out[start:start + len(seg)] = seg
    return out


def pad_stream(loops, chords, bars, bits):
    """Przestrajanie jak na C64: wskaznik 16.8, przyrost = round(256 * 2^(polton/12))."""
    n = int(STEP * 16 * bars)
    per_bar = int(STEP * 16)
    out = np.empty(n, np.int32)
    pos = 0
    for i in range(n):
        name, semi = chords[min(i // per_bar, len(chords) - 1)]
        lp = loops[name]
        inc = round(256 * 2 ** (semi / 12))
        out[i] = lp[(pos >> 8) % len(lp)]
        pos += inc
    return out


def main():
    # 1) same petle
    parts = []
    for name in ('min', 'maj', 'drn'):
        q = load('c64_p1_%s.wav' % name, 8, True)
        reps = int(np.ceil(3 * RATE / len(q)))
        parts += [preview(np.tile(q, reps), 8, RATE) * 0.8, np.zeros(int(44100 * 0.4))]
    write_wav(os.path.join(ROOT, 'pady_petle.wav'), np.concatenate(parts))

    # 2) amen + pad w jednym strumieniu
    chords = [('min', 0), ('maj', -4), ('maj', -2), ('min', -5)]   # Cm Ab Bb Gm
    parts = []
    for bits in (8, 4):
        loops = {n: load('c64_p1_%s.wav' % n, bits, True, PAD_LEVEL) for n in ('min', 'maj')}
        a = amen_stream(bits, 4)
        p = pad_stream(loops, chords, 4, bits)
        mix = (a + p) >> 1                      # na C64: clc / adc / ror
        parts += [preview(mix.astype(np.uint8), bits, RATE) * 0.9, np.zeros(int(44100 * 0.6))]
    write_wav(os.path.join(ROOT, 'amen_pad_mix.wav'), np.concatenate(parts))
    print('zapisano pady_petle.wav i amen_pad_mix.wav')


if __name__ == '__main__':
    main()
