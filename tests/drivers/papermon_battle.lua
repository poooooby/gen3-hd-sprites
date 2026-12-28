-- Driver: WoobleView battles with Papermon's field on (a Papermon with its battle export). PM_CASE:
--   off      Papermon's Battle Scenes add-on off: our battle in Papermon's world (sweep, rest,
--            Battle Camera moves)
--   on       add-on on (original sprites): Papermon's own battle, WoobleView aside
--   hgss     add-on off, Papermon's HGSS view: the wallpaper, never our world
--   noexport add-on off, Papermon's export hidden: the wallpaper, never our world
--   ours     Papermon off (F7): our own world, for comparison
-- PM_MODE (battle_scene, default overworld), PM_MAP/PM_X/PM_Y, PM_FOE, PM_MON; PM_SHORT stops at rest.
local function env(n) local v = os.getenv(n); if v == "" then return nil end return v end

local function body(game, log)
  local U = dofile("tests/drivers/util.lua")
  local dir = env("SHOT_DIR")
  local case = env("PM_CASE") or "off"
  love.window.setMode(1280, 720, { resizable = true, vsync = 0 })
  U.wait(10)
  local loader = game.mods
  local hd = loader.exports["gen3-hd-sprites"]
  local core = hd._core()
  local function setOption(id, key, value)
    loader.modOptions[id] = loader.modOptions[id] or {}
    loader.modOptions[id][key] = value
    loader.events:emit("mod.options_changed", { mod = id, key = key, value = value })
  end
  local function stats(tag)
    local parts = {}
    for k, v in pairs(hd.stats()) do
      if k:match("^papermon") or k == "scene" or k == "sceneError" or k == "sceneStage" or k == "aside"
          or k == "sceneMs" or k == "scenePhases" then
        parts[#parts + 1] = k .. "=" .. tostring(v)
      end
    end
    table.sort(parts)
    local Sc = core.scene
    local last = Sc and Sc.last
    log(tag, table.concat(parts, " "), "| last scene:", last and ("stageOnly=%s meshes=%s"):format(tostring(last.stageOnly),
      tostring(last.meshes ~= nil)) or "none")
  end
  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 })
  U.wait(30)
  local Runtime = require("src.core.game3.runtime")
  local Map = require("src.core.game3.map")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of("firered")
  local P = require("src.render.Pipelines")
  local okM, errM = pcall(Map.load, nil, game, env("PM_MAP") or "FR_ROUTE_1",
    { x = tonumber(env("PM_X") or "10"), y = tonumber(env("PM_Y") or "20"), facing = "up" })
  log("case", case, "map", tostring(okM), tostring(errM))
  P.setLevel("papermon:hd", case == "hgss" and 3 or case == "ours" and 0 or 1)
  local s = Runtime.getSession()
  s.party = {}
  Party.giveMon(s, C.species.byName[env("PM_MON") or "SPECIES_CHARMANDER"], 10)
  setOption("papermon_battles", "battle_scenes", case == "on")
  setOption("papermon_battles", "battle_sprites", "original")
  if case == "noexport" then
    local ex = loader.exports["papermon"]
    log("papermon exports", tostring(ex), "battle", tostring(ex and ex.battle))
    if ex then ex.battle = nil end
  end
  local BattleBridge = require("src.core.game3.battle_bridge")
  local Ui = require("src.core.game3.battle.ui")
  local Anim = require("src.core.game3.battle.anim")
  U.wait(240)
  log("worldPipeline", tostring(P.worldPipeline()), "level", tostring(P.level("papermon:hd")))
  U.shot(game, dir .. "/0_field.png")
  if hd.setFit then hd.setFit(true) end
  hd.setFill(true)
  setOption("gen3-hd-sprites", "scene_sizes", "medium")
  setOption("gen3-hd-sprites", "battle_scene", env("PM_MODE") or "overworld")
  setOption("gen3-hd-sprites", "battle_camera", true)
  U.wait(4)
  local ok, err = BattleBridge.startWild(Runtime._mod, game,
    { species = C.species.byName[env("PM_FOE") or "SPECIES_PIDGEY"], level = 3 }, { fade = false })
  if not ok then log("FAIL startWild", tostring(err)) return end
  local shots = { [1] = true, [3] = true, [6] = true, [10] = true, [20] = true, [35] = true, [60] = true, [100] = true, [85] = true, [90] = true, [95] = true, [105] = true, [110] = true, [120] = true, [130] = true, [140] = true, [150] = true, [160] = true, [170] = true, [180] = true, [190] = true }
  for f = 1, 110 do
    U.wait(1)
    if shots[f] then
      U.shot(game, ("%s/1_sweep_%03d.png"):format(dir, f))
      local sc = core.papermon and core.papermon.last
      log("f", f, "progress", sc and ("%.3f"):format(sc.ours.progress or -1) or "-", "drawn", tostring(core.stats.papermonDrawn))
    end
  end
  for _ = 1, 3000 do
    if Ui.dialogPending and Ui.dialogPending() then U.tap(game, "a") end
    if Ui._mode == "menu" and not Anim.busy() then break end
    U.wait(4)
  end
  U.wait(30)
  stats("rest:")
  U.shot(game, dir .. "/2_rest.png")
  local t0 = love.timer.getTime()
  local d0 = core.stats.papermonDrawn or 0
  U.wait(120)
  log(("rest: 120 frames in %.0f ms, %d Papermon draws"):format((love.timer.getTime() - t0) * 1000,
    (core.stats.papermonDrawn or 0) - d0))
  if case ~= "off" or env("PM_SHORT") then log("done") return end
  local Orbit = core.scene and core.scene.Orbit
  local M = Orbit and Orbit._mouse
  if not M then log("no Orbit mouse") log("done") return end
  local Pm = core.papermon
  local function look()
    local sc = Pm.last and Pm.last.ours
    local L = sc and sc.look
    if not L then return "no look" end
    return ("yaw %.1f pitch %.1f zoom %.2f on %s"):format(math.deg(L.eyaw or 0), math.deg(L.epitch or 0),
      L.ezoom or 0, tostring(L.on))
  end
  local function step(name, dx, dy, wheel, frames)
    local d1 = core.stats.papermonDrawn or 0
    for i = 1, frames do
      if i <= 10 then M.dx, M.dy, M.wheel = (dx or 0) / 10, (dy or 0) / 10, (wheel or 0) / 10 end
      U.wait(1)
    end
    log(name, look(), "draws", (core.stats.papermonDrawn or 0) - d1, "err", tostring(core.stats.papermonError),
      "nudge", tostring(core.stats.papermonNudge))
    U.shot(game, ("%s/%s.png"):format(dir, name))
  end
  step("3_up", 0, 100, 0, 90)
  step("4_low", 0, -300, 0, 90)
  step("5_turn", 160, 0, 0, 60)
  step("6_zoom_out", 0, 0, -8, 90)
  M.recentre = true
  step("7_recentred", 0, 0, 0, 90)
  t0 = love.timer.getTime()
  for i = 1, 120 do M.dy = (i % 40 < 20) and 3 or -3; U.wait(1) end
  log("moving 120 frames ms", ("%.0f"):format((love.timer.getTime() - t0) * 1000), look())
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
