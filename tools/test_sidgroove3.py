#!/usr/bin/env python3
"""Tests of sidgroove3.prg in the C64 model (cycle CPU, CIA1/CIA2, NMI, bad lines,
joystick, MIDI ACIA, KERNAL traps for disk).  Usage: python3 tools/test_sidgroove3.py [name...]"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from c64v2 import C64, PAL_HZ  # noqa: E402

K = dict(DEL=0, COL=45, SEM=50, EQU=53, N5=16, N6=19, FK=21, RK=17, RET=1, CRH=2, F7=3, F1=4, F3=5, F5=6, CRV=7, W=9, A=10, Z=12, S=13, E=14, R=17,
         D=18, C=20, F=21, X=23, V=31, J=34, L=42, DOT=44, SLASH=55, LARR=57, SPC=60, CBM=61, Q=62,
         N1=56, N2=59, N3=8, N4=11)
STEP = PAL_HZ * 60 / 170 / 4
fails = 0
BOOT = None


def check(name, cond, info=''):
    global fails
    print(('OK   ' if cond else 'FAIL ') + name + ('  ' + str(info) if info else ''))
    if not cond:
        fails += 1


def boot(setup=None):
    m = C64('sidgroove3.asm')
    if setup:
        setup(m)
    m.frames(30)
    return m


def key(m, name, shift=False, cbm=False, frames=3):
    if cbm:
        m.keys.add(K['CBM'])
    m.press(K[name], frames, shift)
    m.keys.discard(K['CBM'])
    m.frames(2)


def par(m, name):
    return m.mem[m.syms['par'] + m.syms['P_' + name]]


def setpar(m, name, v):
    m.mem[m.syms['par'] + m.syms['P_' + name]] = v


def gates(m, reg, t0, since=0):
    out, prev = [], 0
    for c, r, v in m.sid_log[since:]:
        if r == reg:
            if v & 1 and not prev & 1:
                out.append(round((c - t0) / STEP, 2))
            prev = v
    return out


def amen_hits(m, t0):
    S = m.syms
    ends = list(m.mem[S['slice_end']:S['slice_end'] + 8])
    names = 'bd sd s2 so h1 h2 h3 hs'.split()
    return [(round((c - t0) / STEP, 2), names[ends.index(v)]) for c, a, v in m.watch_log if v != 0xff]


def t_screen():
    m = boot()
    check('memory: code < $4000, tables + texts < $d000', m.syms['code_end'] <= 0x4000
          and m.syms['tables_end'] <= 0xd000, (hex(m.syms['code_end']), hex(m.syms['tables_end'])))
    check('top bar', m.screen_line(0).startswith('sidgroove3 seq ed01 pl01'), m.screen_line(0))
    check('amen row', m.screen_line(3).startswith('am/1 16 bd. h2. sd. h2hsh2hsbd. s2. h2.'), m.screen_line(3))
    check('bass row', m.screen_line(5).startswith('bs/4 16 c-. . . . d#. . g#'), m.screen_line(5))
    check('inspector', m.screen_line(8).startswith('amen 01: slbd  pt+00 pr100 rt  -'), m.screen_line(8))
    key(m, 'F5')
    sc = m.screen()
    check('params page', 'alvl    8' in sc and 'tempo 170' in sc and 'cut    73' in sc, m.screen_line(3))
    key(m, 'F7')
    check('perform page', m.screen_line(2).startswith('a    1 .') and 'joy u/d' in m.screen(), m.screen_line(2))


def t_timing():
    m = boot()
    S = m.syms
    m.watch = {S['a_end'] + 1}
    key(m, 'F1')
    m.frames(250)
    check('playing', m.var('playing') == 1)
    hits = amen_hits(m, m.watch_log[0][0] if m.watch_log else 0)
    t0 = hits[0][0] if hits else 0
    ev = [(round(t - t0), n) for t, n in hits]
    want = [(0, 'bd'), (2, 'h2'), (4, 'sd'), (6, 'h2'), (7, 'hs'), (8, 'h2'), (9, 'hs'), (10, 'bd'),
            (12, 's2'), (14, 'h2'), (16, 'bd')]
    check('amen steps + slices', ev[:11] == want, ev[:12])
    off = [(t - t0) - round(t - t0) for t, _ in hits[:40]]
    jit = (max(off) - min(off)) * STEP / PAL_HZ * 1000
    check('amen jitter %.1f ms (< 4 ms)' % jit, jit < 4)
    c0 = m.watch_log[0][0]
    b = gates(m, 4, c0)
    check('bass /4: steps 0 20 32 56', [round(x) for x in b[:4]] == [0, 20, 32, 56], b[:5])
    s = gates(m, 11, c0)
    check('synth + echo (3 x 3/16, a new note restarts the echo)', [round(x) for x in s[:8]] == [2, 5, 8, 11, 14, 17, 18, 21], s[:10])
    m.reset_stats()
    m.run(PAL_HZ)
    check('24 PPQN at 170 BPM = 68 IRQ/s', abs(m.n_irq - 68) <= 1, m.n_irq)


def t_cpu():
    for mode in (0, 1):
        for worst in (0, 1):
            def setup(m, mode=mode, worst=worst):
                S = m.syms
                m.mem[S['GLOB'] + 2] = mode            # SMODE
                if worst:
                    for i in range(16):
                        m.mem[S['AM_SL'] + i] = i & 7
                        m.mem[S['AM_PT'] + i] = 13
                        m.mem[S['AM_FX'] + i] = 0x10   # ratchet x2
                        m.mem[S['PD_TY'] + i] = 1 + (i & 1)
                        m.mem[S['BS_NT'] + i] = 24
                        m.mem[S['BS_FX'] + i] = 0x20
                        m.mem[S['SY_NT'] + i] = 60
                    for p in ('BPWD', 'SPWD', 'FLFOD', 'VIBD'):
                        m.mem[S['SNAP'] + 16 * S['P_' + p]] = 15
            m = boot(setup)
            key(m, 'F1')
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
            check('CPU %s %s: NMI %.0f%%, IRQ %.1f%%, free %.0f%%, lost NMI %d, IRQ %d/136, max IRQ %d cyc' % (
                'PWM' if mode else '418', 'worst' if worst else 'motif', 100 * m.cyc['nmi'] / t,
                100 * m.cyc['irq'] / t, 100 * m.cyc['main'] / t, late, m.n_irq, m.max_irq),
                late == 0 and m.n_irq >= 135 and m.cyc['main'] / t > (0.0 if worst else 0.04))


def t_edit():
    m = boot()
    S = m.syms
    key(m, 'D')
    check('d: cursor right', m.var('cur_s') == 1)
    key(m, 'SPC')
    check('space inserts amen (last slice)', m.var('AM_SL', 1) == 0)
    key(m, 'CRH')
    key(m, 'CRH')
    check('crsr lr: next slice', m.var('AM_SL', 1) == 2, m.var('AM_SL', 1))
    key(m, 'RET')
    key(m, 'CRH', shift=True)
    check('return + shift crsr: pitch +12', m.var('AM_PT', 1) == 24)
    check('inspector', 'pt+12' in m.screen_line(8), m.screen_line(8))
    key(m, 'RET')
    key(m, 'CRV')
    key(m, 'CRV')
    check('prob 50%', (m.var('AM_FX', 1) >> 2) & 3 == 2 and 'pr 50' in m.screen_line(8), m.screen_line(8))
    key(m, 'RET')
    key(m, 'CRH')
    check('ratchet x2', (m.var('AM_FX', 1) >> 4) & 3 == 1 and 'rt x2' in m.screen_line(8), m.screen_line(8))
    key(m, 'RET')
    check('field wraps', m.var('cur_f') == 0)
    key(m, 'DOT')
    check('. ghost', m.var('AM_FX', 1) & 1 == 1)
    key(m, 'SPC')
    check('space removes', m.var('AM_SL', 1) == 0xff)
    key(m, 'N2', cbm=True)
    check('c= 2: divider /2', m.var('P_DIV', 0) == 2 and m.screen_line(3)[3] == '2', m.screen_line(3))
    key(m, 'S')
    key(m, 'S')
    check('s s: bass track', m.var('cur_t') == 2 and m.var('cur_f') == 0)
    key(m, 'SPC')
    check('insert bass note', m.var('BS_NT', 1) == 24)
    key(m, 'CRV', shift=True)
    key(m, 'CRV', shift=True)
    key(m, 'CRV', shift=True)
    check('bass down to C0', m.var('BS_NT', 1) == 0, m.var('BS_NT', 1))
    key(m, 'RET')
    key(m, 'CRH')
    key(m, 'CRH')
    check('length 3 + tail', m.var('BS_LN', 1) == 3 and m.screen_line(5)[12:16] == '====', m.screen_line(5))
    key(m, 'SLASH')
    key(m, 'DOT')
    check('slide + accent', m.var('BS_FX', 1) & 3 == 3 and m.screen_line(5)[11] == '>', m.screen_line(5))
    key(m, 'C', cbm=True)
    key(m, 'E')
    check('e: edit pattern 2', m.var('edit_pat') == 1 and 'ed02' in m.screen_line(0), m.screen_line(0))
    key(m, 'V', cbm=True)
    check('paste track into pattern 2', m.var('BS_NT', 17) == 0 and m.var('BS_NT', 16 + 5) == 15 and
          m.var('P_DIV', 32 + 1) == 4)
    m.keys.add(K['D'])
    m.frames(25)
    m.keys.discard(K['D'])
    m.frames(2)
    check('autorepeat', 5 <= m.var('cur_s') <= 15, m.var('cur_s'))
    key(m, 'W')
    key(m, 'SLASH')
    check('pad STOP', m.var('PD_TY', 16 + m.var('cur_s')) == 0xff)
    key(m, 'Z')
    check('z: amen muted', par(m, 'MUTE') == 1 and ' -pbs ' in m.screen_line(0), m.screen_line(0))
    key(m, 'Z')


def t_params():
    m = boot()
    S = m.syms
    key(m, 'F5')
    key(m, 'CRH')
    check('alvl 8 is max', par(m, 'ALVL') == 8)
    key(m, 'S')
    key(m, 'CRH')
    key(m, 'CRH')
    check('boost 2 -> amen gain page 12', par(m, 'BOOST') == 2 and m.var('amen_pg') == 0xe0 + 12, m.var('amen_pg'))
    check('boost on screen', 'boost   2' in m.screen_line(4), m.screen_line(4))
    for _ in range(5):
        key(m, 'S')
    check('s: tempo (blank row skipped)', m.var('par_sel') == S['P_TEMPO'], m.var('par_sel'))
    key(m, 'CRH', shift=True)
    check('tempo 180 -> latch', par(m, 'TEMPO') == 180 and m.cia1.latch == 2463120 // 180 - 1)
    check('tempo in top bar', ' 180 ' in m.screen_line(0), m.screen_line(0))
    key(m, 'D')
    key(m, 'D')
    check('d d: column 3', m.var('pcol') == 2)
    key(m, 'W')
    key(m, 'D')
    check('-> column 4 FLFOD/JOYUD area', m.var('pcol') == 3, (m.var('pcol'), m.var('prow')))
    # gain pages
    for g in (4, 8, 12, 16):
        pg = 0xe000 + g * 256
        v = m.mem[pg + 0x80 + 100]
        vn = m.mem[pg + 0x80 - 100]
        print('     gain page %2d: +100 -> %3d, -100 -> %4d' % (g, v, vn - 256 if vn > 127 else vn))
    check('gain 8 = unity', m.mem[0xe800 + 0x80 + 100] == 100 and m.mem[0xe800 + 0x80 - 100] == 256 - 100)
    check('gain 16 soft clip <= 127', max(m.mem[0xf000 + 0x80:0xf000 + 0x100]) <= 127)
    # sample mode PWM
    m.mem[S['par_sel']] = S['P_SMODE']
    key(m, 'CRH')
    check('smode PWM: output variant', par(m, 'SMODE') == 1 and m.mem[S['out_slot'] + 4] == 0x10, m.mem[S['out_slot'] + 4])


def t_patterns_scenes():
    def setup(m):
        S = m.syms
        # pattern 2: amen only on step 0 with slice h1, sound: CUT 200
        m.mem[S['AM_SL'] + 16] = 4
        m.mem[S['SNAP'] + 16 * S['P_CUT'] + 1] = 200
        # scene B = 1 1 2
        sc = S['SCENES'] + 16
        m.mem[sc:sc + 4] = bytes([0, 0, 1, 0xff])
    m = boot(setup)
    S = m.syms
    key(m, 'F7')
    m.watch = {S['a_end'] + 1}
    key(m, 'N2')
    check('2 on perform: starts scene B', m.var('playing') == 1)
    m.frames(20)
    check('scene running', m.var('mode_scene') == 1 and m.var('cur_scene') == 1, m.screen_line(3))
    bars = [(m.var('play_pat'), m.var('chain_pos'), par(m, 'CUT'))]
    while len(bars) < 5:
        cp = m.var('chain_pos')
        while m.var('chain_pos') == cp:
            m.frames(1)
        m.frames(3)
        bars.append((m.var('play_pat'), m.var('chain_pos'), par(m, 'CUT')))
    check('chain 1 1 2 and sound per pattern', bars[:4] == [(0, 0, 73), (0, 1, 73), (1, 2, 200), (0, 0, 73)], bars[:6])
    # sound edited while pattern repeats is kept, reload only on pattern change
    m.mem[S['par'] + S['P_CUT']] = 50
    while m.var('chain_pos') != 1:
        m.frames(1)
    check('repeat of the same pattern: no reload', par(m, 'CUT') == 50, par(m, 'CUT'))
    # scene queue: next bar, playheads reset
    key(m, 'N1')
    m.frames(10)
    check('queued scene A', m.var('q_scene') == 0 and '*' in m.screen_line(2)[:2], m.screen_line(2))
    while m.var('q_scene') != 0xff:
        m.frames(1)
    while m.var('ts', 3) == 0xff:
        m.frames(1)
    check('scene switch at the bar', m.var('gstep') & 15 == 0 and m.var('cur_scene') == 0, m.var('gstep'))
    check('playheads reset', [m.var('ts', i) for i in range(4)] == [0, 0, 0, 0])
    # snapshot save
    key(m, 'F1')
    key(m, 'F3')
    key(m, 'E')
    setpar(m, 'CUT', 77)
    key(m, 'S', cbm=True)
    check('c= s: snapshot into pattern 2', m.var('SNAP', 16 * S['P_CUT'] + 1) == 77)
    # F1: pattern mode, no sound reload
    setpar(m, 'CUT', 99)
    key(m, 'F1')
    m.frames(200)
    check('f1: plays edit pattern without reload', m.var('play_pat') == 1 and par(m, 'CUT') == 99)
    key(m, 'F1')
    # pattern copy / paste
    key(m, 'F7')
    key(m, 'C', cbm=True)
    key(m, 'F3')
    key(m, 'E')
    key(m, 'F7')
    key(m, 'V', cbm=True)
    check('pattern copy 2 -> 3', m.var('AM_SL', 32) == 4 and m.var('SNAP', 16 * S['P_CUT'] + 2) == 77)
    # chain editing
    key(m, 'S')
    key(m, 'D')
    key(m, 'D')
    key(m, 'D')
    key(m, 'CRV')
    check('chain edit: empty slot = copy of the slot before', m.var('SCENES', 16 + 3) == 1, m.screen_line(3))
    key(m, 'CRH')
    check('chain edit: + on a filled slot', m.var('SCENES', 16 + 3) == 2, m.screen_line(3))
    key(m, 'SPC')
    check('space = end', m.var('SCENES', 16 + 3) == 0xff)


def t_prob_ratchet():
    def setup(m):
        S = m.syms
        for i in range(16):
            m.mem[S['AM_SL'] + i] = 0
            m.mem[S['AM_FX'] + i] = 2 << 2          # 50 %
        m.mem[S['BS_FX'] + 0] = 0x20                # bass step 1 ratchet x3
        m.mem[S['P_DIV'] + 32] = 1                  # bass /1
    m = boot(setup)
    S = m.syms
    m.watch = {S['a_end'] + 1}
    key(m, 'F1')
    m.frames(500)
    n = sum(1 for c, a, v in m.watch_log if v != 0xff)
    steps = m.frames and (500 * 19656) / STEP
    check('prob 50%%: %d hits of ~%d steps' % (n, steps), 0.35 < n / steps < 0.65)
    t0 = m.sid_log[0][0]
    b = gates(m, 4, 0)
    d = [round(y - x, 2) for x, y in zip(b, b[1:])][:4]
    check('ratchet x3: three bass hits 1/3 step apart', all(abs(x - 1 / 3) < 0.06 for x in d[:2]), d)


def t_fx_joy():
    m = boot()
    S = m.syms
    key(m, 'F7')
    key(m, 'F1')
    m.frames(10)
    lat0 = m.cia2.latch
    m.keys.add(K['E'])
    m.frames(5)
    check('e held: crush (rate 2 kHz)', m.var('cur_rate') == 5 and m.cia2.latch != lat0, m.cia2.latch)
    m.keys.discard(K['E'])
    m.frames(5)
    check('e released: rate back', m.var('cur_rate') == 0 and m.cia2.latch == lat0)
    m.keys.add(K['F'])
    m.frames(5)
    check('f held: drums only', m.var('mute_eff') == 0b1110)
    m.keys.discard(K['F'])
    m.frames(5)
    check('f released', m.var('mute_eff') == 0)
    m.keys.add(K['R'])
    m.frames(5)
    check('r held: filter open', m.sid[0x16] == 0xff)
    m.keys.discard(K['R'])
    m.frames(5)
    check('r released: cutoff back', m.sid[0x16] < 0xff, m.sid[0x16])
    m.keys.add(K['Q'])
    m.frames(30)
    check('q held: roll', m.var('fx_bits') & 1 == 1)
    m.keys.discard(K['Q'])
    # joystick: up = +JOYUD (CUT), right = +JOYLR (RES)
    cut = par(m, 'CUT')
    m.joy = 1
    m.frames(20)
    m.joy = 0
    check('joystick up: cut +1 per tick', cut + 15 <= par(m, 'CUT') <= cut + 40, (cut, par(m, 'CUT')))
    m.joy = 4
    m.frames(20)
    m.joy = 0
    check('joystick left: res -', par(m, 'RES') < 15, par(m, 'RES'))
    m.joy = 16
    m.frames(3)
    check('fire: momentary roll', m.var('fx_bits') & 1 == 1)
    m.joy = 0
    m.frames(3)
    check('fire released', m.var('fx_bits') == 0)
    m.frames(5)
    check('perform: fx row', 'roll' in m.screen_line(19), m.screen_line(19))
    key(m, 'F1')


def t_disk():
    m = boot()
    S = m.syms
    key(m, 'S', shift=True)
    check('shift s asks', 'save project' in m.screen_line(24), m.screen_line(24))
    key(m, 'RET')
    m.frames(5)
    check('saved file', 'SG3-PROJ-01' in m.disk and len(m.disk['SG3-PROJ-01']) == S['prj_end'] - S['PRJ'] + 2,
          list(m.disk))
    check('kernal calls with KERNAL mapped', all(b & 2 for a, n, b in m.kernal_calls), m.kernal_calls)
    check('message saved', 'project saved' in m.screen_line(24), m.screen_line(24))
    check('back to $35, timers on', m.mem[1] == 0x35 and m.cia1.mask & 1)
    m.mem[S['AM_SL']] = 3
    setpar(m, 'TEMPO', 120)
    key(m, 'L', shift=True)
    key(m, 'RET')
    m.frames(5)
    check('load restores project + globals', m.var('AM_SL') == 0 and par(m, 'TEMPO') == 170, par(m, 'TEMPO'))
    m.reset_stats()
    m.frames(10)
    check('IRQ runs after disk', m.n_irq >= 10)
    key(m, 'F1')
    key(m, 'S', shift=True)
    m.frames(10)
    check('disk only when stopped', 'stop playback' in m.screen_line(24))


def t_midi():
    def setup(m):
        m.mem[m.syms['GLOB'] + 3] = 1     # MIDI: Sequential
    m = boot(setup)
    key(m, 'F1')
    m.frames(200)
    key(m, 'F1')
    b = [v for c, a, v in m.midi_out]
    clocks = [c for c, a, v in m.midi_out if v == 0xf8]
    per_beat = (clocks[-1] - clocks[0]) / (len(clocks) - 1) * 24 / PAL_HZ
    check('midi: start, clocks, stop', b[0] == 0xfa and b[-1] == 0xfc and b.count(0xf8) > 100, b[:3])
    check('midi: 24 clocks per beat at 170 bpm', abs(per_beat - 60 / 170) < 0.002, per_beat)
    check('midi: Sequential tx $de01', all(a == 0xde01 for c, a, v in m.midi_out))


def t_stop():
    m = boot()
    key(m, 'F1')
    m.frames(30)
    key(m, 'F1')
    S = m.syms
    check('stop', m.var('playing') == 0 and m.mem[S['a_rd'] + 2] == S['SILENCE_PAGE'] and m.mem[0xfffa] == S['nmi_c'])
    m.reset_stats()
    m.frames(10)
    check('stop: NMI off', m.n_nmi == 0, m.n_nmi)
    check('stop: no playheads', not any(c & 0x80 for c in m.mem[0x400 + 3 * 40:0x400 + 7 * 40]))


def t_sound():
    def setup(m):
        S = m.syms
        def snap(name, v):
            m.mem[S['SNAP'] + 16 * S['P_' + name]] = v
        snap('BPUL', 1)          # bass saw + pulse
        snap('BPWD', 15)         # bass PW LFO
        snap('VIBD', 15)         # vibrato
        snap('EDEP', 15)         # filter envelope from bass
        snap('CUT', 20)
    m = boot(setup)
    S = m.syms
    key(m, 'F1')
    m.frames(150)
    g = [v for c, r, v in m.sid_log if r == 4 and v & 1]
    check('bass saw + pulse = $61', g and all(v == 0x61 for v in g), set(g))
    pw = {m.sid_log[i][2] for i in range(len(m.sid_log)) if m.sid_log[i][1] == 3}
    check('bass PW moves (LFO)', len(pw) > 6, sorted(pw))
    cut = [v for c, r, v in m.sid_log if r == 0x16][20:]
    hi = m.mem[S['cut_hi']:S['cut_hi'] + 256]
    check('filter envelope: cutoff jumps and decays', max(cut) >= hi[150] and min(cut) <= hi[25],
          (min(cut), max(cut)))
    f = {(m.sid_log[i][2]) for i in range(len(m.sid_log)) if m.sid_log[i][1] == 8}
    check('vibrato moves synth pitch', len(f) > 2, sorted(f))
    key(m, 'F1')


def t_chain_div():
    """Chain of patterns with different dividers: every new divider starts at step 1."""
    def setup(m):
        S = m.syms
        for p in (0, 1, 2):                       # amen: bd on 0, sd on 8, hats elsewhere
            for st in range(16):
                m.mem[S['AM_SL'] + 16 * p + st] = 0 if st == 0 else (1 if st == 8 else 5)
        m.mem[S['P_DIV'] + 0] = 2                 # pattern 1: amen /2
        m.mem[S['P_DIV'] + 1] = 1                 # pattern 2: amen /1
        m.mem[S['P_DIV'] + 2] = 2                 # pattern 3: amen /2
        sc = S['SCENES'] + 16                     # scene B = 1 2 3 3
        m.mem[sc:sc + 5] = bytes([0, 1, 2, 2, 0xff])
    m = boot(setup)
    S = m.syms
    key(m, 'F7')
    m.watch = {S['a_end'] + 1}
    key(m, 'N2')
    starts = []
    last = None
    for _ in range(600):
        m.frames(1)
        cp = m.var('chain_pos')
        if cp != last and m.var('ts', 0) != 0xff and m.var('mode_scene') and m.var('gstep') & 15 in (0, 1):
            starts.append((cp, m.var('play_pat'), m.var('ts', 0), m.var('gstep') & 15))
            last = cp
        if len(starts) >= 5:
            break
    # /2 -> /1 -> /2: restart at step 1 (ts 0); 3 -> 3 (same /2): goes on with the second half (ts 8)
    want = [(0, 0, 0), (1, 1, 0), (2, 2, 0), (3, 2, 8), (0, 0, 0)]
    got = [(cp, pp, t) for cp, pp, t, g in starts]
    check('chain /2 /1 /2 /2: steps at each bar', got == want, starts)
    hits = amen_hits(m, 0)
    check('pattern change hits bd first', len(hits) > 10 and hits[0][1] == 'bd', hits[:3])
    key(m, 'F1')


def t_cutoff():
    m = boot()
    S = m.syms
    lo = list(m.mem[S['cut_lo']:S['cut_lo'] + 256])
    hi = list(m.mem[S['cut_hi']:S['cut_hi'] + 256])
    v = [h * 8 + l for h, l in zip(hi, lo)]
    check('cutoff curve 0..2047, monotonic', v[0] == 0 and v[255] == 2047 and v == sorted(v), (v[0], v[255]))
    check('low range is fine-grained', 60 <= v[73] <= 68 and v[116] <= 165 and v[164] >= 395, (v[73], v[116], v[164]))
    for name, val in (('ESRC', 0), ('FLFOD', 0), ('CUT', 100)):
        setpar(m, name, val)
    m.frames(5)
    check('$d415/$d416 from the curve', m.sid[0x16] * 8 + (m.sid[0x15] & 7) == v[100], (m.sid[0x15], m.sid[0x16]))
    check('default CUT 73', m.var('SNAP', 16 * S['P_CUT']) == 73)
    # pattern select: no wrap
    key(m, 'F3')
    key(m, 'Q')
    check('q on pattern 1 stays', m.var('edit_pat') == 0)
    for _ in range(17):
        key(m, 'E')
    check('e stops at 16', m.var('edit_pat') == 15)
    # project of version 1: CUT was the high byte
    m.mem[S['P_LEN']:S['P_LEN'] + 64] = bytes([5] * 64)       # stale lengths in memory
    prj = bytearray(m.mem[S['PRJ']:S['P_LEN']])               # a version-1 file ends before P_LEN
    prj[3] = 1
    off = S['SNAP'] - S['PRJ'] + 16 * S['P_CUT']
    prj[off:off + 16] = bytes([8, 0, 255, 20] + [8] * 12)
    m.disk['SG3-PROJ-01'] = bytes([S['PRJ'] & 255, S['PRJ'] >> 8]) + bytes(prj)
    key(m, 'L', shift=True)
    key(m, 'RET')
    m.frames(5)
    conv = [m.var('SNAP', 16 * S['P_CUT'] + i) for i in range(4)]
    check('v1 project: CUT converted', conv[0] >= 70 and conv[0] <= 75 and conv[1] == 0 and conv[2] == 255
          and hi[conv[3]] >= 20 and hi[conv[3] - 1] < 20 and m.var('PRJ', 3) == 3, conv)
    check('old project: track lengths 16', all(m.var('P_LEN', i) == 16 for i in range(64)))


def t_fields():
    m = boot()
    f = []
    key(m, 'FK')
    f.append(m.var('cur_f'))
    key(m, 'RK')
    f.append(m.var('cur_f'))
    key(m, 'RK')
    f.append(m.var('cur_f'))
    key(m, 'S')                                  # pad: 3 fields
    key(m, 'RK')
    f.append(m.var('cur_f'))
    key(m, 'FK')
    f.append(m.var('cur_f'))
    check('r / f: previous / next step field', f == [1, 0, 3, 2, 0], f)
    check('inspector shows it', 'ch' in m.screen_line(8), m.screen_line(8))


def t_length():
    """Track length (C= 5 / C= 6), reset to step 1 on another pattern, bass <-> synth copy."""
    m = boot()
    S = m.syms
    for _ in range(4):
        key(m, 'N5', cbm=True)                    # amen 16 -> 12
    check('c= 5: amen length 12', m.var('P_LEN', 0) == 12 and m.screen_line(3).startswith('am/1 12'),
          m.screen_line(3))
    check('steps past the length: no dots', m.screen_line(3)[8 + 2 * 13:8 + 2 * 14] == '  ', m.screen_line(3))
    key(m, 'N6', cbm=True)
    check('c= 6: 13', m.var('P_LEN', 0) == 13)
    for _ in range(20):
        key(m, 'N5', cbm=True)
    check('length stops at 1', m.var('P_LEN', 0) == 1)
    for _ in range(5):
        key(m, 'N6', cbm=True)
    check('length 6', m.var('P_LEN', 0) == 6)
    key(m, 'F1')
    seen = []
    for _ in range(250):
        m.frames(1)
        v = m.var('ts', 0)
        if not seen or seen[-1] != v:
            seen.append(v)
    check('amen loops over 6 steps (polymeter)', set(seen) <= set(range(6)) | {255} and max(seen) == 5
          and 0 in seen[1:], seen[:20])
    check('bass still 16', max(m.var('ts', 2) for _ in range(1)) < 16)
    key(m, 'F1')
    # another pattern in a chain: every track from step 1
    m2 = boot(lambda m: (m.mem.__setitem__(slice(m.syms['SCENES'] + 16, m.syms['SCENES'] + 19), bytes([0, 1, 0xff])),
                         m.mem.__setitem__(m.syms['P_LEN'] + 0, 6),
                         m.mem.__setitem__(m.syms['P_DIV'] + 17, 8), m.mem.__setitem__(m.syms['P_DIV'] + 33, 4)))
    key(m2, 'F7')
    key(m2, 'N2')
    got = []
    last = None
    for _ in range(500):
        m2.frames(1)
        cp = m2.var('chain_pos')
        if cp != last and m2.var('gstep') & 15 == 2 and m2.var('tick') == 0:
            got.append((cp, m2.var('play_pat'), [m2.var('ts', i) for i in range(4)]))
            last = cp
        if len(got) >= 3:
            break
    check('pattern change: all tracks from step 1', len(got) == 3 and all(g[2] == [2, 0, 0, 2] for g in got), got)
    check('same dividers: slow tracks restart too', any(g[1] == 1 for g in got), got)
    key(m2, 'F1')
    # bass -> synth and synth -> bass
    m3 = boot()
    key(m3, 'S')
    key(m3, 'S')                                  # bass
    key(m3, 'C', cbm=True)
    key(m3, 'S')                                  # synth
    key(m3, 'V', cbm=True)
    bs = list(m3.mem[S['BS_NT']:S['BS_NT'] + 16])
    sy = list(m3.mem[S['SY_NT']:S['SY_NT'] + 16])
    check('bass -> synth paste', bs == sy and m3.var('P_DIV', 48) == 4, (bs, sy))
    m3.mem[S['SY_NT'] + 3] = 40
    key(m3, 'C', cbm=True)
    key(m3, 'W')                                  # bass
    key(m3, 'V', cbm=True)
    check('synth -> bass paste, lengths 1', m3.var('BS_NT', 3) == 40
          and all(m3.var('BS_LN', i) == 1 for i in range(16)))
    key(m3, 'W')                                  # pad: refused
    key(m3, 'V', cbm=True)
    check('synth -> pad refused', 'other' in m3.screen_line(24) or 'track' in m3.screen_line(24),
          m3.screen_line(24))


def vis_png(m, path, scale=2):
    """The VIS screen as the VIC shows it in ECM (char pixel 1 = colour RAM, 0 = $d021 + code >> 6)."""
    from PIL import Image
    PAL = [(0, 0, 0), (255, 255, 255), (129, 51, 56), (117, 206, 200), (142, 60, 151), (86, 172, 77),
           (46, 44, 155), (237, 241, 113), (142, 80, 41), (85, 56, 0), (196, 108, 113), (74, 74, 74),
           (123, 123, 123), (169, 255, 159), (112, 109, 235), (178, 178, 178)]
    img = Image.new('RGB', (384, 264), PAL[m.vic[0x20] & 15])
    px = img.load()
    for i in range(1000):
        code = m.mem[0x400 + i]
        fg = PAL[m.mem[0xd800 + i] & 15]
        bg = PAL[m.vic[0x21 + (code >> 6)] & 15]
        for y in range(8):
            b = m.mem[0x800 + 8 * (code & 63) + y]
            for x in range(8):
                px[32 + (i % 40) * 8 + x, 32 + (i // 40) * 8 + y] = fg if b & (0x80 >> x) else bg
    img.resize((384 * scale, 264 * scale), Image.NEAREST).save(path)


def t_vis():
    m = boot(lambda m: m.mem.__setitem__(m.syms['P_DIV'] + 16, 1))     # pad /1: chords at steps 0 and 8
    S = m.syms
    key(m, 'F7', shift=True)
    m.frames(3)
    check('f8: VIS page, ECM on, chars at $0800', m.var('page') == 3 and m.var('vis_on') == 1
          and m.vic[0x11] & 0x40 and m.vic[0x18] == 0x12, (m.var('page'), hex(m.vic[0x11]), hex(m.vic[0x18])))
    cells = [m.mem[0x400 + i] for i in range(1000)]
    regs = {c >> 6 for c in cells if c != S['VIS_EMPTY']}
    check('outlines on screen, 4 registers, no text', sum(c != S['VIS_EMPTY'] for c in cells) > 200
          and regs == {0, 1, 2, 3} and all(m.mem[0xd800 + i] & 15 == 0 for i in range(1000)))
    check('all dark while stopped', all(m.vic[0x21 + k] == 0 for k in range(4)))
    key(m, 'F1')
    lit = {k: 0 for k in range(4)}
    shot = False
    for _ in range(150):
        m.frames(1)
        on = [m.vic[0x21 + k] for k in range(4)]
        for k in range(4):
            if on[k]:
                lit[k] += 1
        if not shot and sum(1 for v in on if v) >= 3:
            vis_png(m, 'mockup/vis_c64.png')
            shot = True
    check('each outline flashes', all(v != 0 for v in lit.values()), lit)
    check('screenshot taken', shot)
    key(m, 'Z')                                   # mute amen
    m.frames(3)
    m.vic_log.clear()
    m.frames(100)
    check('muted amen: square stays dark', all(v == 0 for t, r, v in m.vic_log if r == 0x21))
    key(m, 'Z')
    key(m, 'N1')
    check('scene keys work on VIS', m.var('q_scene') == 0 or m.var('cur_scene') == 0)
    key(m, 'S', shift=True)
    check('no disk dialog on VIS', m.var('dk_pend') == 0)
    key(m, 'F1')
    m.frames(3)
    check('stopped: dark again', all(m.vic[0x21 + k] == 0 for k in range(4)))
    key(m, 'F3')
    m.frames(30)
    check('back to SEQ: text mode', m.var('page') == 0 and not m.vic[0x11] & 0x40 and m.vic[0x18] == 0x15
          and m.screen_line(0).startswith('sidgroove3 seq') and m.screen_line(3).startswith('am/1'),
          m.screen_line(0))


def t_afilt():
    m = boot()
    key(m, 'F5')
    m.frames(10)
    sc = m.screen()
    check('418: afilt shows --', 'afilt  --' in sc, sc[sc.find('afilt'):sc.find('afilt') + 10])
    setpar(m, 'SMODE', 1)
    m.mem[m.syms['par_shown'] + m.syms['P_AFILT']] = 0xff
    m.mem[m.syms['par_dirty']] = 1
    m.frames(10)
    sc = m.screen()
    check('pwm: afilt off/on', 'afilt off' in sc, sc[sc.find('afilt'):sc.find('afilt') + 10])


def t_hats():
    m = boot(lambda m: m.mem.__setitem__(slice(m.syms['SY_NT'], m.syms['SY_NT'] + 16), bytes([0xff] * 16)))
    S = m.syms
    key(m, 'COL')
    check('hat on amen refused', 'bass and synth' in m.screen_line(24), m.screen_line(24))
    key(m, 'S')
    key(m, 'S')                                   # bass, step 1
    key(m, 'D')                                   # step 2 (empty)
    key(m, 'COL')
    check(': = short hat on bass', m.var('BS_NT', 1) == 0x80 and m.screen_line(5)[10:12] == 'h1',
          m.screen_line(5))
    key(m, 'EQU')
    check('= long hat', m.var('BS_NT', 1) == 0x82 and 'h3' in m.screen_line(8), m.screen_line(8))
    key(m, 'CRH')
    check('+ on a long hat stays long', m.var('BS_NT', 1) == 0x82)
    key(m, 'CRV', frames=1)
    check('- : mid hat', m.var('BS_NT', 1) == 0x81 and m.screen_line(5)[10:12] == 'h2', m.screen_line(5))
    key(m, 'S')                                   # synth step 2: hat, with echo
    key(m, 'SEM')
    check('; on synth', m.var('SY_NT', 1) == 0x81)
    m.sid_log.clear()
    key(m, 'F1')
    m.frames(60)
    key(m, 'F1')
    v1 = [(c, v) for c, r, v in m.sid_log if r == 4]
    v2 = [v for c, r, v in m.sid_log if r == 11]
    check('bass: noise + gate for the hat, notes keep their wave', 0x81 in [v for c, v in v1]
          and 0x21 in [v for c, v in v1], sorted({v for c, v in v1}))
    check('synth hat + its echoes (noise gated 3+ times)', v2.count(0x81) >= 3, v2.count(0x81))
    rel = [v for c, r, v in m.sid_log if r == 6]
    check('bass hat release = mid (4), level from BLVL', (6 << 4) | 4 in rel, rel[:10])
    # routing: at the hat the bass leaves the filter
    hat_c = next(c for c, v in v1 if v == 0x81)
    route = [v for c, r, v in m.sid_log if r == 0x17 and c >= hat_c - 50][:1]
    check('hat skips the filter', route and route[0] & 1 == 0, route)
    # gate is one tick: noise gate off soon after
    off = next((c for c, v in v1 if v == 0x80 and c > hat_c), None)
    check('hat gate 1 tick', off is not None and (off - hat_c) < STEP / 6 * 1.2, off and off - hat_c)


def t_vis_colours():
    def setup(m):
        S = m.syms
        m.mem[S['P_DIV'] + 16] = 1
        m.mem[S['BS_FX'] + 0] = 1                 # bass step 1 accented
        m.mem[S['SY_NT'] + 11] = 0x80             # synth hat on step 12
    m = boot(setup)
    S = m.syms
    key(m, 'F7', shift=True)
    key(m, 'F1')
    seen = {k: set() for k in range(4)}
    for _ in range(200):
        m.frames(1)
        for k in range(4):
            seen[k].add(m.vic[0x21 + k])
    check('amen: blue, kick light blue', {6, 14} <= seen[0], seen[0])
    check('pad: purple', 4 in seen[1], seen[1])
    check('bass: red, accent light red', {2, 10} <= seen[2], seen[2])
    check('synth: green, echo light green, hat yellow', {5, 13, 7} <= seen[3], seen[3])
    m.keys.add(K['E'])
    crush = set()
    for _ in range(60):
        m.frames(1)
        crush.add(m.vic[0x21])
    m.keys.discard(K['E'])
    check('crush: drums cyan', 3 in crush and not crush & {6, 14}, crush)
    key(m, 'F1')


TESTS = [t_screen, t_timing, t_edit, t_params, t_patterns_scenes, t_chain_div, t_cutoff, t_fields, t_length, t_vis, t_afilt, t_hats, t_vis_colours, t_prob_ratchet, t_fx_joy, t_disk, t_midi,
         t_stop, t_sound, t_cpu]

if __name__ == '__main__':
    sel = sys.argv[1:]
    for t in TESTS:
        if not sel or t.__name__[2:] in sel:
            print('--', t.__name__)
            t()
    print('ALL OK' if not fails else 'FAILURES: %d' % fails)
    sys.exit(1 if fails else 0)
