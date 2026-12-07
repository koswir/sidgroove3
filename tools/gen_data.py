#!/usr/bin/env python3
"""Generuje gen/tables.asm i gen/samples.asm dla sidgroove2.asm.

Sample (8 bit bez znaku, 128 = cisza):
  - plastry amena: 8 kHz, dopelnione cisza do pelnej strony (256 B), kazdy od nowej strony;
    odtwarzacz konczy plaster, gdy wskaznik wejdzie na strone 'end'.
  - pady: 4 kHz, petle cykliczne przeliczone do wielokrotnosci 256 probek (petla = pelne strony);
    zmiana stroju z tego powodu jest korygowana w tabelach przyrostow.
Tabele:
  - przyrosty 8.8 dla wysokosci -12..+12 (indeks rate*32 + p+12), osobno dla amena i kazdego padu
  - zatrzask timera NMI (PAL) dla kazdej czestotliwosci
  - glosnosc: 9 stron (poziom 0..8), wartosc ze znakiem = (s-128)*poziom/8
  - czestotliwosc glosu 3 dla trybu PWM (dla kazdej czestotliwosci probkowania)
"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from wav2c64 import read_wav, process, quantize  # noqa: E402

ROOT = os.path.dirname(HERE)
PAL = 985248
BASE_RATE = 8000
RATES = [8000, 6000, 5000, 4000, 3000, 2000, 1500, 1000]
RATE_TXT = ['8.0', '6.0', '5.0', '4.0', '3.0', '2.0', '1.5', '1.0']
AMEN = [('bd', 'bds'), ('sd', 'sd'), ('s2', 'sd2'), ('so', 'sho'),
        ('h1', 'hh'), ('h2', 'hh2'), ('h3', 'hh3'), ('hs', 'hs')]
PADS = [('min', 'min'), ('maj', 'maj'), ('drn', 'drn')]
SAMPLE_BASE = 0x4000


def cyc_resample(y, n):
    """Cykliczne przeliczenie petli do n probek (FFT)."""
    Y = np.fft.rfft(y)
    k = n // 2 + 1
    Z = np.zeros(k, complex)
    m = min(k, len(Y))
    Z[:m] = Y[:m]
    return np.fft.irfft(Z, n) * n / len(y)


def bytes_line(data):
    return ['        !byte ' + ', '.join('$%02x' % b for b in data[i:i + 32]) for i in range(0, len(data), 32)]


def inc88(ratio):
    v = int(round(ratio * 256))
    assert 0 < v < 65536, ratio
    return v & 0xff, v >> 8


def main():
    out_dir = os.path.join(ROOT, 'gen')
    os.makedirs(out_dir, exist_ok=True)
    smp = ['; wygenerowane przez tools/gen_data.py - nie edytowac', '        * = $%04x' % SAMPLE_BASE,
           'silence_page', '        !byte ' + ', '.join(['$80'] * 32)]
    smp += ['        !byte ' + ', '.join(['$80'] * 32)] * 7
    page = SAMPLE_BASE + 256
    slice_start, slice_end = [], []
    for name, f in AMEN:
        x, sr = read_wav(os.path.join(ROOT, 'samples', 'cw_amen04_170_%s.wav' % f))
        q = list(quantize(process(x, sr, BASE_RATE, 1.5), 8))
        q += [128] * (-len(q) % 256)
        smp.append('smp_%s   ; %d stron' % (name, len(q) // 256))
        smp += bytes_line(q)
        slice_start.append(page >> 8)
        page += len(q)
        slice_end.append(page >> 8)
    pad_start, pad_end, pad_corr = [], [], []
    for name, f in PADS:
        x, sr = read_wav(os.path.join(ROOT, 'samples', 'c64_p1_%s.wav' % f))
        y = process(x, sr, BASE_RATE // 2, 1.5, loop=True)
        n = len(y) + (-len(y) % 256)
        y = cyc_resample(y, n)
        y /= np.abs(y).max()
        q = list(quantize(y, 8))
        smp.append('pad_%s   ; %d stron, petla' % (name, n // 256))
        smp += bytes_line(q)
        pad_start.append(page >> 8)
        page += n
        pad_end.append(page >> 8)
        pad_corr.append(n / (len(x) / sr * (BASE_RATE // 2)))
    smp.append('samples_end')
    assert page <= 0xd000, 'sample nie mieszcza sie przed $D000'
    open(os.path.join(out_dir, 'samples.asm'), 'w').write('\n'.join(smp) + '\n')

    t = ['; wygenerowane przez tools/gen_data.py - nie edytowac',
         'NUM_SLICES = %d' % len(AMEN), 'NUM_PADS = %d' % len(PADS), 'NUM_RATES = %d' % len(RATES),
         'SILENCE_PAGE = $%02x' % (SAMPLE_BASE >> 8)]
    t += ['slice_start  !byte ' + ', '.join('$%02x' % v for v in slice_start),
          'slice_end    !byte ' + ', '.join('$%02x' % v for v in slice_end),
          'pad_start    !byte ' + ', '.join('$%02x' % v for v in pad_start),
          'pad_end      !byte ' + ', '.join('$%02x' % v for v in pad_end),
          'slice_names  !scr "%s"' % ''.join(n for n, _ in AMEN),
          'pad_names    !scr "%s"' % ''.join(n for n, _ in PADS),
          'rate_txt     !scr "%s"' % ''.join(RATE_TXT)]
    lat = [round(PAL / r) - 1 for r in RATES]
    t += ['nmi_lat_lo   !byte ' + ', '.join('$%02x' % (v & 0xff) for v in lat),
          'nmi_lat_hi   !byte ' + ', '.join('$%02x' % (v >> 8) for v in lat)]
    # przyrosty: strona _f (ulamek) i _i (calosc), indeks rate*32 + (p+12)
    def inc_tables(label, corr):
        f, i = [0] * 256, [0] * 256
        for r, rate in enumerate(RATES):
            for p in range(-12, 13):
                lo, hi = inc88(BASE_RATE / rate * 2 ** (p / 12) * corr)
                f[r * 32 + p + 12], i[r * 32 + p + 12] = lo, hi
        return ['        !align 255, 0', label + '_f'] + bytes_line(f) + [label + '_i'] + bytes_line(i)
    t += inc_tables('amen_inc', 1.0)
    for k, (name, _) in enumerate(PADS):
        t += inc_tables('pad%d_inc' % k, pad_corr[k])
    # glosnosc
    t += ['        !align 255, 0', 'voltab']
    for lvl in range(9):
        t += bytes_line([int(np.clip(round((s - 128) * lvl / 8), -128, 127)) & 0xff for s in range(256)])
    # PWM: czestotliwosc glosu 3 tak, by w okresie probki akumulator doszedl do 2^20
    # (gorne 12 bit = 0..255), wtedy szerokosc impulsu = wartosc probki (tylko $D410)
    pf = [round(2 ** 20 / (v + 1)) for v in lat]
    t += ['pwm_f_lo     !byte ' + ', '.join('$%02x' % (v & 0xff) for v in pf),
          'pwm_f_hi     !byte ' + ', '.join('$%02x' % (v >> 8) for v in pf)]
    open(os.path.join(out_dir, 'tables.asm'), 'w').write('\n'.join(t) + '\n')
    print('sample: $%04x-$%04x (%d B), korekty padow: %s' % (
        SAMPLE_BASE, page - 1, page - SAMPLE_BASE, ', '.join('%.4f' % c for c in pad_corr)))


if __name__ == '__main__':
    main()
