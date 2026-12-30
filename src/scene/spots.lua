-- Battle spots worked out ahead: a few per map, the best of its open ground (want "clear": a
-- Pokemon sitting in grass the least of it), for each class of battle a map has (land, fishing,
-- surfing, double). A battle stands at the spot of its class nearest the player. Measured in
-- SuperVoxel69's world with the tools of WoobleView 0.22.0-beta.3 (tests/drivers/stage_table.lua,
-- tests/drivers/sv69_cover.lua, tools/spots_pick.py); numbers only (no tiles, no pixels).
--
-- The file (zlib-compressed text, as love.data.compress makes it):
--   "WVSP <version>"
--   per layout "L <name> <width> <height>", then its spots, each
--   "P <class> <x> <y> <dx> <dz> <ty> <tier> <frameH> <pfx> <pfz> <hash>": the cell searched from
--   (layout cells), the target's whole cells off the one that stands the player's Pokemon there,
--   the target's ground height and tier, the frame's height (unused), the player's Pokemon's feet
--   (layout cells: what "nearest" measures) and the window's hash as the search saw it (Spots.hash);
--   then "H" where SuperVoxel69's world hides one of the Pokemon there (its map has no clear spot):
--   a battle in that world keeps the wallpaper. Or "P": much worse ground than the map's best
--   (grass, clutter), kept for being near. "M" (alone or after either): Papermon's world hides one
--   there (a tree's crown, a roof), looked at by eye: the same, for a battle in that world.
--   "A <map> <name>": a map drawn with another map's layout, that layout's name (the "LAYOUT_" left
--   off the map's).
--
-- deps = { decompress = function(bytes) -> string } (love.data.decompress's zlib; nil: raw).

return function(deps)
  deps = deps or {}
  local Spots = { VERSION = 1 }
  -- the classes and what each wants of the ground (Stage.search's want)
  Spots.WANT = {
    land = { player = "clear", enemy = "clear" },
    fish = { player = "clear", enemy = "water" },
    surf = { player = "water", enemy = "water" },
    -- (land where a double battle's four all stand clear)
    double = { player = "clear", enemy = "clear" },
  }

  --- A window's hash: FNV-1a over its size and every cell's metatile (none: 0, else mid + 1), as
  --- a hex string. midAt(i, j) -> the metatile of the window's cell (i, j), or nil.
  function Spots.hashWith(w, h, midAt)
    local hv = 2166136261
    local bxor, band = bit.bxor, bit.band
    local function mix(v)
      v = v % 65536
      hv = band(bxor(hv, v % 256) * 16777619, 0xFFFFFFFF)
      hv = band(bxor(hv, math.floor(v / 256)) * 16777619, 0xFFFFFFFF)
    end
    mix(w)
    mix(h)
    for j = 0, h - 1 do
      for i = 0, w - 1 do
        local m = midAt(i, j)
        mix(m and m + 1 or 0)
      end
    end
    return bit.tohex(hv)
  end

  --- A grid's hash (src/scene/cells.lua's: each cell's mid as the map gave it).
  function Spots.hash(grid)
    local rows = grid.rows
    return Spots.hashWith(grid.w, grid.h, function(i, j) return rows[j][i].mid end)
  end

  --- Read a spots file. Returns a table { layouts = { [name] = { w, h, spots = {...} } }, alias =
  --- { [map] = name } }, or nil and why.
  function Spots.read(bytes)
    if type(bytes) ~= "string" then return nil, "no file" end
    local text = bytes
    if deps.decompress then
      local ok, t = pcall(deps.decompress, bytes)
      if not ok then return nil, "not compressed: " .. tostring(t) end
      text = t
    end
    local version = text:match("^WVSP (%d+)")
    if tonumber(version) ~= Spots.VERSION then return nil, "version " .. tostring(version) end
    local layouts, alias, cur = {}, {}, nil
    for line in text:gmatch("[^\n]+") do
      local tag = line:sub(1, 1)
      if tag == "L" then
        local name, w, h = line:match("^L (%S+) (%d+) (%d+)")
        cur = { w = tonumber(w), h = tonumber(h), spots = {} }
        layouts[name] = cur
      elseif tag == "P" and cur then
        local f = {}
        for v in line:gmatch("%S+") do f[#f + 1] = v end
        cur.spots[#cur.spots + 1] = {
          class = f[2], x = tonumber(f[3]), y = tonumber(f[4]), dx = tonumber(f[5]), dz = tonumber(f[6]),
          ty = tonumber(f[7]), tier = tonumber(f[8]), frameH = tonumber(f[9]),
          pfx = tonumber(f[10]), pfz = tonumber(f[11]), hash = f[12],
          hidden = (f[13] or ""):find("H") and true or nil, poor = (f[13] or ""):find("P") and true or nil,
          paper = (f[13] or ""):find("M") and true or nil,
        }
      elseif tag == "A" then
        local map, name = line:match("^A (%S+) (%S+)")
        if map then alias[map] = name end
      end
    end
    return { layouts = layouts, alias = alias }
  end

  --- The layout a map is drawn with (its name without the game's prefix: "ROUTE_101"), as `t` names
  --- it; nil for one with no spots.
  function Spots.layoutOf(t, map)
    local name = "LAYOUT_" .. map
    if t.layouts[name] then return name end
    return t.alias[map]
  end

  --- The spot of `class` in layout `name` nearest layout cell (x, y), however far off it is, or nil: a
  --- hidden one only where there is no other. open: outdoors - there a poor spot counts as
  --- Spots.ROAM cells further off, so good ground nearby on the same route goes first; a room's or a
  --- cave's nearest is its own part's.
  --- paper: a battle in Papermon's world, where its own hidden ones ("M") count and not
  --- SuperVoxel69's ("H").
  Spots.ROAM = 30
  function Spots.nearest(t, name, class, x, y, open, paper)
    local L = t and t.layouts[name]
    if not L then return nil end
    local best, bestD
    for _, s in ipairs(L.spots) do
      if s.class == class then
        local dx, dy = s.pfx - (x + 0.5), s.pfz - (y + 0.5)
        local d = math.sqrt(dx * dx + dy * dy) + (Spots.isHidden(s, paper) and 1e6 or open and s.poor and Spots.ROAM or 0)
        if not bestD or d < bestD then best, bestD = s, d end
      end
    end
    return best
  end

  --- Whether the world a battle is drawn in (paper: Papermon's, else SuperVoxel69's) hides a
  --- Pokemon at spot `s`.
  function Spots.isHidden(s, paper)
    if paper then return s.paper == true end
    return s.hidden == true
  end

  --- The class of a battle with `want` (Stage.search's).
  function Spots.classOf(want)
    if want and want.enemy == "water" then return want.player == "water" and "surf" or "fish" end
    return "land"
  end

  return Spots
end
