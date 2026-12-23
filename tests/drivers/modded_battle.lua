-- Driver (Battle Scene: MODDED, src/scene/sv69.lua): a Gen 3 battle in SuperVoxel69's world.
-- SuperVoxel69 installed with its voxels on. Waits for its world (a driver's frames skip the
-- update hook it builds in: stepped here), sets Battle Scene to MODDED the way the options menu
-- does (this run only: nothing persisted), starts a wild battle (SV_FOE) at SV_MAP:SV_X:SV_Y,
-- shoots the entrance (SV_FRAMES) and the battle at rest in MODDED, OVERWORLD and CLASSIC, then
-- back on the field. SV_SIZE (1280x720), SHOT_DIR. Run from the engine root:
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/gen3-hd-sprites/tests/drivers/modded_battle.lua love .

local function env(n) local v = os.getenv(n); if v == "" then return nil end return v end

local function body(game, log)
  local U = dofile("tests/drivers/util.lua")
  local dir = env("SHOT_DIR")
  local w, h = (env("SV_SIZE") or "1280x720"):match("(%d+)x(%d+)")
  love.window.setMode(tonumber(w), tonumber(h), { resizable = true, highdpi = true })
  U.wait(10)
  local name = env("POKEPORT_GAME") or "emerald"
  local loader = game.mods
  local hd = loader.exports["gen3-hd-sprites"]
  if not hd then log("FAIL WoobleView not loaded") return end
  local function stats(tag)
    local parts = {}
    for k, v in pairs(hd.stats()) do
      if k:match("^sv69") or k == "scene" or k == "sceneError" or k == "aside" then
        parts[#parts + 1] = k .. "=" .. tostring(v)
      end
    end
    table.sort(parts)
    log(tag, table.concat(parts, " "))
  end
  -- (an option set as the options menu sets it, for this run only)
  local function setOption(key, value)
    loader.modOptions["gen3-hd-sprites"] = loader.modOptions["gen3-hd-sprites"] or {}
    loader.modOptions["gen3-hd-sprites"][key] = value
    loader.events:emit("mod.options_changed", { mod = "gen3-hd-sprites", key = key, value = value })
  end

  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 })
  U.wait(30)
  local Runtime = require("src.core.game3.runtime")
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of(name)
  for _, id in ipairs({ "play_nav", "ds_touch" }) do
    loader.modOptions[id] = loader.modOptions[id] or {}
    loader.modOptions[id].display = "off"
  end
  local mapId, px, py = env("SV_MAP") or "EM_ROUTE101", tonumber(env("SV_X") or "10"), tonumber(env("SV_Y") or "12")
  pcall(Map.load, nil, game, mapId, { x = px, y = py, facing = "down" })
  local s = Runtime.getSession()
  if s then s.x, s.y = px, py end
  Player.cellX, Player.cellY, Player.px, Player.py = px, py, px * 16, py * 16
  Player.targetX, Player.targetY, Player.facing = px, py, "down"
  if s and #(s.party or {}) == 0 then Party.giveMon(s, C:require("species", env("SV_MON") or "SPECIES_TORCHIC"), 12) end
  local BattleBridge = require("src.core.game3.battle_bridge")
  local Ui = require("src.core.game3.battle.ui")
  local Anim = require("src.core.game3.battle.anim")
  local function atMenu()
    if Ui.dialogPending and Ui.dialogPending() then U.tap(game, "a") end
    return Ui._mode == "menu" and not Anim.busy()
  end
  U.wait(30)

  -- SuperVoxel69's world
  local sv = loader.exports["supervoxel69"]
  local full = sv and sv.lib and sv.lib.full
  log("supervoxel69", tostring(sv ~= nil))
  if full then
    local t0 = love.timer.getTime()
    while not full.ready and love.timer.getTime() - t0 < tonumber(env("SV_WAIT") or "2400") do
      for _ = 1, 30 do pcall(full.step, game); U.wait(1) end
    end
    log("ready", tostring(full.ready), ("after %.0f s"):format(love.timer.getTime() - t0))
  end
  U.wait(240)
  stats("field:")
  U.shot(game, dir .. "/field.png")

  -- the battle, Battle Scene on MODDED
  if hd.setFit then hd.setFit(true) end
  hd.setFill(true)
  setOption("battle_scene", "modded")
  U.wait(4)
  local ok, err = BattleBridge.startWild(Runtime._mod, game,
    { species = C:require("species", env("SV_FOE") or "SPECIES_WURMPLE"), level = 3 }, { fade = false })
  if not ok then log("FAIL startWild", tostring(err)) return end
  local frames = {}
  for n in (env("SV_FRAMES") or "10,40,70,100"):gmatch("%d+") do frames[#frames + 1] = tonumber(n) end
  local fi = 1
  for f = 1, frames[#frames] or 0 do
    U.wait(1)
    if frames[fi] and f >= frames[fi] then
      U.shot(game, ("%s/glide_%03d.png"):format(dir, f))
      fi = fi + 1
    end
  end
  local ready = false
  for _ = 1, 3000 do
    if atMenu() then ready = true break end
    U.wait(4)
  end
  log("menu", tostring(ready))
  U.wait(30)
  stats("modded:")
  U.shot(game, dir .. "/battle_modded.png")
  local t0 = love.timer.getTime()
  U.wait(120)
  log(("modded: 120 frames in %.0f ms"):format((love.timer.getTime() - t0) * 1000))
  -- (the same battle in our world, then the classic screen)
  setOption("battle_scene", "overworld")
  U.wait(tonumber(env("SV_SETTLE")) or 300)
  stats("overworld:")
  U.shot(game, dir .. "/battle_overworld.png")
  t0 = love.timer.getTime()
  U.wait(120)
  log(("overworld: 120 frames in %.0f ms"):format((love.timer.getTime() - t0) * 1000))
  setOption("battle_scene", "classic")
  U.wait(30)
  U.shot(game, dir .. "/battle_classic.png")
  setOption("battle_scene", "modded")
  U.wait(30)
  stats("modded again:")
  U.shot(game, dir .. "/battle_modded2.png")
  -- back to the overworld (RUN), its own world drawn again
  if atMenu() then
    for _, k in ipairs({ "right", "down", "a" }) do U.tap(game, k); U.wait(6) end
    for _ = 1, 80 do U.tap(game, "a"); U.wait(5) end
    U.wait(180)
    stats("back:")
    U.shot(game, dir .. "/field_after.png")
  end
  log("done")
end

return function(game)
  local dir = os.getenv("SHOT_DIR")
  local f = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local p = {}
    for i = 1, select("#", ...) do p[#p + 1] = tostring((select(i, ...))) end
    local s = table.concat(p, " "); print("[driver]", s); f:write(s, "\n"); f:flush()
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  f:close(); love.event.quit()
end
