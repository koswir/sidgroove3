#!/usr/bin/env python3
"""Minimalny dwuprzebiegowy asembler 6502 dla podzbioru skladni ACME
uzywanego w sidgroove.asm (etykiety, stale, !byte/!word/!scr/!fill, * =).
Uzycie: asm6502.py plik.asm wyjscie.prg [plik.sym]
"""
import os
import re
import sys

OPS = {
    'adc': dict(imm=0x69, zp=0x65, zpx=0x75, abs=0x6d, absx=0x7d, absy=0x79, indx=0x61, indy=0x71),
    'and': dict(imm=0x29, zp=0x25, zpx=0x35, abs=0x2d, absx=0x3d, absy=0x39, indx=0x21, indy=0x31),
    'asl': dict(acc=0x0a, zp=0x06, zpx=0x16, abs=0x0e, absx=0x1e),
    'bcc': dict(rel=0x90), 'bcs': dict(rel=0xb0), 'beq': dict(rel=0xf0), 'bmi': dict(rel=0x30),
    'bne': dict(rel=0xd0), 'bpl': dict(rel=0x10), 'bvc': dict(rel=0x50), 'bvs': dict(rel=0x70),
    'bit': dict(zp=0x24, abs=0x2c),
    'brk': dict(imp=0x00), 'clc': dict(imp=0x18), 'cld': dict(imp=0xd8), 'cli': dict(imp=0x58),
    'clv': dict(imp=0xb8),
    'cmp': dict(imm=0xc9, zp=0xc5, zpx=0xd5, abs=0xcd, absx=0xdd, absy=0xd9, indx=0xc1, indy=0xd1),
    'cpx': dict(imm=0xe0, zp=0xe4, abs=0xec),
    'cpy': dict(imm=0xc0, zp=0xc4, abs=0xcc),
    'dec': dict(zp=0xc6, zpx=0xd6, abs=0xce, absx=0xde),
    'dex': dict(imp=0xca), 'dey': dict(imp=0x88),
    'eor': dict(imm=0x49, zp=0x45, zpx=0x55, abs=0x4d, absx=0x5d, absy=0x59, indx=0x41, indy=0x51),
    'inc': dict(zp=0xe6, zpx=0xf6, abs=0xee, absx=0xfe),
    'inx': dict(imp=0xe8), 'iny': dict(imp=0xc8),
    'jmp': dict(abs=0x4c, ind=0x6c), 'jsr': dict(abs=0x20),
    'lda': dict(imm=0xa9, zp=0xa5, zpx=0xb5, abs=0xad, absx=0xbd, absy=0xb9, indx=0xa1, indy=0xb1),
    'ldx': dict(imm=0xa2, zp=0xa6, zpy=0xb6, abs=0xae, absy=0xbe),
    'ldy': dict(imm=0xa0, zp=0xa4, zpx=0xb4, abs=0xac, absx=0xbc),
    'lsr': dict(acc=0x4a, zp=0x46, zpx=0x56, abs=0x4e, absx=0x5e),
    'nop': dict(imp=0xea),
    'ora': dict(imm=0x09, zp=0x05, zpx=0x15, abs=0x0d, absx=0x1d, absy=0x19, indx=0x01, indy=0x11),
    'pha': dict(imp=0x48), 'php': dict(imp=0x08), 'pla': dict(imp=0x68), 'plp': dict(imp=0x28),
    'rol': dict(acc=0x2a, zp=0x26, zpx=0x36, abs=0x2e, absx=0x3e),
    'ror': dict(acc=0x6a, zp=0x66, zpx=0x76, abs=0x6e, absx=0x7e),
    'rti': dict(imp=0x40), 'rts': dict(imp=0x60),
    'sbc': dict(imm=0xe9, zp=0xe5, zpx=0xf5, abs=0xed, absx=0xfd, absy=0xf9, indx=0xe1, indy=0xf1),
    'sec': dict(imp=0x38), 'sed': dict(imp=0xf8), 'sei': dict(imp=0x78),
    'sta': dict(zp=0x85, zpx=0x95, abs=0x8d, absx=0x9d, absy=0x99, indx=0x81, indy=0x91),
    'stx': dict(zp=0x86, zpy=0x96, abs=0x8e),
    'sty': dict(zp=0x84, zpx=0x94, abs=0x8c),
    'tax': dict(imp=0xaa), 'tay': dict(imp=0xa8), 'tsx': dict(imp=0xba), 'txa': dict(imp=0x8a),
    'txs': dict(imp=0x9a), 'tya': dict(imp=0x98),
}
SIZE = dict(imp=1, acc=1, imm=2, zp=2, zpx=2, zpy=2, abs=3, absx=3, absy=3, ind=3, indx=2, indy=2, rel=2)


