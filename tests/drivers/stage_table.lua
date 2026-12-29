-- Driver: the battle stages of every map, worked out ahead (Scene.forBattle's stage-only search at
-- every cell a battle may start on). STAGE_MODE:
--   census    (default) every layout's walkable cells, counted: how big a table is
--   relief    the game's relief built and kept (generate reads it back)
--   layouts   each layout's width and the cells its map's scripts set as it loads (the Game
--             Corner's poster over the Rocket Hideout's stairs), as generate's maps are loaded:
--             SHOT_DIR/layouts.txt, "<name> <width> [cell:metatile,...]" (tools/stage_pack.py)
--   generate  each layout's stages, written to SHOT_DIR/stages_<slice>.txt. STAGE_SLICE=i/k: the
--             i-th of k shares of the layouts (k games at once); STAGE_LAYOUTS: only these
--             (comma separated layout names). Per walkable cell, one search for each distinct
--             `want` a battle there may have (a wild one, fishing, a trainer seen facing each
--             way, surfing); double battles are left to the live search. Layouts no map
--             leads to (FireRed's PROTOTYPE_SEVII_ISLE_*) are left out.
--   check     the table read against the live search (assets/scene/stages_firered.bin): at every
--             STAGE_STEP-th walkable cell (default 3) of each layout (or STAGE_LAYOUTS'; STAGE_SLICE
--             as generate's), a wild
--             battle facing each way and a trainer's, built both ways - the stages must be the
--             same wherever the table is read. Logs the hits, the misses by why, and the time
--             each way.
--   spots     each layout's candidate battle spots, written to SHOT_DIR/spots_<slice>.txt
--             (tools/spots_pack.py keeps the best few of them). From one cell of every
--             STAGE_STEP x STAGE_STEP block (default 4; the walkable one nearest its middle), a
--             search for each class of battle: land (want "clear" both sides: open ground, grass
--             the least of it), fishing (clear, water) and surfing (water, water; the player
--             surfing) - the last two only where the window holds water. STAGE_SLICE,
--             STAGE_LAYOUTS, STAGE_SKIP as generate's. The file: per layout "L <name> <first map>
--             <fingerprint> <width> <height>", then per search "S x y class dx dz ty tier frameH score
--             quality lack pfx pfz efx efz hash" (quality: its rank less the pull towards x, y; the
--             feet in map cells; hash the window's, src/scene/spots.lua).
--   trim      the buildings a full battle build finds (Scene.lastFound) with its candidates
--             trimmed (Scene.TRIM_CANDIDATES, every spec gated, readied or not) and without, at
--             every STAGE_STEP-th walkable cell (default 3; STAGE_SLICE, STAGE_LAYOUTS as check's):
--             they must be the same.
--
-- STAGE_SKIP (generate, layouts, check, trim): layouts left out (comma separated) - a map another mod
-- cannot draw (its art missing) ends the game.
--
-- The file: per layout a line "L <name> <first map> <fingerprint> <width>", then per cell and want
-- "x y player enemy dx dz ty tier frameH score lack" (kinds "-" for none; dx, dz the target's whole
-- cells off the one that stands the player's Pokemon on the player's cell, as Stage.search tries
-- them), or
-- "x y player enemy none" where no stage fits.
-- Run from the engine root:
--   POKEPORT_GAME=firered POKEPORT_VERSION=firered \
--   POKEPORT_DRIVER=mods/gen3-hd-sprites/tests/drivers/stage_table.lua love .

local function env(name)
  local v = os.getenv(name)
  if v == "" then return nil end
  return v
end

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
  local hd = game.mods.exports["gen3-hd-sprites"]
  hd.setScene(true)
  local Sc = hd._core().scene
  local World = Sc._world
  if not World then log("FAIL no Scene._world") return end
  local mode = env("STAGE_MODE") or "census"
  local skip = {}
  for n in (env("STAGE_SKIP") or ""):gmatch("[^,]+") do skip[n] = true end
  -- (the relief, built once and kept - read back after - as the frame hook builds it in play: the
  -- stages stand on its ground, as a player's do once it is built. Without it, no table)
  local function relief()
    local st, why
    local t0 = love.timer.getTime()
    for _ = 1, 2000000 do
      st, why = hd._reliefStep()
      if st ~= "running" and st ~= "idle" then break end
      U.wait(1)
    end
    log(("relief: %s %s (%.0f s)"):format(tostring(st), tostring(why), love.timer.getTime() - t0))
    return st == "ready"
  end
  if mode == "relief" then relief() end
  if mode == "layouts" then
    -- (each layout's map loaded as generate loads it, its cells read back against the layout's)
    local Map = require("src.core.game3.map")
    local f = io.open(env("SHOT_DIR") .. "/layouts.txt", "w")
    local n, set = 0, 0
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      if L and L.name and L.w then
        local cells = {}
        if L.grid and not L.alternateOf and #(L.maps or {}) > 0 and not skip[L.name] then
          table.sort(L.maps)
          if pcall(Map.load, nil, game, L.maps[1], { x = 1, y = 1, facing = "up" }) then
            U.wait(1)
            local ML = Map.currentDef().midLayout
            for y = 0, L.h - 1 do
              for x = 0, L.w - 1 do
                local i = y * L.w + x
                local m = ML:midAt(x, y)
                if m ~= (L.grid:byte(i * 2 + 1) + L.grid:byte(i * 2 + 2) * 256) % 1024 then
                  cells[#cells + 1] = i .. ":" .. tostring(m)
                end
              end
            end
            if #cells > 0 then
              set = set + 1
              log(L.name, table.concat(cells, ","))
            end
          else
            log("not loaded", L.name)
          end
        end
        f:write(L.name, " ", L.w, #cells > 0 and (" " .. table.concat(cells, ",")) or "", "\n")
        n = n + 1
      end
    end
    f:close()
    log(("layouts: %d, %d with cells set as they load"):format(n, set))
  elseif mode == "census" then
    local ids = World.layoutIds()
    local total, outdoor, layouts, maps = 0, 0, 0, 0
    local rows = {}
    for _, id in ipairs(ids) do
      local L = World.layout(id)
      if L and L.grid and not L.alternateOf and #(L.maps or {}) > 0 then
        layouts = layouts + 1
        maps = maps + #L.maps
        local n = 0
        for i = 0, L.w * L.h - 1 do
          local v = L.grid:byte(i * 2 + 1) + L.grid:byte(i * 2 + 2) * 256
          if math.floor(v / 1024) % 4 == 0 then n = n + 1 end
        end
        total = total + n
        if L.outdoor then outdoor = outdoor + n end
        rows[#rows + 1] = { L.name or tostring(id), n, L.outdoor }
      end
    end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(25, #rows) do log(("%-48s %6d %s"):format(rows[i][1], rows[i][2], rows[i][3] and "outdoor" or "")) end
    log(("layouts %d (maps %d): walkable cells %d, outdoors %d"):format(layouts, maps, total, outdoor))
  elseif mode == "generate" then
    if not relief() then log("FAIL no relief") return end
    local Map = require("src.core.game3.map")
    local Player = require("src.core.game3.player")
    local Runtime = require("src.core.game3.runtime")
    local slice, of = (env("STAGE_SLICE") or "1/1"):match("(%d+)/(%d+)")
    slice, of = tonumber(slice), tonumber(of)
    local only
    if env("STAGE_LAYOUTS") then
      only = {}
      for n in env("STAGE_LAYOUTS"):gmatch("[^,]+") do only[n] = true end
    end
    -- (the models kept as every spec is readied once: the same stages, tests/drivers/stage_narrow.lua;
    -- and the search's own, never a table's)
    Sc.wideStage, Sc.noTable = true, true
    local out = io.open(env("SHOT_DIR") .. "/stages_" .. slice .. ".txt", "w")
    local STAND = { grass = true, sand = true, water = true, floor = true }
    local DIRS = { { "up", 0, -1 }, { "down", 0, 1 }, { "left", -1, 0 }, { "right", 1, 0 } }
    local function fnv(s)
      local h = 2166136261
      for i = 1, #s do h = bit.band(bit.bxor(h, s:byte(i)) * 16777619, 0xFFFFFFFF) end
      return bit.tohex(h)
    end
    local function stand(x, y, facing, surfing)
      local sess = Runtime.getSession()
      if sess then sess.x, sess.y = x, y end
      Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
      Player.targetX, Player.targetY, Player.facing, Player.moving = x, y, facing, false
      Player.surfing = surfing == true
    end
    local layoutsDone, cellsDone, builds, entries = 0, 0, 0, 0
    local t0 = love.timer.getTime()
    local k = 0
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      -- (FireRed's unused prototype islands: no map leads there)
      if L and L.grid and not L.alternateOf and #(L.maps or {}) > 0 and (not only or only[L.name])
          and not tostring(L.name):find("PROTOTYPE", 1, true) then
        k = k + 1
        -- (skipped after the slices are dealt: a slice's rest made again leaves out what it made)
        if (k - 1) % of == slice - 1 and not skip[L.name] then
          table.sort(L.maps)
          local mapId = L.maps[1]
          local okM = pcall(Map.load, nil, game, mapId, { x = 1, y = 1, facing = "up" })
          if not okM then
            log("not loaded", L.name, mapId)
          else
            U.wait(1)
            out:write(("L %s %s %s %d\n"):format(L.name, mapId, fnv(L.grid .. tostring(L.pair)), L.w))
            for y = 0, L.h - 1 do
              for x = 0, L.w - 1 do
                local v = L.grid:byte((y * L.w + x) * 2 + 1) + L.grid:byte((y * L.w + x) * 2 + 2) * 256
                if math.floor(v / 1024) % 4 == 0 then
                  cellsDone = cellsDone + 1
                  -- the cell's kinds, off a first search's window (a wild battle, facing up)
                  stand(x, y, "up", false)
                  local s = Sc.forBattle({}, nil, nil, true)
                  builds = builds + 1
                  local done = {}
                  local function record(sc, key)
                    done[key] = true
                    entries = entries + 1
                    local stg = sc and sc.stage
                    local wp, we = key:match("^(%S+) (%S+)$")
                    if stg then
                      -- (the target as Stage.search tries it: whole cells off the one that stands
                      -- the player's Pokemon on the player's cell)
                      local px, pz = stg.feet.player[1] - stg.tx, stg.feet.player[2] - stg.tz
                      local fx, fz = stg.tx - (x + 0.5 - px), stg.tz - (y + 0.5 - pz)
                      local dx, dz = math.floor(fx + 0.5), math.floor(fz + 0.5)
                      if math.abs(fx - dx) > 1e-6 or math.abs(fz - dz) > 1e-6 then
                        log("not whole cells", L.name, x, y, fx, fz)
                      end
                      out:write(("%d %d %s %s %d %d %.9g %d %.9g %.9g %.9g\n"):format(x, y, wp, we, dx, dz,
                        stg.ty or 0, stg.tier or 0, sc.frameH or 0, stg.score or 0, stg.lack or 0))
                    else
                      out:write(("%d %d %s %s none\n"):format(x, y, wp, we))
                    end
                  end
                  local function keyOf(w) return (w and w.player or "-") .. " " .. (w and w.enemy or "-") end
                  local grid = s and s.grid
                  if s then record(s, keyOf(s.want)) end
                  if grid then
                    local function kindAt(cx, cy)
                      local c = grid.at(cx, cy)
                      return c and STAND[c.kind] and c.kind or nil
                    end
                    local here = kindAt(x, y)
                    -- every (facing, trainer or not, surfing) a battle there may come with
                    local combos = {}
                    for _, d in ipairs(DIRS) do
                      local ahead = kindAt(x + d[2], y + d[3])
                      combos[#combos + 1] = { d[1], false, false, here, (here ~= "grass" and ahead == "water") and "water" or here }
                      -- (a trainer stands on the cell the player faces: never a wall's)
                      if ahead then combos[#combos + 1] = { d[1], true, false, here, ahead } end
                    end
                    if here == "water" then combos[#combos + 1] = { "up", false, true, "water", "water" } end
                    for _, c in ipairs(combos) do
                      local key = (c[4] or "-") .. " " .. (c[5] or "-")
                      if not done[key] then
                        stand(x, y, c[1], c[3])
                        local sc = Sc.forBattle(c[2] and { trainerId = 1 } or {}, nil, nil, true)
                        builds = builds + 1
                        local got = sc and keyOf(sc.want) or key
                        if sc and got ~= key then log("want mismatch", L.name, x, y, key, got) end
                        record(sc, key)
                      end
                    end
                  end
                end
              end
            end
            layoutsDone = layoutsDone + 1
            out:flush()
            log(("%s: %d cells so far, %d builds, %d entries, %.0f s"):format(L.name, cellsDone, builds, entries,
              love.timer.getTime() - t0))
          end
        end
      end
    end
    out:close()
    log(("generated: %d layouts, %d cells, %d builds, %d entries in %.0f s"):format(layoutsDone, cellsDone, builds,
      entries, love.timer.getTime() - t0))
  end
  if mode == "spots" then
    if not relief() then log("FAIL no relief") return end
    local Map = require("src.core.game3.map")
    local Player = require("src.core.game3.player")
    local Runtime = require("src.core.game3.runtime")
    local slice, of = (env("STAGE_SLICE") or "1/1"):match("(%d+)/(%d+)")
    slice, of = tonumber(slice), tonumber(of)
    local step = tonumber(env("STAGE_STEP") or "4")
    local only
    if env("STAGE_LAYOUTS") then
      only = {}
      for n in env("STAGE_LAYOUTS"):gmatch("[^,]+") do only[n] = true end
    end
    Sc.wideStage, Sc.noTable = true, true
    local out = io.open(env("SHOT_DIR") .. "/spots_" .. slice .. ".txt", "w")
    local CLASSES = {
      { "land", { player = "clear", enemy = "clear" }, false },
      { "fish", { player = "clear", enemy = "water" }, false },
      { "surf", { player = "water", enemy = "water" }, true },
    }
    local function fnv(s)
      local h = 2166136261
      for i = 1, #s do h = bit.band(bit.bxor(h, s:byte(i)) * 16777619, 0xFFFFFFFF) end
      return bit.tohex(h)
    end
    local function stand(x, y, surfing)
      local sess = Runtime.getSession()
      if sess then sess.x, sess.y = x, y end
      Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
      Player.targetX, Player.targetY, Player.facing, Player.moving = x, y, "up", false
      Player.surfing = surfing == true
    end
    local W = Sc.Stage and Sc.Stage.WEIGHTS or { distance = -0.5 }
    local layoutsDone, builds = 0, 0
    local t0 = love.timer.getTime()
    local k = 0
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      if L and L.grid and not L.alternateOf and #(L.maps or {}) > 0 and (not only or only[L.name])
          and not tostring(L.name):find("PROTOTYPE", 1, true) then
        k = k + 1
        if (k - 1) % of == slice - 1 and not skip[L.name] then
          table.sort(L.maps)
          local mapId = L.maps[1]
          log("loading " .. tostring(L.name))
          local okM = pcall(Map.load, nil, game, mapId, { x = 1, y = 1, facing = "up" })
          if not okM then
            log("not loaded", L.name, mapId)
          else
            U.wait(1)
            out:write(("L %s %s %s %d %d\n"):format(L.name, mapId, fnv(L.grid .. tostring(L.pair)), L.w, L.h))
            local function walkable(x, y)
              if x < 0 or y < 0 or x >= L.w or y >= L.h then return false end
              local v = L.grid:byte((y * L.w + x) * 2 + 1) + L.grid:byte((y * L.w + x) * 2 + 2) * 256
              return math.floor(v / 1024) % 4 == 0
            end
            for by = 0, L.h - 1, step do
              for bx = 0, L.w - 1, step do
                -- (the block's walkable cell nearest its middle)
                local ax, ay, bestD
                local mx, my = bx + (step - 1) / 2, by + (step - 1) / 2
                for y = by, math.min(by + step - 1, L.h - 1) do
                  for x = bx, math.min(bx + step - 1, L.w - 1) do
                    if walkable(x, y) then
                      local d = (x - mx) ^ 2 + (y - my) ^ 2
                      if not bestD or d < bestD then ax, ay, bestD = x, y, d end
                    end
                  end
                end
                if ax then
                  local water = nil
                  for _, cl in ipairs(CLASSES) do
                    if cl[1] == "land" or water then
                      Sc.forceWant = cl[2]
                      stand(ax, ay, cl[3])
                      -- (STAGE_FULL=1: full builds, as a battle at the spot makes)
                      local okS, sc = pcall(Sc.forBattle, {}, nil, nil, env("STAGE_FULL") ~= "1")
                      builds = builds + 1
                      local stg = okS and sc and sc.stage
                      if cl[1] == "land" then
                        -- (is there water in the window: else no fishing or surfing here)
                        water = false
                        local grid = okS and sc and sc.grid
                        if grid then
                          for j = 0, grid.h - 1 do
                            for i = 0, grid.w - 1 do
                              if grid.rows[j][i].kind == "water" then water = true; break end
                            end
                            if water then break end
                          end
                        end
                      end
                      if stg and stg.feet then
                        local px, pz = stg.feet.player[1] - stg.tx, stg.feet.player[2] - stg.tz
                        local fx, fz = stg.tx - (ax + 0.5 - px), stg.tz - (ay + 0.5 - pz)
                        local dx, dz = math.floor(fx + 0.5), math.floor(fz + 0.5)
                        -- (its rank without the search's pull towards the player's own cell: the
                        -- spots from every cell compared as one)
                        local q = (stg.rank or stg.score or 0) - W.distance * (stg.moved or 0)
                        -- (STAGE_FEET=1: what each side's feet stand on, logged)
                        if env("STAGE_FEET") == "1" and sc.grid then
                          for _, side in ipairs({ "player", "enemy" }) do
                            local fx, fz = math.floor(stg.feet[side][1]), math.floor(stg.feet[side][2])
                            local c = sc.grid.at(fx, fz)
                            for dz = -1, 2 do
                              local row = {}
                              for dx = -1, 1 do
                                local n = sc.grid.at(fx + dx, fz + dz)
                                row[#row + 1] = n and ("%s/%.2f/%s/%s"):format(n.kind, n.top or 0, n.up and "up" or "-",
                                  n.model and "M" or "-") or "nil"
                              end
                              log(("  row %+d: %s"):format(dz, table.concat(row, "  ")))
                            end
                            log(("feet %s %d,%d %s %s at %d,%d: kind %s top %s up %s furniture %s model %s"):format(L.name, ax, ay,
                              cl[1], side, fx, fz, tostring(c and c.kind), tostring(c and c.top), tostring(c and c.up),
                              tostring(c and c.furniture), tostring(c and c.model and c.model.model and c.model.model.spec
                              and c.model.model.spec.name or c and c.model)))
                          end
                        end
                        -- (and where each side's feet stand, map cells)
                        out:write(("S %d %d %s %d %d %.17g %d %.17g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %s\n"):format(ax, ay, cl[1],
                          dx, dz, stg.ty or 0, stg.tier or 0, sc.frameH or 0, stg.score or 0, q, stg.lack or 0,
                          stg.feet.player[1], stg.feet.player[2], stg.feet.enemy[1], stg.feet.enemy[2],
                          Sc.spotsHash and sc.grid and Sc.spotsHash(sc.grid) or "-"))
                      end
                    end
                  end
                  Sc.forceWant = nil
                end
              end
            end
            layoutsDone = layoutsDone + 1
            out:flush()
            log(("%s: %d builds so far, %.0f s"):format(L.name, builds, love.timer.getTime() - t0))
          end
        end
      end
    end
    out:close()
    log(("spots: %d layouts, %d builds in %.0f s"):format(layoutsDone, builds, love.timer.getTime() - t0))
  end
  if mode == "trim" then
    if not relief() then log("FAIL no relief") return end
    local Map = require("src.core.game3.map")
    local Player = require("src.core.game3.player")
    local Runtime = require("src.core.game3.runtime")
    local step = tonumber(env("STAGE_STEP") or "3")
    local only
    if env("STAGE_LAYOUTS") then
      only = {}
      for n in env("STAGE_LAYOUTS"):gmatch("[^,]+") do only[n] = true end
    end
    local function stand(x, y, facing)
      local sess = Runtime.getSession()
      if sess then sess.x, sess.y = x, y end
      Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
      Player.targetX, Player.targetY, Player.facing, Player.moving = x, y, facing, false
      Player.surfing = false
    end
    local function digest(found)
      local out = {}
      for _, pl in ipairs(found or {}) do
        out[#out + 1] = tostring(pl.model and pl.model.spec and pl.model.spec.name) .. "@" .. tostring(pl.cx) .. "," .. tostring(pl.cy)
      end
      table.sort(out)
      return table.concat(out, " "), #out
    end
    Sc.recordFound, Sc._trimAll = true, true
    -- (every window as asked, not the nearest battle spot's or its kept scene)
    Sc.noSpots = true
    local dump = env("STAGE_DUMP") == "1"
    local n, differ, placed, tOn, tOff = 0, 0, 0, 0, 0
    local cell, k = 0, 0
    local slice, of = (env("STAGE_SLICE") or "1/1"):match("(%d+)/(%d+)")
    slice, of = tonumber(slice), tonumber(of)
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      local mine = false
      if L and L.grid and not L.alternateOf and #(L.maps or {}) > 0 and (not only or only[L.name])
          and not tostring(L.name):find("PROTOTYPE", 1, true) then
        k = k + 1
        mine = (k - 1) % of == slice - 1 and not skip[L.name]
      end
      if mine then
        table.sort(L.maps)
        -- (named first: a map whose art is missing ends the game, STAGE_SKIP it)
        log("loading " .. tostring(L.name))
        if pcall(Map.load, nil, game, L.maps[1], { x = 1, y = 1, facing = "up" }) then
          U.wait(1)
          local here = 0
          for y = 0, L.h - 1 do
            for x = 0, L.w - 1 do
              local v = L.grid:byte((y * L.w + x) * 2 + 1) + L.grid:byte((y * L.w + x) * 2 + 2) * 256
              if math.floor(v / 1024) % 4 == 0 then
                cell = cell + 1
                if cell % step == 0 then
                  stand(x, y, ({ "up", "down", "left", "right" })[cell % 4 + 1])
                  Sc.TRIM_CANDIDATES, Sc.lastFound = true, nil
                  local t = love.timer.getTime()
                  local a = Sc.forBattle({}, nil, nil, false)
                  tOn = tOn + love.timer.getTime() - t
                  local da, na = digest(Sc.lastFound)
                  -- (STAGE_DUMP=1: each trimmed build's buildings logged, the untrimmed one not
                  -- built - two runs' logs compared, the code changed between them)
                  local b, db = a, da
                  if dump then
                    log(("FOUND %s %d,%d: %s [%s]"):format(L.name, x, y, a and "built" or "none", da))
                  else
                    Sc.TRIM_CANDIDATES, Sc.lastFound = false, nil
                    t = love.timer.getTime()
                    b = Sc.forBattle({}, nil, nil, false)
                    tOff = tOff + love.timer.getTime() - t
                    db = digest(Sc.lastFound)
                  end
                  Sc.TRIM_CANDIDATES = true
                  n, here, placed = n + 1, here + 1, placed + na
                  if (a == nil) ~= (b == nil) or da ~= db then
                    differ = differ + 1
                    if differ <= 30 then
                      log(("DIFFER %s %d,%d: trimmed [%s] / every [%s]"):format(L.name, x, y, da, db))
                    end
                  end
                  collectgarbage()
                end
              end
            end
          end
          log(("%s: %d built, %d differ so far"):format(L.name, here, differ))
        else
          log("not loaded", L.name)
        end
      end
    end
    Sc.recordFound, Sc._trimAll, Sc.TRIM_CANDIDATES, Sc.noSpots = nil, nil, true, nil
    log(("trim: %d builds, %d buildings found, %d differ; trimmed %.1f s, every %.1f s"):format(n, placed, differ, tOn, tOff))
    log(differ == 0 and n > 0 and "PASS" or "FAIL")
    return
  end
  if mode == "check" then
    if not relief() then log("FAIL no relief") return end
    local Map = require("src.core.game3.map")
    local Player = require("src.core.game3.player")
    local Runtime = require("src.core.game3.runtime")
    local core = hd._core()
    local step = tonumber(env("STAGE_STEP") or "3")
    local only
    if env("STAGE_LAYOUTS") then
      only = {}
      for n in env("STAGE_LAYOUTS"):gmatch("[^,]+") do only[n] = true end
    end
    local function stand(x, y, facing)
      local sess = Runtime.getSession()
      if sess then sess.x, sess.y = x, y end
      Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
      Player.targetX, Player.targetY, Player.facing, Player.moving = x, y, facing, false
      Player.surfing = false
    end
    local function near(a, b) return math.abs((a or 0) - (b or 0)) < 1e-6 end
    local function same(a, b)
      if not a or not b then return a == b end
      local p, q = a.stage, b.stage
      return near(p.tx, q.tx) and near(p.tz, q.tz) and near(p.ty, q.ty) and p.tier == q.tier
        and near(a.frameH, b.frameH) and near(p.feet.player[1], q.feet.player[1]) and near(p.feet.enemy[2], q.feet.enemy[2])
        and near(a.to.ty, b.to.ty) and near(a.to.yaw, b.to.yaw) and near(a.to.pitch, b.to.pitch)
    end
    local n, hits, differ, why, seen, tTable, tLive, nTable = 0, 0, 0, {}, {}, 0, 0, 0
    local cell = 0
    local slice, of = (env("STAGE_SLICE") or "1/1"):match("(%d+)/(%d+)")
    slice, of = tonumber(slice), tonumber(of)
    local k = 0
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      local mine = false
      if L and L.grid and not L.alternateOf and #(L.maps or {}) > 0 and (not only or only[L.name])
          and not tostring(L.name):find("PROTOTYPE", 1, true) then
        k = k + 1
        mine = (k - 1) % of == slice - 1 and not skip[L.name]
      end
      if mine then
        table.sort(L.maps)
        if pcall(Map.load, nil, game, L.maps[1], { x = 1, y = 1, facing = "up" }) then
          U.wait(1)
          for y = 0, L.h - 1 do
            for x = 0, L.w - 1 do
              local v = L.grid:byte((y * L.w + x) * 2 + 1) + L.grid:byte((y * L.w + x) * 2 + 2) * 256
              if math.floor(v / 1024) % 4 == 0 then
                cell = cell + 1
                if cell % step == 0 then
                  local facing = ({ "up", "down", "left", "right" })[cell % 4 + 1]
                  -- (each build its own battle: forBattle keeps a battle's scene)
                  local trainer = cell % 3 == 0
                  stand(x, y, facing)
                  Sc.noTable = false
                  local t = love.timer.getTime()
                  local a = Sc.forBattle({ trainerId = trainer and 1 or nil }, nil, nil, true)
                  local dt = love.timer.getTime() - t
                  local how = tostring(core.stats.sceneTable)
                  Sc.noTable = true
                  t = love.timer.getTime()
                  local b = Sc.forBattle({ trainerId = trainer and 1 or nil }, nil, nil, true)
                  if a and b and a == b then log("FAIL the same scene twice") return end
                  tLive = tLive + love.timer.getTime() - t
                  n = n + 1
                  if a and a.fromTable then
                    hits, tTable, nTable = hits + 1, tTable + dt, nTable + 1
                    if not same(a, b) then
                      differ = differ + 1
                      if differ <= 30 then
                        log(("DIFFER %s %d,%d %s: table %s,%s ty %s tier %s / live %s"):format(L.name, x, y, how,
                          a.stage.tx, a.stage.tz, a.stage.ty, a.stage.tier,
                          b and (b.stage.tx .. "," .. b.stage.tz .. " ty " .. tostring(b.stage.ty) .. " tier " .. b.stage.tier) or "none"))
                      end
                    end
                  else
                    if (how:find("^changed") or how:find("^not as")) and not seen[how] then log("  " .. how .. " (at " .. x .. "," .. y .. ")") end
                    seen[how] = true
                    local k = how:gsub("%s[%w_]+%s%d+,%d+$", ""):gsub(": .*$", ": (layouts)")
                    why[k] = (why[k] or 0) + 1
                  end
                end
              end
            end
          end
          log(("%s: %d built, %d read, %d differ"):format(L.name, n, hits, differ))
        else
          log("not loaded", L.name)
        end
      end
    end
    Sc.noTable = false
    for k, c in pairs(why) do log(("  searched (%s): %d"):format(k, c)) end
    log(("check: %d battles, %d read from the table, %d differ; table %.1f ms each, search %.1f ms each"):format(
      n, hits, differ, nTable > 0 and tTable / nTable * 1000 or 0, n > 0 and tLive / n * 1000 or 0))
    log(differ == 0 and hits > 0 and "PASS" or "FAIL")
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
