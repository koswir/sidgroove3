"""Model C64 (PAL) dla sidgroove2: CPU z cyklami, CIA1 (IRQ + klawiatura),
CIA2 (NMI, zbocze), kradziez cykli przez badline VIC, log zapisow SID z czasem."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from asm6502 import assemble  # noqa: E402
from emu6502 import CPU, I  # noqa: E402

ROOT = os.path.dirname(HERE)
CYC_LINE = 63
LINES = 312
CYC_FRAME = CYC_LINE * LINES       # 19656
PAL_HZ = 985248


class CIA:
    def __init__(self):
        self.latch = 0xffff
        self.counter = 0xffff
        self.running = False
        self.mask = 0
        self.flags = 0

    def write(self, reg, v):
        if reg == 4:
            self.latch = (self.latch & 0xff00) | v
        elif reg == 5:
            self.latch = (self.latch & 0xff) | (v << 8)
            if not self.running:
                self.counter = self.latch
        elif reg == 0xd:
            if v & 0x80:
                self.mask |= v & 0x1f
            else:
                self.mask &= ~v & 0x1f
        elif reg == 0xe:
            self.running = bool(v & 1)
            if v & 0x10:
                self.counter = self.latch

    def read_icr(self):
        v = self.flags | (0x80 if self.flags & self.mask else 0)
        self.flags = 0
        return v

    def clock(self, n):
        """n cykli; zwraca liczbe niedomiarow."""
        if not self.running:
            return 0
        under = 0
        c = self.counter - n
        while c < 0:
            under += 1
            c += self.latch + 1
        self.counter = c
        if under:
            self.flags |= 1
        return under

    def line(self):
        return bool(self.flags & self.mask & 0x1f)


class C64:
    def __init__(self, asm='sidgroove2.asm', patch=None):
        src = open(os.path.join(ROOT, asm)).read()
        if patch:
            src = patch(src)
        mem, self.syms = assemble(src, ROOT)
        self.mem = bytearray(65536)
        for a, v in mem.items():
            self.mem[a] = v
        self.cia1, self.cia2 = CIA(), CIA()
        self.keys = set()
        self.kb_row = 0xff
        self.sid = [0] * 32
        self.sid_log = []          # (cykl, rejestr, wartosc)
        self.cpu = CPU(self.mem, self.on_write, self.on_read)
        self.cpu.pc = self.syms['start']
        self.cpu.p |= I
        self.nmi_prev = False
        self.ctx = []              # stos przerwan: 'irq' / 'nmi'
        self.cyc = {'main': 0, 'irq': 0, 'nmi': 0, 'vic': 0}
        self.n_nmi = self.n_irq = 0
        self.max_irq = 0
        self.nmi_durs = []
        self.irq_start = 0
        self.nmi_late = 0          # NMI zgubione (zbocze przy aktywnej linii)
        self.badlines = True
        self.nmi_durs = []
        self.nmi_start = 0
        self.watch = set()
        self.watch_log = []
        self.joy = 0               # port 2: bit0 up, 1 down, 2 left, 3 right, 4 fire
        self.midi_out = []         # (cycle, address, byte) written to an ACIA data register
        self.vic = [0] * 64            # VIC-II registers as written
        self.vic[0x11], self.vic[0x18] = 0x1b, 0x15
        self.vic_log = []
        self.disk = {}             # emulated drive: name -> bytes (with load address)
        self.kernal_calls = []
        self.mem[1] = 0x37

    # --- I/O ---
    def on_read(self, a):
        if 0xdc00 <= a <= 0xdcff:
            r = a & 0xf
            rows = self.kb_row & ~self.joy & 0xff
            if r == 0:
                return rows
            if r == 1:
                v = 0xff
                for k in self.keys:
                    row, col = k >> 3, k & 7
                    if not (rows >> row) & 1:
                        v &= ~(1 << col)
                return v & 0xff
            if r == 0xd:
                return self.cia1.read_icr()
            return 0
        if 0xdd00 <= a <= 0xddff:
            if a & 0xf == 0xd:
                self.nmi_prev = False      # linia NMI wraca w stan nieaktywny
                return self.cia2.read_icr()
            return 0
        if 0xde00 <= a <= 0xdeff:
            return 0x02                    # ACIA: transmitter empty
        if 0xd400 <= a <= 0xd7ff:
            return 0
        if 0xd000 <= a <= 0xd3ff:
            if a & 0x3f == 0x12:
                return (self.now() // CYC_LINE) % LINES & 0xff
            return self.vic[a & 0x3f]
        return None

    def on_write(self, a, v):
        if a in self.watch:
            self.watch_log.append((self.cpu.cycles, a, v))
        if 0xdc00 <= a <= 0xdcff:
            r = a & 0xf
            if r == 0:
                self.kb_row = v
            else:
                self.cia1.write(r, v)
        elif 0xdd00 <= a <= 0xddff:
            self.cia2.write(a & 0xf, v)
        elif 0xde00 <= a <= 0xdeff:
            if a & 0xff in (0x01, 0x05, 0x09):
                self.midi_out.append((self.cpu.cycles, a, v))
        elif 0xd000 <= a <= 0xd3ff:
            self.vic[a & 0x3f] = v
            self.vic_log.append((self.now(), a & 0x3f, v))
        elif 0xd400 <= a <= 0xd7ff:
            r = a & 0x1f
            self.sid[r] = v
            self.sid_log.append((self.now(), r, v))

    def now(self):
        return self.cpu.cycles

    def var(self, name, off=0):
        return self.mem[self.syms[name] + off]

    # --- wykonanie ---
    def _advance(self, n):
        self.cia1.clock(n)
        self.cia2.clock(n)

    def run(self, cycles, until=None):
        cpu = self.cpu
        end = cpu.cycles + cycles
        while cpu.cycles < end:
            if until and until(self):
                return True
            # NMI: zbocze linii CIA2
            line = self.cia2.line()
            if line and not self.nmi_prev:
                self.nmi_prev = True
                self._enter('nmi', 0xfffa)
                continue
            self.nmi_prev = line
            if self.cia1.line() and not cpu.p & I:
                if self.mem[1] & 2:            # KERNAL mapped: its own IRQ (just ack)
                    self.cia1.read_icr()
                    self.n_kirq = getattr(self, 'n_kirq', 0) + 1
                else:
                    self._enter('irq', 0xfffe)
                    continue
            if self.mem[1] & 2 and cpu.pc in (0xffba, 0xffbd, 0xffd5, 0xffd8):
                self._kernal(cpu.pc)
                continue
            t0 = cpu.cycles
            op = self.mem[cpu.pc]
            cpu.step()
            d = cpu.cycles - t0
            kind = self.ctx[-1] if self.ctx else 'main'
            self.cyc[kind] += d
            # kradziez cykli: linie 48..247, co 8, 40 cykli
            if self.badlines:
                f0 = t0 % CYC_FRAME
                l0, l1 = f0 // CYC_LINE, (f0 + d) // CYC_LINE
                if l1 != l0 and 48 <= l1 <= 247 and (l1 & 7) == 3:
                    cpu.cycles += 40
                    self.cyc['vic'] += 40
                    d += 40
            self._advance(d)
            if op == 0x40 and self.ctx:           # RTI
                k = self.ctx.pop()
                if k == 'nmi':
                    self.nmi_durs.append(cpu.cycles - self.nmi_start)
                if k == 'irq':
                    self.max_irq = max(self.max_irq, cpu.cycles - self.irq_start)
        return False

    def _kernal(self, pc):
        cpu, m = self.cpu, self.mem
        if pc == 0xffbd:       # SETNAM A=len, X/Y=address
            a = cpu.x | cpu.y << 8
            self.k_name = bytes(m[a:a + cpu.a]).decode('latin-1')
        elif pc == 0xffba:     # SETLFS
            self.k_lfs = (cpu.a, cpu.x, cpu.y)
        elif pc == 0xffd8:     # SAVE A = zp pointer to start, X/Y = end
            st = m[cpu.a] | m[cpu.a + 1] << 8
            end = cpu.x | cpu.y << 8
            name = self.k_name[3:] if self.k_name.startswith('@0:') else self.k_name
            self.disk[name] = bytes([st & 255, st >> 8]) + bytes(m[st:end])
            cpu.p &= ~1
            m[0x90] = 0
        elif pc == 0xffd5:     # LOAD (secondary address 0: to X/Y)
            d = self.disk.get(self.k_name)
            if d is None:
                cpu.p |= 1
                cpu.a = 4
            else:
                st = cpu.x | cpu.y << 8
                m[st:st + len(d) - 2] = d[2:]
                cpu.p &= ~1
                m[0x90] = 0x40
        self.kernal_calls.append((pc, getattr(self, 'k_name', ''), self.mem[1]))
        lo, hi = m[0x100 + ((cpu.sp + 1) & 255)], m[0x100 + ((cpu.sp + 2) & 255)]
        cpu.sp = (cpu.sp + 2) & 255
        cpu.pc = ((lo | hi << 8) + 1) & 0xffff
        cpu.cycles += 20
        self._advance(20)

    def _enter(self, kind, vec):
        t0 = self.cpu.cycles
        self.cpu.interrupt(vec)
        self._advance(self.cpu.cycles - t0)
        self.cyc[kind] += 7
        self.ctx.append(kind)
        if kind == 'nmi':
            self.n_nmi += 1
            self.nmi_start = t0
        else:
            self.n_irq += 1
            self.irq_start = t0

    def frames(self, n):
        self.run(n * CYC_FRAME)

    def press(self, code, frames=3, shift=False):
        self.keys.add(code)
        if shift:
            self.keys.add(15)
        self.frames(frames)
        self.keys.discard(code)
        self.keys.discard(15)
        self.frames(2)

    def reset_stats(self):
        for k in self.cyc:
            self.cyc[k] = 0
        self.n_nmi = self.n_irq = 0
        self.max_irq = 0
        self.nmi_durs = []

    # --- ekran ---
    def screen_line(self, row):
        out = ''
        for c in self.mem[0x400 + row * 40:0x400 + row * 40 + 40]:
            c &= 0x7f
            if 1 <= c <= 26:
                out += chr(c + 96)
            elif 0x20 <= c <= 0x3f:
                out += chr(c)
            elif c == 0:
                out += '@'
            else:
                out += '?'
        return out

    def screen(self):
        return '\n'.join(self.screen_line(r) for r in range(25))
