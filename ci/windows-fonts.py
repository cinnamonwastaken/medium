#!/usr/bin/env python3
"""Cuts fixed weights out of the variable Bricolage Grotesque for the Windows app.

Avalonia (Skia 2.88) cannot set the axes of a variable font, so each weight needs a file of its own.
Usage: ci/windows-fonts.py   (writes windows/Medium/Assets/Fonts/*.ttf)
Only the outlines and widths move; kerning keeps the default weight's values.
"""
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "launcher/Resources/Fonts/BricolageGrotesque.ttf"
OUT = ROOT / "windows/Medium/Assets/Fonts"
NAMES = {400: "Regular", 500: "Medium", 600: "SemiBold", 700: "Bold", 800: "ExtraBold"}


def tables(d):
    n = struct.unpack(">H", d[4:6])[0]
    out = {}
    for i in range(n):
        tag, _, off, size = struct.unpack(">4sIII", d[12 + 16 * i:28 + 16 * i])
        out[tag.decode()] = d[off:off + size]
    return out


def axes(fvar):
    off, _, count, size = struct.unpack(">HHHH", fvar[4:12])
    return [struct.unpack(">4siii", fvar[off + i * size:off + i * size + 16]) for i in range(count)]


def normalise(fvar, where):
    out = []
    for tag, low, usual, high in axes(fvar):
        v = min(max(where.get(tag.decode(), usual / 65536) * 65536, low), high)
        out.append(0.0 if v == usual else (v - usual) / (usual - low if v < usual else high - usual))
    return out


class Glyph:
    """A simple outline (points) or a composite (parts with offsets)."""

    def __init__(self, raw):
        self.raw, self.points, self.ends, self.flags, self.parts, self.code = raw, [], [], [], [], b""
        if not raw:
            return
        self.n = struct.unpack(">h", raw[:2])[0]
        p = 10
        if self.n >= 0:
            self.ends = list(struct.unpack(f">{self.n}H", raw[p:p + 2 * self.n])); p += 2 * self.n
            size = struct.unpack(">H", raw[p:p + 2])[0]; p += 2
            self.code = raw[p:p + size]; p += size
            total = self.ends[-1] + 1 if self.ends else 0
            flags = []
            while len(flags) < total:
                f = raw[p]; p += 1
                flags.append(f)
                if f & 8:
                    flags += [f] * raw[p]; p += 1
            xs, ys = [], []
            for target, short, same in ((xs, 2, 16), (ys, 4, 32)):
                v = 0
                for f in flags:
                    if f & short:
                        v += raw[p] if f & same else -raw[p]; p += 1
                    elif not f & same:
                        v += struct.unpack(">h", raw[p:p + 2])[0]; p += 2
                    target.append(v)
            self.flags = [f & 0x41 for f in flags]
            self.points = [list(q) for q in zip(xs, ys)]
        else:
            while True:
                flags, index = struct.unpack(">HH", raw[p:p + 4]); p += 4
                if flags & 1:
                    a, b = struct.unpack(">hh" if flags & 2 else ">HH", raw[p:p + 4]); p += 4
                else:
                    a, b = struct.unpack(">bb" if flags & 2 else ">BB", raw[p:p + 2]); p += 2
                size = 2 if flags & 8 else 4 if flags & 0x40 else 8 if flags & 0x80 else 0
                self.parts.append([flags, index, a, b, raw[p:p + size]]); p += size
                if not flags & 0x20:
                    break
            self.tail = raw[p:] if flags & 0x100 else b""

    def pack(self, box):
        head = struct.pack(">hhhhh", self.n, *box)
        if self.n >= 0:
            out = head + struct.pack(f">{self.n}H", *self.ends) + struct.pack(">H", len(self.code)) + self.code
            flags, xs, ys, last = bytearray(), b"", b"", (0, 0)
            for f, (x, y) in zip(self.flags, self.points):
                dx, dy = x - last[0], y - last[1]; last = (x, y)
                if dx == 0: f |= 16
                elif -256 < dx < 256: f |= 2 | (16 if dx > 0 else 0); xs += bytes([abs(dx)])
                else: xs += struct.pack(">h", dx)
                if dy == 0: f |= 32
                elif -256 < dy < 256: f |= 4 | (32 if dy > 0 else 0); ys += bytes([abs(dy)])
                else: ys += struct.pack(">h", dy)
                flags.append(f)
            return out + bytes(flags) + xs + ys
        out = head
        for flags, index, a, b, scale in self.parts:
            out += struct.pack(">HH", flags | 1, index) + struct.pack(">hh" if flags & 2 else ">HH", a, b) + scale
        return out + self.tail


