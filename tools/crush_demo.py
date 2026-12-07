#!/usr/bin/env python3
"""Demo efektu 'obnizenia samplerate' tak, jak zrobi go odtwarzacz na C64.

Odtwarzacz zawsze chodzi na 8 kHz (NMI), wskaznik sampla idzie co probke,
ale do SID-a trafia nowa wartosc tylko gdy 8-bitowy akumulator sie przepelni:
    acc += crush ; jesli przeniesienie -> wyjscie = probka   (crush 0 = wylaczone)
Efektywna czestotliwosc = 8000 * crush / 256. Dodatkowo maska bitow (4->1 bit).

Wynik: amen_efekt.wav - 4 takty w 170 BPM:
  takt 1: czysto 8 kHz 4 bit
  takt 2: zjazd 8 kHz -> 2.5 kHz (przejscie)
  takt 3: 4 kHz + 3 bity
  takt 4: powrot do 8 kHz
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
STEP = RATE * 60 / BPM / 4          # probki na 16-tke (nieparzyste - jak na C64, akumulujemy)


def slices():
    out = {}
    for s in SLICES:
        x, sr = read_wav(os.path.join(ROOT, 'samples', 'cw_amen04_170_%s.wav' % s))
        out[s] = quantize(process(x, sr, RATE, 1.5), 4)
    return out


def sequence(sl, bars):
    """Strumien 4-bitowych probek na 8 kHz, jak gra sekwencer (plaster do nastepnego uderzenia)."""
    n = int(STEP * 16 * bars)
    out = np.full(n, 8, np.uint8)
    hits = [(int(i * STEP), s) for i, s in enumerate(PATTERN * bars) if s]
    for k, (start, s) in enumerate(hits):
        end = hits[k + 1][0] if k + 1 < len(hits) else n
        seg = sl[s][:end - start]
        out[start:start + len(seg)] = seg
    return out


def crush(stream, crush_curve, mask_curve):
    out = np.empty_like(stream)
    acc, held = 0, 8
    for i, v in enumerate(stream):
        c = crush_curve[i]
        if c == 0:
            held = v
        else:
            acc += c
            if acc >= 256:
                acc -= 256
                held = v
        m = mask_curve[i]
        out[i] = held & m              # na C64: and maska
    return out


def main():
    sl = slices()
    stream = sequence(sl, 4)
    bar = int(STEP * 16)
    n = len(stream)
    cr = np.zeros(n, int)
    mk = np.full(n, 0x0f, int)
    # takt 2: zjazd z 8 kHz do 2.5 kHz
    t = np.arange(bar)
    rate = 8000 * (2500 / 8000) ** (t / bar)
    cr[bar:2 * bar] = np.round(rate / 8000 * 256).astype(int).clip(1, 255)
    # takt 3: 4 kHz + 3 bity
    cr[2 * bar:3 * bar] = 128
    mk[2 * bar:3 * bar] = 0x0e
    out = crush(stream, cr, mk)
    path = os.path.join(ROOT, 'amen_efekt.wav')
    write_wav(path, preview(out, 4, RATE) * 0.85)
    print('zapisano', path, '(%.1f s)' % (n / RATE))


if __name__ == '__main__':
    main()
