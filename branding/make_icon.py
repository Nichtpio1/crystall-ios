"""Crystall icon, clean style: big glowing end-crystal core in one glass cage. Smooth, anti-aliased. Stdlib only."""
import math, os, struct, sys, zlib
from array import array

S = 1024
N = S * S
CXP, CYP = 512, 512
UNIT = 228.0

def png(path, R, G, B, A):
    raw = bytearray()
    for y in range(S):
        raw.append(0)
        o = y * S
        for x in range(S):
            i = o + x
            raw += bytes((int(min(255, max(0, R[i]))), int(min(255, max(0, G[i]))),
                          int(min(255, max(0, B[i]))), int(min(255, max(0, A[i] * 255)))))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))

def rot(v, axis, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a); x, y, z = v
    if axis == "x": return (x, y * c - z * s, y * s + z * c)
    if axis == "y": return (x * c + z * s, y, -x * s + z * c)
    return (x * c - y * s, x * s + y * c, z)

CUBE = [(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
FACES = [((0, 1, 3, 2), (-1, 0, 0)), ((4, 6, 7, 5), (1, 0, 0)), ((0, 4, 5, 1), (0, -1, 0)),
         ((2, 3, 7, 6), (0, 1, 0)), ((0, 2, 6, 4), (0, 0, -1)), ((1, 5, 7, 3), (0, 0, 1))]

def cube(size, rots, oy=0.0):
    def xf(v):
        v = tuple(c * size for c in v)
        for ax, d in rots: v = rot(v, ax, d)
        return v
    pts = [xf(v) for v in CUBE]
    proj = [(CXP + p[0] * UNIT, CYP - (p[1] + oy) * UNIT) for p in pts]
    faces = []
    for idx, n in FACES:
        for ax, d in rots: n = rot(n, ax, d)
        faces.append(([proj[i] for i in idx], n[2] < 0, n, idx))
    edges = {}
    for poly, front, n, idx in faces:
        for i in range(4):
            e = tuple(sorted((idx[i], idx[(i + 1) % 4])))
            edges.setdefault(e, []).append(front)
    edge_list = [((proj[a], proj[b]), any(fr)) for (a, b), fr in edges.items()]
    return faces, edge_list

class Canvas:
    def __init__(self):
        self.R = array("f", bytes(4 * N)); self.G = array("f", bytes(4 * N))
        self.B = array("f", bytes(4 * N)); self.A = array("f", bytes(4 * N))
    def over(self, i, c, a):
        if a <= 0.002: return
        R, G, B, A = self.R, self.G, self.B, self.A
        oa = A[i]; k = oa * (1 - a); na = a + k
        R[i] = (c[0] * a + R[i] * k) / na; G[i] = (c[1] * a + G[i] * k) / na
        B[i] = (c[2] * a + B[i] * k) / na; A[i] = na

def bbox(pts, pad):
    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
    return (max(0, int(min(xs) - pad)), max(0, int(min(ys) - pad)),
            min(S - 1, int(max(xs) + pad) + 1), min(S - 1, int(max(ys) + pad) + 1))

def fill_poly(cv, poly, colfn, alpha=1.0):
    # convex polygon, anti-aliased via signed edge distance
    cx = sum(p[0] for p in poly) / len(poly); cy = sum(p[1] for p in poly) / len(poly)
    edges = []
    for i in range(len(poly)):
        (x1, y1), (x2, y2) = poly[i], poly[(i + 1) % len(poly)]
        dx, dy = x2 - x1, y2 - y1; L = math.hypot(dx, dy) or 1
        nx, ny = dy / L, -dx / L; c = -(nx * x1 + ny * y1)
        if nx * cx + ny * cy + c < 0: nx, ny, c = -nx, -ny, -c   # positive = inside
        edges.append((nx, ny, c))
    x0, y0, x1b, y1b = bbox(poly, 2)
    for y in range(y0, y1b + 1):
        py = y + 0.5
        for x in range(x0, x1b + 1):
            px = x + 0.5
            cov = 0.5 + min(nx * px + ny * py + c for nx, ny, c in edges)
            if cov <= 0: continue
            cv.over(y * S + x, colfn(px, py), alpha * min(1.0, cov))

def stroke(cv, p, q, width, col, alpha):
    hw = width / 2
    (ax, ay), (bx, by) = p, q
    dx, dy = bx - ax, by - ay; L2 = dx * dx + dy * dy or 1
    x0, y0, x1b, y1b = bbox([p, q], hw + 2)
    for y in range(y0, y1b + 1):
        py = y + 0.5
        for x in range(x0, x1b + 1):
            px = x + 0.5
            t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L2))
            d = math.hypot(px - ax - t * dx, py - ay - t * dy) - hw
            cov = 0.5 - d
            if cov <= 0: continue
            cv.over(y * S + x, col, alpha * min(1.0, cov))

