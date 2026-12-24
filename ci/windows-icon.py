#!/usr/bin/env python3
"""Packs the Mac icon's pictures into a Windows .ico. Usage: ci/windows-icon.py <iconset folder> <out.ico>"""
import pathlib, struct, sys
folder, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
seen = {}
for f in sorted(folder.glob("*.png")):
    d = f.read_bytes(); w = struct.unpack(">I", d[16:20])[0]
    if w <= 256: seen.setdefault(w, d)
head, body, off = struct.pack("<HHH", 0, 1, len(seen)), b"", 6 + 16 * len(seen)
for w, d in sorted(seen.items()):
    head += struct.pack("<BBBBHHII", w % 256, w % 256, 0, 0, 1, 32, len(d), off + len(body)); body += d
out.write_bytes(head + body); print(out, sorted(seen))
