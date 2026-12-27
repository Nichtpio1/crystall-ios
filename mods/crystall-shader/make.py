"""Writes the small files a shader pack needs for every step and dimension, and the noise texture.
make.py            writes them into shaders/
make.py check      also checks every program with glslangValidator, with several settings
make.py zip <file> packs the finished shader pack"""
import math, os, random, re, struct, subprocess, sys, tempfile, zipfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "shaders")
DIMENSIONS = {"world0": "OVERWORLD", "world-1": "NETHER", "world1": "END"}
PROGRAMS = {
    "gbuffers_basic": ("plain", ["UNTEXTURED", "STRENGTH 1.0"]),
    "gbuffers_line": ("line", []),
    "gbuffers_textured": ("solid", ["ENTITY"]),
    "gbuffers_textured_lit": ("solid", ["ENTITY"]),
    "gbuffers_skybasic": ("nothing", []),
    "gbuffers_skytextured": ("nothing", []),
    "gbuffers_clouds": ("nothing", []),
    "gbuffers_terrain": ("solid", ["TERRAIN"]),
    "gbuffers_terrain_solid": ("solid", ["TERRAIN", "SOLID"]),
    "gbuffers_block": ("solid", ["ENTITY"]),
    "gbuffers_block_translucent": ("solid", ["ENTITY", "LATE"]),
    "gbuffers_beaconbeam": ("plain", ["STRENGTH 3.0"]),
    "gbuffers_lightning": ("plain", ["UNTEXTURED", "STRENGTH 6.0"]),
    "gbuffers_entities": ("solid", ["ENTITY"]),
    "gbuffers_entities_translucent": ("solid", ["ENTITY", "LATE"]),
    "gbuffers_armor_glint": ("plain", ["GLINT", "STRENGTH 0.9"]),
    "gbuffers_spidereyes": ("plain", ["STRENGTH 2.2"]),
    "gbuffers_damagedblock": ("plain", ["CRACKS"]),
    "gbuffers_hand": ("solid", ["ENTITY", "HAND"]),
    "gbuffers_hand_water": ("solid", ["ENTITY", "HAND"]),
    "gbuffers_weather": ("solid", ["PARTICLES", "RAIN", "LATE"]),
    "gbuffers_particles": ("solid", ["PARTICLES", "LATE"]),
    "gbuffers_particles_translucent": ("solid", ["PARTICLES", "LATE"]),
    "gbuffers_water": ("water", []),
    "shadow": ("shadow", []),
    "deferred": ("heaven", []),
    "deferred1": ("world", []),
    "composite": ("steady", []),
    "composite1": ("bright", []),
    "composite2": ("glow", []),
    "final": ("last", []),
}


def text(program, dimension, stage):
    file, defines = PROGRAMS[program]
    lines = ["#version 130", "#define " + stage, "#define " + DIMENSIONS[dimension]] + ["#define " + d for d in defines]
    return "\n".join(lines + ['#include "/program/%s.glsl"' % file, ""])


def stubs():
    for d in DIMENSIONS:
        os.makedirs(os.path.join(OUT, d), exist_ok=True)
        for p in PROGRAMS:
            if p == "shadow" and d != "world0":
                continue  # no sun, no shadows
            for stage, end in (("VSH", ".vsh"), ("FSH", ".fsh")):
                with open(os.path.join(OUT, d, p + end), "w", newline="\n") as f:
                    f.write(text(p, d, stage))


# ---- noise: 256 x 256, and its edges fit together

N = 256


def smooth(t):
    return t * t * t * (t * (t * 6 - 15) + 10)


def gradient(cells, seed):
    r = random.Random(seed)
    g = [(math.cos(a), math.sin(a)) for a in (r.random() * math.tau for _ in range(cells * cells))]
    step = N // cells
    out = [0.0] * (N * N)
    for y in range(N):
        cy, fy = y // step, (y % step + 0.5) / step
        for x in range(N):
            cx, fx = x // step, (x % step + 0.5) / step
            x1, y1 = (cx + 1) % cells, (cy + 1) % cells
            a, b, c, d = g[cy * cells + cx], g[cy * cells + x1], g[y1 * cells + cx], g[y1 * cells + x1]
            u, v = smooth(fx), smooth(fy)
            p, q = a[0] * fx + a[1] * fy, b[0] * (fx - 1) + b[1] * fy
            s, t = c[0] * fx + c[1] * (fy - 1), d[0] * (fx - 1) + d[1] * (fy - 1)
            out[y * N + x] = (p + (q - p) * u) * (1 - v) + (s + (t - s) * u) * v
    return out


def balls(cells, seed):
    """Round shapes that touch: 1 in the middle of each"""
    r = random.Random(seed)
    at = [(r.random(), r.random()) for _ in range(cells * cells)]
    step = N / cells
    out = [0.0] * (N * N)
    for y in range(N):
        fy = (y + 0.5) / step
        cy = int(fy)
        for x in range(N):
            fx = (x + 0.5) / step
            cx = int(fx)
            best = 9.0
            for j in (cy - 1, cy, cy + 1):
                for i in (cx - 1, cx, cx + 1):
                    p = at[j % cells * cells + i % cells]
                    d = (i + p[0] - fx) ** 2 + (j + p[1] - fy) ** 2
                    if d < best:
                        best = d
            out[y * N + x] = 1 - math.sqrt(best)
    return out


def even(a):
    """Every brightness equally often: then a threshold is a share of the area"""
    order = sorted(range(len(a)), key=a.__getitem__)
    out = [0.0] * len(a)
    for i, k in enumerate(order):
        out[k] = i / (len(a) - 1)
    return out


def add(*parts):
    return [sum(w * a[i] for w, a in parts) for i in range(N * N)]


