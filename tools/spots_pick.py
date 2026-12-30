"""The battle spots kept for each map: the best few of tests/drivers/stage_table.lua's spots search.

Per layout and class of battle (land, fish, surf), of every search's spot:
  - only those both sides' feet stand in the layout itself (a neighbour's water is no spot of this
    map's), and only of the best tier any reached;
  - the same spot found from several cells is one, kept with the cell it lay nearest (the window
    built round that cell);
  - the best (by quality: the search's rank less its pull towards the cell searched from), then
    more only as good within MARGIN and at least SPACING cells from every one kept;
  - then wherever a cell searched from lies further than COVER from every spot kept (another room
    of a gym, the far end of a route), the best spot found from there - every part of a map its
    own good spot near, a cramped room still one. A battle further than src/scene/spots.lua's
    Spots.REACH from every spot is searched live.
Layouts dived into (UNDERWATER) keep none.

Usage: python tools/spots_pick.py spots_1.txt [spots_2.txt ...] [--out picked.txt] [--pack spots_<game>.bin]
       [--cover cover_1.txt ...repeated] (leave out what SuperVoxel69's world hides a Pokemon at)
(--pack: the game's file, src/scene/spots.lua's format)
Writes "L <name> <first map> <fingerprint> <width> <height>" then per spot kept
"P class x y dx dz ty tier frameH quality pfx pfz efx efz" (x, y the cell searched from).
"""
import math
import sys
import zlib

MARGIN = 4.0
SPACING = 10.0
# (src/scene/spots.lua's Spots.REACH: a battle that far from every spot is searched live)
COVER = 16.0
# (fishing and surfing: a spot only where a fair one, or near it, is found - else the live search)
MIN_TIER_WATER = 2
VERSION = 1
# (a spot this much worse than its map's best is marked poor: outdoors a battle in another mod's
# world goes to a good one however far, src/scene/spots.lua's "P")
POOR = 10.0
# (of a Pokemon hidden in SuperVoxel69's world, at most: read_cover)
HIDDEN = 0.05
# (a double battle's four: as bad as this much hidden, one at the edge of open ground (over HIDDEN),
# and one off it - over water, past a room's edge; and the worst hidden kept, where a map has none
# all clear)
EDGE, OFF, WORST = 0.06, 0.4, 0.5


def seabed(name):
    """A layout dived into (a battle there is searched live: src/scene/init.lua's Scene.spotNow)."""
    return "UNDERWATER" in name


def read(paths):
    layouts = []
    cur = None
    for path in paths:
        with open(path, encoding="utf-8") as f:
            for line in f:
                p = line.split()
                if not p:
                    continue
                if p[0] == "L":
                    cur = {"name": p[1], "map": p[2], "fp": p[3], "w": int(p[4]), "h": int(p[5]), "runs": []}
                    layouts.append(cur)
                elif p[0] == "S" and cur is not None:
                    x, y, cls = int(p[1]), int(p[2]), p[3]
                    dx, dz = int(p[4]), int(p[5])
                    ty, tier, frame_h = float(p[6]), int(p[7]), float(p[8])
                    q = float(p[10])
                    pfx, pfz, efx, efz = (float(v) for v in p[12:16])
                    cur["runs"].append({"x": x, "y": y, "cls": cls, "dx": dx, "dz": dz, "ty": ty, "tier": tier,
                                        "frameH": frame_h, "q": q, "pf": (pfx, pfz), "ef": (efx, efz),
                                        "hash": p[16], "tyText": p[6], "frameHText": p[8]})
    return layouts


def read_cover(paths):
    """How much of the likelier hidden Pokemon SuperVoxel69's world covers at each spot measured:
    {(layout, class, the player's Pokemon's cell): 0..1} (tests/drivers/sv69_cover.lua)."""
    cover, name = {}, None
    for path in paths:
        with open(path, encoding="utf-8") as f:
            for line in f:
                p = line.split()
                if p and p[0] == "L":
                    name = p[1]
                elif p and p[0] == "V":
                    x, y, dx, dz = (int(v) for v in p[2:6])
                    cover[(name, p[1], x + dx, y + dz)] = max(float(p[6]), float(p[7]))
                elif p and p[0] == "D" and p[1] == "land":
                    # (a double battle's four: the likeliest hidden, and more for each on no open ground)
                    x, y, dx, dz = (int(v) for v in p[2:6])
                    hid = max(float(v) for v in p[6:10])
                    cover[(name, "hidden", x + dx, y + dz)] = hid
                    cover[(name, "double", x + dx, y + dz)] = hid + OFF * int(p[11]) + EDGE * (4 - int(p[10]) - int(p[11]))
    return cover


