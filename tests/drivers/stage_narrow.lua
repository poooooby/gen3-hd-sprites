-- Driver: a stage-only build (a battle drawn in another mod's world, Papermon's) readies only the
-- specs that may stand in its window (src/scene/init.lua placeBuildings' stageOnly); ours readies
-- every spec the window's maps draw. This builds both at spots NARROW_STEP cells apart (default 8)
-- over NARROW_MAPS (comma separated; default FireRed's towns, routes and islands; NARROW_INDOOR=1:
-- every indoor and underground layout, 4 cells apart) and checks they
-- place the same buildings and choose the same stage. Run from the engine root:
--   POKEPORT_GAME=firered POKEPORT_VERSION=firered \
--   POKEPORT_DRIVER=mods/gen3-hd-sprites/tests/drivers/stage_narrow.lua love .

local function env(name)
  local v = os.getenv(name)
  if v == "" then return nil end
  return v
end

local DEFAULT = {
  "FR_PALLET_TOWN", "FR_VIRIDIAN_CITY", "FR_PEWTER_CITY", "FR_CERULEAN_CITY", "FR_LAVENDER_TOWN",
  "FR_VERMILION_CITY", "FR_CELADON_CITY", "FR_FUCHSIA_CITY", "FR_CINNABAR_ISLAND", "FR_SAFFRON_CITY",
  "FR_INDIGO_PLATEAU_EXTERIOR", "FR_ONE_ISLAND", "FR_TWO_ISLAND", "FR_THREE_ISLAND", "FR_FOUR_ISLAND",
  "FR_FIVE_ISLAND", "FR_SIX_ISLAND", "FR_SEVEN_ISLAND", "FR_PALLET_TOWN_PROFESSOR_OAKS_LAB",
  "FR_CELADON_CITY_DEPARTMENT_STORE_1F", "FR_VIRIDIAN_CITY_MART",
}
for r = 1, 25 do DEFAULT[#DEFAULT + 1] = "FR_ROUTE_" .. r end

local function body(game, log)
  local U = require("tests.drivers.util")
  love.window.setMode(960, 640, { resizable = true })
  U.wait(2)
  for _ = 1, 900 do
    if game.phase == "boot" and game.boot then break end
    U.wait(1)
  end
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 })
  U.wait(30)
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local Runtime = require("src.core.game3.runtime")
  local hd = game.mods.exports["gen3-hd-sprites"]
  hd.setScene(true)
  local core = hd._core()
  local Sc = core.scene
  local step = tonumber(env("NARROW_STEP") or "") or (env("NARROW_INDOOR") and 4 or 8)
  local maps = {}
  if env("NARROW_MAPS") then
    for m in env("NARROW_MAPS"):gmatch("[^,]+") do maps[#maps + 1] = m end
  elseif env("NARROW_INDOOR") then
    -- every indoor and underground layout the game's maps draw (gyms, Silph Co., the hideout,
    -- the tower, the mansion, the League, caves...), by its first map
    local World = Sc._world
    for _, id in ipairs(World and World.layoutIds() or {}) do
      local L = World.layout(id)
      if L and not L.outdoor and not L.alternateOf and #(L.maps or {}) > 0 then
        table.sort(L.maps)
        maps[#maps + 1] = L.maps[1]
      end
    end
    table.sort(maps)
    log("indoor layouts:", #maps)
  else
    maps = DEFAULT
  end
  local function stand(x, y)
    local sess = Runtime.getSession()
    if sess then sess.x, sess.y = x, y end
    Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
    Player.targetX, Player.targetY, Player.facing, Player.moving, Player.surfing = x, y, "up", false, false
  end
  local function pose(s)
    if not s then return "none" end
    local t = s.to
    local f = s.stage and s.stage.feet
    return ("%.3f %.3f %.3f %.4f %.3f | %s %s"):format(t.tx, t.tz, t.ty or 0, t.pitch or 0, t.dist or 0,
      f and (f.player[1] .. "," .. f.player[2]) or "-", f and (f.enemy[1] .. "," .. f.enemy[2]) or "-")
  end
  local n, same, differ, none, placedN = 0, 0, 0, 0, 0
  local msWide, msNarrow = 0, 0
  for _, mapId in ipairs(maps) do
    local okL, L = pcall(Map.ensureMidLayout, game, mapId)
    local okM = okL and L and pcall(Map.load, nil, game, mapId, { x = 1, y = 1, facing = "up" })
    if not okM then
      log(mapId, "not loaded")
    else
      U.wait(2)
      local W, H = L.trueWidth or L.width, L.trueHeight or L.height
      local mapN = 0
      for y = math.floor(step / 2), H - 1, step do
        for x = math.floor(step / 2), W - 1, step do
          stand(x, y)
          Sc.wideStage = true
          local s1 = Sc.forBattle({}, nil, nil, true)
          local b1, m1 = core.stats.sceneBuildings, core.stats.sceneMs or 0
          Sc.wideStage = false
          local s2 = Sc.forBattle({}, nil, nil, true)
          local b2, m2 = core.stats.sceneBuildings, core.stats.sceneMs or 0
          n = n + 1
          mapN = mapN + 1
          msWide, msNarrow = msWide + m1, msNarrow + m2
          if not s1 and not s2 then
            none = none + 1
          elseif b1 == b2 and pose(s1) == pose(s2) then
            same = same + 1
            if b1 and b1 ~= "" then placedN = placedN + 1 end
          else
            differ = differ + 1
            log("DIFFER", mapId, x, y)
            log("  wide:  ", tostring(b1), "|", pose(s1))
            log("  narrow:", tostring(b2), "|", pose(s2))
          end
        end
      end
      log(mapId, mapN, "spots")
    end
  end
  log(("spots %d: same %d (%d with buildings), differ %d, no stage either way %d"):format(n, same, placedN, differ, none))
  log(("build ms: wide %d, narrow %d (narrow second: the models the wide one readied are kept)"):format(msWide, msNarrow))
  log(differ == 0 and "PASS" or "FAIL")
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
