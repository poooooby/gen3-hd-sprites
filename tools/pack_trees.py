#!/usr/bin/env python3
"""Pack Emerald 3DS's tree artwork (3ds_port/assets/voxel/trees/*.png, by Zallax and
contributors, CC BY-NC-SA 4.0) into assets/scene/trees.png, at the places its own packer
(3ds_port/scripts/gen_voxel_trees.py) puts them, so src/scene/trees.lua's texel coordinates are
the port's own. Here a plain 128x256 RGBA image, top row first (the port's is the 3DS's
Morton-tiled RGBA5551, its top row v = 1).

Much of that artwork is the game's own drawing: the crowns are its metatiles' pixels, the
grounds its grass, sand and rock with the port's shadows and stumps painted over. Those pixels
are not shipped. Each is taken off the player's cartridge when the scene builds the atlas
(src/scene/init.lua), from a metatile of one of the game's tileset pairs; what ships is the
port's own painting, plus where to read the rest:

  * assets/scene/trees.png: the port's art with every pixel the game supplies cleared;
  * assets/scene/trees_from.png: for each of those pixels the entry it is read from (its red
    channel, 1-255; 0 none);
  * src/scene/trees_game.lua: the entries ({ tileset, metatile, layer (0 its lower layer as the
    engine draws it, 1 its upper), x and y of a 16x16 lattice the metatile repeats on }, and a
    recolouring for the ashen trees, the General tree's crowns in Lavaridge's colours) and each
    piece's rect and a checksum of what the game should supply, so a piece read wrong (another
    game, a hack) is left out rather than drawn wrong.

Where a pixel comes from is found by matching: blocks of a piece against every metatile of the
pairs below (a block is taken from the metatile that reproduces most of it, at least a quarter),
then the piece's ground against the metatiles tiled across it (chosen on the piece's edge, which
is ground alone, and taking only the colours that matched there). Only exact matches are taken
(to the 5-bit colour the port packs), so the rebuilt atlas is the port's own, pixel for pixel.

    python tools/pack_trees.py <emerald-3ds checkout> <tree_tiles.json>

tree_tiles.json is the game's metatiles as the engine draws them, written by
tests/drivers/tree_tiles.lua (ROM-derived: keep it out of the repo). Takes a few minutes.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

DIM, HEIGHT = 128, 256
# the port's art and its place in the atlas; the secondary tileset whose pair it is matched in
SOURCES = (("tree_crown.png", (32, 36), (0, 0), "petalburg"),
           ("tree_trunk.png", (32, 32), (32, 0), "petalburg"),
           ("tree_small_crown.png", (16, 32), (32, 32), "petalburg"),
           ("tree_small_trunk.png", (16, 16), (48, 32), "petalburg"),
           ("tree_2_small_crown.png", (16, 32), (64, 0), "dewford"),
           ("tree_2_small_trunk.png", (16, 16), (80, 0), "dewford"),
           ("tree_small_trunk_jungle.png", (16, 16), (48, 48), "fortree"),
           ("tree_small_trunk_grass_road.png", (16, 16), (80, 16), "mauville"),
           ("tree_small_trunk_volcan.png", (16, 16), (64, 32), "lavaridge"),
           ("tree_crown_base_floor.png", (32, 32), (96, 0), "petalburg"),
           ("tree_crown_base.png", (32, 32), (0, 64), "petalburg"),
           ("tree_crown_base_open.png", (32, 32), (32, 64), "petalburg"),
           ("tree_crown_mossdeep.png", (32, 32), (64, 64), "mossdeep"),
           ("tree_north_crown.png", (32, 32), (96, 64), "fallarbor"),
           ("tree_base_mossdeep.png", (32, 16), (64, 96), "mossdeep"),
           ("tree_base_water_mossdeep.png", (32, 16), (96, 96), "mossdeep"),
           ("tree_north_base_rock.png", (32, 16), (0, 96), "fallarbor"),
           ("tree_north_base_ash.png", (32, 16), (32, 96), "fallarbor"),
           ("tall_grass.png", (16, 32), (80, 32), "fortree"),
           ("tall_grass_floor.png", (16, 16), (96, 32), "lavaridge"),
           ("tree_small_trunk_access.png", (16, 16), (112, 32), "rustboro"),
           # Jagged Pass and Mt Chimney: the ashen trees, and the General's large tree on Jagged
           # Pass's soil (the port's trees recoloured); Ever Grande's small trunk on its grass
           ("tree_crown_ash.png", (32, 36), (0, 128), "petalburg"),
           ("tree_trunk_ash.png", (32, 32), (32, 128), "lavaridge"),
           ("tree_trunk_soil.png", (32, 32), (64, 128), "lavaridge"),
           ("tree_small_crown_ash.png", (16, 32), (96, 128), "petalburg"),
           ("tree_small_trunk_ash.png", (16, 16), (112, 128), "lavaridge"),
           ("tree_small_trunk_evergrande.png", (16, 16), (112, 144), "evergrande"),
           # Mossdeep's large round tree (3x3) and its 2x2 on the sand
           ("tree_crown_mossdeep_large.png", (48, 48), (0, 176), "mossdeep"),
           ("tree_base_mossdeep_large.png", (48, 16), (48, 176), "mossdeep"),
           ("tree_base_sand_mossdeep.png", (32, 16), (48, 192), "mossdeep"),
           # the secret base's shrub (Route 119, 120)
           ("shrub_crown.png", (48, 32), (0, 224), "fortree"),
           ("shrub_crown_open.png", (16, 32), (48, 224), "fortree"),
           ("shrub_floor.png", (48, 16), (64, 112), "fortree"),
           # Dewford's and Birth Island's large tree (3x3)
           ("tree_crown_birth_large.png", (48, 48), (80, 192), "dewford"),
           ("tree_base_birth_large.png", (64, 16), (0, 112), "dewford"))
# the port's recolourings of another piece (its colours a function of the other's): read as that
# piece is, through the recolouring
RECOLOUR = {"tree_crown_ash.png": "tree_crown.png", "tree_small_crown_ash.png": "tree_small_crown.png"}
# a layout drawn with each pair (the scene reads the pair off it in the game being played)
LAYOUTS = {"petalburg": "LAYOUT_PETALBURG_CITY", "mossdeep": "LAYOUT_MOSSDEEP_CITY",
           "dewford": "LAYOUT_DEWFORD_TOWN", "fortree": "LAYOUT_FORTREE_CITY",
           "mauville": "LAYOUT_MAUVILLE_CITY", "lavaridge": "LAYOUT_LAVARIDGE_TOWN",
           "rustboro": "LAYOUT_RUSTBORO_CITY", "fallarbor": "LAYOUT_FALLARBOR_TOWN",
           "evergrande": "LAYOUT_EVER_GRANDE_CITY"}
BLOCK_SHARE, GROUND_SHARE, GROUNDS = 0.25, 0.5, 3


def five(a):
    return (a[..., 0] >> 3) << 10 | (a[..., 1] >> 3) << 5 | (a[..., 2] >> 3)


class Tiles:
    """The game's metatiles: keys 'sec:mid', each layer 256 15-bit colours (-1 clear)."""

    def __init__(self, path):
        data = json.loads(Path(path).read_text())
        self.keys, under, over = [], [], []
        for sec in LAYOUTS:
            for mid, (lo, hi) in sorted(data[sec].items(), key=lambda t: int(t[0])):
                self.keys.append((sec, int(mid)))
                under.append(lo)
                over.append(hi)
        self.under, self.over = np.array(under), np.array(over)
        self.index = {k: i for i, k in enumerate(self.keys)}

    def of(self, sec):
        return np.array([i for i, k in enumerate(self.keys) if k[0] == sec])


