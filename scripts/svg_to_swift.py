#!/usr/bin/env python3
"""Converts the SVG sources in Resources/IconSources into Sources/CameraShutterCount/OSSIcons.swift.

Run from the repo root: python3 scripts/svg_to_swift.py
"""
import math, re, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'Resources', 'IconSources')
OUT = os.path.join(ROOT, 'Sources', 'CameraShutterCount', 'OSSIcons.swift')

LUCIDE = {'iris': 'aperture', 'camera': 'camera', 'history': 'history', 'photo': 'image', 'download': 'download',
          'search': 'search', 'close': 'x', 'copy': 'copy', 'check': 'check', 'chevron': 'chevron-right',
          'terminal': 'terminal', 'usb': '../tabler/usb', 'trash': 'trash-2', 'export': 'upload', 'play': 'play',
          'chart': 'trending-up'}
BRANDS = ['canon', 'nikon', 'sony', 'fujifilm', 'pentax', 'ricoh']


def f(x):
    s = ('%.4f' % x).rstrip('0').rstrip('.')
    return '0' if s in ('', '-0') else s


def arc_to_beziers(x1, y1, rx, ry, phi, fa, fs, x2, y2):
    if rx == 0 or ry == 0:
        return [('L', x2, y2)]
    phi = math.radians(phi); c, s = math.cos(phi), math.sin(phi)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p = c * dx + s * dy; y1p = -s * dx + c * dy
    rx, ry = abs(rx), abs(ry)
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx *= math.sqrt(lam); ry *= math.sqrt(lam)
    num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    co = math.sqrt(max(0, num / den)) if den else 0
    if fa == fs:
        co = -co
    cxp = co * rx * y1p / ry; cyp = -co * ry * x1p / rx
    cx = c * cxp - s * cyp + (x1 + x2) / 2; cy = s * cxp + c * cyp + (y1 + y2) / 2
    ang = lambda ux, uy, vx, vy: math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    th1 = ang(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    dth = ang((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if not fs and dth > 0: dth -= 2 * math.pi
    elif fs and dth < 0: dth += 2 * math.pi
    n = max(1, int(math.ceil(abs(dth) / (math.pi / 2) - 1e-9)))
    d = dth / n; t = 4 / 3 * math.tan(d / 4); out = []
    for i in range(n):
        a1 = th1 + i * d; a2 = a1 + d
        pt = lambda a: (c * rx * math.cos(a) - s * ry * math.sin(a) + cx, s * rx * math.cos(a) + c * ry * math.sin(a) + cy)
        dv = lambda a: (c * -rx * math.sin(a) - s * ry * math.cos(a), s * -rx * math.sin(a) + c * ry * math.cos(a))
        p1 = pt(a1); p2 = pt(a2); d1 = dv(a1); d2 = dv(a2)
        out.append(('C', p1[0] + t * d1[0], p1[1] + t * d1[1], p2[0] - t * d2[0], p2[1] - t * d2[1], p2[0], p2[1]))
    return out


def parse_path(d):
    toks = re.findall(r'[MmLlHhVvCcSsQqTtAaZz]|-?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?', d)
    i = 0; cmd = None; x = y = sx = sy = 0; lc = None; out = []

    def num():
        nonlocal i
        v = float(toks[i]); i += 1; return v

    def flag():
        nonlocal i
        v = toks[i]
        if len(v) > 1 and v[0] in '01' and not v.startswith('0.'):
            toks[i] = v[1:]; return int(v[0])
        i += 1; return int(float(v))

    while i < len(toks):
        if re.match(r'[A-Za-z]', toks[i]):
            cmd = toks[i]; i += 1
        if cmd in 'Zz':
            out.append(('Z',)); x, y = sx, sy; lc = None; continue
        rel = cmd.islower(); C = cmd.upper()
        if C == 'M':
            nx, ny = num(), num()
            if rel: nx += x; ny += y
            x, y = nx, ny; sx, sy = x, y; out.append(('M', x, y)); cmd = 'l' if rel else 'L'; lc = None
        elif C == 'L':
            nx, ny = num(), num()
            if rel: nx += x; ny += y
            x, y = nx, ny; out.append(('L', x, y)); lc = None
        elif C == 'H':
            nx = num(); x = nx + x if rel else nx; out.append(('L', x, y)); lc = None
        elif C == 'V':
            ny = num(); y = ny + y if rel else ny; out.append(('L', x, y)); lc = None
        elif C == 'C':
            a = [num() for _ in range(6)]
            if rel: a = [a[0] + x, a[1] + y, a[2] + x, a[3] + y, a[4] + x, a[5] + y]
            out.append(('C', *a)); lc = ('C', a[2], a[3]); x, y = a[4], a[5]
        elif C == 'S':
            a = [num() for _ in range(4)]
            if rel: a = [a[0] + x, a[1] + y, a[2] + x, a[3] + y]
            c1 = (2 * x - lc[1], 2 * y - lc[2]) if lc and lc[0] == 'C' else (x, y)
            out.append(('C', c1[0], c1[1], a[0], a[1], a[2], a[3])); lc = ('C', a[0], a[1]); x, y = a[2], a[3]
        elif C == 'Q':
            a = [num() for _ in range(4)]
            if rel: a = [a[0] + x, a[1] + y, a[2] + x, a[3] + y]
            out.append(('Q', *a)); lc = ('Q', a[0], a[1]); x, y = a[2], a[3]
        elif C == 'T':
            a = [num(), num()]
            if rel: a = [a[0] + x, a[1] + y]
            c1 = (2 * x - lc[1], 2 * y - lc[2]) if lc and lc[0] == 'Q' else (x, y)
            out.append(('Q', c1[0], c1[1], a[0], a[1])); lc = ('Q', c1[0], c1[1]); x, y = a
        elif C == 'A':
            rx, ry, ph = num(), num(), num(); fa = flag(); fs = flag(); nx, ny = num(), num()
            if rel: nx += x; ny += y
            out += arc_to_beziers(x, y, rx, ry, ph, fa, fs, nx, ny); x, y = nx, ny; lc = None
    return out


def transform(cmds, fn):
    """Apply a point mapping to every coordinate pair of absolute commands."""
    out = []
    for c in cmds:
        if c[0] == 'Z':
            out.append(c); continue
        pts = [fn(c[i], c[i + 1]) for i in range(1, len(c), 2)]
        out.append((c[0], *[v for p in pts for v in p]))
    return out


def emit(cmds):
    L = []
    for c in cmds:
        if c[0] == 'M': L.append(f'p.move(to: g({f(c[1])}, {f(c[2])}))')
        elif c[0] == 'L': L.append(f'p.addLine(to: g({f(c[1])}, {f(c[2])}))')
        elif c[0] == 'C': L.append(f'p.addCurve(to: g({f(c[5])}, {f(c[6])}), control1: g({f(c[1])}, {f(c[2])}), control2: g({f(c[3])}, {f(c[4])}))')
        elif c[0] == 'Q': L.append(f'p.addQuadCurve(to: g({f(c[3])}, {f(c[4])}), control: g({f(c[1])}, {f(c[2])}))')
        elif c[0] == 'Z': L.append('p.closeSubpath()')
    return L


def attrs(tag):
    return dict(re.findall(r'([\w:-]+)="([^"]*)"', tag))


def convert_lucide(path):
    s = open(path).read(); L = []
    for m in re.finditer(r'<(circle|line|path|polygon|polyline|rect)\s([^>]*?)/?>', s, re.S):
        t, a = m.group(1), attrs(m.group(2))
        if a.get('stroke') == 'none':
            continue  # invisible bounding path used by some sets
        if t == 'circle':
            r = float(a['r']); cx = float(a['cx']); cy = float(a['cy'])
            L.append(f'p.addEllipse(in: CGRect(x: rect.minX + ({f(cx - r)}) * k, y: rect.minY + ({f(cy - r)}) * k, width: {f(2 * r)} * k, height: {f(2 * r)} * k))')
        elif t == 'line': L += emit([('M', float(a['x1']), float(a['y1'])), ('L', float(a['x2']), float(a['y2']))])
        elif t == 'path': L += emit(parse_path(a['d']))
        elif t in ('polyline', 'polygon'):
            pts = [float(v) for v in re.findall(r'-?[\d.]+', a['points'])]
            cm = [('M', pts[0], pts[1])] + [('L', pts[i], pts[i + 1]) for i in range(2, len(pts), 2)]
            if t == 'polygon': cm.append(('Z',))
            L += emit(cm)
        elif t == 'rect':
            r = float(a.get('rx', 0))
            L.append(f'p.addRoundedRect(in: CGRect(x: rect.minX + {f(float(a["x"]))} * k, y: rect.minY + {f(float(a["y"]))} * k, width: {f(float(a["width"]))} * k, height: {f(float(a["height"]))} * k), cornerSize: CGSize(width: {f(r)} * k, height: {f(r)} * k))')
    return L


def _affine(spec):
    """Parses translate(...) / matrix(...) into (a, b, c, d, e, f)."""
    m = re.match(r'\s*(translate|matrix)\(([^)]*)\)', spec)
    if not m:
        return (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
    v = [float(x) for x in re.split(r'[ ,]+', m.group(2).strip())]
    if m.group(1) == 'translate':
        return (1.0, 0.0, 0.0, 1.0, v[0], v[1] if len(v) > 1 else 0.0)
    return tuple(v)


def _compose(outer, inner):
    """Affine that applies `inner` first, then `outer`."""
    a1, b1, c1, d1, e1, f1 = outer
    a2, b2, c2, d2, e2, f2 = inner
    return (a1 * a2 + c1 * b2, b1 * a2 + d1 * b2, a1 * c2 + c1 * d2, b1 * c2 + d1 * d2,
            a1 * e2 + c1 * f2 + e1, b1 * e2 + d1 * f2 + f1)


def convert_brand(path):
    """Fill-only logos. Fitted to a 24-wide box and centred vertically.

    Handles a chain of translate()/matrix() group transforms; ignores <defs> and <clipPath> contents.
    """
    s = open(path).read()
    s = re.sub(r'<(defs|clipPath)\b.*?</\1>', '', s, flags=re.S)
    m = re.search(r'viewBox="([^"]*)"', s)
    if m:
        vb = [float(v) for v in m.group(1).split()]
        W, H = vb[2], vb[3]
    else:
        W = float(re.search(r'\bwidth="([\d.]+)', s).group(1)); H = float(re.search(r'\bheight="([\d.]+)', s).group(1))
    scale = 24 / W; dy = (24 - H * scale) / 2
    ctm = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
    for g in re.finditer(r'<g\b[^>]*\btransform="([^"]*)"', s):
        ctm = _compose(ctm, _affine(g.group(1)))  # outer groups come first in document order
    def fn(x, y):
        a, b, c, d, e, ff = ctm
        X = a * x + c * y + e; Y = b * x + d * y + ff
        return (X * scale, Y * scale + dy)
    L = []
    for el in re.finditer(r'<(path|polygon)\b([^>]*?)/?>', s, re.S):
        t, a = el.group(1), attrs(el.group(2))
        if t == 'path':
            cmds = parse_path(a['d'])
        else:
            pts = [float(v) for v in re.findall(r'-?[\d.]+', a['points'])]
            cmds = [('M', pts[0], pts[1])] + [('L', pts[i], pts[i + 1]) for i in range(2, len(pts), 2)] + [('Z',)]
        L += emit(transform(cmds, fn))
    return L


def main():
    out = ['// Generated by scripts/svg_to_swift.py from Resources/IconSources. Do not edit.',
           '// Lucide (ISC), Simple Icons (CC0) and Wikimedia Commons (public domain) sources; see THIRD_PARTY_LICENSES.md.',
           'import SwiftUI', '',
           '/// Lucide icon geometry on a 24x24 grid.',
           'func lucidePath(_ icon: CSIcon, in rect: CGRect) -> Path {',
           '    let k = rect.width / 24',
           '    func g(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }',
           '    var p = Path()', '    switch icon {']
    for case, name in LUCIDE.items():
        out.append(f'    case .{case}:')
        out += ['        ' + l for l in convert_lucide(os.path.join(SRC, 'lucide', name + '.svg'))]
    out += ['    }', '    return p', '}', '',
            '/// Brand logo geometry fitted to a 24-wide box (filled).',
            'func brandLogoPath(_ logo: BrandLogo, in rect: CGRect) -> Path {',
            '    let k = rect.width / 24',
            '    func g(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }',
            '    var p = Path()', '    switch logo {']
    for b in BRANDS:
        out.append(f'    case .{b}:')
        out += ['        ' + l for l in convert_brand(os.path.join(SRC, 'brands', b + '.svg'))]
    out += ['    }', '    return p', '}', '']
    open(OUT, 'w').write('\n'.join(out))
    print('wrote', OUT, len(out), 'lines')


if __name__ == "__main__":
    main()
