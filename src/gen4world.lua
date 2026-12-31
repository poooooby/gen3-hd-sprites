-- HeartGold and SoulSilver: the battle's 3D world. The game keeps its field, its own 3D models of
-- the map, while a battle is on; here it is drawn again round a battle spot, under a battle's
-- camera (the field scene takes one in scene.shot, as its own wipes for the legendary Pokemon do).
-- Nothing of the game's is copied or kept: its scene draws, from the player's cartridge.
--
--   World.new(G, Wide)              a world (one per game); Wide = src/gen4wide.lua; w.wide: battles
--                                   fill the window, so what is made ahead is made that wide
--   w:plan(game)                    a step of the map's battle spots, ahead of any battle
--   w:spot(game, battle)            the battle's spot { x, z, y }, or nil (none on this map)
--   w:draw(game, spot, host)        the picture: a sheet { image, w, h } (Wide.sheet), the world under
--                                   the DS picture and as far round it as host, a layer of the
--                                   engine's (src/core/ds/FieldLayer.lua), is wider; nil: no wider
--
-- Units: the field's, 16 to a tile, x east, y up, z south. DS pixels: 256 x 192.

local World = {}
World.__index = World

-- the camera: angle out of 65536 below the horizon, fov the half angle; about seven tiles away
World.PITCH, World.HALF_FOV, World.DIST = 30, 17.5, 128
-- where the battlers' feet are drawn (DS pixels; ours are behind the text box)
World.FEET = { own = { 64, 146 }, foe = { 192, 88 } }
-- the near plane, this far (units) in front of the player's Pokemon: a tree or a wall between it
-- and the camera is cut away
World.CLEAR = 26
World.LIST, World.APART, World.GOOD = 8, 7, 0.9    -- a map's spots; tiles between two; of the best score
World.STEP_SEC = 0.001                              -- a frame's share of the search
World.LEVEL = 6                                     -- the ground's rise a spot allows (units)

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

--- The camera the field scene is given, and the ground under both battlers from the point it looks
--- at: { own = { dx, dz }, foe = { dx, dz } } in units.
function World.camera()
  local rad = math.rad(World.PITCH)
  local sin, cos, inv = math.sin(rad), math.cos(rad), 1 / World.DIST
  local s = 96 * inv / math.tan(math.rad(World.HALF_FOV))
  local at = {}
  for who, p in pairs(World.FEET) do
    -- (the ground, dy = 0: v = s * dz * sin / q, q = 1 - dz * cos * inv)
    local u, v = (p[1] - 128) / s, (p[2] - 96) / s
    local dz = v / (sin + v * cos * inv)
    at[who] = { u * (1 - dz * cos * inv), dz }
  end
  local near = World.DIST - at.own[2] * cos - World.CLEAR
  local shot = { angle = 65536 - floor(World.PITCH / 360 * 65536 + 0.5), inv = inv, near = max(8, near),
                 far = 1700, fov = floor(World.HALF_FOV / 360 * 65536 + 0.5) }
  return shot, at
end

