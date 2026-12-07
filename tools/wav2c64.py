#!/usr/bin/env python3
"""Konwerter WAV -> sample dla C64.

Lancuch: mono -> usuniecie DC -> normalizacja -> lekka kompresja (glosniej w 4 bitach)
-> filtr dolnoprzepustowy (antyaliasing) -> zmiana czestotliwosci -> wyciszenie konca
-> kwantyzacja do 4 albo 8 bitow (bez znaku, cisza = srodek skali).

Wyjscie dla kazdego pliku:
  <nazwa>.bin        surowe dane (4 bity: 2 probki na bajt, starszy polbajt pierwszy)
  <nazwa>.asm        to samo jako !byte dla ACME, z etykieta i dlugoscia
  <nazwa>_c64.wav    podsluch: tak to zabrzmi po konwersji (bez wplywu ukladu SID)

Uzycie:
  python3 tools/wav2c64.py --rate 8000 --bits 4 --out build/samples samples/*.wav
"""
import argparse
import os
import re
import wave

import numpy as np

PAL_CLOCK = 985248


def read_wav(path):
    with wave.open(path) as w:
        ch, sw, sr, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if sw == 2:
        x = np.frombuffer(raw, '<i2').astype(np.float64) / 32768
    elif sw == 1:
        x = (np.frombuffer(raw, np.uint8).astype(np.float64) - 128) / 128
    elif sw == 3:
        b = np.frombuffer(raw, np.uint8).reshape(-1, 3)
        v = (b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8) | (b[:, 2].astype(np.int32) << 16))
        x = np.where(v & 0x800000, v - 0x1000000, v) / 8388608.0
    elif sw == 4:
        x = np.frombuffer(raw, '<i4').astype(np.float64) / 2147483648.0
    else:
        raise ValueError('nieobslugiwana glebia bitowa')
    return x.reshape(-1, ch).mean(axis=1), sr


def lowpass(x, sr, cutoff, taps=255):
    n = np.arange(taps) - (taps - 1) / 2
    h = np.sinc(2 * cutoff / sr * n) * np.blackman(taps)
    h /= h.sum()
    return np.convolve(x, h, mode='same')


def resample(x, sr, rate):
    t = np.arange(0, len(x) / sr, 1 / rate)
    return np.interp(t * sr, np.arange(len(x)), x)


def process(x, sr, rate, drive, loop=False):
    x = x - x.mean()
    x = x / max(1e-9, np.abs(x).max())
    if drive > 0:
        x = np.tanh(drive * x) / np.tanh(drive)
    if loop:
        y = resample_loop(x, sr, rate, 0.45 * rate)
    else:
        x = lowpass(x, sr, 0.45 * rate)
        y = resample(x, sr, rate)
    y = y / max(1e-9, np.abs(y).max())
    if not loop:
        fade = min(len(y), int(rate * 0.004))
        y[len(y) - fade:] *= np.linspace(1, 0, fade)
    return y


def resample_loop(x, sr, rate, cutoff):
    """Petla idealna: przeliczenie cykliczne przez FFT. Koniec przechodzi w poczatek
    dokladnie jak w oryginale; dlugosc zaokraglona do calych probek."""
    n = max(2, round(len(x) * rate / sr))
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / sr)
    X[f > cutoff] = 0
    k = n // 2 + 1
    Y = np.zeros(k, complex)
    m = min(k, len(X))
    Y[:m] = X[:m]
    return np.fft.irfft(Y, n) * n / len(x)


def quantize(y, bits):
    top = (1 << bits) - 1
    return np.clip(np.round((y + 1) / 2 * top), 0, top).astype(np.uint8)


def pack(q, bits):
    if bits == 8:
        return bytes(q)
    if len(q) % 2:
        q = np.append(q, 8)
    return bytes(((q[0::2] << 4) | q[1::2]).astype(np.uint8))


def preview(q, bits, rate, out_sr=44100):
    """Odtworzenie jak na C64: kazda probka trzymana do nastepnej."""
    top = (1 << bits) - 1
    v = q.astype(np.float64) / top * 2 - 1
    idx = np.minimum((np.arange(int(len(v) * out_sr / rate)) * rate / out_sr).astype(int), len(v) - 1)
    return v[idx]


def write_wav(path, x, sr=44100):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((np.clip(x, -1, 1) * 32000).astype('<i2').tobytes())


def label_for(path):
    base = os.path.splitext(os.path.basename(path))[0]
    base = re.sub(r'^[0-9a-f]{8}-', '', base)
    return 'smp_' + re.sub(r'[^a-z0-9_]', '_', base.lower())


def write_asm(path, label, data, nsamples, bits, rate):
    lines = ['; %s: %d probek, %d bit, %d Hz (%.3f s), %d bajtow'
             % (label, nsamples, bits, rate, nsamples / rate, len(data)),
             '%s' % label]
    for i in range(0, len(data), 16):
        lines.append('        !byte ' + ', '.join('$%02x' % b for b in data[i:i + 16]))
    lines.append('%s_end' % label)
    open(path, 'w').write('\n'.join(lines) + '\n')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('files', nargs='+')
    ap.add_argument('--rate', type=int, default=8000, help='czestotliwosc probkowania na C64 (domyslnie 8000)')
    ap.add_argument('--bits', type=int, choices=(4, 8), default=4)
    ap.add_argument('--drive', type=float, default=1.5, help='kompresja tanh, 0 = wylaczona')
    ap.add_argument('--out', default='build/samples')
    ap.add_argument('--loop', action='store_true', help='plik jest gotowa petla: przelicz cyklicznie, bez wyciszania konca')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    total = 0
    print('timer NMI (PAL): %d cykli na probke' % round(PAL_CLOCK / a.rate))
    for f in a.files:
        x, sr = read_wav(f)
        y = process(x, sr, a.rate, a.drive, loop=a.loop)
        q = quantize(y, a.bits)
        data = pack(q, a.bits)
        lab = label_for(f)
        base = os.path.join(a.out, lab[4:])
        open(base + '.bin', 'wb').write(data)
        write_asm(base + '.asm', lab, data, len(q), a.bits, a.rate)
        write_wav(base + '_c64.wav', preview(q, a.bits, a.rate))
        total += len(data)
        print('%-26s %.3f s -> %5d probek, %5d bajtow' % (lab, len(x) / sr, len(q), len(data)))
    print('razem: %d bajtow (%.1f KB)' % (total, total / 1024))


if __name__ == '__main__':
    main()
