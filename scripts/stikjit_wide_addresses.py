#!/usr/bin/env python3
# stikjit_wide_addresses.py <StikJIT Sources/ScriptRunner.swift>
# StikJIT 2.0.1 blesses JIT pages with "$M<address>,1:69#xx" and writes the address with 9 hex digits, so a
# page at 64 GB (0x1000000000) or above loses its top digit and the wrong page is blessed: the code there then
# crashes with SIGBUS. Crystall's address space is large, and Crystall NX's 512 MB JIT region lands above
# 64 GB (0x7e4ccd4000 on an M1 iPad, iOS 27). This writes 12 digits (every user address) instead.
# Prints "patched" or exits 1 when StikJIT's code is not what this expects.
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8", newline="").read()

edits = [
    ("private static let jitPageCommandLength = 19", "private static let jitPageCommandLength = 22"),
    ("""            writeHexAddress(pageAddress, into: &buffer, at: start + 2)
            buffer[start + 11] = UInt8(ascii: ",")
            buffer[start + 12] = UInt8(ascii: "1")
            buffer[start + 13] = UInt8(ascii: ":")
            buffer[start + 14] = UInt8(ascii: "6")
            buffer[start + 15] = UInt8(ascii: "9")
            buffer[start + 16] = UInt8(ascii: "#")
            writeChecksum(into: &buffer, bodyStart: start + 1, hashIndex: start + 16)""",
     """            writeHexAddress(pageAddress, into: &buffer, at: start + 2)
            buffer[start + 14] = UInt8(ascii: ",")
            buffer[start + 15] = UInt8(ascii: "1")
            buffer[start + 16] = UInt8(ascii: ":")
            buffer[start + 17] = UInt8(ascii: "6")
            buffer[start + 18] = UInt8(ascii: "9")
            buffer[start + 19] = UInt8(ascii: "#")
            writeChecksum(into: &buffer, bodyStart: start + 1, hashIndex: start + 19)"""),
    ("""        for nibble in 0..<9 {
            let shift = UInt64((8 - nibble) * 4)""",
     """        for nibble in 0..<12 {
            let shift = UInt64((11 - nibble) * 4)"""),
]

for old, new in edits:
    if src.count(old) != 1:
        print("StikJIT's ScriptRunner.swift is not as expected:", old.strip().splitlines()[0])
        sys.exit(1)
    src = src.replace(old, new)

open(path, "w", encoding="utf-8", newline="").write(src)
print("patched")
