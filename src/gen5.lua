-- Black and White, Fill Screen. Their battles are already in the game's own 3D arenas, but in a 4:3
-- picture: here they are painted on a layer as wide as the window, as the game does with its field
-- (src/gen4wide.lua). The arena is drawn through the battle's camera whatever it is painted on, so it
-- goes on to the edges by itself; the Pokemon, the gauges and the text stay where the game has them.
--
-- Battle Fit: a Pokemon whose head would pass the top of the picture is drawn just small enough to
-- show it, about the spot it stands on. The menus of the one-screen view stand it high up, still at
-- twice its art's size, though its platform is as far away as 1.3 times.

local Gen5 = {}

Gen5.DIM = 0.55    -- how much darker the arena is round a menu
Gen5.HEAD = 3      -- the rows kept free over a head
Gen5.TURNED = 5    -- seconds into a menu when its camera has long come to rest

--- The size, 1 or less, at which a Pokemon `rows` tall over the ground (in its art), drawn `scale`
--- times with its feet at `ground`, stays under the row `top`.
function Gen5.fitted(rows, scale, ground, top)
  local room, tall = ground - top - Gen5.HEAD, rows * scale
  if tall <= 0 or room <= 0 or tall <= room then return 1 end
  return room / tall
end

--- The rows of a picture over the ground, at rest: `at` is Art:pose's (its frames' own box),
--- `frame` its movement.
function Gen5.rows(at, frame)
  return at.baseline * (frame.scale_y or 4096) / 4096 - (frame.translate_y or 0)
end

--- A move's backdrop: a sheet of 512 x 512 that repeats, filled along the way it moves; across it,
--- most hold little more than the DS picture. Whether it is filled across and down.
function Gen5.filled(G, image)
  local across, down
  G.push("all")
  local ok = pcall(function()
    local spots = G.newCanvas(2, 1, { dpiscale = 1 })
    G.reset()
    G.setCanvas(spots)
    G.clear(0, 0, 0, 0)
    local w, h = image:getDimensions()
    for i, at in ipairs({ { 384, 96 }, { 64, 400 } }) do
      G.draw(image, G.newQuad(at[1], at[2], 1, 1, w, h), i - 1, 0)
    end
    G.setCanvas()
    local data = spots:newImageData()
    local _, _, _, a = data:getPixel(0, 0)
    local _, _, _, b = data:getPixel(1, 0)
    across, down = a > 0.5, b > 0.5
    data:release()
    spots:release()
  end)
  G.pop()
  return ok and across or false, ok and down or false
end

--- Its part from x, y over the DS picture and `ox`, `oy` more on each side: where it is filled it goes
--- on, elsewhere as its mirror image.
function Gen5.backdrop(put, quad, image, x, y, ox, oy, across, down)
  local w, h = across and 256 + 2 * ox or 256, down and 192 + 2 * oy or 192
  local nx, ny = across and 0 or math.ceil(ox / 256), down and 0 or math.ceil(oy / 192)
  quad:setViewport(across and x - ox or x, down and y - oy or y, w, h, image:getWidth(), image:getHeight())
  for i = -nx, nx do
    for j = -ny, ny do
      local flipX, flipY = i % 2 == 1, j % 2 == 1
      put(image, quad, across and -ox or (flipX and i + 1 or i) * 256, down and -oy or (flipY and j + 1 or j) * 192,
        0, flipX and -1 or 1, flipY and -1 or 1)
    end
  end
end

