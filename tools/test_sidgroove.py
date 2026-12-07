#!/usr/bin/env python3
"""Testy sidgroove.prg na emulatorze 6502. Uruchom: python3 tools/test_sidgroove.py"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from asm6502 import assemble  # noqa: E402
from c64sim import C64  # noqa: E402

ROOT = os.path.dirname(HERE)


def build():
    mem, syms = assemble(open(os.path.join(ROOT, 'sidgroove.asm')).read())
    lo, hi = min(mem), max(mem)
    prg = bytes([lo & 0xff, lo >> 8]) + bytes(mem.get(a, 0) for a in range(lo, hi + 1))
    return prg, syms


def gate_ons(log, ctrl_reg):
    """Ramki, w ktorych bramka glosu przechodzi 0 -> 1, z wartoscia rejestru."""
    out, prev = [], 0
    for fr, reg, v in log:
        if reg == ctrl_reg:
            if v & 1 and not prev & 1:
                out.append((fr, v))
            prev = v
    return out


FAILS = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def main():
    prg, syms = build()
    check(syms['template_end'] - syms['template'] == 1000, "szablon ekranu ma 1000 bajtow")
    check(syms['start'] == 2061, "start = $080d (SYS 2061)")

    c = C64(prg, syms)
    c.run_frames(3)
    print(c.screen(range(0, 12)))
    check(c.var('playing') == 0, "po starcie: stop")
    check(c.screen([2]).split()[1] == '124', "BPM 124 na ekranie")

    # --- odtwarzanie ---
    c.keys.append(0x85)  # F1 (klawisz obsluzony w nastepnym obiegu petli)
    c.run_frames(2)
    check(c.var('playing') == 1, "F1 wlacza odtwarzanie")
    start_frame = c.frame
    c.sid_log.clear()
    worst = c.run_frames(200)
    print("  najdluzsze IRQ: %d instrukcji" % worst)
    check(worst < 1500, "IRQ miesci sie w ramce (<1500 instrukcji ~ <6000 cykli z 19656)")

    # mapowanie ramka -> krok: zapisujemy cur_step co ramke w osobnym przebiegu
    drums = gate_ons(c.sid_log, 4)
    bass = gate_ons(c.sid_log, 11)
    chord = gate_ons(c.sid_log, 18)
    print("  perkusja:", [(f - start_frame, '%02x' % v) for f, v in drums[:12]])
    print("  bas     :", [f - start_frame for f, v in bass[:10]])
    print("  akord   :", [f - start_frame for f, v in chord[:6]])

    # 124 BPM -> 16-tki co 50*60/(124*4) = 6.05 ramki; takt (16 krokow) = 96.8 ramki
    kicks = [f for f, v in drums if v == 0x81 and c.sid_log and True]
    first_bar = [f - start_frame for f, v in drums if f - start_frame < 97]
    check(len(first_bar) == 10, "10 uderzen perkusji w pierwszym takcie (kick 4 + snare 2 + hat 4)")
    check(len(bass) >= 20, "bas gra (>=20 nut w 200 ramkach)")
    check(len(chord) >= 6, "akord gra")
    bar2 = [f - start_frame for f, v in bass if 96 <= f - start_frame < 194]
    check(len(bar2) == 10, "10 nut basu w drugim takcie")

    # odstep kick krok0 -> kick krok0 nastepnego taktu
    k0 = [f for f, v in drums]
    bar_len = None
    for f in k0:
        if f - k0[0] > 95:
            bar_len = f - k0[0]
            break
    # pierwszy kick taktu 2 = pierwsze uderzenie po ~97 ramkach
    check(bar_len in (96, 97, 98), "dlugosc taktu ~97 ramek przy 124 BPM (jest %s)" % bar_len)

    # filtr: obwiednia otwiera cutoff po nucie basu
    cut_writes = [v for fr, r, v in c.sid_log if r == 0x16]
    check(max(cut_writes) > 100 and min(cut_writes) < 60, "obwiednia filtra: %d..%d" % (min(cut_writes), max(cut_writes)))

    # --- edycja ---
    print(c.screen(range(5, 12)))
    pat = syms['pat']
    c.keys.extend([0x1d, 0x20])          # w prawo, spacja -> kick krok 1
    c.run_frames(3)
    check(c.mem[pat + 1] == 1, "spacja ustawia krok kicka 1")
    c.keys.extend([0x11, 0x11, 0x11, 0x9d])  # na bas, krok 0
    c.run_frames(5)
    check(c.var('cur_t') == 3 and c.var('cur_s') == 0, "kursor na basie krok 0")
    c.keys.extend([0x2b, 0x2b, 0x55])    # +, +, oktawa w gore
    c.run_frames(4)
    check(c.mem[pat + 48] == 33 + 2 + 12, "nuta basu 33 -> 47 (jest %d)" % c.mem[pat + 48])
    check(c.screen([3]).split()[5] == 'B-3', "status pokazuje nute B-3 (jest %s)" % c.screen([3]).split()[5])
    c.keys.extend([0x20])                # spacja kasuje nute
    c.run_frames(2)
    check(c.mem[pat + 48] == 0, "spacja kasuje nute")
    c.keys.extend([0x20])                # i przywraca ostatnia
    c.run_frames(2)
    check(c.mem[pat + 48] == 47, "spacja przywraca ostatnia nute")

    bpm0 = c.var('bpm')
    c.keys.extend([0x58] * 6)            # X x6
    c.run_frames(7)
    check(c.var('bpm') == bpm0 + 6, "X podnosi tempo")
    inc = c.var('inc_lo') | (c.var('inc_hi') << 8)
    check(inc == (bpm0 + 6) * 87, "przyrost tempa = bpm*87")

    c.keys.extend([0x34])                # mute basu
    c.run_frames(2)
    c.sid_log.clear()
    c.run_frames(100)
    check(len(gate_ons(c.sid_log, 11)) == 0, "mute (4) wycisza bas")
    c.keys.extend([0x34, 0x4d])
    c.run_frames(3)
    check(c.var('chord_type') == 3, "M przelacza akord na dur")

    c.keys.extend([0x50])                # P = stop
    c.run_frames(2)
    check(c.var('playing') == 0, "P zatrzymuje")
    print(c.screen(range(0, 12)))

    print("\n%s" % ("WSZYSTKO OK" if not FAILS else "BLEDY: %d" % len(FAILS)))
    sys.exit(1 if FAILS else 0)


if __name__ == '__main__':
    main()