def load(path):
    a = np.array(Image.open(path).convert("RGBA")).astype(int)
    a[..., 3] = np.where(a[..., 3] >= 128, 255, 0)
    return a, np.where(a[..., 3] > 0, five(a), -2)


def blocks(T, A, pool, aligns=None):
    """The 16x16 blocks of A (on the lattice that takes most) each matched to its best metatile:
    [(key, bx, by, lower mask, upper mask)], the lattice."""
    h, w = A.shape
    CU, CH = T.under[pool], T.over[pool]
    best = None
    for oy, ox in aligns or [(y, x) for y in range(16) for x in range(16)]:
        got, tot = [], 0
        for by in range(-oy, h, 16):
            for bx in range(-ox, w, 16):
                blk = np.full((16, 16), -2)
                y0, y1, x0, x1 = max(by, 0), min(by + 16, h), max(bx, 0), min(bx + 16, w)
                blk[y0 - by:y1 - by, x0 - bx:x1 - bx] = A[y0:y1, x0:x1]
                f = blk.ravel()
                op = f >= 0
                n = int(op.sum())
                if n == 0:
                    continue
                mu, mh = (CU == f) & op, (CH == f) & op
                sc = (mu | mh).sum(1)
                i = int(sc.argmax())
                if sc[i] >= BLOCK_SHARE * n:
                    got.append((T.keys[pool[i]], bx, by, mu[i].reshape(16, 16), (mh[i] & ~mu[i]).reshape(16, 16)))
                    tot += int(sc[i])
        if best is None or tot > best[0]:
            best = (tot, got, (oy, ox))
    return best[1], best[2]


