#!/usr/bin/env python3
"""The Crystall shader (mods/crystall-shader) as C++ text, for native/pack.inc.

pack.py <folder "shaders" of the shader> <file to write>
"""
import os, struct, sys, zlib


def pixels(path):
    """The noise picture (8 bits, four channels, no filter: make.py writes it that way), packed without a header"""
    data, at, body = open(path, "rb").read(), 8, b""
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        if kind == b"IHDR":
            w, h = struct.unpack(">II", data[at + 8:at + 16])
        if kind == b"IDAT":
            body += data[at + 8:at + 8 + size]
        at += 12 + size
    raw, row = zlib.decompress(body), w * 4 + 1
    assert all(raw[y * row] == 0 for y in range(h)), "the noise picture has filters"
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return w, h, c.compress(b"".join(raw[y * row + 1:(y + 1) * row] for y in range(h))) + c.flush()


def main():
    root, out = sys.argv[1], sys.argv[2]
    text = ["static const struct { const char *name, *text; } PACK_FILES[] = {"]
    for folder in ("lib", "program"):
        for name in sorted(os.listdir(os.path.join(root, folder))):
            body = open(os.path.join(root, folder, name), encoding="utf-8").read().replace("\r\n", "\n")
            text.append('{"/%s/%s", R"~~~(%s)~~~"},' % (folder, name, body))
    w, h, noise = pixels(os.path.join(root, "tex", "noise.png"))
    text += ["};", "static const int PACK_NOISE_W = %d, PACK_NOISE_H = %d;" % (w, h), "static const unsigned char PACK_NOISE[] = {"]
    text += [",".join(map(str, noise[i:i + 64])) + "," for i in range(0, len(noise), 64)]
    open(out, "w", encoding="utf-8", newline="\n").write("\n".join(text + ["};", ""]))


main()
