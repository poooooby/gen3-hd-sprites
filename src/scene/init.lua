-- Battle Scene: 3D (Gen 3). A battle takes place in a 3D world another mod draws: SuperVoxel69's
-- (src/scene/sv69.lua), Papermon's (src/scene/papermon.lua), or one a mod gives the battles of a
-- terrain key (Scene.setWorld, exports.registerBattleWorld), which is drawn here. WoobleView builds
-- no world of its own: without one of those the battle keeps the game's wallpaper. The battle's own
-- sprites, move animations and UI are drawn over the world as they always are.
--
--   src/scene/spots.lua    the battle spots, worked out ahead for every map
--   src/scene/cells.lua    the map window round a spot, each cell's kind
--   src/scene/stage.lua    where no spot is known: where the camera aims, off the map's collision
--   src/scene/camera.lua   the camera, in the battle canvas's own pixels
--   src/scene/render.lua   the meshes and the shader of a world a mod gave
--
-- Once per battle (the first frame of a new battle state) its scene is made: where the battle
-- stands, and the camera's pose. The opening is the game's own: the camera is at rest from the
-- first frame, the battlers slide in over the still world. The world is drawn by WoobleView's
-- battle composite (hd.world, the "world" item): zoomed with the battlers by Battle Fit, across the
-- whole view with Fill Screen.

