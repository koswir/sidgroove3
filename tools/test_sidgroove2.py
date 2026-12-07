#!/usr/bin/env python3
"""Testy sidgroove2.prg w emulatorze C64 (CPU z cyklami, CIA1/CIA2, NMI, badline).
Uzycie: python3 tools/test_sidgroove2.py"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from c64v2 import C64, PAL_HZ  # noqa: E402

K_RIGHT, K_DOWN, K_F1, K_F3, K_F5 = 2, 7, 4, 5, 6
K_SPACE, K_PLUS, K_MINUS, K_COMMA, K_DOT = 60, 40, 43, 47, 44
K_Q, K_W, K_G, K_A, K_D, K_K, K_L, K_X, K_U, K_J = 62, 9, 26, 10, 18, 37, 42, 23, 30, 34
K_1, K_2 = 56, 59
STEP = PAL_HZ * 60 / 170 / 4
fails = 0


def check(name, cond, info=''):
    global fails
    print(('OK   ' if cond else 'BLAD ') + name + ('  ' + str(info) if info else ''))
    if not cond:
        fails += 1


def boot(setup=None):
    m = C64()
    if setup:
        setup(m)
    m.frames(5)
    return m


def gates(m, reg, t0):
    out, prev = [], 0
    for c, r, v in m.sid_log:
        if r == reg:
            if v & 1 and not prev & 1:
                out.append(round((c - t0) / STEP, 1))
            prev = v
    return out


def t_screen():
    m = boot()
    check('ekran startowy', m.screen_line(0).startswith('sidgroove amen v0.2'), m.screen_line(0))
    check('siatka amen', m.screen_line(3).startswith('amen /1 bd. h2. sd. h2hsh2hs'), m.screen_line(3))
    check('siatka pad', m.screen_line(4).startswith('pad  /8 c-'), m.screen_line(4))
    check('parametry', 'tempo 170' in m.screen_line(11) and 'smode 418' in m.screen_line(17))


def t_timing():
    m = boot()
    S = m.syms
    m.watch = {S['a_end'] + 1}
    m.press(K_F1)
    m.frames(250)
    check('play', m.var('playing') == 1)
    ends = list(m.mem[S['slice_end']:S['slice_end'] + 8])
    names = 'bd sd s2 so h1 h2 h3 hs'.split()
    ev = [(c, v) for c, a, v in m.watch_log if v != 0xff]
    t0 = ev[0][0]
    seq = [(round((c - t0) / STEP, 1), names[ends.index(v)]) for c, v in ev[:11]]
    want = [(0, 'bd'), (2, 'h2'), (4, 'sd'), (6, 'h2'), (7, 'hs'), (8, 'h2'), (9, 'hs'), (10, 'bd'),
            (12, 's2'), (14, 'h2'), (16, 'bd')]
    check('amen: kroki i plastry', [(round(t), n) for t, n in seq] == want, seq)
    check('amen: jitter < 3%% kroku', all(abs(t - round(t)) < 0.03 for t, _ in seq))
    b = gates(m, 4, t0)
    check('bas /4: kroki 0 20 32 56', [round(x) for x in b[:4]] == [0, 20, 32, 56], b[:5])
    s = gates(m, 11, t0)
    check('synth + echo', [round(x) for x in s[:8]] == [2, 5, 8, 11, 14, 17, 18, 21], s[:8])
    ticks = m.n_irq
    m.reset_stats()
    m.run(PAL_HZ)
    check('24 PPQN przy 170 BPM = 68 IRQ/s', abs(m.n_irq - 68) <= 1, m.n_irq)


def t_cpu():
    for mode in (0, 1, 2):
        for worst in (0, 1):
            def setup(m, mode=mode, worst=worst):
                S = m.syms
                m.mem[S['smode']] = mode
                if worst:
                    for i in range(16):
                        m.mem[S['am_on'] + i] = 1
                        m.mem[S['am_pitch'] + i] = 13
            m = boot(setup)
            m.press(K_F1)
            m.reset_stats()
            st = []
            orig = m._enter

            def ent(kind, vec, st=st, orig=orig, m=m):
                if kind == 'nmi':
                    st.append(m.cpu.cycles)
                orig(kind, vec)
            m._enter = ent
            m.frames(100)
            t = sum(m.cyc.values())
            late = sum(1 for a, b in zip(st, st[1:]) if b - a > 200)
            nmi = 100 * m.cyc['nmi'] / t
            check('CPU smode %d %s: NMI %.0f%%, wolne %.0f%%, zgubione NMI %d, IRQ %d/136' % (
                mode, 'najgorzej' if worst else 'motyw', nmi, 100 * m.cyc['main'] / t, late, m.n_irq),
                late == 0 and m.n_irq >= 134)


def t_keys():
    m = boot()
    S = m.syms
    m.press(K_RIGHT)
    check('kursor w prawo', m.var('cur_s') == 1)
    m.press(K_RIGHT, shift=True)
    check('shift = w lewo', m.var('cur_s') == 0)
    m.press(K_RIGHT)
    m.press(K_SPACE)
    check('spacja wstawia amen', m.var('am_on', 1) == 1 and m.var('am_slice', 1) == 0)
    m.press(K_W)
    m.press(K_W)
    check('w: nastepny plaster', m.var('am_slice', 1) == 2)
    m.press(K_PLUS)
    m.press(K_PLUS)
    check('+: pitch amena', m.var('am_pitch', 1) == 14)
    check('inspektor', 's2 pt +02' in m.screen_line(8), m.screen_line(8))
    m.press(K_G)
    check('g: ghost', m.var('am_ghost', 1) == 1)
    m.press(K_SPACE)
    check('spacja usuwa', m.var('am_on', 1) == 0)
    m.press(K_1)
    check('1: dzielnik amena /2', m.var('div', 0) == 2 and m.screen_line(3)[6] == '2')
    m.press(K_DOWN)
    m.press(K_DOWN)
    check('kursor w dol -> bas', m.var('cur_t') == 2)
    m.press(K_SPACE)
    check('wstaw bas', m.var('bs_note', 1) == 24)
    m.press(K_L)
    m.press(K_L)
    m.press(K_A)
    m.press(K_D)
    check('dlugosc/akcent/slide', m.var('bs_len', 1) == 3 and m.var('bs_flags', 1) == 3)
    check('ogon dlugiej nuty', m.screen_line(5)[12:16] == '====', m.screen_line(5))
    m.press(K_U)
    check('u: oktawa w gore', m.var('bs_note', 1) == 36)
    m.press(K_DOWN, shift=True)
    m.press(K_X)
    check('x: STOP padu', m.var('pd_type', 1) == 0xff)
    # autorepeat
    m.keys.add(K_RIGHT)
    m.frames(20)
    m.keys.discard(K_RIGHT)
    m.frames(2)
    check('autorepeat kursora', 6 <= m.var('cur_s') <= 15, m.var('cur_s'))
    # parametry: tempo
    m.press(K_DOT)
    check('tempo 171', m.var('bpm') == 171 and m.cia1.latch == 2463120 // 171 - 1, (m.var('bpm'), m.cia1.latch))
    m.press(K_F3)
    check('f3: poprzedni parametr (res)', m.var('par_sel') == 27)
    m.press(K_F5)
    for _ in range(4):
        m.press(K_F5)
    check('f5 -> rate', m.var('par_sel') == 4)
    m.press(K_DOT)
    m.press(K_DOT)
    check('rate 5 kHz -> zatrzask NMI', m.var('rate') == 2 and m.cia2.latch == round(PAL_HZ / 5000) - 1,
          m.cia2.latch)
    check('rate na ekranie', 'rate  5.0' in m.screen_line(15), m.screen_line(15))
    m.press(K_F5)
    m.press(K_COMMA)
    check('bits 7', m.var('bits') == 7 and m.mem[S['outtab']] == 0x08 | 0x10 and m.mem[S['outtab'] + 1] == 0x18,
          [hex(v) for v in m.mem[S['outtab']:S['outtab'] + 2]])
    m.press(K_F5)
    m.press(K_DOT)
    check('smode PWM: wariant wyjscia w NMI',
          m.var('smode') == 1 and m.mem[S['out_slot'] + 4] == 0x10 and m.mem[S['out_slot'] + 7] == 0x49)
    check('smode PWM: czestotliwosc glosu 3', m.sid[0x0e] | m.sid[0x0f] << 8 == round(2 ** 20 / (m.cia2.latch + 1)))
    m.press(K_DOT)
    check('smode PWDC', m.var('smode') == 2 and m.mem[S['out_slot'] + 5] == 0xd4 and m.mem[S['out_slot'] + 4] == 0x11)


def t_stop():
    m = boot()
    m.press(K_F1)
    m.frames(30)
    m.press(K_F1)
    S = m.syms
    check('stop', m.var('playing') == 0 and m.mem[S['a_rd'] + 2] == S['SILENCE_PAGE'] and m.mem[0xfffa] == S['nmi_c'])
    m.reset_stats()
    m.frames(10)
    check('stop: NMI wylaczone', m.n_nmi == 0, m.n_nmi)
    check('stop: glowice zgaszone', '*' not in m.screen(), m.screen_line(6))
    n = len(m.sid_log)
    m.frames(20)
    vals = {v for c, r, v in m.sid_log[n:] if r == 0x18}
    check('cisza po stopie (D418 stale)', len(vals) <= 1, vals)


if __name__ == '__main__':
    t_screen()
    t_timing()
    t_keys()
    t_stop()
    t_cpu()
    print('WSZYSTKO OK' if not fails else 'BLEDOW: %d' % fails)
    sys.exit(1 if fails else 0)