class AsmError(Exception):
    pass


class Undefined(Exception):
    pass


TOK = re.compile(r"\s*(\$[0-9a-fA-F]+|%[01]+|\d+|[A-Za-z_][A-Za-z0-9_]*|.)")


def tokenize(s):
    out, pos = [], 0
    s = s.rstrip()
    while pos < len(s):
        m = TOK.match(s, pos)
        if not m:
            break
        if m.group(1).strip():
            out.append(m.group(1))
        pos = m.end()
    return out


class Expr:
    def __init__(self, text, syms, pc):
        self.t = tokenize(text)
        self.i = 0
        self.syms = syms
        self.pc = pc

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else None

    def take(self):
        v = self.peek()
        self.i += 1
        return v

    def parse(self):
        v = self.sum()
        if self.peek() is not None:
            raise AsmError("smieci w wyrazeniu: %r" % self.t[self.i:])
        return v

    def sum(self):
        v = self.prod()
        while self.peek() in ('+', '-', '|', '&'):
            op = self.take()
            r = self.prod()
            v = {'+': v + r, '-': v - r, '|': v | r, '&': v & r}[op]
        return v

    def prod(self):
        v = self.unary()
        while self.peek() in ('*', '/'):
            op = self.take()
            r = self.unary()
            v = v * r if op == '*' else v // r
        return v

    def unary(self):
        p = self.peek()
        if p == '<':
            self.take()
            return self.unary() & 0xff
        if p == '>':
            self.take()
            return (self.unary() >> 8) & 0xff
        if p == '-':
            self.take()
            return -self.unary()
        return self.atom()

    def atom(self):
        p = self.take()
        if p is None:
            raise AsmError("brak wartosci")
        if p == '(':
            v = self.sum()
            if self.take() != ')':
                raise AsmError("brak )")
            return v
        if p == '*':
            return self.pc
        if p.startswith('$'):
            return int(p[1:], 16)
        if p.startswith('%'):
            return int(p[1:], 2)
        if p.isdigit():
            return int(p)
        if p in self.syms:
            return self.syms[p]
        raise Undefined(p)


def scr_code(ch):
    """Konwersja jak ACME !scr."""
    c = ord(ch)
    if 0x61 <= c <= 0x7a:
        return c - 0x60
    if 0x40 <= c <= 0x5f:
        return c - 0x40 if c >= 0x5b or c == 0x40 else c  # A-Z -> $41-$5a
    return c


def split_args(s):
    out, cur, q, depth = [], '', False, 0
    for ch in s:
        if ch == '"':
            q = not q
        if ch == ',' and not q and depth == 0:
            out.append(cur.strip())
            cur = ''
            continue
        if not q:
            depth += ch == '('
            depth -= ch == ')'
        cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def strip_comment(line):
    q = False
    for i, ch in enumerate(line):
        if ch == '"':
            q = not q
        if ch == ';' and not q:
            return line[:i]
    return line


LABEL = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*):?(\s+(.*))?$')
CONST = re.compile(r'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$')


