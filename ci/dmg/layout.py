#!/usr/bin/env python3
"""Writes the .DS_Store of Medium's disk image: window size, picture behind it, where the icons stand.
    layout.py <alias of the picture> <out>
Finder would write it itself, but only with a person at the screen who lets a script steer it.
The format: a buddy allocator ("Bud1") that holds one tree page ("DSDB") with records sorted by file name and kind."""
import plistlib
import struct
import sys

W, H, ICON = 660, 480, 112
PLACES = {"Medium.app": (170, 196), "Applications": (490, 196), "Read Me First.txt": (564, 362)}


def records(alias: bytes) -> list:
    window = {"ContainerShowSidebar": False, "ShowPathbar": False, "ShowSidebar": False, "ShowStatusBar": False, "ShowTabView": False, "ShowToolbar": False,
              "SidebarWidth": 0, "WindowBounds": "{{240, 180}, {%d, %d}}" % (W, H + 28)}
    icons = {"arrangeBy": "none", "backgroundColorBlue": 1.0, "backgroundColorGreen": 1.0, "backgroundColorRed": 1.0, "backgroundImageAlias": alias, "backgroundType": 2,
             "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "iconSize": float(ICON), "labelOnBottom": True, "showIconPreview": False, "showItemInfo": False,
             "textSize": 13.0, "viewOptionsVersion": 1}
    def blob(b: bytes) -> bytes:
        return b"blob" + struct.pack(">I", len(b)) + b
    def plist(d: dict) -> bytes:
        return blob(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
    all_ = [(".", b"bwsp", plist(window)), (".", b"icvp", plist(icons)), (".", b"vSrn", b"long" + struct.pack(">I", 1))]
    all_ += [(n, b"Iloc", blob(struct.pack(">IIII", x, y, 0xFFFFFFFF, 0xFFFF0000))) for n, (x, y) in PLACES.items()]
    return sorted(all_, key=lambda r: (r[0].lower(), r[1]))


def store(recs: list) -> bytes:
    page = struct.pack(">II", 0, len(recs))
    for name, kind, data in recs:
        page += struct.pack(">I", len(name)) + name.encode("utf-16-be") + kind + data
    assert len(page) <= 4096, len(page)
    # Blocks, each a power of two at a multiple of its size: 0 = the book-keeping (2048 at 2048), 1 = the tree's head (32 at 32), 2 = the page (4096 at 4096).
    places = [2048 | 11, 32 | 5, 4096 | 12]
    head = struct.pack(">IIIII", 2, 0, len(recs), 1, 4096)
    book = struct.pack(">II", len(places), 0) + b"".join(struct.pack(">I", p) for p in places) + b"\0" * 4 * (256 - len(places))
    book += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
    # What is still free, by size. Used: 0-32 (header), 32-64, 2048-4096, 4096-8192.
    free = {6: [64], 7: [128], 8: [256], 9: [512], 10: [1024], **{n: [1 << n] for n in range(13, 31)}}
    for n in range(32):
        book += struct.pack(">I", len(free.get(n, []))) + b"".join(struct.pack(">I", p) for p in free.get(n, []))
    assert len(book) <= 2048, len(book)
    body = bytearray(8192)
    body[0:32] = b"Bud1" + struct.pack(">III", 2048, 2048, 2048) + bytes.fromhex("0000100c000000870000200b00000000")
    body[32:32 + len(head)] = head
    body[2048:2048 + len(book)] = book
    body[4096:4096 + len(page)] = page
    return struct.pack(">I", 1) + bytes(body)


if __name__ == "__main__":
    data = store(records(open(sys.argv[1], "rb").read()))
    open(sys.argv[2], "wb").write(data)
