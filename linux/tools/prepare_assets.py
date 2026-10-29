#!/usr/bin/env python3
"""Builds linux/csc/assets from the shared SVG sources in Resources/IconSources.

Run from the repo root: python3 linux/tools/prepare_assets.py
 - UI icons keep Lucide/Tabler geometry (stroke="currentColor"; the app injects the colour at load time).
 - Simple Icons wordmarks get a tight viewBox so they can be shown at a small height.
"""
import importlib.util, os, re, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'Resources', 'IconSources')
OUT = os.path.join(ROOT, 'linux', 'csc', 'assets')

spec = importlib.util.spec_from_file_location('svg_to_swift', os.path.join(ROOT, 'scripts', 'svg_to_swift.py'))
conv = importlib.util.module_from_spec(spec); spec.loader.exec_module(conv)

ICONS = {'aperture': 'lucide', 'camera': 'lucide', 'history': 'lucide', 'image': 'lucide', 'download': 'lucide',
         'search': 'lucide', 'x': 'lucide', 'copy': 'lucide', 'check': 'lucide', 'chevron-right': 'lucide',
         'terminal': 'lucide', 'trash-2': 'lucide', 'upload': 'lucide', 'trending-up': 'lucide', 'usb': 'tabler'}
SIMPLE = ['nikon', 'sony', 'fujifilm']      # no own viewBox crop, no colours
COMMONS = ['canon', 'pentax', 'ricoh']       # carry their own colours

shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(os.path.join(OUT, 'icons')); os.makedirs(os.path.join(OUT, 'brands'))

for name, pack in ICONS.items():
    shutil.copy(os.path.join(SRC, pack, name + '.svg'), os.path.join(OUT, 'icons', name + '.svg'))

def bbox(d):
    xs, ys = [], []
    for c in conv.parse_path(d):
        for i in range(1, len(c), 2):
            xs.append(c[i]); ys.append(c[i + 1])
    return min(xs), min(ys), max(xs), max(ys)

for name in SIMPLE:
    svg = open(os.path.join(SRC, 'brands', name + '.svg'), encoding='utf-8').read()
    d = re.search(r'<path d="([^"]+)"', svg).group(1)
    x0, y0, x1, y1 = bbox(d)
    pad = 0.15
    svg = re.sub(r'viewBox="[^"]*"', 'viewBox="%.3f %.3f %.3f %.3f"' % (x0 - pad, y0 - pad, x1 - x0 + 2 * pad, y1 - y0 + 2 * pad), svg, count=1)
    open(os.path.join(OUT, 'brands', name + '.svg'), 'w', encoding='utf-8').write(svg)
for name in COMMONS:
    shutil.copy(os.path.join(SRC, 'brands', name + '.svg'), os.path.join(OUT, 'brands', name + '.svg'))

shutil.copy(os.path.join(ROOT, 'THIRD_PARTY_LICENSES.md'), os.path.join(OUT, 'THIRD_PARTY_LICENSES.md'))
for pack in ('lucide', 'tabler'):
    shutil.copy(os.path.join(SRC, pack, 'LICENSE'), os.path.join(OUT, 'LICENSE-' + pack))
print('assets written to', OUT)