def mix(a, b, t): return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))

LIGHT = (-0.35, 0.75, -0.55)
LN = math.sqrt(sum(l * l for l in LIGHT))

def core_color(n):
    d = (n[0] * LIGHT[0] + n[1] * LIGHT[1] + n[2] * LIGHT[2]) / LN
    t = max(0.0, min(1.0, 0.45 + 0.95 * d))
    return mix((120, 10, 118), (255, 120, 226), t)

def draw(cv, glow=True, mono=False):
    core_faces, core_edges = cube(0.66, [("y", 45), ("x", -35.26), ("z", 0)])
    cage_faces, cage_edges = cube(0.94, [("y", 28), ("x", -22), ("z", 32)])
    if glow:
        for y in range(S):
            for x in range(S):
                d2 = ((x - CXP) ** 2 + (y - CYP) ** 2)
                a = 0.62 * math.exp(-d2 / 230 ** 2) + 0.22 * math.exp(-d2 / 430 ** 2)
                cv.over(y * S + x, (255, 70, 205), a)
    glass = (244, 240, 255)
    for (p, q), front in cage_edges:
        if not front: stroke(cv, p, q, 20, glass, 0.28)
    for poly, front, n, idx in core_faces:
        if front:
            base = (255, 255, 255) if mono else core_color(n)
            top = min(p[1] for p in poly); bot = max(p[1] for p in poly)
            def cf(px, py, base=base, top=top, bot=bot):
                t = (py - top) / max(1, bot - top)
                return mix(base, tuple(c * 0.82 for c in base), t)
            fill_poly(cv, poly, cf, 1.0 if not mono else 0.9)
    for (p, q), front in core_edges:
        if front: stroke(cv, p, q, 7, (255, 225, 248), 0.75)
    for poly, front, n, idx in cage_faces:
        if front: fill_poly(cv, poly, lambda px, py: glass, 0.04)
    for (p, q), front in cage_edges:
        if front: stroke(cv, p, q, 22, glass, 0.96)

def background(cv, inner, outer):
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - CXP, y - CYP * 0.9) / (S * 0.75)
            c = mix(inner, outer, min(1.0, d))
            i = y * S + x
            cv.R[i], cv.G[i], cv.B[i], cv.A[i] = c[0], c[1], c[2], 1.0

def make(path, bg=None, glow=True, mono=False):
    cv = Canvas()
    if bg: background(cv, *bg)
    draw(cv, glow=glow, mono=mono)
    png(path, cv.R, cv.G, cv.B, cv.A)
    print("wrote", path, flush=True)

out = sys.argv[1]; which = sys.argv[2:] or ["main", "alt", "transparent", "mono", "dev"]
os.makedirs(out, exist_ok=True)
VARIANTS = {
    "main": dict(bg=((74, 34, 112), (12, 6, 26))),
    "alt": dict(bg=((22, 76, 92), (4, 12, 20))),
    "dev": dict(bg=((150, 80, 30), (40, 16, 8))),
    "transparent": dict(bg=None),
    "mono": dict(bg=None, glow=False, mono=True),
}
for w in which:
    make(os.path.join(out, w + ".png"), **VARIANTS[w])