def pick(L, cover=None):
    w, h = L["w"], L["h"]
    out = []
    for cls in ("land", "fish", "surf", "double"):
        if cls == "double":
            # (land where a double battle's four all stand clear, as measured, or the nearest to it: open
            # ground under all of them where the map has it, else under the most)
            runs = [dict(r, cls=cls) for r in L["runs"] if r["cls"] == "land" and (cover or {}).get(
                (L["name"], "hidden", math.floor(r["pf"][0]), math.floor(r["pf"][1])), 1) <= WORST]
        else:
            runs = [r for r in L["runs"] if r["cls"] == cls]

        def inside(pt):
            return 0 <= pt[0] < w and 0 <= pt[1] < h
        runs = [r for r in runs if inside(r["pf"]) and inside(r["ef"])]
        if not runs:
            continue
        if cover:
            # (hidden behind something of SuperVoxel69's: none of those, or where all are the least)
            hid = [cover.get((L["name"], cls, math.floor(r["pf"][0]), math.floor(r["pf"][1])), 0) for r in runs]
            most = max(HIDDEN, min(hid))
            seen = [r for r, c in zip(runs, hid) if c <= most]
            # (a fishing or surfing spot partly hidden before none at all)
            if cls not in ("fish", "surf") or max(r["tier"] for r in seen) >= MIN_TIER_WATER:
                runs = seen
        top = max(r["tier"] for r in runs)
        if cls in ("fish", "surf") and top < MIN_TIER_WATER:
            continue
        runs = [r for r in runs if r["tier"] == top]
        # one per spot: the player's Pokemon's cell names it; kept with the cell nearest it
        spots = {}
        for r in runs:
            key = (math.floor(r["pf"][0]), math.floor(r["pf"][1]))
            near = abs(r["dx"]) + abs(r["dz"])
            have = spots.get(key)
            if have is None or near < abs(have["dx"]) + abs(have["dz"]) or (
                    near == abs(have["dx"]) + abs(have["dz"]) and r["q"] > have["q"]):
                spots[key] = r
        ranked = sorted(spots.values(), key=lambda r: -r["q"])
        best = ranked[0]["q"]
        kept = []
        for r in ranked:
            if r["q"] < best - MARGIN:
                break
            if all(math.dist(r["pf"], k["pf"]) >= SPACING for k in kept):
                kept.append(r)
        # (coverage: the cells searched from still far from every spot, the best found from them;
        # a cell whose own spot is kept, or lies close to one kept, is served however far it is)
        def keyOf(r):
            return (math.floor(r["pf"][0]), math.floor(r["pf"][1]))
        served = set(keyOf(k) for k in kept)

        def far(run):
            if keyOf(run) in served:
                return False
            here = (run["x"] + 0.5, run["y"] + 0.5)
            return all(math.dist(here, k["pf"]) > COVER for k in kept)
        while True:
            open_runs = [r for r in runs if far(r)]
            if not open_runs:
                break
            r = spots[keyOf(max(open_runs, key=lambda r: r["q"]))]
            served.add(keyOf(r))
            if all(math.dist(r["pf"], k["pf"]) >= SPACING / 2 for k in kept):
                kept.append(r)
        for r in kept:
            r["poor"] = r["q"] < best - POOR
        out.extend(kept)
    return out


def main(argv):
    paths, dest, pack, covers = [], None, None, []
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            dest = argv[i + 1]
            i += 2
        elif argv[i] == "--pack":
            pack = argv[i + 1]
            i += 2
        elif argv[i] == "--cover":
            covers.append(argv[i + 1])
            i += 2
        else:
            paths.append(argv[i])
            i += 1
    lines, packed = [], ["WVSP %d" % VERSION]
    total = 0
    cover = read_cover(covers)
    for L in read(paths):
        kept = [] if seabed(L["name"]) else pick(L, cover)
        if kept:
            packed.append("L %s %d %d" % (L["name"], L["w"], L["h"]))
            for r in kept:
                if r["hash"] == "-":
                    raise SystemExit("%s: a spot with no window hash" % L["name"])
                seen = "hidden" if r["cls"] == "double" else r["cls"]
                hid = cover.get((L["name"], seen, math.floor(r["pf"][0]), math.floor(r["pf"][1])), 0)
                packed.append("P %s %d %d %d %d %s %d %s %.9g %.9g %s%s" % (
                    r["cls"], r["x"], r["y"], r["dx"], r["dz"], r["tyText"], r["tier"], r["frameHText"],
                    r["pf"][0], r["pf"][1], r["hash"], " H" if hid > WORST else " P" if r["poor"] else ""))
        lines.append("L %s %s %s %d %d" % (L["name"], L["map"], L["fp"], L["w"], L["h"]))
        for r in kept:
            lines.append("P %s %d %d %d %d %.9g %d %.9g %.6g %.9g %.9g %.9g %.9g" % (
                r["cls"], r["x"], r["y"], r["dx"], r["dz"], r["ty"], r["tier"], r["frameH"], r["q"],
                r["pf"][0], r["pf"][1], r["ef"][0], r["ef"][1]))
        total += len(kept)
        summary = ", ".join("%s %s@%d,%d q%.1f" % (r["cls"], "t%d" % r["tier"], math.floor(r["pf"][0]),
                                                   math.floor(r["pf"][1]), r["q"]) for r in kept)
        print("%-40s %3dx%-3d %d: %s" % (L["name"], L["w"], L["h"], len(kept), summary))
    print("%d spots" % total)
    if dest:
        with open(dest, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(lines) + "\n")
    if pack:
        raw = ("\n".join(packed) + "\n").encode("ascii")
        z = zlib.compress(raw, 9)
        with open(pack, "wb") as f:
            f.write(z)
        print("packed: %d bytes, %d compressed" % (len(raw), len(z)))


if __name__ == "__main__":
    main(sys.argv[1:])