def ripples(seed):
    """The slope of many small waves, mostly in the direction of the wind"""
    r = random.Random(seed)
    waves = []
    while len(waves) < 46:
        kx, ky = r.randint(-26, 26), r.randint(-26, 26)
        k = math.hypot(kx, ky)
        if 5 < k < 27:
            wind = (0.35 + 0.65 * ((kx * 0.8 + ky * 0.6) / k) ** 2)
            waves.append((kx, ky, wind / k ** 0.55, r.random() * math.tau))
    table = [math.cos(math.tau * i / 4096) for i in range(4096)]
    sx, sy = [0.0] * (N * N), [0.0] * (N * N)
    for kx, ky, w, p in waves:
        k = math.hypot(kx, ky)
        ax, ay, start = w * kx / k, w * ky / k, p / math.tau * 4096
        for y in range(N):
            row, line = start + ky * y * 16, y * N
            for x in range(N):
                c = table[int(row + kx * x * 16) & 4095]
                sx[line + x] += ax * c
                sy[line + x] += ay * c
    m = 3.0 * math.sqrt(sum(a * a for a in sx + sy) / (2 * N * N))
    return [0.5 + 0.5 * max(-1, min(1, a / m)) for a in sx], [0.5 + 0.5 * max(-1, min(1, a / m)) for a in sy]


def png(path, channels):
    raw = b"".join(b"\0" + bytes(int(max(0, min(1, c[y * N + x])) * 255 + 0.5) for x in range(N) for c in channels) for y in range(N))
    def part(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 6, 0, 0, 0)) + part(b"IDAT", zlib.compress(raw, 9)) + part(b"IEND", b""))


def noise():
    heaps = add((0.55, balls(6, 1)), (0.30, balls(13, 2)), (0.14, balls(27, 3)), (0.55, gradient(4, 4)), (0.35, gradient(8, 5)), (0.12, gradient(32, 6)))
    edges = add((0.6, balls(16, 7)), (0.35, balls(32, 8)), (0.18, balls(64, 9)), (0.2, gradient(16, 10)))
    x, y = ripples(11)
    png(os.path.join(OUT, "tex", "noise.png"), [even(heaps), even(edges), x, y])
    with open(os.path.join(OUT, "tex", "noise.png.mcmeta"), "w", newline="\n") as f:
        f.write('{"texture": {"blur": true, "clamp": false}}\n')


# ---- check

def flat(path, changes, depth=0):
    out = []
    for line in open(os.path.join(OUT, path.lstrip("/")), encoding="utf-8").read().split("\n"):
        m = re.match(r'\s*#include "([^"]+)"', line)
        if m:
            out += flat(m.group(1), changes, depth + 1)
            continue
        m = re.match(r"(//)?#define (\w+)( (?!//)(\S+))?", line)
        if m and m.group(2) in changes:
            v = changes[m.group(2)]
            line = ("" if v else "//") + "#define " + m.group(2) if isinstance(v, bool) else "#define %s %s" % (m.group(2), v)
        out.append(line)
    return out


def check():
    off = {k: False for k in ("SHADOWS", "WATER_CAUSTICS", "GODRAYS", "BLOOM", "AO", "TAA", "WAVING_PLANTS", "WAVING_LEAVES", "WATER_DROPS", "SHINY_BLOCKS", "RAIN_PUDDLES")}
    sets = [{}, {**off, "CLOUDS": 0, "WATER_REFLECTION": 0, "SHADOW_SOFT": 0, "SHARPEN": 0}, {"CLOUDS": 1, "WATER_REFLECTION": 1, "SHADOW_SOFT": 2, "COLORED_SHADOWS": True, "DEPTH_BLUR": True, "MOTION_BLUR": True}, {"TAA": False}, {"CRYSTALL_LARGE": ""}]
    bad = count = 0
    with tempfile.TemporaryDirectory() as t:
        files = {}
        for n, s in enumerate(sets):
            for d in DIMENSIONS:
                for p in PROGRAMS:
                    for end, kind in ((".vsh", "vert"), (".fsh", "frag")):
                        if os.path.exists(os.path.join(OUT, d, p + end)):
                            f = os.path.join(t, "%d_%s_%s.%s" % (n, d, p, kind))
                            open(f, "w").write("\n".join(flat(d + "/" + p + end, s)).replace("\n", "\n#define CRYSTALL_LARGE\n" if "CRYSTALL_LARGE" in s else "\n", 1))
                            files[f] = 1
        names = sorted(files)
        for i in range(0, len(names), 60):
            r = subprocess.run(["glslangValidator", *names[i:i + 60]], capture_output=True, text=True)
            seen = set()
            for line in r.stdout.split("\n"):
                if "ERROR" in line and "compilation terminated" not in line and "No code generated" not in line and line not in seen:
                    seen.add(line)
                    bad += 1
                    if bad < 30:
                        print(line)
            for line in r.stdout.split("\n"):
                if line.endswith((".vert", ".frag")):
                    count += 1
    print("%d programs, %d mistakes" % (len(files), bad))
    return bad


def pack(file):
    with zipfile.ZipFile(file, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for root, _, files in sorted(os.walk(OUT)):
            for f in sorted(files):
                p = os.path.join(root, f)
                i = zipfile.ZipInfo("shaders/" + os.path.relpath(p, OUT).replace("\\", "/"), (2026, 1, 1, 0, 0, 0))
                i.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(i, open(p, "rb").read())


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "zip":
        pack(sys.argv[2])
    else:
        stubs()
        if not os.path.exists(os.path.join(OUT, "tex", "noise.png")) or what == "noise":
            noise()
        if what == "check":
            sys.exit(1 if check() else 0)
