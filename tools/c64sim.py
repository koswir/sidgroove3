"""Mini-C64 do testow: laduje .prg, emuluje GETIN i IRQ KERNAL-a,
loguje zapisy do SID ramka po ramce i czyta ekran."""
from collections import deque
from emu6502 import CPU, I

GETIN = 0xffe4
IRQ_END = 0xea31


def scr2asc(c):
    rev = c & 0x80
    c &= 0x7f
    if 1 <= c <= 26:
        ch = chr(c + 0x40)
    elif 0x20 <= c <= 0x3f:
        ch = chr(c)
    elif c == 0:
        ch = '@'
    else:
        ch = {0x51: 'O', 0x57: 'o', 0x1e: '^'}.get(c, '?')
    return '[' + ch + ']' if rev else ch


class C64:
    def __init__(self, prg, syms):
        self.mem = bytearray(65536)
        load = prg[0] | (prg[1] << 8)
        self.mem[load:load + len(prg) - 2] = prg[2:]
        self.syms = syms
        self.keys = deque()
        self.frame = 0
        self.sid_log = []           # (ramka, rejestr, wartosc)
        self.sid = [0] * 32
        self.cpu = CPU(self.mem, on_write=self._wr, on_read=self._rd)
        self.cpu.pc = syms['start']
        self.steps = 0

    def _rd(self, a):
        if a in (0xd019, 0xdc0d, 0xdd0d):
            return 0
        return None

    def _wr(self, a, v):
        if 0xd400 <= a <= 0xd41f:
            self.sid[a - 0xd400] = v
            self.sid_log.append((self.frame, a - 0xd400, v))

    def _rts(self):
        c = self.cpu
        lo = c.pull()
        c.pc = ((c.pull() << 8) | lo) + 1

    def run_main_until_getin(self, limit=200000):
        n = 0
        while self.cpu.pc != GETIN:
            self.cpu.step()
            n += 1
            if n > limit:
                raise RuntimeError("petla glowna nie dochodzi do GETIN (pc=$%04x)" % self.cpu.pc)
        self.steps = n
        # obsluga GETIN
        self.cpu.a = self.keys.popleft() if self.keys else 0
        self.cpu.setnz(self.cpu.a)
        self._rts()

    def irq(self, limit=100000):
        c = self.cpu
        if c.p & I:
            raise RuntimeError("IRQ zablokowane (I=1) w petli glownej")
        ret = c.pc
        c.push(ret >> 8)
        c.push(ret)
        c.push(c.p)
        c.p |= I
        c.push(c.a); c.push(c.x); c.push(c.y)
        c.pc = self.mem[0x314] | (self.mem[0x315] << 8)
        n = 0
        while c.pc != IRQ_END:
            c.step()
            n += 1
            if n > limit:
                raise RuntimeError("IRQ sie nie konczy")
        c.y = c.pull(); c.x = c.pull(); c.a = c.pull()
        c.p = c.pull()
        lo = c.pull()
        c.pc = (c.pull() << 8) | lo
        return n

    def run_frames(self, n):
        worst = 0
        for _ in range(n):
            self.run_main_until_getin()
            worst = max(worst, self.irq())
            self.frame += 1
        return worst

    def screen(self, rows=range(25)):
        out = []
        for r in rows:
            out.append(''.join(scr2asc(self.mem[0x400 + r * 40 + c]) for c in range(40)).rstrip())
        return '\n'.join(out)

    def var(self, name, off=0):
        return self.mem[self.syms[name] + off]
