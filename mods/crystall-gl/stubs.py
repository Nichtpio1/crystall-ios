#!/usr/bin/env python3
"""stubs.py <glcorearb.h> <out.cpp>: every function of OpenGL 1.0 to 3.3 that the library does not have.

LWJGL looks all of them up before the game may start. They are weak: a real one in the library takes their place.
Whoever calls one is told its name once, in the log.
"""
import re, sys

text = open(sys.argv[1], encoding="utf-8").read()
core = text[text.index("#define GL_VERSION_1_0 1"):text.index("#ifndef GL_VERSION_4_0")]
core = core.replace("\n", " ")
out = ['// Made by stubs.py', '#include <cstdio>', '#define GLAPI extern', '#include "GL/glcorearb.h"',
       '#define STUB(r, n, a, v) extern "C" __attribute__((weak, visibility("default"))) r n a { static bool said; '
       'if (!said) said = true, fprintf(stderr, "[CrystallGL] %s is missing\\n", #n); return v; }']
seen = set()
for r, n, a in re.findall(r"GLAPI\s+([\w ]+?\*?)\s*APIENTRY\s+(gl\w+)\s*(\([^;]*\));", core):
    if n not in seen:
        seen.add(n)
        # Commas in the arguments must not split the macro's own
        out.append('extern "C" __attribute__((weak, visibility("default"))) %s %s%s { static bool said; if (!said) said = true, '
                   'fprintf(stderr, "[CrystallGL] %s is missing\\n"); %s}' % (r, n, a, n, "" if r.strip() == "void" else "return 0; "))
out.pop(4)
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print(len(seen), "functions")