--- The tiles a battle needs round its spot (the tile the camera looks at): { dx, dz, weight }.
--- Round both Pokemon first, then between them, then what stands before the camera.
function World.needs(at)
  local want, order = {}, {}
  local function add(x, z, w)
    local k = x * 1000 + z
    if not want[k] then
      want[k] = { x, z, w }
      order[#order + 1] = want[k]
    elseif want[k][3] < w then want[k][3] = w end
  end
  local function tile(u) return floor(u / 16 + 0.5) end
  local own, foe = at.own, at.foe
  for _, p in ipairs({ own, foe }) do
    for dx = -1, 1 do for dz = -1, 1 do
      add(tile(p[1]) + dx, tile(p[2]) + dz, (dx == 0 and dz == 0) and 8 or 3)
    end end
  end
  for i = 1, 5 do
    local t = i / 6
    add(tile(own[1] + (foe[1] - own[1]) * t), tile(own[2] + (foe[2] - own[2]) * t), 2)
  end
  for dx = -2, 2 do add(tile(own[1]) + dx, tile(own[2]) + 2, 1) end
  return order
end

function World.new(G, Wide)
  local w = setmetatable({ G = G, Wide = Wide, maps = {} }, World)
  w.shot, w.at = World.camera()
  w.need = World.needs(w.at)
  for _, n in ipairs(w.need) do w.most = (w.most or 0) + n[3] end
  return w
end

-- a tile: 1 open ground, 0.6 tall grass, nil not to stand on; and its height
local GRASS = { [2] = true, [3] = true }
local BRIDGE = { [115] = true, [34] = true }
local LEDGE = { [56] = true, [57] = true, [58] = true, [59] = true }    -- jumped over
local STEP = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function ground(world, map, x, z, water)
  local foot = world:canStand(map, x, z, nil, nil, true)
  local open
  if water then open = not foot and world:canStand(map, x, z, nil, { travel = "surf" }, true)
  else open = foot end
  if not open then return nil end
  local tile = world:tile(map, x, z) or 0
  -- (a bridge has two floors: which one would be anyone's guess)
  local y = world:height(map, x, z)
  if BRIDGE[tile % 256] or abs(world:height(map, x, z, 0x10000) - y) > World.LEVEL then return nil end
  return (GRASS[tile % 256] and not water) and 0.6 or 1, y
end

--- The map's best spots, the search in a coroutine: a list { x, z, y, score }, at most LIST of them,
--- APART tiles from each other, none under GOOD of the best. `pause` is called between tiles.
--- Only ground that can be walked (or surfed) to from px, pz counts: round a room, the empty dark is
--- open ground to the game too. Second result: reach(x, z), whether a tile is of that ground.
function World.search(world, map, water, need, most, pause, px, pz)
  local x0, z0, x1, z1 = world:bounds(map)
  if not x0 then return {}, function() return true end end
  local open, high, reach = {}, {}, {}
  local wide = x1 - x0
  local function pass(x, z)
    local cell = world:cell(map, x, z)
    local tile = cell and cell.map == map and world:tile(map, x, z)
    return tile and (tile < 0x8000 or LEDGE[tile % 256])
  end
  local todo = { px, pz }
  if px >= x0 and px < x1 and pz >= z0 and pz < z1 then reach[(pz - z0) * wide + px - x0] = true end
  while #todo > 0 do
    local z, x = table.remove(todo), table.remove(todo)
    for d = 1, 4 do
      local tx, tz = x + STEP[d][1], z + STEP[d][2]
      if tx >= x0 and tx < x1 and tz >= z0 and tz < z1 then
        local i = (tz - z0) * wide + tx - x0
        if reach[i] == nil then
          reach[i] = pass(tx, tz) and true or false
          if reach[i] then todo[#todo + 1] = tx todo[#todo + 1] = tz end
        end
      end
    end
    pause()
  end
  for z = z0, z1 - 1 do
    for x = x0, x1 - 1 do
      local i = (z - z0) * wide + x - x0
      if reach[i] then open[i], high[i] = ground(world, map, x, z, water) end
      pause()
    end
  end
  local found = {}
  for z = z0, z1 - 1 do
    for x = x0, x1 - 1 do
      local y = high[(z - z0) * wide + x - x0]
      if y then
        local score = 0
        for n = 1, #need do
          local d = need[n]
          local tx, tz = x + d[1], z + d[2]
          local i = (tx >= x0 and tx < x1 and tz >= z0 and tz < z1) and (tz - z0) * wide + tx - x0 or nil
          local o = i and open[i]
          if o and abs(high[i] - y) <= World.LEVEL then score = score + d[3] * o
          elseif d[3] == 8 then score = nil break end
        end
        if score then found[#found + 1] = { x = x, z = z, y = y, score = score / most } end
        pause()
      end
    end
  end
  table.sort(found, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.z ~= b.z then return a.z < b.z end
    return a.x < b.x
  end)
  -- the best, then each time the good one farthest from those taken: spread over the whole map
  local list, good = {}, 0
  while found[good + 1] and found[good + 1].score >= found[1].score * World.GOOD do
    good = good + 1
    found[good].far = math.huge
  end
  local take = found[1]
  while take and #list < World.LIST do
    list[#list + 1] = take
    local last, far = take, World.APART - 1
    take = nil
    for n = 1, good do
      local f = found[n]
      f.far = min(f.far, max(abs(f.x - last.x), abs(f.z - last.z)))
      if f.far > far then take, far = f, f.far end
      pause()
    end
  end
  return list, function(x, z)
    return x < x0 or x >= x1 or z < z0 or z >= z1 or reach[(z - z0) * wide + x - x0] == true
  end
end

local function clock() return love.timer and love.timer.getTime() or 0 end

-- the map's search, begun once: its entry { list = the spots when done, co }. Begun again where the
-- player has come to a part of the map the last one didn't reach (over a warp, another floor).
local function entry(w, game, map, water)
  local key = map .. (water and "w" or "")
  local e = w.maps[key]
  local px, pz = game.player.x, game.player.z
  if e and e.world == game.world and (e.co or not e.reach or e.reach(px, pz)) then return e end
  e = { world = game.world }
  w.maps[key] = e
  e.co = coroutine.create(function()
    local n = 0
    return World.search(game.world, map, water, w.need, w.most, function()
      n = n + 1
      if n % 16 == 0 and e.till and clock() >= e.till then coroutine.yield() end
    end, px, pz)
  end)
  return e
end

local function advance(e, till)
  if not e.co then return end
  e.till = till
  local ok, list, reach = coroutine.resume(e.co)
  if not ok then e.list, e.co, e.error = {}, nil, tostring(list)
  elseif coroutine.status(e.co) == "dead" then e.list, e.reach, e.co = list, reach, nil end
end

--- The Ecruteak Gym's one spot, for all its battles: between the candles by its door, looking up the
--- start of the path, which the player sees on coming in. The turns of that path over the pit are the
--- gym's secret, so the light ends before them: GLOW is its middle and half its size (DS pixels).
World.GYM = { x = 15, z = 51.4, score = 1 }
World.GLOW = { 128, 118, 200, 116 }
local NOGLOW = { 0, 0, 0, 0 }
local function gym(map)
  local ok, Gym = pcall(require, "src.core.game4.EcruteakGym")
  return ok and type(Gym) == "table" and Gym.map ~= nil and Gym.map == map and Gym or nil
end

--- A cave that needs Flash is black but for a circle round the player, who isn't in the battle's
--- picture: it is drawn as if it needed none, and so is the gym of black fog. Runs draw(shade, glow):
--- the light it is seen in, dim until Flash was used, and the gym's.
World.DIM = { 0.62, 0.64, 0.74 }
function World.lit(game, map, draw)
  local Gym = gym(map)
  if Gym then
    Gym.map = nil
    local okD, err = pcall(draw, nil, World.GLOW)
    Gym.map = map
    if not okD then error(err, 0) end
    return
  end
  local ok, Weather = pcall(require, "src.core.game4.field.Weather")
  local dark = ok and type(Weather) == "table" and Weather.dark
  if type(dark) ~= "function" or not dark(game.world:weather(map)) then return draw(nil) end
  Weather.dark = function() return false end
  local okD, err = pcall(draw, not (game.player.flags and game.player.flags["2419"]) and World.DIM or nil)
  Weather.dark = dark
  if not okD then error(err, 0) end
end

-- the engine outlines its models, and with them the picture's own edge, a line where it is mirrored:
-- the pixels beside the edge stand for it
local INSIDE = [[
  uniform vec2 rim;
  uniform vec4 glow;
  vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {
    if (glow.z > 0.0) color.rgb *= 1.0 - smoothstep(0.55, 1.0, length((uv - glow.xy) / glow.zw));
    return vec4(Texel(tex, clamp(uv, rim, 1.0 - rim)).rgb * color.rgb, 1.0);
  }
]]

-- the size of what is drawn on, in the game's units (512 x 384 a DS picture), and its samples
local function span(game, host)
  if host then return host.width, host.height, host.modelDpi or 1 end
  return 512, 384, game.modelDpi or 1
end

-- the picture's canvas, made again when the screen's shape or samples (High Res Models) change
local function canvases(self, w, h, dpi)
  if self.view and self.dpi == dpi and self.w == w and self.h == h then return end
  if self.view then self.view:release() end
  local G = self.G
  self.w, self.h, self.dpi = w, h, dpi
  self.view = G.newCanvas(w, h, { dpiscale = dpi })
  self.inside = self.inside or G.newShader(INSIDE)
  self.inside:send("rim", { 3 / (w * dpi), 3 / (h * dpi) })
end

function World:plan(game)
  local p = game.player
  if not (p and p.map and game.world) or gym(p.map) then return end
  -- (made ahead, so the first battle doesn't wait for them)
  canvases(self, span(game, self.wide and game.wide or nil))
  local e = entry(self, game, p.map, false)
  if e.co then return advance(e, clock() + World.STEP_SEC) end
  if p.travel == "surf" then
    e = entry(self, game, p.map, true)
    if e.co then advance(e, clock() + World.STEP_SEC) end
  end
end

--- A step of what a battle needs, while the swirl into it still covers the screen: the search's rest
--- in small shares, then the picture once, so its land is loaded. True when all is ready.
function World:ready(game, battle)
  local p = game.player
  if not (p and p.map and game.world and game.scene) then return true end
  local e = not gym(p.map) and entry(self, game, p.map, battle.terrain == 7)
  if e and e.co then
    advance(e, clock() + World.STEP_SEC * 2)
    return false
  end
  local spot = self:spot(game, battle)
  if spot then self:draw(game, spot, self.wide and game.wide or nil) end
  return true
end

function World:spot(game, battle)
  local p = game.player
  if not (p and p.map and game.world and game.scene) then return nil end
  if gym(p.map) then
    local s = World.GYM
    s.y = game.world:height(p.map, floor(s.x), floor(s.z))
    return s
  end
  local e = entry(self, game, p.map, battle.terrain == 7)
  -- (not searched to its end yet: the rest now)
  while e.co do advance(e, nil) end
  local best, near
  for _, s in ipairs(e.list) do
    local d = (s.x - p.x) ^ 2 + (s.z - p.z) ^ 2
    if not near or d < near then best, near = s, d end
  end
  return best
end

function World:release()
  if self.view then self.view:release() end
  if self.inside then self.inside:release() end
  if self.sheet then self.sheet.image:release() end
  self.view, self.sheet, self.inside = nil, nil, nil
end

-- The field scene draws as wide as the layer it is given, but leans its camera for it, and the
-- battlers' feet would leave the ground: it is told of a DS picture until its camera is set, and of
-- the layer from its first material on.
local function widened(scene, Shading, w, h, draw)
  local prepare, bind = scene.prepareScreen, Shading.bind
  scene.prepareScreen = function(s, ...)
    prepare(s, ...)
    s.spanX, s.spanY = 512, 384
  end
  Shading.bind = function(program, ...)
    if program == scene.shader then
      scene.spanX, scene.spanY = w, h
      program:send("dots", { w / 2, h / 2 })
    end
    return bind(program, ...)
  end
  local ok, err = pcall(draw)
  scene.prepareScreen, Shading.bind = nil, bind
  scene.spanX, scene.spanY = w, h
  if not ok then error(err, 0) end
end

-- what the scene and its world lend the battle's picture, each put back after it
local KEEP = { "shot", "zoom", "tilt", "trail", "view", "over", "shown", "light", "passage", "lifting", "pass" }

function World:draw(game, spot, host)
  local G, scene, world = self.G, game.scene, game.world
  local w, h, dpi = span(game, host)
  canvases(self, w, h, dpi)
  local Actors, Trees = require("src.core.game4.Actors"), require("src.core.game4.field.Trees")
  local kept = {}
  for _, k in ipairs(KEEP) do kept[k] = scene[k] end
  local objects, focus, legend = rawget(world, "objects"), world.focus, world.legend
  local all = world.objects
  scene.shot, scene.zoom, scene.tilt = self.shot, 1, 0
  self.shot.reach = max(1, w / 512, h / 384)
  scene.passage, scene.lifting, scene.pass = nil, nil, nil
  self.trail = self.trail or setmetatable({}, getmetatable(scene.trail))
  scene.trail = self.trail
  world.focus, world.legend = { x = spot.x, z = spot.z, y = spot.y }, nil
  -- (nobody walks through the battle: of the map's objects only the doors, models and trees)
  world.objects = function(self_, map)
    local list = {}
    for _, o in ipairs(all(self_, map)) do
      if Actors.models[o.sprite] or Actors.doors[o.sprite] or o.sprite == Trees.bare then list[#list + 1] = o end
    end
    return list
  end
  local hero = { x = spot.x, z = spot.z, y = spot.y, dir = "up", frame = 0, sprite = 0, hidden = true }
  local fieldHost = game.fieldHost
  local ox, oy = (w - 512) / 4, (h - 384) / 4
  G.push("all")
  local ok, err = pcall(World.lit, game, game.player.map, function(shade, glow)
    G.reset()
    G.setCanvas({ self.view, depthstencil = (host or game).depth })
    G.clear(0, 0, 0, 1, 0, 1)
    if spot.sky then
      G.setColor(spot.sky)
      G.rectangle("fill", 0, 0, w, h / 2)
      G.setColor(1, 1, 1)
    end
    local function draw() scene:draw(game.player.map, spot.x, spot.z, { hero }, game.time) end
    if host then
      game.fieldHost = host
      G.translate(2 * ox, 2 * oy)
      widened(scene, require("src.core.game4.field.Shading"), w, h, draw)
    else draw() end
    local wide, high = 256 + 2 * ox, 192 + 2 * oy
    self.inside:send("glow", glow and { (glow[1] + ox) / wide, (glow[2] + oy) / high, glow[3] / wide, glow[4] / high } or NOGLOW)
    -- (past its edges the picture goes on mirrored: a move that shakes the backdrop shows no gap)
    self.sheet = self.Wide.sheet(G, self.sheet, { ox = ox, oy = oy, dpi = 2 * dpi, shader = self.inside,
      x0 = -ox, y0 = -oy, x1 = 256 + ox, y1 = 192 + oy }, function()
      if shade then G.setColor(shade) end
      G.draw(self.view, -ox, -oy, 0, 0.5, 0.5)
      G.setColor(1, 1, 1)
    end)
  end)
  G.pop()
  game.fieldHost = fieldHost
  world.objects, world.focus, world.legend = objects, focus, legend
  for _, k in ipairs(KEEP) do scene[k] = kept[k] end
  if not ok then return nil, err end
  return self.sheet
end

return World
