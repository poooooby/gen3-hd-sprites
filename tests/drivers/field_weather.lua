-- Driver: Field HD under a Gen 3 map's weather (FireRed's Viridian Forest by default: its shade is
-- one rectangle multiplied over the whole field). Stands the player at FIELD_SPOT (MAP:x:y:facing),
-- a partner beside them and wild Pokemon about (Wilds of Hoenn), and shoots the field with Field HD
-- on and off: but for the Pokemon the two must match. FIELD_WEATHER=n sets another weather;
-- FIELD_SPECIES (a number) the partner. Run from an engine root with both mods installed:
--   SHOT_DIR=<dir> POKEPORT_VERSION=firered POKEPORT_GAME=firered \
--   POKEPORT_DRIVER=mods/gen3-hd-sprites/tests/drivers/field_weather.lua love .

local function env(name)
  local v = os.getenv(name)
  if v == "" then return nil end
  return v
end

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = env("SHOT_DIR") or "/tmp/hd_field_weather"
  love.window.setMode(1920, 1080, { resizable = true, highdpi = true })
  U.wait(2)
  for _ = 1, 900 do
    if game.phase == "boot" and game.boot then break end
    U.wait(1)
  end
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 })
  U.wait(30)
  local Map = require("src.core.game3.map")
  local Runtime = require("src.core.game3.runtime")
  local Player = require("src.core.game3.player")
  local Party = require("src.core.game3.party")
  local Weather = require("src.core.game3.weather")
  local exports = game.mods and game.mods.exports or {}
  local hd, wilds = exports["gen3-hd-sprites"], exports.wilds_of_hoenn
  if not hd then log("FAIL gen3-hd-sprites exports missing"); return end
  if not wilds then log("FAIL Wilds of Hoenn not loaded"); return end
  local s = Runtime.getSession()
  if s and #(s.party or {}) == 0 then Party.giveMon(s, tonumber(env("FIELD_SPECIES") or "152"), 12) end
  local map, x, y, facing = (env("FIELD_SPOT") or "FR_VIRIDIAN_FOREST:20:40:down"):match("([^:]+):(%d+):(%d+):?(%a*)")
  x, y = tonumber(x), tonumber(y)
  if facing == "" then facing = "down" end
  local okM, errM = pcall(Map.load, nil, game, map, { x = x, y = y, facing = facing })
  log("map", map, tostring(okM), tostring(errM))
  s = Runtime.getSession()
  if s then s.x, s.y = x, y end
  Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
  if env("FIELD_WEATHER") then
    U.wait(30)
    Weather.setWeather(tonumber(env("FIELD_WEATHER")))
    Weather.doWeather()
  end
  U.wait(tonumber(env("FIELD_WAIT") or "400"))
  log("weather", tostring(Weather.get and Weather.get()), "engineReady", tostring(wilds.engineReady))
  local function stat(k) return tostring(hd.stats()[k]) end
  for _, on in ipairs({ true, false }) do
    hd.setEnabled("field", on)
    U.wait(4)
    U.shot(game, ("%s/field_%s.png"):format(dir, on and "hd" or "plain"))
    log(("field=%s: splits %s composites %s flattened %s failed %s"):format(tostring(on), stat("splits"),
      stat("composites"), stat("flattened"), stat("failed")))
  end
  hd.setEnabled("field", true)
end

return function(game)
  local dir = env("SHOT_DIR") or "/tmp/hd_field_weather"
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