def packed_points(d, p):
    count = d[p]; p += 1
    if count & 0x80:
        count = (count & 0x7F) << 8 | d[p]; p += 1
    if count == 0:
        return None, p     # every point
    out, v = [], 0
    while len(out) < count:
        run = d[p]; p += 1
        for _ in range((run & 0x7F) + 1):
            if run & 0x80:
                v += struct.unpack(">H", d[p:p + 2])[0]; p += 2
            else:
                v += d[p]; p += 1
            out.append(v)
    return out, p


def packed_deltas(d, p, count):
    out = []
    while len(out) < count:
        run = d[p]; p += 1
        n = (run & 0x3F) + 1
        if run & 0x80: out += [0] * n
        elif run & 0x40: out += struct.unpack(f">{n}h", d[p:p + 2 * n]); p += 2 * n
        else: out += struct.unpack(f">{n}b", d[p:p + n]); p += n
    return out, p


def share(peak, start, end, at):
    """How much of one region's change counts at this place."""
    s = 1.0
    for p, a, b, v in zip(peak, start, end, at):
        if p == 0 or a > p or p > b or (a < 0 < b): continue
        if v < a or v > b: return 0.0
        if v < p: s *= (v - a) / (p - a)
        elif v > p: s *= (b - v) / (b - p)
    return s


def between(points, ends, given):
    """Points a region leaves out follow their neighbours on the same contour (the format's IUP rule)."""
    out = [given.get(i, (0, 0)) for i in range(len(points))]
    first = 0
    for end in ends:
        known = [i for i in range(first, end + 1) if i in given]
        if known and len(known) < end - first + 1:
            for k, a in enumerate(known):
                b = known[(k + 1) % len(known)]
                i = a
                while True:
                    i = first if i == end else i + 1
                    if i == b: break
                    d = []
                    for c in (0, 1):
                        pa, pb, da, db, x = points[a][c], points[b][c], given[a][c], given[b][c], points[i][c]
                        if pa > pb: pa, pb, da, db = pb, pa, db, da
                        if pa == pb: d.append(da if da == db else 0)
                        elif x <= pa: d.append(da)
                        elif x >= pb: d.append(db)
                        else: d.append(da + (db - da) * (x - pa) / (pb - pa))
                    out[i] = tuple(d)
        first = end + 1
    return out


def move(points, ends, data, axis_count, common, at):
    """All regions of one glyph added up. `points` ends with the four phantom points."""
    total = [[0.0, 0.0] for _ in points]
    count, offset = struct.unpack(">HH", data[:4])
    p, q = 4, offset
    shared = None
    if count & 0x8000:
        shared, q = packed_points(data, q)
    for _ in range(count & 0x0FFF):
        size, index = struct.unpack(">HH", data[p:p + 4]); p += 4
        def tuple_at(p):
            return [v / 16384 for v in struct.unpack(f">{axis_count}h", data[p:p + 2 * axis_count])], p + 2 * axis_count
        if index & 0x8000: peak, p = tuple_at(p)
        else: peak = common[index & 0x0FFF]
        if index & 0x4000:
            start, p = tuple_at(p); end, p = tuple_at(p)
        else:
            start, end = [min(v, 0) for v in peak], [max(v, 0) for v in peak]
        s = share(peak, start, end, at)
        if s:
            r, which = q, shared
            if index & 0x2000: which, r = packed_points(data, r)
            numbers = which if which is not None else range(len(points))
            xs, r = packed_deltas(data, r, len(numbers)); ys, r = packed_deltas(data, r, len(numbers))
            given = {i: (x, y) for i, x, y in zip(numbers, xs, ys)}
            full = between(points, ends, given) if ends else [given.get(i, (0, 0)) for i in range(len(points))]
            for i in range(len(points) - 4, len(points)): full[i] = given.get(i, (0, 0))
            for t, (x, y) in zip(total, full): t[0] += s * x; t[1] += s * y
        q += size
    return total


