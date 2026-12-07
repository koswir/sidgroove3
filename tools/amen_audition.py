#!/usr/bin/env python3
"""Sklada pattern amena z plastrow w roznych jakosciach (oryginal, 8 bit, 4 bit)
do jednego WAV do porownania. Kazda wersja to 2 takty w 170 BPM, potem krotka cisza.
Uzycie: python3 tools/amen_audition.py  (najpierw wav2c64.py do build/samples_*)
"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from wav2c64 import read_wav, write_wav  # noqa: E402

ROOT = os.path.dirname(HERE)
SR = 44100
BPM = 170
STEP = int(SR * 60 / BPM / 4)
SLICES = ['bds', 'hh', 'hh2', 'hh3', 'hs']
# 16 krokow, nazwa plastra albo None; plaster gra az do nastepnego uderzenia
PATTERN = ['bds', None, 'hh', 'hh2', 'hs', 'hh3', 'hh2', 'hs',
           'bds', None, 'bds', 'hh', 'hs', 'hh3', 'hh2', 'hs']
VERSIONS = [
    ('oryginal 44.1 kHz', None),
    ('8 bit 8 kHz', 'samples_8bit_8k'),
    ('4 bit 8 kHz', 'samples_4bit_8k'),
    ('4 bit 6 kHz', 'samples_4bit_6k'),
]


def load(version_dir, name):
    if version_dir is None:
        x, sr = read_wav(os.path.join(ROOT, 'samples', 'cw_amen04_170_%s.wav' % name))
        assert sr == SR
        return x / max(1e-9, np.abs(x).max())
    x, _ = read_wav(os.path.join(ROOT, 'build', version_dir, 'cw_amen04_170_%s_c64.wav' % name))
    return x / max(1e-9, np.abs(x).max())


def bars(version_dir, n=2):
    sl = {s: load(version_dir, s) for s in SLICES}
    out = np.zeros(STEP * 16 * n)
    hits = [(i, s) for i, s in enumerate(PATTERN * n) if s]
    for k, (i, s) in enumerate(hits):
        start = i * STEP
        end = hits[k + 1][0] * STEP if k + 1 < len(hits) else len(out)
        seg = sl[s][:end - start]
        out[start:start + len(seg)] += seg
    return out


def main():
    parts = []
    for name, d in VERSIONS:
        parts.append(bars(d) * 0.8)
        parts.append(np.zeros(int(SR * 0.5)))
        print('  %-18s %.2f s' % (name, len(parts[-2]) / SR))
    out = os.path.join(ROOT, 'amen_porownanie.wav')
    write_wav(out, np.concatenate(parts))
    print('zapisano', out)


if __name__ == '__main__':
    main()
