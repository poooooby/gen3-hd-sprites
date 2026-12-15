-- What Emerald 3DS's relief generator reads off a layout's drawing (Battle Scene: Overworld): its
-- metatiles composed as the GBA composes them, layer by layer, from the tilesets' own data (the
-- 4bpp tiles, the 16-colour palettes, the 8 tile entries of each metatile), and the few bits of
-- Python the generator's output depends on, reproduced exactly: CPython's set order (which a
-- tie between equally common colours falls to), its compensated float sum and its round.
--
-- Adapted from Emerald 3DS (3ds_port/scripts/voxel_building.py LayoutArt, dump_region_art.py,
-- voxel_art.py Pair, gen_voxel_relief.py's commonest / set_order / alias_of / AliasArt; by Zallax
-- and contributors, CC BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds; see LICENSE).
-- Changes here: written in Lua, over the cartridge's tileset data as the engine's cache keeps it
-- (pret builds the same bytes) instead of pret's files. LuaJIT only (64-bit integers for the hash).
--
-- Plain Lua. A tileset: { name ("gTileset_General"), tiles (4bpp bytes, a string), palettes
-- (sixteen palettes of sixteen colours, each r * 65536 + g * 256 + b, 0-based), metatiles (8 u16
-- tile entries a metatile, a string), attributes (an attribute a metatile, a string), family (its
-- tileset family, src/scene/family.lua: where the primary's tiles, metatiles and palettes end and
-- how an attribute reads; without one, Emerald's) }. A colour is the integer r * 65536 + g * 256 + b
-- throughout.

local bit = require("bit")
local band, bor, bxor, rshift, lshift = bit.band, bit.bor, bit.bxor, bit.rshift, bit.lshift
local floor = math.floor

local Art = {}

Art.NUM_PRIMARY = 512     -- (Emerald's: a pair's own is pair.NUM_PRIMARY)
local MAGENTA = 255 * 65536 + 0 * 256 + 255

-- ── Python, exactly ──────────────────────────────────────────────────────────

local P1 = 11400714785074694791ULL
local P2 = 14029467366897019727ULL
local P5 = 2870177450012600261ULL
local ALL = 0xFFFFFFFFFFFFFFFFULL

--- hash(n) of a small int, as an unsigned 64-bit value (Python's -1 is -2).
local function hashInt(v)
  if v == -1 then v = -2 end
  return 0ULL + v
end
Art.hashInt = hashInt

--- hash(tuple of small ints) as 64-bit CPython computes it (xxHash lanes), unsigned.
local function hashTuple(items, n)
  local acc = P5
  for i = 1, n do
    acc = acc + hashInt(items[i]) * P2
    acc = bor(lshift(acc, 31), rshift(acc, 33))
    acc = acc * P1
  end
  acc = acc + bxor(0ULL + n, bxor(P5, 3527539ULL))
  if acc == ALL then return 1546275796ULL end
  return acc
end
Art.hashTuple = hashTuple

local rgbTmp = {}
--- hash((r, g, b)) of a colour key.
-- (a colour's hash, once: there are few colours, and every 64-bit operation allocates)
local rgbHashes = {}
function Art.hashRGB(c)
  local h = rgbHashes[c]
  if h then return h end
  rgbTmp[1], rgbTmp[2], rgbTmp[3] = floor(c / 65536), floor(c / 256) % 256, c % 256
  h = hashTuple(rgbTmp, 3)
  rgbHashes[c] = h
  return h
end

local function insertClean(tbl, mask, key, h)
  local perturb = h
  local i = tonumber(band(perturb, mask))
  while true do
    if tbl[i] == nil then
      tbl[i] = { h, key }
      return
    end
    if i + 9 <= mask then
      for j = i + 1, i + 9 do
        if tbl[j] == nil then
          tbl[j] = { h, key }
          return
        end
      end
    end
    perturb = rshift(perturb, 5)
    i = tonumber(band(0ULL + i * 5 + 1 + perturb, 0ULL + mask))
  end
end

--- list(set(seq)) as 64-bit CPython orders it; hashOf(key) -> its hash (unsigned 64-bit).
function Art.setOrder(seq, hashOf)
  -- (only the distinct keys, in the order they first come: a key met again finds its own slot and
  -- changes nothing, so the table, and the order, are the same - without hashing every repeat)
  local distinct, seen = {}, {}
  for _, key in ipairs(seq) do
    if not seen[key] then seen[key] = true; distinct[#distinct + 1] = key end
  end
  local mask, tbl, used = 7, {}, 0
  for _, key in ipairs(distinct) do
    local h = hashOf(key)
    local perturb = h
    local i = tonumber(band(perturb, 0ULL + mask))
    local slot
    while slot == nil do
      local probes = (i + 9 <= mask) and 9 or 0
      local j = i
      while true do
        local e = tbl[j]
        if e == nil then
          slot = j
          break
        end
        if e[1] == h and e[2] == key then
          slot = -1
          break
        end
        if probes == 0 then break end
        probes = probes - 1
        j = j + 1
      end
      if slot == nil then
        perturb = rshift(perturb, 5)
        i = tonumber(band(0ULL + i * 5 + 1 + perturb, 0ULL + mask))
      end
    end
    if slot >= 0 then
      tbl[slot] = { h, key }
      used = used + 1
      if used * 5 >= mask * 3 then
        local size = 8
        local minused = used > 50000 and used * 2 or used * 4
        while size <= minused do size = size * 2 end
        local old, oldMask = tbl, mask
        tbl, mask = {}, size - 1
        for k = 0, oldMask do
          local e = old[k]
          if e then insertClean(tbl, mask, e[2], e[1]) end
        end
      end
    end
  end
  local out = {}
  for k = 0, mask do
    if tbl[k] then out[#out + 1] = tbl[k][2] end
  end
  return out
end

--- max(set(seq), key=seq.count) with 64-bit CPython's tie-break. hashOf: Art.hashRGB for colours,
--- Art.hashInt (the default) for ints.
function Art.commonest(seq, hashOf)
  local counts = {}
  for _, v in ipairs(seq) do counts[v] = (counts[v] or 0) + 1 end
  local best, bn
  for _, v in ipairs(Art.setOrder(seq, hashOf or hashInt)) do
    if not bn or counts[v] > bn then best, bn = v, counts[v] end
  end
  return best
end

--- sum() of Python floats (3.12+: Neumaier's compensated sum), of a list of numbers that are all
--- floats.
function Art.fsum(list, n)
  n = n or #list
  if n == 0 then return 0 end
  local f, c = list[1], 0.0
  for i = 2, n do
    local x = list[i]
    local t = f + x
    if math.abs(f) >= math.abs(x) then c = c + ((f - t) + x) else c = c + ((x - t) + f) end
    f = t
  end
  if c ~= 0 and c == c and c ~= math.huge and c ~= -math.huge then f = f + c end
  return f
end

--- sum() of Python numbers some of which are ints: values[i], isFloat[i]. Returns the sum and
--- whether it is a float. (An int prefix sums exactly; past the first float, ints are added
--- plainly and floats compensated.)
function Art.mixedSum(values, isFloat, n)
  n = n or #values
  local i, isum = 1, 0
  while i <= n and not isFloat[i] do
    isum = isum + values[i]
    i = i + 1
  end
  if i > n then return isum, false end
  local f, c = isum + values[i], 0.0
  for k = i + 1, n do
    local x = values[k]
    if isFloat[k] then
      local t = f + x
      if math.abs(f) >= math.abs(x) then c = c + ((f - t) + x) else c = c + ((x - t) + f) end
      f = t
    else
      f = f + x
    end
  end
  if c ~= 0 and c == c and c ~= math.huge and c ~= -math.huge then f = f + c end
  return f, true
end

--- round(x) of a Python float: to the nearest int, ties to even.
function Art.round(x)
  local f = floor(x)
  local d = x - f
  if d > 0.5 then return f + 1 end
  if d < 0.5 then return f end
  return (f % 2 == 0) and f or f + 1
end

-- ── tilesets ─────────────────────────────────────────────────────────────────

local function u16(s, i) return s:byte(i + 1) + s:byte(i + 2) * 256 end
Art.u16 = u16

--- A tileset's sixteen palettes from its GBA colours (palettes.bin: BGR555, a u16 a colour), each
--- channel as pret reads it (c * 255 // 31).
function Art.palettes(bin)
  local out = {}
  for p = 0, 15 do
    local pal = {}
    for i = 0, 15 do
      local o = (p * 16 + i) * 2
      if bin and o + 2 <= #bin then
        local v = u16(bin, o)
        local r, g, b = band(v, 31), band(rshift(v, 5), 31), band(rshift(v, 10), 31)
        pal[i] = floor(r * 255 / 31) * 65536 + floor(g * 255 / 31) * 256 + floor(b * 255 / 31)
      else
        pal[i] = MAGENTA
      end
    end
    out[p] = pal
  end
  return out
end

--- A primary/secondary pair's drawing: Art.pair(primary, secondary) (tilesets as above).
function Art.pair(pt, st)
  st = st or pt
  local P = { primary = pt, secondary = st, _sub = {}, _sub2 = {}, _cells = {}, _layers = {} }
  -- (the family's cuts: Emerald's 512 / 512 / 6 and u16 attributes without one)
  local F = pt.family
  local NT, NM, NPAL = F and F.primaryTiles or 512, F and F.primaryMetatiles or 512, F and F.primaryPals or 6
  P.NUM_PRIMARY, P.family = NM, F
  -- an 8x8 block: { [k] = colour, [64 + k] = colour index }, row major, or nil (pret's Pair:
  -- unreadable); `magenta` as Tilesets.subtile has it (magenta, index 0)
  local function readSubtile(tileId, palId, magenta)
    local ts = tileId < NT and pt or st
    local loc = tileId < NT and tileId or tileId - NT
    local base = loc * 32
    if base + 32 > #ts.tiles then
      if not magenta then return nil end
      local out = {}
      for k = 0, 63 do out[k], out[64 + k] = MAGENTA, 0 end
      return out
    end
    local pal = (palId < NPAL and pt or st).palettes[palId]
    if not pal then
      if not magenta then return nil end
      pal = {}
      for i = 0, 15 do pal[i] = MAGENTA end
    end
    local out = {}
    for y = 0, 7 do
      for x = 0, 7 do
        local packed = ts.tiles:byte(base + y * 4 + floor(x / 2) + 1)
        local idx = (x % 2 == 1) and rshift(packed, 4) or band(packed, 15)
        out[y * 8 + x], out[64 + y * 8 + x] = pal[idx], idx
      end
    end
    return out
  end
  --- The 8 tile entries of metatile m, or nil past its table.
  function P.entries(m)
    local ts = m < NM and pt or st
    local i = m < NM and m or m - NM
    if (i + 1) * 16 > #ts.metatiles then return nil end
    local e = {}
    for k = 0, 7 do e[k] = u16(ts.metatiles, i * 16 + k * 2) end
    return e
  end
  --- Its attribute (Emerald's a u16, its behaviour the low byte; FireRed's a u32).
  function P.attribute(m)
    local ts = m < NM and pt or st
    local i = m < NM and m or m - NM
    if F then return F.attribute(ts.attributes, i) end
    if not ts.attributes or (i + 1) * 2 > #ts.attributes then return 0 end
    return u16(ts.attributes, i * 2)
  end
  --- Its behaviour (the game's raw value) and layer type.
  function P.behaviour(m)
    local a = P.attribute(m)
    return F and F.behaviour(a) or a % 256
  end
  function P.layer(m)
    local a = P.attribute(m)
    return F and F.layer(a) or floor(a / 4096) % 16
  end
  -- LayoutArt.subtiles(m, layer): four blocks of 64 { colour, index }, flips applied (magenta
  -- where a tile is unreadable)
  local function subtiles(m, layer)
    local key = m * 2 + layer
    local s = P._sub[key]
    if s then return s end
    s = {}
    local e = P.entries(m)
    for q = 0, 3 do
      local entry = e and e[layer * 4 + q]
      local data = entry and readSubtile(band(entry, 0x3FF), band(rshift(entry, 12), 15), true)
      local blk = {}
      if data then
        local fx, fy = band(entry, 0x400) ~= 0, band(entry, 0x800) ~= 0
        for y = 0, 7 do
          for x = 0, 7 do
            local k = (fy and 7 - y or y) * 8 + (fx and 7 - x or x)
            blk[y * 8 + x], blk[64 + y * 8 + x] = data[k], data[64 + k]
          end
        end
      end
      s[q] = blk
    end
    P._sub[key] = s
    return s
  end
  P.subtiles = subtiles
  --- A whole metatile as the ground renderer draws it: 256 colours, row major from 0 (with
  --- lowerOnly, its lower layer alone). The lower layer is opaque (an index 0 pixel shows its
  --- palette's colour 0); the upper is keyed on index 0.
  function P.cellImage(m, lowerOnly)
    local key = m * 2 + (lowerOnly and 1 or 0)
    local img = P._cells[key]
    if img then return img end
    img = {}
    local low, high = subtiles(m, 0), subtiles(m, 1)
    for q = 0, 3 do
      local lo, hi = low[q], high[q]
      for k = 0, 63 do
        local X = (q % 2) * 8 + k % 8
        local Y = floor(q / 2) * 8 + floor(k / 8)
        local i1 = hi[64 + k]
        if i1 and i1 ~= 0 and not lowerOnly then img[Y * 16 + X] = hi[k]
        else img[Y * 16 + X] = lo[k] or 0 end
      end
    end
    P._cells[key] = img
    return img
  end
  --- What one layer draws (voxel_art.Pair.layer_pixels): { [y * 16 + x] = colour }, index 0 left out
  --- (an unreadable tile draws nothing).
  function P.layerPixels(m, layer)
    local key = m * 2 + layer
    local out = P._layers[key]
    if out then return out end
    out = {}
    local e = P.entries(m)
    if e then
      for q = 0, 3 do
        local entry = e[layer * 4 + q]
        local data = readSubtile(band(entry, 0x3FF), band(rshift(entry, 12), 15), false)
        if data then
          local fx, fy = band(entry, 0x400) ~= 0, band(entry, 0x800) ~= 0
          local ox, oy = (q % 2) * 8, floor(q / 2) * 8
          for y = 0, 7 do
            for x = 0, 7 do
              local k = (fy and 7 - y or y) * 8 + (fx and 7 - x or x)
              if data[64 + k] ~= 0 then out[(oy + y) * 16 + ox + x] = data[k] end
            end
          end
        end
      end
    end
    P._layers[key] = out
    return out
  end
  return P
end

--- A layout's drawing (voxel_building.LayoutArt): L = { name, w, h, blocks (0-based u16 list) },
--- over its pair (Art.pair). art.metatile(x, y), art.cellImage(m[, lowerOnly]), art.entries(m),
--- art.primary / art.secondary (tileset names); art.id its name; art.reading (nil: its own
--- colours; an AliasArt's name).
function Art.layoutArt(L, pair)
  local A = { id = L.name, w = L.w, h = L.h, pair = pair, primary = pair.primary.name,
              secondary = pair.secondary.name }
  local blocks, W = L.blocks, L.w
  function A.metatile(x, y) return band(blocks[y * W + x], 0x3FF) end
  A.ownMetatile = A.metatile
  --- The collision map's elevation (0: any).
  function A.elevation(x, y) return floor(blocks[y * W + x] / 4096) % 16 end
  function A.cellImage(m, lowerOnly) return pair.cellImage(m, lowerOnly) end
  function A.entries(m) return pair.entries(m) end
  return A
end

-- The cable car's poles and cable (Route 112, Mt. Chimney), drawn on Lavaridge's upper layer over the
-- mountain: their tiles and palette (voxel_cable.py)
local CABLE_SECONDARY, CABLE_PALETTE = "lavaridge", 8
local CABLE_TILES = {}
for _, t in ipairs({ 521, 522, 537, 538, 553, 554, 569, 570, 768, 769, 784, 785, 786 }) do CABLE_TILES[t] = true end

--- A layout's drawing as the relief reads it (voxel_cable.plain): a pole's or the cable's cell read
--- as the metatile its lower layer alone is drawn as - the most used of them in the layout, the
--- lowest id on a tie. Their models stand there and the relief goes on under them; read with them,
--- the cable's pixels were holes along its line. Any other layout: the art itself.
function Art.plain(art)
  if art.secondary ~= CABLE_SECONDARY then return art end
  local NM = art.pair.NUM_PRIMARY or 512
  local total = NM + floor(#art.pair.secondary.metatiles / 16)
  local count = {}
  for y = 0, art.h - 1 do
    for x = 0, art.w - 1 do
      local m = art.metatile(x, y)
      count[m] = (count[m] or 0) + 1
    end
  end
  local overlays, any = {}, false
  for m in pairs(count) do
    local e = art.entries(m)
    for q = 4, 7 do
      if e and CABLE_TILES[e[q] % 1024] and floor(e[q] / 4096) % 16 == CABLE_PALETTE then overlays[m] = true; any = true end
    end
  end
  if not any then return art end
  local function key(img)
    local t = {}
    for k = 0, 255 do t[k + 1] = img[k] end
    return table.concat(t, ",")
  end
  -- (what each overlay's lower layer draws; then the metatiles drawn so, the most used first)
  local wanted, twins = {}, {}
  for m in pairs(overlays) do
    local k = key(art.cellImage(m, true))
    local l = wanted[k]
    if not l then l = {}; wanted[k] = l end
    l[#l + 1] = m
  end
  local function overlaid(m)
    local e = art.entries(m)
    if not e then return true end
    for q = 4, 7 do
      if CABLE_TILES[e[q] % 1024] and floor(e[q] / 4096) % 16 == CABLE_PALETTE then return true end
    end
    return false
  end
  for m = 0, total - 1 do
    if not overlaid(m) then
      local l = wanted[key(art.cellImage(m))]
      if l and (not l.twin or (count[m] or 0) > (count[l.twin] or 0)) then l.twin = m end
    end
  end
  for _, l in pairs(wanted) do for _, m in ipairs(l) do twins[m] = l.twin end end
  if not next(twins) then return art end
  local A = {}
  for k, v in pairs(art) do A[k] = v end
  function A.metatile(x, y)
    local m = art.metatile(x, y)
    return twins[m] or m
  end
  A.ownMetatile = A.metatile
  return A
end

-- alias_of: the maps whose rock is the General tileset's drawn again in their own colours
Art.ALIAS_TILESETS = { lavaridge = true, fallarbor = true, mossdeep = true }   -- (short names)
Art.ALIAS_LAYOUTS = { LAYOUT_JAGGED_PASS = true, LAYOUT_MT_CHIMNEY = true, LAYOUT_LAVARIDGE_TOWN = true }
Art.ALIAS_TERRACES = { LAYOUT_ROUTE115 = true, LAYOUT_ROUTE114 = true, LAYOUT_ROUTE112 = true,
                       LAYOUT_ROUTE126 = true }
Art.ALIAS_REFERENCE = "LAYOUT_ROUTE116"

-- a tile's drawing without its palette: colours numbered as they come
local function drawingKey(img)
  local lab, n, parts = {}, 0, {}
  for k = 0, 255 do
    local c = img[k]
    local l = lab[c]
    if not l then
      l = n
      lab[c] = l
      n = n + 1
    end
    parts[k + 1] = l
  end
  return table.concat(parts, ",")
end

--- alias_of(lid): ({ own id: General id }, { General id: own id }, { own colour: General colour })
--- of a layout drawn with an ALIAS_TILESETS tileset, else nil. art: its LayoutArt; ref: the
--- reference's (LAYOUT_ROUTE116); roles: the General rock tiles matched (ROCK_TILES | SIDE_WEST |
--- SIDE_EAST | SEA_CAPS | BOULDER, sorted); boulderHeads.
function Art.aliasOf(art, ref, rolesSorted, boulderHeads)
  if not Art.ALIAS_TILESETS[art.secondary] then return nil end
  local known = {}
  local NM = art.pair and art.pair.NUM_PRIMARY or 512
  for _, m in ipairs(rolesSorted) do
    if m < NM then
      local k = drawingKey(ref.cellImage(m))
      if known[k] == nil then known[k] = m end
    end
  end
  local used, order = {}, {}
  for y = 0, art.h - 1 do
    for x = 0, art.w - 1 do
      local m = art.metatile(x, y)
      if not used[m] then
        used[m] = 0
        order[#order + 1] = m
      end
      used[m] = used[m] + 1
    end
  end
  local alias, aliasOrder = {}, {}
  local votes, voteOrder = {}, {}
  for _, m in ipairs(order) do
    if m >= NM then
      local g = known[drawingKey(art.cellImage(m))]
      if g then
        alias[m] = g
        aliasOrder[#aliasOrder + 1] = m
        local a, b = art.cellImage(m), ref.cellImage(g)
        local n = used[m]
        for k = 0, 255 do
          local va = votes[a[k]]
          if not va then
            va = { n = {}, order = {} }
            votes[a[k]] = va
            voteOrder[#voteOrder + 1] = a[k]
          end
          if not va.n[b[k]] then
            va.n[b[k]] = 0
            va.order[#va.order + 1] = b[k]
          end
          va.n[b[k]] = va.n[b[k]] + n
        end
      end
    end
  end
  -- a boulder's head is the boulder only where the map draws it over the boulder's foot
  local kept = {}
  for _, m in ipairs(aliasOrder) do
    local g = alias[m]
    local keep = true
    if boulderHeads[g] then
      local over = 0
      for y = 0, art.h - 2 do
        for x = 0, art.w - 1 do
          if art.metatile(x, y) == m and alias[art.metatile(x, y + 1)] == boulderHeads[g] then over = over + 1 end
        end
      end
      if 2 * over < used[m] then keep = false end
    end
    if keep then kept[#kept + 1] = m else alias[m] = nil end
  end
  if #kept == 0 then return nil end
  local colour = {}
  for _, a in ipairs(voteOrder) do
    local va = votes[a]
    local best, bn
    for _, b in ipairs(va.order) do
      if not bn or va.n[b] > bn then best, bn = b, va.n[b] end
    end
    colour[a] = best
  end
  -- back: by how much each is used, ties as aliased
  local byUse = {}
  for i, m in ipairs(kept) do byUse[i] = m end
  local pos = {}
  for i, m in ipairs(kept) do pos[m] = i end
  table.sort(byUse, function(p, q)
    if used[p] ~= used[q] then return used[p] > used[q] end
    return pos[p] < pos[q]
  end)
  local back = {}
  for _, m in ipairs(byUse) do
    local g = alias[m]
    if back[g] == nil then back[g] = m end
  end
  return { alias = alias, back = back, colour = colour }
end

--- AliasArt: a layout's drawing as the analysis reads it (its secondary tileset's General rock
--- tiles read as the General's ids, its own colours in the General's).
function Art.aliasArt(art, a)
  local A = {}
  local NM = art.pair and art.pair.NUM_PRIMARY or 512
  for k, v in pairs(art) do A[k] = v end
  A.alias = a
  A.reading = art.id
  local cache = {}
  function A.metatile(x, y)
    local m = art.metatile(x, y)
    return a.alias[m] or m
  end
  A.ownMetatile = art.metatile
  function A.cellImage(m, lowerOnly)
    local key = m * 2 + (lowerOnly and 1 or 0)
    local img = cache[key]
    if img then return img end
    img = art.cellImage(m, lowerOnly)
    if m >= NM then
      local out = {}
      for k = 0, 255 do out[k] = a.colour[img[k]] or img[k] end
      img = out
    end
    cache[key] = img
    return img
  end
  return A
end

-- ── caves read as the General's mountain ─────────────────────────────────────
-- A cave's tileset draws its rock with tiles of its own, not the General's recoloured (alias_of
-- finds none), and the top of its rock with the very tiles of its floor: what tells them apart is
-- the collision. So a cave is read cell by cell, blocked cells only, each as the General piece it
-- plays (the terraces then count it as any mountain):
--   drawn as light as the map's floor   a top (TOP), or its rim (RIM) where the cell north of it is
--                                       walked, or a lip starts there; alone, walked round, a
--                                       boulder (LOOSE)
--   drawn darker                        the rock's side, by the run of it the cell is in: down a
--                                       column a band (BAND_W / BAND_E) falling to the side walked,
--                                       across a row a face (FACE, one level a row), a lump a rock
--                                       lying on the ground (LOOSE)
--   a bridge's deck (elevation 15)      the terraces' cave decks
--   stairs of the cave's own, walked    the General's carved steps (STEPS)
Art.CAVE = {
  TILESETS = { cave = true, meteorfalls = true },
  -- (modelled by hand, cell by cell, in relief_fixes.json)
  BY_HAND = { LAYOUT_METEOR_FALLS_1F_1R = true, LAYOUT_RUSTURF_TUNNEL = true },
  TOP = 0x071, RIM = 0x06C, FACE = 0x07C, BAND_W = 0x070, BAND_E = 0x072, STEPS = 0x0E8, LOOSE = 0x0DF,
  -- each cave tileset's steps cut up a face (Victory Road's, Meteor Falls')
  STAIRS = { cave = 0x204, meteorfalls = 0x202 },
  BRIDGE_ELEVATION = 15,       -- a cell walked over and under: a bridge's deck
  DARK = 0.80,                 -- darker than this share of the floor's light: the rock's side
  REACH = 8,
  WALLS = {},                  -- the General's walls the terraces stand (faces, band sides)
  WATER = { "MB_POND_WATER", "MB_INTERIOR_DEEP_WATER", "MB_DEEP_WATER", "MB_WATERFALL",
            "MB_SOOTOPOLIS_DEEP_WATER", "MB_OCEAN_WATER" },
}
for _, m in ipairs({ 0x07c, 0x0a9, 0x079, 0x091, 0x070, 0x072, 0x073, 0x075, 0x088, 0x08a,
                     0x06b, 0x06d, 0x080, 0x082, 0x083, 0x084, 0x068, 0x06a, 0x0a2, 0x0a4 }) do
  Art.CAVE.WALLS[m] = true
end

local function lum(c) return 0.299 * floor(c / 65536) + 0.587 * (floor(c / 256) % 256) + 0.114 * (c % 256) end
-- a drawing's mean light, its black left out
local function light(img)
  local px = {}
  for k = 0, 255 do if img[k] ~= 0 then px[#px + 1] = lum(img[k]) end end
  return #px > 0 and Art.fsum(px) / #px or 0.0
end

--- CaveArt: a cave's drawing as the terraces read it, each blocked cell the General piece it plays,
--- every other cell its own. `roles`: the layout's open roles (role_at, blocked, behaviour);
--- `behaviours`: { MB_NAME = value }. A.cells ({ [y * w + x] = piece }), A.lips (cells a lip makes a
--- terrace's back), A.back ({ piece = the tile the map draws it with most }), A.drawn (its tiles).
function Art.caveArt(art, roles, behaviours)
  local CV = Art.CAVE
  local A = {}
  for k, v in pairs(art) do A[k] = v end
  A.alias, A.cave = { alias = {}, back = {}, colour = {} }, true
  A.cacheKey = art.pair         -- (its tiles' pixels are its tilesets': what is read off them is shared)
  local W, H = art.w, art.h
  local own_ = art.metatile
  A.ownMetatile = own_
  local NM = art.pair.NUM_PRIMARY or 512
  local stair = CV.STAIRS[art.secondary]
  local function inside(x, y) return x >= 0 and y >= 0 and x < W and y < H end
  local blocked, role = roles.blocked, roles.role_at
  local function walked(x, y) return inside(x, y) and not blocked(x, y) end
  local function around(x, y) return { { x - 1, y }, { x + 1, y }, { x, y - 1 }, { x, y + 1 } } end

  -- the light of the map's floor: of its commonest walked tile, not water
  local wet = {}
  for _, n in ipairs(CV.WATER) do if behaviours[n] then wet[behaviours[n]] = true end end
  local seen, order = {}, {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      if not blocked(x, y) and not wet[roles.behaviour(x, y)] then
        local m = own_(x, y)
        if not seen[m] then seen[m] = 0; order[#order + 1] = m end
        seen[m] = seen[m] + 1
      end
    end
  end
  local best, bn
  for _, m in ipairs(order) do if not bn or seen[m] > bn then best, bn = m, seen[m] end end
  local flr = light(art.cellImage(best or own_(0, 0)))
  -- a blocked tile drawn about as light as the floor: the rock's top
  local topMemo = {}
  local function isTop(m)
    local v = topMemo[m]
    if v == nil then v = light(art.cellImage(m)) >= CV.DARK * flr; topMemo[m] = v end
    return v
  end
  -- (the General's own tiles are read as they always are: the sea's rocks, the ledges)
  local function own(x, y) return own_(x, y) >= NM end
  -- the floor walked, in one piece wherever it joins round a ledge
  local walk = {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local k = y * W + x
      if not walk[k] and not blocked(x, y) then
        walk[k] = k
        local todo = { { x, y } }
        while #todo > 0 do
          local c = table.remove(todo)
          for _, n in ipairs(around(c[1], c[2])) do
            local nk = n[2] * W + n[1]
            if walked(n[1], n[2]) and not walk[nk] then walk[nk] = k; todo[#todo + 1] = n end
          end
        end
      end
    end
  end
  -- a ledge of the cave's own (Meteor Falls' curtains of stalactites, jumped down) between two
  -- levels, the floors before and behind it not joined round it: a whole row of face
  local function curtain(x, y)
    if not (own(x, y) and role(x, y) == "ledge") then return false end
    local ends = {}
    for i, d in ipairs({ -1, 1 }) do
      local j = y + d
      while j >= 0 and j < H and own(x, j) and role(x, j) == "ledge" do j = j + d end
      ends[i] = inside(x, j) and walk[j * W + x] or false
    end
    return not ends[1] or not ends[2] or ends[1] ~= ends[2]
  end
  local function dry(x, y) return role(x, y) ~= "water" end
  local function rock(x, y)
    if not (blocked(x, y) and own(x, y)) then return false end
    local r = role(x, y)
    return r ~= "ledge" and r ~= "water"
  end
  local dark, darkList = {}, {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local m = own_(x, y)
      if rock(x, y) and m ~= stair and not isTop(m) then
        dark[y * W + x] = true
        darkList[#darkList + 1] = { x, y }
      end
    end
  end
  local function isDark(x, y) return inside(x, y) and dark[y * W + x] == true end
  local function holds(x, y) return inside(x, y) and own_(x, y) == stair end
  -- the dark cells that are rocks lying on the ground: a lump no more than three cells either way
  -- touching no top, no edge of the map and no stairs
  local loose, met = {}, {}
  for _, start in ipairs(darkList) do
    local sk = start[2] * W + start[1]
    if not met[sk] then
      local patch, todo, hangs = {}, { start }, false
      met[sk] = true
      local x0, x1, y0, y1 = start[1], start[1], start[2], start[2]
      while #todo > 0 do
        local c = table.remove(todo)
        patch[#patch + 1] = c
        x0, x1, y0, y1 = math.min(x0, c[1]), math.max(x1, c[1]), math.min(y0, c[2]), math.max(y1, c[2])
        for _, n in ipairs(around(c[1], c[2])) do
          if not inside(n[1], n[2]) then
            hangs = true
          elseif isDark(n[1], n[2]) then
            local nk = n[2] * W + n[1]
            if not met[nk] then met[nk] = true; todo[#todo + 1] = n end
          elseif rock(n[1], n[2]) or holds(n[1], n[2]) then
            hangs = true
          end
        end
      end
      if not hangs and x1 - x0 < 3 and y1 - y0 < 3 then
        for _, c in ipairs(patch) do loose[c[2] * W + c[1]] = true end
      end
    end
  end
  -- whether stairs are cut in the dark rock a cell is in, near it round the rock's corners: a wall
  -- climbing a diagonal is drawn as steps a cell or two long, no rocks lying on the ground
  local function long(x, y)
    local been, todo = { [y * W + x] = true }, { { x, y } }
    while #todo > 0 do
      local c = table.remove(todo)
      for _, n in ipairs(around(c[1], c[2])) do
        if holds(n[1], n[2]) then return true end
        local nk = n[2] * W + n[1]
        if isDark(n[1], n[2]) and not been[nk] and math.abs(n[1] - x) < CV.REACH and math.abs(n[2] - y) < CV.REACH then
          been[nk] = true
          todo[#todo + 1] = n
        end
      end
    end
    return false
  end
  -- the piece a dark blocked cell plays, read off the dark run it is in
  local function sideOf(x, y)
    local function run(dx, dy)
      local n, i, j = 0, x + dx, y + dy
      while isDark(i, j) do n, i, j = n + 1, i + dx, j + dy end
      return n, i, j
    end
    local w, wx, wy = run(-1, 0)
    local e, ex, ey = run(1, 0)
    local n, nx, ny = run(0, -1)
    local s, sx, sy = run(0, 1)
    local h, v = w + e + 1, n + s + 1
    local function isLight(i, j) return inside(i, j) and not isDark(i, j) and blocked(i, j) end
    if h <= 2 and v <= 2 and ((walked(nx, ny) and dry(nx, ny)) or (isLight(nx, ny) and isLight(sx, sy)))
        and not long(x, y) then
      return CV.LOOSE
    end
    if v > h then
      local ww, we = walked(wx, wy), walked(ex, ey)
      if ww and not we then return CV.BAND_W end
      if we and not ww then return CV.BAND_E end
    end
    return CV.FACE
  end
  -- lips: a top drawn with a dark line along its north edge. The cave tiles its rock's top with them
  -- as texture, and draws with the same line a terrace a level over the one north of it: a row of
  -- lips is a terrace's back where it starts or ends against the rock's side
  local lipMemo = {}
  local function lip(x, y)
    if not inside(x, y) then return false end
    local m = own_(x, y)
    local v = lipMemo[m]
    if v == nil then
      local img = art.cellImage(m)
      local rows = {}
      for j = 0, 15 do
        local r = {}
        for i = 0, 15 do r[i + 1] = lum(img[j * 16 + i]) end
        rows[j + 1] = Art.fsum(r) / 16
      end
      local rest = {}
      for j = 5, 16 do rest[#rest + 1] = rows[j] end
      v = rows[1] < 0.7 * flr and Art.fsum(rest) / 12 >= 0.85 * flr
      lipMemo[m] = v
    end
    return v
  end
  local lips = {}
  for y = 1, H - 1 do
    local x = 0
    while x < W do
      if not (lip(x, y) and dry(x, y)) then
        x = x + 1
      else
        local run = { x }
        while x + 1 < W and lip(x + 1, y) and dry(x + 1, y) do
          x = x + 1
          run[#run + 1] = x
        end
        x = x + 1
        local function side(i) return isDark(i, y) or (inside(i, y) and rock(i, y) and not lip(i, y)) end
        local a, b = run[1] - 1, run[#run] + 1
        local sa, sb = side(a), side(b)
        if sa or sb then
          if sa and not isDark(a, y) then run[#run + 1] = a end
          if sb and not isDark(b, y) then run[#run + 1] = b end
          for _, i in ipairs(run) do if blocked(i, y - 1) and dry(i, y - 1) then lips[y * W + i] = true end end
        end
      end
    end
  end
  local cells, list = {}, {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local k, m = y * W + x, own_(x, y)
      local g
      if m == stair then
        g = CV.STEPS
      elseif curtain(x, y) then
        g = CV.FACE
      elseif rock(x, y) then
        if loose[k] then
          g = CV.LOOSE
        elseif dark[k] then
          g = sideOf(x, y)
        else
          -- (a light cell walked round on every side: a boulder, a pillar, an ice rock)
          local alone = true
          for _, n in ipairs(around(x, y)) do
            if not (walked(n[1], n[2]) and dry(n[1], n[2])) then alone = false end
          end
          if alone then g = CV.LOOSE
          else g = y > 0 and (not blocked(x, y - 1) or lips[k]) and CV.RIM or CV.TOP end
        end
      end
      if g then cells[k] = g; list[#list + 1] = { x, y, k } end
    end
  end
  -- a tile is drawn as one side of the rock wherever it stands: the band a run beside the floor
  -- reads it as is the band it is too where bands are drawn nested, with no floor beside them
  local sides = {}
  for _, c in ipairs(list) do
    local g = cells[c[3]]
    if g == CV.BAND_W or g == CV.BAND_E or g == CV.FACE then
      local m = own_(c[1], c[2])
      local s = sides[m]
      if not s then s = { w = 0, e = 0, n = 0 }; sides[m] = s end
      s.n = s.n + 1
      if g == CV.BAND_W then s.w = s.w + 1 elseif g == CV.BAND_E then s.e = s.e + 1 end
    end
  end
  for _, c in ipairs(list) do
    local g, s = cells[c[3]], sides[own_(c[1], c[2])]
    if s and dark[c[3]] and (g == CV.FACE or g == CV.BAND_W or g == CV.BAND_E) then
      local hi, lo = math.max(s.w, s.e), math.min(s.w, s.e)
      if hi >= 2 * lo + 2 and 4 * hi >= s.n then cells[c[3]] = s.w > s.e and CV.BAND_W or CV.BAND_E end
    end
  end
  local used, usedOrder = {}, {}
  for _, c in ipairs(list) do
    local g, m = cells[c[3]], own_(c[1], c[2])
    local u = used[g]
    if not u then u = { n = {}, order = {} }; used[g] = u; usedOrder[#usedOrder + 1] = g end
    if not u.n[m] then u.n[m] = 0; u.order[#u.order + 1] = m end
    u.n[m] = u.n[m] + 1
  end
  A.cells, A.lips, A.back, A.drawn = cells, lips, {}, {}
  for _, g in ipairs(usedOrder) do
    local u = used[g]
    local b, n
    for _, m in ipairs(u.order) do if not n or u.n[m] > n then b, n = m, u.n[m] end end
    A.back[g] = b
  end
  for y = 0, H - 1 do for x = 0, W - 1 do A.drawn[own_(x, y)] = true end end
  function A.metatile(x, y) return cells[y * W + x] or own_(x, y) end
  return A
end

--- terrace_own_id for a cave: its own tile for a piece the terraces stand, or - where it drew no piece
--- of that kind - its own rock, never the General mountain's brown.
function Art.caveOwnId(A, m)
  local CV = Art.CAVE
  if A.back[m] then return A.back[m] end
  if m < (A.pair.NUM_PRIMARY or 512) and CV.WALLS[m] and not A.drawn[m] then
    local side = m == CV.BAND_W and CV.BAND_E or m == CV.BAND_E and CV.BAND_W or nil
    if side and A.back[side] then return A.back[side] end
    for _, g in ipairs({ CV.FACE, CV.BAND_W, CV.BAND_E }) do if A.back[g] then return A.back[g] end end
  end
  return m
end

return Art
