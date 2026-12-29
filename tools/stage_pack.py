"""Pack the battle stages tests/drivers/stage_table.lua generated (STAGE_MODE=generate, one
stages_<slice>.txt per game run) into the table src/scene/stages.lua reads.

    python tools/stage_pack.py OUT.bin --layouts layouts.txt stages_1.txt stages_2.txt ...

layouts.txt (STAGE_MODE=layouts): each layout's width and the cells its map's scripts set as it
loads - the stages were searched over those, so the table holds only while they are so.

Every layout once (a layout two files hold must agree); each layout's records sorted by key. A
value the format cannot hold exactly is reported, and the pack fails.
"""
import struct
import sys
import zlib

VERSION, NONE = 2, 255
KIND = {"-": 0, "grass": 1, "sand": 2, "water": 3, "floor": 4}


def exact(v, scale, lo, hi, what, where, problems):
    q = round(v * scale)
    if abs(q - v * scale) > 1e-6 or not lo <= q <= hi:
        problems.append("%s %s: %r" % (where, what, v))
    return max(lo, min(hi, q))


def main(out, files):
    layouts, problems, widths, loaded = {}, [], {}, {}
    if files[:1] != ["--layouts"]:
        print("--layouts layouts.txt first (STAGE_MODE=layouts)")
        return 1
    for line in open(files[1], encoding="utf-8"):
        f = line.split()
        if f:
            widths[f[0]] = int(f[1])
            loaded[f[0]] = sorted((int(c), int(m)) for c, m in (p.split(":") for p in f[2].split(","))) if len(f) > 2 else []
    files = files[2:]
    for path in files:
        cur = None
        for line in open(path, encoding="utf-8"):
            f = line.split()
            if not f:
                continue
            if f[0] == "L":
                name, fp = f[1], int(f[3], 16) & 0xFFFFFFFF
                if name in layouts and layouts[name]["fp"] != fp:
                    problems.append("%s: two fingerprints" % name)
                cur = layouts.setdefault(name, {"fp": fp, "w": None, "recs": {}})
                if len(f) > 4 and widths.get(name, int(f[4])) != int(f[4]):
                    problems.append("%s: two widths" % name)
                continue
            if cur is None or len(f) not in (5, 11) or (len(f) == 5) != (f[-1] == "none"):
                problems.append("%s: malformed line %r" % (path, line.strip()))
                continue
            x, y, wp, we = int(f[0]), int(f[1]), f[2], f[3]
            key = (x, y, KIND[wp] * 5 + KIND[we])
            if f[4] == "none":
                rec = (0, 0, NONE, 0, 0)
            else:
                # (the score and lack, the search's stats, are not kept)
                dx, dz, ty, tier, frame_h = int(f[4]), int(f[5]), float(f[6]), int(f[7]), float(f[8])
                where = "%s %d,%d %s/%s" % (name, x, y, wp, we)
                if not (-128 <= dx < 128 and -128 <= dz < 128):
                    problems.append(where + " offset")
                rec = (dx, dz, tier, exact(ty, 256, -32768, 32767, "ty", where, problems),
                       exact(frame_h, 256, -32768, 32767, "frameH", where, problems))
            if key in cur["recs"] and cur["recs"][key] != rec:
                problems.append("%s %r: two stages" % (name, key))
            cur["recs"][key] = rec
    head, body, first = [], [], 0
    for name in sorted(layouts):
        L = layouts[name]
        w = widths.get(name)
        if w is None:
            problems.append("%s: no width" % name)
            continue
        recs = sorted(((y * w + x) * 32 + want, r) for (x, y, want), r in L["recs"].items())
        nb = name.encode("ascii")
        sets = loaded.get(name, [])
        head.append(struct.pack("<B", len(nb)) + nb + struct.pack("<IHIIH", L["fp"], w, first, len(recs), len(sets))
                    + b"".join(struct.pack("<IH", c, m) for c, m in sets))
        for key, (dx, dz, tier, ty, fh) in recs:
            body.append((key, dx, dz, tier, ty, fh))
        first += len(recs)
    if problems:
        for p in problems[:40]:
            print("problem:", p)
        print("%d problems: not packed" % len(problems))
        return 1
    # (columns, a many-byte number's in byte planes: src/scene/stages.lua)
    def column(fmt, i):
        b = b"".join(struct.pack("<" + fmt, r[i]) for r in body)
        n = struct.calcsize(fmt)
        return b"".join(b[k::n] for k in range(n))
    cols = column("I", 0) + column("b", 1) + column("b", 2) + column("B", 3) + column("h", 4) + column("h", 5)
    raw = b"WVST" + struct.pack("<BH", VERSION, len(head)) + b"".join(head) + struct.pack("<I", first) + cols
    packed = zlib.compress(raw, 9)
    open(out, "wb").write(packed)
    print("%d layouts, %d records: %d bytes, %d compressed" % (len(head), first, len(raw), len(packed)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:]))