def expand(src, base_dir, depth=0):
    """Rozwija !source "plik" (sciezka wzgledem katalogu pliku)."""
    out = []
    for raw in src.split('\n'):
        m = re.match(r'^\s*!(?:source|src)\s+"([^"]+)"', strip_comment(raw))
        if m:
            if depth > 8:
                raise AsmError("za gleboko zagniezdzone !source")
            path = os.path.join(base_dir, m.group(1))
            out += expand(open(path).read(), os.path.dirname(path), depth + 1)
        else:
            out.append(raw)
    return out


class FarBranch(Exception):
    pass


INV = {'bcc': 'bcs', 'bcs': 'bcc', 'beq': 'bne', 'bne': 'beq', 'bmi': 'bpl', 'bpl': 'bmi',
       'bvc': 'bvs', 'bvs': 'bvc'}


def assemble(src, base_dir='.'):
    """Branches out of range become 'inverted branch +3 / jmp target' (automatically)."""
    longs = set()
    while True:
        try:
            return assemble1(src, base_dir, longs)
        except FarBranch as fb:
            longs.add(fb.args[0])


def assemble1(src, base_dir, longs):
    lines = expand(src, base_dir)
    syms = {}
    decided = {}  # nr linii -> tryb (pierwszy przebieg)
    for pas in (1, 2):
        pc = 0
        delta = 0          # !pseudopc: adres w pamieci = pc + delta
        mem = {}
        for ln, raw in enumerate(lines, 1):
            line = strip_comment(raw).rstrip()
            if not line.strip():
                continue
            try:
                def ev(e, need=(pas == 2)):
                    try:
                        return Expr(e, syms, pc).parse()
                    except Undefined as u:
                        if need:
                            raise AsmError("nieznany symbol: %s" % u)
                        return None
                if line.strip() == '}':
                    pc += delta
                    delta = 0
                    continue
                m = re.match(r'^\s*!pseudopc\s+(.+?)\s*\{\s*$', line)
                if m:
                    new = ev(m.group(1), True)
                    delta = pc - new
                    pc = new
                    continue
                m = re.match(r'^\s*\*\s*=\s*(.+)$', line)
                if m:
                    pc = ev(m.group(1), True)
                    continue
                m = CONST.match(line)
                if m and not line.strip().startswith('!'):
                    v = ev(m.group(2))
                    if v is not None:
                        syms[m.group(1)] = v
                    continue
                if not line[0].isspace():
                    m = LABEL.match(line)
                    if not m:
                        raise AsmError("zla etykieta")
                    name = m.group(1)
                    if pas == 1 and name in syms:
                        raise AsmError("etykieta zdefiniowana dwa razy: " + name)
                    syms[name] = pc
                    line = m.group(3) or ''
                stmt = line.strip()
                if not stmt:
                    continue

                def emit(b):
                    nonlocal pc
                    mem[pc + delta] = b & 0xff
                    pc += 1

                if stmt.startswith('!'):
                    parts = stmt.split(None, 1)
                    op, arg = parts[0].lower(), (parts[1] if len(parts) > 1 else '')
                    if op in ('!cpu', '!to'):
                        continue
                    if op == '!align':
                        a = split_args(arg)
                        andv, eqv = ev(a[0], True), (ev(a[1], True) if len(a) > 1 else 0)
                        while (pc & andv) != eqv:
                            emit(0)
                        continue
                    if op in ('!byte', '!by', '!08'):
                        for a in split_args(arg):
                            v = ev(a)
                            if v is not None and not -128 <= v <= 255:
                                raise AsmError("bajt poza zakresem: %s" % a)
                            emit(0 if v is None else v)
                        continue
                    if op in ('!word', '!wo', '!16'):
                        for a in split_args(arg):
                            v = ev(a) or 0
                            emit(v)
                            emit(v >> 8)
                        continue
                    if op == '!scr':
                        for a in split_args(arg):
                            if a.startswith('"'):
                                for ch in a[1:-1]:
                                    emit(scr_code(ch))
                            else:
                                emit(ev(a) or 0)
                        continue
                    if op in ('!fill', '!fi'):
                        a = split_args(arg)
                        n = ev(a[0], True)
                        if n < 0:
                            raise AsmError("!fill: ujemna dlugosc (kod nachodzi na stala pozycje)")
                        v = ev(a[1]) if len(a) > 1 else 0
                        for _ in range(n):
                            emit(v or 0)
                        continue
                    raise AsmError("nieznana dyrektywa " + op)

                parts = stmt.split(None, 1)
                mn = parts[0].lower()
                opnd = parts[1].strip() if len(parts) > 1 else ''
                if mn not in OPS:
                    raise AsmError("nieznana instrukcja " + mn)
                modes = OPS[mn]
                val = None
                lo = opnd.lower().replace(' ', '')
                if opnd == '' or lo == 'a':
                    mode = 'acc' if 'acc' in modes else 'imp'
                elif opnd.startswith('#'):
                    mode, val = 'imm', ev(opnd[1:])
                elif 'rel' in modes and ln in longs:
                    v = ev(opnd)
                    emit(OPS[INV[mn]]['rel'])
                    emit(3)
                    emit(0x4c)
                    emit(v or 0)
                    emit((v or 0) >> 8)
                    continue
                elif 'rel' in modes:
                    mode, val = 'rel', ev(opnd)
                elif re.match(r'^\(.*,x\)$', lo):
                    mode, val = 'indx', ev(opnd.strip()[1:opnd.lower().rfind(',')].strip())
                elif re.match(r'^\(.*\),y$', lo):
                    mode, val = 'indy', ev(opnd[1:opnd.rfind(')')])
                elif mn == 'jmp' and lo.startswith('(') and lo.endswith(')'):
                    mode, val = 'ind', ev(opnd[1:-1])
                else:
                    idx = ''
                    if lo.endswith(',x') or lo.endswith(',y'):
                        idx = lo[-1]
                        opnd = opnd[:opnd.rfind(',')]
                    val = ev(opnd)
                    key = (ln,)
                    if pas == 1:
                        small = val is not None and 0 <= val < 256
                        zpm = 'zp' + idx
                        mode = zpm if (small and zpm in modes) else 'abs' + idx
                        decided[key] = mode
                    else:
                        mode = decided[key]
                if mode not in modes:
                    raise AsmError("tryb %s niedozwolony dla %s" % (mode, mn))
                emit(modes[mode])
                size = SIZE[mode]
                if mode == 'rel':
                    if val is None:
                        emit(0)
                    else:
                        d = val - (pc + 1)
                        if pas == 2 and not -128 <= d <= 127:
                            raise FarBranch(ln)
                        emit(d)
                elif size == 2:
                    if pas == 2 and val is not None and not -128 <= val <= 255:
                        raise AsmError("wartosc poza bajtem: %r" % val)
                    emit(val or 0)
                elif size == 3:
                    v = val or 0
                    emit(v)
                    emit(v >> 8)
            except FarBranch:
                raise
            except AsmError as e:
                raise AsmError("linia %d: %s\n    %s" % (ln, e, raw))
    return mem, syms


def main():
    src = open(sys.argv[1]).read()
    mem, syms = assemble(src, os.path.dirname(os.path.abspath(sys.argv[1])))
    lo, hi = min(mem), max(mem)
    data = bytes(mem.get(a, 0) for a in range(lo, hi + 1))
    with open(sys.argv[2], 'wb') as f:
        f.write(bytes([lo & 0xff, lo >> 8]) + data)
    if len(sys.argv) > 3:
        with open(sys.argv[3], 'w') as f:
            for k, v in sorted(syms.items(), key=lambda kv: kv[1]):
                f.write("%-16s = $%04x\n" % (k, v & 0xffff))
    print("OK: $%04x-$%04x (%d bajtow)" % (lo, hi, len(data)))


if __name__ == '__main__':
    main()
