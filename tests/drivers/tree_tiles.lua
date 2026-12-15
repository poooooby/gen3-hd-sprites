-- Driver (dev only): the metatiles tools/pack_trees.py takes Hoenn's tree art from, read in the
-- game as the scene reads them when it builds the trees' atlas (src/scene/init.lua pixelSource):
-- for each secondary tileset the art names (src/scene/trees_game.lua's layouts), every metatile's
-- two layers as the engine draws them, written to SHOT_DIR/tree_tiles.json as
-- { sec: { mid: [under, over] } }, each 256 colours row major, 15-bit (r5 << 10 | g5 << 5 | b5),
-- -1 where the layer is clear. ROM-derived: keep it out of the repo. And the atlas the scene
-- builds from them (Trees.gameArt over assets/scene/trees.png), as SHOT_DIR/tree_art.png, with
-- the pieces read.
-- Run from the engine root:
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/gen3-hd-sprites/tests/drivers/tree_tiles.lua love .

local function env(name)
  local v = os.getenv(name)
  if v == "" then return nil end
  return v
end

-- the scene's tilesets the art is read from, by the layout drawn with each
local LAYOUTS = {
  petalburg = "PETALBURG_CITY", mossdeep = "MOSSDEEP_CITY", dewford = "DEWFORD_TOWN",
  fortree = "FORTREE_CITY", mauville = "MAUVILLE_CITY", lavaridge = "LAVARIDGE_TOWN",
  rustboro = "RUSTBORO_CITY", fallarbor = "FALLARBOR_TOWN", evergrande = "EVER_GRANDE_CITY",
}

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = env("SHOT_DIR") or "/tmp/hd_trees"
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then
    log("FAIL boot phase not reached; phase:", game.phase)
    return
  end
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 })
  U.wait(30)
  local loader = game.mods
  local hd = loader and loader.exports and loader.exports["gen3-hd-sprites"]
  if not hd then log("FAIL gen3-hd-sprites exports missing"); return end
  local core
  for _, f in pairs(hd) do
    if type(f) == "function" then
      for i = 1, 255 do
        local n, v = debug.getupvalue(f, i)
        if not n then break end
        if n == "hd" and type(v) == "table" and v.scene then core = v; break end
      end
    end
    if core then break end
  end
  local Scene = core and core.scene
  local pixelSource = Scene and Scene._pixelSource
  if not pixelSource then log("FAIL no Scene._pixelSource"); return end
  local NativeTileset = require("src.core.game3.tileset_native")
  local Runtime = require("src.core.game3.runtime")
  local maps = Runtime._game and Runtime._game.data and Runtime._game.data.maps or {}
  local floor = math.floor
  local function c15(r, g, b, a)
    if not r or (a or 1) <= 0.5 then return -1 end
    local function q(v) return floor(floor(v * 255 + 0.5) / 8) end
    return q(r) * 1024 + q(g) * 32 + q(b)
  end
  local out = {}
  for sec, bare in pairs(LAYOUTS) do
    local def = maps["EM_" .. bare]
    local src = def and def.pair and pixelSource(NativeTileset, def.pair)
    if not src then
      log("FAIL no tiles for " .. sec)
    else
      local mids = {}
      for m = 0, 1023 do
        if src.under(m, 0, 0) then
          local lo, hi = {}, {}
          for y = 0, 15 do
            for x = 0, 15 do
              lo[#lo + 1] = c15(src.under(m, x, y))
              hi[#hi + 1] = c15(src.over(m, x, y))
            end
          end
          mids[#mids + 1] = ('"%d":[[%s],[%s]]'):format(m, table.concat(lo, ","), table.concat(hi, ","))
        end
      end
      out[#out + 1] = ('"%s":{%s}'):format(sec, table.concat(mids, ","))
      log(("%s: %s, %d metatiles"):format(sec, tostring(def.pair), #mids))
    end
  end
  local f = io.open(dir .. "/tree_tiles.json", "w")
  if not f then log("FAIL cannot write " .. dir); return end
  f:write("{", table.concat(out, ","), "}")
  f:close()
  log("PASS wrote " .. dir .. "/tree_tiles.json")
  -- the atlas, built as the scene builds it
  local root = "mods/gen3-hd-sprites/"
  local Trees = dofile(root .. "src/scene/trees.lua")
  local D = dofile(root .. "src/scene/trees_game.lua")
  local data = love.image.newImageData(root .. "assets/scene/trees.png")
  local from = love.image.newImageData(root .. "assets/scene/trees_from.png")
  local n = Trees.gameArt(D, function(x, y) return floor(from:getPixel(x, y) * 255 + 0.5) end, function(sec)
    local def = maps["EM_" .. LAYOUTS[sec]]
    local src = def and def.pair and pixelSource(NativeTileset, def.pair)
    if not src then return nil end
    return function(mid, layer, x, y)
      if layer == 1 then return src.over(mid, x, y) end
      return src.under(mid, x, y)
    end
  end, function(x, y, r, g, b) data:setPixel(x, y, r, g, b, 1) end)
  local missing = {}
  for _, r in ipairs(Trees.missing or {}) do missing[#missing + 1] = table.concat(r, ",") end
  log(("art: %d of %d pieces read; missing %s"):format(n, #D.pieces, table.concat(missing, " ")))
  local png = data:encode("png"):getString()
  local g = io.open(dir .. "/tree_art.png", "wb")
  if g then g:write(png); g:close() end
end

return function(game)
  local dir = env("SHOT_DIR") or "/tmp/hd_trees"
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  if logFile then logFile:close() end
  love.event.quit()
end