--- deps = { Wide = src/gen4wide.lua, World = src/gen5world.lua, option(key, default), log }. Returns the adapter: install(),
--- step(game), apply() the options, remove(); .active, .stats.
function Gen5.new(deps)
  local A = { active = false, fill = false, fit = false, stats = {} }
  local G, Wide = love.graphics, deps.Wide
  local undo
  local world, fails = nil, 0

  local function fail(err)
    fails = fails + 1
    A.stats.error = tostring(err)
    if fails == 1 then deps.log:warn("Battle Scene: %s", tostring(err)) end
  end

  function A.apply()
    A.enabled = deps.option("battle_scene", "classic") ~= "classic"
    A.fill = deps.option("fill_screen", true) == true
    A.fit = deps.option("battle_fit", true) == true
  end

  --- Each frame: the map's battle spots searched a little while its field is up, and the place a
  --- battle will be in made ready while the way into it covers the screen.
  local made
  function A.step(game)
    if not (A.active and A.enabled and world and fails < 3 and type(game) == "table") then return end
    if game.mode == "field" then
      made = nil
      local ok, err = pcall(world.plan, world, game)
      if not ok then fail(err) end
    elseif game.mode == "encounter" and not made then
      local ok, done, err = pcall(function()
        local Camera = require("src.core.game5.battle.Camera")
        return world:ready(game, Camera.project(Camera.action))
      end)
      if not ok or err then fail(err or done) end
      made = done or not ok
    end
  end

  -- a battle's spot on the map, or nil: the game's own arena. Battles held elsewhere than where the
  -- player stands (a link battle, a recording, the Battle Subway, a lesson) keep theirs.
  local at = {}
  local function spotOf(b, route)
    local game, place = b.game, b.place
    if not (A.enabled and world and fails < 3 and game and place) then return nil end
    if at.place == place then return at.spot end
    at.place, at.spot = place, nil
    if place == route or b.kind == "tutorial" or b.facility or b.duel or b.tape then return nil end
    local ok, spot = pcall(function()
      local zone = game.field:zone(game.player.map)
      return zone and zone.background == place.background and world:spot(game) or nil
    end)
    if not ok or world.error then fail(world.error or spot) end
    at.spot = ok and spot or nil
    A.stats.spot = at.spot and ("%d,%d score %.2f"):format(at.spot.x, at.spot.z, at.spot.score) or "none"
    return at.spot
  end

  function A.install()
    if A.active then return true end
    local ok, err = pcall(function()
      local View = require("src.core.game5.battle.View")
      local Motion = require("src.core.game5.battle.Motion")
      local hasCamera, Camera = pcall(require, "src.core.game5.battle.Camera")
      local Party = require("src.core.game5.battle.BattleParty")
      local FieldLayer = require("src.core.ds.FieldLayer")
      for _, f in ipairs({ { View, "draw" }, { Motion, "camera" }, { Motion, "actor" }, { Party, "owns" }, { FieldLayer, "draw" } }) do
        if type(f[1]) ~= "table" or type(f[1][f[2]]) ~= "function" then error("the engine has no " .. f[2], 0) end
      end
      local top, art = 0, nil      -- the picture's first row, and its art, while a battle is drawn
      local actor = Motion.actor
      -- (the battle with nothing under way: a Pokemon's size at rest under this camera, which its
      -- way out of the Ball or into one is measured by)
      local still, of = {}, {}
      setmetatable(still, of)
      still.effect = false
      -- (doubles and triples on two screens: the camera draws back or in as a move is picked, and the
      -- game's own size changes with it. On the way there is more room over a tall one than at either
      -- end, and it would swell and shrink again: it stays within its sizes at the two ends. The turn of
      -- the next Pokemon begins with a cut, and a way in from there: its size at the end from the cut on)
      local ends = setmetatable({ effect = false }, of)
      local picking = { moves = true, target = true }
      local function turning(b, compact)      -- whether it is under way, and whether only its end counts
        if compact or b.effect or b.mode == "message" or b.mode == "done" then return false end
        if not hasCamera or type(Motion.menuView) ~= "function" or not (Motion.isMulti and Motion.isMulti(b)) then return false end
        local t = math.floor(b.elapsed * 60 + 1e-6)
        local _, share, old, new = Motion.menuView(b, b.cameraStart or Camera.action, t)
        if share > 0 and share < 1 and old ~= new then return true, false end
        local cut = share == 1 and t < 60 and b.format ~= 3 and picking[b.pageBefore] and not picking[b.mode] and b.heroBefore ~= b.hero
        return cut, cut
      end
      local function at_end(elapsed, rows, mon, back, ...)
        ends.elapsed = elapsed
        local p = actor(ends, mon, back, Motion.camera(ends, false), false, ...)
        return p.scale * Gen5.fitted(rows, p.scale, p.ground, top)
      end
      local function fitted(b, mon, back, camera, compact, ...)
        local p = actor(b, mon, back, camera, compact, ...)
        if not (A.fit and art and type(mon) == "table") then return p end
        of.__index = b
        local rest = b.effect and actor(still, mon, back, camera, compact, ...) or p
        local at, _, frame = art:pose(mon, 0, back)
        local rows = Gen5.rows(at, frame)
        local size = Gen5.fitted(rows, rest.scale, rest.ground, top)
        local under, last = turning(b, compact)
        if under then
          local most = at_end(Gen5.TURNED, rows, mon, back, ...)
          if not last then most = math.max(most, at_end(0, rows, mon, back, ...)) end
          size = math.min(size, most / rest.scale)
        end
        if size < 1 then
          p.scale = p.scale * size
          A.stats.fitted = size
        end
        return p
      end
      Motion.actor = fitted
      -- (0.4.32 on: a move's own backdrop, a picture that repeats, cut to the DS picture's size)
      local wx, wy = 0, 0          -- how much further the picture goes, while a wide one is drawn
      local hasStage, Stage = pcall(require, "src.core.game5.battle.MoveStage")
      local backdrop = hasStage and type(Stage) == "table" and type(Stage.backdrop) == "function" and Stage.backdrop
      local window, fills = nil, setmetatable({}, { __mode = "k" })
      local function wider(...)
        if wx <= 0 and wy <= 0 then return backdrop(...) end
        local put = G.draw
        G.draw = function(image, quad, ...)
          if select("#", ...) > 0 or type(quad) ~= "userdata" or not quad.getViewport then return put(image, quad, ...) end
          local x, y, w, h = quad:getViewport()
          if w ~= 256 or h ~= 192 then return put(image, quad) end
          window = window or G.newQuad(0, 0, 1, 1, 1, 1)
          local f = fills[image]
          if not f then
            G.draw = put
            f = { Gen5.filled(G, image) }
            fills[image] = f
          end
          Gen5.backdrop(put, window, image, x, y, wx, wy, f[1], f[2])
        end
        local okB, errB = pcall(backdrop, ...)
        G.draw = put
        if not okB then error(errB, 0) end
      end
      if backdrop then Stage.backdrop = wider end
      local draw = View.draw
      local function first(view, ...)
        art = view.art
        local ok, err = pcall(draw, view, ...)
        art, top, wx, wy = nil, 0, 0, 0
        if not ok then error(err, 0) end
      end
      local function mine(view, b, time, screen, ...)
        local game = b.game
        if not (A.fill and game and screen ~= 2) then return first(view, b, time, screen, ...) end
        local more = { ... }
        Wide.draw(G, FieldLayer, game, true, game.host, function(layer)
          if not layer then return first(view, b, time, screen, unpack(more)) end
          A.stats.wide = (A.stats.wide or 0) + 1
          G.scale(2)
          local ox, oy = layer.x / 2, layer.y / 2
          top = -oy
          -- (one screen: the Bag and the party cover the arena, which isn't drawn then)
          if not screen and (Party.owns(b.mode) or b.mode == "bag") then
            view.art:background(b, b.age, Motion.camera(b, true))
            G.setColor(0, 0, 0, Gen5.DIM)
            G.rectangle("fill", -ox, -oy, 256 + 2 * ox, 192 + 2 * oy)
            G.setColor(1, 1, 1)
            return first(view, b, time, screen, unpack(more))
          end
          wx, wy = ox, oy
          Wide.fills(G, ox, oy, function() first(view, b, time, screen, unpack(more)) end)
        end)
      end
      View.draw = mine
      -- Battle Scene (an engine without what it draws through: the game's own arenas)
      local okL, Lighting, Arena, Scene = pcall(function()
        local L = require("src.core.game5.battle.Lighting")
        local S = require("src.core.game5.battle.MoveScene")
        if type(L.draw) ~= "function" or type(L.tint) ~= "function" or type(S.live) ~= "function" then error("the engine has no arena", 0) end
        return L, require("src.core.game5.battle.Arena"), S
      end)
      local arena, mapped = okL and Lighting.draw or nil, nil
      if okL and deps.World then
        world = deps.World.new(G)
        A.world = world
        mapped = function(lighting, time, camera, b, ...)
          local spot = b and spotOf(b, Arena.route)
          if not spot then return arena(lighting, time, camera, b, ...) end
          -- (the arena's sky alone: not its floor, nor what the Pokemon stand on)
          local put = G.draw
          G.draw = function(mesh, ...)
            if mesh == lighting.stage or mesh == lighting.meshes[lighting.ground] then return end
            return put(mesh, ...)
          end
          local okA, errA = pcall(arena, lighting, time, camera, b, ...)
          G.draw = put
          if not okA then error(errA, 0) end
          local live = Scene.live(b)
          local layer = live and live.layers and live.layers.field
          if layer and layer.hidden then return end
          local ok, drawn, err = pcall(world.draw, world, b.game, spot, camera)
          if not (ok and drawn) then
            fail(ok and err or drawn)
            at.spot = nil
            return arena(lighting, time, camera, b, ...)
          end
          A.stats.drawn = (A.stats.drawn or 0) + 1
          local tint = Lighting.tint(layer)
          if tint[4] > 0 then
            G.push("all")
            G.setShader()
            G.setDepthMode()
            G.setColor(tint[1] / 31, tint[2] / 31, tint[3] / 31, tint[4])
            G.rectangle("fill", 0, 0, 256, 192)
            G.pop()
          end
          G.setColor(1, 1, 1)
        end
        Lighting.draw = mapped
      elseif not okL then deps.log:warn("Battle Scene: %s", tostring(Lighting)) end
      undo = function()
        if mapped and Lighting.draw == mapped then Lighting.draw = arena end
        if View.draw == mine then View.draw = draw end
        if Motion.actor == fitted then Motion.actor = actor end
        if backdrop and Stage.backdrop == wider then Stage.backdrop = backdrop end
      end
    end)
    if not ok then return false, err end
    A.active = true
    A.apply()
    return true
  end

  function A.remove()
    if undo then undo() end
    if world then world:release() end
    undo, world, A.world, A.active = nil, nil, nil, false
  end

  return A
end

return Gen5
