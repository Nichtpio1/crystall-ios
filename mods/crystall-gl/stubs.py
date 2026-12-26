#!/usr/bin/env python3
"""stubs.py <glcorearb.h> <out.cpp>: every function of OpenGL 1.0 to 3.3 that the library does not have.

LWJGL looks all of them up before the game may start. They are weak: a real one in the library takes their place.
Whoever calls one is told its name once, in the log.
"""
import os, re, sys

text = open(sys.argv[1], encoding="utf-8").read()
core = text[text.index("#define GL_VERSION_1_0 1"):text.index("#ifndef GL_VERSION_4_0")]
core = core.replace("\n", " ")
out = ['// Made by stubs.py', '#include <cstdio>', '#define GLAPI extern', '#include "GL/glcorearb.h"',
       '#define STUB(r, n, a, v) extern "C" __attribute__((weak, visibility("default"))) r n a { static bool said; '
       'if (!said) said = true, fprintf(stderr, "[CrystallGL] %s is missing\\n", #n); return v; }']
seen = set()
# What came before 3.2 as well: only for versions that ask for it (old.inc), but the names have to be there
folder = os.path.dirname(sys.argv[1])
later = set(re.findall(r"APIENTRY\s+(gl\w+)", text))
old = set()
for name in ("gl.h", "glext.h"):
    header = open(os.path.join(folder, name), encoding="utf-8", errors="replace").read()
    old |= set(re.findall(r"APIENTRY\s+(gl[A-Z]\w*)\s*\(", header))
names = old  # with all endings
old = sorted(n for n in old - later if not re.search(r"[A-Z]{2,}$|glGetn", n))
for r, n, a in re.findall(r"GLAPI\s+([\w ]+?\*?)\s*APIENTRY\s+(gl\w+)\s*(\([^;]*\));", core):
    if n not in seen:
        seen.add(n)
        # Commas in the arguments must not split the macro's own
        out.append('extern "C" __attribute__((weak, visibility("default"))) %s %s%s { static bool said; if (!said) said = true, '
                   'fprintf(stderr, "[CrystallGL] %s is missing\\n"); %s}' % (r, n, a, n, "" if r.strip() == "void" else "return 0; "))
out.pop(4)
# The names these functions had before they became part of OpenGL: shader mods for old versions call them
again = 0
for r, n, a in re.findall(r"GLAPI\s+([\w ]+?\*?)\s*APIENTRY\s+(gl\w+)\s*(\([^;]*\));", core):
    for end in ("ARB", "EXT"):
        if n + end in names and n + end not in seen:
            seen.add(n + end)
            again += 1
            give = "" if a.replace(" ", "") == "(void)" else ", ".join(re.search(r"(\w+)\s*(?:\[\d*\])?$", x.strip()).group(1) for x in a[1:-1].split(","))
            out.append('extern "C" __attribute__((visibility("default"))) %s %s%s { %s%s(%s); }' % (r, n + end, a, "" if r.strip() == "void" else "return ", n, give))
for n in old:
    out.append('extern "C" __attribute__((weak, visibility("default"))) void %s(void) { static bool said; if (!said) said = true, fprintf(stderr, "[CrystallGL] %s is missing\\n"); }' % (n, n))
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print(len(seen) - again, "functions,", len(old), "old ones,", again, "again under an older name")
