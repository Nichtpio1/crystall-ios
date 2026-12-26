#!/usr/bin/env python3
"""Which calls of old Minecraft versions to LWJGL 2 does Crystall not have?   lwjgl2.py <version or version-optifine> ..."""
import os, struct, sys, tempfile, traceback, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import play


def parse(b):
    """(name, the class above, its interfaces, own members, everything it calls)"""
    count, at, pool, i = struct.unpack(">H", b[8:10])[0], 10, {}, 1
    while i < count:
        t = b[at]
        if t == 1:
            n = struct.unpack(">H", b[at + 1:at + 3])[0]
            pool[i] = b[at + 3:at + 3 + n].decode("utf-8", "replace"); at += 3 + n
        elif t in (7, 8, 16, 19, 20):
            pool[i] = (t, *struct.unpack(">H", b[at + 1:at + 3])); at += 3
        elif t in (9, 10, 11, 12, 17, 18):
            pool[i] = (t, *struct.unpack(">HH", b[at + 1:at + 5])); at += 5
        elif t == 15:
            at += 4
        else:
            at += 5 if t in (3, 4) else 9
            i += t in (5, 6)
        i += 1
    name = lambda n: pool[pool[n][1]] if n else None
    _, me, above, n = struct.unpack(">HHHH", b[at:at + 8]); at += 8
    faces = [name(x) for x in struct.unpack(">%dH" % n, b[at:at + 2 * n])]; at += 2 * n
    own = set()
    for _ in range(2):
        n = struct.unpack(">H", b[at:at + 2])[0]; at += 2
        for _ in range(n):
            _, a, d, attributes = struct.unpack(">HHHH", b[at:at + 8]); at += 8
            own.add((pool[a], pool[d]))
            for _ in range(attributes):
                at += 6 + struct.unpack(">I", b[at + 2:at + 6])[0]
    calls = {(name(p[1]), pool[pool[p[2]][1]], pool[pool[p[2]][2]]) for p in pool.values() if isinstance(p, tuple) and p[0] in (9, 10, 11)}
    return name(me), name(above), faces, own, calls


def classes(jar):
    with zipfile.ZipFile(jar) as z:
        for n in z.namelist():
            if n.endswith(".class") and not n.startswith("META-INF"):
                yield parse(z.read(n))


def check(full):
    version, *more = full.split("-")
    _, paths = play.mojang["get"](version)
    client = next(p for p in paths if p.endswith(os.path.join("versions", version + ".jar")))
    game = client
    if more:
        folder = tempfile.mkdtemp()
        game = play.optifine(version, folder, client, play.PACKS["optifine"])
    have = {}
    own = play.old_classes()
    for root, _, files in os.walk(own):
        for f in files:
            if f.endswith(".class"):
                c = parse(open(os.path.join(root, f), "rb").read()); have[c[0]] = c
    libs = os.path.join(HERE, "..", "..", "..", "JavaApp", "libs", "lwjgl")
    for jar in sorted(os.listdir(libs), key=lambda n: "lwjglx" not in n):
        for c in classes(os.path.join(libs, jar)):
            have.setdefault(c[0], c)

    def has(where, what):
        c = have.get(where)
        return bool(c) and (what in c[3] or any(has(x, what) for x in [c[1], *c[2]] if x)) or where == "java/lang/Object" and what[0] in ("<init>", "equals", "hashCode", "toString", "getClass")
    missing = {}
    for c in classes(game):
        for where, name, kind in c[4]:
            if where.startswith("org/lwjgl/") and not has(where, (name, kind)):
                missing.setdefault((where + ("" if where in have else " (no such class)"), name, kind), []).append(c[0])
    print("== %s: %d missing" % (full, len(missing)))
    for (where, name, kind), users in sorted(missing.items()):
        print("   %s.%s%s   by %s" % (where, name, kind, ", ".join(users[:3])))


for v in sys.argv[1:]:
    try:
        check(v)
    except Exception:
        print("== %s: could not be checked" % v)
        traceback.print_exc(limit=3, file=sys.stdout)
