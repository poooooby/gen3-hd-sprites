-- Battle stages worked out ahead: for every cell of a game's maps a battle may start on, and each
-- way it may start there (its `want`: a wild battle, fishing, a trainer seen facing each way,
-- surfing), where Stage.search stands it - read here instead of searching, for a battle drawn in
-- another mod's world (Papermon's: Scene.forBattle's stageOnly, src/scene/init.lua), which then
-- needs nothing of our world at all. Made by tests/drivers/stage_table.lua (STAGE_MODE=generate)
-- and packed by tools/stage_pack.py; the stages are the search's own, numbers only (no tiles, no
-- pixels).
--
-- The file (little-endian; zlib-compressed whole, as love.data.compress makes it):
--   "WVST" u8 version  u16 layouts
--   per layout: u8 name length, name, u32 fingerprint (FNV-1a of its grid bytes and tileset
--     pair, as World holds them), u16 width, u32 first record, u32 records, u16 cells set, then
--     each cell its map's scripts set as it loads (the Game Corner's poster over the stairs) and
--     the metatile it was set to (u32 cell, u16 metatile): the stages were searched over them
--   u32 N records, each layout's sorted by key, in columns (a column of a many-byte number in
--   byte planes, its low bytes first: what squeezes best), record i of N:
--     key: u32 (cell * 32 + want; cell y * width + x, want player kind * 5 + enemy kind)
--     dx, dz: i8 (the target's whole cells off the one that stands the player's Pokemon on the
--       player's cell), tier: u8 (NONE: no stage fits), ty, frameH: i16 * 256 (tiles)
--   (the search's score and lack, only for the stats, are not kept)
--
-- deps = { decompress = function(bytes) -> string } (love.data.decompress's zlib; nil: raw).

return function(deps)
  deps = deps or {}
  local floor, byte = math.floor, string.byte
  local Stages = { VERSION = 2, NONE = 255 }
  -- the kinds a want names (src/scene/init.lua STAND), "-" none
  Stages.KIND = { ["-"] = 0, grass = 1, sand = 2, water = 3, floor = 4 }

  local body, layouts, N

  local function u16(s, o) local a, b = byte(s, o, o + 1); return a + b * 256 end
  local function u32(s, o) local a, b, c, d = byte(s, o, o + 3); return a + b * 256 + c * 65536 + d * 16777216 end
  local function i8(v) return v >= 128 and v - 256 or v end

  --- Read a table's bytes. Returns true, or false and why.
  function Stages.load(bytes)
    body, layouts = nil, nil
    if type(bytes) ~= "string" then return false, "no table" end
    if bytes:sub(1, 4) ~= "WVST" and deps.decompress then
      local ok, raw = pcall(deps.decompress, bytes)
      if not ok then return false, "not a table: " .. tostring(raw) end
      bytes = raw
    end
    if bytes:sub(1, 4) ~= "WVST" then return false, "not a table" end
    if byte(bytes, 5) ~= Stages.VERSION then return false, "version " .. tostring(byte(bytes, 5)) end
    local n = u16(bytes, 6)
    local o = 8
    local L = {}
    for _ = 1, n do
      local len = byte(bytes, o)
      local name = bytes:sub(o + 1, o + len)
      o = o + 1 + len
      local e = { fp = u32(bytes, o), w = u16(bytes, o + 4), first = u32(bytes, o + 6), n = u32(bytes, o + 10) }
      local sets = u16(bytes, o + 14)
      o = o + 16
      if sets > 0 then
        e.set = {}
        for _ = 1, sets do
          e.set[u32(bytes, o)] = u16(bytes, o + 4)
          o = o + 6
        end
      end
      L[name] = e
    end
    N = u32(bytes, o)
    if #bytes < o + 4 + N * 11 - 1 then return false, "cut short" end
    body, layouts = bytes, L
    Stages.base = o + 4
    return true
  end

  --- Whether the table holds layout `name` as `fp` (its fingerprint now): its stages hold there.
  function Stages.knows(name, fp)
    local L = layouts and layouts[name]
    return L ~= nil and L.fp == fp
  end

  --- The metatile the table's stages saw at cell (x, y) of layout `name` as its own map (the
  --- battle's): one its scripts set as it loads, else nil (the layout's own).
  function Stages.setAt(name, x, y)
    local L = layouts and layouts[name]
    return L and L.set and L.set[y * L.w + x] or nil
  end

  --- The stage at cell (x, y) of layout `name` for a want of kinds `player`, `enemy` ("-" or nil:
  --- none): nil (not in the table), false (no stage fits there), or
  --- { dx, dz, tier, ty, frameH } (a table reused by the next call).
  local rec = {}
  -- (column `c`'s record i: its `n` byte planes, starting `at` records in)
  local function plane(at, i, n)
    local o, v, m = Stages.base + at * N + i, 0, 1
    for _ = 1, n do
      v = v + byte(body, o) * m
      o, m = o + N, m * 256
    end
    return v
  end
  local function s16(v) return v >= 32768 and v - 65536 or v end
  function Stages.lookup(name, x, y, player, enemy)
    local L = layouts and layouts[name]
    if not L then return nil end
    local pk, ek = Stages.KIND[player or "-"], Stages.KIND[enemy or "-"]
    if not (pk and ek) then return nil end
    local key = (y * L.w + x) * 32 + pk * 5 + ek
    local lo, hi = L.first, L.first + L.n - 1
    while lo <= hi do
      local mid = floor((lo + hi) / 2)
      local k = plane(0, mid, 4)
      if k == key then
        local tier = plane(6, mid, 1)
        if tier == Stages.NONE then return false end
        rec.dx, rec.dz, rec.tier = i8(plane(4, mid, 1)), i8(plane(5, mid, 1)), tier
        rec.ty, rec.frameH = s16(plane(7, mid, 2)) / 256, s16(plane(9, mid, 2)) / 256
        return rec
      elseif k < key then
        lo = mid + 1
      else
        hi = mid - 1
      end
    end
    return nil
  end

  --- (the same fingerprint as the table's: FNV-1a over a layout's grid bytes and its pair's name)
  function Stages.fingerprint(grid, pair)
    local bit = bit or require("bit")
    local h = 2166136261
    local s = tostring(grid) .. tostring(pair)
    for i = 1, #s do h = bit.band(bit.bxor(h, byte(s, i)) * 16777619, 0xFFFFFFFF) end
    return h % 4294967296
  end

  function Stages.loaded() return body ~= nil end

  return Stages
end
