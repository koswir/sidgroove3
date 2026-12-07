#!/usr/bin/env python3
"""Buduje web/proto.html: prototyp 4-sciezkowego groovebox'a z samplami
w ograniczeniach C64 (amen 8 kHz / 8 bit, pady 4 kHz / 8 bit, petle cykliczne)."""
import base64
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from wav2c64 import read_wav, process, quantize  # noqa: E402

ROOT = os.path.dirname(HERE)
AMEN = [('BD', 'bds'), ('SD', 'sd'), ('S2', 'sd2'), ('SO', 'sho'), ('H1', 'hh'), ('H2', 'hh2'), ('H3', 'hh3'), ('HS', 'hs')]
PADS = [('min', 'min'), ('maj', 'maj'), ('drn', 'drn')]


def conv(name, rate, loop):
    x, sr = read_wav(os.path.join(ROOT, 'samples', name))
    q = quantize(process(x, sr, rate, 1.5, loop=loop), 8)
    return base64.b64encode(bytes(q)).decode(), len(q)


data = {'amen': [], 'pads': []}
total = 0
for label, f in AMEN:
    b, n = conv('cw_amen04_170_%s.wav' % f, 8000, False)
    data['amen'].append({'name': label, 'b64': b})
    total += n
for label, f in PADS:
    b, n = conv('c64_p1_%s.wav' % f, 4000, True)
    data['pads'].append({'name': label, 'b64': b})
    total += n
html = open(os.path.join(ROOT, 'web', 'proto_template.html')).read()
html = html.replace('__SAMPLES__', json.dumps(data, separators=(',', ':')))
open(os.path.join(ROOT, 'web', 'proto.html'), 'w').write(html)
print('web/proto.html: %d bajtow; sample na C64: %d bajtow (%.1f KB)' % (len(html), total, total / 1024))