return function(deps)
  local Camera, Cells, Stage, Render = deps.Camera, deps.Cells, deps.Stage, deps.Render
  local Light = deps.Light                        -- (optional: src/scene/light.lua, Emerald 3DS's light)
  -- (optional: src/scene/sunfx.lua, the bloom, drawn by the renderer)
  if Render and deps.SunFx then Render.SunFx = deps.SunFx end
  -- (optional: src/scene/weather.lua, the rain, sand and hail in the scene)
  if Render and deps.Weather then
    Render.Weather = deps.Weather
    deps.Weather.noise = deps.Light and deps.Light.noise
    deps.Weather.random = deps.SunFx and deps.SunFx.moteRandom
  end
  -- (optional: src/scene/screenfx.lua, the diorama's blur)
  if Render and deps.ScreenFx then Render.ScreenFx = deps.ScreenFx end
  -- (optional: src/scene/battle_weather.lua, the terrain's motes drawn after the weather)
  if Render and deps.BattleWeather then Render.BattleWeather = deps.BattleWeather end
  local hd = deps.hd
  local Scene = { enabled = false, Camera = Camera, Stage = Stage }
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
  if Orbit then Orbit.Camera, Orbit.FEET, Orbit.SPRITES = Camera, Scene.FEET, Scene.SPRITES end
  -- (without src/scene/light.lua: the haze from 14 to 48 tiles, 0.9 at most)
  Scene.FOG = { 14, 48, 0.9 }
  -- a world a mod gives the battles of a terrain key (Scene.setWorld, exports.registerBattleWorld)
  -- in place of the map: a floor in its colour (or its picture, one every WORLD_TILE tiles, out to
  -- WORLD_REACH tiles in WORLD_STEP squares), hazing over wholly (WORLD_HAZE) as the outdoors does
  -- and dissolving into its sky picture between WORLD_DISSOLVE's view depths (shares of the
  -- camera's distance: at rest solid from the foe's feet down, canvas row 63, all sky from row 44 up -
  -- the top of what Battle Fit shows). No field weather there; a
  -- battle's own weather and terrain still show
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
  -- the world's scale: a tile (one world unit) is this many metres. The battlers stand in the
  -- world at it (hd.lua's worldSize: the tag's `height`, its art's real height, over the tile's
  -- canvas pixels where its feet stand), the camera zooming out for a giant. (Half a metre was
  -- tried: a 2 m Pokemon stood as tall as a house)
  Scene.METRES_PER_TILE = 1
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
  local function engineEnv()
    local Map, Collision = req("src.core.game3.map"), req("src.core.game3.collision")
    -- the collision classes (Gen 3's cells carry the same codes as Gold's): the core module, which
    -- a mod may require in any game
    local Perm = req("src.core.CollPermissions") or req("src.world.gen2.Permissions")
    if not (Map and Collision and type(Map.worldMidAt) == "function" and type(Map.currentDef) == "function") then
      return nil
    end
    local okD, def = pcall(Map.currentDef)
    local layout = okD and type(def) == "table" and def.midLayout
    if not layout then return nil end
    -- (the maps round it, as the engine placed them)
    local neighbors, worldList = Map.neighborList or {}, Map.world or {}
    local function inside(L, x, y) return x >= 0 and y >= 0 and x < (L.width or 0) and y < (L.height or 0) end
    local env = { def = def, layout = layout, indoor = INDOOR_KINDS[tostring(def.kind)] == true }
    -- a room (MAP_TYPE_INDOOR or MAP_TYPE_SECRET_BASE), ending in black past its edges; a cave ends
    -- in its border as a route does
    local mapType = tonumber(def.mapType)
    if mapType then env.walled = mapType == 8 or mapType == 9 else env.walled = env.indoor end
    function env.mid(cx, cy) return Map.worldMidAt(cx, cy, def) end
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
    -- (without the module: the engine's own fallback, 0x07 / 0xff walls and 0x29 water)
    env.isWall = Perm and Perm.isWall or function(c) return c == 0x07 or c == 0xff end
    env.isWater = Perm and Perm.isWater or function(c) return c == 0x29 end
    env.isSurfable = Collision.isSurfable
    return env
  end
  -- the kind a side's Pokemon wants to stand on (nil: any open ground)
  local STAND = { grass = true, sand = true, water = true, floor = true }
  local AHEAD = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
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
  local function bothShadows()
    shadows = shadows or { enemy = shadow(Scene.SHADOW.enemy), player = shadow(Scene.SHADOW.player) }
    return shadows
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

  -- ── the battle spots worked out ahead (src/scene/spots.lua) ──
  -- A battle stands at the spot of its class (land, fishing, surfing, double) nearest the player:
  -- its stage read, not searched. Scene.noSpots (dev): never.
  local Spots, spotBytes = deps.Spots, deps.spotBytes
  local spotTables = {}
  -- the game being played's spots, or nil
  local function spotTable()
    local Profile = req("src.core.game3.profile")
    local okV, game = pcall(function() return Profile.active().id end)
    if not (okV and game and Spots and spotBytes) then return nil end
    local t = spotTables[game]
    if t == nil then
      t = false
      local bytes = spotBytes(game)
      if bytes then
        local r, why = Spots.read(bytes)
        if r then t = r else hd.stats.sceneSpotsError = tostring(why) end
      end
      spotTables[game] = t
    end
    return t or nil
  end

  -- the maps a script redraws as another (Shoal Cave at high tide): that one's spots then
  Scene.REDRAWN = {
    SHOAL_CAVE_LOW_TIDE_ENTRANCE_ROOM = "SHOAL_CAVE_HIGH_TIDE_ENTRANCE_ROOM",
    SHOAL_CAVE_LOW_TIDE_INNER_ROOM = "SHOAL_CAVE_HIGH_TIDE_INNER_ROOM",
  }
  -- the layout the player's map is drawn with, as the spots name it, or nil
  local function layoutName(T, env)
    local Runtime, Map = req("src.core.game3.runtime"), req("src.core.game3.map")
    local sess = Runtime and Runtime.getSession and Runtime.getSession()
    local id = sess and sess.map
    if type(id) ~= "string" then return nil end
    local prefix, bare = id:match("^(%u+_)(.+)$")
    if not bare then return nil end
    local other = Scene.REDRAWN[bare]
    if other and type(Map.ensureMidLayout) == "function" then
      local L = env.layout
      local ok, O = pcall(Map.ensureMidLayout, Runtime._game, prefix .. other)
      if ok and O and O.width == L.width and O.height == L.height then
        local same = true
        for y = 0, L.height - 1 do
          for x = 0, L.width - 1 do
            if L:midAt(x, y) ~= O:midAt(x, y) then same = false; break end
          end
          if not same then break end
        end
        if same then bare = other end
      end
    end
    return Spots.layoutOf(T, bare)
  end

  -- where the player stands (the cell stepped onto), and the way they face
  local function playerAt()
    local Player = req("src.core.game3.player")
    if not Player then return nil end
    local px, py = tonumber(Player.cellX) or 0, tonumber(Player.cellY) or 0
    if Player.moving and Player.targetX then px, py = Player.targetX, Player.targetY end
    return px, py, AHEAD[tostring(Player.facing)] or AHEAD.up, Player
  end

  -- what the battle `st` wants of the ground (Stage.search's want), off the player's cell and the
  -- one ahead in `grid`
  local function wantOf(st, grid)
    local px, py, d, Player = playerAt()
    local here, ahead = grid.at(px, py), grid.at(px + d[1], py + d[2])
    local hereKind = here and STAND[here.kind] and here.kind or nil
    local aheadKind = ahead and STAND[ahead.kind] and ahead.kind or nil
    if Player.surfing then return { player = "water", enemy = "water" }, "surf" end
    local want = { player = hereKind }
    if st and st.trainerId ~= nil then
      want.enemy = aheadKind
    elseif hereKind ~= "grass" and aheadKind == "water" then
      want.enemy = "water"          -- fishing
    else
      want.enemy = hereKind
    end
    return want, Spots and Spots.classOf(want) or "land"
  end

  --- The spot battle `st` stands at now, or nil where none is (no file, none on the map, diving).
  function Scene.spotNow(st, env)
    env = env or engineEnv()
    local px, py, _, Player = playerAt()
    -- (diving: the seabed has no spots)
    if Scene.noSpots or not (env and px) or Player.underwater then return nil end
    local T = spotTable()
    local name = T and layoutName(T, env)
    if not name then return nil end
    local _, class = wantOf(st, Cells.build(env, px - 1, py - 1, 3, 3))
    local s
    local paper = Scene.paperOn ~= nil and Scene.paperOn() == true
    if class == "land" and st and st.double == true then
      s = Spots.nearest(T, name, "double", px, py, not env.indoor, paper)
    end
    return s or Spots.nearest(T, name, class, px, py, not env.indoor, paper)
  end

  -- how far each side's feet lie from the camera's target on the ground, at rest: player x, z, enemy x, z
  local function restFeet()
    local rest = Camera.pose(0, 0)
    local fx, fz = Camera.ground(rest, Scene.FEET.player[1], Scene.FEET.player[2])
    local ex, ez = Camera.ground(rest, Scene.FEET.enemy[1], Scene.FEET.enemy[2])
    return fx, fz, ex, ez
  end

  -- the stage at spot `s`: where the camera aims and each side's feet
  local function stageAt(s)
    local fx, fz, ex, ez = restFeet()
    local tx, tz = s.x + 0.5 - fx + s.dx, s.y + 0.5 - fz + s.dz
    return { tx = tx, tz = tz, ty = s.ty, tier = s.tier, why = "spot",
             moved = math.sqrt(s.dx * s.dx + s.dz * s.dz),
             feet = { player = { tx + fx, tz + fz }, enemy = { tx + ex, tz + ez } } }
  end

  -- whether the map still is as the spot's search saw it, or at least open under both sides' feet
  -- (a tile a script changed elsewhere in view is no matter)
  local function stands(grid, s, stage)
    if Spots.hash(grid) == s.hash then return true end
    for _, p in pairs(stage.feet) do
      local c = grid.at(math.floor(p[1]), math.floor(p[2]))
      if not (c and STAND[c.kind]) then return false end
    end
    return true
  end

  -- the scene of a battle on the map: where it stands and how the camera comes to it, for another
  -- mod's world to be drawn through (nil and why: the wallpaper)
  local function build(st)
    local env = engineEnv()
    local px, py = playerAt()
    if not (env and px) then return nil, "no map" end
    local function window(x, y)
      return Cells.build(env, x - Scene.WEST, y - Scene.NORTH, Scene.WEST + Scene.EAST + 1, Scene.NORTH + Scene.SOUTH + 1)
    end
    hd.stats.sceneSpot = nil
    local spot, stage, grid = Scene.spotNow(st, env), nil, nil
    -- (no clear ground on this map in that world: the wallpaper)
    local paper = Scene.paperOn ~= nil and Scene.paperOn() == true
    if spot and Spots.isHidden(spot, paper) and (paper or Scene.hiddenOut and Scene.hiddenOut()) then
      hd.stats.sceneSpot = "hidden: the wallpaper"
      return nil, "no clear spot"
    end
    if spot then
      stage, grid = stageAt(spot), window(spot.x, spot.y)
      if stands(grid, spot, stage) then
        px, py = spot.x, spot.y
        hd.stats.sceneSpot = ("%s at %d,%d"):format(spot.class, px, py)
      else
        hd.stats.sceneSpot = "changed: searched"
        spot, stage = nil, nil
      end
    end
    -- (no spot known here - diving, a map another mod made or changed: off the map's collision)
    if not stage then
      grid = window(px, py)
      stage = Stage.search(Camera, grid, {
        player = { cx = px, cy = py }, want = wantOf(st, grid), feet = Scene.FEET, sprites = Scene.SPRITES,
        spots = st.double == true and Scene.DOUBLE_SPOTS or nil,
        -- (a room's or a cave's void, past its edges: counted, and an open spot looked for further)
        void = env.walled or env.indoor,
      })
      -- (a fair stage always fits: Stage.tier; else the old floor)
      if not stage or (stage.tier < 3 and stage.score < Stage.FLOOR) then return nil, "no stage" end
    end
    return {
      spot = spot, stage = stage, ox = px, oz = py, grid = grid, indoor = env.indoor, walled = env.walled,
      -- (a spot on lifted ground: as high as it, and as far south again)
      to = Camera.pose(stage.tx, stage.tz + (stage.ty or 0), nil, nil, stage.ty),
      landed = false, shadows = bothShadows(),
    }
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
  --- (Battle Scene on): spec = { sky = Image (behind the world, turning with the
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
          local function v(x, z, u, t) soft[#soft + 1] = { x, y, z, u, t, 1, 1, 1, 1 } end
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
      for i = 1, #g * 6 do list[i] = { 0, 0, 0, 0, 0, 1, 1, 1, 1 } end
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
    local function v(x, z) list[#list + 1] = { x, 0, z, x / T, z / T, 1, 1, 1, 1 } end
    for z = -R, R - S, S do
      for x = -R, R - S, S do
        v(x, z); v(x + S, z); v(x + S, z + S)
        v(x, z); v(x + S, z + S); v(x, z + S)
      end
    end
    local okM, mesh = pcall(G.newMesh, Render.FORMAT, list, "triangles", "static")
    if not (okM and mesh) then return nil, "no mesh" end
    mesh:setTexture(tex)
    local haze = { w.haze[1], w.haze[2], w.haze[3] }
    local meshes = { { mesh = mesh, image = tex, layer = "world" } }
    local cards = w.props and propMeshes(w, meshes) or 0
    return {
      key = key, world = w, meshes = meshes, ox = 0, oz = 0,
      stage = { tx = 0, tz = 0, ty = 0, tier = 3, score = 0 },
      to = Camera.pose(0, 0),
      landed = false, haze = haze, fog = Scene.FOG, shadows = bothShadows(),
      dissolve = Scene.WORLD_DISSOLVE, propFog = Scene.WORLD_PROP_FOG, propMist = Scene.WORLD_PROP_MIST,
      tint = w.tint, cards = cards,
    }
  end
  -- ── the opening ──
  Scene.INTRO_HOLD = 0.5
  --- Whether a battle's sides are sliding in (or landed under Scene.INTRO_HOLD seconds ago).
  function Scene.opening()
    local clock = love and love.timer and love.timer.getTime or os.clock
    return Scene.introAt ~= nil and clock() - Scene.introAt < Scene.INTRO_HOLD
  end
  --- (from each renderer: a mod's world's, Papermon's, SuperVoxel69's) Scene `s` drawn this frame:
  --- its opening noted until the sides land (Scene.opening), the engine's warm queue held from the first.
  function Scene.noteOpening(s)
    if type(s) == "table" and s.landed == false then
      local clock = love and love.timer and love.timer.getTime or os.clock
      Scene.introAt = clock()
      Scene.holdEngineWarm()
    end
  end
  --- The engine's warm queue (src/core/game3/warm.lua) is held through the opening: its jobs run
  --- whole, one a frame past its 2 ms budget, and battle.started queues a dozen (WoobleDex's move
  --- sounds, decoded and made stereo a sample at a time; the engine's sound effects baked), each
  --- 5-15 ms with the JIT off on a PC and more on a handheld: the slide stuttered through them.
  --- They run once the sides have landed (a sound wanted sooner is made when it plays, as without them).
  Scene.HOLD_ENGINE_WARM = true
  function Scene.holdEngineWarm()
    local W = req("src.core.game3.warm")
    if type(W) ~= "table" or type(W.step) ~= "function" or W.woobleHeld then return false end
    local step = W.step
    W.step = function(...)
      if Scene.HOLD_ENGINE_WARM and Scene.opening() then return end
      return step(...)
    end
    W.woobleHeld = true
    return true
  end

  -- (each battle state's scene; false: none)
  local built = setmetatable({}, { __mode = "k" })
  --- The scene for this battle state (made on first ask), or nil: the battle keeps its wallpaper.
  --- `key` the battle's terrain sheet: one a mod gave a world (Scene.setWorld) is drawn as that
  --- world; else where the battle stands on the map, for another mod's world.
  function Scene.forBattle(st, key)
    if not Scene.enabled or type(st) ~= "table" then return nil end
    local s = built[st]
    if s == nil then
      local t0 = love.timer and love.timer.getTime() or 0
      local w = key ~= nil and Scene.worlds[key] or nil
      local ok, made, why
      if w then ok, made, why = pcall(buildWorld, key, w) else ok, made, why = pcall(build, st) end
      hd.stats.sceneMs = love.timer and math.floor((love.timer.getTime() - t0) * 1000 + 0.5) or nil
      if not ok then
        hd.stats.sceneError = tostring(made)
        made = nil
      end
      s = made or false
      built[st] = s
      hd.stats.scene = made and "built" or tostring(why or "failed")
      if made then
        made.key = key
        local sg = made.stage
        hd.stats.sceneStage = ("tier %s%s, moved %.1f, lack %.1f"):format(tostring(sg.tier),
          sg.why and (" (" .. sg.why .. ")") or "", sg.moved or 0, sg.lack or 0)
      end
    end
    Scene.last = s or nil
    return s or nil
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

  --- From the frame's slide (enemyOx runs -240 -> 0): s.landed once the battlers have slid in,
  --- never going back; a battle that starts with nothing sliding has landed on its first frame.
  function Scene.step(s, enemyOx)
    if (tonumber(enemyOx) or 0) == 0 then s.landed = true end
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

  -- the light for a mod's world this frame (src/scene/light.lua, Emerald 3DS's): its own haze and
  -- tint while the battle's weather leaves the air clear; returns the haze's colour, the render's
  -- fog, the sky behind, the light (nil without light.lua: no grade, the plain haze)
  -- (the frame's tables, kept between frames; the draw reads them the same frame)
  local frameLight, frameRange = {}, {}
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
    -- the battle's own weather and its terrain (src/scene/battle_weather.lua): none of the field's
    local BW = deps.BattleWeather
    local bwx, bAmount, terrain, tAmount, state, weather
    if BW then
      bwx, bAmount, terrain, tAmount = BW.frame(s, love.timer.getTime())
      if bwx and bAmount > 0 then weather, state = BW.fieldFor(bwx, bAmount, Light) end
    end
    local light = Light.light(weather, state, frameLight)
    if bwx == "sun" or bwx == "hail" then Light.battle(light, bwx, bAmount) end
    local class = Light.class(weather)
    if class == "clear" and bwx ~= "sun" and bwx ~= "hail" then
      -- (in place: the light's kept colours, Light.light sets them afresh each frame)
      local hz, t, rgb, sun, shade = s.haze, s.tint, light.rgb, light.sun, light.shade
      for c = 1, 3 do
        rgb[c] = hz[c]
        sun[c], shade[c] = t and t[c] or 1, t and t[c] or 1
      end
      light.haze, light.start, light.ramp = Scene.WORLD_HAZE, Scene.WORLD_FOG[1], Scene.WORLD_FOG[2]
    end
    light.seconds = love.timer.getTime()
    if class == "rain" or class == "sand" then
      light.weather, light.weatherAmount = class, Light.amount(state)
    end
    if bwx == "hail" and bAmount > 0 then light.weather, light.weatherAmount = "hail", bAmount end
    -- (the terrain's glow on the ground between the battlers' feet, src/scene/render.lua)
    -- (the battlers' feet where the view shows them: turned by the Battle Camera, src/scene/orbit.lua)
    light.terrain, light.terrainFeet = terrain, (s.look and s.look.on and s.look.uv) or Scene.FEET
    light.terrainGlow = terrain and BW.glow(tAmount, love.timer.getTime()) or 0
    light.terrainRadius = BW and BW.TERRAIN_RADIUS or nil
    light.terrainRimAt, light.terrainRimWidth = BW and BW.RIM_AT or nil, BW and BW.RIM_WIDTH or nil
    -- (CtrVoxel_DrawsSand: the world blows the sandstorm itself, src/gen3.lua drops the battle's
    -- sandstorm picture)
    s.drawsSand = light.weather == "sand" and (light.weatherAmount or 0) > 0 and Render.Weather ~= nil
    if statIf("weather", light.weather or "none", light.weatherAmount or 0) then
      hd.stats.sceneWeather = ("%s %.2f"):format(light.weather or "none", light.weatherAmount or 0)
    end
    -- (the shot: the diorama's blur, src/scene/screenfx.lua)
    light.diorama = Scene.blur or 0
    if statIf("haze", class, light.haze, light.start, light.ramp) then
      hd.stats.sceneHaze = ("%s %.2f from %.2f over %.2f"):format(class, light.haze, light.start, light.ramp)
    end
    return light.rgb, Light.range(light, pose.dist, frameRange), s.haze, light
  end
  --- (tests) The last scene alone at its settled pose, w x h (the battle canvas scaled to it):
  --- image data, or nil.
  function Scene.snapshot(w, h)
    local s = Scene.last
    if not (s and s.meshes) then return nil end
    local k = math.min(w / 240, h / 160)
    local proj, depth = Camera.screenProjection(0, 0, k, k)
    local pose = s.to
    local haze, fog, sky, light = hazeFor(s, pose)
    local c = Render.draw(G, Camera, s, pose, proj, depth, haze, fog, 240 * k, 160 * k, sky, light)
    return c and c:newImageData() or nil
  end
  --- hd.sceneRenderer for a mod's world: the world item for a screen rect `box` with the scene's
  --- mapping (canvas pixels -> screen: bx + u * bsx). Returns the canvas and where it goes, or nil.
  function Scene.render(item, bx, by, bsx, bsy, box)
    local s = item.scene
    if not (s and s.meshes) then return nil end
    -- (our copies of the mod's pictures, made here, where drawing is the real thing)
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
    Scene.noteOpening(s)
    local u0, v0 = (x - bx) / bsx - shx, (y - by) / bsy - shy
    -- (the frame's projection in the scene's kept tables)
    s.projKept, s.depthKept = s.projKept or {}, s.depthKept or {}
    local proj, depth = Camera.screenProjection(u0, v0, bsx, bsy, s.projKept, s.depthKept)
    -- (turned by the player: the Battle Camera, src/scene/orbit.lua, stepped as the battle drew)
    local look = s.look
    local pose = (look and look.on and s.landed) and look.pose or s.to
    local haze, fog, sky, light = hazeFor(s, pose)
    local c = Render.draw(G, Camera, s, pose, proj, depth, haze, fog, w, h, sky, light)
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
    return c, x, y
  end

  --- Whether this battle state's scene is blowing its own sandstorm (Emerald 3DS's
  --- CtrVoxel_DrawsSand): the battle's 2D sandstorm picture is left out over it.
  function Scene.drawsSand(st)
    local s = Scene.current(st)
    return s ~= nil and s.drawsSand == true
  end

  return Scene
end
