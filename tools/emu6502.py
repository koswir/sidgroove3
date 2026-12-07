"""Prosty emulator CPU 6502 (legalne opkody) do testowania sidgroove."""
from asm6502 import OPS

DECODE = {}
for _mn, _modes in OPS.items():
    for _mode, _op in _modes.items():
        DECODE[_op] = (_mn, _mode)

C, Z, I, D, B, U, V, N = 1, 2, 4, 8, 16, 32, 64, 128

# cykle: tryby odczytu / zapisu / RMW
_RD = {'imm': 2, 'zp': 3, 'zpx': 4, 'zpy': 4, 'abs': 4, 'absx': 4, 'absy': 4, 'indx': 6, 'indy': 5}
_WR = {'zp': 3, 'zpx': 4, 'zpy': 4, 'abs': 4, 'absx': 5, 'absy': 5, 'indx': 6, 'indy': 6}
_RMW = {'acc': 2, 'zp': 5, 'zpx': 6, 'abs': 6, 'absx': 7}
_FIXED = {'jsr': 6, 'rts': 6, 'rti': 6, 'pha': 3, 'php': 3, 'pla': 4, 'plp': 4, 'brk': 7}


class CPU:
    def __init__(self, mem, on_write=None, on_read=None):
        self.m = mem
        self.a = self.x = self.y = 0
        self.sp = 0xfd
        self.p = U | I
        self.pc = 0
        self.on_write = on_write
        self.on_read = on_read
        self.cycles = 0

    # --- pamiec ---
    def rd(self, a):
        a &= 0xffff
        if self.on_read:
            v = self.on_read(a)
            if v is not None:
                return v
        return self.m[a]

    def wr(self, a, v):
        a &= 0xffff
        v &= 0xff
        self.m[a] = v
        if self.on_write:
            self.on_write(a, v)

    def rdw(self, a):
        return self.rd(a) | (self.rd(a + 1) << 8)

    def push(self, v):
        self.m[0x100 + self.sp] = v & 0xff
        self.sp = (self.sp - 1) & 0xff

    def pull(self):
        self.sp = (self.sp + 1) & 0xff
        return self.m[0x100 + self.sp]

    def setnz(self, v):
        v &= 0xff
        self.p = (self.p & ~(N | Z)) | (v & N) | (0 if v else Z)
        return v

    def flag(self, f, on):
        self.p = (self.p | f) if on else (self.p & ~f)

    # --- adresowanie ---
    def addr(self, mode):
        pc = self.pc
        if mode in ('imm', 'rel'):
            self.pc += 1
            return pc
        if mode == 'zp':
            self.pc += 1
            return self.rd(pc)
        if mode == 'zpx':
            self.pc += 1
            return (self.rd(pc) + self.x) & 0xff
        if mode == 'zpy':
            self.pc += 1
            return (self.rd(pc) + self.y) & 0xff
        if mode == 'abs':
            self.pc += 2
            return self.rdw(pc)
        if mode == 'absx':
            self.pc += 2
            return (self.rdw(pc) + self.x) & 0xffff
        if mode == 'absy':
            self.pc += 2
            return (self.rdw(pc) + self.y) & 0xffff
        if mode == 'ind':
            self.pc += 2
            p = self.rdw(pc)
            return self.rd(p) | (self.rd((p & 0xff00) | ((p + 1) & 0xff)) << 8)
        if mode == 'indx':
            self.pc += 1
            z = (self.rd(pc) + self.x) & 0xff
            return self.rd(z) | (self.rd((z + 1) & 0xff) << 8)
        if mode == 'indy':
            self.pc += 1
            z = self.rd(pc)
            return ((self.rd(z) | (self.rd((z + 1) & 0xff) << 8)) + self.y) & 0xffff
        raise ValueError(mode)

    def adc(self, v):
        r = self.a + v + (self.p & C)
        self.flag(V, (~(self.a ^ v) & (self.a ^ r) & 0x80) != 0)
        self.flag(C, r > 0xff)
        self.a = self.setnz(r)

    def cmp(self, reg, v):
        r = reg - v
        self.flag(C, r >= 0)
        self.setnz(r)

    def step(self):
        op = self.rd(self.pc)
        if op not in DECODE:
            raise RuntimeError("nielegalny opkod $%02x pod $%04x" % (op, self.pc))
        mn, mode = DECODE[op]
        self.pc = (self.pc + 1) & 0xffff
        if mode in ('imp', 'acc'):
            ea = None
        else:
            ea = self.addr(mode)
        # liczenie cykli
        if mn in _FIXED: cyc = _FIXED[mn]
        elif mn == 'jmp': cyc = 3 if mode == 'abs' else 5
        elif mode == 'rel': cyc = 2
        elif mode == 'imp': cyc = 2
        elif mn in ('sta', 'stx', 'sty'): cyc = _WR[mode]
        elif mn in ('asl', 'lsr', 'rol', 'ror', 'inc', 'dec'): cyc = _RMW[mode]
        else:
            cyc = _RD[mode]
            if mode in ('absx', 'absy', 'indy'):
                base = (ea - (self.x if mode == 'absx' else self.y)) & 0xffff
                if (base ^ ea) & 0xff00: cyc += 1
        self.cycles += cyc
        g = self.rd
        if mn == 'lda': self.a = self.setnz(g(ea))
        elif mn == 'ldx': self.x = self.setnz(g(ea))
        elif mn == 'ldy': self.y = self.setnz(g(ea))
        elif mn == 'sta': self.wr(ea, self.a)
        elif mn == 'stx': self.wr(ea, self.x)
        elif mn == 'sty': self.wr(ea, self.y)
        elif mn == 'adc': self.adc(g(ea))
        elif mn == 'sbc': self.adc(g(ea) ^ 0xff)
        elif mn == 'and': self.a = self.setnz(self.a & g(ea))
        elif mn == 'ora': self.a = self.setnz(self.a | g(ea))
        elif mn == 'eor': self.a = self.setnz(self.a ^ g(ea))
        elif mn == 'cmp': self.cmp(self.a, g(ea))
        elif mn == 'cpx': self.cmp(self.x, g(ea))
        elif mn == 'cpy': self.cmp(self.y, g(ea))
        elif mn == 'bit':
            v = g(ea)
            self.flag(Z, (self.a & v) == 0)
            self.flag(N, v & N)
            self.flag(V, v & V)
        elif mn in ('asl', 'lsr', 'rol', 'ror'):
            v = self.a if ea is None else g(ea)
            c = self.p & C
            if mn == 'asl': self.flag(C, v & 0x80); v = (v << 1) & 0xff
            elif mn == 'lsr': self.flag(C, v & 1); v >>= 1
            elif mn == 'rol': self.flag(C, v & 0x80); v = ((v << 1) | c) & 0xff
            else: self.flag(C, v & 1); v = (v >> 1) | (0x80 if c else 0)
            self.setnz(v)
            if ea is None: self.a = v
            else: self.wr(ea, v)
        elif mn == 'inc': self.wr(ea, self.setnz(g(ea) + 1))
        elif mn == 'dec': self.wr(ea, self.setnz(g(ea) - 1))
        elif mn == 'inx': self.x = self.setnz(self.x + 1)
        elif mn == 'iny': self.y = self.setnz(self.y + 1)
        elif mn == 'dex': self.x = self.setnz(self.x - 1)
        elif mn == 'dey': self.y = self.setnz(self.y - 1)
        elif mn == 'tax': self.x = self.setnz(self.a)
        elif mn == 'tay': self.y = self.setnz(self.a)
        elif mn == 'txa': self.a = self.setnz(self.x)
        elif mn == 'tya': self.a = self.setnz(self.y)
        elif mn == 'tsx': self.x = self.setnz(self.sp)
        elif mn == 'txs': self.sp = self.x
        elif mn == 'pha': self.push(self.a)
        elif mn == 'php': self.push(self.p | B | U)
        elif mn == 'pla': self.a = self.setnz(self.pull())
        elif mn == 'plp': self.p = (self.pull() & ~B) | U
        elif mn == 'clc': self.flag(C, 0)
        elif mn == 'sec': self.flag(C, 1)
        elif mn == 'cli': self.flag(I, 0)
        elif mn == 'sei': self.flag(I, 1)
        elif mn == 'cld': self.flag(D, 0)
        elif mn == 'sed': self.flag(D, 1)
        elif mn == 'clv': self.flag(V, 0)
        elif mn == 'nop': pass
        elif mn == 'jmp': self.pc = ea
        elif mn == 'jsr':
            ret = (self.pc - 1) & 0xffff
            self.push(ret >> 8)
            self.push(ret)
            self.pc = ea
        elif mn == 'rts':
            lo = self.pull()
            self.pc = ((self.pull() << 8) | lo) + 1 & 0xffff
        elif mn == 'rti':
            self.p = (self.pull() & ~B) | U
            lo = self.pull()
            self.pc = (self.pull() << 8) | lo
        elif mode == 'rel':
            cond = {'bcc': not self.p & C, 'bcs': self.p & C, 'beq': self.p & Z,
                    'bne': not self.p & Z, 'bmi': self.p & N, 'bpl': not self.p & N,
                    'bvc': not self.p & V, 'bvs': self.p & V}[mn]
            off = g(ea)
            if cond:
                old = self.pc
                self.pc = (self.pc + (off - 256 if off & 0x80 else off)) & 0xffff
                self.cycles += 1 + (1 if (old ^ self.pc) & 0xff00 else 0)
        elif mn == 'brk':
            raise RuntimeError("BRK pod $%04x" % ((self.pc - 1) & 0xffff))
        else:
            raise RuntimeError("niezaimplementowane: " + mn)

    def interrupt(self, vec):
        """IRQ/NMI: odklada PC i P, skacze przez wektor (7 cykli)."""
        self.push(self.pc >> 8)
        self.push(self.pc)
        self.push((self.p & ~B) | U)
        self.flag(I, 1)
        self.pc = self.rdw(vec)
        self.cycles += 7