def rename(name, family, style):
    _, count, base = struct.unpack(">HHH", name[:6])
    # One family for all weights: the files are only used inside the app, never installed.
    new = {1: family, 2: style, 3: f"{family} {style}", 4: f"{family} {style}", 6: f"{family}-{style}".replace(" ", ""), 16: family, 17: style}
    records, blob = [], b""
    for i in range(count):
        platform, enc, lang, ident, size, off = struct.unpack(">HHHHHH", name[6 + 12 * i:18 + 12 * i])
        if platform != 3 or ident in new or ident > 25: continue
        records.append((platform, enc, lang, ident, name[base + off:base + off + size]))
    records += [(3, 1, 0x409, k, v.encode("utf-16-be")) for k, v in new.items()]
    records.sort(key=lambda r: r[:4])
    head = struct.pack(">HHH", 0, len(records), 6 + 12 * len(records))
    for platform, enc, lang, ident, text in records:
        head += struct.pack(">HHHHHH", platform, enc, lang, ident, len(text), len(blob)); blob += text
    return head + blob


def checksum(d):
    d += b"\0" * (-len(d) % 4)
    return sum(struct.unpack(f">{len(d) // 4}I", d)) & 0xFFFFFFFF


def cut(source, family, weight, size):
    t = tables(source)
    at = normalise(t["fvar"], {"wght": weight, "opsz": size})
    count = struct.unpack(">H", t["maxp"][4:6])[0]
    long = struct.unpack(">h", t["head"][50:52])[0]
    loca = struct.unpack(f">{count + 1}I", t["loca"]) if long else [2 * v for v in struct.unpack(f">{count + 1}H", t["loca"])]
    wide = struct.unpack(">H", t["hhea"][34:36])[0]
    widths = [struct.unpack(">H", t["hmtx"][4 * min(i, wide - 1):4 * min(i, wide - 1) + 2])[0] for i in range(count)]
    bearing = [struct.unpack(">h", t["hmtx"][4 * i + 2:4 * i + 4] if i < wide else t["hmtx"][4 * wide + 2 * (i - wide):4 * wide + 2 * (i - wide) + 2])[0] for i in range(count)]
    g = t["gvar"]
    axis_count, shared_count, shared_at, glyphs, flags, data_at = struct.unpack(">HHIHHI", g[4:20])
    common = [[v / 16384 for v in struct.unpack(f">{axis_count}h", g[shared_at + 2 * axis_count * i:shared_at + 2 * axis_count * (i + 1)])] for i in range(shared_count)]
    where = struct.unpack(f">{glyphs + 1}I", g[20:24 + 4 * glyphs]) if flags & 1 else [2 * v for v in struct.unpack(f">{glyphs + 1}H", g[20:22 + 2 * glyphs])]

    made = []
    for i in range(count):
        o = Glyph(t["glyf"][loca[i]:loca[i + 1]])
        left = (struct.unpack(">h", o.raw[2:4])[0] if o.raw else 0) - bearing[i]
        own = o.points if o.points else [[a, b] for _, _, a, b, _ in o.parts]
        points = [list(p) for p in own] + [[left, 0], [left + widths[i], 0], [0, 0], [0, 0]]
        data = g[data_at + where[i]:data_at + where[i + 1]]
        if data:
            d = move(points, o.ends, data, axis_count, common, at)
            points = [[round(p[0] + v[0]), round(p[1] + v[1])] for p, v in zip(points, d)]
        shift = points[len(own)][0]
        widths[i] = max(points[len(own) + 1][0] - shift, 0)
        if o.points: o.points = [[x - shift, y] for x, y in points[:len(own)]]
        for part, (x, y) in zip(o.parts, points):
            if part[0] & 2: part[2], part[3] = x, y
        made.append(o)

    def outline(i, depth=0):
        o = made[i]
        if not o.raw or depth > 6: return []
        if not o.parts: return o.points
        out = []
        for flags, index, a, b, scale in o.parts:
            m = [1, 0, 0, 1]
            f = [v / 16384 for v in struct.unpack(f">{len(scale) // 2}h", scale)]
            if len(f) == 1: m = [f[0], 0, 0, f[0]]
            elif len(f) == 2: m = [f[0], 0, 0, f[1]]
            elif len(f) == 4: m = f
            out += [[x * m[0] + y * m[2] + a, x * m[1] + y * m[3] + b] for x, y in outline(index, depth + 1)]
        return out

    glyf, places, metrics, boxes = b"", [0], b"", []
    for i, o in enumerate(made):
        low = 0
        if o.raw:
            pts = outline(i) or [[0, 0]]
            box = (round(min(p[0] for p in pts)), round(min(p[1] for p in pts)), round(max(p[0] for p in pts)), round(max(p[1] for p in pts)))
            boxes.append(box); low = box[0]
            glyf += o.pack(box)
            glyf += b"\0" * (-len(glyf) % 4)
        places.append(len(glyf)); metrics += struct.pack(">Hh", widths[i], low)
    t["glyf"], t["loca"], t["hmtx"] = glyf, struct.pack(f">{count + 1}I", *places), metrics
    bold = weight == 700
    head = bytearray(t["head"]); head[8:12] = b"\0" * 4; head[50:52] = struct.pack(">h", 1)
    head[36:44] = struct.pack(">hhhh", min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))
    head[44:46] = struct.pack(">H", 1 if bold else 0); t["head"] = bytes(head)
    hhea = bytearray(t["hhea"]); hhea[10:12] = struct.pack(">H", max(widths)); hhea[34:36] = struct.pack(">H", count); t["hhea"] = bytes(hhea)
    os2 = bytearray(t["OS/2"]); os2[4:6] = struct.pack(">H", weight)
    sel = struct.unpack(">H", os2[62:64])[0] & ~0x61 | (0x20 if bold else 0x40); os2[62:64] = struct.pack(">H", sel); t["OS/2"] = bytes(os2)
    t["name"] = rename(t["name"], family, NAMES[weight])
    for gone in ("fvar", "gvar", "avar", "HVAR", "MVAR", "STAT", "cvar"): t.pop(gone, None)

    n = len(t); power = 1
    while power * 2 <= n: power *= 2
    out, body, off = struct.pack(">IHHHH", 0x00010000, n, power * 16, power.bit_length() - 1, n * 16 - power * 16), b"", 12 + 16 * n
    for tag in sorted(t):
        out += struct.pack(">4sIII", tag.encode(), checksum(t[tag]), off + len(body), len(t[tag]))
        if tag == "head": head_at = off + len(body)
        body += t[tag] + b"\0" * (-len(t[tag]) % 4)
    font = bytearray(out + body)
    font[head_at + 8:head_at + 12] = struct.pack(">I", (0xB1B0AFBA - checksum(bytes(font))) & 0xFFFFFFFF)
    return bytes(font)


if __name__ == "__main__":
    source = SOURCE.read_bytes()
    OUT.mkdir(parents=True, exist_ok=True)
    for family, size, weights in (("Medium Text", 14, (400, 500, 600, 700)), ("Medium Display", 60, (700, 800))):
        for w in weights:
            f = OUT / f"{family.replace(' ', '')}-{NAMES[w]}.ttf"
            f.write_bytes(cut(source, family, w, size))
            print(f.name, f.stat().st_size // 1024, "KB")
