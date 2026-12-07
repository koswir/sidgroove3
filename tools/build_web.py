#!/usr/bin/env python3
"""Sklada sidgroove.prg i wstawia go (base64) do web/template.html -> web/index.html."""
import base64
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from asm6502 import OPS  # noqa: E402
from test_sidgroove import build  # noqa: E402

ROOT = os.path.dirname(HERE)
prg, _ = build()
table = {op: [mn, mode] for mn, modes in OPS.items() for mode, op in modes.items()}
html = open(os.path.join(ROOT, 'web', 'template.html')).read()
html = html.replace('__PRG_B64__', base64.b64encode(prg).decode())
html = html.replace('__OPTABLE__', json.dumps(table, separators=(',', ':')))
open(os.path.join(ROOT, 'web', 'index.html'), 'w').write(html)
print('web/index.html: %d bajtow, prg %d bajtow' % (len(html), len(prg)))
