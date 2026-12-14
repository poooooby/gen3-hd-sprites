-- Where the engine keeps its cache of the player's cartridge, for the scene's reads (the maps, their
-- layouts and tilesets: Battle Scene builds its world from them at runtime).
--
-- The roots come from the engine's own constants (src.core.game3.cache_paths: CACHE_ROOT and
-- NATIVE_ROOT, which follow the cache when it moves), never spelt out here. WoobleView ships none of
-- the cache's data: it reads the player's own, through engine_internals, as the engine does.
--
--   Cache.root()            the cache's root, or nil (no engine module)
--   Cache.native()          its native tree (the engine's baked layouts and tile banks), or nil
--   Cache.path(rel)         root() .. "/" .. rel, or nil
--   Cache.read(rel)         the bytes at path(rel) in the engine's cache (Dataset.cache()), or nil
--   Cache.readNative(rel)   the bytes at native() .. "/" .. rel, or nil
--
-- Its maps and tilesets come in two shapes: the engine's since 0.4.11 (a map's folder under its name,
-- its events in its header; a tileset's drawings a picture, tiles.png), and the one before it (a
-- folder under the map's slot, "0_16"; events.json; tiles.4bpp). These read either (read(rel): the
-- bytes under the root, Cache.read without one; json(text) -> table or nil):
--
--   Cache.mapHeader(slot, json, id, read)   the map's header, its .events filled, and its folder
--                                           ("map_tree/maps/Route101/"); id its name (the census's),
--                                           else the engine's own for the slot. Or nil
--   Cache.headerText(slot, id, read)        the header's text and the folder, or nil
--   Cache.tiles(dir, read, json, inflate)   a tileset folder's drawings, 4bpp bytes as the cartridge
--                                           keeps them, or nil

local Cache = {}

local function req(name)
  local ok, m = pcall(require, name)
  return ok and type(m) == "table" and m or nil
end

local function paths() return req("src.core.game3.cache_paths") end

function Cache.root()
  local P = paths()
  local r = P and P.CACHE_ROOT
  return type(r) == "string" and r ~= "" and r or nil
end

function Cache.native()
  local P = paths()
  local r = P and P.NATIVE_ROOT
  if type(r) == "string" and r ~= "" then return r end
  local root = Cache.root()
  return root and root .. "/native" or nil
end

function Cache.path(rel)
  local root = Cache.root()
  return root and rel and root .. "/" .. rel or nil
end

local function store()
  local Dataset = req("src.core.game3.dataset")
  if not (Dataset and Dataset.cache) then return nil end
  local ok, c = pcall(Dataset.cache)
  return ok and c or nil
end

function Cache.read(rel)
  local c, p = store(), Cache.path(rel)
  if not (c and p) then return nil end
  local ok, bytes = pcall(c.read, c, p)
  return ok and bytes or nil
end

function Cache.readNative(rel)
  local c, root = store(), Cache.native()
  if not (c and root and rel) then return nil end
  local ok, bytes = pcall(c.read, c, root .. "/" .. rel)
  return ok and bytes or nil
end

-- the engine's own folder name for a map's slot ("0_16" -> "Route101"), or nil (before 0.4.11)
local function folderOf(slot)
  local MapTree = req("src.import.gba.map_tree")
  if not (MapTree and type(MapTree.folder) == "function") then return nil end
  local ok, name = pcall(MapTree.folder, slot)
  return ok and type(name) == "string" and name or nil
end

function Cache.headerText(slot, id, read)
  read = read or Cache.read
  if slot == nil then return nil end
  local name = id or folderOf(slot)
  for _, folder in ipairs(name and { name, slot } or { slot }) do
    local dir = "map_tree/maps/" .. folder .. "/"
    local text = read(dir .. "header.json")
    if text then return text, dir end
  end
  return nil
end

function Cache.mapHeader(slot, json, id, read)
  read = read or Cache.read
  local text, dir = Cache.headerText(slot, id, read)
  if not text then return nil end
  local ok, h = pcall(json, text)
  if not (ok and type(h) == "table") then return nil end
  if type(h.events) ~= "table" then
    local raw = read(dir .. "events.json")
    local okE, e = pcall(function() return raw and json(raw) end)
    h.events = okE and type(e) == "table" and e or {}
  end
  return h, dir
end

local function be32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local function zlib(data) return love.data.decompress("string", "zlib", data) end

--- A tileset's picture (8-bit indexed, 16 tiles a row, as the engine's importer writes it: no row
--- filters) as 4bpp bytes: 32 a tile, the left pixel the low nibble. nil for any other picture.
function Cache.tilesOf(png, inflate)
  if type(png) ~= "string" or png:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
  local pos, w, h, idat = 9, nil, nil, {}
  while pos + 11 <= #png do
    local len, kind = be32(png, pos), png:sub(pos + 4, pos + 7)
    if kind == "IHDR" then
      w, h = be32(png, pos + 8), be32(png, pos + 12)
      -- (8 bits, indexed, not interlaced)
      if png:byte(pos + 16) ~= 8 or png:byte(pos + 17) ~= 3 or png:byte(pos + 20) ~= 0 then return nil end
    elseif kind == "IDAT" then
      idat[#idat + 1] = png:sub(pos + 8, pos + 7 + len)
    elseif kind == "IEND" then
      break
    end
    pos = pos + 12 + len
  end
  if not (w and w % 8 == 0 and h % 8 == 0) then return nil end
  local ok, raw = pcall(inflate or zlib, table.concat(idat))
  local stride = w + 1
  if not ok or type(raw) ~= "string" or #raw < stride * h then return nil end
  for y = 0, h - 1 do if raw:byte(y * stride + 1) ~= 0 then return nil end end
  local out, n, byte, char = {}, 0, string.byte, string.char
  for ty = 0, h / 8 - 1 do
    for tx = 0, w / 8 - 1 do
      for y = 0, 7 do
        local o = (ty * 8 + y) * stride + tx * 8 + 2
        local a, b, c, d, e, f, g, i = byte(raw, o, o + 7)
        n = n + 1
        out[n] = char(a % 16 + b % 16 * 16, c % 16 + d % 16 * 16, e % 16 + f % 16 * 16, g % 16 + i % 16 * 16)
      end
    end
  end
  return table.concat(out)
end

function Cache.tiles(dir, read, json, inflate)
  read = read or Cache.read
  local png = read(dir .. "tiles.png")
  local tiles = png and Cache.tilesOf(png, inflate)
  if not tiles then return read(dir .. "tiles.4bpp") end
  -- (the picture's last row is filled out with blank tiles: the drawings end where the cartridge's do)
  local raw = read(dir .. "meta.json")
  local ok, meta = pcall(function() return raw and json and json(raw) end)
  local n = ok and type(meta) == "table" and tonumber(meta.tiles_bytes)
  if n and n > 0 and n < #tiles then tiles = tiles:sub(1, n) end
  return tiles
end

return Cache