def tiled(t, h, w, oy, ox):
    return np.roll(np.roll(np.tile(t, (h // 16 + 2, w // 16 + 2)), -oy, 0), -ox, 1)[:h, :w]


def ground(T, A, need, pool):
    """The metatile layer that, tiled across A, matches most of its edge still needed: (edge
    matches, key, layer, oy, ox, mask of the pixels it supplies), or None."""
    h, w = A.shape
    edge = np.zeros((h, w), bool)
    edge[:2, :] = edge[-2:, :] = edge[:, :2] = edge[:, -2:] = True
    edge &= need
    ne = int(edge.sum())
    if ne < 16:
        return None
    best = None
    for i in pool:
        for layer, arr in ((0, T.under[i]), (1, T.over[i])):
            t = arr.reshape(16, 16)
            if (t < 0).any():
                continue
            for oy in range(16):
                for ox in range(16):
                    same = tiled(t, h, w, oy, ox) == A
                    b = int((same & edge).sum())
                    if best is None or b > best[0]:
                        colours = np.unique(A[same & edge])
                        best = (b, T.keys[i], layer, oy, ox, same & need & np.isin(A, colours))
    if best is None or best[0] < max(16, GROUND_SHARE * ne):
        return None
    return best


def main():
    root = Path(sys.argv[1]) / "3ds_port/assets/voxel/trees"
    T = Tiles(sys.argv[2])
    repo = Path(__file__).resolve().parents[1]
    every = np.arange(len(T.keys))
    entries, entry_of = [], {}

    def entry(key):
        if key not in entry_of:
            if len(entries) == 255:
                raise SystemExit("more than 255 entries")
            entries.append(key)
            entry_of[key] = len(entries)
        return entry_of[key]

    atlas = np.zeros((HEIGHT, DIM, 4), np.uint8)
    sel = np.zeros((HEIGHT, DIM), np.uint8)
    maps, pieces = {}, []
    for name, size, (px, py), sec in SOURCES:
        a, A = load(root / name)
        if (A.shape[1], A.shape[0]) != size:
            raise SystemExit(f"{name}: expected {size}, got {A.shape[::-1]}")
        h, w = A.shape
        src, recolour = A, None
        if name in RECOLOUR:
            _, src = load(root / RECOLOUR[name])
            recolour = {}
            for x, y in zip(src.ravel(), A.ravel()):
                if x >= 0 and recolour.setdefault(int(x), int(y)) != y:
                    raise SystemExit(f"{name}: not a recolouring of {RECOLOUR[name]}")
            maps[name] = recolour
        tag = name if recolour else ""
        S = np.zeros((h, w), int)
        own = T.of(sec)
        _, lattice = blocks(T, src, own)
        got, _ = blocks(T, src, every, [lattice])
        for (bsec, mid), bx, by, mu, mh in got:
            for layer, mask in ((0, mu), (1, mh)):
                if not mask.any():
                    continue
                e = entry((bsec, mid, layer, (px + bx) % 16, (py + by) % 16, tag))
                for yy in range(16):
                    for xx in range(16):
                        y, x = by + yy, bx + xx
                        if 0 <= y < h and 0 <= x < w and mask[yy, xx] and S[y, x] == 0:
                            S[y, x] = e
        for _ in range(GROUNDS):
            need = (src >= 0) & (S == 0)
            if need.sum() < 32:
                break
            g = ground(T, src, need, own)
            if g is None:
                break
            _, (gsec, mid), layer, oy, ox, mask = g
            # (tiled: the piece's pixel x reads the metatile's (x + ox) % 16, so atlas column X
            # reads (X - (px - ox)) % 16)
            S[mask & (S == 0)] = entry((gsec, mid, layer, (px - ox) % 16, (py - oy) % 16, tag))
        region = a.copy()
        region[S > 0] = 0
        atlas[py:py + h, px:px + w] = region.astype(np.uint8)
        sel[py:py + h, px:px + w] = S
        pieces.append((name, px, py, w, h))
        left = int(((A >= 0) & (S == 0)).sum())
        print(f"{name:34s} {int((A >= 0).sum()) - left:5d} from the game, {left:4d} shipped")

    # check: the atlas rebuilt as the scene rebuilds it is the port's, and each piece's checksum
    names = [n for n, *_ in SOURCES]
    sums = []
    for name, px, py, w, h in pieces:
        a, A = load(root / name)
        s = 0
        for y in range(py, py + h):
            for x in range(px, px + w):
                e = sel[y, x]
                if not e:
                    continue
                esec, mid, layer, ex, ey, tag = entries[e - 1]
                i = T.index[(esec, mid)]
                v = int((T.under if layer == 0 else T.over)[i][((y - ey) % 16) * 16 + (x - ex) % 16])
                if v < 0:
                    raise SystemExit(f"{name}: a clear pixel taken at {x},{y}")
                s = (s * 31 + v + 1) % 2147483647
                if tag:
                    v = maps[tag][v]
                if v != A[y - py, x - px]:
                    raise SystemExit(f"{name}: rebuilt wrong at {x},{y}")
        sums.append(s)

    Image.fromarray(atlas, "RGBA").save(repo / "assets/scene/trees.png")
    Image.fromarray(sel, "L").save(repo / "assets/scene/trees_from.png")
    lines = ["-- Hoenn's tree art read off the player's cartridge (generated by tools/pack_trees.py: see",
             "-- there; don't edit). layouts: a layout drawn with each tileset pair the art is read from;",
             "-- entries[i] (assets/scene/trees_from.png's red channel i): { tileset, metatile, layer (0",
             "-- the lower as the engine draws it, 1 the upper), lattice x, y, recolouring or nil };",
             "-- recolour[name]: { [15-bit colour] = 15-bit colour }; pieces: { x, y, w, h, checksum } of",
             "-- the 15-bit colours read for the piece, row by row (s = (s * 31 + c + 1) % 2147483647).",
             "return {", "  layouts = {"]
    for sec, lay in LAYOUTS.items():
        lines.append(f'    {sec} = "{lay}",')
    lines += ["  },", "  entries = {"]
    for esec, mid, layer, ex, ey, tag in entries:
        rc = f', "{tag[:-4]}"' if tag else ""
        lines.append(f'    {{ "{esec}", 0x{mid:03X}, {layer}, {ex}, {ey}{rc} }},')
    lines += ["  },", "  recolour = {"]
    for tag, m in maps.items():
        pairs = ", ".join(f"[{k}] = {v}" for k, v in sorted(m.items()))
        lines.append(f'    ["{tag[:-4]}"] = {{ {pairs} }},')
    lines += ["  },", "  pieces = {"]
    for (name, px, py, w, h), s in zip(pieces, sums):
        lines.append(f"    {{ {px}, {py}, {w}, {h}, {s} }},   -- {name[:-4]}")
    lines += ["  },", "}", ""]
    (repo / "src/scene/trees_game.lua").write_bytes("\r\n".join(lines).encode())
    print("wrote assets/scene/trees.png, assets/scene/trees_from.png, src/scene/trees_game.lua;",
          len(entries), "entries")


if __name__ == "__main__":
    main()
