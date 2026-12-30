-- Battle Scene: Overworld (Gen 3). The battle's wallpaper and pads give way to the map around
-- where the battle started, in 2.5D: its tiles laid out on the ground in perspective, what blocks
-- a step stood up as cards, the distance fading into haze, a soft shadow under each side's
-- Pokemon. The battle's own sprites, move animations and UI are drawn over it as they always are.
--
--   src/scene/cells.lua    the map window around the player, each cell's kind and upright run
--   src/scene/stage.lua    where the camera aims, so both sides stand on fitting open ground
--   src/scene/camera.lua   the camera, in the battle canvas's own pixels, and the entrance glide
--   src/scene/render.lua   the meshes and the shader
--
-- Once per battle (the first frame of a new battle state) the window is read and the stage
-- searched; a battle with no map, or no stage that fits, keeps the game's wallpaper. The intro
-- glides the camera from straight above the player (the field's view) down to the stage, as
-- the battlers slide in. The world is drawn by WoobleView's battle composite (hd.world, the
-- "world" item): zoomed with the battlers by Battle Fit, across the whole view with Fill Screen.

return function(deps)
  local Camera, Cells, Stage, Render, Trees = deps.Camera, deps.Cells, deps.Stage, deps.Render, deps.Trees
  local Light = deps.Light                        -- (optional: src/scene/light.lua, Emerald 3DS's light)
  local Lighting = deps.Lighting                  -- (optional: src/scene/lighting.lua, Emerald 3DS's sun)
  -- (optional: src/scene/sunfx.lua, the sun's rays, dust and bloom, drawn by the renderer)
  if Render and deps.SunFx then Render.SunFx = deps.SunFx end
  -- (optional: src/scene/weather.lua, the rain, sand, ash and fog in the scene; its noise is the
  -- dapples', its particles placed as the motes are)
  if Render and deps.Weather then
    Render.Weather = deps.Weather
    deps.Weather.noise = deps.Light and deps.Light.dappleNoise
    deps.Weather.random = deps.SunFx and deps.SunFx.moteRandom
  end
  -- (optional: src/scene/screenfx.lua, the diorama's blur and the entrance's effects)
  if Render and deps.ScreenFx then Render.ScreenFx = deps.ScreenFx end
  -- (optional: src/scene/battle_weather.lua, the terrain's motes drawn after the weather)
  if Render and deps.BattleWeather then Render.BattleWeather = deps.BattleWeather end
  local hd = deps.hd

  local Scene = { enabled = false, Camera = Camera, Stage = Stage, Tune = deps.Tune, Trees = deps.Trees, Relief = deps.Relief }
  -- (optional: src/scene/orbit.lua, the Battle Camera: the view turned by the player)
  local Orbit = deps.Orbit
  Scene.Orbit = Orbit

  -- love.graphics as it really is (the functions WoobleView wraps, unwrapped; love.graphics
  -- looked up once, its fields coming through the sandbox)
  local loveGraphics
  local G = setmetatable({}, { __index = function(_, k)
    local f = hd.real[k]
    if f ~= nil then return f end
    loveGraphics = loveGraphics or love.graphics
    return loveGraphics[k]
  end })

  -- the window of cells read around the player (columns either side, rows north and south): the
  -- stage may be up to Stage.REACH tiles off - Stage.FAR where nothing near is fair, and its view
  -- reaches a few rows south of it - and a zoomed-out or filled view shows far north
  Scene.WEST, Scene.EAST, Scene.NORTH, Scene.SOUTH = 30, 30, 46, 26
  -- the battle canvas's feet points and sprite boxes (the enemy's 64x64 pic centred at (176, 40),
  -- the player's at (72, 80)), and where the shadows lie
  Scene.FEET = { enemy = { 176, 70 }, player = { 72, 114 } }
  Scene.SPRITES = { enemy = { 144, 8, 208, 72 }, player = { 40, 48, 104, 112 } }
  Scene.SHADOW = { enemy = { 176, 70, 26, 6 }, player = { 72, 115, 32, 7 } }
  Scene.SHADOW_ALPHA = 0.7
  -- a double battle's four (the game's: the player's pics centred at (32, 80) and (90, 88), the
  -- foes' at (200, 40) and (152, 32)), as the stage search checks them: each its side's feet and
  -- box moved with it. Where they rest (the spread at 1, fit.doublesOwnSize); in singles terms
  -- the sides' feet above only set the middle
  Scene.DOUBLE_SPOTS = {}
  for _, d in ipairs({ { "player", 32, 80 }, { "enemy", 200, 40 }, { "player", 90, 88 }, { "enemy", 152, 32 } }) do
    local side = d[1]
    local du, dv = d[2] - (side == "player" and 72 or 176), d[3] - (side == "player" and 80 or 40)
    local f, r = Scene.FEET[side], Scene.SPRITES[side]
    Scene.DOUBLE_SPOTS[#Scene.DOUBLE_SPOTS + 1] = { side = side, foot = { f[1] + du, f[2] + dv },
      rect = { r[1] + du, r[2] + dv, r[3] + du, r[4] + dv } }
  end
  if Orbit then Orbit.Camera, Orbit.Stage, Orbit.FEET, Orbit.SPRITES = Camera, Stage, Scene.FEET, Scene.SPRITES end
  -- (without src/scene/light.lua: the haze from 14 to 48 tiles, 0.9 at most, indoors 6 to 22)
  Scene.FOG = { outdoor = { 14, 48, 0.9 }, indoor = { 6, 22, 1 } }
  -- the view's reach (tiles along the ground from the player's cell or the battle's middle,
  -- whichever is nearer): the world clear within [1], faded into the sky behind it by [2], and
  -- nothing built past [2] + VIEW_MARGIN. Half a battle's window lies past it - its build, its
  -- upload and its drawing every frame. The entrance's first view, the field as the player saw
  -- it round them, lies within [1] (on a 21:9 window, 13 tiles to its corners). nil: all of it.
  Scene.VIEW_RANGE = { 16, 22 }
  Scene.VIEW_MARGIN = 1.5
  -- the sky behind the world (Emerald 3DS clears to the battle's backdrop colour: the wallpaper's
  -- top row here), and the haze's colour without light.lua
  Scene.HAZE = { outdoor = { 0.80, 0.87, 0.93 }, indoor = { 0, 0, 0 } }
  -- a world a mod gives the battles of a terrain key (Scene.setWorld, exports.registerBattleWorld)
  -- in place of the map: a floor in its colour (or its picture, one every WORLD_TILE tiles, out to
  -- WORLD_REACH tiles in WORLD_STEP squares), hazing over wholly (WORLD_HAZE) as the outdoors does
  -- and dissolving into its sky picture between WORLD_DISSOLVE's view depths (shares of the
  -- camera's distance: at rest solid from the foe's feet down, canvas row 63, all sky from row 44 up -
  -- the top of what Battle Fit shows). No field weather, no time of
  -- day, no sun's dapples, rays or motes there; a battle's own weather and terrain still show
  Scene.WORLD_HAZE, Scene.WORLD_DISSOLVE, Scene.WORLD_TILE = 1.0, { 1.12, 1.32 }, 6
  Scene.WORLD_REACH, Scene.WORLD_STEP = 48, 8
  -- (its haze from WORLD_FOG[1] of the camera's distance over WORLD_FOG[2] more: wholly haze where
  -- the floor meets the sky)
  Scene.WORLD_FOG = { 0.85, 0.45 }
  -- (a plain floor's soft streaks: its colour times 1 +- this)
  Scene.WORLD_GRAIN = 0.07
  -- its props (spec.props): pictures standing on the floor as cards, x tiles across and z away
  -- from the camera from the battle's middle (at rest the foe's feet about (1.7, 0.6), the player's
  -- Pokemon's about (-1.1, -1.5); a tile is a metre, Scene.METRES_PER_TILE), h tiles tall. Each
  -- turns to face the camera as it turns, leant back WORLD_PROP_LEAN (the battle's resting pitch:
  -- at rest it shows as tall as it is drawn, as the battlers do), hazes from WORLD_PROP_FOG[1] to
  -- [2] of the camera's distance to at most [3] of the world's haze (scenery stands out of the
  -- haze, never wholly lost in it), and never dissolves - where the floor has, its foot stands
  -- in a mist of the haze WORLD_PROP_MIST tiles deep; its soft shadow WORLD_PROP_SHADOW of the
  -- card's width across and deep. At most WORLD_PROPS_MAX, each at most WORLD_PROP_TALLEST tall
  Scene.WORLD_PROP_LEAN = math.rad(30)
  Scene.WORLD_PROP_FOG = { 1.15, 4.0, 0.8 }
  Scene.WORLD_PROP_SHADOW = { 0.5, 0.22 }
  Scene.WORLD_PROP_MIST = 0.5
  Scene.WORLD_PROPS_MAX, Scene.WORLD_PROP_TALLEST = 64, 48
  -- indoors, the emptiness past a room's walls (the camera pulled back for a big Pokemon) is not
  -- black but a soft dark gradient in the room's own colour (roomFill: the average of what the
  -- first frame shows, its dark pixels left out): this share of it at the canvas's foot, FILL_TOP
  -- at its top
  Scene.FILL, Scene.FILL_TOP = 0.42, 0.16
  -- outdoors the sky is a gradient too: the battle's sky colour at the horizon (the canvas's
  -- foot), deepening toward SKY_DEEP at the top by SKY_DEPTH; both tinted by the time of day, the
  -- top darker still at night (SKY_NIGHT of the moonlight), flatter under rain, sand, ash or fog
  -- (SKY_DULL of the way back to the horizon's colour)
  Scene.SKY_DEEP, Scene.SKY_DEPTH = { 0.30, 0.52, 0.88 }, 0.55
  Scene.SKY_NIGHT, Scene.SKY_DULL = 0.45, 0.75
  -- a sunset's glow: the horizon warmed toward SUNSET by SUNSET_GLOW and the sky above toward
  -- DUSK by DUSK_GLOW, as far as the hour is a sunset's (Scene.sunset: full 17:00-18:00, easing in
  -- from 15:00 and out by 20:00; a dawn DAWN as much, about 5:00-7:00)
  Scene.SUNSET, Scene.SUNSET_GLOW = { 1.00, 0.60, 0.34 }, 0.65
  Scene.DUSK, Scene.DUSK_GLOW = { 0.46, 0.36, 0.62 }, 0.35
  Scene.DAWN = 0.35

  --- How much of a sunset's glow the minute of the day has, 0..1 (a dawn's at most Scene.DAWN).
  function Scene.sunset(minute)
    local m = (tonumber(minute) or 720) % 1440
    local function ease(a, b, x) local t = math.max(0, math.min(1, (x - a) / (b - a))) return t * t * (3 - 2 * t) end
    local dusk = ease(900, 1020, m) * (1 - ease(1080, 1200, m))
    local dawn = Scene.DAWN * ease(240, 300, m) * (1 - ease(420, 480, m))
    return math.max(dusk, dawn)
  end
  Scene.GLIDE_FRAMES = 100
  -- the world's scale: a tile (one world unit) is this many metres. The battlers stand in the
  -- world at it (hd.lua's worldSize: the tag's `height`, its art's real height, over the tile's
  -- canvas pixels where its feet stand), the camera zooming out for a giant. (Half a metre was
  -- tried: a 2 m Pokemon stood as tall as a house)
  Scene.METRES_PER_TILE = 1

  -- maps whose battles are shown on another map: by name, the game's prefix left off (EM_). The
  -- Abandoned Ship's cabins and corridors are battled on its deck, outdoors (its maps are caves
  -- by type, the deck too: its battles are outdoors as well); `x, y, facing` where the battle
  -- stands there (none: where the player stands, on the deck itself)
  Scene.STAND_IN = {
    ABANDONED_SHIP_DECK = { map = "ABANDONED_SHIP_DECK", outdoor = true },
    ABANDONED_SHIP_CORRIDORS_1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_CORRIDORS_B1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_ROOMS_1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_ROOMS_B1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_ROOMS2_1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_ROOMS2_B1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_ROOM_B1F = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_CAPTAINS_OFFICE = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_HIDDEN_FLOOR_CORRIDORS = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
    ABANDONED_SHIP_HIDDEN_FLOOR_ROOMS = { map = "ABANDONED_SHIP_DECK", x = 11, y = 12, facing = "up", outdoor = true },
  }


  --- Canvas pixels per tile on the ground under canvas point (u, v) as the battle's settled
  --- camera (s.to) sees it: F over the ground point's depth (the stage's ground height). Nil
  --- when the ray from that point meets no ground (at or above the horizon).
  function Scene.groundScale(s, u, v)
    local pose = s and s.to
    if not (pose and type(u) == "number" and type(v) == "number") then return nil end
    local ty = pose.ty or 0
    local x, z = Camera.ground(pose, u, v, ty)
    if not x then return nil end
    local _, _, depth = Camera.view(pose, x, ty, z)
    if not depth or depth <= Camera.NEAR then return nil end
    return Camera.F / depth
  end

  local INDOOR_KINDS = { indoor = true, building = true, cave = true, underground = true, secret_base = true }

  -- (kept once loaded: the sandbox's require allocates on every call, and the frame's draw asks)
  local reqKept = {}
  local function req(name)
    local m = reqKept[name]
    if m then return m end
    local ok
    ok, m = pcall(require, name)
    m = ok and type(m) == "table" and m or nil
    reqKept[name] = m
    return m
  end
  -- (the battle's own weather and terrain: src/scene/battle_weather.lua, asking through req)
  if deps.BattleWeather then deps.BattleWeather.req = req end

  -- the engine's map, read through what cells.lua asks of it
  -- the stand-in for the map the player is on (Scene.STAND_IN), as engineEnv takes it, and where
  -- the battle stands there; nil for none
  local function standIn()
    local Runtime, Map = req("src.core.game3.runtime"), req("src.core.game3.map")
    local sess = Runtime and Runtime.getSession and Runtime.getSession()
    local id = sess and sess.map
    if type(id) ~= "string" then return nil end
    local prefix, bare = id:match("^(%u+_)(.+)$")
    local to = bare and Scene.STAND_IN[bare]
    if not to then return nil end
    local game = Runtime and Runtime._game
    local mapId = prefix .. to.map
    local def = game and game.data and game.data.maps and game.data.maps[mapId]
    if not (def and Map and type(Map.ensureMidLayout) == "function") then return nil end
    local ok, L = pcall(Map.ensureMidLayout, game, mapId, def)
    if not (ok and L and def.midLayout) then return nil end
    return { def = def, mapId = mapId, outdoor = to.outdoor }, to.x, to.y, to.facing
  end

  -- `alt` (a stand-in map, Scene.STAND_IN): { def, mapId, outdoor } - the window read off that
  -- map alone (no neighbours, its border past its edges), not the one the player is on
  local function engineEnv(alt)
    local Map, Collision = req("src.core.game3.map"), req("src.core.game3.collision")
    -- the collision classes (Gen 3's cells carry the same codes as Gold's): the core module, which
    -- a mod may require in any game
    local Perm = req("src.core.CollPermissions") or req("src.world.gen2.Permissions")
    if not (Map and Collision and type(Map.worldMidAt) == "function" and type(Map.currentDef) == "function") then
      return nil
    end
    local okD, def = pcall(Map.currentDef)
    if alt then okD, def = true, alt.def end
    local layout = okD and type(def) == "table" and def.midLayout
    if not layout then return nil end
    -- (the maps round it, as the engine placed them; a stand-in has none)
    local neighbors = alt and {} or (Map.neighborList or {})
    local worldList = alt and {} or (Map.world or {})
    local function inside(L, x, y) return x >= 0 and y >= 0 and x < (L.width or 0) and y < (L.height or 0) end
    local env = { def = def, indoor = INDOOR_KINDS[tostring(def.kind)] == true }
    -- a room (Emerald 3DS's `indoor`: MAP_TYPE_INDOOR or MAP_TYPE_SECRET_BASE), ending in black
    -- past its edges; a cave ends in its border as a route does
    local mapType = tonumber(def.mapType)
    if mapType then env.walled = mapType == 8 or mapType == 9 else env.walled = env.indoor end
    -- (a stand-in shown as outdoors: the Abandoned Ship's deck, a cave by its map type)
    if alt and alt.outdoor then env.indoor, env.walled, env.outdoor = false, false, true end
    function env.mid(cx, cy) return Map.worldMidAt(cx, cy, def) end
    if alt then
      function env.mid(cx, cy) return layout:midAt(cx, cy), layout.pair or def.pair end
    end
    local W, H = layout.width or 0, layout.height or 0
    -- a connected map's cell, found as the engine finds its art (Map.worldMidAt's fromDir: the
    -- side the cell is off, the connection's offset along it)
    local function neighbour(cx, cy)
      local dir = cy < 0 and "north" or cy >= H and "south" or cx < 0 and "west" or cx >= W and "east" or nil
      if not dir then return nil end
      for _, n in ipairs(neighbors) do
        local L = n.dir == dir and n.def and n.def.midLayout
        if L then
          local off = tonumber(n.offset) or 0
          local nx, ny
          if dir == "north" then nx, ny = cx - off, (L.height or 0) + cy
          elseif dir == "south" then nx, ny = cx - off, cy - H
          elseif dir == "west" then nx, ny = (L.width or 0) + cx, cy - off
          else nx, ny = cx - W, cy - off end
          if inside(L, nx, ny) then return L:collAt(nx, ny), Collision.behaviorOn(n.def, nx, ny) end
        end
      end
    end
    function env.cell(cx, cy)
      if inside(layout, cx, cy) then return layout:collAt(cx, cy), Collision.behaviorOn(def, cx, cy) end
      local c, b = neighbour(cx, cy)
      if c then return c, b end
      for _, e in ipairs(worldList) do
        local L = e.def ~= def and e.def and e.def.midLayout
        if L then
          local nx, ny = cx - (e.ox or 0), cy - (e.oy or 0)
          if inside(L, nx, ny) then return L:collAt(nx, ny), Collision.behaviorOn(e.def, nx, ny) end
        end
      end
      return nil
    end
    -- which map holds a cell (as env.cell finds it): its def, the cell in it, the map's id and
    -- where the map's north-west corner stands in the battle map's cells; nil outside every map.
    -- (The engine pads a layout of odd size to even with a copy of its last row or column -
    -- `width`/`height` - and places and draws its neighbours by that size, as this does; the
    -- map itself is `trueWidth` x `trueHeight`, the layout's own size, and a padding cell is in
    -- no map, as on the GBA, where its border is drawn there)
    local Runtime = req("src.core.game3.runtime")
    local sess = Runtime and Runtime.getSession and Runtime.getSession()
    env.mapId = alt and alt.mapId or (sess and sess.map)
    local whereAny
    function env.where(cx, cy)
      local d, lx, ly, id, ox, oy = whereAny(cx, cy)
      local L = d and d.midLayout
      if not L or lx >= (L.trueWidth or L.width or 0) or ly >= (L.trueHeight or L.height or 0) then return nil end
      return d, lx, ly, id, ox, oy
    end
    function whereAny(cx, cy)
      if inside(layout, cx, cy) then return def, cx, cy, env.mapId, 0, 0 end
      local dir = cy < 0 and "north" or cy >= H and "south" or cx < 0 and "west" or cx >= W and "east" or nil
      for _, n in ipairs(neighbors) do
        local L = n.dir == dir and n.def and n.def.midLayout
        if L then
          local off = tonumber(n.offset) or 0
          local ox, oy
          if dir == "north" then ox, oy = off, -(L.height or 0)
          elseif dir == "south" then ox, oy = off, H
          elseif dir == "west" then ox, oy = -(L.width or 0), off
          else ox, oy = W, off end
          if inside(L, cx - ox, cy - oy) then return n.def, cx - ox, cy - oy, n.mapId or n.map, ox, oy end
        end
      end
      for _, e in ipairs(worldList) do
        local L = e.def ~= def and e.def and e.def.midLayout
        if L then
          local ox, oy = e.ox or 0, e.oy or 0
          if inside(L, cx - ox, cy - oy) then return e.def, cx - ox, cy - oy, e.id, ox, oy end
        end
      end
      return nil
    end
    -- which layout each map is drawn with (World.settle: the one a script swapped into this map,
    -- the one Emerald 3DS draws a neighbour with); a neighbour's cells read off its own (its
    -- metatile, the engine's collision code, the behaviour its pair gives the metatile)
    local World = deps.World
    if World and World.settle then
      local okS, errS = pcall(World.settle, env.mapId, function(x, y) return layout:midAt(x, y) end)
      hd.stats.sceneSwapError = not okS and tostring(errS) or nil
      -- (hd.stats.sceneSwaps: "map=layout" for each map drawn with another than its own)
      local sw = {}
      for _, id in ipairs({ env.mapId }) do
        local A = id and World.swapped(id)
        if A then sw[#sw + 1] = id .. "=" .. A.name end
      end
      for id in pairs(World.NEIGHBOUR_SWAPS or {}) do
        local A = id ~= env.mapId and World.swapped(id)
        if A then sw[#sw + 1] = id .. "=" .. A.name end
      end
      table.sort(sw)
      hd.stats.sceneSwaps = #sw > 0 and table.concat(sw, " ") or nil
      local baseMid, baseCell = env.mid, env.cell
      local IS = req("src.core.game3.scripting.interaction_scripts")
      local function swappedAt(cx, cy)
        local d, lx, ly, id = env.where(cx, cy)
        local A = d and d ~= def and World.swapped(id)
        if not A then return nil end
        local i = ly * A.w + lx
        return A, (A.grid:byte(i * 2 + 1) + A.grid:byte(i * 2 + 2) * 256) % 1024, i, d
      end
      function env.mid(cx, cy)
        local A, m = swappedAt(cx, cy)
        if A then
          local _, pair = baseMid(cx, cy)
          return m, pair
        end
        return baseMid(cx, cy)
      end
      function env.cell(cx, cy)
        local A, m, i, d = swappedAt(cx, cy)
        if A then
          local beh = IS and IS.behaviors and IS.behaviors[d.pair or (d.midLayout and d.midLayout.pair)]
          return A.codes[i], beh and beh[m]
        end
        return baseCell(cx, cy)
      end
    end
    -- the events of the maps the window shows (the battle's, its neighbours, the world round it),
    -- by world cell: sign events and warps
    local signsAt, warpsAt, seenDef = {}, {}, {}
    local Space = package.loaded["src.core.game3.scripting.space"]
    local function addEvents(d, id, ox, oy)
      if type(d) ~= "table" or seenDef[d] then return end
      seenDef[d] = true
      local evs = d.bgEvents
      if type(evs) ~= "table" then
        local b = Space and Space.bundle and Space.bundle.events and id and Space.bundle.events[id]
        evs = b and b.bgEvents
      end
      for _, ev in ipairs(type(evs) == "table" and evs or {}) do
        local x, y = tonumber(ev.x), tonumber(ev.y)
        if ev.type == "sign" and x and y then signsAt[(x + ox) .. "," .. (y + oy)] = true end
      end
      for _, w in ipairs(type(d.warps) == "table" and d.warps or {}) do
        local x, y = tonumber(w.x), tonumber(w.y)
        if x and y then warpsAt[(x + ox) .. "," .. (y + oy)] = true end
      end
    end
    addEvents(def, nil, 0, 0)
    for _, n in ipairs(neighbors) do
      local L = n.def and n.def.midLayout
      if L then
        local off = tonumber(n.offset) or 0
        local ox, oy
        if n.dir == "north" then ox, oy = off, -(L.height or 0)
        elseif n.dir == "south" then ox, oy = off, H
        elseif n.dir == "west" then ox, oy = -(L.width or 0), off
        elseif n.dir == "east" then ox, oy = W, off end
        if ox then addEvents(n.def, n.mapId or n.map, ox, oy) end
      end
    end
    for _, e in ipairs(worldList) do addEvents(e.def, e.id, e.ox or 0, e.oy or 0) end
    function env.signAt(cx, cy) return signsAt[cx .. "," .. cy] == true end
    -- the border block's metatile at any cell, tiled as the engine tiles it past the map's edges,
    -- and whether a metatile of the battle map's tilesets is water (Emerald 3DS's water shapes)
    function env.borderMid(cx, cy)
      local bw, bh = layout.borderWidth or 1, layout.borderHeight or 1
      local mids = layout.borderMids
      if not mids then return nil end
      return mids[(cy % bh) * bw + (cx % bw) + 1]
    end
    local IS = req("src.core.game3.scripting.interaction_scripts")
    local behaviorsOf = IS and IS.behaviors and IS.behaviors[layout.pair or def.pair] or nil
    local waterIds = {}
    local MBw = req("src.core.game3.mb")
    for _, n in ipairs(deps.Roles and deps.Roles.WATER_NAMES or {}) do
      local v = MBw and MBw.id((n:gsub("^MB_", "")))
      if v then waterIds[v] = true end
    end
    function env.waterMid(m)
      return m ~= nil and behaviorsOf ~= nil and waterIds[behaviorsOf[m] or -1] == true
    end
    env.W, env.H = W, H
    function env.doorAt(cx, cy) return warpsAt[cx .. "," .. cy] == true end
    -- a house door's behaviour (Emerald 3DS's HOUSE_DOORS), in the engine's behaviour ids
    local MB = req("src.core.game3.mb")
    local doors = {}
    for _, name in ipairs({ "ANIMATED_DOOR", "PETALBURG_GYM_DOOR", "CLOSED_SOOTOPOLIS_DOOR" }) do
      local v = MB and MB.id(name)
      if v then doors[v] = true end
    end
    function env.isHouseDoor(b) return doors[tonumber(b) or -1] == true end
    -- (without the module: the engine's own fallback, 0x07 / 0xff walls and 0x29 water)
    env.isWall = Perm and Perm.isWall or function(c) return c == 0x07 or c == 0xff end
    env.isWater = Perm and Perm.isWater or function(c) return c == 0x29 end
    env.isSurfable = Collision.isSurfable
    return env
  end

  -- a tileset pair's atlases, as render.lua asks for them
  local tileCache = setmetatable({}, { __mode = "v" })
  local function tilesFor(NativeTileset)
    return function(pair)
      local t = tileCache[pair]
      if t then return t end
      local ok, ts = pcall(NativeTileset.get, pair)
      if not (ok and type(ts) == "table" and ts.image) then return nil end
      t = {
        image = ts.image, overImage = ts.overImage,
        slot = function(mid) return NativeTileset.slotFor(ts, mid) end,
        quad = function(slot) return NativeTileset.quad(ts, slot) end,
        overQuad = function(slot) return ts.overImage and NativeTileset.overQuad(ts, slot) or nil end,
      }
      -- (whether a metatile's art is blank: every texel of its lower layer near black, its upper
      -- layer adding nothing but black or clear; a room's black filler past its walls)
      local blanks = {}
      function t.blank(mid)
        local hit = blanks[mid]
        if hit ~= nil then return hit end
        blanks[mid] = false
        local data = ts.imageData
        local okS, slot = pcall(NativeTileset.slotFor, ts, mid)
        local okQ, q = pcall(NativeTileset.quad, ts, okS and slot or nil)
        if not (data and okS and slot and okQ and q) then return false end
        local function dark(d, quad, clearOk)
          if not (d and quad) then return true end
          local x0, y0, w, h = quad:getViewport()
          local dw, dh = d:getDimensions()
          for y = math.max(0, y0), math.min(dh, y0 + h) - 1 do
            for x = math.max(0, x0), math.min(dw, x0 + w) - 1 do
              local r, g, b, a = d:getPixel(x, y)
              if not (clearOk and a < 0.1) and r + g + b > 0.09 then return false end
            end
          end
          return true
        end
        local okO, oq = pcall(NativeTileset.overQuad, ts, slot)
        blanks[mid] = dark(data, q, false) and dark(ts.overImageData, okO and oq or nil, true)
        return blanks[mid]
      end
      tileCache[pair] = t
      return t
    end
  end

  -- the kind a side's Pokemon wants to stand on (nil: any open ground)
  local STAND = { grass = true, sand = true, water = true, floor = true }
  local AHEAD = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

  -- a room's fill (Scene.FILL): the average colour of a rendered frame `c`, its near-black
  -- pixels (the void) left out, read back from a 32x18 copy; nil when nothing is lit
  local function roomFill(c)
    local ok, small = pcall(G.newCanvas, 32, 18, { dpiscale = 1 })
    if not (ok and small and small.newImageData) then return nil end
    G.push("all")
    G.setCanvas(small)
    G.origin()
    G.setScissor()
    G.setShader()
    G.setDepthMode()
    G.setColor(1, 1, 1, 1)
    G.setBlendMode("replace", "alphamultiply")
    G.draw(c, 0, 0, 0, 32 / c:getWidth(), 18 / c:getHeight())
    G.pop()
    local okD, data = pcall(small.newImageData, small)
    if small.release then pcall(small.release, small) end
    if not (okD and data) then return nil end
    local r, g, b, n = 0, 0, 0, 0
    for y = 0, 17 do
      for x = 0, 31 do
        local pr, pg, pb = data:getPixel(x, y)
        if pr + pg + pb > 0.24 then r, g, b, n = r + pr, g + pg, b + pb, n + 1 end
      end
    end
    if data.release then pcall(data.release, data) end
    if n == 0 then return nil end
    r, g, b = r / n, g / n, b / n
    local k, t = Scene.FILL, Scene.FILL_TOP
    return { r * k, g * k, b * k, top = { r * t, g * t, b * t } }
  end

  -- the wallpaper's top colour (the sky of each terrain), read back once per image
  local tops = setmetatable({}, { __mode = "k" })
  local function topColour(image)
    if not image then return nil end
    local hit = tops[image]
    if hit ~= nil then return hit or nil end
    tops[image] = false
    local ok, c = pcall(G.newCanvas, 1, 1, { dpiscale = 1 })
    if ok and c and c.newImageData then
      G.push("all")
      G.setCanvas(c)
      G.origin()
      G.setScissor()
      G.setShader()
      G.setColor(1, 1, 1, 1)
      G.setBlendMode("replace", "alphamultiply")
      G.draw(image, -8, -2)
      G.pop()
      local okD, data = pcall(c.newImageData, c)
      if okD and data then
        local r, g, b = data:getPixel(0, 0)
        tops[image] = { r, g, b }
      end
    end
    return tops[image] or nil
  end

  -- a soft shadow: a 256x160 layer (as the pads are) with one ellipse on it
  local function shadow(spec)
    local ok, c = pcall(G.newCanvas, 256, 160, { dpiscale = 1 })
    if not ok then return nil end
    G.push("all")
    G.setCanvas(c)
    G.origin()
    G.setScissor()
    G.setShader()
    G.clear(0, 0, 0, 0)
    G.setBlendMode("alpha", "alphamultiply")
    local x, y, rx, ry = spec[1], spec[2], spec[3], spec[4]
    for i = 6, 1, -1 do
      local k = i / 6
      G.setColor(0.05, 0.06, 0.12, 0.2)
      G.ellipse("fill", x, y, rx * k, ry * k, 32)
    end
    G.pop()
    c:setFilter("linear", "linear")
    return c
  end
  local shadows

  -- the trees' art, once a game: Hoenn's assets/scene/trees.png with what it takes from the game's
  -- own drawing read off the player's tiles (Trees.gameArt; false when it cannot be loaded), Kanto's
  -- read off them whole (Trees.kantoArt) through a pair of the scene with its General tileset;
  -- treeCrowns: the art's crowns (graded brighter, src/scene/light.lua)
  local treeRaw
  local treeCrowns
  local kantoTrees = {}     -- [game] = { image, raw } or false
  local hoennTrees = {}     -- [game] = { image, raw, missing } or false
  local pixelSource
  local layoutCtx
  local function treesArt(NativeTileset, grid)
    local Tr = deps.Trees
    if Tr and Tr.kanto then
      -- (read again when the workshop's settings for its cone change: Trees.artKey)
      local game = tostring(deps.Family and deps.Family.game() or "?") .. "|" .. (Tr.artKey and Tr.artKey() or "")
      local k = kantoTrees[game]
      if k == nil then
        k = false
        local pair
        for j = 0, grid and grid.h - 1 or -1 do
          for i = 0, grid.w - 1 do
            local c = grid.rows[j][i]
            if not pair and c.pair and select(2, Tr.tilesets(c.pair)) then pair = c.pair end
          end
        end
        local src = pair and NativeTileset and pixelSource(NativeTileset, pair)
        if src then
          local data = love.image.newImageData(Tr.KANTO_W, Tr.KANTO_H)
          local function setter(x, y, r, g, b, a) data:setPixel(x, y, r, g, b, a) end
          local function reader(s)
            return function(mid, layer, x, y)
              if layer == 1 then return s.over(mid, x, y) end
              return s.under(mid, x, y)
            end
          end
          local n = Tr.kantoArt(reader(src), setter)
          -- (each forest's own tree, read off its own tileset: none stands where it can't be read)
          for k = 1, #(Tr.species or {}) do
            local S = Tr.species[k]
            local fs = S.pair and pixelSource(NativeTileset, S.pair)
            if not (fs and Tr.kantoArt(reader(fs), setter, k) > 0) then S.failed = true end
          end
          if n > 0 then
            local raw = data:clone()
            if Light then pcall(Light.gradeTrees, data, Tr.KANTO_CROWNS) end
            local ok, img = pcall(G.newImage, data)
            if ok and img then
              img:setFilter("nearest", "nearest")
              k = { image = img, raw = raw }
            end
          end
        end
        kantoTrees[game] = k
      end
      treeRaw, treeCrowns = k and k.raw or nil, Tr.KANTO_CROWNS
      Tr.tufts = nil
      return k and k.image or nil
    end
    treeCrowns = Light and Light.CROWNS or nil
    local game = tostring(deps.Family and deps.Family.game() or "?")
    local h = hoennTrees[game]
    if h == nil then
      h = false
      local D = deps.TreesGame
      local okD, data, okS, from
      if Tr and deps.path and type(D) == "table" and Tr.gameArt and NativeTileset then
        okD, data = pcall(love.image.newImageData, deps.path .. "/assets/scene/trees.png")
        okS, from = pcall(love.image.newImageData, deps.path .. "/assets/scene/trees_from.png")
      end
      if okD and data and okS and from then
        -- (each piece read off the pair of a layout drawn with its tileset; a piece that cannot
        -- be read as it should be is left out, and its trees with it: Trees.missing)
        local ctx = layoutCtx()
        local floor = math.floor
        local function pick(x, y) return floor(from:getPixel(x, y) * 255 + 0.5) end
        local function readerOf(sec)
          local okL, L = pcall(ctx.layout, D.layouts[sec])
          local src = okL and L and L.pair and pixelSource(NativeTileset, L.pair)
          if not src then return nil end
          return function(mid, layer, x, y)
            if layer == 1 then return src.over(mid, x, y) end
            return src.under(mid, x, y)
          end
        end
        -- (Ruby's and Sapphire's: the same trees on the same metatiles, drawn a little apart - a
        -- piece not Emerald's is read whole off their own tiles, as Kanto's trees are)
        local whole = (game == "ruby" or game == "sapphire") and {
          whole = true, alpha = function(x, y) return select(4, data:getPixel(x, y)) end,
        } or nil
        local okA, n, nWhole = pcall(Tr.gameArt, D, pick, readerOf, function(x, y, r, g, b, a)
          data:setPixel(x, y, r, g, b, a or 1)
        end, whole)
        hd.stats.sceneTreeArt = okA and ("%d of %d pieces"):format(n, #D.pieces) or tostring(n)
        if okA and (nWhole or 0) > 0 then
          hd.stats.sceneTreeArt = hd.stats.sceneTreeArt .. (" (%d whole)"):format(nWhole)
        end
        -- (and tall grass's tufts, the tiles whole, their ground clear: Trees.tuftArt)
        Tr.tufts = nil
        if okA and Tr.tuftArt then
          local okT, t = pcall(Tr.tuftArt, readerOf, function(x, y, r, g, b, a) data:setPixel(x, y, r, g, b, a) end)
          hd.stats.sceneTreeArt = hd.stats.sceneTreeArt .. (", %s tufts"):format(okT and t or tostring(t))
        end
        if okA then
          -- (kept as drawn too: a trunk's ground laid on the relief, whose atlas the shader grades)
          local raw = data:clone()
          -- (graded as their tree texture loads: saturated, the crowns brightened; the shader
          -- leaves the trees' meshes ungraded, src/scene/light.lua)
          if Light then pcall(Light.gradeTrees, data) end
          local ok, img = pcall(G.newImage, data)
          if ok and img then
            img:setFilter("nearest", "nearest")
            h = { image = img, raw = raw, missing = Tr.missing, tufts = Tr.tufts }
          end
        end
      end
      hoennTrees[game] = h
    end
    -- (the game's pieces left out; none stands without its art)
    if Tr then Tr.missing, Tr.tufts = h and h.missing or nil, h and h.tufts or nil end
    treeRaw = h and h.raw or nil
    return h and h.image or nil
  end

  -- ── buildings (src/scene/buildings.lua) ──

  local Buildings, Kernel, Specs = deps.Buildings, deps.Kernel, deps.Specs
  -- (each game's own specs: Emerald 3DS's for Emerald, src/scene/models/specs_firered.lua for
  -- FireRed and LeafGreen - none for a game with neither; chosen with the family, useFamily)
  local EMERALD_SPECS = Specs
  local Signs, Relief, World = deps.Signs, deps.Relief, deps.World
  -- (dev: the game's layouts, for the drivers that walk every map - tests/drivers/stage_table.lua)
  Scene._world = World

  -- ── the stages worked out ahead (src/scene/stages.lua) ──
  -- A stage-only build (a battle drawn in another mod's world) reads its stage off the table where
  -- the window is as the table's maps draw it: every window cell of a map is that map's own
  -- metatile (a cut tree, a door a script opened, a moved block: the live search), and every such
  -- map's layout is as the table had it (its fingerprint: a mod's maps, the live search). Not for
  -- a double battle, nor a map battled on another (Scene.STAND_IN). Scene.noTable (dev): never.
  local Stages, stageBytes = deps.Stages, deps.stageBytes
  local tableOf, tableFps = {}, setmetatable({}, { __mode = "k" })
  local function stageTable(game)
    if not (Stages and stageBytes and game) then return nil end
    local t = tableOf[game]
    if t == nil then
      t = false
      local bytes = stageBytes(game)
      if bytes then
        local ok, why = Stages.load(bytes)
        if ok then t = Stages else hd.stats.sceneTableError = tostring(why) end
      end
      tableOf[game] = t
    end
    return t or nil
  end
  -- the table's stage for the player at (px, py) with `want`: nil and why (no table here: the
  -- search), false (it found no stage), or its record (Stages.lookup's)
  local function tableStage(game, env, grid, px, py, want)
    local T = stageTable(game)
    if not (T and World and env.where) then return nil, "no table" end
    local own, lx, ly, mapId = env.where(px, py)
    local L = mapId and World.layout(mapId)
    if not (L and L.name and lx) then return nil, "no layout" end
    local known = {}
    for j = 0, grid.h - 1 do
      local row = grid.rows[j]
      for i = 0, grid.w - 1 do
        local c = row[i]
        local d, cx, cy, id = env.where(c.cx, c.cy)
        if id then
          local CL = World.layout(id)
          if not (CL and CL.grid and CL.name) then return nil, "no layout " .. tostring(id) end
          local k = known[CL]
          if k == nil then
            local fp = tableFps[CL]
            if not fp then
              fp = T.fingerprint(CL.grid, CL.pair)
              tableFps[CL] = fp
            end
            k = T.knows(CL.name, fp)
            known[CL] = k
          end
          if not k then return nil, "not as the table's: " .. CL.name end
          -- (the battle's own map as the table saw it loaded, a neighbour as its layout draws it)
          local o = (cy * CL.w + cx) * 2 + 1
          local m = d == own and T.setAt(CL.name, cx, cy) or (CL.grid:byte(o) + CL.grid:byte(o + 1) * 256) % 1024
          if c.mid ~= m then
            return nil, ("changed: %s %d,%d"):format(CL.name, cx, cy)
          end
        end
      end
    end
    local r = T.lookup(L.name, lx, ly, want.player, want.enemy)
    if r == nil then return nil, "not in the table" end
    return r
  end

  -- ── the battle spots worked out ahead (src/scene/spots.lua) ──
  -- A battle stands at the spot of its class nearest the player where its map has one: its world
  -- built round the cell the spot was searched from, the stage read, not searched - and so the
  -- same scene for every battle there. Not for a double battle, nor a map battled on another
  -- (Scene.STAND_IN); a window any script changed since (its hash) is searched live.
  -- Scene.noSpots (dev): never.
  -- (in one table, the scene's: the module's locals are at Lua's limit)
  Scene._spotK = { Spots = deps.Spots }
  do
  local SpotK = Scene._spotK
  local Spots, spotBytes = deps.Spots, deps.spotBytes
  local spotsOf = {}
  function SpotK.table(game)
    if not (Spots and spotBytes and game) then return nil end
    local t = spotsOf[game]
    if t == nil then
      t = false
      local bytes = spotBytes(game)
      if bytes then
        local r, why = Spots.read(bytes)
        if r then t = r else hd.stats.sceneSpotsError = tostring(why) end
      end
      spotsOf[game] = t
    end
    return t or nil
  end
  Scene._spotTable = SpotK.table
  -- whether both sides' feet still stand on open ground at spot `s`, searched from cell (sx, sy)
  function SpotK.stands(grid, s, sx, sy)
    local rest = Camera.pose(0, 0)
    local fx, fz = Camera.ground(rest, Scene.FEET.player[1], Scene.FEET.player[2])
    local ex, ez = Camera.ground(rest, Scene.FEET.enemy[1], Scene.FEET.enemy[2])
    if not (fx and ex) then return false end
    local tx, tz = sx + 0.5 - fx + s.dx, sy + 0.5 - fz + s.dz
    local function open(x, z)
      local c = grid.at(math.floor(x), math.floor(z))
      local k = c and c.kind
      return k == "grass" or k == "sand" or k == "water" or k == "floor"
    end
    return open(tx + fx, tz + fz) and open(tx + ex, tz + ez)
  end
  Scene.spotsHash = Spots and Spots.hash
  -- the spot of `class` nearest the player at (px, py): the spot and the cell (the battle map's)
  -- it was searched from, or nil
  function SpotK.near(T, env, px, py, class, far)
    if not (T and World and env.where) then return nil end
    local _, lx, ly, mapId = env.where(px, py)
    local L = mapId and World.layout(mapId)
    if not (L and L.name and lx) then return nil end
    local s = Spots.nearest(T, L.name, class, lx, ly, far, not env.indoor)
    if not s then return nil end
    return s, s.x + (px - lx), s.y + (py - ly)
  end
  end

  local placeComponents
  -- (a build run ahead - through the battle's transition, or while the player stands about - a
  -- pause between its slices, Scene.preStep; set only while that build runs, nil otherwise)
  local preSlice
  local function slice(what) if preSlice then preSlice(what) end end

  -- the game's tileset family (src/scene/family.lua: Emerald's or FireRed's cuts; nil without it),
  -- for the game being played now
  local famGame, famF
  local function family()
    local Fm = deps.Family
    if not Fm then return nil end
    local g = Fm.game()
    if g ~= famGame or famF == nil then famGame, famF = g, Fm.of(g) end
    return famF
  end
  -- where a primary tileset's metatiles end (Emerald 512, FireRed 640)
  local function numPrimary()
    local F = family()
    return F and F.primaryMetatiles or 512
  end
  -- whether the game draws with Hoenn's tilesets (Emerald 3DS's data - specs, rooms by layout
  -- number - is read off them; FireRed's are named apart, src/scene/family.lua)
  local function hoennTilesets()
    local F = family()
    return not (F and F.namespace)
  end
  -- (dev: the game being played now, as the scene names it - the workshop's tune file's)
  function Scene._game() family(); return famGame end
  -- whether the game draws with Emerald's maps where they are drawn alike: Ruby's and Sapphire's,
  -- whose Emerald 3DS models, rooms and hand marks hold only there (src/scene/prints.lua)
  local function copiesEmerald()
    family()
    return famGame == "ruby" or famGame == "sapphire"
  end
  -- the game's check of its maps against Emerald's prints: Ruby's and Sapphire's against
  -- src/scene/games/emerald_prints.lua (none there: nothing of Emerald's holds); every other
  -- game's passes everything (it reads its own maps) - Emerald's records the prints asked about
  -- (dev: tests/drivers/emerald_prints.lua). nil without src/scene/prints.lua
  local printsOf = {}
  function Scene.prints()
    local Pr = deps.Prints
    if not Pr then return nil end
    local copy = copiesEmerald()
    local g = famGame or "?"
    local c = printsOf[g]
    if not c then
      c = Pr.checker(copy and (deps.EmeraldPrints or {}) or nil)
      printsOf[g] = c
    end
    return c
  end
  -- a layout's record against Emerald's prints (src/scene/prints.lua: same, size, ok(x, y)) in Ruby
  -- and Sapphire (their own layout, by name), false where it cannot be read; nil in any other game
  -- (all of it holds)
  local function emeraldRecord(L, name)
    if not copiesEmerald() then return nil end
    local C = Scene.prints()
    name = name or (L and L.name)
    if not (C and L and L.grid and name) then return false end
    local grid, w = L.grid, L.w
    return C.layout(name, L.w, L.h, function(x, y)
      local i = (y * w + x) * 2
      return grid:byte(i + 1) + grid:byte(i + 2) * 256
    end)
  end
  -- every plain module that reads tileset names or cuts, told the game's family
  local function useFamily()
    local F = family()
    for _, M in ipairs({ deps.Roles, deps.Signs, deps.Trees, deps.Buildings, deps.Components }) do
      if type(M) == "table" and M.useFamily then M.useFamily(F) end
    end
    -- (and the game's own rock, src/scene/games/: Emerald 3DS's for Emerald)
    if deps.Roles and deps.Roles.useGame then deps.Roles.useGame(deps.Games and deps.Games[famGame] or nil) end
    -- (its own runs of no fixed shape: Route 23's walls, ...)
    if deps.Components and deps.Components.useGame then
      deps.Components.useGame(deps.Games and deps.Games[famGame] or nil)
    end
    -- (its own tree - Kanto's; Hoenn's are the module's own - and the workshop's settings for its
    -- trees, src/scene/tune.lua)
    if deps.Trees and deps.Trees.useGame then
      deps.Trees.useGame(deps.Games and deps.Games[famGame] or nil)
      deps.Trees.useTune(deps.Tune and deps.Tune.group(famGame, "trees") or nil)
      -- (its forests' own trees: their tilesets, as this game names them, by the maps drawn with them)
      if deps.Trees.resolveForests and deps.Trees.species and not deps.Trees.forestsResolved then
        deps.Trees.resolveForests(function(id)
          local ok, L = pcall(function() return layoutCtx().layout(id) end)
          return ok and L and L.pair or nil
        end)
      end
    end
    -- (and its own buildings)
    local own = deps.SpecsByGame and deps.SpecsByGame[famGame]
    if own then Specs = own
    elseif F and F.namespace then Specs = nil
    else Specs = EMERALD_SPECS end
  end

  -- a reference layout, by its id (LAYOUT_X is the game's map EM_X; FireRed's FR_X or SEVII_X)
  function layoutCtx()
    local Runtime, Map = req("src.core.game3.runtime"), req("src.core.game3.map")
    local game = Runtime and Runtime._game
    local F = family()
    return {
      layout = function(id)
        if not (Map and game and type(Map.ensureMidLayout) == "function") then return nil end
        local bare = tostring(id):gsub("^LAYOUT_", "")
        local mapId = "EM_" .. bare
        if F and F.prefixes then
          local maps = game.data and game.data.maps
          mapId = nil
          for _, p in ipairs(F.prefixes) do
            if maps and maps[p .. bare] then mapId = p .. bare; break end
          end
          if not mapId then return nil end
        end
        local ok, L = pcall(Map.ensureMidLayout, game, mapId)
        local maps = game.data and game.data.maps
        local def = maps and maps[mapId]
        if not (ok and L and def and def.pair) then return nil end
        local W, H = L.trueWidth or L.width or 0, L.trueHeight or L.height or 0
        return { pair = def.pair, mid = function(x, y)
          if x < 0 or y < 0 or x >= W or y >= H then return nil end
          return L:midAt(x, y)
        end }
      end,
      -- (a model's reference rectangle, read off Emerald's drawing: in Ruby and Sapphire only
      -- where they draw it alike, src/scene/prints.lua)
      trust = function(layout, rect, mids, spec)
        if spec and spec.own then return true end
        local C = Scene.prints()
        if not C then return not copiesEmerald() end
        return C.rect(layout, rect, mids)
      end,
    }
  end

  -- a tileset pair's two layers, pixel by pixel (its atlases' image data). The engine's atlases
  -- are split by draw order: `image` is the lower layer (with a COVERED metatile's upper layer
  -- drawn over it), `overImage` a NORMAL or SPLIT metatile's upper layer, `midImage` a NORMAL
  -- one's lower layer or a COVERED one's upper. A metatile with nothing over whose lower atlas
  -- shows more than one colour where its middle is clear (a NORMAL one shows only the backdrop
  -- there) is COVERED: its upper layer is its middle.
  local srcCache = setmetatable({}, { __mode = "k" })
  function pixelSource(NativeTileset, pair)
    local ok, ts = pcall(NativeTileset.get, pair)
    if not (ok and type(ts) == "table" and ts.imageData and ts.midToSlot) then return nil end
    if srcCache[ts] then return srcCache[ts] end
    local under, over, middle = ts.imageData, ts.overImageData, ts.midImageData
    local cols, slots = ts.cols or 16, ts.midToSlot
    local floor = math.floor
    local covered = {}
    local function isCovered(s)
      local c = covered[s]
      if c ~= nil then return c end
      c = false
      if middle then
        local ox, oy = (s % cols) * 16, floor(s / cols) * 16
        local hasOver = false
        if over then
          for y = 0, 15 do
            for x = 0, 15 do
              local _, _, _, a = over:getPixel(ox + x, oy + y)
              if a > 0.5 then hasOver = true; break end
            end
            if hasOver then break end
          end
        end
        if not hasOver then
          local first, many = nil, false
          for y = 0, 15 do
            for x = 0, 15 do
              local _, _, _, a = middle:getPixel(ox + x, oy + y)
              if a <= 0.5 then
                local r, g, b = under:getPixel(ox + x, oy + y)
                local k = floor(r * 255 + 0.5) * 65536 + floor(g * 255 + 0.5) * 256 + floor(b * 255 + 0.5)
                if first == nil then first = k elseif k ~= first then many = true; break end
              end
            end
            if many then break end
          end
          c = many
        end
      end
      covered[s] = c
      return c
    end
    local src = {
      ts = ts,
      under = function(mid, x, y)
        local s = slots[mid]
        if not s then return nil end
        return under:getPixel((s % cols) * 16 + x, floor(s / cols) * 16 + y)
      end,
      over = function(mid, x, y)
        local s = slots[mid]
        if not s then return nil end
        local img = isCovered(s) and middle or over
        if not img then return nil end
        return img:getPixel((s % cols) * 16 + x, floor(s / cols) * 16 + y)
      end,
    }
    srcCache[ts] = src
    return src
  end
  -- (for the dev drivers: a pair's layers, pixel by pixel)
  Scene._pixelSource = pixelSource

  -- the sign step's layers of a metatile, both as pixel lists { [y * 16 + x] = { r, g, b } (0..1) }:
  -- a reader with its own cache (the battle's build and tests/drivers/bridge_dump.lua share it)
  local function signLayers(NativeTileset)
    local layerCache = {}
    return function(mid, pair)
      local k = tostring(pair) .. ":" .. tostring(mid)
      local e = layerCache[k]
      if e == nil then
        e = false
        -- (Emerald's: the two layers exactly as pret draws them, off the atlas blobs - colour
        -- index 0 left out, a COVERED metatile's upper its own; src/scene/world.lua artOf. The
        -- drawn atlas paints index 0 with the backdrop and mixes a COVERED upper into its lower)
        local wa = World and World.art and World.art(pair)
        local lo0 = wa and wa.pixels(mid, 0)
        local src = not lo0 and pixelSource(NativeTileset, pair) or nil
        if lo0 then
          local up0 = wa.pixels(mid, 1) or {}
          local lo, up = {}, {}
          for k, p in pairs(lo0) do lo[k] = { p[1] / 255, p[2] / 255, p[3] / 255 } end
          for k, p in pairs(up0) do up[k] = { p[1] / 255, p[2] / 255, p[3] / 255 } end
          e = { lo, next(up) and up or nil }
        elseif src and src.under(mid, 0, 0) ~= nil then
          local lo, up = {}, {}
          for y = 0, 15 do
            for x = 0, 15 do
              local r0, g0, b0, a0 = src.under(mid, x, y)
              local r1, g1, b1, a1 = src.over(mid, x, y)
              if a0 and a0 > 0.5 then lo[y * 16 + x] = { r0, g0, b0 } end
              if a1 and a1 > 0.5 then up[y * 16 + x] = { r1, g1, b1 } end
            end
          end
          e = { lo, next(up) and up or nil }
        end
        layerCache[k] = e
      end
      if not e then return nil, nil end
      return e[1], e[2]
    end
  end
  Scene._signLayers = signLayers

  -- a metatile less the quarters q of its upper layer (bit 2 * row + column): its whole drawing,
  -- and in those quarters the lower layer alone, read exactly off the atlas blobs (the engine's
  -- lower atlas has a COVERED metatile's upper layer drawn over it). Emerald 3DS's ground variant
  -- (voxel_atlas.c AtlasSourceOf). pixel(x, y) -> r, g, b (0..1) or nil.
  local function lessQuarters(NativeTileset, pair, mid, q)
    local src = pixelSource(NativeTileset, pair)
    local World_ = deps.World
    local wa = q ~= 0 and World_ and World_.art(pair)
    local lower = wa and wa.pixels(mid, 0)
    return function(x, y)
      local bit = 2 ^ ((y >= 8 and 2 or 0) + (x >= 8 and 1 or 0))
      local hidden = math.floor(q / bit) % 2 == 1
      local p = hidden and lower and lower[y * 16 + x]
      if p then return p[1] / 255, p[2] / 255, p[3] / 255 end
      if not src then return nil end
      local r, g, b = src.under(mid, x, y)
      local r1, g1, b1, a1 = src.over(mid, x, y)
      if a1 and a1 > 0.5 and not hidden then r, g, b = r1, g1, b1 end
      return r, g, b
    end
  end

  local function imageOf(W, H, fill)
    local ok, data = pcall(love.image.newImageData, W, H)
    if not ok then return nil end
    fill(data)
    local okI, img = pcall(G.newImage, data)
    if not okI then return nil end
    img:setFilter("nearest", "nearest")
    return img, data
  end

  -- the flat colours of a television's stand and body (Emerald 3DS's voxel_atlas.c sSolidColors:
  -- GREY 14, 14, 15 and BLACK 8, 8, 9 of 31), for render.lua's machines: { image, grey, black }
  -- (quads), made once
  local solids
  local function solidColours()
    if solids == nil then
      solids = false
      local img = imageOf(2, 1, function(data)
        data:setPixel(0, 0, 14 / 31, 14 / 31, 15 / 31, 1)
        data:setPixel(1, 0, 8 / 31, 8 / 31, 9 / 31, 1)
      end)
      if img then solids = { image = img, grey = G.newQuad(0, 0, 1, 1, 2, 1), black = G.newQuad(1, 0, 1, 1, 2, 1) } end
    end
    return solids or nil
  end

  -- a spec made ready to place: its reference, art (image), core cells and triangles (once)
  -- a model's cache (Scene Cache): its triangles, core cells and texture as bytes, under the
  -- game's key (Scene.modelCache, set by main.lua; Scene.MODELS_VERSION bumps when the specs or
  -- the kernel change what they build)
  Scene.MODELS_VERSION = 8
  -- the models with texels a tile animation redraws (md.live), made ready so far
  local liveModels = {}
  local function serialize(md)
    local out = { "return {primaryOnly=", md.primaryOnly and "true" or "false", ",texW=", md.texW, ",texH=", md.texH,
                  ",core={" }
    for _, c in ipairs(md.core) do out[#out + 1] = ("{%d,%d},"):format(c[1], c[2]) end
    out[#out + 1] = "},tris={"
    local f = function(v) return ("%.17g"):format(v) end
    for _, t in ipairs(md.tris) do
      local parts = {}
      for k = 1, 3 do
        local p = t[k]
        parts[k] = "{" .. f(p[1]) .. "," .. f(p[2]) .. "," .. f(p[3]) .. "," .. f(p[4]) .. "," .. f(p[5]) .. "}"
      end
      out[#out + 1] = "{" .. parts[1] .. "," .. parts[2] .. "," .. parts[3] .. ",shade=" .. f(t.shade or 1) .. "},"
    end
    out[#out + 1] = "}"
    local lv = md.live
    if lv then
      -- (texels the game's tile animation redraws: their frames' colours, flat)
      out[#out + 1] = (",live={pair=%q,mid=%d,frames=%d,texels={"):format(lv.pair, lv.mid, lv.frames)
      for i, v in ipairs(lv.texels) do out[#out + 1] = (i > 1 and "," or "") .. f(v) end
      out[#out + 1] = "}}"
    end
    out[#out + 1] = "}"
    return table.concat(out)
  end
  -- a cached model's source read a piece at a time, for a build run a slice a frame: a big
  -- model (FireRed's Cinnabar Lab, 15 MB parsed) took 50-80 ms in one go with the JIT off, and
  -- load() cannot pause. Its triangles (serialize: "tris={" .. "{{..},{..},{..},shade=..}," ..
  -- "}") are read MODEL_PIECE bytes at a time, cut between two triangles ("},{{" stands nowhere
  -- else), the rest of it with none. The same table; nil (read it whole) if it is not as written.
  Scene.MODEL_PIECE = 65536
  function Scene._modelInPieces(src)
    local a = src:find("tris={", 1, true)
    local z = a and src:find("},}", a, true)
    if not z then return nil end
    local okH, md = pcall(assert(load(src:sub(1, a + 5) .. src:sub(z + 2), "=model", "t", {})))
    if not (okH and type(md) == "table" and type(md.tris) == "table" and #md.tris == 0) then return nil end
    local tris, at, stop = md.tris, a + 6, z + 1
    while at < stop do
      local cut = stop
      if stop - at > Scene.MODEL_PIECE then
        local b = src:find("},{{", at + Scene.MODEL_PIECE, true)
        if b and b < stop then cut = b + 2 end
      end
      local chunk = load("return {" .. src:sub(at, cut - 1) .. "}", "=model", "t", {})
      local ok, part = pcall(chunk or error)
      if not (ok and type(part) == "table") then return nil end
      for i = 1, #part do tris[#tris + 1] = part[i] end
      at = cut
      slice("model " .. #tris)
    end
    return md
  end
  local function cachedModel(spec)
    local c = Scene.cacheModels and Scene.modelCache
    if not c then return nil end
    local src = c.read(spec.name .. ".lua")
    -- (a file not read since the machine started is slow off the disk: a pause between the two)
    if src then slice("model file " .. spec.name) end
    local rgba = src and c.read(spec.name .. ".rgba")
    if not (src and rgba) then return nil end
    slice("model read " .. spec.name)
    local md = preSlice and Scene._modelInPieces(src)
    local ok = md ~= nil
    if not md then
      ok, md = pcall(load(src, "=model", "t", {}) or error)
    end
    src = nil
    if not (ok and type(md) == "table" and md.tris and md.texW and #rgba == md.texW * md.texH * 4) then return nil end
    local okI, img, data = pcall(function()
      local data = love.image.newImageData(md.texW, md.texH, "rgba8", rgba)
      local i = G.newImage(data)
      i:setFilter("nearest", "nearest")
      return i, data
    end)
    if not okI then return nil end
    md.image, md._data = img, data
    if md.live then liveModels[#liveModels + 1] = md end
    return md
  end
  -- (Scene.keepNone: nothing written to the cache - a stage-only build, for another mod's world)
  local function keepModel(spec, md, tex)
    local c = Scene.cacheModels and not Scene.keepNone and Scene.modelCache
    if not (c and md and tex) then return end
    pcall(function()
      local data = love.image.newImageData(tex.w, tex.h)
      local px = tex.px
      for y = 0, tex.h - 1 do
        for x = 0, tex.w - 1 do
          local o = (y * tex.w + x) * 4
          data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
        end
      end
      c.write(spec.name .. ".rgba", data:getString())
      c.write(spec.name .. ".lua", serialize(md))
    end)
  end
  Scene.modelsFromCache, Scene.modelsBuilt = 0, 0

  -- a metatile's frames in the engine's tile animation banks (whole metatiles, or their upper
  -- layer): frames[f](x, y) -> r, g, b, or nil where clear; nil if it does not move. `upper`:
  -- only the banks of an upper layer (a cell over animated water animates its lower layer too)
  local function animFramesOf(pair, mid, upper)
    local TA = req("src.core.game3.tileset_anim")
    local entry = TA and TA._pairs and TA._pairs[pair]
    if not (mid and entry and entry.rse) then return nil end
    for _, bank in ipairs(entry.banks or {}) do
      local row = bank and bank.row
      for li, layer in ipairs({ { "under", "mids", entry.lut }, { "over", "overMids", entry.lutOver } }) do
        local blob, mids, lut = bank and bank[layer[1]], row and row[layer[2]], layer[3]
        if upper and li == 1 then blob = nil end
        for k, m in ipairs(blob and lut and mids or {}) do
          if m == mid then
            local frames, n = {}, #mids
            for f = 0, (row.frames or 1) - 1 do
              local base = (f * n + (k - 1)) * 256
              if #blob < base + 256 then return nil end
              frames[f] = function(x, y)
                local c = lut[blob:byte(base + y * 16 + x + 1)]
                if c:byte(4) == 0 then return nil end
                return c:byte(1) / 255, c:byte(2) / 255, c:byte(3) / 255
              end
            end
            return frames, row.frames or 1
          end
        end
      end
    end
    return nil
  end

  -- a layout's two layers as its metatiles draw them (voxel_building.LayoutArt.subtiles, over the
  -- cache's raw tilesets: relief_art's pair): the lower layer whole, also under a COVERED
  -- metatile's upper, which the engine's lower atlas has drawn over it (a battle tent's grass
  -- under its foot read as tent, the ground test missed it and left the grass's dots standing).
  -- The same reader as `src` (pixelSource); `src` itself where the raw tilesets are not at hand.
  local layerSources = setmetatable({}, { __mode = "k" })
  local function layerSource(layoutName, src)
    local L = World and World.layout(layoutName)
    local P = L and World.pretArt(L)
    if not P then return src end
    local s = layerSources[P]
    -- (one made without the engine's tiles - a building's anchor, read off pret's art alone -
    -- takes them from the first caller that has them)
    if s then
      if not s.ts and src then s.ts = src.ts end
      return s
    end
    local floor = math.floor
    -- (whether the metatile is in its table, once each: P.entries makes a table a call, and a
    -- pixel read a call made megabytes painting a building's cell)
    local known = {}
    local function at(m, layer, x, y)
      local k0 = known[m]
      if k0 == nil then k0 = P.entries(m) ~= nil; known[m] = k0 end
      if not k0 then return nil end
      local blk = P.subtiles(m, layer)[floor(y / 8) * 2 + floor(x / 8)]
      local k = (y % 8) * 8 + x % 8
      return blk[k], blk[64 + k]
    end
    local function rgb(c) return floor(c / 65536) / 255, floor(c / 256) % 256 / 255, c % 256 / 255 end
    s = {
      ts = src and src.ts,
      -- (opaque: an index 0 pixel is its palette's first colour, as pret's art reads it)
      under = function(m, x, y)
        local c = at(m, 0, x, y)
        if not c then return nil end
        local r, g, b = rgb(c)
        return r, g, b, 1
      end,
      over = function(m, x, y)
        local c, i = at(m, 1, x, y)
        if not c then return nil end
        if i == 0 then return 0, 0, 0, 0 end
        local r, g, b = rgb(c)
        return r, g, b, 1
      end,
    }
    layerSources[P] = s
    return s
  end

  local function ready(spec, NativeTileset, ctx)
    if spec._model ~= nil then return spec._model end
    local ref = Buildings.reference(spec, ctx)
    if not ref then return false end
    -- (a model the cache keeps needs no tiles of its town where pret's art draws its drawing: the
    -- engine's tiles of another town are megabytes read in, a model to build needs them)
    local src = nil
    local hit = layerSource(spec.layout, nil) and cachedModel(spec) or nil
    if not hit then
      src = pixelSource(NativeTileset, ref.pair)
      if not src then return false end
      -- (its town's tiles read in, if they were not: a pause after)
      slice("tiles " .. spec.name)
      if spec._model ~= nil then return spec._model end
      hit = cachedModel(spec)
    end
    -- (read a piece at a time, another build may have readied it meanwhile: that one stands)
    if spec._model ~= nil then return spec._model end
    spec._model = false
    if hit then
      -- (its drawing - the ground a battle lays under it - read the first time a placement asks:
      -- reading every town's off the tilesets as a save opens took most of its first seconds)
      hit.spec, hit.ref = spec, ref
      setmetatable(hit, { __index = function(t, k)
        if k ~= "art" then return nil end
        setmetatable(t, nil)
        local a = Buildings.art(spec, ref, layerSource(spec.layout, src))
        t.art = a
        return a
      end })
      spec._model = hit
      Scene.modelsFromCache = Scene.modelsFromCache + 1
      return hit
    end
    local art = Buildings.art(spec, ref, layerSource(spec.layout, src))
    -- (parts read off the drawing come with a texture of their own: the drawing and its bands; a
    -- few read another building's drawing too, by its reference)
    local artCtx = { layoutArt = function(layout, x, y, w, h, ground)
      local other = { name = spec.name .. "/ref", layout = layout, rect = { x, y, w, h }, ground = ground,
                      ground_px = true, own = spec.own }
      local oref = Buildings.reference(other, ctx)
      local osrc = oref and pixelSource(NativeTileset, oref.pair)
      return osrc and Buildings.art(other, oref, layerSource(layout, osrc)) or nil
    end,
    -- a metatile's lower layer alone (its colour-index-0 pixels as the engine's lower atlas
    -- draws them): lower(x, y) -> r, g, b
    lowerOf = function(m)
      local wa = World and World.art(ref.pair)
      local px = wa and wa.pixels(m, 0)
      if not (px and src.ts.midToSlot[m]) then return nil end
      return function(x, y)
        local p = px[y * 16 + x]
        if p then return p[1] / 255, p[2] / 255, p[3] / 255 end
        local r, g, b = src.under(m, x, y)
        return r, g, b
      end
    end,
    -- the rect's cell (cx, cy) in each frame of its tile animation (the engine's own banks:
    -- whole metatiles, or their upper layer): frames[f](x, y) -> r, g, b, or nil where clear; nil
    -- if it does not move
    animFrames = function(cx, cy)
      local mid = ref.template[cy * ref.w + cx + 1]
      return mid and animFramesOf(ref.pair, mid) or nil
    end }
    local live
    local okM, mesh, tex = pcall(function()
      local parts, t
      if spec.parts_art then
        -- (the spec's level of detail: the least steps of its height fields)
        Kernel.HEIGHTSOLID_LOD = spec.lod
        local ok, p, tt, lv = pcall(spec.parts_art, art, artCtx)
        Kernel.HEIGHTSOLID_LOD = nil
        if not ok then error(p, 0) end
        parts, t = p, tt
        -- (texels a tile animation redraws: { cell = { cx, cy }, frames, texels }, the cell's
        -- metatile found here)
        if lv then
          live = { pair = ref.pair, mid = ref.template[lv.cell[2] * ref.w + lv.cell[1] + 1], frames = lv.frames,
                   texels = lv.texels }
        end
      else
        parts = spec.parts()
      end
      local m = Kernel.build(parts)
      if spec.clip_art and Kernel.clipToArt then Kernel.clipToArt(m, t or art) end
      return m, t
    end)
    if not okM then
      hd.stats.sceneBuildingError = spec.name .. ": " .. tostring(mesh)
      return false
    end
    local core = Buildings.core(spec, ref, art)
    local primaryOnly = true
    for _, c in ipairs(core) do
      if ref.template[c[2] * ref.w + c[1] + 1] >= numPrimary() then primaryOnly = false end
    end
    tex = tex or art
    local image, imageData = imageOf(tex.w, tex.h, function(data)
      local px = tex.px
      for y = 0, tex.h - 1 do
        for x = 0, tex.w - 1 do
          local o = (y * tex.w + x) * 4
          data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
        end
      end
    end)
    spec._model = { spec = spec, ref = ref, art = art, core = core, primaryOnly = primaryOnly,
                    tris = mesh.tris, image = image, _data = imageData, texW = tex.w, texH = tex.h, live = live,
                    -- (dev: the texture itself, for the proofs - tests/model_check.lua)
                    tex = Scene.keepTex and tex or nil }
    if live then liveModels[#liveModels + 1] = spec._model end
    Scene.modelsBuilt = Scene.modelsBuilt + 1
    keepModel(spec, spec._model, tex)
    return spec._model
  end

  local Components = deps.Components

  -- ── props: objects found by their upper-layer subtiles (src/scene/props.lua) ──
  local Props = deps.Props
  if deps.Tune and deps.Tune.useProps then deps.Tune.useProps(Props.SPECS) end
  local propModels, propFinds = {}, {}
  local function propSpec(name)
    for _, sp in ipairs(Props.SPECS) do if sp.props == name then return sp end end
  end
  -- (a tree's tip cell is read as the ground it lays - Four Island's saplings' tips drawn over the
  -- fence, whose posts are its props: src/scene/trees.lua groundMetatile; another cell as itself)
  local function propMid(pair, m)
    local Tr = deps.Trees
    if not (Tr and Tr.kanto and pair and m) then return m end
    local sec = Tr.tilesets(pair)
    -- (a secondary's own drawing of a General prop in its lower layer, read as the General's
    -- metatile: the game's `propAlias`, by the tileset as Components names it - Fuchsia's pickets)
    local G = deps.Games and deps.Games[famGame]
    local alias = G and G.propAlias and Components and select(2, Components.names(pair))
    local a = alias and G.propAlias[alias]
    if a and a[m] then return a[m] end
    -- (the General tree's tips too: one drawn over a picket, its posts in the lower layer)
    return sec and Tr.groundMetatile(sec, m) or m
  end
  -- the object's drawn pixels its model leaves bare at 45 degrees (a point (x, y, z) lands on
  -- (x, z - y), as the GBA draws it): { [y * W + x] = true } - its shadow on the ground, a post
  -- under a turned body, a fence's rail stubs. They lie flat on its cells' ground.
  local function bareOf(tris, art)
    local W, H = art.w, art.h
    local cover = {}
    for _, t in ipairs(tris) do
      local tag = t.tag or ""
      if not (tag:find("~behind", 1, true) or tag:find("~depth", 1, true)) then
        local a, b, c = t[1], t[2], t[3]
        local x0, y0, x1, y1, x2, y2 = a[1], a[3] - a[2], b[1], b[3] - b[2], c[1], c[3] - c[2]
        local area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if math.abs(area) > 1e-9 then
          for py = math.max(0, math.floor(math.min(y0, y1, y2))), math.min(H - 1, math.ceil(math.max(y0, y1, y2))) do
            for px = math.max(0, math.floor(math.min(x0, x1, x2))), math.min(W - 1, math.ceil(math.max(x0, x1, x2))) do
              local cx, cy = px + 0.5, py + 0.5
              local u = ((x1 - cx) * (y2 - cy) - (x2 - cx) * (y1 - cy)) / area
              local v = ((x2 - cx) * (y0 - cy) - (x0 - cx) * (y2 - cy)) / area
              if u >= -1e-7 and v >= -1e-7 and 1 - u - v >= -1e-7 then cover[py * W + px] = true end
            end
          end
        end
      end
    end
    local bare = {}
    for y = 0, H - 1 do
      for x = 0, W - 1 do
        local i = y * W + x
        if art.px[i * 4 + 4] >= 0.5 and not cover[i] then bare[i] = true end
      end
    end
    return bare
  end

  -- a variant's model (its offset in its cells and what is drawn of it), once a session: the
  -- object's subtiles as the map draws them, a Mound off them
  local function propModel(sp, f, cells, gx0, gy0, w, h, grid, L)
    -- (the workshop's settings for it, src/scene/tune.lua: its model is built again when they change)
    local t = deps.Tune and deps.Tune.group(famGame, deps.Tune.propGroup(sp.name)) or {}
    local sig = ("%s/%s/%s/%s/%s"):format(tostring(t.radius or 1), tostring(t.height or 1), tostring(t.squash or 1),
      tostring(t.stand or 0), tostring(t.rise or 1))
    local key = ("%s:%d%d:%s"):format(sp.name, f.sx % 2, f.sy % 2, f.key)
    if sig ~= "1/1/1/0/1" then key = key .. "@" .. sig end
    if propModels[key] ~= nil then return propModels[key] or nil end
    propModels[key] = false
    local cx0, cy0 = math.floor(f.sx / 2), math.floor(f.sy / 2)
    -- (`extend`: the drawing carried down that many rows past the object's last drawn row - a post
    -- seen down its fence, whose body the next post's cap hides, has its body's colours there)
    local W, H = w * 16, h * 16 + (sp.extend or 0)
    local art = { w = W, h = H, px = {} }
    for i = 1, W * H * 4 do art.px[i] = 0 end
    -- which quarter of which cell each drawn subtile is: what the ground leaves out under it
    local quads = {}
    for k in pairs(f.present) do
      local i, j = k:match("(%d+),(%d+)")
      local sx, sy = f.sx + tonumber(i), f.sy + tonumber(j)
      local ci, cj = math.floor(sx / 2) - cx0, math.floor(sy / 2) - cy0
      local qx, qy = sx % 2, sy % 2
      local c = grid.at(gx0 + ci, gy0 + cj)
      local wa = c and c.mid and World.art(c.pair)
      -- (an object drawn in the lower layer, `lower`: the cell's own lower layer, less what the
      -- ground it is read as draws there alike - the grass round a stake)
      local lowerObj = Props.OBJECTS[sp.props] and Props.OBJECTS[sp.props].lower
      local upper = wa and wa.pixels(lowerObj and c.mid or propMid(c.pair, c.mid), lowerObj and 0 or 1)
      local plain = lowerObj and wa and wa.pixels(propMid(c.pair, c.mid), 0)
      if not upper then return nil end
      for y = 0, 7 do
        for x = 0, 7 do
          local p = upper[(qy * 8 + y) * 16 + qx * 8 + x]
          local g = plain and plain[(qy * 8 + y) * 16 + qx * 8 + x]
          if p and g and g[1] == p[1] and g[2] == p[2] and g[3] == p[3] then p = nil end
          if p then
            local o = ((cj * 16 + qy * 8 + y) * W + ci * 16 + qx * 8 + x) * 4
            art.px[o + 1], art.px[o + 2], art.px[o + 3], art.px[o + 4] = p[1] / 255, p[2] / 255, p[3] / 255, 1
          end
        end
      end
      local qk = ci .. "," .. cj
      quads[qk] = (quads[qk] or 0) + 2 ^ (qy * 2 + qx)
    end
    -- the floor a cave draws round its rock in the rock's own tile (`cut_floor`): the pixels drawn as
    -- the cell's lower layer draws them, reached from the drawing's edge - a pixel of the rock that
    -- happens to be the floor's colour stays the rock's. (The lower layer whole, as pret composes it:
    -- the atlas keeps a covered metatile's lower layer only where its upper leaves it showing.)
    local pretPair = L and World.pretArt and Props.OBJECTS[sp.props] and Props.OBJECTS[sp.props].cut_floor
      and World.pretArt(L)
    if pretPair then
      local px = art.px
      local floorAt = {}
      for qk in pairs(quads) do
        local ci, cj = qk:match("(%d+),(%d+)")
        ci, cj = tonumber(ci), tonumber(cj)
        local c = grid.at(gx0 + ci, gy0 + cj)
        local lower = c and c.mid and pretPair.cellImage(c.mid, true)
        if lower then
          for y = 0, 15 do
            for x = 0, 15 do
              local g = lower[y * 16 + x]
              local X, Y = ci * 16 + x, cj * 16 + y
              local o = (Y * W + X) * 4
              if g and Y < H and px[o + 4] >= 0.5 and math.floor(px[o + 1] * 255 + 0.5) == math.floor(g / 65536)
                and math.floor(px[o + 2] * 255 + 0.5) == math.floor(g / 256) % 256
                and math.floor(px[o + 3] * 255 + 0.5) == g % 256 then
                floorAt[Y * W + X] = true
              end
            end
          end
        end
      end
      local function clear(X, Y) return X < 0 or Y < 0 or X >= W or Y >= H or px[(Y * W + X) * 4 + 4] < 0.5 end
      local todo, seen = {}, {}
      for i in pairs(floorAt) do
        local X, Y = i % W, (i - i % W) / W
        if X == 0 or Y == 0 or X == W - 1 or Y == H - 1
          or clear(X - 1, Y) or clear(X + 1, Y) or clear(X, Y - 1) or clear(X, Y + 1) then
          todo[#todo + 1] = i
          seen[i] = true
        end
      end
      while #todo > 0 do
        local i = todo[#todo]
        todo[#todo] = nil
        local o = i * 4
        px[o + 1], px[o + 2], px[o + 3], px[o + 4] = 0, 0, 0, 0
        local X = i % W
        for _, q in ipairs({ X > 0 and i - 1 or -1, X < W - 1 and i + 1 or -1, i - W, i + W }) do
          if q >= 0 and floorAt[q] and not seen[q] then
            seen[q] = true
            todo[#todo + 1] = q
          end
        end
      end
    end
    if sp.extend then
      for x = 0, W - 1 do
        local last
        for y = 0, H - 1 do if art.px[(y * W + x) * 4 + 4] > 0 then last = y end end
        if last then
          local s = (last * W + x) * 4
          for y = last + 1, math.min(H - 1, last + sp.extend) do
            local o = (y * W + x) * 4
            for c = 1, 4 do art.px[o + c] = art.px[s + c] end
          end
        end
      end
    end
    local ring = {}
    for _, c in ipairs(sp.ring or {}) do ring[c[1] * 65536 + c[2] * 256 + c[3]] = true end
    local tex = Kernel.withRing(art, ring)
    local helpers = Specs and Specs.helpers or {}
    local dx, dz = (f.sx % 2) * 8, (f.sy % 2) * 8
    local part
    if sp.shape == "lathe" and helpers.ProjLathe then
      -- a turned thing (a pot, a basket): smooth, its drawing projected, where this variant's
      -- half-cell offset puts it
      local c = sp.lathe
      local profile = c.profile
      if (t.radius or 1) ~= 1 or (t.height or 1) ~= 1 then
        profile = {}
        for n, q in ipairs(c.profile) do profile[n] = { q[1] * (t.height or 1), q[2] * (t.radius or 1) } end
      end
      part = helpers.ProjLathe(sp.name, c.cx + dx, c.cz + dz + (t.stand or 0), profile,
        { squash = (c.squash or 1.0) * (t.squash or 1), seg = c.seg or 10 })
    elseif sp.shape == "dome" and helpers.ProjDome then
      -- a heap (fruit): a smooth dome, its drawing projected
      local c = sp.dome
      local r = t.radius or 1
      part = helpers.ProjDome(sp.name, c.cx + dx, c.cz + dz + (t.stand or 0), c.rx * r, c.rz * r, c.h * (t.height or 1),
        { seg = c.seg or 12, rings = c.rings or 3 })
    elseif sp.shape == "flag" then
      -- a flag on its pole: a card standing at the pole's foot, over the whole grid (a frame of the
      -- cloth's animation reaches where the first does not draw)
      local grid0 = Props.OBJECTS[sp.props].grid
      local foot = 0
      for k in pairs(f.present) do
        local _, j = k:match("(%d+),(%d+)")
        foot = math.max(foot, dz + tonumber(j) * 8 + 8)
      end
      part = Kernel.Card("flag~live", art, foot, 0, 0, { dx, dx + #grid0[1] * 8, dz })
    elseif not sp.shape then
      part = Kernel.Mound("mound", tex, { rise = sp.rise * (t.rise or 1), step = sp.step, ring = ring, rows = H })
    end
    if not part then return nil end
    local mesh = Kernel.build({ part })
    -- (cut to the drawing's box: the texel beside it is nothing of the object's)
    if sp.clip_art and Kernel.clipToArt then Kernel.clipToArt(mesh, art) end
    local image, imageData = imageOf(tex.w, tex.h, function(data)
      local px = tex.px
      for y = 0, tex.h - 1 do
        for x = 0, tex.w - 1 do
          local o = (y * tex.w + x) * 4
          data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
        end
      end
    end)
    local owned, core = {}, {}
    for _, c in ipairs(cells) do
      owned[(c[1] - cx0) .. "," .. (c[2] - cy0)] = true
      core[#core + 1] = { c[1] - cx0, c[2] - cy0 }
    end
    local md = { spec = { name = key, owned = owned, ground = sp.ground }, ref = { w = w, h = h, template = {} },
                 core = core, art = art, tris = mesh.tris, image = image, _data = imageData, texW = tex.w, texH = tex.h,
                 primaryOnly = true, quads = quads, prop = sp.name, tex = tex, bare = bareOf(mesh.tris, art) }
    -- a flag's cloth: every pixel of its tiles follows the game's animation of them (the
    -- engine's bank for them is their upper layer, its colour 0 clear)
    if sp.live_tiles then
      local grid0 = Props.OBJECTS[sp.props].grid
      local texels, lv = {}, nil
      for k in pairs(f.present) do
        local i, j = k:match("(%d+),(%d+)")
        i, j = tonumber(i), tonumber(j)
        local t = grid0[j + 1][i + 1]
        t = type(t) == "table" and t[1] or t
        if t and t >= sp.live_tiles[1] and t < sp.live_tiles[2] then
          local sx, sy = f.sx + i, f.sy + j
          local ci, cj = math.floor(sx / 2) - cx0, math.floor(sy / 2) - cy0
          local qx, qy = sx % 2, sy % 2
          local c = grid.at(gx0 + ci, gy0 + cj)
          local frames, n = animFramesOf(c.pair, c.mid, true)
          if frames and (not lv or lv.frames == n) then
            lv = lv or { pair = c.pair, mid = c.mid, frames = n, texels = texels, upper = true }
            for y = 0, 7 do
              for x = 0, 7 do
                local o = #texels
                texels[o + 1], texels[o + 2] = ci * 16 + qx * 8 + x, cj * 16 + qy * 8 + y
                for fr = 0, n - 1 do
                  local r, g, b = frames[fr](qx * 8 + x, qy * 8 + y)
                  local d = o + 3 + 4 * fr
                  texels[d], texels[d + 1], texels[d + 2], texels[d + 3] = r or 0, g or 0, b or 0, r and 1 or 0
                end
              end
            end
          end
        end
      end
      if lv and #texels > 0 then
        md.live = lv
        liveModels[#liveModels + 1] = md
      end
    end
    propModels[key] = md
    return md
  end

  -- every prop of the maps the window shows, stood where it is drawn, whatever else stands on its
  -- cells (Slateport's goods on the stalls): the cells of its own map no placement before it
  -- holds are its own (voxel_building.c CellGridOf, the first placement answering; across a seam
  -- the next map's), laying their own drawing for ground, the object's subtiles left out
  local function placeProps(grid, NativeTileset, found, where)
    local maps = {}
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        local _, _, _, id, ox, oy = where(c.cx, c.cy)
        if id and not maps[id] then maps[id] = { ox, oy, c.pair } end
      end
    end
    local ids = {}
    for id in pairs(maps) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local L = World.layout(id)
      local list = L and propFinds[L.id]
      if L and not list then
        local pair = maps[id][3]
        list = Props.find(L, function(LL, lower)
          -- (an object drawn in the lower layer: the raw metatiles' lower layer)
          if lower then return World.subtiles(LL, nil, true) end
          if LL ~= L then return World.subtiles(LL) end
          return World.subtiles(LL, function(m) return propMid(pair, m) end)
        end, World.neighbours)
        propFinds[L.id] = list
        slice("props: find")
      end
      -- (the quarters every prop here leaves out of each cell's drawing: a cell two props share -
      -- a log fence's two posts - lays neither of them flat)
      local prepared, leftOut = {}, {}
      for n, f in ipairs(list or {}) do
        local sp = propSpec(f.name)
        local cells, x0, y0, w, h = Props.cellsOf(f.name, f.sx, f.sy)
        local gx0, gy0 = x0 + maps[id][1], y0 + maps[id][2]
        local ok = sp ~= nil
        for _, c in ipairs(cells) do
          local g = grid.at(gx0 + c[1] - x0, gy0 + c[2] - y0)
          if not g or not g.mid then ok = false end
        end
        local md = ok and propModel(sp, f, cells, gx0, gy0, w, h, grid, L)
        if md then slice("props: model") end
        prepared[n] = { cells, x0, y0, w, h, gx0, gy0, md, f }
        if md then
          for _, c in ipairs(cells) do
            local g = grid.at(gx0 + c[1] - x0, gy0 + c[2] - y0)
            local q, have = md.quads[(c[1] - x0) .. "," .. (c[2] - y0)] or 0, leftOut[g] or 0
            for b = 0, 3 do
              local bit = 2 ^ b
              if math.floor(q / bit) % 2 == 1 and math.floor(have / bit) % 2 == 0 then have = have + bit end
            end
            leftOut[g] = have
          end
        end
      end
      for n in ipairs(list or {}) do
        local cells, x0, y0, w, h, gx0, gy0, md, f = unpack(prepared[n], 1, 9)
        if md then
          slice("props: ground")
          local pl = { model = md, cx = gx0, cy = gy0 }
          local tops = Buildings.tops(md)
          for _, c in ipairs(cells) do
            local i, j = c[1] - x0, c[2] - y0
            local g = grid.at(gx0 + i, gy0 + j)
            if not g.model and select(4, where(g.cx, g.cy)) == id then
              g.model = pl
              g.top = tops[i .. "," .. j] or 0
            end
          end
          -- the ground: each cell's own drawing, the object's quarters of its upper layer left out
          -- but where its model leaves the object's drawing bare (md.bare: laid flat)
          local ax0, ay0 = math.floor(f.sx / 2), math.floor(f.sy / 2)
          local AW, apx = md.art.w, md.art.px
          pl.ground = imageOf(w * 16, h * 16, function(data)
            for _, c in ipairs(cells) do
              local i, j = c[1] - x0, c[2] - y0
              local ai, aj = (c[1] - ax0) * 16, (c[2] - ay0) * 16
              local g = grid.at(gx0 + i, gy0 + j)
              local src = pixelSource(NativeTileset, g.pair)
              local wa = World.art(g.pair)
              local gm = propMid(g.pair, g.mid)
              local lower = wa and wa.pixels(gm, 0)
              local q = leftOut[g] or md.quads[i .. "," .. j] or 0
              for y = 0, 15 do
                for x = 0, 15 do
                  local r, gg, b
                  local bit = 2 ^ ((y >= 8 and 2 or 0) + (x >= 8 and 1 or 0))
                  local mine = math.floor(q / bit) % 2 == 1
                  local p = mine and lower and lower[y * 16 + x]
                  local ak = (aj + y) * AW + ai + x
                  if mine and md.bare[ak] and ai + x >= 0 and ai + x < AW then
                    r, gg, b = apx[ak * 4 + 1], apx[ak * 4 + 2], apx[ak * 4 + 3]
                  elseif p then
                    r, gg, b = p[1] / 255, p[2] / 255, p[3] / 255
                  elseif src then
                    r, gg, b = src.under(gm, x, y)
                    local r1, g1, b1, a1 = src.over(gm, x, y)
                    if a1 and a1 > 0.5 and not mine then r, gg, b = r1, g1, b1 end
                  end
                  if r then data:setPixel(i * 16 + x, j * 16 + y, r, gg, b, 1) end
                end
              end
            end
          end)
          found[#found + 1] = pl
        end
      end
    end
  end

  -- ── the cable car's poles and cable (Route 112, Mt. Chimney: src/scene/models/cable.lua) ──
  -- Found once a layout off its drawing; a pole stands on its foot's cell, a cable is hung between
  -- two cells (pl.dy at its first end, pl.dyB at its second). Their cells stay the relief's: drawn
  -- less the quarters the pole or the cable is drawn on (cell.bareQ), the rock going on behind.
  local Cable = deps.Cable
  local cableFinds = {}
  local function cableModels(L, NativeTileset)
    if cableFinds[L.id] ~= nil then return cableFinds[L.id] or nil end
    cableFinds[L.id] = false
    local P = World.pretArt and World.pretArt(L)
    if not (P and L.grid) then return nil end
    local grid, W = L.grid, L.w
    local art = { w = L.w, h = L.h, entries = P.entries, layerPixels = P.layerPixels, cellImage = P.cellImage,
                  metatile = function(x, y)
                    local i = (y * W + x) * 2 + 1
                    return (grid:byte(i) + grid:byte(i + 1) * 256) % 1024
                  end }
    local short = tostring(L.name or L.id):gsub("^LAYOUT_", ""):lower()
    local list = {}
    for _, c in ipairs(Cable.models(art, short)) do
      local mesh = Kernel.build(c.parts)
      -- (cut to the drawing's box, then read off its grown band: a texel beside the drawing is the
      -- drawing's nearest colour)
      if Kernel.clipToArt then Kernel.clipToArt(mesh, c.art) end
      local tex = Kernel.withRing(c.art, {})
      local seen = {}
      for _, t in ipairs(mesh.tris) do
        for k = 1, 3 do
          local p = t[k]
          if not seen[p] then seen[p] = true; p[5] = p[5] + 2 * c.art.h end
        end
      end
      local image, imageData = imageOf(tex.w, tex.h, function(data)
        local px = tex.px
        for y = 0, tex.h - 1 do
          for x = 0, tex.w - 1 do
            local o = (y * tex.w + x) * 4
            data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
          end
        end
      end)
      if image then
        list[#list + 1] = { at = c.rect, model = {
          spec = { name = c.name, owned = c.owned, ground = { 0x271 } },
          ref = { w = c.rect[3], h = c.rect[4], template = {} }, core = c.core, art = c.art, tris = mesh.tris,
          image = image, _data = imageData, texW = tex.w, texH = tex.h, primaryOnly = true, span = c.span } }
      end
    end
    cableFinds[L.id] = list
    return list
  end

  local function placeCable(grid, NativeTileset, found, where)
    local maps = {}
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        local _, _, _, id, ox, oy = where(c.cx, c.cy)
        if id and not maps[id] and c.pair and select(2, Components.names(c.pair)) == Cable.SECONDARY then
          maps[id] = { ox, oy }
        end
      end
    end
    local ids = {}
    for id in pairs(maps) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local L = World.layout(id)
      for _, e in ipairs(L and cableModels(L, NativeTileset) or {}) do
        local md = e.model
        local pl = { model = md, cx = e.at[1] + maps[id][1], cy = e.at[2] + maps[id][2] }
        local any = false
        for _, k in ipairs(md.core) do
          local g = grid.at(pl.cx + k[1], pl.cy + k[2])
          if g and not g.model and g.mid and select(4, where(g.cx, g.cy)) == id then
            local P = World.pretArt(L)
            local q = 0
            for p in pairs(P and P.layerPixels(g.mid, 1) or {}) do
              local bit = 2 ^ (math.floor(p / 128) * 2 + math.floor((p % 16) / 8))
              if math.floor(q / bit) % 2 == 0 then q = q + bit end
            end
            g.model, g.top, g.bareQ = pl, 0, q
            any = true
          end
        end
        -- (its cells' ground where the relief does not draw them: their drawing less those quarters)
        if any then
          local w, h = md.ref.w, md.ref.h
          pl.ground = imageOf(w * 16, h * 16, function(data)
            for j = 0, h - 1 do
              for i = 0, w - 1 do
                local g = grid.at(pl.cx + i, pl.cy + j)
                if g and g.model == pl then
                  local px = lessQuarters(NativeTileset, g.pair, g.mid, g.bareQ)
                  for y = 0, 15 do
                    for x = 0, 15 do
                      local r, gg, b = px(x, y)
                      if r then data:setPixel(i * 16 + x, j * 16 + y, r, gg, b, 1) end
                    end
                  end
                end
              end
            end
          end)
        end
        found[#found + 1] = pl
      end
    end
  end

  -- ── Route 110's Cycling Road: a deck on piers read off its drawing (src/scene/models/bridge.lua) ──
  -- Read once a game for the whole layout (a few seconds of work, run a few milliseconds a frame
  -- from the warm-up, or inside the relief's own background build) and kept in the model cache:
  -- one model per cell drawn alike, all of them on one texture (each block framed by a copy of its
  -- edge, as Emerald 3DS's gutter: a face ending on a block's edge samples a hair past it).
  local Bridge = deps.Bridge
  local bridges = {}          -- layout name -> { co, done, at, models, image, error, ms }
  Scene.BRIDGE_SLICE = 0.004
  local BRIDGE_ROWS = 4096    -- the atlas's height: blocks in columns of 18 texels

  local function bridgeIo(L)
    local roles = World and World.roles(L)
    local pair = World and World.pretArt(L)
    if not (roles and pair and L.grid) then return nil end
    local curb
    for _, sp in ipairs(Components and Components.SPECS or {}) do if sp.name == "curb" then curb = sp end end
    if not curb then return nil end
    local grid, W, H = L.grid, L.w, L.h
    local function cellAt(x, y)
      local i = (y * W + x) * 2 + 1
      return grid:byte(i) + grid:byte(i + 1) * 256
    end
    local function on(x, y) return x >= 0 and y >= 0 and x < W and y < H end
    return {
      w = W, h = H,
      metatile = function(x, y) return cellAt(x, y) % 1024 end,
      elevation = function(x, y) return on(x, y) and math.floor(cellAt(x, y) / 4096) % 16 or 0 end,
      blocked = function(x, y) return on(x, y) and math.floor(cellAt(x, y) / 1024) % 4 ~= 0 end,
      role = function(x, y) return roles.role(x, y) end,
      subtiles = pair.subtiles, cellImage = pair.cellImage,
      curb = { tiles = curb.tiles, fill = curb.fill, ground = curb.ground[1], height = curb.height },
    }
  end

  -- the blocks as the scene's models, on one texture: { at = { [C] = md }, models, image, data }
  local function bridgeModels(list, atlasW, atlasH, pixels)
    local okD, data = pcall(love.image.newImageData, atlasW, atlasH, "rgba8", pixels)
    if not okD then return nil, tostring(data) end
    local okI, image = pcall(G.newImage, data)
    if not okI then return nil, tostring(image) end
    image:setFilter("nearest", "nearest")
    local res = { at = {}, models = {}, image = image, data = data }
    for _, b in ipairs(list) do
      local md = { spec = { name = b.name, owned = { ["0,0"] = true }, ground = { b.ground } },
                   ref = { w = 1, h = 1, template = {} }, core = { { 0, 0 } }, tris = b.tris, image = image,
                   texW = atlasW, texH = atlasH, tops = { ["0,0"] = b.top / 16 }, primaryOnly = true,
                   groundMid = b.ground, patch = b.patch, bridge = true,
                   footprints = { ["0,0"] = b.footprint or false } }
      res.models[#res.models + 1] = md
      for _, p in ipairs(b.placed) do res.at[p[2] * 4096 + p[1]] = md end
    end
    return res
  end

  -- (the cache: one text file of the blocks, their triangles in the atlas's texels, and the atlas)
  local function bridgeSerialize(list, atlasW, atlasH, decks)
    local out = { ("bridge 2 %d %d %d %d\n"):format(atlasW, atlasH, #list, #decks) }
    for _, d in ipairs(decks) do out[#out + 1] = ("D %d %d %d %d %d\n"):format(d[1], d[2], d[3], d[4], d[5]) end
    local f = function(v) return ("%.9g"):format(v) end
    for _, b in ipairs(list) do
      local placed = {}
      for _, p in ipairs(b.placed) do placed[#placed + 1] = p[1] .. " " .. p[2] end
      out[#out + 1] = ("B %s %d %d %d %d %d %s %s\n"):format(b.name, b.ground, b.top, #b.placed,
        b.patch and 1 or 0, #b.tris, table.concat(placed, " "), b.footprint and table.concat(b.footprint, ",") or "-")
      if b.patch then
        local t = {}
        for k = 0, 255 do t[k + 1] = b.patch[k] and tostring(b.patch[k]) or "-1" end
        out[#out + 1] = table.concat(t, " ") .. "\n"
      end
      for _, t in ipairs(b.tris) do
        local v = {}
        for k = 1, 3 do for i = 1, 5 do v[#v + 1] = f(t[k][i]) end end
        v[#v + 1] = f(t.shade or 1)
        out[#out + 1] = table.concat(v, " ") .. "\n"
      end
    end
    return table.concat(out)
  end
  local function bridgeParse(src)
    local lines = src:gmatch("[^\n]+")
    local head = lines()
    local atlasW, atlasH, n, nd = (head or ""):match("^bridge 2 (%d+) (%d+) (%d+) (%d+)$")
    if not atlasW then return nil end
    local decks = {}
    for i = 1, tonumber(nd) do
      local x, y, t, b, g = lines():match("^D (%-?%d+) (%-?%d+) (%-?%d+) (%-?%d+) (%-?%d+)$")
      decks[i] = { tonumber(x), tonumber(y), tonumber(t), tonumber(b), tonumber(g) }
    end
    local list = {}
    for _ = 1, tonumber(n) do
      local l = lines()
      local fields = {}
      for w in (l or ""):gmatch("%S+") do fields[#fields + 1] = w end
      if fields[1] ~= "B" then return nil end
      local b = { name = fields[2], ground = tonumber(fields[3]), top = tonumber(fields[4]), placed = {}, tris = {} }
      local np, hasPatch, nt = tonumber(fields[5]), fields[6] == "1", tonumber(fields[7])
      for i = 1, np do b.placed[i] = { tonumber(fields[7 + 2 * i - 1]), tonumber(fields[7 + 2 * i]) } end
      local fp = fields[8 + 2 * np]
      if fp and fp ~= "-" then
        b.footprint = {}
        for v in fp:gmatch("[^,]+") do b.footprint[#b.footprint + 1] = tonumber(v) end
      end
      if hasPatch then
        b.patch = {}
        local k = 0
        for w in lines():gmatch("%S+") do
          local v = tonumber(w)
          if v >= 0 then b.patch[k] = v end
          k = k + 1
        end
      end
      for i = 1, nt do
        local v, j = {}, 0
        for w in lines():gmatch("%S+") do j = j + 1; v[j] = tonumber(w) end
        b.tris[i] = { { v[1], v[2], v[3], v[4], v[5] }, { v[6], v[7], v[8], v[9], v[10] },
                      { v[11], v[12], v[13], v[14], v[15] }, shade = v[16] }
      end
      list[#list + 1] = b
    end
    return list, tonumber(atlasW), tonumber(atlasH), decks
  end

  -- the whole build, inside a coroutine: tick() yields when its slice is spent
  local function bridgeBuild(name, tick)
    local conf = Bridge.BRIDGES[name]
    local L = World.layout(name)
    local io = L and bridgeIo(L)
    if not io then return nil, "no layout data" end
    local br = Bridge.read(io, conf, tick)
    local blocks = Bridge.blocks(br, "cycling_road_" .. name:gsub("^LAYOUT_", ""):lower(), tick)
    local decks = Bridge.decks(br)
    -- the atlas: each block at (ox + 1, oy + 1), framed by a copy of its edge
    local cols, ox, oy = 1, 0, 0
    local spots = {}
    for i, b in ipairs(blocks) do
      if oy + b.art.h + 2 > BRIDGE_ROWS then cols, ox, oy = cols + 1, ox + 18, 0 end
      spots[i] = { ox, oy }
      oy = oy + b.art.h + 2
    end
    local atlasW, atlasH = cols * 18, #blocks > 0 and (cols > 1 and BRIDGE_ROWS or oy) or 1
    local bytes = {}
    local pixels = {}
    local function at(x, y) return (y * atlasW + x) * 4 end
    for k = 0, atlasW * atlasH * 4 - 1 do pixels[k] = 0 end
    local list = {}
    for i, b in ipairs(blocks) do
      local sx, sy = spots[i][1], spots[i][2]
      local a = b.art
      for y = -1, a.h do
        for x = -1, 16 do
          local cx, cy = math.max(0, math.min(15, x)), math.max(0, math.min(a.h - 1, y))
          local o = (cy * 16 + cx) * 4
          local d = at(sx + 1 + x, sy + 1 + y)
          if a.px[o + 4] > 0 then
            pixels[d], pixels[d + 1], pixels[d + 2], pixels[d + 3] = math.floor(a.px[o + 1] * 255 + 0.5),
              math.floor(a.px[o + 2] * 255 + 0.5), math.floor(a.px[o + 3] * 255 + 0.5), 255
          end
        end
      end
      local mesh = Bridge.mesh(b, io.curb.height)
      local tris = {}
      for j, t in ipairs(mesh.tris) do
        local nt = { shade = t.shade }
        for k = 1, 3 do
          local p = t[k]
          nt[k] = { p[1], p[2], p[3], p[4] + sx + 1, p[5] + sy + 1 }
        end
        tris[j] = nt
      end
      list[i] = { name = b.name, ground = b.ground, top = b.top, placed = b.placed, patch = b.patch, tris = tris,
                  footprint = b.footprint }
      tick("atlas")
    end
    for k = 0, atlasW * atlasH * 4 - 1 do bytes[k + 1] = string.char(pixels[k]) end
    return list, atlasW, atlasH, table.concat(bytes), decks
  end

  local function bridgeFinish(name, st, list, atlasW, atlasH, rgba, decks, fromCache)
    local res, why = bridgeModels(list, atlasW, atlasH, rgba)
    if not res then st.error = why; return end
    st.done, st.at, st.models, st.image, st.decks = true, res.at, res.models, res.image, decks
    if not fromCache and Scene.cacheModels and not Scene.keepNone and Scene.modelCache then
      Scene.modelCache.write(name .. ".bridge", bridgeSerialize(list, atlasW, atlasH, decks))
      Scene.modelCache.write(name .. ".bridge.rgba", rgba)
    end
  end

  --- (internal) A layout's bridge job: started on first ask, read from the cache when it is
  --- there.
  local function bridgeJob(name)
    local st = bridges[name]
    if st then return st end
    st = {}
    bridges[name] = st
    if not (Bridge and Bridge.BRIDGES[name] and World and Components) then st.error = "no bridge"; return st end
    local c = Scene.cacheModels and Scene.modelCache
    local src = c and c.read(name .. ".bridge")
    local rgba = src and c.read(name .. ".bridge.rgba")
    if src and rgba then
      local okP, list, w, h, decks = pcall(bridgeParse, src)
      if okP and list and #rgba == w * h * 4 then
        bridgeFinish(name, st, list, w, h, rgba, decks, true)
        st.cached = true
        if st.done then return st end
      end
    end
    local clock = love.timer and love.timer.getTime or os.clock
    st.t0 = clock()
    st.co = coroutine.create(function()
      return bridgeBuild(name, function(label)
        local t = clock()
        -- (dev: Scene.bridgeWatch = seconds; every longer stretch between two ticks, the ticks'
        -- labels either side of it)
        if Scene.bridgeWatch then
          if st.lastTick and t - st.lastTick > Scene.bridgeWatch then
            st.gaps = st.gaps or {}
            st.gaps[#st.gaps + 1] = ("%.0f ms %s -> %s"):format((t - st.lastTick) * 1000, tostring(st.lastLabel),
              tostring(label))
          end
          st.lastTick, st.lastLabel = t, label
        end
        if st.budget and t - st.sliceStart > st.budget then
          coroutine.yield()
          st.lastTick = clock()
        end
      end)
    end)
    return st
  end

  --- (internal) Run a layout's bridge job for `budget` seconds (nil: to its end); `outer` is
  --- called between slices (the relief's own tick, when it runs inside that build).
  local function bridgeStep(name, budget, outer)
    local st = bridgeJob(name)
    local clock = love.timer and love.timer.getTime or os.clock
    while st.co do
      st.budget, st.sliceStart = budget or (outer and Scene.BRIDGE_SLICE) or nil, clock()
      local ok, list, w, h, rgba, decks = coroutine.resume(st.co)
      if not ok then
        st.error, st.co = tostring(list), nil
      elseif coroutine.status(st.co) == "dead" then
        st.co = nil
        if list then
          bridgeFinish(name, st, list, w, h, rgba, decks, false)
          st.ms = math.floor((clock() - st.t0) * 1000 + 0.5)
        else
          st.error = tostring(w)
        end
      elseif budget then
        break
      elseif outer then
        outer()
      end
    end
    return st
  end

  --- The bridge of a layout (LAYOUT_X) made ready, built now if it is not yet: { at = { [y * 4096
  --- + x] = model }, models, image } or nil and why. tick (optional): the relief's, between slices.
  function Scene.bridge(name, tick)
    if not (Bridge and Bridge.BRIDGES[name]) then return nil, "no bridge" end
    local st = bridgeStep(name, nil, tick)
    if st.done then return st end
    return nil, st.error
  end
  function Scene.hasBridge(name) return Bridge ~= nil and Bridge.BRIDGES[name] ~= nil end

  --- A layout's deck table (Emerald 3DS's: Route 110's Cycling Road, Fortree's decks, bridges and
  --- ladders), for an overworld that lifts its walkers: { { x, y, top, bottom, gate } } - the
  --- surface a walker on cell (x, y) stands on, pixels over the ground at the cell's top and bottom
  --- edges, and the elevation it must be at to be up there (0: any) - or nil. The bridge's is built
  --- with it (Scene.bridge: now, if it is not yet).
  local deckTables = {}
  local BEAM_HEIGHT = 14
  local BEAM_RIDE = { [0x0ED] = true, [0x0F1] = true, [0x0F3] = true, [0x0F4] = true, [0x0F7] = true, [0x0FB] = true,
                      [0x0FC] = true, [0x0FD] = true }
  local BEAM_RIDE_LILYCOVE = { [0x313] = true, [0x316] = true, [0x31D] = true, [0x31E] = true }
  function Scene.decks(name)
    if deckTables[name] ~= nil then return deckTables[name] or nil end
    if Scene.hasBridge(name) then
      local st = Scene.bridge(name)
      if st and st.decks then deckTables[name] = st.decks end
      return st and st.decks or nil
    end
    local f = Specs and Specs.decks and Specs.decks[name]
    local L = World and World.layout(name)
    if not (L and L.grid) then return nil end
    local grid, W = L.grid, L.w
    local function cellAt(x, y)
      local i = (y * W + x) * 2 + 1
      return grid:byte(i) + grid:byte(i + 1) * 256
    end
    local out = f and f({ w = L.w, h = L.h, metatile = function(x, y) return cellAt(x, y) % 1024 end,
                          elevation = function(x, y) return math.floor(cellAt(x, y) / 4096) % 16 end }) or nil
    -- the Acro Bike's rails (voxel_props.beam_decks): the cells ridden (the rail's own metatiles, not
    -- its posts' cells south of them), lifted the beam's height over the water under it
    local p, s
    if Components then p, s = Components.names(L.pair) end
    if p == "general" and hoennTilesets() then
      for y = 0, L.h - 1 do
        for x = 0, W - 1 do
          local m = cellAt(x, y) % 1024
          if BEAM_RIDE[m] or (s == "lilycove" and BEAM_RIDE_LILYCOVE[m]) then
            out = out or {}
            out[#out + 1] = { x, y, BEAM_HEIGHT, BEAM_HEIGHT, 0 }
          end
        end
      end
    end
    -- (a room piece that is stood on, `stand`: its top under its cells - the Mossdeep Gym's sofa,
    -- Tate and Liza on it)
    local RS, In = hoennTilesets() and deps.RoomSpecs, deps.Interiors
    for _, r in ipairs(RS and In and In.inside and RS or {}) do
      local it = r.interior
      if it and it.layout == name then
        for _, pc in ipairs(it.pieces or {}) do
          if pc.stand then
            local top = math.floor((pc.base or 0) + pc.height)
            for y = 0, L.h - 1 do
              for x = 0, W - 1 do
                if In.inside(pc.shape, x * 16 + 8, y * 16 + 8) then
                  out = out or {}
                  out[#out + 1] = { x, y, top, top, 0 }
                end
              end
            end
          end
        end
      end
    end
    deckTables[name] = out or false
    return out
  end
  --- (dev) A layout's bridge read afresh: its blocks (Bridge.blocks) and the curb's height, or nil.
  function Scene._bridgeBlocks(name)
    local L = World and World.layout(name)
    local io = L and bridgeIo(L)
    if not io then return nil end
    local br = Bridge.read(io, Bridge.BRIDGES[name])
    return Bridge.blocks(br, "cycling_road", nil), io.curb.height, br
  end
  function Scene._bridgeMesh(block, curbHeight) return Bridge.mesh(block, curbHeight) end
  --- (dev) One slice of a layout's bridge job (budget seconds; nil: to its end); `fresh` starts it
  --- over, the cache left unread ("cache": over, from the cache). Returns { done, cached, ms, error,
  --- running, models }.
  function Scene._bridgeJob(name, budget, fresh, watch)
    if watch ~= nil then Scene.bridgeWatch = watch or nil end
    if fresh then
      bridges[name] = nil
      local was = Scene.cacheModels
      if fresh ~= "cache" then Scene.cacheModels = false end
      bridgeJob(name)
      Scene.cacheModels = was
    end
    local st = bridgeStep(name, budget)
    return { done = st.done, cached = st.cached, ms = st.ms, error = st.error, running = st.co ~= nil,
             models = st.models and #st.models or 0, gaps = st.gaps }
  end

  -- a placement's ground: its metatile, the drawing laid on it over it (one image per kind)
  local bridgeGrounds = setmetatable({}, { __mode = "k" })
  -- ── rooms: their walls and furniture (src/scene/models/interiors.lua) ──
  local Interiors, RoomSpecs = deps.Interiors, deps.RoomSpecs
  -- the layouts a room reader reads: io.layout(name) -> Interiors.layoutOf's, or nil
  -- a layout no map is drawn with, which a script swaps into one (setmaplayoutindex): its cells
  -- from the engine's own baked layout (metatile, collision, elevation), or nil
  local function swappedBlocks(num, w, h)
    local Dataset, NativePack = req("src.core.game3.dataset"), req("src.import.gba.native_pack")
    local cache = Dataset and Dataset.cache()
    if not (cache and NativePack and NativePack.decodeMidLayout) then return nil end
    -- (the engine's native tree, by its own constant: src/scene/cache.lua)
    local root = deps.Cache and deps.Cache.native()
    if not root then return nil end
    local src = cache:read(root .. "/layout_files.lua")
    local chunk = src and load(src, "=layout_files", "t", {})
    local okF, files = pcall(chunk or error)
    local key = okF and type(files) == "table" and files[num] or nil
    local blob = key and cache:read(root .. "/layouts/" .. key .. ".mid")
    local okD, d = pcall(NativePack.decodeMidLayout, blob)
    -- (its grid padded past the layout's own size; its collision the engine's own code: blocked
    -- or not is all a room reads of it)
    local tw, th = d and (d.trueWidth or d.width), d and (d.trueHeight or d.height)
    if not (okD and d and tw == w and th == h and d.width >= w and #d.cells >= d.width * h) then return nil end
    local blocks = {}
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local c = d.cells[y * d.width + x + 1]
        blocks[y * w + x] = c.mid % 1024 + ((c.coll or 0) ~= 0 and 1024 or 0)
      end
    end
    return blocks
  end
  local bankManifests = {}
  -- a modelled room's layout number: the specs' own (RoomSpecs.ids: Emerald's, FireRed's); Ruby and
  -- Sapphire number their layouts otherwise, and find Emerald's rooms by name
  local function roomNum(name)
    if copiesEmerald() then return nil end
    return RoomSpecs.ids and RoomSpecs.ids[name]
  end
  -- a modelled room's layout (and, in Ruby and Sapphire, its record against Emerald's prints:
  -- emeraldRecord): by the specs' number; in Ruby and Sapphire by name, or by the name of
  -- a map Emerald draws with it (a layout pret names apart, LAYOUT_POKEMON_CENTER_1F: Oldale's
  -- Center's, src/scene/games/emerald_prints.lua's aliases), where they draw it as Emerald does
  -- the layouts a game's own room specs read (Ruby's and Sapphire's: `own`, read off their own
  -- drawing, never checked against Emerald's)
  local ownRoomsOf = setmetatable({}, { __mode = "k" })
  local function ownRoom(name)
    if not RoomSpecs then return false end
    local set = ownRoomsOf[RoomSpecs]
    if not set then
      set = {}
      for _, r in ipairs(RoomSpecs) do
        if r.own and r.interior then set[r.interior.layout] = true end
      end
      ownRoomsOf[RoomSpecs] = set
    end
    return set[name] == true
  end
  local function roomLayout(name)
    if not World then return nil end
    if copiesEmerald() and ownRoom(name) then return World.layout(name) end
    if copiesEmerald() then
      local L = World.layout(name)
      -- (by its name, else by the maps Emerald draws with it: the first drawn as Emerald's, else
      -- the first of Emerald's size)
      local P = deps.EmeraldPrints
      local r = L and emeraldRecord(L, name)
      if r and r.size then return L, r end
      local sized, sizedR
      for _, alias in ipairs(P and P.aliases and P.aliases[name] or {}) do
        local A = World.layout(alias)
        local ra = A and emeraldRecord(A, alias)
        if ra and ra.same then return A, ra end
        if ra and ra.size and not sized then sized, sizedR = A, ra end
      end
      return sized, sizedR
    end
    local num = roomNum(name)
    return num and World.layout(num) or World.layout(name)
  end
  -- a room's pieces, less those over cells Ruby and Sapphire draw otherwise than Emerald (each
  -- piece's cells, its rect, in its room: its own 8x8 blocks Emerald's); all of them elsewhere
  local function trustedPieces(spec, pieces)
    if type(pieces) ~= "table" or not copiesEmerald() or spec.own then return pieces end
    local L, r = roomLayout(spec.interior.layout)
    if not (L and r) then return {} end
    if r.same then return pieces end
    local out = {}
    for _, pc in ipairs(pieces) do
      local rc, ok = pc.rect, true
      if type(rc) == "table" then
        for y = rc[2], rc[2] + rc[4] - 1 do
          for x = rc[1], rc[1] + rc[3] - 1 do
            if not r.ok(x, y) then ok = false; break end
          end
          if not ok then break end
        end
      end
      if ok then out[#out + 1] = pc end
    end
    return out
  end
  local function roomIo()
    local cache = {}
    return { layout = function(name)
      if cache[name] ~= nil then return cache[name] or nil end
      cache[name] = false
      -- (a room nobody modelled by its number: "#61")
      local own = tonumber(tostring(name):match("^#(%d+)$"))
      local L
      if own then L = World and World.layout(own) else L = roomLayout(name) end
      local num = own or roomNum(name)
      local blocks
      -- (a layout a script swaps into another's map: drawn with that map's tilesets)
      local over = RoomSpecs.swaps and RoomSpecs.swaps[name]
      if not L and over and num then
        L = World.layout(roomNum(over) or over)
        blocks = L and swappedBlocks(num, L.w, L.h)
        if not blocks then return nil end
      end
      local pair = L and World.pretArt(L)
      if not (L and pair and L.grid) then return nil end
      if not blocks then
        local grid = L.grid
        blocks = {}
        for i = 0, L.w * L.h - 1 do blocks[i] = grid:byte(i * 2 + 1) + grid:byte(i * 2 + 2) * 256 end
      end
      local A = Interiors.layoutOf({ name = name, w = L.w, h = L.h, blocks = blocks }, pair)
      A.enginePair = L.pair
      cache[name] = A
      return A
    end,
    -- a metatile's upper layer in each frame of its tile animation: the engine's baked banks,
    -- read off its files whether or not the field has the map bound (its manifest, then each
    -- frame's metatiles as 256 palette bytes, 0 clear)
    animOver = function(A, m)
      local pair = A.enginePair
      local Dataset = req("src.core.game3.dataset")
      local cache = Dataset and Dataset.cache()
      local native = deps.Cache and deps.Cache.native()
      if not (pair and cache and native) then return nil end
      local root = native .. "/" .. pair .. "/"
      bankManifests[pair] = bankManifests[pair] or (function()
        local src = cache:read(root .. "anim_manifest.lua")
        local chunk = src and load(src, "=anim_manifest", "t", {})
        local ok, man = pcall(chunk or error)
        return ok and type(man) == "table" and man or false
      end)()
      local man = bankManifests[pair]
      for _, row in ipairs(man and man.banks or {}) do
        for k, mid in ipairs(row.overMids or {}) do
          if mid == m and row.overFile then
            local blob = cache:read(root .. row.overFile)
            local n = #row.overMids
            if not blob then return nil end
            local out = {}
            for f = 0, (row.frames or 1) - 1 do
              local base = (f * n + (k - 1)) * 256
              if #blob >= base + 256 then
                out[f] = function(x, y)
                  local b = blob:byte(base + y * 16 + x + 1)
                  if b == 0 then return nil end
                  return b
                end
              end
            end
            return out
          end
        end
      end
      return nil
    end }
  end
  -- (dev: the rooms read afresh, in order, up to and with `upto`: { { name, layout, pieces,
  -- error } }, and the registry of their pieces)
  function Scene._rooms(upto)
    family()
    RoomSpecs = deps.RoomSpecsByGame and deps.RoomSpecsByGame[famGame] or hoennTilesets() and deps.RoomSpecs or nil
    if not (Interiors and RoomSpecs and World) then return nil end
    local io, reg, out = roomIo(), Interiors.registry(), {}
    for _, spec in ipairs(RoomSpecs) do
      local ok, pieces, err = pcall(Interiors.room, spec, io, reg)
      if ok then pieces = trustedPieces(spec, pieces) end
      out[#out + 1] = { name = spec.name, layout = spec.interior.layout, pieces = ok and pieces or nil,
                        error = (not ok) and tostring(pieces) or err }
      if spec.name == upto then break end
    end
    return out, reg
  end
  function Scene._roomBuild(piece, bare) return Interiors.build(piece, bare) end
  -- (dev: a room's layout as the rooms read it - w, h, metatile(cx, cy), cellImage(m): its
  -- drawing - for the room proof, tests/drivers/room_check.lua)
  function Scene._roomLayout(name)
    family()
    RoomSpecs = deps.RoomSpecsByGame and deps.RoomSpecsByGame[famGame] or hoennTilesets() and deps.RoomSpecs or nil
    if not (Interiors and RoomSpecs and World) then return nil end
    return roomIo().layout(name)
  end

  -- the rooms read once a game, in their order, a slice a frame (warm), and kept in the model cache
  -- (Scene Cache): { co, ready (read, and the known furniture stood in every room nobody
  -- modelled: placeRooms may run), done (and cached), error, io, reg, pieces (every room's, in
  -- order), byId = { [layout id] = room layout name }, everywhere = { [layout id] = true },
  -- reusedPixels = { [layout key] = { [pixel] = true } }, models, bares, cached, ms }
  Scene.ROOM_SLICE = 0.004
  Scene.ROOMS_CACHE = 2        -- bumps when what the rooms build or how they are kept changes
  local roomRun

  -- ── the rooms' cache: rooms.index (every piece's facts and places, compressed Lua) and per room
  -- room_<name>.dat (its pieces' triangles and their textures' sizes) and room_<name>.rgba (the
  -- textures, one after another) ──
  local function packData(text)
    local ok, z = pcall(love.data.compress, "string", "zlib", text)
    if ok and z then return "Z" .. z end
    return "R" .. text
  end
  local function unpackData(blob)
    if not blob or #blob < 1 then return nil end
    local kind, body = blob:sub(1, 1), blob:sub(2)
    if kind == "R" then return body end
    if kind == "Z" then
      local ok, text = pcall(love.data.decompress, "string", "zlib", body)
      return ok and text or nil
    end
    return nil
  end
  -- a set of ints as runs: "start,length,..." (sorted)
  local function runsOfSet(set)
    local keys = {}
    for k in pairs(set or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    local out, i = {}, 1
    while i <= #keys do
      local j = i
      while j < #keys and keys[j + 1] == keys[j] + 1 do j = j + 1 end
      out[#out + 1] = keys[i]
      out[#out + 1] = j - i + 1
      i = j + 1
    end
    return "{" .. table.concat(out, ",") .. "}"
  end
  local function setOfRuns(runs)
    local set = {}
    for i = 1, #runs, 2 do
      for k = runs[i], runs[i] + runs[i + 1] - 1 do set[k] = true end
    end
    return set
  end
  local function lit(v)
    local t = type(v)
    if t == "number" then
      if v == math.floor(v) and math.abs(v) < 2 ^ 52 then return ("%d"):format(v) end
      return ("%.17g"):format(v)
    elseif t == "string" then
      return ("%q"):format(v)
    elseif t == "boolean" then
      return tostring(v)
    elseif t == "table" then
      local parts, n = {}, #v
      for i = 1, n do parts[#parts + 1] = v[i] == nil and "false" or lit(v[i]) end
      for k, x in pairs(v) do
        if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
          parts[#parts + 1] = "[" .. lit(k) .. "]=" .. lit(x)
        end
      end
      return "{" .. table.concat(parts, ",") .. "}"
    end
    return "nil"
  end
  -- the signature of the specs a cache was built from
  local function roomsSig()
    local names = {}
    for i, spec in ipairs(RoomSpecs or {}) do names[i] = spec.name .. "#" .. #spec.interior.pieces end
    local text = table.concat(names, ",")
    local ok, digest = pcall(love.data.hash, "md5", text)
    local hex = ok and digest and love.data.encode("string", "hex", digest) or tostring(#text)
    return ("rooms%d:%s"):format(Scene.ROOMS_CACHE, hex)
  end
  -- an image's RGBA bytes
  local function rgbaOf(img)
    local rows = {}
    local ch = string.char
    for y = 0, img.h - 1 do
      local row = {}
      for x = 0, img.w - 1 do
        local c = img.c[y * img.w + x]
        row[x + 1] = c and ch(math.floor(c / 65536), math.floor(c / 256) % 256, c % 256, 255) or "\0\0\0\0"
      end
      rows[y + 1] = table.concat(row)
    end
    return table.concat(rows)
  end
  -- a piece's facts for the index (its parts stay behind: the triangles are in its room's file)
  local function pieceFacts(pc)
    local patches
    if pc.placed_patches then
      patches = {}
      for key, list in pairs(pc.placed_patches) do
        local l = {}
        for n, p in ipairs(list) do
          local img = {}
          for k = 0, 255 do img[k + 1] = p[3][k] end
          l[n] = { p[1], p[2], img }
        end
        patches[key] = l
      end
    end
    local reused = {}
    for n, p in ipairs(pc.reused_at or {}) do reused[n] = { p[1], p[2], p[3], p[4] or false } end
    local owned
    if pc.owned then
      owned = {}
      for k in pairs(pc.owned) do owned[#owned + 1] = k end
      table.sort(owned)
    end
    local parts = { "{name=", lit(pc.name), ",room=", lit(pc.room), ",layout=", lit(pc.layout), ",rect=", lit(pc.rect),
                    ",ground=", lit(pc.ground), ",owned=", lit(owned), ",when=", lit(pc.when), ",placed=", lit(pc.placed),
                    ",patches=", lit(patches), ",reused_at=", lit(reused), ",bare_at=", lit(pc.bare_at) }
    if pc.bare_at then parts[#parts + 1] = ",own=" .. runsOfSet(pc.own) end
    parts[#parts + 1] = "}"
    return table.concat(parts)
  end
  local function writeRoomsCache(st, tick)
    local c = Scene.cacheModels and not Scene.keepNone and Scene.modelCache
    if not c then return end
    -- each room's pieces, built
    local byRoom, order = {}, {}
    for i, pc in ipairs(st.pieces) do
      if not byRoom[pc.room] then byRoom[pc.room] = {}; order[#order + 1] = pc.room end
      local l = byRoom[pc.room]
      l[#l + 1] = i
    end
    for _, room in ipairs(order) do
      local dat, rgba, off = { "return {" }, {}, 0
      for _, i in ipairs(byRoom[room]) do
        local pc = st.pieces[i]
        local entry = { "[", i, "]={" }
        for _, bare in ipairs(pc.bare_at and { false, true } or { false }) do
          local ok, built = pcall(Interiors.build, pc, bare)
          if ok then
            local tris = {}
            for _, t in ipairs(built.tris) do
              for k = 1, 3 do
                local p = t[k]
                tris[#tris + 1] = ("%.9g,%.9g,%.9g,%.9g,%.9g"):format(p[1], p[2], p[3], p[4], p[5])
              end
              tris[#tris + 1] = ("%.9g"):format(t.shade or 1)
            end
            local bytes = rgbaOf(built.art)
            rgba[#rgba + 1] = bytes
            entry[#entry + 1] = ("%s={w=%d,h=%d,off=%d,tris={%s}},"):format(bare and "bare" or "main", built.art.w,
              built.art.h, off, table.concat(tris, ","))
            off = off + #bytes
          end
          tick("cache " .. pc.name)
        end
        entry[#entry + 1] = "},"
        dat[#dat + 1] = table.concat(entry)
      end
      dat[#dat + 1] = "}"
      c.write("room_" .. room .. ".dat", packData(table.concat(dat)))
      c.write("room_" .. room .. ".rgba", packData(table.concat(rgba)))
      tick("cache write " .. room)
    end
    -- the index, last: a cache is whole once it is there
    local idx = { "return {sig=", lit(roomsSig()), ",pieces={" }
    for _, pc in ipairs(st.pieces) do idx[#idx + 1] = pieceFacts(pc) .. "," end
    idx[#idx + 1] = "},reused={"
    for key, set in pairs(st.reg.reusedPixels) do idx[#idx + 1] = "[" .. lit(key) .. "]=" .. runsOfSet(set) .. "," end
    idx[#idx + 1] = "}}"
    c.write("rooms.index", packData(table.concat(idx)))
  end
  local function readRoomsCache(st)
    local c = Scene.cacheModels and Scene.modelCache
    local text = c and unpackData(c.read("rooms.index"))
    if not text then return false end
    local chunk = load(text, "=rooms.index", "t", {})
    local ok, idx = pcall(chunk or error)
    if not (ok and type(idx) == "table" and idx.sig == roomsSig()) then return false end
    for i, f in ipairs(idx.pieces) do
      local pc = { name = f.name, room = f.room, layout = f.layout, rect = f.rect, ground = f.ground, when = f.when,
                   placed = f.placed, bare_at = f.bare_at, idx = i }
      if f.owned then
        pc.owned = {}
        for _, k in ipairs(f.owned) do pc.owned[k] = true end
      end
      if f.patches then
        pc.placed_patches = {}
        for key, list in pairs(f.patches) do
          local l = {}
          for n, p in ipairs(list) do
            local img = {}
            for k = 0, 255 do img[k] = p[3][k + 1] end
            l[n] = { p[1], p[2], img }
          end
          pc.placed_patches[key] = l
        end
      end
      if f.reused_at and #f.reused_at > 0 then
        pc.reused_at = {}
        for n, p in ipairs(f.reused_at) do pc.reused_at[n] = { p[1], p[2], p[3], p[4] or nil } end
      end
      if f.own then pc.own = setOfRuns(f.own) end
      st.pieces[i] = pc
    end
    st.reusedPixels = {}
    for key, runs in pairs(idx.reused or {}) do st.reusedPixels[key] = setOfRuns(runs) end
    return true
  end
  -- a room's file, read once: { [piece index] = { main = { w, h, off, tris }, bare = ... } }, rgba
  local function cachedRoom(st, room)
    st.roomFiles = st.roomFiles or {}
    local hit = st.roomFiles[room]
    if hit ~= nil then return hit or nil end
    st.roomFiles[room] = false
    local c = Scene.modelCache
    local text = c and unpackData(c.read("room_" .. room .. ".dat"))
    local rgba = c and unpackData(c.read("room_" .. room .. ".rgba"))
    local chunk = text and load(text, "=room", "t", {})
    local ok, dat = pcall(chunk or error)
    if not (ok and type(dat) == "table" and rgba) then return nil end
    hit = { dat = dat, rgba = rgba }
    st.roomFiles[room] = hit
    return hit
  end

  local function roomJob()
    if roomRun then return roomRun end
    local st = { pieces = {}, byId = {}, everywhere = {}, models = {}, bares = {}, errors = {} }
    roomRun = st
    -- (the game's own rooms - FireRed's, src/scene/models/interior_specs_firered.lua - or Emerald
    -- 3DS's, by Emerald's layout numbers, for a game drawn with Hoenn's tilesets; none otherwise)
    family()
    RoomSpecs = deps.RoomSpecsByGame and deps.RoomSpecsByGame[famGame] or hoennTilesets() and deps.RoomSpecs or nil
    if not (Interiors and RoomSpecs and World) then st.error = "no rooms for this game"; return st end
    local clock = love.timer and love.timer.getTime or os.clock
    st.t0 = clock()
    st.io = roomIo()
    for _, spec in ipairs(RoomSpecs) do
      local name = spec.interior.layout
      local L = roomLayout(name)
      if L and L.id and not st.byId[L.id] then st.byId[L.id] = name end
    end
    local okC, hit = false, false
    if not Scene.roomsBuildAfresh then okC, hit = pcall(readRoomsCache, st) end
    if okC and hit then
      st.cached, st.ready, st.done, st.all = true, true, true, true
      st.ms = math.floor((clock() - st.t0) * 1000 + 0.5)
      return st
    end
    st.pieces = {}
    st.reg = Interiors.registry()
    st.reusedPixels = st.reg.reusedPixels
    local function tick(label)
      local t = clock()
      -- (dev: Scene.roomsWatch = seconds; every longer stretch between two ticks, with their labels)
      if Scene.roomsWatch then
        if st.lastTick and t - st.lastTick > Scene.roomsWatch then
          st.gaps = st.gaps or {}
          st.gaps[#st.gaps + 1] = ("%.0f ms %s -> %s"):format((t - st.lastTick) * 1000, tostring(st.lastLabel),
            tostring(label))
        end
        st.lastTick, st.lastLabel = t, label
      end
      if st.budget and t - st.sliceStart > st.budget then
        coroutine.yield()
        st.lastTick = clock()
      end
    end
    st.co = coroutine.create(function()
      for _, spec in ipairs(RoomSpecs) do
        local ok, pieces, err = pcall(Interiors.room, spec, st.io, st.reg, tick)
        if ok then pieces = trustedPieces(spec, pieces) end
        if ok and pieces then
          for _, pc in ipairs(pieces) do
            pc.room = spec.name
            st.pieces[#st.pieces + 1] = pc
            pc.idx = #st.pieces
          end
        else
          st.errors[#st.errors + 1] = spec.name .. ": " .. tostring(ok and err or pieces)
        end
        tick("room " .. spec.name)
      end
      -- the known furniture in every indoor room nobody modelled (reuse_everywhere), in the
      -- layouts' order
      for _, id in ipairs(World.layoutIds and World.layoutIds() or {}) do
        local L = World.layout(id)
        if L and not L.outdoor and not st.byId[id] and not st.everywhere[id] then
          st.everywhere[id] = true
          local A = st.io.layout("#" .. id)
          if A then pcall(Interiors.placeReused, st.reg, st.io, A, nil, nil, tick) end
          tick("everywhere " .. id)
        end
      end
      st.all = true
      st.ready = true
      st.ms = math.floor((clock() - st.t0) * 1000 + 0.5)
      coroutine.yield()
      -- and kept: the next game's battles read it back
      local okW, err = pcall(writeRoomsCache, st, tick)
      if not okW then st.errors[#st.errors + 1] = "cache: " .. tostring(err) end
    end)
    return st
  end
  local function roomStep(budget, untilReady)
    local st = roomJob()
    local clock = love.timer and love.timer.getTime or os.clock
    while st.co do
      if untilReady and st.ready then break end
      st.budget, st.sliceStart = budget, clock()
      local ok, err = coroutine.resume(st.co)
      if not ok then
        st.error, st.co = tostring(err), nil
      elseif coroutine.status(st.co) == "dead" then
        st.co, st.done = nil, true
        Scene._releaseRooms(st)
      end
      if budget then break end
    end
    return st
  end
  --- The rooms just built and kept on disk, let go of: every room's pieces and the tilesets read
  --- for them were some 350 MB held the rest of the session (FireRed), each of the engine's full
  --- collections (Game3.stepGC) 150-290 ms over them. The next battle indoors reads them back off
  --- the cache, as every later session does. Once a session: a cache that does not read back is
  --- built again, and that one stays. Returns whether it let go.
  function Scene._releaseRooms(st)
    local c = Scene.cacheModels and not Scene.keepNone and Scene.modelCache
    if Scene._roomsReleased or Scene.roomsBuildAfresh or st.cached or not st.done or #st.errors > 0
        or not (c and c.exists and c.exists("rooms.index")) then return false end
    Scene._roomsReleased = true
    if roomRun == st then roomRun = nil end
    if World and World.releaseArt then World.releaseArt() end
    -- (LuaJIT's compiled traces keep the tables they were compiled over: dropped with them)
    local J = rawget(_G, "jit")
    if J and J.flush then pcall(J.flush) end
    return true
  end
  -- (dev: the rooms' job, afresh with `fresh`, run a slice of `budget` seconds: its state)
  function Scene._roomsJob(budget, fresh, watch)
    if fresh then roomRun = nil end
    -- (fresh = "build": not read back from the cache)
    Scene.roomsBuildAfresh = fresh == "build" or (not fresh and Scene.roomsBuildAfresh) or nil
    if watch then Scene.roomsWatch = watch end
    return roomStep(budget)
  end
  --- The rooms read, now if they are not yet (the cache is written later, in the warm-up): the
  --- job's state, or nil and why.
  function Scene.rooms()
    local st = roomStep(nil, true)
    if st.ready then return st end
    return nil, st.error
  end

  -- a piece's model (its bare twin with `bare`), made once: off the cache, or built
  local function roomModel(st, pc, bare)
    local cache = bare and st.bares or st.models
    if cache[pc] ~= nil then return cache[pc] or nil end
    cache[pc] = false
    local tris, art, image, texW, texH
    if st.cached then
      local file = cachedRoom(st, pc.room)
      local e = file and file.dat[pc.idx]
      e = e and (bare and e.bare or e.main)
      if not e then return nil end
      texW, texH = e.w, e.h
      local bytes = file.rgba:sub(e.off + 1, e.off + texW * texH * 4)
      local okI, data = pcall(love.image.newImageData, texW, texH, "rgba8", bytes)
      if not okI then return nil end
      local okG, img = pcall(G.newImage, data)
      if not okG then return nil end
      img:setFilter("nearest", "nearest")
      image = img
      tris = {}
      local f = e.tris
      for i = 1, #f, 16 do
        tris[#tris + 1] = { { f[i], f[i + 1], f[i + 2], f[i + 3], f[i + 4] },
                            { f[i + 5], f[i + 6], f[i + 7], f[i + 8], f[i + 9] },
                            { f[i + 10], f[i + 11], f[i + 12], f[i + 13], f[i + 14] }, shade = f[i + 15] }
      end
      -- (its drawing, for the floor laid round it: drawn wherever a texel is)
      art = { w = texW, h = texH, c = {} }
      for k = 0, texW * texH - 1 do
        if bytes:byte(k * 4 + 4) > 0 then art.c[k] = true end
      end
    else
      local ok, built = pcall(Interiors.build, pc, bare)
      if not ok then
        hd.stats.sceneRoomError = pc.name .. ": " .. tostring(built)
        return nil
      end
      local tex = built.tex
      image = imageOf(tex.w, tex.h, function(data)
        local px = tex.px
        for y = 0, tex.h - 1 do
          for x = 0, tex.w - 1 do
            local o = (y * tex.w + x) * 4
            data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
          end
        end
      end)
      if not image then return nil end
      tris, art, texW, texH = built.tris, built.art, tex.w, tex.h
    end
    local md = { spec = { name = pc.name .. (bare and "_bare" or ""), owned = pc.owned }, piece = pc,
                 ref = { w = pc.rect[3], h = pc.rect[4], template = {} }, core = { { 0, 0 } }, tris = tris,
                 image = image, texW = texW, texH = texH, primaryOnly = true, art = art, room = true }
    cache[pc] = md
    return md
  end

  -- the rooms' pieces standing in the window's layouts (find_placements for a room's piece): at
  -- its own place in its own room (or one drawn cell for cell the same), where its room was found
  -- to repeat it, and in a room nobody modelled wherever its tiles are drawn again - each on its
  -- room's floor, or there on that room's commonest floor with the room's own paint laid over it
  -- the layouts a room spec models, by name (RoomSpecs' interiors)
  local modelledRooms
  local function roomModelled(name)
    if not modelledRooms then
      modelledRooms = {}
      for _, r in ipairs(RoomSpecs or {}) do
        local lay = type(r) == "table" and r.interior and r.interior.layout
        if lay then modelledRooms[lay] = true end
      end
    end
    return modelledRooms[name] == true
  end
  local function placeRooms(grid, found, where)
    hd.stats.sceneRooms, hd.stats.sceneRoomError = nil, nil
    if not (hoennTilesets() or deps.RoomSpecsByGame and deps.RoomSpecsByGame[famGame]) then return end
    local layouts, order = {}, {}
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.mid then
          local _, lx, ly, id = where(c.cx, c.cy)
          local L = id and World.layout(id)
          -- (a room: an indoor layout, or one a room spec models whatever its map's type - the
          -- Abandoned Ship's flooded rooms are MAP_TYPE_UNDERWATER, outdoors to voxel_cells)
          if L and L.id and (not L.outdoor or roomModelled(L.name)) then
            local e = layouts[L.id]
            if not e then e = { L = L, at = {} }; layouts[L.id] = e; order[#order + 1] = L.id end
            e.at[ly * 4096 + lx] = c
          end
        end
      end
    end
    if #order == 0 then return end
    local st, why = Scene.rooms()
    if not st then hd.stats.sceneRoomError = tostring(why); return end
    local placed = 0
    for _, lid in ipairs(order) do
      local e = layouts[lid]
      local name = st.byId[lid]
      local layoutA = st.io.layout(name or ("#" .. lid))
      if layoutA then
        -- (a layout drawn cell for cell as a modelled room stands that room's own pieces too)
        local sameAs
        if not name then
          for _, n2 in pairs(st.byId) do
            local other = st.io.layout(n2)
            if other and other.w == layoutA.w and other.h == layoutA.h then
              local same = true
              for k = 0, other.w * other.h - 1 do
                if other.blocks[k] % 1024 ~= layoutA.blocks[k] % 1024 then same = false; break end
              end
              if same then sameAs = n2; break end
            end
          end
        end
        -- (a map a script has swapped another layout into, its cells now that layout's: that room)
        if name and RoomSpecs.swaps then
          local function misses(A)
            local n = 0
            for k, c in pairs(e.at) do
              local lx, ly = k % 4096, math.floor(k / 4096)
              if lx < A.w and ly < A.h and c.mid ~= A.blocks[ly * A.w + lx] % 1024 then n = n + 1 end
            end
            return n
          end
          local here = misses(layoutA)
          for swapName, base in pairs(RoomSpecs.swaps) do
            if base == name and here > 0 then
              local S = st.io.layout(swapName)
              if S and S.w == layoutA.w and S.h == layoutA.h and misses(S) < here then
                name, layoutA, here = swapName, S, misses(S)
              end
            end
          end
        end
        local key = name or layoutA.id
        local own = name or sameAs
        if not name and not st.all and not st.everywhere[lid] then
          st.everywhere[lid] = true
          pcall(Interiors.placeReused, st.reg, st.io, layoutA, nil)
        end
        -- { piece, x, y, ground (nil: the room's commonest floor, its paint over every cell), bare }
        local list = {}
        for _, pc in ipairs(st.pieces) do
          if pc.placed then
            for _, p in ipairs(name and pc.placed or {}) do
              if p[1] == name then list[#list + 1] = { pc, p[2], p[3], p[4], false, pc.placed_patches } end
            end
          elseif own and pc.layout == own then
            list[#list + 1] = { pc, pc.rect[1], pc.rect[2], pc.ground[1], false }
          end
          for _, p in ipairs(pc.reused_at or {}) do
            if p[1] == key then list[#list + 1] = { pc, p[2], p[3], p[4], false } end
          end
          for _, p in ipairs(pc.bare_at or {}) do
            if p[1] == key then list[#list + 1] = { pc, p[2], p[3], nil, true } end
          end
        end
        -- (the room's commonest floor: its cells free of collision, the first most common)
        local commonFloor
        do
          local n, firstAt, best, bn = {}, {}, nil, nil
          for k = 0, layoutA.w * layoutA.h - 1 do
            local cell = layoutA.blocks[k]
            if math.floor(cell / 1024) % 4 == 0 then
              local m = cell % 1024
              if not n[m] then n[m] = 0; firstAt[#firstAt + 1] = m end
              n[m] = n[m] + 1
            end
          end
          for _, m in ipairs(firstAt) do
            if bn == nil or n[m] > bn then best, bn = m, n[m] end
          end
          commonFloor = best
        end
        local others = st.reusedPixels and st.reusedPixels[key] or {}
        local RW = layoutA.w * 16
        -- (a room read once for each state of its doors finds another room's piece once for each:
        -- the same model on the same spot stands once)
        local seen = {}
        for _, item in ipairs(list) do
          local pc, px, py, g, bare, patches = item[1], item[2], item[3], item[4], item[5], item[6]
          local w, h = pc.rect[3], pc.rect[4]
          local once = tostring(pc) .. (bare and "b" or "") .. ":" .. px .. ":" .. py
          local stands = not seen[once]
          seen[once] = true
          if stands and pc.when then
            local wc = e.at[(py + pc.when[2]) * 4096 + px + pc.when[1]]
            stands = wc ~= nil and wc.mid == pc.when[3]
          end
          local md = stands and roomModel(st, pc, bare) or nil
          local anchor = e.at[py * 4096 + px]
          if md and anchor then
            local pl = { model = md, cx = anchor.cx, cy = anchor.cy }
            -- (pieces of a room share cells - a Poke Ball on the counter: the first one's lays the
            -- floor; nothing else may stand there)
            local free = true
            for j = 0, h - 1 do
              for i = 0, w - 1 do
                local c = e.at[(py + j) * 4096 + px + i]
                if c and c.model and not c.model.model.room and (not pc.owned or pc.owned[i .. "," .. j]) then
                  free = false
                end
              end
            end
            if free then
              local patchAll = g == nil
              local floorMid = g or commonFloor
              local tops = Buildings.tops(md)
              for j = 0, h - 1 do
                for i = 0, w - 1 do
                  if not pc.owned or pc.owned[i .. "," .. j] then
                    local c = e.at[(py + j) * 4096 + px + i]
                    if c then
                      if not c.model then c.model = pl end
                      c.top = math.max(c.top or 0, tops[i .. "," .. j] or 0)
                    end
                  end
                end
              end
              local cellPatch = {}
              for _, p in ipairs(patches and patches[px .. "," .. py] or {}) do cellPatch[p[2] * 256 + p[1]] = p[3] end
              local art, own = md.art, bare and pc.own or nil
              pl.ground = imageOf(w * 16, h * 16, function(data)
                for j = 0, h - 1 do
                  for i = 0, w - 1 do
                    local base = floorMid and layoutA.cellImage(floorMid)
                    local patch = cellPatch[j * 256 + i]
                    local mapCell = patchAll and py + j < layoutA.h and px + i < layoutA.w
                      and layoutA.cellImage(layoutA.metatile(px + i, py + j)) or nil
                    for y = 0, 15 do
                      for x = 0, 15 do
                        local col = base and base[y * 16 + x]
                        if patch then col = patch[y * 16 + x] end
                        if mapCell then
                          local X, Y = i * 16 + x, j * 16 + y
                          local drawn
                          if own then drawn = own[Y * 4096 + X] else drawn = art.c[Y * art.w + X] ~= nil end
                          if not drawn and not others[((py + j) * 16 + y) * RW + (px + i) * 16 + x] then
                            col = mapCell[y * 16 + x]
                          end
                        end
                        if col then
                          data:setPixel(i * 16 + x, j * 16 + y, math.floor(col / 65536) / 255,
                            math.floor(col / 256) % 256 / 255, col % 256 / 255, 1)
                        end
                      end
                    end
                  end
                end
              end)
              found[#found + 1] = pl
              placed = placed + 1
            end
          end
        end
        hd.stats.sceneRooms = ("%s: %d pieces%s"):format(tostring(name or layoutA.id), placed,
          st.cached and ", from the cache" or "")
      end
    end
    if #st.errors > 0 then hd.stats.sceneRoomError = table.concat(st.errors, "; ") end
  end

  local function bridgeGround(md, src)
    local per = bridgeGrounds[src]
    if not per then per = {}; bridgeGrounds[src] = per end
    local img = per[md]
    if img ~= nil then return img or nil end
    img = imageOf(16, 16, function(data)
      for y = 0, 15 do
        for x = 0, 15 do
          local c = md.patch and md.patch[y * 16 + x]
          local r, g, b
          if c then
            r, g, b = math.floor(c / 65536) / 255, math.floor(c / 256) % 256 / 255, c % 256 / 255
          else
            r, g, b = src.under(md.groundMid, x, y)
            local r1, g1, b1, a1 = src.over(md.groundMid, x, y)
            if a1 and a1 > 0.5 then r, g, b = r1, g1, b1 end
          end
          if r then data:setPixel(x, y, r, g, b, 1) end
        end
      end
    end)
    per[md] = img or false
    return img
  end

  -- the bridges of the maps the window shows: every cell of one that has a block stands it
  local function placeBridges(grid, NativeTileset, found, where)
    hd.stats.sceneBridge, hd.stats.sceneBridgeError = nil, nil
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.mid and not c.model then
          local _, lx, ly, id = where(c.cx, c.cy)
          local L = id and World.layout(id)
          if L and L.name and Scene.hasBridge(L.name) then
            local st, why = Scene.bridge(L.name)
            if not st then
              hd.stats.sceneBridgeError = L.name .. ": " .. tostring(why)
            else
              hd.stats.sceneBridge = ("%s: %d models%s"):format(L.name, #st.models,
                st.cached and ", from the cache" or (st.ms and (", built in " .. st.ms .. " ms") or ""))
              local md = st.at[ly * 4096 + lx]
              local src = md and pixelSource(NativeTileset, c.pair)
              if md and src then
                local pl = { model = md, cx = c.cx, cy = c.cy, ground = bridgeGround(md, src) }
                c.model = pl
                c.top = md.tops["0,0"]
                found[#found + 1] = pl
              end
            end
          end
        end
      end
    end
  end

  -- a pair that draws metatile m (of the given primary): a fence's reference metatile, which the
  -- run's own pair may not hold
  local refPairs
  local function refSource(NativeTileset, pair, m)
    local own = pixelSource(NativeTileset, pair)
    if own and own.ts.midToSlot[m] then return own end
    local primary = Components.names(pair)
    if not refPairs then
      refPairs = {}
      local Runtime = req("src.core.game3.runtime")
      local game = Runtime and Runtime._game
      local seenP = {}
      for _, def in pairs(game and game.data and game.data.maps or {}) do
        local p = type(def) == "table" and rawget(def, "pair")
        if type(p) == "string" and not seenP[p] then seenP[p] = true; refPairs[#refPairs + 1] = p end
      end
      table.sort(refPairs)
    end
    for _, p in ipairs(refPairs) do
      if Components.names(p) == primary then
        local s = pixelSource(NativeTileset, p)
        if s and s.ts.midToSlot[m] then return s end
      end
    end
    return nil
  end

  -- a layout as Buildings.groundPlan reads it (the map a placement stands in): its cells off the
  -- cache, the metatiles it paints and those it paints beside themselves, its water, its cells'
  -- colours as pret draws them; nil without the World's data. Read once per layout.
  local groundMaps = setmetatable({}, { __mode = "k" })
  local rawWater, rawWaterGame
  local function waterBehaviours()
    local game = deps.Family and deps.Family.game() or "emerald"
    if rawWater and rawWaterGame == game then return rawWater end
    rawWater, rawWaterGame = {}, game
    local Constants = req("src.core.game3.constants")
    local ok, em = pcall(function() return Constants.of(game).metatile_behaviors.byName end)
    for _, n in ipairs(deps.Roles and deps.Roles.WATER_NAMES or {}) do
      local v = ok and em and em[n]
      if v then rawWater[v] = true end
    end
    return rawWater
  end
  local function groundMap(L)
    local G = groundMaps[L]
    if G ~= nil then return G or nil end
    groundMaps[L] = false
    local P = World and World.pretArt(L)
    if not (P and L.grid and L.w and L.h) then return nil end
    local grid, W, N = L.grid, L.w, L.w * L.h
    local blocks, painted, across, down = {}, {}, {}, {}
    for k = 0, N - 1 do
      local b = grid:byte(k * 2 + 1) + grid:byte(k * 2 + 2) * 256
      blocks[k] = b
      painted[b % 1024] = true
    end
    for k = 0, N - 1 do
      local m = blocks[k] % 1024
      if (k + 1) % W ~= 0 and k + 1 < N and blocks[k + 1] % 1024 == m then across[m] = true end
      if k + W < N and blocks[k + W] % 1024 == m then down[m] = true end
    end
    local seamless = {}
    for m in pairs(across) do
      if down[m] then seamless[m] = true end
    end
    local water = waterBehaviours()
    G = { id = L.name, w = W, h = L.h, painted = painted, seamless = seamless, P = P,
          block = function(x, y) return blocks[y * W + x] end,
          water = function(m) return water[P.behaviour(m)] == true end,
          rgb = function(m) return P.entries(m) and P.cellImage(m) or nil end }
    groundMaps[L] = G
    return G
  end
  -- the map a placement stands in, for Buildings.groundPlan: `cell` one of its cells in the grid,
  -- (i, j) that cell's place in the model's rectangle
  local function groundCtx(md, cell, i, j, where)
    if not (where and World and cell) or Scene.groundPlanOff then return nil end
    local _, lx, ly, id = where(cell.cx, cell.cy)
    local L = id and World.layout(id)
    local G = L and groundMap(L)
    if not G then return nil end
    -- (a spec ground that is water in the reference's own tilesets)
    local RL = md.spec.layout and World.layout(md.spec.layout) or L
    local RP = RL and World.pretArt(RL)
    local water, groundWater = waterBehaviours(), false
    for _, g in ipairs(RP and md.spec.ground or {}) do
      if water[RP.behaviour(g)] then groundWater = true end
    end
    return setmetatable({ px = lx - i, py = ly - j, groundWater = groundWater, odd = md.ref.template ~= nil,
                          refP = RP, tick = preSlice and function() slice("ground plan") end or nil },
                        { __index = G })
  end

  -- the runs of hedges, fences, curbs and railings in the grid, each its own model, added to
  -- `found` (their cells marked as a building's are)
  -- the map's pixels (X, Y) the buildings whose reference copy it holds keep (their owned cells, or
  -- with `keep` only those rectangles of them), by layout: { [Y * 65536 + X] = true }
  local keptOf = {}
  local function keptPixels(mapId)
    local L = World and World.layout(mapId)
    local name = L and L.name
    if not name then return nil end
    if keptOf[name] then return keptOf[name] end
    local out = {}
    for _, s in ipairs(Specs or {}) do
      if s.layout == name and s.rect then
        local x, y, w, h = s.rect[1], s.rect[2], s.rect[3], s.rect[4]
        for _, r in ipairs(s.keep or { { 0, 0, w * 16, h * 16 } }) do
          for v = r[2], r[4] - 1 do
            for u = r[1], r[3] - 1 do
              if Buildings.owns(s, math.floor(u / 16), math.floor(v / 16)) then
                out[(y * 16 + v) * 65536 + x * 16 + u] = true
              end
            end
          end
        end
      end
    end
    keptOf[name] = out
    return out
  end

  function placeComponents(grid, NativeTileset, found, where)
    -- (a spec's blocks aligned on the run's own map)
    local runs = Components.find(grid, nil, where and function(cx, cy)
      local _, lx, ly = where(cx, cy)
      return lx, ly
    end)
    slice("components: runs")
    local report = {}
    local mid = function(x, y) local c = grid.at(x, y); return c and c.mid end
    -- identical blocks (the same cells round them, the same seams): one model, placed at each
    local made = {}
    local function blockKey(run)
      local k = { run.spec.name, run.pair, run.w, run.h }
      for y = run.y0 - 1, run.y0 + run.h do
        for x = run.x0 - 1, run.x0 + run.w do k[#k + 1] = mid(x, y) or -1 end
      end
      for j = 0, run.h - 1 do
        for i = 0, run.w - 1 do k[#k + 1] = run.owned[i .. "," .. j] and 1 or 0 end
      end
      for _, c in ipairs(run.south or {}) do k[#k + 1] = "s" .. c[1] .. "," .. c[2] end
      for _, c in ipairs(run.north or {}) do k[#k + 1] = "n" .. c[1] .. "," .. c[2] end
      for j = 0, run.h - 1 do
        k[#k + 1] = ((run.east or {})[j] and "e" or "") .. ((run.west or {})[j] and "w" or "")
      end
      if run.kept then k[#k + 1] = "kept@" .. run.x0 .. "," .. run.y0 end
      return table.concat(k, ":")
    end
    for _, run in ipairs(runs) do
      local src = pixelSource(NativeTileset, run.pair)
      -- (its art off its map's two layers as pret composes them, as the buildings' is: a COVERED
      -- metatile's lower layer whole)
      local c1 = run.cells[1]
      local mapId, mx, my
      if c1 and where then
        local _, lx, ly, id = where(c1.cx, c1.cy)
        mapId, mx, my = id, lx and c1.cx - lx, ly and c1.cy - ly
      end
      -- (the map's pixels its own buildings keep, gen_voxel_buildings.kept_by_others: a fence
      -- through the Game Corner's corner leaves its wall to it; grid pixels in)
      if run.spec.posts and mapId and mx then
        local kept = keptPixels(mapId)
        local function at(gx, gy) return kept[(gy - my * 16) * 65536 + (gx - mx * 16)] == true end
        -- (only a block some of whose pixels another model keeps: built where it stands)
        for v = 0, (run.h + 2) * 16 - 1 do
          for u = 0, run.w * 16 - 1 do
            if kept and not run.kept and at(run.x0 * 16 + u, (run.y0 - 1) * 16 + v) then run.kept = at end
          end
        end
      end
      local artSrc = src and mapId and layerSource(mapId, src) or src
      local key = blockKey(run)
      local md = made[key]
      if md == nil then
        md = false
        local okB, built = pcall(function()
          -- (a fence's reference post read the same way: its colours are matched to the art's)
          return artSrc and Components.build(run, artSrc, mid, function(m)
            local rs = refSource(NativeTileset, run.pair, m)
            return rs and mapId and layerSource(mapId, rs) or rs
          end)
        end)
        if not okB then
          hd.stats.sceneBuildingError = run.spec.name .. ": " .. tostring(built)
          built = nil
        end
        if built then
          local okM, mesh = pcall(Kernel.build, built.parts)
          if not okM then hd.stats.sceneBuildingError = run.spec.name .. ": " .. tostring(mesh) end
          report[#report + 1] = run.spec.name .. ":" .. (okM and #mesh.tris or -1)
          if okM and #mesh.tris > 0 then
            local art = built.art
            md = { spec = { name = run.spec.name, owned = run.owned, ground = run.spec.ground,
                            patch_own = run.spec.patch_own, ground_fixed = run.spec.ground_fixed,
                            relief_upper = run.spec.upper, component = true },
                   ref = { w = run.w, h = run.h, pair = run.pair }, art = art, texW = art.w, texH = art.h,
                   tris = mesh.tris, component = run.spec }
            md.image = imageOf(art.w, art.h, function(data)
              local px = art.px
              for y = 0, art.h - 1 do
                for x = 0, art.w - 1 do
                  local o = (y * art.w + x) * 4
                  data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
                end
              end
            end)
          end
        else
          report[#report + 1] = run.spec.name .. ":none"
        end
        made[key] = md
      end
      if md then
        local art = md.art
        local pl = { model = md, cx = run.x0, cy = run.y0 }
        -- its ground as Emerald 3DS lays it (Buildings.groundPlan); without the World's data,
        -- the ground metatile under the model and the map's own drawing round it
        local gctx = c1 and groundCtx(md, c1, c1.cx - run.x0, c1.cy - run.y0, where)
        local plan = gctx and Buildings.groundPlan(md, gctx)
        pl.plan = plan
        local g
        if plan then g = plan.ground
        else g = Buildings.groundOf(grid, pl, function(m) return src.ts.midToSlot[m] ~= nil end) end
        -- (a cell a building stands on stays the building's: the first placement keeps it,
        -- voxel_building.c CellGridOf)
        for _, c in ipairs(run.cells) do
          if not c.model then
            c.model = pl
            c.top = Buildings.tops(md)[(c.cx - run.x0) .. "," .. (c.cy - run.y0)] or 0
          end
        end
        pl.ground = imageOf(run.w * 16, run.h * 16, function(data)
          for _, c in ipairs(run.cells) do
            slice("components: ground")
            local i, j = c.cx - run.x0, c.cy - run.y0
            local k = j * run.w + i
            local whole = plan and plan.chosen[k]
            local patched = plan and plan.patched[k]
            for y = 0, 15 do
              for x = 0, 15 do
                local X, Y = i * 16 + x, j * 16 + y
                local covered = art.px[(Y * art.w + X) * 4 + 4] >= 0.5
                local r, gg, b
                if plan then
                  -- (the ground metatile, the map's paint over it where the model draws nothing
                  -- in a patched cell, or a ground of the spec's choosing whole)
                  local m = whole or (patched and not covered and c.mid) or g
                  if m then
                    r, gg, b = src.under(m, x, y)
                    local r1, g1, b1, a1 = src.over(m, x, y)
                    if a1 and a1 > 0.5 then r, gg, b = r1, g1, b1 end
                  end
                elseif covered and not run.spec.upper and g then
                  r, gg, b = src.under(g, x, y)
                  local r1, g1, b1, a1 = src.over(g, x, y)
                  if a1 and a1 > 0.5 then r, gg, b = r1, g1, b1 end
                else
                  r, gg, b = src.under(c.mid, x, y)
                  local r1, g1, b1, a1 = src.over(c.mid, x, y)
                  if not covered and a1 and a1 > 0.5 then r, gg, b = r1, g1, b1 end
                end
                if r then data:setPixel(X, Y, r, gg, b, 1) end
              end
            end
          end
        end)
        found[#found + 1] = pl
      end
      slice("components: " .. run.spec.name)
    end
    hd.stats.sceneRuns = #runs .. " " .. table.concat(report, " ")
  end

  -- (a town's own metatile drawing the pixels the model owns in that cell stands for it: all but
  -- an eighth of them, the bits of ground drawn round a corner - Rustboro's paving where the
  -- reference town has grass)
  local mf = math.floor
  local key5 = function(r, g, b) return mf(r * 31 + 0.5) * 1024 + mf(g * 31 + 0.5) * 32 + mf(b * 31 + 0.5) end
  -- (and a signpost's drawing - a sign's cell, or the cell north of it its head tops - is asked
  -- its lower layer alone, as Emerald 3DS's same_building_pixels asks it: the sign stands in
  -- front of the building with a height of its own. Lavaridge's gym sign tops the gym's corner.
  -- The exact lower layer comes off the atlas blobs, src/scene/world.lua: the engine's lower
  -- atlas has a COVERED metatile's upper layer drawn over it)
  -- does the cell's metatile draw every pixel the model owns in its cell (i, j)? Its drawing as
  -- pret composes it (layerSource: the upper layer where it draws, the lower under it); of a
  -- metatile its layout draws a signpost with (World.signMetatiles) the lower layer alone, the
  -- signpost standing for its upper (gen_voxel_buildings.same_building_pixels). The model's
  -- texture as it is built (Buildings.cellPixels). layoutOf(cell) -> the cell's layout.
  local function alikeOf(NativeTileset, layoutOf)
    return function(md, cell, i, j)
      local src0 = pixelSource(NativeTileset, cell.pair)
      local src = src0 and layoutOf and layerSource(layoutOf(cell), src0) or src0
      if not src or src.under(cell.mid, 0, 0) == nil then return false end
      local px = Buildings.cellPixels(md, i, j)
      local L = World and layoutOf and World.layout(layoutOf(cell))
      local lowerOnly = L and World.signMetatiles(L)[cell.mid] == true
      local owned = 0
      for y = 0, 15 do
        for x = 0, 15 do
          local o = (y * 16 + x) * 4
          if px[o + 4] >= 0.5 then
            owned = owned + 1
            local r, g, b, a
            if not lowerOnly then r, g, b, a = src.over(cell.mid, x, y) end
            if not (a and a > 0.5) then r, g, b = src.under(cell.mid, x, y) end
            if not r or key5(r, g, b) ~= key5(px[o + 1], px[o + 2], px[o + 3]) then return false end
          end
        end
      end
      return owned > 0
    end
  end
  -- the metatiles a map's layout draws, once a layout
  local layoutMidsOf = setmetatable({}, { __mode = "k" })
  local function layoutMids(id)
    local L = World and World.layout(id)
    if not (L and L.grid) then return {} end
    local hit = layoutMidsOf[L]
    if hit then return hit end
    hit = {}
    local g = L.grid
    for k = 1, #g - 1, 2 do hit[(g:byte(k) + g:byte(k + 1) * 256) % 1024] = true end
    layoutMidsOf[L] = hit
    return hit
  end
  -- the buildings standing in the grid: placements, their cells marked (cell.model)
  -- `stageOnly` (a battle drawn in another mod's world): only what may stand in the window is
  -- readied, see below
  -- (dev: Scene.wideStage - a stage-only build readies every spec the maps draw, as ours does;
  -- tests/drivers/stage_narrow.lua compares the two)
  -- (dev: false to read every building that may stand in a battle's window, placeBuildings)
  Scene.TRIM_CANDIDATES = true
  -- (each building's anchor, as placeBuildings' anchorFits finds it: { pair, a } by spec, and
  -- its drawing of that cell - one cell's, a few tens of KB: kept, the look-alikes ask it again
  -- in every window)
  Scene._anchors = setmetatable({}, { __mode = "k" })
  Scene._anchorArt = setmetatable({}, { __mode = "k" })
  local function placeBuildings(grid, NativeTileset, where, stageOnly)
    if not (Buildings and Kernel and Specs) then return {} end
    local ctx = layoutCtx()
    local mids, seenMaps, pairSeen, primaries = {}, {}, {}, {}
    -- (the metatiles of the window's own cells)
    local here = {}
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.mid then mids[c.mid] = true; here[c.mid] = true end
        if c.pair and not pairSeen[c.pair] then
          pairSeen[c.pair] = true
          primaries[Buildings.primaryOf(c.pair)] = true
        end
        local id = where and select(4, where(c.cx, c.cy))
        if id and not seenMaps[id] then
          seenMaps[id] = true
          for m in pairs(layoutMids(id)) do mids[m] = true end
        end
      end
    end
    -- only the specs that may stand in the window are read at all: one of whose cells the maps in
    -- the window draw, or that a copy drawn in other tiles may stand for (Buildings.find's
    -- look-alike anchor: no `owned` cells, the window's primary tileset, and its secondary too
    -- unless it stands `anywhere` or its core is drawn in the primary's tiles alone - the battle
    -- tent in Fallarbor's own tiles)
    -- A spec the maps draw is readied only when its match rows' owned cells - its core's, before
    -- its drawing tells which of them it draws in (Buildings.core without art) - draw a metatile
    -- in the window itself: a building stands only with every core cell in the window, matching
    -- (Buildings.find), so the rest stand nowhere here. The look-alikes below are as ever. Those
    -- left out are passed to Buildings.find as `also`, so that their own copies keep look-alikes
    -- off as before: what stands is what stands without them. (Each read from the cache is
    -- 16-24 ms and 4-9 MB of garbage with the JIT off; a first battle on Route 101 read a dozen
    -- that stand nowhere near it, in the transition's wipe. Scene.TRIM_CANDIDATES = false (dev):
    -- every candidate read, as stage-only builds alone trimmed before)
    local trim = stageOnly or Scene.TRIM_CANDIDATES
    local models, also = {}, trim and {} or nil
    -- (whether a spec's anchor matches a cell of the window: as Buildings.find's anchors match -
    -- the same metatile, or, for a spec with no `owned` cells, a look-alike in a pair with a
    -- secondary tileset - in the spec's primary tileset. Specs drawing their own texture
    -- (parts_art) are not looked at: their look-alikes are matched against that texture)
    local alike = alikeOf(NativeTileset, where and function(c) return select(4, where(c.cx, c.cy)) end)
    -- (the window's cells, once: the metatiles each primary tileset draws there, and one cell of
    -- each pair, metatile and layout a look-alike may be - a pair with a secondary tileset)
    local drawnIn, looks, lookKey
    local function windowCells()
      drawnIn, looks, lookKey = {}, {}, {}
      local seenLook = {}
      for j = 0, grid.h - 1 do
        local row = grid.rows[j]
        for i = 0, grid.w - 1 do
          local o = row[i]
          if o.mid and o.pair then
            local primary = Buildings.primaryOf(o.pair)
            local d = drawnIn[primary]
            if not d then d = {}; drawnIn[primary] = d end
            d[o.mid] = true
            if Buildings.hasSecondary(o.pair) then
              local layout = where and select(4, where(o.cx, o.cy)) or false
              local byPair = seenLook[o.pair]
              if not byPair then byPair = {}; seenLook[o.pair] = byPair end
              local byMid = byPair[o.mid]
              if not byMid then byMid = {}; byPair[o.mid] = byMid end
              if not byMid[layout] then
                byMid[layout] = true
                local l = looks[primary]
                if not l then l = {}; looks[primary] = l end
                l[#l + 1] = o
                lookKey[o] = o.pair .. ":" .. o.mid .. ":" .. tostring(layout)
              end
            end
          end
        end
      end
    end
    local function anchorFits(spec, ref)
      if spec.parts_art then return true end
      local K0 = Scene._anchors[spec]
      local src, lsrc
      if not (K0 and K0.pair == ref.pair) then
        -- (the first time: its drawing off pret's art where the game's maps have it - the
        -- engine's tiles of another town are megabytes read in - else off those tiles, a pause
        -- after)
        lsrc = layerSource(spec.layout, nil)
        if not lsrc then
          src = pixelSource(NativeTileset, ref.pair)
          if not src then return true end
          slice("tiles " .. spec.name)
          lsrc = layerSource(spec.layout, src)
        end
      end
      if not drawnIn then windowCells() end
      -- (its anchor - the first core cell its drawing has pixels in - is the building's and the
      -- tiles' alone: worked out once a session, a cell a pause, Scene._anchors, its art in
      -- Scene._anchorArt)
      local K = K0
      if not (K and K.pair == ref.pair) then
        local cells = Buildings.core(spec, ref)
        local a, art = cells[1], nil
        for _, c in ipairs(cells) do
          local ca = Buildings.cellsArt(spec, ref, lsrc, { c })
          slice("anchor " .. spec.name)
          local drawn = false
          for y = 0, 15 do
            for x = 0, 15 do
              if ca.px[((c[2] * 16 + y) * ca.w + c[1] * 16 + x) * 4 + 4] >= 0.5 then drawn = true; break end
            end
            if drawn then break end
          end
          if drawn then a, art = c, ca; break end
        end
        K = { pair = ref.pair, a = a, alike = {} }
        Scene._anchors[spec] = K
        Scene._anchorArt[spec] = art
      end
      local a, art = K.a, Scene._anchorArt[spec]
      if not a then return true end
      local want = ref.template[a[2] * ref.w + a[1] + 1]
      local primary = Buildings.primaryOf(ref.pair)
      local d = drawnIn[primary]
      if d and d[want] then return true end
      if spec.owned then return false end
      local md
      for _, o in ipairs(looks[primary] or {}) do
        if o.mid ~= want then
          -- (the answer kept, by the cell's pair, metatile and layout: the building's anchor
          -- against that drawing, the same in every window)
          local lk = lookKey[o]
          local got = K.alike[lk]
          if got == nil then
            slice("alike " .. spec.name)
            if not md then
              if not art then
                src = src or pixelSource(NativeTileset, ref.pair)
                if not src then return true end
                art = Buildings.cellsArt(spec, ref, lsrc or layerSource(spec.layout, src), { a })
                Scene._anchorArt[spec] = art
              end
              md = { spec = spec, ref = ref, texPx = art }
            end
            got = alike(md, o, a[1], a[2]) == true
            K.alike[lk] = got
          end
          if got then return true end
        end
      end
      return false
    end
    slice("window")
    for _, spec in ipairs(Specs) do
      -- (the first time a session, its map's drawing read: a pause after)
      local first = spec._ref == nil
      local ref = Buildings.reference(spec, ctx)
      if first then slice("reference " .. spec.name) end
      local seen = false
      if ref then
        for _, m in ipairs(ref.template) do
          if mids[m] then
            seen = true
            if trim then
              seen = false
              for _, c in ipairs(Buildings.core(spec, ref)) do
                if here[ref.template[c[2] * ref.w + c[1] + 1]] then seen = true; break end
              end
              if not seen then also[#also + 1] = spec end
            end
            break
          end
        end
        if not seen and not spec.owned and primaries[Buildings.primaryOf(ref.pair)] then
          seen = spec.anywhere or pairSeen[ref.pair]
          if not seen then
            seen = true
            for _, c in ipairs(Buildings.core(spec, ref)) do
              if ref.template[c[2] * ref.w + c[1] + 1] >= numPrimary() then seen = false; break end
            end
          end
        end
      end
      -- (stage-only, a spec not yet readied whose anchor - its core's first cell, read off its
      -- drawing's cells alone - matches no cell of the window, by metatile or as a look-alike,
      -- stands nowhere in it: Buildings.find tries a building only where its anchor matches)
      if seen and trim and (spec._model == nil or Scene._trimAll) and not anchorFits(spec, ref) then
        seen = false
        also[#also + 1] = spec
      end
      if seen then
        local md = ready(spec, NativeTileset, ctx)
        if md then models[#models + 1] = md end
      end
      -- (a pause after every spec, readied or not: a build ahead while the player walks takes
      -- a couple of milliseconds a frame)
      slice(spec.name)
    end
    local layoutOf = where and function(c) return select(4, where(c.cx, c.cy)) end
    local found = Buildings.find(grid, models, alikeOf(NativeTileset, layoutOf), where and function(cx, cy)
      local _, lx, ly, id = where(cx, cy)
      local L = id and World and World.layout(id)
      return lx, ly, L and L.name or nil
    end, also, preSlice and function() slice("find") end)
    -- (dev: what stands, for the trim's check, tests/drivers/stage_table.lua)
    if Scene.recordFound then Scene.lastFound = found end
    slice("find")
    -- the kits' blocks (Rustboro's), each modelled from its own drawing where it stands
    local secondaryOf = function(pair)
      if not Components then return nil end
      local _, sec = Components.names(pair)
      return sec
    end
    for _, k in ipairs(Components and Buildings.kits(grid, Specs.kits, secondaryOf) or {}) do
      local spec = k.spec
      local w, h = spec.rect[3], spec.rect[4]
      local anchor = grid.at(k.cx, k.cy)
      local src = anchor and pixelSource(NativeTileset, anchor.pair)
      local okM, mesh = pcall(Kernel.build, spec.parts())
      if src and okM then
        local t = {}
        for j = 0, h - 1 do
          for i = 0, w - 1 do
            local c = grid.at(k.cx + i, k.cy + j)
            t[j * w + i + 1] = c and c.mid or -1
          end
        end
        local ref = { template = t, pair = anchor.pair, w = w, h = h }
        local art = Buildings.art(spec, ref, src)
        local md = { spec = spec, ref = ref, art = art, core = { { 0, 0 } }, tris = mesh.tris }
        md.image = imageOf(art.w, art.h, function(data)
          local px = art.px
          for y = 0, art.h - 1 do
            for x = 0, art.w - 1 do
              local o = (y * art.w + x) * 4
              data:setPixel(x, y, px[o + 1], px[o + 2], px[o + 3], px[o + 4])
            end
          end
        end)
        found[#found + 1] = { model = md, cx = k.cx, cy = k.cy }
      end
    end
    -- (a cell two placements hold is the first's: voxel_building.c CellGridOf)
    for _, pl in ipairs(found) do
      local md = pl.model
      local w, h = md.ref.w, md.ref.h
      for j = 0, h - 1 do
        for i = 0, w - 1 do
          if not md.spec.owned or md.spec.owned[i .. "," .. j] then
            local c = grid.at(pl.cx + i, pl.cy + j)
            if c and not c.model then
              c.model = pl
              c.top = Buildings.tops(md)[i .. "," .. j] or 0
            end
          end
        end
      end
      -- the ground under it, as Emerald 3DS lays it (Buildings.groundPlan): the placement's
      -- ground metatile, the map's own paint over it where the model draws nothing in a patched
      -- cell, a ground of the spec's choosing whole in its cells. Without the World's data: the
      -- commonest spec ground round it, the map's paint in every cell it paints otherwise than
      -- the template.
      local a = md.core[1]
      local anchor = grid.at(pl.cx + a[1], pl.cy + a[2])
      local src = anchor and pixelSource(NativeTileset, anchor.pair)
      if src then
        local gctx = groundCtx(md, anchor, a[1], a[2], where)
        local plan = gctx and Buildings.groundPlan(md, gctx)
        slice("ground plan " .. tostring(md.spec.name))
        local g
        if plan then g = plan.ground
        else g = Buildings.groundOf(grid, pl, function(m) return src.ts.midToSlot[m] ~= nil end) end
        if plan then pl.groundMid, pl.plan = g, plan end
        -- (a relief_bare model's bare cells: the relief goes on there (cell.bareQ), drawn less the
        -- quarters its upper layer draws the model on; one it draws nothing on is the map's own cell,
        -- whole, at its own height - gen_voxel_buildings.export's 255 there: claimed, the model's
        -- ground was laid there, grass squares on the sea behind the Space Center)
        local bareOf = {}
        for k, q in pairs(plan and plan.bare or {}) do
          local c = grid.at(pl.cx + k % w, pl.cy + math.floor(k / w))
          if c and c.model == pl and c.mid then
            c.bareQ = q
            bareOf[k] = lessQuarters(NativeTileset, c.pair, c.mid, q)
          end
        end
        pl.ground = imageOf(w * 16, h * 16, function(data)
          for j = 0, h - 1 do
            slice("ground " .. tostring(md.spec.name))
            for i = 0, w - 1 do
              local c = grid.at(pl.cx + i, pl.cy + j)
              local own = c and c.model == pl
              local k = j * w + i
              local whole = plan and plan.chosen[k]
              local patched
              if plan then patched = plan.patched[k]
              else patched = own and c.mid ~= md.ref.template[k + 1] end
              local bareAt = own and bareOf[k]
              for y = 0, 15 do
                for x = 0, 15 do
                  local X, Y = i * 16 + x, j * 16 + y
                  local m = whole or g
                  -- (a cell past the window's edge has no grid cell: nothing of it is drawn here)
                  if not whole and patched and c and not Buildings.drawn(md, X, Y) then m = c.mid end
                  if bareAt then
                    local r, gg, b = bareAt(x, y)
                    if r then data:setPixel(X, Y, r, gg, b, 1) end
                  elseif own and m then
                    local r, gg, b = src.under(m, x, y)
                    local r1, g1, b1, a1 = src.over(m, x, y)
                    if a1 and a1 > 0.5 then r, gg, b = r1, g1, b1 end
                    if r then data:setPixel(X, Y, r, gg, b, 1) end
                  end
                end
              end
            end
          end
        end)
      end
      slice("ground " .. tostring(md.spec.name))
    end
    -- the rooms' walls and furniture (src/scene/models/interiors.lua)
    if Interiors and World and where then
      local okR, err = pcall(placeRooms, grid, found, where)
      if not okR then hd.stats.sceneRoomError = tostring(err) end
    end
    slice("rooms")
    -- the objects drawn as a block of upper-layer subtiles wherever they land (sea rocks,
    -- boulders, sea stacks: src/scene/props.lua)
    if Props and World and where then
      local okP, err = pcall(placeProps, grid, NativeTileset, found, where)
      if not okP then hd.stats.sceneBuildingError = "props: " .. tostring(err) end
    end
    slice("props")
    -- the cable car's poles and cable (src/scene/models/cable.lua)
    if Cable and World and where and Components and hoennTilesets() then
      local okK, err = pcall(placeCable, grid, NativeTileset, found, where)
      if not okK then hd.stats.sceneBuildingError = "cable car: " .. tostring(err) end
    end
    -- Route 110's Cycling Road (src/scene/models/bridge.lua)
    if Bridge and World and where then
      local okB, err = pcall(placeBridges, grid, NativeTileset, found, where)
      if not okB then hd.stats.sceneBridgeError = tostring(err) end
    end
    slice("cable, bridges")
    -- the objects of no fixed shape (hedges, fences, curbs, railings), found by their runs
    if Components then
      local okC, extra = pcall(placeComponents, grid, NativeTileset, found, where)
      if not okC then hd.stats.sceneBuildingError = tostring(extra) end
    end
    return found
  end

  -- the metatiles signs are drawn with (Emerald 3DS's post_metatiles): every outdoor map's sign
  -- events that stand open on three sides (blocked, walkable west, east and south), read once a
  -- game; by the tileset that draws it and its id, with a pair it was found in
  local postIndex = setmetatable({}, { __mode = "k" })
  local function postKey(mid, pair)
    local primary, secondary = Signs.tilesets(pair)
    return tostring(mid < numPrimary() and primary or secondary) .. ":" .. mid
  end
  local function signPosts(env)
    local Runtime, Map, Dataset = req("src.core.game3.runtime"), req("src.core.game3.map"), req("src.core.game3.dataset")
    local game = Runtime and Runtime._game
    local maps = game and game.data and game.data.maps
    if type(maps) ~= "table" or not (Map and Dataset and Dataset.isOutdoorMapType) then return nil end
    local hit = postIndex[maps]
    if hit then return hit end
    local Space = package.loaded["src.core.game3.scripting.space"]
    local found = {}
    for id, d in pairs(maps) do
      local evs = type(d) == "table" and d.bgEvents
      if type(d) == "table" and type(evs) ~= "table" then
        local b = Space and Space.bundle and Space.bundle.events and Space.bundle.events[id]
        evs = b and b.bgEvents
      end
      if type(evs) == "table" and Dataset.isOutdoorMapType(d.mapType) then
        local L
        for _, ev in ipairs(evs) do
          local x, y = tonumber(ev.x), tonumber(ev.y)
          if ev.type == "sign" and x and y then
            if L == nil then
              local ok, l = pcall(Map.ensureMidLayout, game, id, d)
              L = ok and l or false
            end
            if not L then break end
            local w, h = L.trueWidth or L.width or 0, L.trueHeight or L.height or 0
            local function blocked(cx, cy)
              if cx < 0 or cy < 0 or cx >= w or cy >= h then return false end
              return env.isWall(L:collAt(cx, cy)) == true
            end
            if x < w and y < h and blocked(x, y) and not blocked(x - 1, y) and not blocked(x + 1, y)
                and not blocked(x, y + 1) then
              local mid, pair = L:midAt(x, y), L.pair or d.pair
              if mid and pair then found[postKey(mid, pair)] = { mid, pair } end
            end
          end
        end
        slice("signs: posts of a map")
      end
    end
    postIndex[maps] = found
    return found
  end

  -- the relief (src/scene/relief.lua): heights read off the drawing, by layout id. For now only a
  -- relief.bin a dev driver hands over (Emerald 3DS's own, read locally to check the renderer
  -- against; never shipped); the port of its solver comes next
  local reliefData
  function Scene.setReliefBytes(bytes, M)
    -- (M: the bytes decoded already, Relief.decode's model)
    if M and Relief then reliefData = Relief.view(M)
    else reliefData = bytes and Relief and Relief.parse(bytes) or nil end
    return reliefData ~= nil
  end
  function Scene.reliefData() return reliefData end

  -- the models warmed ahead of a battle: on entering a map, the specs one of whose cells its
  -- layout draws are readied one a frame (Scene.warmStep from the frame hook), so the first
  -- battle there does not build them all at once
  local warmQueue, warmed = {}, setmetatable({}, { __mode = "k" })
  function Scene.warm(mapId)
    useFamily()
    local Map, NativeTileset = req("src.core.game3.map"), req("src.core.game3.tileset_native")
    local Runtime = req("src.core.game3.runtime")
    local game = Runtime and Runtime._game
    if not (Buildings and Specs and Map and NativeTileset and game and mapId) then return 0 end
    local okL, L = pcall(Map.ensureMidLayout, game, mapId)
    if not (okL and L) then return 0 end
    local mids = {}
    for y = 0, (L.trueHeight or L.height or 0) - 1 do
      for x = 0, (L.trueWidth or L.width or 0) - 1 do mids[L:midAt(x, y)] = true end
    end
    local ctx = layoutCtx()
    local n = 0
    -- (the trees' art, read once a game - first, so a battle's world built through its
    -- transition, Scene.preStep, finds it ready; Kanto's off the map's own tiles, where they are
    -- the General tileset's)
    if Trees then
      local Lw = World and World.layout(mapId)
      local pair = Lw and Lw.pair
      if not Trees.kanto or (pair and select(2, Trees.tilesets(pair))) then
        table.insert(warmQueue, 1, function()
          treesArt(NativeTileset, Trees.kanto and { w = 1, h = 1, rows = { [0] = { [0] = { pair = pair } } } } or nil)
        end)
      end
    end
    -- (and the game's sign posts and this map's roles, read once a game: src/scene/world.lua)
    if World then
      warmQueue[#warmQueue + 1] = function()
        World.posts()
        local L = World.layout(mapId)
        if L then World.roles(L) end
      end
      -- (a bridge of this map or a neighbour's: read a slice a frame)
      local L = World.layout(mapId)
      local near = { L }
      for _, nb in ipairs(L and World.neighbours(L) or {}) do near[#near + 1] = nb[1] end
      for _, B in ipairs(near) do
        if B and B.name and Scene.hasBridge(B.name) and not (bridges[B.name] and bridges[B.name].done) then
          warmQueue[#warmQueue + 1] = { bridge = B.name }
          n = n + 1
        end
      end
      -- (indoors: the rooms, a slice a frame)
      if L and (not L.outdoor or roomModelled(L.name)) and Interiors and not (roomRun and roomRun.done) then
        warmQueue[#warmQueue + 1] = { rooms = true }
        n = n + 1
      end
    end
    for _, spec in ipairs(Specs) do
      if spec._model == nil and not warmed[spec] then
        local ref = Buildings.reference(spec, ctx)
        for _, m in ipairs(ref and ref.template or {}) do
          if mids[m] then
            warmed[spec] = true
            warmQueue[#warmQueue + 1] = spec
            n = n + 1
            break
          end
        end
      end
    end
    return n
  end
  --- The cells the building models own in a layout (LAYOUT_X), as the relief solver asks them
  --- (Emerald 3DS reads them off its buildings.bin): { [(y + 4096) * 16384 + (x + 4096)] = true },
  --- or nil. Every spec is readied first; tick (optional) is called after each (the relief's build
  --- runs sliced in a coroutine).
  local modelCellsOf = {}
  -- the building models standing in a whole layout (Buildings.find over its own grid), or nil
  local function layoutFind(name, tick)
    local NativeTileset = req("src.core.game3.tileset_native")
    local L = World and World.layout(name)
    if not (L and L.grid and L.pair and Buildings and Specs and NativeTileset) then return nil end
    local ctx = layoutCtx()
    local models = {}
    for _, spec in ipairs(Specs) do
      local md = ready(spec, NativeTileset, ctx)
      if md then models[#models + 1] = md end
      if tick then tick() end
    end
    local rows = {}
    for y = 0, L.h - 1 do
      local row = {}
      for x = 0, L.w - 1 do
        local i = (y * L.w + x) * 2 + 1
        row[x] = { cx = x, cy = y, mid = (L.grid:byte(i) + L.grid:byte(i + 1) * 256) % 1024, pair = L.pair }
      end
      rows[y] = row
    end
    local grid = { x0 = 0, y0 = 0, w = L.w, h = L.h, rows = rows }
    function grid.at(x, y)
      local row = rows[y]
      return row and row[x] or nil
    end
    return Buildings.find(grid, models, alikeOf(NativeTileset, function() return name end), function(cx, cy)
      return cx, cy, L.name
    end), grid, NativeTileset
  end
  -- (dev) how many cells a placement's ground lays a patch in: a ground of the spec's choosing, or
  -- the map's paint where the model leaves some of the cell (the pak's patches)
  local function patchCount(md, plan)
    local n = 0
    for _ in pairs(plan.chosen) do n = n + 1 end
    for k in pairs(plan.patched) do
      local i, j = k % md.ref.w, math.floor(k / md.ref.w)
      if not plan.chosen[k] and Buildings.exposed(md, i, j) then n = n + 1 end
    end
    return n
  end
  --- (dev) The models standing in a layout: { { name, x, y, w, h, footprints, tops } }.
  --- With its ground: { ground (metatile), patches (cells laid with a patch: a ground of the spec's
  --- choosing, or the map's paint where the model leaves some of it) }.
  --- With `runs`, the runs of hedges, fences and curbs too (placeComponents over the whole layout,
  --- the buildings' cells left out as in the battle's window).
  function Scene._layoutModels(name, runs)
    local out = {}
    local where = function(cx, cy) return nil, cx, cy, name end
    local found, grid, NativeTileset = layoutFind(name)
    if runs == "all" and grid then
      -- (everything the battle's window stands, over the whole layout: placeBuildings)
      found = placeBuildings(grid, NativeTileset, function(cx, cy) return nil, cx, cy, name, 0, 0 end)
      for _, pl in ipairs(found) do
        local md = pl.model
        out[#out + 1] = { name = md.spec.name, x = pl.cx, y = pl.cy, w = md.ref.w, h = md.ref.h,
                          footprints = Buildings.footprints(md), tops = Buildings.tops(md), owned = md.spec.owned,
                          tris = md.tris, ground = pl.plan and pl.plan.ground, patches = pl.plan and patchCount(md, pl.plan),
                          plan = pl.plan }
      end
      return out
    end
    local function add(pl, plan)
      local md = pl.model
      out[#out + 1] = { name = md.spec.name, x = pl.cx, y = pl.cy, w = md.ref.w, h = md.ref.h,
                        footprints = Buildings.footprints(md), tops = Buildings.tops(md), owned = md.spec.owned,
                        tris = md.tris, ground = plan and plan.ground, patches = plan and patchCount(md, plan),
                        plan = plan }
    end
    for _, pl in ipairs(found or {}) do
      local md = pl.model
      local a = md.core[1]
      local cell = { cx = pl.cx + a[1], cy = pl.cy + a[2] }
      local gctx = groundCtx(md, cell, a[1], a[2], where)
      add(pl, gctx and Buildings.groundPlan(md, gctx))
    end
    if runs and grid and Components then
      for _, pl in ipairs(found) do
        for j = 0, pl.model.ref.h - 1 do
          for i = 0, pl.model.ref.w - 1 do
            local c = Buildings.owns(pl.model.spec, i, j) and grid.at(pl.cx + i, pl.cy + j)
            if c and not c.model then c.model = pl end
          end
        end
      end
      local list = {}
      placeComponents(grid, NativeTileset, list, where)
      for _, pl in ipairs(list) do add(pl, pl.plan) end
    end
    return out
  end
  -- (dev: tests/drivers/emerald_prints.lua) every layout's prints (src/scene/prints.lua), under
  -- each of its names: { [LAYOUT_X] = "WxH:..." }, and the rooms' layouts pret names apart by the
  -- names of the maps drawn with them: { [LAYOUT_POKEMON_CENTER_1F] = { "LAYOUT_..._1F", ... } }
  function Scene._layoutPrints()
    local Pr = deps.Prints
    if not (Pr and World and World.layoutIds) then return nil end
    local out = {}
    local function put(name, L)
      if out[name] or not (L and L.grid and L.w and L.h) then return end
      local grid, w = L.grid, L.w
      out[name] = Pr.chunks(L.w, L.h, function(x, y)
        local i = (y * w + x) * 2
        return grid:byte(i + 1) + grid:byte(i + 2) * 256
      end)
    end
    for _, id in ipairs(World.layoutIds()) do
      local L = World.layout(id)
      if L and L.name then put(L.name, L) end
    end
    for name, L in pairs(World.names and World.names() or {}) do put(name, L) end
    local aliases, namesOf = {}, {}
    for name, L in pairs(World.names and World.names() or {}) do
      namesOf[L] = namesOf[L] or {}
      table.insert(namesOf[L], name)
    end
    for name, num in pairs(deps.RoomSpecs and deps.RoomSpecs.ids or {}) do
      local L = World.layout(num)
      local list = L and namesOf[L]
      if list and not World.names()[name] then
        table.sort(list)
        aliases[name] = list
      end
    end
    return out, aliases
  end
  -- (dev: tests/drivers/flat_census.lua) the cells of a whole layout nothing stands: every model
  -- the scene places (buildings, rooms, props, bridges, components: placeBuildings) and the trees
  -- (a tree part, or a cell laid as other ground) taken off; of the rest, those that draw on their
  -- upper layer or block the player: { { x, y, mid, upper (opaque upper-layer pixels), blocked,
  -- raised (the relief lifts or slopes it) } }, and a tally: { cells (that draw on their upper
  -- layer or block), modelled, trees, raised (of those nothing models), relief (the layout has one) }
  function Scene._layoutCover(name)
    useFamily()
    local NativeTileset = req("src.core.game3.tileset_native")
    local L = World and World.layout(name)
    if not (L and L.grid and L.pair and NativeTileset) then return nil, "no layout " .. tostring(name) end
    local rows, coll = {}, {}
    for y = 0, L.h - 1 do
      local row = {}
      for x = 0, L.w - 1 do
        local i = (y * L.w + x) * 2 + 1
        local v = L.grid:byte(i) + L.grid:byte(i + 1) * 256
        row[x] = { cx = x, cy = y, mid = v % 1024, pair = L.pair }
        coll[y * L.w + x] = math.floor(v / 1024) % 4
      end
      rows[y] = row
    end
    local grid = { x0 = 0, y0 = 0, w = L.w, h = L.h, rows = rows }
    function grid.at(x, y)
      local row = rows[y]
      return row and row[x] or nil
    end
    local okB, err = pcall(placeBuildings, grid, NativeTileset, function(cx, cy) return nil, cx, cy, name, 0, 0 end)
    if not okB then return nil, tostring(err) end
    local src = pixelSource(NativeTileset, L.pair)
    local Tr = deps.Trees
    local sec = Tr and Tr.tilesets and Tr.tilesets(L.pair)
    local uppers = {}
    local out = {}
    local function upperOf(mid)
      local n = uppers[mid]
      if n == nil then
        n = 0
        for yy = 0, 15 do
          for xx = 0, 15 do
            local _, _, _, a = src.over(mid, xx, yy)
            if a and a > 0.5 then n = n + 1 end
          end
        end
        uppers[mid] = n
      end
      return n
    end
    -- (the layout's relief, when built: a cell it lifts off the ground or slopes stands)
    local R = reliefData
    local RL = R and R.layouts and L.id and R.layouts[L.id]
    if RL and (RL.w ~= L.w or RL.h ~= L.h) then RL = nil end
    local tally = { cells = 0, modelled = 0, trees = 0, raised = 0, relief = RL ~= nil }
    for y = 0, L.h - 1 do
      for x = 0, L.w - 1 do
        local c = rows[y][x]
        local tree = Tr and sec and (Tr.part(sec, c.mid) ~= nil or Tr.groundMetatile(sec, c.mid) ~= c.mid)
        local n = upperOf(c.mid)
        local blocked = coll[y * L.w + x] ~= 0
        if n > 0 or blocked then
          tally.cells = tally.cells + 1
          if c.model then tally.modelled = tally.modelled + 1
          elseif tree then tally.trees = tally.trees + 1
          else
            local g = RL and RL.cells and RL.cells[y * RL.w + x]
            local raised = g ~= nil and (Relief.centre(g) ~= 0 or Relief.isSlope(g))
            if raised then tally.raised = tally.raised + 1 end
            out[#out + 1] = { x, y, c.mid, n, blocked, raised }
          end
        end
      end
    end
    return out, nil, tally
  end
  -- (dev) why a spec does or does not stand at (x, y) of a layout: each core cell's metatile, the
  -- template's, whether it is a sign's, and the pixels it owns that the cell draws otherwise
  -- (both layers, and the lower alone), the first of them
  function Scene._findWhy(name, specName, x, y)
    local _, grid, NativeTileset = layoutFind(name)
    local L = World and World.layout(name)
    if not (grid and L) then return { "no layout " .. tostring(name) } end
    local md
    for _, spec in ipairs(Specs) do
      if spec.name == specName then md = ready(spec, NativeTileset, layoutCtx()) end
    end
    if not md then return { "no model " .. tostring(specName) } end
    local out = { ("%s at %d,%d in %s: %dx%d, core %d cells, owned %s, anywhere %s, primary only %s, its pair %s, here %s"):format(
      specName, x, y, name, md.ref.w, md.ref.h, #md.core, tostring(md.spec.owned ~= nil), tostring(md.spec.anywhere),
      tostring(md.primaryOnly), tostring(md.ref.pair), tostring(L.pair)) }
    -- (and whether the finder stands it there, over the layout)
    local hit = false
    for _, pl in ipairs(Buildings.find(grid, { md }, alikeOf(NativeTileset, function() return name end), function(cx, cy)
      return cx, cy, L.name
    end)) do
      if pl.cx == x and pl.cy == y then hit = true end
    end
    out[#out + 1] = "  found by itself there: " .. tostring(hit)
    local function k5(a, b, c) return ("%d,%d,%d"):format(math.floor(a * 31 + 0.5), math.floor(b * 31 + 0.5), math.floor(c * 31 + 0.5)) end
    for _, c in ipairs(md.core) do
      local cell = grid.at(x + c[1], y + c[2])
      local want = md.ref.template[c[2] * md.ref.w + c[1] + 1]
      if not cell then
        out[#out + 1] = ("  %d,%d off the layout"):format(c[1], c[2])
      else
        local src = layerSource(name, pixelSource(NativeTileset, cell.pair))
        local sign = World.signMetatiles(L)[cell.mid] == true
        local owned, bad, badLow, first = 0, 0, 0, nil
        local art = Buildings.texPixels(md)
        for yy = 0, 15 do
          for xx = 0, 15 do
            local o = ((c[2] * 16 + yy) * art.w + c[1] * 16 + xx) * 4
            if art.px[o + 4] >= 0.5 then
              owned = owned + 1
              local mine = k5(art.px[o + 1], art.px[o + 2], art.px[o + 3])
              local r1, g1, b1, a1 = src.over(cell.mid, xx, yy)
              local r0, g0, b0 = src.under(cell.mid, xx, yy)
              local both = (a1 and a1 > 0.5) and k5(r1, g1, b1) or (r0 and k5(r0, g0, b0) or "-")
              local low = r0 and k5(r0, g0, b0) or "-"
              if both ~= mine then
                bad = bad + 1
                first = first or ("(%d,%d) art %s cell %s"):format(xx, yy, mine, both)
              end
              if low ~= mine then badLow = badLow + 1 end
            end
          end
        end
        out[#out + 1] = ("  %d,%d mid %03X want %03X%s sign %s owned %d differ %d (lower alone %d) %s"):format(
          c[1], c[2], cell.mid, want, cell.mid == want and " same" or "", tostring(sign), owned, bad, badLow, first or "")
      end
    end
    return out
  end
  function Scene.modelCells(name, tick)
    useFamily()
    if modelCellsOf[name] ~= nil then return modelCellsOf[name] or nil end
    modelCellsOf[name] = false
    local found = layoutFind(name, tick)
    if not found then return nil end
    local out = {}
    for _, pl in ipairs(found) do
      local ref, spec = pl.model.ref, pl.model.spec
      -- (a spec's own levels for its cells, `cell_level` = { { i0, j0, i1, j1, tiles } }: what the
      -- drawing stands on, where the ground south of it is not that)
      local levels = {}
      for _, r in ipairs(spec.cell_level or {}) do
        for j = r[2], r[4] do for i = r[1], r[3] do levels[j * 256 + i] = r[5] * 16 end end
      end
      for j = 0, ref.h - 1 do
        for i = 0, ref.w - 1 do
          if Buildings.owns(spec, i, j) then
            out[(pl.cy + j + 4096) * 16384 + (pl.cx + i + 4096)] = levels[j * 256 + i] or true
          end
        end
      end
    end
    -- (and a bridge's blocks, every cell of them)
    if Scene.hasBridge(name) then
      local st = Scene.bridge(name, tick)
      for k in pairs(st and st.at or {}) do
        out[(math.floor(k / 4096) + 4096) * 16384 + (k % 4096 + 4096)] = true
      end
    end
    modelCellsOf[name] = out
    return out
  end

  --- (dev) Every building spec's name, in order.
  function Scene.specNames()
    useFamily()
    local out = {}
    for _, spec in ipairs(Specs or {}) do out[#out + 1] = spec.name end
    return out
  end

  --- (dev) A spec's readied model by name, built afresh (the cache keeps no part names), or nil;
  --- with `keepTex` its texture kept on it (md.tex).
  function Scene.modelOf(name, keepTex)
    useFamily()
    local NativeTileset = req("src.core.game3.tileset_native")
    for _, spec in ipairs(Specs or {}) do
      if spec.name == name then
        if not NativeTileset then return nil end
        local was = Scene.cacheModels
        Scene.cacheModels, Scene.keepTex = false, keepTex == true
        -- (its reference read again too: the prints recorder asks of every one)
        spec._model, spec._ref = nil, nil
        local md = ready(spec, NativeTileset, layoutCtx())
        Scene.cacheModels, Scene.keepTex = was, false
        return md or nil
      end
    end
    return nil
  end

  --- Every spec queued (Scene Cache): from the cache where kept, built and kept otherwise.
  local warmedAll = false
  function Scene.warmAll()
    useFamily()
    if warmedAll or not (Buildings and Specs) then return 0 end
    warmedAll = true
    local n = 0
    if World then warmQueue[#warmQueue + 1] = function() World.posts() end end
    -- (each wrapped { all = item }: Scene.warmStep passes over one the cache keeps already)
    for _, spec in ipairs(Specs) do
      if spec._model == nil and not warmed[spec] then
        warmed[spec] = true
        warmQueue[#warmQueue + 1] = { all = spec }
        n = n + 1
      end
    end
    -- (and the rooms, and the bridges, a slice a frame)
    if Interiors and not (roomRun and roomRun.done) then
      warmQueue[#warmQueue + 1] = { all = { rooms = true } }
      n = n + 1
    end
    for name in pairs(Bridge and Bridge.BRIDGES or {}) do
      if not (bridges[name] and bridges[name].done) then
        warmQueue[#warmQueue + 1] = { all = { bridge = name } }
        n = n + 1
      end
    end
    return n
  end
  -- whether the cache keeps an item of warmAll's whole (a spec's model, a bridge, the rooms)
  local function keptAlready(item)
    local c = Scene.cacheModels and Scene.modelCache
    if not (c and c.exists) then return false end
    local ok, kept = pcall(function()
      if item.rooms then return c.exists("rooms.index") end
      if item.bridge then return c.exists(item.bridge .. ".bridge") and c.exists(item.bridge .. ".bridge.rgba") end
      return c.exists(item.name .. ".lua") and c.exists(item.name .. ".rgba")
    end)
    return ok and kept == true
  end
  -- (warmAll's items looked over in a frame, at most: the ones kept already passed over)
  Scene.WARM_SKIPS = 16
  --- One model readied, from the frame hook. Returns how many are left.
  --- warmAll's whole is there to fill the cache: what the cache keeps already is not read now but
  --- left to the map that shows it (Scene.warm) and the battle that needs it - reading every
  --- town's models, rooms and bridges back as a save opened made a phone's first seconds crawl.
  -- (a model: WARM_SLICE of it a frame, and back to the head of the queue until it is done - a
  -- big one off the cache whole was a 20-60 ms frame while walking. Returns whether more is left)
  Scene.WARM_SLICE = 0.002
  function Scene._warmModel(spec)
    local NativeTileset = req("src.core.game3.tileset_native")
    if not NativeTileset then return false end
    local job = Scene._warmJob
    if not (job and job.spec == spec) then
      job = { spec = spec, co = coroutine.create(function() ready(spec, NativeTileset, layoutCtx()) end) }
      Scene._warmJob = job
    end
    local clock = love.timer and love.timer.getTime or os.clock
    local t0, was = clock(), preSlice
    preSlice = function()
      if clock() - t0 >= Scene.WARM_SLICE then coroutine.yield() end
    end
    local ok = coroutine.resume(job.co)
    preSlice = was
    if ok and coroutine.status(job.co) ~= "dead" then return true end
    Scene._warmJob = nil
    return false
  end
  function Scene.warmStep()
    local spec = table.remove(warmQueue, 1)
    local looked = 0
    while type(spec) == "table" and spec.all ~= nil do
      local item = spec.all
      if looked >= Scene.WARM_SKIPS then
        table.insert(warmQueue, 1, spec)
        return #warmQueue
      end
      looked = looked + 1
      if not keptAlready(item) then spec = item; break end
      -- (a spec passed over: the map that shows it queues it again)
      if not (item.rooms or item.bridge) then warmed[item] = nil end
      spec = table.remove(warmQueue, 1)
    end
    if type(spec) == "function" then
      pcall(spec)
    elseif type(spec) == "table" and spec.rooms then
      local ok, st = pcall(roomStep, Scene.ROOM_SLICE)
      if ok and st.co then table.insert(warmQueue, 1, spec) end
    elseif type(spec) == "table" and spec.bridge then
      -- (a bridge: a slice, and back to the head of the queue until it is done)
      local ok, st = pcall(bridgeStep, spec.bridge, Scene.BRIDGE_SLICE)
      if ok and st.co then table.insert(warmQueue, 1, spec) end
    elseif spec then
      if Scene._warmModel(spec) then table.insert(warmQueue, 1, spec) end
    end
    return #warmQueue
  end

  --- The whole 3D cache built now (Build Cache, the first-run prompt): the relief and every
  --- model, room and bridge, kept on disk. Returns a job: job.step(budget) works for about
  --- `budget` seconds and returns true when done; job.progress() 0..1; job.failed() why, or nil.
  function Scene.cacheJob()
    local run = Scene.reliefRun
    Scene.cacheModels = true
    Scene.warmAll()
    local total = math.max(1, #warmQueue)
    local job = {}
    local clock = love.timer and love.timer.getTime or os.clock
    local function reliefBusy()
      if not run then return false end
      local st = run.state()
      if st == "idle" then run.start(); st = run.state() end
      return st == "running"
    end
    function job.step(budget)
      local t0 = clock()
      repeat
        local busy = false
        if #warmQueue > 0 then Scene.warmStep(); busy = true end
        if reliefBusy() then run.step(); busy = true end
      until not busy or clock() - t0 >= (budget or 0.03)
      return job.done()
    end
    function job.done() return #warmQueue == 0 and not reliefBusy() end
    function job.progress()
      local models = 1 - #warmQueue / total
      local relief = 1
      if run then
        local st = run.state()
        relief = (st == "running" or st == "idle") and run.progress() or 1
      end
      -- (the relief is nearly all the time - a minute or two against the models' few seconds,
      -- built first - so the bar keeps to the clock and the time left with it)
      return 0.95 * relief + 0.05 * models
    end
    --- What it is working on, in words for the progress bar.
    function job.stage()
      if run and run.state() == "running" then
        -- (by the phase under way: relief_run's Run.phase)
        local ph = run.phase and run.phase()
        if ph == "groups" then return "Reading the maps" end
        if ph == "world" then return "Shaping the land" end
        if ph == "export" then return "Laying out cliffs, paths and water" end
        if ph == "terraces" then return "Raising the terraces" end
        return "Finishing the land"
      end
      if #warmQueue > 0 then return "Building towns and rooms" end
      return "Saving"
    end
    function job.failed()
      if not run then return nil end
      local st, why = run.state()
      if st == "failed" then return tostring(why) end
      return nil
    end
    return job
  end

  --- The whole 3D cache cleared (Clear Cache): the relief's file and every model's, room's and
  --- bridge's, and what is kept of them in memory, so they are built again when next wanted.
  --- The files a models folder of the cache can hold (the mod's cache cannot list a folder): every
  --- game's buildings and bridges by name, and the rooms its own rooms.index names (read(name) ->
  --- that folder's bytes). Clear 3D Cache deletes them in the current folder; relief_run.lua's
  --- pruning, in an older one.
  function Scene.modelFiles(read)
    local out, seen = {}, {}
    local function add(name)
      if not seen[name] then seen[name] = true; out[#out + 1] = name end
    end
    local lists = { Specs or {}, EMERALD_SPECS or {} }
    for _, list in pairs(deps.SpecsByGame or {}) do lists[#lists + 1] = list end
    for _, list in ipairs(lists) do
      for _, spec in ipairs(list) do
        if type(spec) == "table" and spec.name then
          add(spec.name .. ".lua")
          add(spec.name .. ".rgba")
        end
      end
    end
    for name in pairs(Bridge and Bridge.BRIDGES or {}) do
      add(name .. ".bridge")
      add(name .. ".bridge.rgba")
    end
    -- (the rooms' files, named in their index)
    local okR, blob = pcall(read, "rooms.index")
    local text = okR and unpackData(blob)
    local chunk = text and load(text, "=rooms.index", "t", {})
    local ok, idx = pcall(chunk or error)
    if ok and type(idx) == "table" then
      for _, f in ipairs(idx.pieces or {}) do
        if f.room then
          add("room_" .. f.room .. ".dat")
          add("room_" .. f.room .. ".rgba")
        end
      end
    end
    add("rooms.index")
    return out
  end

  function Scene.cacheClear()
    local c = Scene.modelCache
    if c and c.delete then
      for _, name in ipairs(Scene.modelFiles(c.read)) do c.delete(name) end
    end
    if Scene.reliefRun and Scene.reliefRun.clear then Scene.reliefRun.clear() end
    Scene.setReliefBytes(nil)
    for _, spec in ipairs(Specs or {}) do spec._model = nil end
    Scene._kept = nil
    for k in pairs(warmed) do warmed[k] = nil end
    for k in pairs(bridges) do bridges[k] = nil end
    for i = #warmQueue, 1, -1 do warmQueue[i] = nil end
    warmedAll = false
    roomRun = nil
    Scene._roomsReleased, Scene._warmJob = nil, nil
    Scene.modelsFromCache, Scene.modelsBuilt = 0, 0
  end

  -- a map's layout id: the one a script swapped in or Emerald 3DS draws the neighbour with
  -- (World.settle), else the cartridge's (its map header's), as the engine's cache keeps it
  local layoutIds = {}
  local function layoutIdOf(mapId)
    if mapId == nil then return nil end
    local A = World and World.swapped and World.swapped(mapId)
    if A then return A.id end
    local hit = layoutIds[mapId]
    if hit ~= nil then return hit or nil end
    layoutIds[mapId] = false
    local Rse, Dataset = req("src.core.game3.rse"), req("src.core.game3.dataset")
    local ok, g, num = pcall(function() return Rse.mapGroupNum(mapId) end)
    if ok and g and Dataset and Dataset.cache then
      local okC, cache = pcall(Dataset.cache)
      local raw = okC and cache and deps.Cache and deps.Cache.headerText(g .. "_" .. num)
      layoutIds[mapId] = tonumber(raw and raw:match('"layoutId":%s*(%d+)')) or false
    end
    return layoutIds[mapId] or nil
  end

  -- each cell's relief: its map's heights there (cell.g), and how high what stands on it is
  -- (cell.dy, tiles: its map's level over the battle map's - its base and the lift its seam with
  -- the battle map asks - and its relief's at its middle; a point h up stands h south as well),
  -- less the player's cell's, so the battle stands where it did. Returns the maps placed.
  -- The sun on the scene (src/scene/lighting.lua): Emerald 3DS's casters read off the battle's
  -- window, in their frame (ours lifted by grid.frameH in height and rows): each cell's map base,
  -- how high and how far south what stands on it is drawn (their LightCell's base, lift, shift), and
  -- what it casts - a tree's crown (an ellipsoid), a model's footprint to its top, a sign's drawing,
  -- a drawn map's relief as a height field; past every map, nothing, at the base of the map north
  -- whose drawing reaches it. Indoors there is no sun (their `lighting = !indoor`). Returns
  -- { L, H } for Render.vertices, or nil.
  local function sceneLighting(grid, env, maps, signs)
    if not (Lighting and Relief) or env.walled then return nil end
    local SIDE = Relief.SIDE
    local H = grid.frameH or 0
    local curBase = grid.frameBase or 0
    -- the drawn maps' surfaces, built as the sun first asks
    local surfaces = {}
    local function surfaceOf(m)
      if not (m and m.L and m.L.drawn) then return nil end
      local t = surfaces[m]
      if t == nil then
        local L = m.L
        t = Lighting.buildSurface({ w = L.w, h = L.h, base = L.base,
          heights = function(x, y) return L.cells[y * L.w + x] end }, SIDE) or false
        surfaces[m] = t
      end
      return t or nil
    end
    -- (a map's lift in pixels, Emerald 3DS's inst->lift: its base less its layout's)
    local function liftPx(m) return (m.rel or 0) - (m.L and m.L.base or 0) + curBase end
    local function baseOf(c) return (c.mapLift or 0) + H end
    local function drawnLift(c)
      local m = c.rmap
      return (m and m.L and m.L.drawn and c.g) and Relief.centre(c.g) / 16 or 0
    end
    -- the signs' shadows (voxel_sign.c ShadowOf): the drawing's rows (a head's over them), on the
    -- board at its middle row's band
    local signAt = {}
    for _, sg in ipairs(signs or {}) do
      local c = sg.cell
      local rows, n = {}, 16
      if sg.head then
        for y = 0, 15 do rows[y], rows[16 + y] = sg.head[y] or 0, sg.rows[y] or 0 end
        n = 32
      else
        for y = 0, 15 do rows[y] = sg.rows[y] or 0 end
      end
      local high, low = n, 0
      for y = 0, n - 1 do
        if rows[y] ~= 0 then
          if high == n then high = y end
          low = y
        end
      end
      if high < n then
        signAt[c.cy * 65536 + c.cx] = { rows = rows, high = high, low = low,
          base = (c.g and c.g[3 * SIDE + 2] or 0) / 16,
          zMid = (c.cy - (sg.head and 1 or 0)) + math.floor(low / 8) * 0.5 + 0.25 }
      end
    end
    local function treeOf(c)
      if not (Trees and env.trees and c.pair and c.mid) then return nil end
      local sec, general = Trees.tilesets(c.pair)
      if not general then return nil end
      return sec
    end
    local function cell(x, z)
      local c = grid.at(x, z)
      if not c then return { base = H, shift = H } end
      if c.border then
        -- past every map: what is drawn here is the map north of it, as far south as it stands high
        for k = 1, 16 do
          local n = grid.at(x, z - k)
          if n and not n.border and n.rmap then
            local reach = baseOf(n) + drawnLift(n)
            if reach > k - 1 then return { base = baseOf(n), shift = reach } end
            break
          end
        end
        return { base = 0, shift = 0 }
      end
      local out = { base = baseOf(c), lift = drawnLift(c) }
      out.shift = out.lift + out.base
      local sec = treeOf(c)
      if sec then
        local part = Trees.part(sec, c.mid)
        if part == Trees.GRASS then part = nil end
        if part then
          -- a wood under a deck: the deck casts, over the crowns
          local pl = c.model
          if pl and pl.model and pl.cx then
            local over = Buildings.cellTop(pl.model, c.cx - pl.cx, c.cy - pl.cy)
            if over > Lighting.CROWN_TOP then
              out.top = over
              out.mask = Buildings.footprints(pl.model)[(c.cx - pl.cx) .. "," .. (c.cy - pl.cy)]
              return out
            end
          end
          out.crownPart, out.top = part, Lighting.CROWN_TOP
          out.crownCol, out.crownRow, out.crownW = Trees.partCell(part)
          return out
        end
        if Trees.groundMetatile(sec, c.mid) ~= c.mid then return out end
      end
      -- a modelled building casts from its own solid, cell by cell
      local pl = c.model
      if pl and pl.model and pl.cx then
        local i, j = c.cx - pl.cx, c.cy - pl.cy
        out.top = Buildings.cellTop(pl.model, i, j)
        out.mask = Buildings.footprints(pl.model)[i .. "," .. j]
        return out
      end
      -- a sign or a lamp casts its own drawing
      local sg = signAt[c.cy * 65536 + c.cx]
      if sg then
        out.top = sg.base + (sg.low - sg.high + 1) / 16
        if out.top > 0 then
          out.sign = true
          return out
        end
      end
      -- a drawn map casts from its relief as it stands
      local m = c.rmap
      local t = surfaceOf(m)
      if t and c.lx then
        out.top, out.bottom = Lighting.surfaceTop(t, c.lx, c.ly, SIDE, liftPx(m))
        out.surface = out.top > 0.05
      end
      return out
    end
    local function surfaceAt(x, z)
      local c = grid.at(math.floor(x), math.floor(z))
      local m = c and not c.border and c.rmap
      local t = surfaceOf(m)
      if not t then return 0 end
      return Lighting.surfaceAt(t, x - m.x, z - m.y, SIDE, liftPx(m))
    end
    local function signOccludes(tx, tz, x, y, z)
      local sg = signAt[tz * 65536 + tx]
      if not sg or z < sg.zMid - 0.125 or z > sg.zMid + 0.125 then return false end
      local cx16 = (x - tx) * 16
      local column = cx16 >= 0 and math.floor(cx16) or -math.floor(-cx16)
      local yy = (y - sg.base) * 16
      local row = sg.low - (yy >= 0 and math.floor(yy) or -math.floor(-yy))
      if column < 0 or column > 15 or row < sg.high or row > sg.low then return false end
      return math.floor((sg.rows[row] or 0) / 2 ^ column) % 2 == 1
    end
    -- the casters' ceiling: no ray climbs past the tallest of them
    local ceiling = H + 2
    for j = 0, grid.h - 1 do
      slice("light: casters")
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        local o = cell(c.cx, c.cy)
        local top = (o.top or 0) + (o.base or 0) + (o.lift or 0)
        if top > ceiling then ceiling = top end
      end
    end
    local L = Lighting.new({ cell = cell, surfaceAt = surfaceAt, signOccludes = signOccludes,
      ceiling = ceiling + 0.01 })
    return { L = L, H = H }
  end

  local function placeRelief(grid, env, R, px, py)
    local maps, clears = {}, {}
    -- (a cell's ground mark, or nil: the Scene Workshop's, kept in the game's tune file)
    local marked = {}
    local markGround
    if deps.Tune and deps.Tune.hasMarks(famGame) then
      markGround = function(id, lx, ly)
        local mk = id and deps.Tune.markAt(famGame, id, lx, ly)
        return mk and mk.ground or nil
      end
    end
    for j = 0, grid.h - 1 do
      slice("relief: rows")
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        local d, lx, ly, id, ox, oy = env.where(c.cx, c.cy)
        if d then
          local m = maps[d]
          if not m then
            local ML = d.midLayout
            m = { def = d, L = R.layouts[layoutIdOf(id) or -1], x = ox, y = oy,
                  w = ML and ML.width or 0, h = ML and ML.height or 0 }
            -- (its relief is the layout's own size: the engine's padding row or column has none)
            if m.L and (m.L.w ~= (ML.trueWidth or m.w) or m.L.h ~= (ML.trueHeight or m.h)) then m.L = nil end
            maps[d] = m
          end
          c.rmap, c.lx, c.ly = m, lx, ly
          c.g = m.L and m.L.cells[ly * m.L.w + lx] or nil
          -- (its depths where its drawing stands apart from its heights: a cave's rock stood taller)
          c.s = c.g and m.L.depths and m.L.depths[ly * m.L.w + lx] or nil
          -- (its cut record, and for the seam skirts which stretches of its north edge a wall may
          -- stand on: not where its cut tile clears the north row, voxel_mesh_builder.c SeamEdge)
          c.cut = c.g and m.L.cuts[ly * m.L.w + lx] or nil
          -- (the workshop's ground marks, src/scene/tune.lua `ground`: a cell's level and shape set
          -- by hand over the relief's reading, with a wall record so its steps close; a map with no
          -- relief of its own takes an empty one for them)
          local gm = markGround and markGround(id, lx, ly)
          if gm then
            if not m.L then
              local ML = d.midLayout
              m.L = { id = layoutIdOf(id) or -1, base = 0, w = ML and ML.trueWidth or m.w, h = ML and ML.trueHeight or m.h,
                      drawn = false, belt = 0, ease = 0, easeRows = 0, cells = {}, cuts = {} }
            end
            c.gRead = c.g
            local level = gm.level
            if level == nil then level = math.floor(Relief.centre(c.g) / 16 + 0.5) end
            c.g = Relief.markedCell(level, gm.shape)
            -- (its drawing stays where it lay, at the foot of what was read there: raised or
            -- lowered by hand, it stands straight up or sinks straight down, its walls upright -
            -- not moved a level south a level up as the drawn relief's points are)
            local foot = 0
            if c.gRead then
              foot = 1e9
              for k = 0, 24 do foot = math.min(foot, c.gRead[k]) end
            end
            local s = {}
            for k = 0, 24 do s[k] = foot end
            c.s = s
            c.markCut = { variant = Relief.NO_VARIANT, foot = 0, wall = m.L.faceTile or c.mid,
                          sides = 0xFF + Relief.BLOCK_WALLS }
            c.cut = c.markCut
            marked[#marked + 1] = c
          end
          local v = c.cut and c.cut.variant ~= 0xFFFF and R.variants[c.cut.variant]
          if v then
            local clear = clears[c.cut.variant]
            if not clear then
              clear = Relief.cutClear(v.rows)
              clears[c.cut.variant] = clear
            end
            local st = 0
            for k = 0, 3 do
              if math.floor(clear[0] / 2 ^ (4 * k)) % 16 == 0 then st = st + 2 ^ k end
            end
            c.northStands = st
          end
        end
      end
    end
    -- (a marked cell lowered under its neighbours: their edges over it close too)
    for _, c in ipairs(marked) do
      for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        local o = grid.at(c.cx + d[1], c.cy + d[2])
        if o and o.rmap == c.rmap and o.g and not o.cut then
          o.markCut = { variant = Relief.NO_VARIANT, foot = 0, wall = (o.rmap.L and o.rmap.L.faceTile) or o.mid,
                        sides = 0xFF + Relief.BLOCK_WALLS }
          o.cut = o.markCut
        end
      end
    end
    local cur = maps[env.def]
    if not cur then return maps end
    for _, m in pairs(maps) do
      if m == cur then
        m.rel = 0
      else
        local step = Relief.seamStep({ L = cur.L, x = 0, y = 0, w = cur.w, h = cur.h },
          { L = m.L, x = m.x, y = m.y, w = m.w, h = m.h })
        m.rel = (m.L and m.L.base or 0) + step - (cur.L and cur.L.base or 0)
      end
    end
    local here = grid.at(px, py)
    local h0 = here and here.rmap and here.rmap.rel + Relief.centre(here.g) or 0
    -- (how far our frame lies under Emerald 3DS's world, in height and rows alike: their heights
    -- count the battle map's base, ours start at the player's ground; the lighting works in theirs)
    grid.frameH = (h0 + (cur.L and cur.L.base or 0)) / 16
    grid.frameBase = cur.L and cur.L.base or 0
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.rmap then
          c.rmap.lift = (c.rmap.rel - h0) / 16
          c.mapLift = c.rmap.lift
          c.lifted = c.g ~= nil
          -- (for the stage search: its ground's height at its middle, tiles; rock or stairs)
          c.liftT = c.mapLift + Relief.centre(c.g) / 16
          -- (and how far south its middle stands, where that is not its height: c.s)
          c.depthT = c.mapLift + Relief.centre(c.s or c.g) / 16
          c.slope = Relief.isSlope(c.g)
          -- (a sign at the foot of a face stands on the ground under its board)
          local at = c.g and (c.sign and Relief.isSlope(c.g)) and c.g[3 * Relief.SIDE + 2] or Relief.centre(c.g)
          c.dy = c.mapLift + at / 16
        end
      end
    end
    return maps
  end

  -- the relief's vertices (into `l`, relative to the player's cell px, py) and the texture of the
  -- drawings it lays: each lifted cell as Relief.emitCell draws it, in two passes (the first only
  -- asks which drawings it needs: the cells' own, their grounds and walls, the cut tiles)
  local function emitRelief(grid, R, NativeTileset, px, py, light)
    local slots, order = {}, {}
    local function slotOf(key, make)
      local s = slots[key]
      if not s then
        order[#order + 1] = { key = key, make = make }
        s = #order
        slots[key] = s
      end
      return s
    end
    local W, image
    local function rect(s)
      if not image then return 0, 0, 1, 1 end
      local e = Render.UV_INSET
      local sx, sy = (s - 1) % 64, math.floor((s - 1) / 64)
      local iw, ih = image:getDimensions()
      return (sx * 16 + e) / iw, (sy * 16 + e) / ih, (sx * 16 + 16 - e) / iw, (sy * 16 + 16 - e) / ih
    end
    local function composite(pair, mid)
      return function(x, y)
        local ps = pixelSource(NativeTileset, pair)
        if not ps then return nil end
        local r, g, b, a = ps.over(mid, x, y)
        if not (a and a > 0.5) then r, g, b, a = ps.under(mid, x, y) end
        if r and a and a > 0.5 then return { r, g, b } end
        return nil
      end
    end
    local function metatileUV(pair, mid)
      if mid == nil or pair == nil then return nil end
      local ps = pixelSource(NativeTileset, pair)
      if not (ps and ps.ts.midToSlot[mid]) then return nil end
      return rect(slotOf(pair .. ":" .. mid, composite(pair, mid)))
    end
    local out = {}
    local function pass()
      out = {}
      for j = 0, grid.h - 1 do
        for i = 0, grid.w - 1 do
          local c = grid.rows[j][i]
          if c.g and c.rmap and c.rmap.L then
            local m = c.rmap
            local L = m.L
            local function same(x, y)
              local o = grid.at(x, y)
              return o ~= nil and o.rmap == m
            end
            local B = { lift = 0, shift = 0, faceTile = L.faceTile }
            local dyBase = c.mapLift
            local LT = light and light.L
            local function V(p) return { p[1] - px, p[2] + dyBase, p[3] - py + dyBase, p[4], p[5], p[6], 1 } end
            local function emit(p, q, r)
              for _, v in ipairs({ p, q, r }) do
                local sh = v[6] > 1 and 1 or v[6]
                out[#out + 1] = { v[1], v[2], v[3], v[4], v[5], sh, sh, sh, 1 }
              end
            end
            -- (lit as the builder's flags say, src/scene/lighting.lua: a lattice's own face terms,
            -- ground refined, the drawing's own light kept, an object lit as a whole)
            local function kindOf()
              return { off = { px, light.H, py + light.H }, refine = true, lift = dyBase + (B.lift or 0),
                       artShaded = B.artShaded, vertexFace = B.vertexFace, constant = B.constant }
            end
            function B.quad(a, b, cc, d)
              if LT then LT.face4(emit, kindOf(), V(a), V(b), V(cc), V(d), 4); return end
              for _, p in ipairs({ a, b, cc, a, cc, d }) do
                out[#out + 1] = { p[1] - px, p[2] + dyBase, p[3] - py + dyBase, p[4], p[5], p[6], p[6], p[6], 1 }
              end
            end
            function B.tri(a, b, cc)
              if LT then LT.face4(emit, kindOf(), V(a), V(b), V(cc), nil, 3); return end
              for _, p in ipairs({ a, b, cc }) do
                out[#out + 1] = { p[1] - px, p[2] + dyBase, p[3] - py + dyBase, p[4], p[5], p[6], p[6], p[6], 1 }
              end
            end
            if LT then
              local baseTh = dyBase + light.H
              B.light = LT
              function B.world(x, y, z) return x, y + baseTh, z + baseTh end
              function B.sampleAt(x, y, z) return LT.sample(x, y + baseTh, z + baseTh) end
            end
            B.sameMap = same
            function B.cell(x, y)
              local o = grid.at(x, y)
              return o and o.rmap == m and o.g or nil
            end
            -- (a cell's depths: its relief's where it gives them, else leaning where it falls south,
            -- Relief.lean, read once a cell)
            local leant = {}
            function B.depth(x, y)
              local o = grid.at(x, y)
              if not (o and o.rmap == m) then return nil end
              if o.s or not o.g then return o.s or o.g end
              local d = leant[o]
              if d == nil then
                d = (Relief.LEAN or 0) > 0 and Relief.lean(B.cell, x, y, o.g) or false
                leant[o] = d
              end
              return d or o.g
            end
            function B.cut(x, y)
              local o = grid.at(x, y)
              if not (o and o.rmap == m) then return nil end
              return o.markCut or L.cuts[o.ly * L.w + o.lx]
            end
            -- (the ground laid under a deck by hand: Relief.laidUnder)
            function B.under(x, y)
              if not L.under then return nil end
              local o = grid.at(x, y)
              if not (o and o.rmap == m) then return nil end
              return L.under[o.ly * L.w + o.lx]
            end
            function B.variant(k) return R.variants[k] end
            function B.tileUV(x, y)
              local o = grid.at(x, y)
              if not o then return nil end
              -- (tall grass lays the ground it grows on, its tuft standing on it: src/scene/render.lua)
              return metatileUV(o.pair, o.tuftFloor or o.mid)
            end
            function B.metatileUV(mt) return metatileUV(c.pair, mt) end
            -- a tree's trunk ground (src/scene/trees.lua) for the relief to lay it on a slope: the
            -- art as drawn, the crowns' areas brightened as their tree texture is (the shader
            -- saturates this atlas as their grade does the tree texture)
            function B.treeUV(x, y)
              local o = grid.at(x, y)
              if not (o and o.pair and o.mid and Trees and treeRaw) then return nil end
              local sec, general = Trees.tilesets(o.pair)
              local part = general and Trees.part(sec, o.mid)
              if not part then return nil end
              local tx, ty, decal = Trees.groundArt(sec, o.mid, part)
              if decal then return nil end
              return rect(slotOf("tree:" .. tx .. "," .. ty, function(xx, yy)
                local X, Y = tx + xx, ty + yy
                local r, g, b = treeRaw:getPixel(X, Y)
                for _, cr in ipairs(treeCrowns or {}) do
                  if X >= cr[1] and X < cr[1] + cr[3] and Y >= cr[2] and Y < cr[2] + cr[4] then
                    local f = Light.TREE_BRIGHTNESS
                    local function br(v) return math.min(31, math.floor(math.floor(v * 31 + 0.5) * f + 0.5)) / 31 end
                    r, g, b = br(r), br(g), br(b)
                    break
                  end
                end
                return { r, g, b }
              end))
            end
            function B.cutUV(k)
              local v = R.variants[k]
              if not v then return nil end
              local pair = c.pair
              return rect(slotOf("cut:" .. pair .. ":" .. k, function(x, y)
                if not v._tex then v._tex = {} end
                local t = v._tex[pair]
                if not t then
                  t = Relief.cutTexture(v.rows, composite(pair, v.metatile))
                  v._tex[pair] = t
                end
                return t[y * 16 + x]
              end))
            end
            function B.sign(x, y)
              local o = grid.at(x, y)
              return o and o.sign and o.groundMid or nil
            end
            function B.headGround(x, y)
              local o = grid.at(x, y)
              return o and not o.sign and o.groundMid or nil
            end
            -- the model's height over its cell, as Emerald 3DS keeps it: a model lower than a
            -- level on a face a level tall (Lavaridge's benches) leaves the relief drawn there
            function B.modelTop(x, y)
              local o = grid.at(x, y)
              -- (a relief_bare model's bare cell with quarters to leave out: the relief's)
              if not (o and o.model) or o.bareQ then return nil end
              local pl = o.model
              if not (pl.model and pl.cx) then return 2 end
              return Buildings.cellTop(pl.model, o.cx - pl.cx, o.cy - pl.cy)
            end
            -- its drawing there: the cell's metatile less those quarters
            function B.bare(x, y)
              local o = grid.at(x, y)
              if not (o and o.bareQ and o.pair and o.mid) then return nil end
              local ps = pixelSource(NativeTileset, o.pair)
              if not (ps and ps.ts.midToSlot[o.mid]) then return nil end
              local px = lessQuarters(NativeTileset, o.pair, o.mid, o.bareQ)
              return rect(slotOf(o.pair .. ":" .. o.mid .. ":q" .. o.bareQ, function(xx, yy)
                local r, g, b = px(xx, yy)
                return r and { r, g, b } or nil
              end))
            end
            local part
            if Trees then
              local sec, general = Trees.tilesets(c.pair)
              part = general and Trees.part(sec, c.mid)
              if part and not Trees.laysGround(sec, c.mid) then part = nil end
            end
            if part then
              Relief.treeStep(B, c.cx, c.cy)
            elseif not Relief.emitCell(B, c.cx, c.cy, c.g) then
              c.lifted = false       -- a model's cell: its ground lies flat at the cell's middle
            elseif c.model then
              c.reliefDrawn = true   -- (a model's cell the relief draws: no ground of the model's)
            end
          end
        end
        slice("relief art")
      end
    end
    pass()
    if #order == 0 then return nil end
    W = math.min(64, #order)
    image = imageOf(16 * W, 16 * math.ceil(#order / 64), function(data)
      for s, e in ipairs(order) do
        local sx, sy = ((s - 1) % 64) * 16, math.floor((s - 1) / 64) * 16
        for y = 0, 15 do
          for x = 0, 15 do
            local p = e.make(x, y)
            if p then data:setPixel(sx + x, sy + y, p[1], p[2], p[3], 1) end
          end
        end
        slice("relief art's atlas")
      end
    end)
    if not image then return nil end
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.g and c.lifted == false and c.model then c.lifted = true end
      end
    end
    pass()
    return image, out
  end

  -- per battle state: the built scene, or false (keep the wallpaper)
  local built = setmetatable({}, { __mode = "k" })
  Scene.last = nil

  -- `early`: run through the battle's transition (Scene.preStep), in a coroutine - a slice at a time,
  -- for `st` as guessed off the transition (a trainer's or a wild battle, single or double); at its end it
  -- yields "ready" and waits for the battle's state and wallpaper, and keeps nothing if it guessed
  -- the battle's ground wrong (a double, say)
  local function build(st, key, wallpaper, stageOnly, early)
    -- (a map battled on another, Scene.STAND_IN: the Abandoned Ship's cabins on its deck)
    -- (not in another mod's world: that draws the map the player is on)
    local alt, altX, altY, altFacing
    if not stageOnly then alt, altX, altY, altFacing = standIn() end
    local env = engineEnv(alt)
    local Player = req("src.core.game3.player")
    local NativeTileset = req("src.core.game3.tileset_native")
    if not (env and Player and NativeTileset) then return nil, "no map" end
    -- (the modules that read tileset names and cuts, told the game's: src/scene/family.lua)
    useFamily()
    local NP = numPrimary()
    -- Hoenn's games (Emerald 3DS's rules: nothing stands up but its models) or Kanto's
    local Profile = req("src.core.game3.profile")
    local okV, gameId = pcall(function() return Profile.active().id end)
    local hoenn = okV and (gameId == "emerald" or gameId == "ruby" or gameId == "sapphire")
    -- (the game's own behaviours: Kanto's tall grass includes the Cycling Road's, src/scene/cells.lua)
    env.kanto = okV and (gameId == "firered" or gameId == "leafgreen")
    -- where trees stand: Hoenn's wherever the General tileset draws them, a room's map type or not
    -- (Emerald 3DS's VoxelWorld_UsesTreeSprites: Birth Island's, Faraway Island's); Kanto's
    -- outdoors
    env.trees = not env.indoor or hoenn
    -- whether a metatile is a tree's that stands as a cut-out: in Kanto's games only (Hoenn's trees
    -- are models, and nothing else stands there: Mossdeep's ledges, half grass, are no trees), a
    -- primary tileset's whose layer over the player (a crown) is drawn as leaves (Emerald 3DS's
    -- foliage test, on that layer: half its drawn pixels green - a fence over grass, its posts
    -- grey, is no tree). Anything else no model rebuilds lies flat as drawn
    local standsOf = {}
    function env.stands(mid, pair)
      if hoenn or mid == nil or mid >= NP then return false end
      local key = tostring(pair) .. ":" .. tostring(mid)
      local t = standsOf[key]
      if t ~= nil then return t end
      local src = pixelSource(NativeTileset, pair)
      t = false
      if src and src.under(mid, 0, 0) ~= nil then
        local n, green = 0, 0
        for y = 0, 15 do
          for x = 0, 15 do
            local r, g, b, a = src.over(mid, x, y)
            if a and a > 0.5 then
              n = n + 1
              r, g, b = r * 255, g * 255, b * 255
              if g > 64 and g > r + 16 and g > b + 16 then green = green + 1 end
            end
          end
        end
        t = n > 0 and green / n >= 0.5
      end
      standsOf[key] = t
      return t
    end
    local px, py = tonumber(Player.cellX) or 0, tonumber(Player.cellY) or 0
    if Player.moving and Player.targetX then px, py = Player.targetX, Player.targetY end
    local facing = Player.facing
    if altX and altY then px, py, facing = altX, altY, altFacing or facing end
    -- (each phase's time, for the stats)
    local clock = love.timer and love.timer.getTime or os.clock
    local t0, phases = clock(), {}
    local function phase(name)
      local t = clock()
      phases[#phases + 1] = name .. " " .. math.floor((t - t0) * 1000 + 0.5)
      t0 = t
    end
    local function window(x, y)
      return Cells.build(env, x - Scene.WEST, y - Scene.NORTH, Scene.WEST + Scene.EAST + 1, Scene.NORTH + Scene.SOUTH + 1)
    end
    -- what the battle wants of the ground (Stage.search's want), off grid `g` round the player
    local d = AHEAD[tostring(facing)] or AHEAD.up
    local realX, realY = px, py
    local function wantOf(st, g)
      local here, ahead = g.at(realX, realY), g.at(realX + d[1], realY + d[2])
      local hereKind = here and STAND[here.kind] and here.kind or nil
      local aheadKind = ahead and STAND[ahead.kind] and ahead.kind or nil
      local want = { player = Player.surfing and "water" or hereKind }
      if Player.surfing then
        want.enemy = "water"
      elseif st and st.trainerId ~= nil then
        want.enemy = aheadKind
      elseif hereKind ~= "grass" and aheadKind == "water" then
        want.enemy = "water"          -- fishing
      else
        want.enemy = hereKind
      end
      return want
    end
    -- (the spot of its class nearest the player, Scene.spotNow: the window round the cell it was
    -- searched from)
    local Spots = Scene._spotK.Spots
    local spot, grid, want
    hd.stats.sceneSpot = nil
    local s, sx, sy
    if not alt and not Scene.forceWant then s, sx, sy = Scene.spotNow(st, stageOnly) end
    -- (no clear ground on this map in that world: the wallpaper)
    if s and s.hidden and stageOnly and Scene.hiddenOut and Scene.hiddenOut() then
      hd.stats.sceneSpot = "hidden: the wallpaper"
      return nil, "no clear spot"
    end
    if s then
      grid = window(sx, sy)
      -- (another mod's world: a tile changed in view is no reason to search, only one under a side's feet)
      if Spots.hash(grid) == s.hash or (stageOnly and Scene._spotK.stands(grid, s, sx, sy)) then
        spot, px, py = s, sx, sy
        local w = Spots.WANT[s.class]
        want = { player = w.player, enemy = w.enemy }
        hd.stats.sceneSpot = ("%s at %d,%d"):format(s.class, sx, sy)
      else
        grid = nil
        hd.stats.sceneSpot = "changed: searched live"
      end
    end
    grid = grid or window(px, py)
    -- (dev: Scene.forceWant, the spots' search - tests/drivers/stage_table.lua's spots)
    local fw = Scene.forceWant
    want = want or (fw and { player = fw.player, enemy = fw.enemy }) or wantOf(st, grid)
    phase("cells")
    slice("cells")
    -- (the spot's stage: as its search found it from this cell)
    local spotStage
    if spot then
      local rest = Camera.pose(0, 0)
      local fx, fz = Camera.ground(rest, Scene.FEET.player[1], Scene.FEET.player[2])
      local ex, ez = Camera.ground(rest, Scene.FEET.enemy[1], Scene.FEET.enemy[2])
      if fx and ex then
        local tx, tz = px + 0.5 - fx + spot.dx, py + 0.5 - fz + spot.dz
        spotStage = { tx = tx, tz = tz, ty = spot.ty, tier = spot.tier, why = "spot", score = 0,
                      moved = math.sqrt(spot.dx * spot.dx + spot.dz * spot.dz),
                      feet = { player = { tx + fx, tz + fz }, enemy = { tx + ex, tz + ez } } }
      end
    end
    if spotStage and stageOnly then
      phase("spot")
      hd.stats.scenePhases = table.concat(phases, ", ")
      shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
      return {
        key = key, stageOnly = true, fromTable = true, spot = spot, ox = px, oz = py, stage = spotStage, want = want,
        cards = 0, from = Camera.pose(px + 0.5, py + 0.5, Camera.FIELD_PITCH, Camera.FIELD_DIST),
        to = Camera.pose(spotStage.tx, spotStage.tz + (spotStage.ty or 0), nil, nil, spotStage.ty),
        progress = 0, frames = 0, walled = env.walled, indoor = env.indoor, frameH = spot.frameH,
        shadows = shadows, live = {}, grid = grid, where = env.where, game = famGame,
      }
    end
    -- (stage-only, the stage worked out ahead where the table holds it: nothing of ours readied,
    -- no search - tableStage)
    hd.stats.sceneTable = nil
    if stageOnly and not spot and not alt and not (st and st.double == true) and not Scene.noTable then
      local r, why = tableStage(gameId, env, grid, px, py, want)
      -- (a stage the table has none for: the search, as sure of it as when the table was made)
      hd.stats.sceneTable = r and "read" or r == false and "none read: searched" or tostring(why)
      if r then
        local rest = Camera.pose(0, 0)
        local fx, fz = Camera.ground(rest, Scene.FEET.player[1], Scene.FEET.player[2])
        local ex, ez = Camera.ground(rest, Scene.FEET.enemy[1], Scene.FEET.enemy[2])
        if fx and ex then
          local tx, tz = px + 0.5 - fx + r.dx, py + 0.5 - fz + r.dz
          -- (no score: the search's, for the stats only, is not kept)
          local stage = { tx = tx, tz = tz, ty = r.ty, tier = r.tier, why = "read",
                          moved = math.sqrt(r.dx * r.dx + r.dz * r.dz),
                          feet = { player = { tx + fx, tz + fz }, enemy = { tx + ex, tz + ez } } }
          phase("table")
          hd.stats.scenePhases = table.concat(phases, ", ")
          shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
          -- (the window's cells for the Battle Camera's checks of what stands in front: its trees
          -- and walls of cells, none of the models this reads no building of)
          return {
            key = key, stageOnly = true, fromTable = true, ox = px, oz = py, stage = stage, want = want, cards = 0,
            from = Camera.pose(px + 0.5, py + 0.5, Camera.FIELD_PITCH, Camera.FIELD_DIST),
            to = Camera.pose(stage.tx, stage.tz + (stage.ty or 0), nil, nil, stage.ty),
            progress = 0, frames = 0, walled = env.walled, indoor = env.indoor, frameH = r.frameH,
            shadows = shadows, live = {}, grid = grid, where = env.where, game = famGame,
          }
        end
      end
    end
    -- (the trees' art, read before any tree part is: a tree whose art the game cannot supply is
    -- none, Trees.missing)
    if Trees then treesArt(NativeTileset, grid) end
    slice("trees")
    -- (a cell's place in its own map: a spec with owned cells stands only where it is drawn)
    local okB, placed = pcall(placeBuildings, grid, NativeTileset, env.where, stageOnly and not Scene.wideStage)
    if not okB then
      hd.stats.sceneBuildingError = tostring(placed)
      placed = {}
    end
    do
      local names = {}
      for _, pl in ipairs(placed) do names[#names + 1] = pl.model.spec.name .. "@" .. pl.cx .. "," .. pl.cy end
      hd.stats.sceneBuildings = table.concat(names, " ")
    end
    phase("buildings")
    slice("components")
    -- the signposts: signs, lamps, posts and boulders as thin solids of their own pixels
    local signs = {}
    if Signs and not env.indoor then
      local layersOf = signLayers(NativeTileset)
      -- the game's sign metatiles, and their upper layers: a primary tileset's read through a
      -- pair of the window with the same primary (the same drawing), a secondary's through its own
      -- pair where the window has it
      slice("signs: layers")
      local okP, posts = pcall(signPosts, env)
      posts = okP and posts or {}
      slice("signs: posts")
      local windowPairs, byPrimary = {}, {}
      for j = 0, grid.h - 1 do
        for i = 0, grid.w - 1 do
          local p = grid.rows[j][i].pair
          if p and not windowPairs[p] then
            windowPairs[p] = true
            local primary = Signs.tilesets(p)
            if primary and not byPrimary[primary] then byPrimary[primary] = p end
          end
        end
      end
      local uppers = {}
      for _, f in pairs(posts) do
        local mid, pair = f[1], f[2]
        local via = mid < NP and byPrimary[Signs.tilesets(pair) or ""] or (windowPairs[pair] and pair) or nil
        if via then
          local _, up = layersOf(mid, via)
          if up then uppers[Signs.upperKey(up)] = true end
        end
      end
      slice("signs: uppers")
      local okS, found = pcall(Signs.find, grid, {
        isWall = env.isWall, stands = env.stands, layers = layersOf,
        tick = preSlice and function() slice("signs: find") end or nil,
        signAt = env.signAt, doorAt = env.doorAt, isHouseDoor = env.isHouseDoor,
        postAt = function(mid, pair) return mid ~= nil and pair ~= nil and posts[postKey(mid, pair)] ~= nil end,
        postUpper = function(k) return uppers[k] == true end,
        mountainRock = hoenn,
        -- (Emerald's maps: the cell's role in its own layout, src/scene/roles.lua)
        signpostAt = World and function(c)
          local d, lx, ly, id = env.where(c.cx, c.cy)
          local L = d and id and World.layout(id)
          local r = L and World.roles(L)
          if not r then return nil end
          return r.role(lx, ly) == "signpost"
        end or nil,
      })
      if okS then
        local at = {}
        for _, f in ipairs(found) do
          at[#at + 1] = string.format("%d,%d:%03X%s", f.cell.cx, f.cell.cy, f.cell.mid or 0, f.head and "+head" or "")
        end
        hd.stats.sceneSigns = #found .. " " .. table.concat(at, " ")
      end
      if okS then
        signs = found
        for _, s in ipairs(signs) do
          s.cell.sign, s.cell.up, s.cell.base = true, nil, nil
          if not s.cell.model then s.cell.groundMid = s.ground end
          if s.head then
            local h = grid.at(s.cell.cx, s.cell.cy - 1)
            if h then h.groundMid = s.headGround end
          end
        end
      else
        hd.stats.sceneSignError = tostring(found)
      end
    end
    phase("signs")
    slice("signs")
    -- the relief: each cell's heights and how high what stands on it is (src/scene/relief.lua)
    local R = Relief and Scene.reliefData()
    slice("relief: read")
    hd.stats.sceneReliefError = nil
    if Scene.reliefRun then
      local st, why = Scene.reliefRun.state()
      hd.stats.sceneReliefRun = st .. (why and (" (" .. tostring(why) .. ")") or "")
    end
    hd.stats.sceneModels = ("%d from the cache, %d built"):format(Scene.modelsFromCache, Scene.modelsBuilt)
    local maps
    if R then
      local okR, placedMaps = pcall(placeRelief, grid, env, R, px, py)
      maps = okR and placedMaps or nil
      if okR then
        local n, ids = 0, {}
        for j = 0, grid.h - 1 do
          for i = 0, grid.w - 1 do if grid.rows[j][i].g then n = n + 1 end end
        end
        for _, m in pairs(placedMaps) do
          if m.L then ids[#ids + 1] = m.L.id .. "@" .. (m.rel or 0) end
        end
        table.sort(ids)
        hd.stats.sceneRelief = n .. " cells; layouts " .. table.concat(ids, " ")
        for _, pl in ipairs(placed) do
          local ref = pl.model.ref
          local c = grid.at(pl.cx + math.floor((ref.w - 1) / 2), pl.cy + ref.h - 1)
          pl.dy = c and c.dy or 0
          -- (hung between two cells, a cable: on the first at its x0, on the second at its x1)
          local sp = pl.model.span
          if sp then
            local a, b = grid.at(pl.cx + sp[1], pl.cy + sp[2]), grid.at(pl.cx + sp[3], pl.cy + sp[4])
            pl.dy = a and a.dy or pl.dy
            pl.dyB = b and b.dy or pl.dy
          end
        end
      else
        hd.stats.sceneReliefError = tostring(placedMaps)
      end
    end
    -- the border round the battle map (Emerald 3DS's belt, voxel_mesh_builder.c VoxelMesh_EmitBorder,
    -- BorderWaterLevel, VoxelMesh_BorderLevel): every cell past every map, but in a room (its
    -- black filler; a cave has its border). Its metatile is the border block's, or where the map's
    -- hand marks fill that edge (relief_fixes.json "edges"), the fill's. Levels and shifts in
    -- tiles as the cells' (`base`: the battle map's base there):
    --   a belt of water lies flat at the level of the map's sea nearest it along the edge (the
    --     edge cell's when it is water), or at a fill's top;
    --   a belt of land stands two courses at the level of the map's edge cell nearest it (`steps`),
    --     or with its top at a fill's top (its shift the edge cell's still), or at the base past a
    --     sea edge;
    --   a map whose marks give its belt courses (a cave carved out of the rock, Lavaridge in its
    --     crater) lays it as its drawing: `drawn` courses at the base, that many rows south.
    if not env.walled then
      local W, H = env.W or 0, env.H or 0
      local ring = R and maps and maps[env.def]
      local RL = ring and ring.L
      local base = ring and ring.lift or 0
      local drawn = RL and RL.belt or 0
      local edges = R and R.edges
      local C = Render.BORDER_COURSES
      local function inRing(cx, cy) return cx >= 0 and cy >= 0 and cx < W and cy < H end
      local function fillAt(cx, cy)
        return RL and Relief.edgeFillAt(edges, RL.id, W, H, cx, cy) or nil
      end
      local function metatileAt(cx, cy)
        local f = fillAt(cx, cy)
        if f then return f.metatile end
        return env.borderMid(cx, cy)
      end
      local function edgeOf(cx, cy)
        return math.max(0, math.min(W - 1, cx)), math.max(0, math.min(H - 1, cy))
      end
      local function liftOf(o) return o and o.liftT or base end
      for j = 0, grid.h - 1 do
        slice("relief: border")
        for i = 0, grid.w - 1 do
          local c = grid.rows[j][i]
          if not c.rmap and c.coll == nil and not env.where(c.cx, c.cy) then
            local m = metatileAt(c.cx, c.cy)
            local ex, ey = edgeOf(c.cx, c.cy)
            local e = grid.at(ex, ey)
            local f = fillAt(c.cx, c.cy)
            -- (mids[h]: the block's metatile h rows north, its courses drawn as the game tiles it)
            local b = { mid = m, water = drawn == 0 and env.waterMid(m), level = base, shift = base,
                        drawn = drawn, courses = drawn > 0 and drawn or C, base = base,
                        mids = { [0] = m, [1] = metatileAt(c.cx, c.cy - 1) } }
            if b.water then
              if f and f.hasTop then
                b.level, b.shift = base + f.top / 16, liftOf(e)
              else
                -- the map's sea nearest it along the edge
                local w = e and e.kind == "water" and e or nil
                if e and not w then
                  local alongY = c.cx < 0 or c.cx >= W
                  for k = 1, 12 do
                    local ax, ay = alongY and ex or ex - k, alongY and ey - k or ey
                    local bx, by = alongY and ex or ex + k, alongY and ey + k or ey
                    local a, bb = grid.at(ax, ay), grid.at(bx, by)
                    if inRing(ax, ay) and a and a.kind == "water" then w = a
                    elseif inRing(bx, by) and bb and bb.kind == "water" then w = bb end
                    if w then break end
                  end
                end
                if w then b.level, b.shift = liftOf(w), liftOf(w) end
              end
            elseif drawn == 0 then
              if f and f.hasTop and not f.water then
                b.level, b.shift, b.steps = base + f.top / 16 - C, liftOf(e), true
              elseif e and e.kind ~= "water" then
                b.level, b.shift, b.steps = liftOf(e), liftOf(e), true
              end
            end
            c.border = b
            -- (a fill's metatile is the cell's: the trees' pass reads it)
            if f then c.mid = m end
            c.dy = b.level
            c.lifted = true
            -- (for the stage search: two courses tall, as Emerald 3DS counts a cell past the map)
            if not b.water then c.top = 2 end
          end
        end
      end
    end
    phase("relief")
    slice("relief")
    -- the trees' cells (Emerald 3DS's voxel_battle.c ReadCell, voxel_tree.c AgainstRock and
    -- EmitGround), on an outdoor map drawn with the General tileset:
    --   * for the stage search, a small tree's trunk 1.8 tiles tall, a 2x2 tree's cells and a
    --     cell its crown leans over 2.4; long grass is the ground a battle stands on;
    --   * against rock: a cliff or shelf two rows north (one, for a 2x2 tree), or the cell north of
    --     it (two, for a 2x2 tree) a quarter tile higher in the same map; a 2x2 tree's columns
    --     stand alike (src/scene/trees.lua); a 3x3 tree's crown leans back over three rows: a cliff
    --     or shelf, or higher ground, in any of them, its columns alike;
    --   * where the relief lays its ground (Relief.treeGround: a band's rock, a one-level slope)
    -- (tree cells, those standing steeper, those whose ground is the band's rock or the slope's)
    local treeTally = { cells = 0, steep = 0, rock = 0, slope = 0, tufts = 0 }
    if Trees and env.trees then
      local function placeOf(x, y)
        local d, lx, ly, id = env.where(x, y)
        if not (d and id) then return nil end
        return lx, ly, id
      end
      local function liftOf(o) return o and o.g and Relief and Relief.centre(o.g) / 16 or 0 end
      local function againstRock(x, y, part)
        local lx, ly, id = placeOf(x, y)
        if not lx then return false end
        local L = World and World.layout(id)
        local r = L and World.roles(L)
        local function roleAt(dy)
          if not r or ly - dy < 0 then return nil end
          local okR, role = pcall(r.role, lx, ly - dy)
          return okR and role or nil
        end
        local large = part ~= Trees.SMALL and part ~= Trees.GRASS
        local lift = liftOf(grid.at(x, y))
        local function higher(dy)
          local nx, ny, nid = placeOf(x, y - dy)
          if not (nx and nid == id and ny == ly - dy) then return false end
          return liftOf(grid.at(x, y - dy)) > lift + 0.25
        end
        if part == Trees.HUGE then
          for dy = 1, 3 do
            local role = roleAt(dy)
            if role == "cliff" or role == "shelf" or higher(dy) then return true end
          end
          return false
        end
        local behind, over = roleAt(2), roleAt(1)
        if behind == "cliff" or behind == "shelf" then return true end
        if large and (over == "cliff" or over == "shelf") then return true end
        if higher(1) then return true end
        return large and higher(2)
      end
      for j = 0, grid.h - 1 do
        for i = 0, grid.w - 1 do
          local c = grid.rows[j][i]
          if c.pair and c.mid and c.kind ~= "void" and not c.border and not c.model then
            local sec, general = Trees.tilesets(c.pair)
            if general then
              local part = Trees.part(sec, c.mid)
              -- (tall grass: its tuft stands on level ground only - not a slope, a relief's cut or
              -- a sign's cell (VoxelMesh_TuftAt) - its floor laid under it, where the pair has it)
              local tf, fl
              if not part then tf, fl = Trees.tuft(sec, Trees.groundMetatile(sec, c.mid)) end
              local ps = tf and pixelSource(NativeTileset, c.pair)
              if ps and ps.ts.midToSlot[fl] and not (c.sign or c.groundMid) then
                local level
                if c.lifted then
                  local L = c.rmap and c.rmap.L
                  level = L ~= nil and not c.slope and not c.markCut and not (L.cuts and L.cuts[c.ly * L.w + c.lx])
                else
                  level = not c.up
                end
                if level then
                  c.tuft, c.tuftFloor = tf, fl
                  treeTally.tufts = treeTally.tufts + 1
                end
              end
              local top
              if part and part ~= Trees.GRASS then
                top = part == Trees.SMALL and 1.8 or 2.4
              elseif Trees.groundMetatile(sec, c.mid) ~= c.mid then
                top = 2.4
              end
              if top and top > (c.top or 0) then c.top = top end
              if part then
                -- (a secondary tileset's General-like tree has its crown row as a part too: it
                -- leans as its trunk row does, and its card stands at the trunk row's lift)
                local ty, tc = c.cy, c
                if (part == 0 or part == 1) and Trees.secondaryLarge and Trees.secondaryLarge(sec, c.mid) then
                  local below = grid.at(c.cx, c.cy + 1)
                  if below and below.pair == c.pair and Trees.part(sec, below.mid) == part + 2 then
                    ty, tc = c.cy + 1, below
                  end
                end
                c.treeCrownDy = tc ~= c and (tc.dy or 0) - (c.dy or 0) or nil
                local rock = againstRock(c.cx, ty, part)
                local pcol, prow, pw, kind = Trees.partCell(part)
                -- (for the stage search: the tree's foot row, where it stands - built off its
                -- drawing, a tree stands on its trunk row's southern edge, its crown over it)
                local S = kind and kind > 0 and Trees.species and Trees.species[kind]
                c.treeFoot = part == Trees.SMALL or part == Trees.HUGE or (prow ~= nil and prow == ((S and S.rows) or 2) - 1)
                if part == Trees.HUGE then
                  -- (a 3x3 tree is one: its columns alike - three, or four for one half a cell over)
                  local slice = Trees.hugeSlice(sec, c.mid) or 0
                  local _, _, id = placeOf(c.cx, c.cy)
                  for ox = c.cx - math.floor((slice + 8) / 16), c.cx + math.floor((47 - slice) / 16) do
                    if not rock and ox ~= c.cx then
                      local _, _, oid = placeOf(ox, c.cy)
                      if id and oid == id then rock = againstRock(ox, c.cy, part) end
                    end
                  end
                elseif not rock and (prow == 1 or ty ~= c.cy) then
                  -- (the trunk row's next cell of the same tree)
                  local ox = pcol + 1 < pw and c.cx + 1 or c.cx - 1
                  local _, _, id = placeOf(c.cx, ty)
                  local _, _, oid = placeOf(ox, ty)
                  if id and oid == id then rock = againstRock(ox, ty, part) end
                end
                c.treeRock = rock
                local _, _, decal = Trees.groundArt(sec, c.mid, part)
                if Relief and c.g and c.rmap and c.rmap.L and not decal and Trees.laysGround(sec, c.mid) then
                  local L = c.rmap.L
                  c.treeGround = Relief.treeGround(c.g, L.cuts and L.cuts[c.ly * L.w + c.lx])
                end
                -- (the workshop's mark for this tree's cell, src/scene/tune.lua)
                if deps.Tune and deps.Tune.hasMarks(famGame) then
                  local lx, ly, id = placeOf(c.cx, c.cy)
                  c.treeMark = id and deps.Tune.markAt(famGame, id, lx, ly) or nil
                end
                -- (for the stage search, the crown's cards as render.lua stands them: leant back,
                -- a small tree's crown over the row north of its trunk; Kanto's trees stand on
                -- their foot rows' cards, c.treeFoot)
                if not Trees.kanto and part ~= Trees.GRASS then
                  local cards, dy = {}, c.dy or 0
                  Trees.emit(function(a, _, cc, _, _, _, _, _, what)
                    -- (corners: a the top west, cc the foot east; lifted and shifted with the cell)
                    if what == "card" then
                      cards[#cards + 1] = { a[1], cc[1], cc[3] + dy, cc[2] + dy, a[3] + dy, a[2] + dy }
                    end
                  end, sec, c.mid, c.cx, c.cy, part, function(x, y)
                    local o = grid.at(x, y)
                    if not o then return false, true end
                    if o.pair ~= c.pair then return false end
                    return Trees.part(sec, o.mid)
                  end, { rock = rock, noGround = true, mark = c.treeMark, crownDy = c.treeCrownDy })
                  c.treeCards = #cards > 0 and cards or false
                end
                treeTally.cells = treeTally.cells + 1
                if rock then treeTally.steep = treeTally.steep + 1 end
                if c.treeGround then
                  treeTally[c.treeGround] = treeTally[c.treeGround] + 1
                  if #treeTally < 8 then treeTally[#treeTally + 1] = ("%d,%d:%s"):format(c.cx, c.cy, c.treeGround) end
                end
              end
            end
          end
        end
        slice("trees' cells")
      end
    end
    -- the rest of ReadCell's heights, by VoxelWorld_ClassifyTile's shape (a tree's cell is flat
    -- to it, so these never raise one): a signpost 1 tile, a counter or a machine (a PC, a
    -- television, a cable box) 0.8 - whatever model stands there; and each cell's shape
    -- (cell.furniture: "counter", "machine"), for the cells no model covers
    do
      local MBs = req("src.core.game3.mb")
      -- (BehaviorShape: COUNTER, else FURNITURE - a machine)
      local machines = {}
      for _, name in ipairs({ "COUNTER", "PC", "SECRET_BASE_PC", "PLAYER_ROOM_PC_ON", "SECRET_BASE_REGISTER_PC",
                              "TELEVISION", "CABLE_BOX_RESULTS_1" }) do
        local v = MBs and MBs.id(name)
        if v then machines[v] = name == "COUNTER" and "counter" or "machine" end
      end
      local signAt = {}
      for _, s in ipairs(signs) do signAt[s.cell] = true end
      local function treeCell(c)
        if not (Trees and env.trees and c.pair and c.mid) then return false end
        local sec, general = Trees.tilesets(c.pair)
        return general and (Trees.part(sec, c.mid) ~= nil or Trees.groundMetatile(sec, c.mid) ~= c.mid)
      end
      for j = 0, grid.h - 1 do
        for i = 0, grid.w - 1 do
          local c = grid.rows[j][i]
          if c.pair and c.kind ~= "void" and not c.border and not treeCell(c) then
            local shape = not signAt[c] and machines[tonumber(c.beh) or -1] or nil
            local top = signAt[c] and 1.0 or (shape and 0.8) or nil
            if top and top > (c.top or 0) then c.top = top end
            -- (where no model covers it, render.lua stands it up: EmitTile)
            c.furniture = shape
          end
        end
      end
    end
    hd.stats.sceneTrees = ("%d cells, %d steeper, ground on rock %d, on a slope %d (%s), %d tufts"):format(treeTally.cells,
      treeTally.steep, treeTally.rock, treeTally.slope, table.concat(treeTally, " "), treeTally.tufts)
    -- (indoors: a room's black filler past its walls, unmodelled and never walked on, is left out
    -- of the floor (cell.blank, render.lua), so the room's fill shows there. The stage still takes
    -- it as the blocked ground it is: Mossdeep's gym, black between its paths, still fits)
    if env.indoor then
      local tilesOf, blank = tilesFor(NativeTileset), 0
      for j = 0, grid.h - 1 do
        for i = 0, grid.w - 1 do
          local c = grid.rows[j][i]
          if c.kind == "blocked" and c.pair and c.mid and not (c.model or c.up or c.sign or c.border) then
            local t = tilesOf(c.pair)
            local okB, isBlank = pcall(function() return t and t.blank and t.blank(c.groundMid or c.mid) end)
            if okB and isBlank then
              c.blank = true
              blank = blank + 1
            end
          end
        end
      end
      hd.stats.sceneBlank = blank
    end
    local stage = spotStage or Stage.search(Camera, grid, {
      player = { cx = px, cy = py }, want = want, feet = Scene.FEET, sprites = Scene.SPRITES,
      -- (a double battle: its four spots checked where its Pokemon stand)
      spots = st.double == true and Scene.DOUBLE_SPOTS or nil,
      -- (a room's or a cave's void, past its edges: counted, and an open spot looked for further)
      void = env.walled or env.indoor,
    })
    -- (a fair stage always fits: Stage.tier; else the old floor)
    if not stage or (stage.tier < 3 and stage.score < Stage.FLOOR) then return nil, "no stage" end
    -- (drawn in another mod's world, Scene.forBattle's stageOnly: where the battle stands and how
    -- the camera comes to it, none of our light, vertices or meshes - Scene.render draws nothing)
    if stageOnly then
      phase("stage")
      hd.stats.scenePhases = table.concat(phases, ", ")
      shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
      return {
        key = key, stageOnly = true, ox = px, oz = py, stage = stage, want = want, cards = 0,
        from = Camera.pose(px + 0.5, py + 0.5, Camera.FIELD_PITCH, Camera.FIELD_DIST),
        to = Camera.pose(stage.tx, stage.tz + (stage.ty or 0), nil, nil, stage.ty),
        progress = 0, frames = 0, walled = env.walled, indoor = env.indoor, frameH = grid.frameH,
        shadows = shadows, live = {}, grid = grid, where = env.where, game = famGame,
      }
    end
    local cards = 0
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.up and not c.model then cards = cards + 1 end
      end
    end
    phase("stage")
    -- (the sun: src/scene/lighting.lua, every face lit as Emerald 3DS lights it)
    local okLt, light = pcall(sceneLighting, grid, env, maps, signs)
    if not okLt then hd.stats.sceneLightError, light = tostring(light), nil else hd.stats.sceneLightError = nil end
    phase("light")
    slice("light")
    -- (Kanto's trees in less detail the further they stand from the battle: Trees.DETAIL)
    if Trees then Trees.detailAt = { stage.tx, stage.tz } end
    local VR = Scene.VIEW_RANGE
    local range = VR and { VR[2] + Scene.VIEW_MARGIN, px + 0.5, py + 0.5, stage.tx, stage.tz } or nil
    local okV, lists = pcall(Render.vertices, grid, tilesFor(NativeTileset), px, py,
      { Trees = Trees, image = treesArt(NativeTileset, grid), outdoor = env.trees == true },
      { Buildings = Buildings, placements = placed, solids = solidColours() }, light, range,
      preSlice and function() slice("vertices") end)
    if Trees then Trees.detailAt = nil end
    if not okV then error(lists, 0) end
    phase("vertices")
    slice("vertices")
    if lists.skirts and hd.stats.sceneRelief then
      local k = lists.skirts
      hd.stats.sceneRelief = hd.stats.sceneRelief .. ("; skirts: belt %d, seam %d, gap %d (%s)"):format(k.belt, k.seam, k.gap,
        table.concat(k.cells, " "))
    end
    -- the signs' solids, from one texture of their drawings (16 x 32 each)
    if #signs > 0 then
      local src = {}
      local image = imageOf(16 * #signs, 32, function(data)
        for k, s in ipairs(signs) do
          local ps = pixelSource(NativeTileset, s.cell.pair)
          if ps then
            local ox0 = (k - 1) * 16
            for y = 0, 15 do
              for x = 0, 15 do
                if s.head then
                  local r, g, b, a = ps.over(grid.at(s.cell.cx, s.cell.cy - 1).mid, x, y)
                  if a and a > 0.5 then data:setPixel(ox0 + x, y, r, g, b, 1) end
                end
                local r, g, b, a = ps.over(s.cell.mid, x, y)
                if not (a and a > 0.5) then r, g, b, a = ps.under(s.cell.mid, x, y) end
                if r then data:setPixel(ox0 + x, 16 + y, r, g, b, 1) end
              end
            end
          end
          src[k] = ps
        end
      end)
      if image then
        local l = {}
        lists.models[image] = l
        for k, s in ipairs(signs) do
          local mask, n, row0 = {}, 16, 16
          if s.head then
            for y = 0, 15 do mask[y], mask[16 + y] = s.head[y], s.rows[y] end
            n, row0 = 32, 0
          else
            for y = 0, 15 do mask[y] = s.rows[y] end
          end
          local sdy = s.cell.dy or 0
          local wx, wz = s.cell.cx - px, s.cell.cy - py - (s.head and 1 or 0) + sdy
          -- (lit as one object, voxel_sign.c VoxelSign_Emit: its one sample, times each face's
          -- turn to the sun while the sample is in it)
          local LT = light and light.L
          local constant = LT and LT.sample(wx + 0.5 + px, sdy + 0.5 + light.H, wz + 0.5 + py + light.H)
          local quadV = {}
          local top = Signs.emit(mask, n, function(x, y, z, u, v, shade)
            local vt = { wx + x, y + sdy, wz + z, ((k - 1) * 16 + u) / (16 * #signs), (row0 + v) / 32,
                         shade, shade, shade, 1 }
            if not LT then l[#l + 1] = vt; return end
            quadV[#quadV + 1] = vt
            if #quadV == 6 then
              local A, B, C = quadV[1], quadV[2], quadV[3]
              local ux, uy, uz = B[1] - A[1], B[2] - A[2], B[3] - A[3]
              local vx, vy, vz = C[1] - A[1], C[2] - A[2], C[3] - A[3]
              local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
              if ny < 0 then nx, ny, nz = -nx, -ny, -nz end
              local lit = constant > LT.ambient + 0.01 and constant * LT.face(nx, ny, nz) or constant
              for _, q in ipairs(quadV) do
                local sh = q[6] * lit
                q[6], q[7], q[8] = sh, sh, sh
                l[#l + 1] = q
              end
              quadV = {}
            end
          end)
          s.cell.top = top
        end
      end
    end
    phase("sign art")
    if R then
      local okE, image, l = pcall(emitRelief, grid, R, NativeTileset, px, py, light)
      if okE and image then
        lists.models[image] = l
      elseif not okE then
        hd.stats.sceneReliefError = tostring(image)
      end
    end
    local live = {}
    for _, md in ipairs(liveModels) do
      if md.image and lists.models[md.image] then md._liveFrame = nil; live[#live + 1] = md end
    end
    -- (models whose texels follow a tile animation, in this scene)
    hd.stats.sceneLive = #live
    phase("relief art")
    slice("relief art")
    -- (the scene's vertices by layer: what its build and upload cost scale with)
    do
      local parts = {}
      for _, layer in ipairs({ "lower", "upper", "trees", "models", "tufts" }) do
        local n, k = 0, 0
        for _, l in pairs(lists[layer] or {}) do n, k = n + #l, k + 1 end
        parts[#parts + 1] = ("%s %d/%d"):format(layer, n, k)
      end
      hd.stats.sceneVerts = table.concat(parts, ", ") .. ("; past the view's reach %d"):format(lists.dropped or 0)
    end
    local meshes = Render.meshes(G, lists, preSlice and function() slice("meshes") end or nil)
    phase("render")
    hd.stats.scenePhases = table.concat(phases, ", ")
    if not meshes or #meshes == 0 then return nil, "no meshes" end
    shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
    local indoor = env.indoor
    -- (a stand-in shown outdoors, the battle's wallpaper an indoor one: the outdoor sky)
    local haze = indoor and Scene.HAZE.indoor or (not env.outdoor and topColour(wallpaper)) or Scene.HAZE.outdoor
    local made = {
      key = key, meshes = meshes, ox = px, oz = py, stage = stage, want = want, cards = cards,
      -- (the view's reach in mesh units: Render.draw's uRange)
      range = Scene.VIEW_RANGE and { Scene.VIEW_RANGE[1], Scene.VIEW_RANGE[2], 0.5, 0.5,
        stage.tx - px, stage.tz - py } or nil,
      from = Camera.pose(px + 0.5, py + 0.5, Camera.FIELD_PITCH, Camera.FIELD_DIST),
      -- (on lifted ground: as high as it, and as far south again, src/scene/relief.lua)
      to = Camera.pose(stage.tx, stage.tz + (stage.ty or 0), nil, nil, stage.ty),
      progress = 0, frames = 0, haze = haze, fog = indoor and Scene.FOG.indoor or Scene.FOG.outdoor,
      -- (Emerald 3DS's indoor, no haze: MAP_TYPE_INDOOR or SECRET_BASE; a cave's fog goes dark)
      walled = env.walled, cave = not env.outdoor and tonumber(env.def and env.def.mapType) == 4, frameH = grid.frameH,
      indoor = indoor,
      -- (its haze off the battle's wallpaper, where it takes it: a kept scene's each battle)
      hazeOff = not indoor and not env.outdoor,
      shadows = shadows, live = live,
      -- (for the Scene Workshop, tests/drivers/workshop.lua: what stands where, and each cell's map)
      grid = grid, where = env.where, game = famGame, spot = spot,
    }
    -- (built ahead: here it waits for the battle - its scene drawn once meanwhile, Scene.warmDraw
    -- - and is kept if the battle's ground is the one guessed; its haze then off the battle's
    -- wallpaper, where it takes it)
    -- (built a slice at a time - ahead of a battle, or while the player stands about: the light's
    -- dapple pattern, made once a session, here a stretch at a time before the scene's first draw
    -- asks it whole)
    slice("made")
    if preSlice and Scene._dappleImage then pcall(Scene._dappleImage) end
    if early then
      local real
      real, wallpaper = coroutine.yield("ready", made)
      local same = type(real) == "table" and (real.double == true) == (st.double == true)
      if same and spot then
        same = Scene.spotNow(real) == spot
      elseif same then
        local w = wantOf(real, grid)
        same = w.player == want.player and w.enemy == want.enemy
      end
      if not same then return nil, "guessed wrong" end
      if not indoor and not env.outdoor then made.haze = topColour(wallpaper) or Scene.HAZE.outdoor end
    end
    return made
  end

  -- the worlds mods give battles, by terrain key (Scene.setWorld): { sky, ground (a colour) or
  -- groundImage, haze, tint, art = our copies of their pictures, made as first drawn }
  Scene.worlds = {}

  local function colour3(c)
    if type(c) ~= "table" then return nil end
    local r, g, b = tonumber(c[1] or c.r), tonumber(c[2] or c.g), tonumber(c[3] or c.b)
    if not (r and g and b) then return nil end
    local function clamp(v) return math.max(0, math.min(1, v)) end
    return { clamp(r), clamp(g), clamp(b) }
  end
  local function isTexture(v)
    if type(v) ~= "userdata" and type(v) ~= "table" then return false end
    local ok, yes = pcall(function() return v:typeOf("Texture") end)
    return ok and yes == true
  end

  --- Give the battles whose terrain key is `key` a world of the caller's in place of the map
  --- (Battle Scene: Overworld on): spec = { sky = Image (behind the world, turning with the
  --- camera), ground = { r, g, b } or Image (the floor, a picture tiled), haze = { r, g, b } (what
  --- the floor fades into, the colour the sky picture should meet it in), light = { r, g, b }
  --- (optional: the floor's and props' tint), props = { { image = Image (its foot at the bottom
  --- middle, straight alpha), x, z, h = tiles (WORLD_PROP_LEAN's note), shadow = false (none) } }
  --- (optional), wallpaper = Image (optional: framed as the terrain's 256 x 160 wallpaper, larger:
  --- drawn in its place, sharp, when Battle Scene is off) }. nil spec: the key's world taken
  --- away. A battle already shown keeps the world it was built with. Returns true, or false and
  --- why.
  function Scene.setWorld(key, spec)
    if type(key) ~= "string" or key == "" then return false, "key must be a string" end
    if spec == nil then
      Scene.worlds[key] = nil
      return true
    end
    if type(spec) ~= "table" then return false, "spec must be a table" end
    if not isTexture(spec.sky) then return false, "sky must be an Image" end
    local haze = colour3(spec.haze)
    if not haze then return false, "haze must be { r, g, b }" end
    local w = { sky = spec.sky, haze = haze, art = {} }
    if isTexture(spec.ground) then
      w.groundImage = spec.ground
    else
      w.ground = colour3(spec.ground)
      if not w.ground then return false, "ground must be { r, g, b } or an Image" end
    end
    if spec.light ~= nil then
      w.tint = colour3(spec.light)
      if not w.tint then return false, "light must be { r, g, b }" end
    end
    if spec.props ~= nil then
      if type(spec.props) ~= "table" then return false, "props must be a list" end
      local list, R, TALL = {}, Scene.WORLD_REACH, Scene.WORLD_PROP_TALLEST
      for i, pr in ipairs(spec.props) do
        if i > Scene.WORLD_PROPS_MAX then return false, ("at most %d props"):format(Scene.WORLD_PROPS_MAX) end
        if type(pr) ~= "table" or not isTexture(pr.image) then return false, ("props[%d].image must be an Image"):format(i) end
        local x, z, h = tonumber(pr.x), tonumber(pr.z), tonumber(pr.h)
        if not (x and z and math.abs(x) <= R and math.abs(z) <= R) then
          return false, ("props[%d] needs x and z within %d tiles"):format(i, R)
        end
        if not (h and h > 0 and h <= TALL) then return false, ("props[%d].h must be above 0, at most %d"):format(i, TALL) end
        -- (z away from the camera: the world's north, its z falling)
        list[i] = { image = pr.image, x = x, z = -z, h = h, shadow = pr.shadow ~= false }
      end
      w.props = #list > 0 and list or nil
    end
    if spec.wallpaper ~= nil then
      if not isTexture(spec.wallpaper) then return false, "wallpaper must be an Image" end
      w.wallpaper = spec.wallpaper
    end
    w.art.props = {}
    Scene.worlds[key] = w
    return true
  end

  -- our own copy of a mod's picture (drawn into a canvas of ours and read back): filtered
  -- smoothly, wrapping as asked, theirs left as it is; nil where it cannot be made
  local function ownCopy(img, wrap)
    local w, h = img:getDimensions()
    local okC, c = pcall(G.newCanvas, w, h, { dpiscale = 1 })
    if not (okC and c) then return nil end
    G.push("all")
    G.setCanvas(c)
    G.origin()
    G.setScissor()
    G.setShader()
    G.setDepthMode()
    G.clear(0, 0, 0, 0)
    -- (copied as it is: straight alpha stays straight, a prop's edge not darkened)
    G.setBlendMode("replace", "premultiplied")
    G.setColor(1, 1, 1, 1)
    G.draw(img, 0, 0)
    G.pop()
    local okD, data = pcall(c.newImageData, c)
    if c.release then pcall(c.release, c) end
    if not okD then return nil end
    local okI, im = pcall(G.newImage, data)
    if not okI then return nil end
    im:setFilter("linear", "linear")
    if wrap then im:setWrap("repeat", "repeat") end
    return im
  end

  -- a plain floor's picture: its colour in soft streaks that tile (64 x 64, repeating)
  local function floorArt(c)
    local N, k, two = 64, Scene.WORLD_GRAIN, 2 * math.pi
    local img = imageOf(N, N, function(data)
      for y = 0, N - 1 do
        for x = 0, N - 1 do
          local u, v = x / N, y / N
          local n = 0.55 * math.sin(two * (u + 2 * v)) + 0.30 * math.sin(two * (3 * u - v) + 1.3)
            + 0.15 * math.sin(two * (5 * u + 4 * v) + 2.1)
          local f = 1 + k * n
          data:setPixel(x, y, math.min(1, c[1] * f), math.min(1, c[2] * f), math.min(1, c[3] * f), 1)
        end
      end
    end)
    if not img then return nil end
    img:setFilter("linear", "linear")
    img:setWrap("repeat", "repeat")
    return img
  end

  -- a prop's soft shadow: a disc darkest in its middle, fading to nothing at its rim (made once)
  local propDisc
  local function softDisc()
    if propDisc == nil then
      local N, a0 = 64, Scene.SHADOW_ALPHA
      propDisc = imageOf(N, N, function(data)
        for y = 0, N - 1 do
          for x = 0, N - 1 do
            local dx, dy = (x + 0.5) / N * 2 - 1, (y + 0.5) / N * 2 - 1
            local r2 = dx * dx + dy * dy
            local a = r2 < 1 and a0 * (1 - r2) ^ 1.5 or 0
            data:setPixel(x, y, 0.05, 0.06, 0.12, a)
          end
        end
      end) or false
      if propDisc then propDisc:setFilter("linear", "linear") end
    end
    return propDisc or nil
  end

  -- a world's props as meshes (WORLD_PROP_LEAN's note): their shadows' (one, laid flat on the
  -- floor) and the cards', one a picture, each card's corners set by Render.faceCards as the
  -- camera turns. Appended to `meshes`; returns how many cards stand
  local function propMeshes(w, meshes)
    local soft, groups, order, cards = {}, {}, {}, 0
    for _, pr in ipairs(w.props) do
      local iw, ih = pr.image:getDimensions()
      if iw > 0 and ih > 0 then
        local g = groups[pr.image]
        if not g then
          g = {}
          groups[pr.image], order[#order + 1] = g, pr.image
        end
        local len = pr.h / math.cos(Scene.WORLD_PROP_LEAN)
        local wd = len * iw / ih
        g[#g + 1] = { pr.x, pr.z, pr.h, wd }
        if pr.shadow then
          local rx = math.max(0.3, wd * Scene.WORLD_PROP_SHADOW[1])
          local rz = math.max(0.15, wd * Scene.WORLD_PROP_SHADOW[2])
          local x0, x1, z0, z1, y = pr.x - rx, pr.x + rx, pr.z - rz, pr.z + rz, 0.02
          local function v(x, z, u, t) soft[#soft + 1] = { x, y, z, u, t, 1, 1, 1, 1, 0 } end
          v(x0, z0, 0, 0); v(x1, z0, 1, 0); v(x1, z1, 1, 1)
          v(x0, z0, 0, 0); v(x1, z1, 1, 1); v(x0, z1, 0, 1)
        end
      end
    end
    local disc = #soft > 0 and softDisc()
    if disc then
      local okS, sm = pcall(G.newMesh, Render.FORMAT, soft, "triangles", "static")
      if okS and sm then
        sm:setTexture(disc)
        meshes[#meshes + 1] = { mesh = sm, image = disc, layer = "propShadows" }
      end
    end
    local rest = Camera.pose(0, 0)
    for _, img in ipairs(order) do
      local g, list = groups[img], {}
      for i = 1, #g * 6 do list[i] = { 0, 0, 0, 0, 0, 1, 1, 1, 1, 0 } end
      local okP, pm = pcall(G.newMesh, Render.FORMAT, list, "triangles", "dynamic")
      if okP and pm then
        -- (the mod's picture until our copy is made, as it is first drawn: Scene.render)
        local tex = w.art.props[img] or img
        pm:setTexture(tex)
        local m = { mesh = pm, image = tex, src = img, layer = "props", cards = g, lean = Scene.WORLD_PROP_LEAN }
        Render.faceCards(m, Camera, rest)
        meshes[#meshes + 1] = m
        cards = cards + #g
      end
    end
    return cards
  end

  -- the scene of a mod's world (Scene.worlds): its floor about the stage at (0, 0), the camera
  -- gliding down onto it from overhead as it does onto the map; its props standing on it
  local function buildWorld(key, w)
    local tex = w.ground and (w.art.floor or floorArt(w.ground))
    if w.ground then
      if not tex then return nil, "no floor art" end
      w.art.floor = tex
    else
      -- (a picture: our copy, made as it is first drawn; until then a plain floor in the haze)
      tex = w.art.groundImage or w.art.hazeFloor or floorArt(w.haze)
      w.art.hazeFloor = w.art.hazeFloor or tex
    end
    local list, R, S, T = {}, Scene.WORLD_REACH, Scene.WORLD_STEP, Scene.WORLD_TILE
    local function v(x, z) list[#list + 1] = { x, 0, z, x / T, z / T, 1, 1, 1, 1, 0 } end
    for z = -R, R - S, S do
      for x = -R, R - S, S do
        v(x, z); v(x + S, z); v(x + S, z + S)
        v(x, z); v(x + S, z + S); v(x, z + S)
      end
    end
    local okM, mesh = pcall(G.newMesh, Render.FORMAT, list, "triangles", "static")
    if not (okM and mesh) then return nil, "no mesh" end
    mesh:setTexture(tex)
    shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
    local haze = { w.haze[1], w.haze[2], w.haze[3] }
    local meshes = { { mesh = mesh, image = tex, layer = "world" } }
    local cards = w.props and propMeshes(w, meshes) or 0
    return {
      key = key, world = w, meshes = meshes, ox = 0, oz = 0,
      stage = { tx = 0, tz = 0, ty = 0, tier = 3, score = 0 },
      from = Camera.pose(0, 0, Camera.FIELD_PITCH, Camera.FIELD_DIST), to = Camera.pose(0, 0),
      progress = 0, frames = 0, haze = haze, fog = Scene.FOG.outdoor, shadows = shadows, live = {},
      dissolve = Scene.WORLD_DISSOLVE, propFog = Scene.WORLD_PROP_FOG, propMist = Scene.WORLD_PROP_MIST,
      tint = w.tint, cards = cards,
    }
  end

  --- The scene for this battle state (built on first ask), or nil: the battle keeps its
  --- wallpaper. `key` the battle's terrain sheet, `wallpaper` its image (its sky colour). A key a
  --- mod gave a world (Scene.setWorld) is built as that world, not the map. `stageOnly`: the
  --- battle drawn in another mod's world (src/scene/papermon.lua) - only the stage and the
  --- camera's poses are made (scene.stageOnly, no meshes). It holds for the battle state's scene.
  -- ── the battle built ahead, through its transition ──
  -- A wild or trainer battle opens with its transition (the swirl, about 1.5 s). From its first
  -- frames the battle's world is built a slice a frame (Scene.PRE_SLICE seconds of work, from the
  -- frame hook: main.lua's onFrame, the warm-up waiting meanwhile), up to the stage search, which
  -- waits for the battle itself; the battle then finishes it (forBattle): its stage, light and
  -- meshes. Only where the player still stands as when it began (map, cell, facing, surfing); a
  -- mod's battle world, a stage-only build or an error and it is dropped, the battle built as
  -- ever. Scene.preWanted() (main.lua): not while Papermon's field is on. Scene.noAhead (dev):
  -- never.
  Scene.PRE_SLICE = 0.008
  local pre
  local function standKey()
    local Player, Runtime = req("src.core.game3.player"), req("src.core.game3.runtime")
    local sess = Runtime and Runtime.getSession and Runtime.getSession()
    if not (Player and sess) then return nil end
    local px, py = Player.cellX, Player.cellY
    if Player.moving and Player.targetX then px, py = Player.targetX, Player.targetY end
    return ("%s:%s:%s:%s:%s"):format(tostring(sess.map), tostring(px), tostring(py), tostring(Player.facing),
      tostring(Player.surfing == true))
  end
  local function resume(p, ...)
    local ok, tag, a, b = coroutine.resume(p.co, ...)
    if not ok then p.failed = tostring(tag); return false end
    p.tag, p.made, p.why = tag, a, b
    return true
  end
  -- ── the spot's scene built while the player walks, and kept ──
  -- With the battle spots (src/scene/spots.lua), the scene a battle here would have is known
  -- before any battle comes: the nearest spot's. While the player walks it is built a small slice
  -- a frame (Scene.WALK_SLICE) and kept; a battle at that spot takes a copy of it (its own
  -- progress, frames, haze) - nothing built through its transition, and the same scene for every
  -- battle there. Kept until a spot further on is built; checked against the map at each battle
  -- (its window's hash: a tree cut there since, built again). Scene.WALK_AHEAD (dev): false, never.
  Scene.WALK_SLICE = 0.002
  Scene.SLOW_LOG = 0.03
  Scene.WALK_AHEAD = true
  -- (frames the player stands still before it builds)
  Scene.WALK_STILL = 8
  -- { spot, scene, warmed } or nil
  Scene._kept = nil
  -- (in one table, the scene's: the module's locals are at Lua's limit)
  Scene._keptK = {}
  do
    -- (the last answer for a wild battle, by where the player stands)
    local spotNowAt, spotNowWas = nil, nil
    --- The spot a battle `st` (nil: a wild one) would stand at now - its class off the player's
    --- cell and the one ahead, as the live search would ask it - and the cell of the battle's map
    --- it was searched from; nil where none is (no file, none near, a double battle, a map battled
    --- on another, diving, Scene.noSpots).
    function Scene.spotNow(st, far)
      -- (a double battle searches its own four's ground, but in another mod's world: no search there)
      if Scene.noSpots or (st and st.double == true and not far) or (not far and standIn()) then return nil end
      local Player, Profile = req("src.core.game3.player"), req("src.core.game3.profile")
      -- (diving: the seabed has no spots - its battles search as ever)
      if not (Player and Profile) or Player.underwater then return nil end
      local okV, gameId = pcall(function() return Profile.active().id end)
      local SpotK = Scene._spotK
      local T = okV and SpotK.table(gameId)
      if not T then return nil end
      local wild = st == nil or (st.trainerId == nil)
      local k = wild and not far and standKey() or nil
      if k and k == spotNowAt then return spotNowWas[1], spotNowWas[2], spotNowWas[3] end
      local env = engineEnv(nil)
      if not env then return nil end
      local px, py = tonumber(Player.cellX) or 0, tonumber(Player.cellY) or 0
      if Player.moving and Player.targetX then px, py = Player.targetX, Player.targetY end
      local d = AHEAD[tostring(Player.facing)] or AHEAD.up
      local probe = Cells.build(env, px - 1, py - 1, 3, 3)
      local here, ahead = probe.at(px, py), probe.at(px + d[1], py + d[2])
      local hereKind = here and STAND[here.kind] and here.kind or nil
      local aheadKind = ahead and STAND[ahead.kind] and ahead.kind or nil
      local want = { player = Player.surfing and "water" or hereKind }
      if Player.surfing then
        want.enemy = "water"
      elseif st and st.trainerId ~= nil then
        want.enemy = aheadKind
      elseif hereKind ~= "grass" and aheadKind == "water" then
        want.enemy = "water"
      else
        want.enemy = hereKind
      end
      local class = SpotK.Spots.classOf(want, Player.surfing)
      local s, sx, sy
      if class == "land" and st and st.double == true then s, sx, sy = SpotK.near(T, env, px, py, "double", far) end
      if not s then s, sx, sy = SpotK.near(T, env, px, py, class, far) end
      if k then spotNowAt, spotNowWas = k, { s, sx, sy } end
      return s, sx, sy
    end
    -- whether the kept scene still stands as the map draws it now (its window's hash)
    local function keptHolds(kept)
      local env = engineEnv(nil)
      local s = kept.scene
      if not (env and s and s.grid) then return false end
      local g = s.grid
      local x0, y0 = g.rows[0][0].cx, g.rows[0][0].cy
      return Scene._spotK.Spots.hashWith(g.w, g.h, function(i, j) return (env.mid(x0 + i, y0 + j)) end) == kept.spot.hash
    end
    -- a battle's own copy of the kept scene
    local function keptCopy(kept, key, wallpaper)
      local c = {}
      for k, v in pairs(kept.scene) do c[k] = v end
      c.progress, c.landed, c.frames, c.key, c.keptCopy = 0, nil, 0, key, true
      c.projKept, c.depthKept, c.poseKept, c.look = nil, nil, nil, nil
      if c.hazeOff then c.haze = topColour(wallpaper) or Scene.HAZE.outdoor end
      return c
    end
    local function battleOn()
      local B = req("src.core.game3.battle")
      local ok, on = pcall(function() return B and B.isActive and B.isActive() end)
      return ok and on == true
    end
    Scene._keptK.holds, Scene._keptK.copy, Scene._keptK.battleOn = keptHolds, keptCopy, battleOn
  end
  --- (from the frame hook) Whether the warm-up waits this frame: through a battle's transition,
  --- its world built ahead meanwhile a slice a frame, and through the battle's swoop
  --- (Scene.INTRO_HOLD seconds past its last frame drawn, Scene.render), a model read a frame
  --- making it stutter.
  Scene.INTRO_HOLD = 0.5
  --- Whether the battle's swoop is on (or ended under Scene.INTRO_HOLD seconds ago).
  function Scene.swooping()
    local clock = love and love.timer and love.timer.getTime or os.clock
    return Scene.introAt ~= nil and clock() - Scene.introAt < Scene.INTRO_HOLD
  end
  --- (from each renderer: ours, Papermon's, SuperVoxel69's) Scene `s` drawn this frame: its swoop
  --- noted while it runs (Scene.swooping).
  function Scene.noteSwoop(s)
    if type(s) == "table" and s.landed == false then
      local clock = love and love.timer and love.timer.getTime or os.clock
      Scene.introAt = clock()
    end
  end
  --- The engine's warm queue (src/core/game3/warm.lua) is held through the swoop too: its jobs run
  --- whole, one a frame past its 2 ms budget, and battle.started queues a dozen (WoobleDex's move
  --- sounds, decoded and made stereo a sample at a time; the engine's sound effects baked), each
  --- 5-15 ms with the JIT off on a PC and more on a handheld: the swoop stuttered through them.
  --- They run once it has landed (a sound wanted sooner is made when it plays, as without them).
  Scene.HOLD_ENGINE_WARM = true
  function Scene.holdEngineWarm()
    local W = req("src.core.game3.warm")
    if type(W) ~= "table" or type(W.step) ~= "function" or W.woobleHeld then return false end
    local step = W.step
    W.step = function(...)
      if Scene.HOLD_ENGINE_WARM and Scene.swooping() then return end
      return step(...)
    end
    W.woobleHeld = true
    return true
  end
  --- The garbage of what is built ahead collected bit by bit in the field: past the engine's
  --- ceiling (Game3.stepGC: 256 MB, then twice what is left) it collects in full, a 120-190 ms
  --- frame. TIDY_SEC a frame at most, from TIDY_KB below that ceiling up. A cycle done, the
  --- ceiling is set as the engine sets it after its own: twice what is left (Emerald's world is
  --- some 220 MB in use, so 256 was always met).
  Scene.TIDY_SEC, Scene.TIDY_KB = 0.002, 96 * 1024
  function Scene._tidied(G3)
    if G3.GC_CEILING_KB then G3._gcNextKB = math.max(G3.GC_CEILING_KB, collectgarbage("count") * 2) end
  end
  function Scene._tidy()
    local G3 = req("src.core.Game3")
    local top = type(G3) == "table" and (G3._gcNextKB or G3.GC_CEILING_KB)
    if not (top and Scene.TIDY_SEC > 0) or collectgarbage("count") < top - Scene.TIDY_KB then return false end
    local clock = love and love.timer and love.timer.getTime or os.clock
    local t0 = clock()
    repeat
      if collectgarbage("step", 8) then Scene._tidied(G3); break end
    until clock() - t0 >= Scene.TIDY_SEC
    return true
  end
  --- And in full while a door's or a load's black screen hides it (main.lua's map.entered, via:
  --- not across a border): near that ceiling, and TIDY_NEW_KB made since the last one here.
  Scene.TIDY_NEW_KB = 40 * 1024
  function Scene._tidyHidden(via)
    local G3 = req("src.core.Game3")
    local top = type(G3) == "table" and (G3._gcNextKB or G3.GC_CEILING_KB)
    local kb = collectgarbage("count")
    if not top or via == nil or via == "connection" or Scene.TIDY_SEC <= 0 or kb < top - Scene.TIDY_KB
        or kb < (Scene._tidyLeft or 0) + Scene.TIDY_NEW_KB then return false end
    collectgarbage("collect")
    Scene._tidied(G3)
    Scene._tidyLeft = collectgarbage("count")
    return true
  end
  local warmHeld = false
  function Scene.preStep()
    if not warmHeld then
      warmHeld = true
      pcall(Scene.holdEngineWarm)
    end
    local BT = req("src.core.game3.battle_transition")
    local wanted = Scene.enabled and not Scene.noAhead and not (Scene.preWanted and not Scene.preWanted())
    if not (BT and BT.isActive and BT.isActive() == true) then
      -- (one no battle came for: dropped after a while)
      if pre and not pre.walking then
        pre.idle = (pre.idle or 0) + 1
        if pre.idle > 600 then pre = nil end
      end
      if Scene.swooping() then return true end
      -- (walking: the nearest spot's scene built and kept, a small slice a frame)
      if not (wanted and Scene.WALK_AHEAD) or Scene._keptK.battleOn() then return false end
      Scene._tidy()
      -- (only once the player has stood still a moment: a slice can't always stop at its couple
      -- of milliseconds - a town's art read the first time is tens of them - and a stutter shows
      -- while the map scrolls, or between two steps)
      local Player = req("src.core.game3.player")
      local K = Scene._keptK
      if not Player or Player.moving then K.still = 0; return false end
      K.still = (K.still or 0) + 1
      if K.still < Scene.WALK_STILL then return false end
      local s = Scene.spotNow(nil)
      local kept = Scene._kept
      if not s then return false end
      if kept and kept.spot == s then
        -- (built: drawn once off the screen, its canvases made and shaders compiled - no battle's
        -- transition does it)
        if not kept.warmed then
          kept.warmed = true
          if Scene.warmDraw then pcall(Scene.warmDraw, kept.scene) end
          return true
        end
        return false
      end
      if not (pre and pre.walking and pre.spot == s) then
        pre = { walking = true, spot = s, frames = 0, co = coroutine.create(function()
          return "done", build({}, nil, nil, false, false)
        end) }
      end
      if pre.tag == "done" then
        if pre.made and not pre.failed and pre.made.spot == pre.spot then
          Scene._kept = { spot = pre.spot, scene = pre.made }
          hd.stats.sceneKept = ("%s, built in %d frames"):format(tostring(pre.made.spot and pre.made.spot.class), pre.frames)
        end
        pre = nil
        return false
      end
      if pre.failed then return false end
    else
      -- (the battle guessed: a trainer's if the transition names one, a double if that trainer's
      -- data says so)
      local opts = BT._opts
      local guess = { trainerId = type(opts) == "table" and opts.trainerId or nil }
      if guess.trainerId ~= nil then
        local Trainers = req("src.core.game3.scripting.trainers")
        local okT, t = pcall(function() return Trainers and Trainers.get(guess.trainerId) end)
        guess.double = okT and type(t) == "table" and t.doubleBattle == true or nil
      end
      -- (the spot this battle stands at: its kept scene - nothing to build, drawn once off the
      -- screen if it never was - or its build carried on at the transition's pace)
      local here = wanted and Scene.spotNow(guess) or nil
      local kept = Scene._kept
      if here and kept and kept.spot == here then
        if pre and pre.walking then pre = nil end
        if not kept.warmed then
          kept.warmed = true
          if Scene.warmDraw then pcall(Scene.warmDraw, kept.scene) end
        end
        return true
      end
      if pre and pre.walking then
        if here and pre.spot == here then pre.walking, pre.transition = false, opts else pre = nil end
      end
      if not pre or pre.transition ~= opts then
        pre = nil
        if not wanted then return true end
        local k = standKey()
        if not k then return true end
        pre = { transition = opts, at = k, frames = 0, co = coroutine.create(function()
          return "done", build(guess, nil, nil, false, true)
        end) }
      end
      if pre.failed then return true end
      -- (a spot's build, done: drawn once off the screen, as a battle's built ahead is)
      if pre.tag == "done" then
        if pre.spot and pre.made and not pre.warmed then
          pre.warmed = true
          if Scene.warmDraw then pcall(Scene.warmDraw, pre.made) end
        end
        return true
      end
    end
    -- (built: drawn once, off the screen, the frame after - the canvases made and the shaders
    -- compiled before the battle's first frame needs them)
    if pre.tag == "ready" then
      if not pre.warmed then
        pre.warmed = true
        if Scene.warmDraw then pcall(Scene.warmDraw, pre.made) end
      end
      return true
    end
    local clock = love and love.timer and love.timer.getTime or os.clock
    local t0 = clock()
    local last, lastKB = t0, collectgarbage("count")
    preSlice = function(what)
      local now, kb = clock(), collectgarbage("count")
      -- (dev: the stretches between two pauses over Scene.SLOW_LOG (30 ms) or 4 MB made,
      -- Scene._ahead().slow)
      if now - last > Scene.SLOW_LOG or kb - lastKB > 4096 then
        pre.slow = pre.slow or {}
        pre.slow[#pre.slow + 1] = ("%s %.0f ms %+.0f KB"):format(tostring(what), (now - last) * 1000, kb - lastKB)
      end
      last, lastKB = now, kb
      if now - t0 >= (pre.walking and Scene.WALK_SLICE or Scene.PRE_SLICE) then
        coroutine.yield("slice")
        t0 = clock()
        last, lastKB = t0, collectgarbage("count")
      end
    end
    pre.frames = pre.frames + 1
    resume(pre)
    preSlice = nil
    return true
  end

  -- (dev: the build ahead's state, for the drivers)
  function Scene._ahead() return pre end

  function Scene.forBattle(st, key, wallpaper, stageOnly)
    if not Scene.enabled or type(st) ~= "table" then return nil end
    local s = built[st]
    if s == nil then
      local t0 = love.timer and love.timer.getTime() or 0
      local w = key ~= nil and Scene.worlds[key] or nil
      local ok, made, why
      local p = pre
      pre = nil
      hd.stats.sceneAhead = nil
      if w then
        ok, made, why = pcall(buildWorld, key, w)
      else
        -- (stage-only: what it reads may come from the cache, nothing it makes goes into it)
        local keep = Scene.keepNone
        Scene.keepNone = keep or stageOnly == true
        -- (the spot this battle stands at: its scene's build finished here, then kept; and a copy
        -- of the kept scene this battle's own - nothing built, where the map still draws it so)
        local here = not stageOnly and Scene.spotNow(st) or nil
        if p and p.spot and not p.failed and here == p.spot then
          preSlice = nil
          local okR = true
          while okR and (p.tag == nil or p.tag == "slice") do okR = resume(p) end
          if okR and p.tag == "done" and p.made and p.made.spot == p.spot then
            Scene._kept = { spot = p.spot, scene = p.made, warmed = p.warmed }
            hd.stats.sceneAhead = ("built ahead in %d frames"):format(p.frames)
            hd.stats.sceneAheadSlow = p.slow and table.concat(p.slow, ", ") or nil
          else
            hd.stats.sceneAhead = "dropped: " .. tostring(p.failed or p.why or p.tag)
          end
          p = nil
        end
        local kept = Scene._kept
        if here and kept and kept.spot == here then
          if Scene._keptK.holds(kept) then
            ok, made = true, Scene._keptK.copy(kept, key, wallpaper)
            hd.stats.sceneAhead = hd.stats.sceneAhead or "kept"
          else
            Scene._kept = nil
            hd.stats.sceneAhead = "kept: the map changed since"
          end
        -- (built ahead through the transition: finished here, the player where it began)
        elseif p and not p.spot and not stageOnly and not p.failed and p.at == standKey() then
          preSlice = nil
          local okR = true
          while okR and (p.tag == nil or p.tag == "slice") do okR = resume(p) end
          if okR and p.tag == "ready" then okR = resume(p, st, wallpaper) end
          if okR and p.tag == "done" and p.made then
            ok, made, why = true, p.made, p.why
            if made then made.key = key end
            hd.stats.sceneAhead = ("built ahead in %d frames"):format(p.frames)
            hd.stats.sceneAheadSlow = p.slow and table.concat(p.slow, ", ") or nil
          else
            hd.stats.sceneAhead = "dropped: " .. tostring(p.failed or p.why or p.tag)
          end
        elseif p then
          hd.stats.sceneAhead = "dropped: " .. (stageOnly and "stage-only" or p.failed or "moved")
        end
        if not ok then
          ok, made, why = pcall(build, st, key, wallpaper, stageOnly == true)
        end
        Scene.keepNone = keep
        -- (built at a spot, ahead or here: kept for the battles after it, this one a copy as
        -- theirs are)
        if ok and made and made.spot and not stageOnly and not made.keptCopy then
          local kept = { spot = made.spot, scene = made, warmed = true }
          Scene._kept = kept
          made = Scene._keptK.copy(kept, key, wallpaper)
        end
      end
      hd.stats.sceneMs = love.timer and math.floor((love.timer.getTime() - t0) * 1000 + 0.5) or nil
      if not ok then
        hd.stats.sceneError = tostring(made)
        made = nil
      end
      s = made or false
      built[st] = s
      if made then made.wallpaper = wallpaper end
      hd.stats.scene = made and "built" or tostring(why or "failed")
      if made then
        hd.stats.sceneScore = made.stage.score and math.floor(made.stage.score * 10 + 0.5) / 10 or nil
        local sg = made.stage
        hd.stats.sceneStage = ("tier %d%s, moved %.1f, lack %.1f"):format(sg.tier,
          sg.why and (" (" .. sg.why .. ")") or "", sg.moved or 0, sg.lack or 0)
        hd.stats.sceneCards = made.cards
      end
    end
    Scene.last = s or nil
    Scene.lastSt = st
    return s or nil
  end

  --- (dev: the Scene Workshop) The last battle's scene built again - after a tuning change - at
  --- the same pose and progress. Returns it, or nil and why.
  function Scene._rebuild()
    local st, old = Scene.lastSt, Scene.last
    if not (st and old) then return nil, "no scene" end
    useFamily()
    built[st] = nil
    local s = Scene.forBattle(st, old.key, old.wallpaper)
    if not s then return nil, hd.stats.sceneError or hd.stats.scene end
    s.to, s.progress, s.frames = old.to, old.progress, old.frames
    return s
  end


  --- The larger wallpaper a mod gave the battles of terrain key `key` (spec.wallpaper), as our
  --- copy (made on first ask, while drawing), or nil: drawn in the wallpaper's place when Battle
  --- Scene is off (src/gen3.lua, hd.backdrop's `hires`).
  function Scene.wallpaperFor(key)
    local w = key ~= nil and Scene.worlds[key] or nil
    if not (w and w.wallpaper) then return nil end
    if w.art.wallpaper == nil then w.art.wallpaper = ownCopy(w.wallpaper, false) or false end
    return w.art.wallpaper or nil
  end

  --- This battle state's scene if it is built (never builds one), or nil.
  function Scene.current(st)
    if not Scene.enabled or type(st) ~= "table" then return nil end
    return built[st] or nil
  end

  --- The battle's opening is the game's own: the camera at rest from its first frame, the
  --- battlers sliding in over the still world (enemyOx runs -240 -> 0; s.landed once they have,
  --- never going back; a battle that starts with nothing sliding has landed on its first frame).
  function Scene.step(s, enemyOx)
    local ox = tonumber(enemyOx) or 0
    s.frames = s.frames + 1
    s.progress = 1
    s.landed = s.landed or ox == 0
    hd.stats.sceneProgress = s.progress
  end

  --- How much of each battler's shadow shows this frame, 0..1, in s.shade: by battler id (0..3), and
  --- by side for a battle whose Pokemon are not tagged. One is there while its Pokemon is out (its
  --- sprite up, and not fainting) or its side's trainer stands there; it fades over SHADE_SEC, so a
  --- fainted, recalled, caught or diving Pokemon leaves none behind. `Anim` the engine's
  --- battle/anim.lua, `st` its battle state (either nil: all of them there).
  Scene.SHADE_SEC = 0.15
  function Scene.shades(s, Anim, st)
    local shade = s.shade
    local fresh = shade == nil
    if fresh then shade = {}; s.shade = shade end
    local now = love.timer and love.timer.getTime() or 0
    local step = math.min(0.05, math.max(0, now - (s.shadeAt or now))) / Scene.SHADE_SEC
    s.shadeAt = now
    local stage = type(Anim) == "table" and type(Anim._stage) == "table" and Anim._stage or nil
    local present = type(Anim) == "table" and type(Anim._present) == "table" and Anim._present or nil
    shade.player, shade.enemy = 0, 0
    for id = 0, 3 do
      local side = id % 2 == 1 and "enemy" or "player"
      local p = present and rawget(present, id)
      local there = id < 2
      if type(p) == "table" then
        there = p.visible ~= false
        if there and (tonumber(p.oy) or 0) > 0 and type(st) == "table" then
          -- (sinking away, knocked out)
          local b = st.battlers and st.battlers[id] or (id == 0 and st.player) or (id == 1 and st.enemy) or nil
          local hp = type(b) == "table" and type(b.mon) == "table" and tonumber(b.mon.hp) or 1
          if hp <= 0 then there = false end
        end
      end
      local tr = stage and type(stage.trainer) == "table" and stage.trainer[side]
      -- (a trainer walking off, or back on, after the opening: none until they stand)
      if type(tr) == "table" and tr.visible == true
          and (not s.landed or math.abs(tonumber(tr.ox) or 0) < 16) then there = true end
      local v = shade[id]
      if v == nil then v = there and 1 or 0
      elseif there then v = math.min(1, v + step)
      else v = math.max(0, v - step) end
      shade[id] = v
      if v > shade[side] then shade[side] = v end
    end
    return shade
  end

  local function smooth(t) return t * t * (3 - 2 * t) end

  -- the landing's strength at glide progress u (Emerald 3DS's intro impact, src/scene/sunfx.lua)
  local function require_impact(u)
    local SunFx = Render.SunFx
    return SunFx and SunFx.impact(u, Camera.TRAVEL) or 0
  end

  -- the sun dapples' pattern (src/scene/light.lua MakeDapple), made once: linear, repeating
  local dappleImg
  local function dappleImage()
    if dappleImg == nil then
      -- (no mark while it is made: a build ahead pauses in it, and may be dropped; whoever ends
      -- first keeps theirs)
      local img0 = false
      if Light and Light.makeDapple then
        local ok, img = pcall(function()
          local D = Light.DAPPLE_DIM
          local data = love.image.newImageData(D, D)
          -- (in a build ahead, a pause every 1024 pixels)
          local n = 0
          Light.makeDapple(function(x, y, v)
            data:setPixel(x, y, v / 255, v / 255, v / 255, 1)
            n = n + 1
            if n % 1024 == 0 then slice("dapple") end
          end)
          local im = G.newImage(data)
          im:setFilter("linear", "linear")
          im:setWrap("repeat", "repeat")
          return im
        end)
        if ok and img then img0 = img end
      end
      if dappleImg == nil then dappleImg = img0 end
    end
    return dappleImg or nil
  end
  Scene._dappleImage = dappleImage

  -- the light for a pose (src/scene/light.lua: Emerald 3DS's, by the game's weather as it is
  -- this frame, as SetGrade sets it each frame): the haze's colour, the render's fog, the sky
  -- behind, the grade (nil without light.lua: no grade, WoobleView's old haze)
  -- (the frame's tables, kept between frames: the light and what it is made of; the draw reads
  -- them the same frame)
  local frameLight, frameState, frameArgs, frameCycle = {}, {}, {}, {}
  local frameSky, frameTop, frameSunset, frameSkyOut, frameRange = {}, {}, {}, {}, {}
  local frameMoon, frameDU, frameDV = {}, {}, {}
  local DEFAULT_SUN = { dx = 0.85, dz = 0.55 }
  -- (the dev stats' strings, made again only when what they say changes)
  local statKey = {}
  local function statIf(name, ...)
    local k = statKey[name]
    local n = select("#", ...)
    local same = k ~= nil
    if same then for i = 1, n do if k[i] ~= select(i, ...) then same = false; break end end end
    if same then return end
    k = k or {}
    for i = 1, n do k[i] = select(i, ...) end
    statKey[name] = k
    return true
  end

  local function hazeFor(s, pose)
    if not Light then return s.haze, s.fog, nil, nil end
    local state, weather
    -- (a mod's world, Scene.worlds: none of the field's weather)
    local W = not s.world and req("src.core.game3.weather") or nil
    local R = W and W.rseEngine and W.rseEngine()
    if R and R.getCurrentWeather then
      state = R.state
      weather = R.getCurrentWeather()
    elseif W and W.get then
      -- (FireRed's: the engine's own field weather, its ids pokefirered's - the same as Emerald's -
      -- read as Emerald's state would have it: the rain as many drops as are falling, the others
      -- full once they are up)
      local FW = req("src.core.game3.field_weather")
      local okW, id = pcall(function() return FW and FW.getWeather and FW.getWeather() or W.get() end)
      weather = okW and tonumber(id) or nil
      if weather then
        local drops = FW and type(FW._rainSprites) == "table" and #FW._rainSprites or 0
        local up = weather ~= 0
        state = frameState
        state.currWeather, state.curRainSpriteIndex, state.currBlendEVA = weather, math.min(drops, 24), up and 16 or 0
        state.ashSpritesCreated, state.sandstormSpritesCreated = up, up
        state.fogHSpritesCreated, state.fogDSpritesCreated = weather == 6, weather == 9
      end
    end
    -- the battle's own weather over the field's, and its terrain (src/scene/battle_weather.lua):
    -- no weather indoors, as the field's; the terrain anywhere
    local BW = deps.BattleWeather
    local bwx, bAmount, terrain, tAmount
    if BW then
      bwx, bAmount, terrain, tAmount = BW.frame(s, love.timer.getTime())
      if bwx and bAmount > 0 and not s.walled then
        weather, state = BW.fieldFor(bwx, bAmount, weather, state, Light)
      end
    end
    local args = frameArgs
    args.indoor, args.weather, args.state, args.cave = s.walled, weather, state, s.cave
    local light = Light.light(args, frameLight)
    if (bwx == "sun" or bwx == "hail") and not s.walled then Light.battle(light, bwx, bAmount) end
    if s.world then
      -- (a mod's world: its haze and tint while the battle's weather leaves the air clear; never
      -- the sun's dapples, rays or motes)
      if Light.class(weather) == "clear" and bwx ~= "sun" and bwx ~= "hail" then
        -- (in place: the light's kept colours, Light.light sets them afresh each frame)
        local hz, t, rgb, sun, shade = s.haze, s.tint, light.rgb, light.sun, light.shade
        for c = 1, 3 do
          rgb[c] = hz[c]
          sun[c], shade[c] = t and t[c] or 1, t and t[c] or 1
        end
        light.haze, light.start, light.ramp = Scene.WORLD_HAZE, Scene.WORLD_FOG[1], Scene.WORLD_FOG[2]
      end
      light.dappleLow, light.dappleHigh, light.rays, light.motes = 1, 1, 0, 0
    end
    -- (the time of day outdoors, Emerald 3DS's cycle: by the game's clock, or WoobleDex's,
    -- Scene.timeOfDay -> the minute of the day, nil for none; never indoors or in a cave)
    local sky = s.fill or s.haze
    -- (outdoors: the sky's top, deeper than its horizon)
    local outdoor = not (s.walled or s.cave or s.indoor or s.world) and sky ~= nil
    local top
    if outdoor then
      local d, k = Scene.SKY_DEEP, Scene.SKY_DEPTH
      top = frameTop
      top[1], top[2], top[3] = sky[1] + (d[1] - sky[1]) * k, sky[2] + (d[2] - sky[2]) * k, sky[3] + (d[3] - sky[3]) * k
    end
    -- (Scene.timeOverride: dev, a minute of the day pinned, tests/drivers/scene_battle.lua)
    if (Scene.timeOverride or Scene.timeOfDay) and not s.walled and not s.cave and not s.world then
      local okT, minute = true, Scene.timeOverride
      if not minute then okT, minute = pcall(Scene.timeOfDay) end
      if okT and type(minute) == "number" then
        local cycle = Light.cycle(minute, frameCycle)
        light.moon = frameMoon
        Light.dayNight(light, cycle)
        if sky then sky = Light.sky(sky, cycle, frameSky) end
        if top then
          -- (top is frameTop: tinted in place, read whole before it is written)
          local r, g, b = top[1], top[2], top[3]
          frameSunset[1], frameSunset[2], frameSunset[3] = r, g, b
          top = Light.sky(frameSunset, cycle, frameTop)
          local night = 1 - Scene.SKY_NIGHT * (Light.moon(cycle) or 0)
          top[1], top[2], top[3] = top[1] * night, top[2] * night, top[3] * night
          -- (a sunset: the horizon warm, the sky over it dusky)
          local glow = Scene.sunset(minute)
          if glow > 0 then
            local a, b, ka, kb = Scene.SUNSET, Scene.DUSK, Scene.SUNSET_GLOW * glow, Scene.DUSK_GLOW * glow
            local o = frameSunset
            o[1], o[2], o[3] = sky[1] + (a[1] - sky[1]) * ka, sky[2] + (a[2] - sky[2]) * ka, sky[3] + (a[3] - sky[3]) * ka
            sky = o
            for c = 1, 3 do top[c] = top[c] + (b[c] - top[c]) * kb end
          end
        end
        local hh, mm = math.floor(minute / 60) % 24, math.floor(minute % 60)
        if statIf("time", hh, mm) then hd.stats.sceneTime = ("%02d:%02d"):format(hh, mm) end
      end
    end
    -- (the sun's light in the air: src/scene/sunfx.lua; the landing's burst of bloom)
    light.seconds = love.timer.getTime()
    light.sunDir = Lighting and Lighting.SUN or nil
    light.impact = Camera.TRAVEL and s.progress and require_impact(s.progress) or 0
    -- (the weather in the scene, src/scene/weather.lua: as Emerald 3DS's CtrVoxel_Draw reads it,
    -- none of it indoors; the fog's banks outdoors only, dark in a cave)
    local class = Light.class(weather)
    if top then
      -- (an overcast sky: its gradient flattened toward the horizon's colour)
      if class == "rain" or class == "sand" or class == "ash" or bwx == "hail"
          or (light.fogDensity or Light.fogDensity(state) or 0) > 0 then
        local f = Scene.SKY_DULL
        for c = 1, 3 do top[c] = top[c] + (sky[c] - top[c]) * f end
      end
      local o = frameSkyOut
      o[1], o[2], o[3], o.top, o.horizon = sky[1], sky[2], sky[3], top, true
      sky = o
    end
    if not s.walled then
      light.fogDensity = Light.fogDensity(state)
      light.cave = s.cave
      if class == "rain" or class == "sand" or class == "ash" then
        light.weather, light.weatherAmount = class, Light.amount(state)
        light.lightning = Light.lightning(state)
      end
      if bwx == "hail" and bAmount > 0 then light.weather, light.weatherAmount = "hail", bAmount end
    end
    -- (the terrain's glow on the ground between the battlers' feet, src/scene/render.lua)
    -- (the battlers' feet where the view shows them: turned by the Battle Camera, src/scene/orbit.lua)
    light.terrain, light.terrainFeet = terrain, (s.look and s.look.on and s.look.uv) or Scene.FEET
    light.terrainGlow = terrain and BW.glow(tAmount, love.timer.getTime()) or 0
    light.terrainRadius = BW and BW.TERRAIN_RADIUS or nil
    light.terrainRimAt, light.terrainRimWidth = BW and BW.RIM_AT or nil, BW and BW.RIM_WIDTH or nil
    -- (CtrVoxel_DrawsSand: the world blows the sandstorm itself, src/gen3.lua drops the battle's
    -- sandstorm picture)
    s.drawsSand = light.weather == "sand" and (light.weatherAmount or 0) > 0 and Render.Weather ~= nil
    if statIf("weather", light.weather or "none", light.weatherAmount or 0, light.fogDensity or 0, light.lightning or 0) then
      hd.stats.sceneWeather = ("%s %.2f, fog %.2f, bolt %.2f"):format(light.weather or "none",
        light.weatherAmount or 0, light.fogDensity or 0, light.lightning or 0)
    end
    -- (the shot: the entrance's effects and the diorama's blur, src/scene/screenfx.lua)
    local F = Render.ScreenFx
    if F then
      s.introKept = s.introKept or {}
      light.intro = F.intro(s.progress or 1, s.frames or 0, Camera.TRAVEL, s.introKept)
      light.diorama = Scene.blur or 0
      s.intro = light.intro
    end
    -- (the sun dapples: their pattern, drifting, over the world as it stands in their frame)
    light.dappleImage = not s.world and dappleImage() or nil
    if light.dappleImage then
      local H = s.frameH or 0
      light.dappleU, light.dappleV = Light.dapplePlanes(Lighting and Lighting.SUN or DEFAULT_SUN,
        love.timer.getTime(), s.ox, H, s.oz + H, frameDU, frameDV)
    end
    if statIf("haze", Light.class(weather), light.haze, light.start, light.ramp) then
      hd.stats.sceneHaze = ("%s %.2f from %.2f over %.2f"):format(Light.class(weather), light.haze, light.start, light.ramp)
    end
    return light.rgb, Light.range(light, pose.dist, frameRange), sky, light
  end

  --- (dev: the Scene Workshop) The last scene from any pose, w x h screen pixels at k screen
  --- pixels a canvas pixel (the camera's fixed lens: its 160 rows span h / k), settled: a canvas.
  function Scene._view(pose, w, h, k)
    local s = Scene.last
    if not (s and s.meshes) then return nil end
    local u0, v0 = Camera.CX - w / (2 * k), Camera.CY - h / (2 * k)
    local proj, depth = Camera.screenProjection(u0, v0, k, k)
    local haze, fog, sky, light = hazeFor(s, pose)
    if light then light.intro, light.diorama, light.impact = nil, 0, 0 end
    return Render.draw(G, Camera, s, pose, proj, depth, 1, haze, fog, w, h, sky, light), u0, v0
  end

  --- (tests) The last scene alone at its settled pose, w x h (the battle canvas scaled to it):
  --- image data, or nil.
  function Scene.snapshot(w, h)
    local s = Scene.last
    if not (s and s.meshes) then return nil end
    local k = math.min(w / 240, h / 160)
    local proj, depth = Camera.screenProjection(0, 0, k, k)
    local pose = Camera.glide(s.from, s.to, 1)
    local haze, fog, sky, light = hazeFor(s, pose)
    local c = Render.draw(G, Camera, s, pose, proj, depth, 1, haze, fog, 240 * k, 160 * k, sky, light)
    return c and c:newImageData() or nil
  end

  --- A scene built ahead drawn once at its first pose, off the screen, at the size the last battle
  --- was drawn (the screen's, before any): what the battle's first frame would make and compile.
  local boxSeen = {}
  function Scene.warmDraw(s)
    if not (s and s.meshes and s.from and s.to) then return false end
    local w, h = boxSeen[1], boxSeen[2]
    if not w then
      local ok, gw, gh = pcall(function() return G.getDimensions() end)
      if not (ok and gw and gh) then return false end
      w, h = gw, gh
    end
    local k = h / 160
    local proj, depth = Camera.screenProjection(0, 0, k, k)
    local pose = Camera.glide(s.from, s.to, 0)
    local haze, fog, sky, light = hazeFor(s, pose)
    return Render.draw(G, Camera, s, pose, proj, depth, 0, haze, fog, w, h, sky, light) ~= nil
  end

  --- hd.sceneRenderer: the world item for a screen rect `box` with the scene's mapping (canvas
  --- pixels -> screen: bx + u * bsx). Returns the canvas and where it goes, or nil.
  -- a model's texels the game's tile animation redraws (Rustboro's fountain's jet): repainted
  -- when the engine's bank for that metatile turns to another frame
  local function stepLive(md)
    local lv = md.live
    local TA = req("src.core.game3.tileset_anim")
    local entry = TA and TA._pairs and TA._pairs[lv.pair]
    if not (entry and entry.banks and md._data and md.image) then return end
    local bank = md._bank
    if not bank or md._bankOf ~= entry then
      bank = nil
      for _, b in ipairs(entry.banks) do
        local row = b and b.row
        for _, m in ipairs(not lv.upper and row and row.mids or {}) do if m == lv.mid then bank = b end end
        for _, m in ipairs(row and row.overMids or {}) do if m == lv.mid then bank = b end end
      end
      md._bank, md._bankOf = bank, entry
      if not bank then return end
    end
    local f = (bank.frame or 0) % lv.frames
    if f == md._liveFrame then return end
    md._liveFrame = f
    local t, stride = lv.texels, 2 + 4 * lv.frames
    for i = 1, #t, stride do
      local o = i + 2 + 4 * f
      md._data:setPixel(t[i], t[i + 1], t[o], t[o + 1], t[o + 2], t[o + 3])
    end
    pcall(md.image.replacePixels, md.image, md._data)
  end

  function Scene.render(item, bx, by, bsx, bsy, box)
    local s = item.scene
    if not (s and s.meshes) then return nil end
    for _, md in ipairs(s.live or {}) do stepLive(md) end
    -- (a mod's world: our copies of its pictures, made here, where drawing is the real thing)
    local w = s.world
    if w then
      if w.art.sky == nil then w.art.sky = ownCopy(w.sky, false) or false end
      s.skyImage = w.art.sky or nil
      if w.groundImage and w.art.groundImage == nil then w.art.groundImage = ownCopy(w.groundImage, true) or false end
      local gi = w.art.groundImage
      if gi and s.meshes[1].image ~= gi then
        s.meshes[1].mesh:setTexture(gi)
        s.meshes[1].image = gi
      end
      for i = 2, #s.meshes do
        local m = s.meshes[i]
        if m.src then
          local copy = w.art.props[m.src]
          if copy == nil then
            copy = ownCopy(m.src, false) or false
            w.art.props[m.src] = copy
          end
          if copy and m.image ~= copy then
            m.mesh:setTexture(copy)
            m.image = copy
          end
        end
      end
    end
    local rec = item.rec
    -- the background's shake (a move scrolling it), in canvas pixels
    local shx, shy = rec.tx + (rec.x or 0) * rec.tsx, rec.ty + (rec.y or 0) * rec.tsy
    local x, y, w, h = box[1], box[2], box[3], box[4]
    boxSeen[1], boxSeen[2] = w, h
    -- (the swoop on: the warm-up waits, Scene.preStep)
    Scene.noteSwoop(s)
    local u0, v0 = (x - bx) / bsx - shx, (y - by) / bsy - shy
    -- (the frame's projection and pose in the scene's kept tables)
    s.projKept, s.depthKept, s.poseKept = s.projKept or {}, s.depthKept or {}, s.poseKept or {}
    local proj, depth = Camera.screenProjection(u0, v0, bsx, bsy, s.projKept, s.depthKept)
    -- (turned by the player: the Battle Camera, src/scene/orbit.lua, stepped as the battle drew)
    local look = s.look
    local pose = (look and look.on and s.landed) and look.pose
      or Camera.glide(s.from, s.to, s.progress, s.poseKept)
    local haze, fog, sky, light = hazeFor(s, pose)
    -- (the world shows beside the text box when the UI's box is narrower than the view: the
    -- vignette runs on down there, src/scene/screenfx.lua; with the Battle Text Box, across the
    -- screen, they end on its top)
    local ui = item.ui
    if light then
      light.introLow = ui ~= nil and (ui[1] > x + 1 or ui[1] + ui[3] < x + w - 1)
      light.introBar = item.barY and (item.barY - y) or nil
    end
    local c = Render.draw(G, Camera, s, pose, proj, depth, smooth(s.progress), haze, fog, w, h, sky, light)
    if not c then return nil end
    -- (the battle's weather and terrain drawn in the world this frame: exports.battleWeatherDrawn;
    -- a mod's world drawn: exports.battleWorldShown)
    Scene.drawnFrame = hd.frames or 0
    if s.world then Scene.worldFrame, Scene.worldKey = Scene.drawnFrame, s.key end
    -- (and its depth, where the GPU keeps it readable: src/hd.lua draws what of the world stands
    -- in front of a battler over it - the canvas's rectangle on the screen, the depth's terms)
    s.depthTex = Render.depth
    local at = s.depthAt or {}
    at[1], at[2], at[3], at[4] = x, y, math.max(1, math.ceil(w)), math.max(1, math.ceil(h))
    s.depthAt, s.depthAB = at, depth
    -- (indoors: the room's fill, from its first frame, for every frame after)
    if s.indoor and s.fill == nil then s.fill = roomFill(c) or false end
    return c, x, y
  end

  --- Whether this battle state's scene is blowing its own sandstorm (Emerald 3DS's
  --- CtrVoxel_DrawsSand): the battle's 2D sandstorm picture is left out over it.
  function Scene.drawsSand(st)
    local s = Scene.current(st)
    return s ~= nil and s.drawsSand == true
  end

  --- hd.sceneOverlay: over everything of a composite that drew the world (`item`), in the view's
  --- rect `box`: the entrance's cinema bars (src/scene/screenfx.lua). G is set up to draw on it.
  function Scene.overlay(item, box)
    local s = item and item.scene
    local F = Render.ScreenFx
    if not (s and s.intro and F) then return end
    F.bars(G, box[1], box[2], box[3], box[4], s.intro.bars)
  end

  return Scene
end
