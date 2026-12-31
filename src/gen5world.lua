-- Black and White: battles on the map. The game's field, its own 3D models of the map, is drawn under
-- the battle by the battle's own moving camera: the field takes a camera from outside
-- (field.gateCamera, as the entry gates' board has one). Of the arena only the sky is kept, behind it.
-- Nothing of the game's is copied or kept: its scene draws, from the player's cartridge.
--
--   World.new(G)                 a world (one per game)
--   w:plan(game)                 a step of the map's battle spots, ahead of any battle
--   w:ready(game)                a step of what a battle needs, while the way into it plays; true: all done
--   w:spot(game)                 the nearest spot to the player { x, z, y, score }, or nil
--   w:draw(game, spot, camera)   the map on what is being drawn on (it needs a depth buffer), in DS pixels
--
-- Units: the field's, 16 to a tile, x east, y up, z south. The battle's: K of them each.

local World = {}
World.__index = World

World.K = 3.7                                       -- a Pokemon beside the trees and doors of the map
World.FLOOR = 1638 / 4096                           -- the height the battle's Pokemon stand at (its units)
World.LIST, World.APART, World.GOOD = 8, 7, 0.9     -- a map's spots; tiles between two; of the best score
World.LEAST = 0.62                                  -- a spot under this is none: the game's own arena
World.LEVEL = 6                                     -- the ground's rise a spot allows (units)
World.STEP_SEC = 0.001                              -- a frame's share of the search
World.DIM = { 0.62, 0.64, 0.74 }                    -- a dark cave before Flash
World.FAR = 38 * 16

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

-- maps whose floor moves or runs on rails: a gym's lifts, cannons, coaster and dragons, the wheel
local NEVER = { ["zone:63"] = true, ["zone:64"] = true, ["zone:97"] = true, ["zone:98"] = true,
                ["zone:108"] = true, ["zone:114"] = true, ["zone:121"] = true, ["zone:137"] = true }

--- The tiles a battle needs round its spot: { dx, dz, weight, clear }. Ours stands two tiles south of
--- it, theirs two and a half north; `clear`: the camera passes there, so it need only be free of
--- anything tall. A weight of 8 is a must. A fifth value: right before the camera, 1 where it rests, 2
--- where it draws back to, 3 between there and the player's Pokemon, which nothing may hide.
function World.needs()
  local want, order = {}, {}
  local function add(x, z, w, clear, eye)
    local k = x * 1000 + z
    if want[k] then return end
    want[k] = { x, z, w, clear, eye }
    order[#order + 1] = want[k]
  end
  for _, z in ipairs({ 1, 2, -2, -3 }) do add(0, z, 8) end
  for _, z in ipairs({ 1, 2, -2, -3 }) do add(-1, z, 3) add(1, z, 3) end
  for z = -1, 0 do add(0, z, 4) add(-1, z, 2) add(1, z, 2) end
  for x = 0, 2 do for z = 3, 4 do add(x, z, 4, true, x > 0 and 1 or nil) end end
  add(2, 2, 3, true) add(3, 4, 3, true) add(3, 5, 3, true) add(2, 5, 2, true, 3) add(-1, 3, 2, true)
  -- (and as the trainer throws the Ball it is drawn far back)
  add(1, 5, 2, true) add(2, 6, 2, true) add(3, 6, 2, true, 3) add(3, 7, 2, true, 2) add(4, 7, 2, true, 2) add(4, 8, 2, true, 2)
  add(-2, 2, 1) add(-2, 1, 1) add(2, 1, 1) add(-2, -2, 1) add(2, -2, 1)
  return order
end

function World.new(G)
  local w = setmetatable({ G = G, maps = {}, need = World.needs(), most = 0 }, World)
  for _, n in ipairs(w.need) do w.most = w.most + n[3] end
  -- (its camera and the player it is told of, filled in again each frame)
  local far = World.FAR
  local lens = { own = { 0, 0, 0 }, ahead = far, before = far, beside = far }
  local v = { lens = lens }
  w.view = v
  w.shot = {
    project = function() return v.x, v.z, v.scale, v.sin, v.cos, v.inv, lens end,
    axis = function() return v.rx, v.rz, v.raised end,
  }
  return w
end

--- The battle's camera in the field's terms: v filled in for a camera of Camera.project's, round x, z.
function World.look(v, camera, x, z, fy)
  local e, t, K = camera.eye, camera.target, World.K
  local far = sqrt((e.x - t.x) ^ 2 + (e.y - t.y) ^ 2 + (e.z - t.z) ^ 2) * K
  v.x, v.z, v.inv = x + t.x * K / 16, z + t.z * K / 16, 1 / far
  v.scale, v.sin, v.cos = fy / far, camera.back.y, camera.up.y
  v.rx, v.rz, v.raised = camera.right.x, camera.right.z, (t.y - World.FLOOR) * K
  local own = v.lens and v.lens.own
  if own then
    own[1], own[2], own[3] = v.sin, v.cos, v.inv
    -- (how much land to the north and south: little of it behind the camera)
    local level = sqrt(camera.back.x ^ 2 + camera.back.z ^ 2)
    local south = level > 0 and camera.back.z / level or 1
    v.lens.ahead, v.lens.before = World.FAR * max(0.35, min(1, 0.6 + south)), World.FAR * max(0.35, min(1, 0.6 - south))
  end
  return v
end

local function lib(name)
  local ok, m = pcall(require, "src.core.game5.field." .. name)
  return ok and type(m) == "table" and m or nil
end

-- how high a map's ground is: the few maps with floors of their own have their own measure of it
local function measure(field, p)
  local function uses(name) local m = lib(name) return m and m.uses and m.uses(p) and m end
  local m = uses("StoneView") or uses("Winter") or uses("TowerView") or uses("RelicCastle")
  if m and m.height then return function(x, y) return m.height(field, p, x, y) or 0 end end
  m = uses("LeagueFloor")
  if m and m.height then return function(_, y) return m.height(p, y) or 0 end end
  m = p.map == "zone:342" and lib("Effects")
  if m and m.roof then return function(x, y) return m.roof(field, p, x, y) or 0 end end
  m = lib("Forest") or lib("Elevation")
  return function(x, y) return m.height(field, p, x, y) end
end

-- a player of the map who stands nowhere: what the field is asked about
local function nobody(p)
  return setmetatable({ map = p.map, x = -99, y = -99, upper = false }, { __index = function(_, k)
    if k ~= "rail" then return p[k] end
  end })
end

-- tall grass and its darker kinds: the ground whose arena is grass
local GRASS = { [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true }
local LEDGE = { [114] = true, [115] = true, [117] = true }     -- jumped over
local STEP = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

--- The map's best spots, the search in a coroutine: a list { x, z, y, score }, at most LIST of them,
--- APART tiles from each other, none under LEAST or GOOD of the best. `pause` is called on the way. Only
--- ground that can be walked or surfed to from the player counts. Second result: reach(x, z), whether a
--- tile is of that ground.
function World.search(field, p, water, need, most, pause)
  local zone, me = field:zone(p.map), nobody(p)
  local m = zone.matrix
  local wide, tall = m.width * 32, m.height * 32
  -- 1 open ground, 0.6 tall grass, 0 only free to look over; nil: something stands there
  local open, high, way, reach = {}, {}, {}, {}
  local level = measure(field, me)
  for cy = 0, m.height - 1 do
    for cx = 0, m.width - 1 do
      local index, owner = field:cell(me, cx, cy)
      if index and field:mapName(owner) == p.map then
        local block = field:block(index)
        pause(true)
        for y = cy * 32, cy * 32 + 31 do
          for x = cx * 32, cx * 32 + 31 do
            local attr, flags = field:surface(me, x, y)
            if flags then
              local i = y * wide + x
              local wet, solid = flags % 4 == 2, flags % 2 == 1 or attr >= 61 and attr <= 68
              if wet or not solid or LEDGE[attr] then way[i] = true end
              if wet or not solid then
                high[i] = level(x, y)
                local pos = x % 32 + y % 32 * 32
                -- (a bridge has two floors: which one would be anyone's guess)
                local over = block and (block.decks and block.decks[pos] ~= nil or block.logs and block.logs[pos])
                -- (a slope: not the same height at the tile's corners)
                local flat = not over and abs(level(x + 0.4, y + 0.4) - level(x - 0.4, y - 0.4)) <= 2
                  and abs(level(x + 0.4, y - 0.4) - level(x - 0.4, y + 0.4)) <= 2
                if not flat or wet ~= water then open[i] = 0
                else open[i] = (not wet and GRASS[attr]) and 0.6 or 1 end
              end
            end
            pause()
          end
        end
      end
    end
  end
  -- (a gym's curtains, closed: nothing is seen through them)
  local shut = {}
  for _, c in ipairs(field.curtains and field:curtains(me) or {}) do
    for x = c.x, c.x + 6 do open[c.y * wide + x], shut[c.y * wide + x] = nil, true end
  end
  -- (an outdoor map with no land beyond it ends in black: not with that in view)
  local bounded = not zone.indoor and not m.owners
  local function rim(x, z)
    if not bounded then return false end
    for n = 1, 2 do
      if not field:cell(me, floor(x / 32), floor(z / 32) - n) then return true end
    end
    return false
  end
  local px, py = p.x, p.y
  local todo = {}
  if px >= 0 and px < wide and py >= 0 and py < tall then
    reach[py * wide + px] = true
    todo[1], todo[2] = px, py
  end
  while #todo > 0 do
    local y, x = table.remove(todo), table.remove(todo)
    for d = 1, 4 do
      local tx, ty = x + STEP[d][1], y + STEP[d][2]
      local i = ty * wide + tx
      if tx >= 0 and tx < wide and ty >= 0 and ty < tall and way[i] and not reach[i] then
        reach[i] = true
        todo[#todo + 1] = tx
        todo[#todo + 1] = ty
      end
    end
    pause()
  end
  local found = {}
  for i in pairs(reach) do
    if (open[i] or 0) > 0 then
      local x, z, y, score, near1, near2 = i % wide, floor(i / wide), high[i], 0, false, false
      for n = 1, #need do
        local d = need[n]
        local tx, tz = x + d[1], z + d[2]
        local at = tx >= 0 and tx < wide and tz >= 0 and tz < tall and tz * wide + tx or -1
        local o = open[at]
        if shut[at] then score = nil break
        elseif d[4] then
          if o and high[at] - y <= World.LEVEL then score = score + d[3]
          elseif d[5] == 3 then score = nil break
          elseif d[5] == 1 then near1 = true
          elseif d[5] then near2 = true end
        elseif o and o > 0 and reach[at] and abs(high[at] - y) <= World.LEVEL then score = score + d[3] * o
        elseif d[3] == 8 then score = nil break end
      end
      score = score and score / most
      if score and score >= (near2 and World.LEAST + 0.12 or World.LEAST) then
        if near1 then score = score * 0.88 end
        if near2 then score = score * 0.88 end
        if rim(x, z) then score = score * 0.85 end
        found[#found + 1] = { x = x, z = z, y = y, score = score }
      end
    end
    pause()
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
  return list, function(x, y) return x < 0 or x >= wide or y < 0 or y >= tall or reach[y * wide + x] == true end
end

local function clock() return love.timer and love.timer.getTime() or 0 end

--- Whether the map is one battles can be set in.
function World.takes(game)
  local p, field = game.player, game.field
  if not (p and p.map and field and field.ids) or NEVER[p.map] or p.rail then return false end
  if field:isRailMap(p.map) then return false end
  local rails = lib("RailCamera")
  if rails and rails.uses and rails.uses(nobody(p)) then return false end
  local zone = field:zone(p.map)
  return zone and zone.matrix and true or false
end

-- the map's search, begun once: its entry { list = the spots when done, co }. Begun again where the
-- player has come to a part of the map the last one didn't reach (over a warp, another floor).
local function entry(w, game)
  local p = game.player
  local s = p.services
  local water = s ~= nil and s.surf == p.map
  local key = ("%s/%s/%s"):format(p.map, tostring(p.season), water and "w" or "g")
  local e = w.maps[key]
  if e and (e.co or not e.reach or e.reach(p.x, p.y)) then return e end
  e = {}
  w.maps[key] = e
  local from = nobody(p)
  from.x, from.y = p.x, p.y
  e.co = coroutine.create(function()
    local n = 0
    return World.search(game.field, from, water, w.need, w.most, function(now)
      n = n + 1
      if (now or n % 16 == 0) and e.till and clock() >= e.till then coroutine.yield() end
    end)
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

function World:plan(game)
  if not World.takes(game) then return end
  local e = entry(self, game)
  if e.co then advance(e, clock() + World.STEP_SEC) end
end

function World:spot(game)
  if not World.takes(game) then return nil end
  local e, p = entry(self, game), game.player
  -- (not searched to its end yet: the rest now)
  while e.co do advance(e, nil) end
  self.error = e.error
  local best, near
  for _, s in ipairs(e.list) do
    local d = (s.x - p.x) ^ 2 + (s.z - p.y) ^ 2
    if not near or d < near then best, near = s, d end
  end
  return best
end

--- The search's rest in small shares, then the place once, unseen, so its land is loaded.
function World:ready(game, camera)
  if not World.takes(game) then return true end
  local e = entry(self, game)
  if e.co then
    advance(e, clock() + World.STEP_SEC * 2)
    return false
  end
  local spot = self:spot(game)
  if spot then
    local G = self.G
    local small = G.newCanvas(32, 24, { dpiscale = 1 })
    local depth = G.newCanvas(32, 24, { dpiscale = 1, format = "depth16", readable = false })
    G.push("all")
    G.reset()
    G.setCanvas({ small, depthstencil = depth })
    G.clear(0, 0, 0, 1, 0, 1)
    G.scale(1 / 8)
    local ok, err = self:draw(game, spot, camera)
    G.pop()
    small:release()
    depth:release()
    if not ok then return true, err end
  end
  return true
end

-- what the field and its scene lend the battle's picture, each put back after it: the camera, and
-- whatever moves or rides with the player
local FIELD = { "gateCamera", "hideActors", "zoom", "tilt", "animation", "fall", "liftMotion", "cannonFlight", "float", "fishing" }
local SCENE = { "view", "pass", "people" }

-- The land at the map's rim belongs to no map, and has buildings the player's doesn't know (the game
-- never comes near enough to load it): that land without them.
local function lenient(scene)
  local block, field = scene.block, scene.field
  return function(s, index, zone, p)
    local ok, made = pcall(block, s, index, zone, p)
    if ok then return made end
    local source = field:block(index)
    if not source then return {} end
    local r = source.r
    local bare = setmetatable({ r = setmetatable({ u32 = function(at) return at == source.props and 0 or r.u32(at) end }, { __index = r }) }, { __index = source })
    local own = rawget(field, "block")
    field.block = function() return bare end
    ok, made = pcall(block, s, index, zone, p)
    field.block = own
    if not ok then error(made, 0) end
    return made
  end
end

function World:draw(game, spot, camera)
  local G, field, p = self.G, game.field, game.player
  local scene = field:view()
  local Camera, Dark = require("src.core.game5.battle.Camera"), require("src.core.game5.field.Dark")
  local kept, seen = self.kept or {}, self.seen or {}
  self.kept, self.seen = kept, seen
  for _, k in ipairs(FIELD) do kept[k] = field[k] end
  for _, k in ipairs(SCENE) do seen[k] = scene[k] end
  local me = self.me
  if not me or self.of ~= p then
    me = nobody(p)
    self.me, self.of = me, p
  end
  me.map, me.x, me.y = p.map, spot.x, spot.z
  World.look(self.view, camera, spot.x, spot.z, Camera.fy)
  self.shot.map = p.map
  for _, k in ipairs(FIELD) do field[k] = nil end
  field.gateCamera, field.hideActors, field.zoom, field.tilt, scene.pass = self.shot, true, 1, 0, nil
  local overlay, radius = rawget(scene, "overlay"), Dark.radius
  scene.overlay = function() end
  local block = rawget(scene, "block")
  scene.block = lenient(scene)
  local dark = Dark.uses(field, p) and not Dark.lit(p)
  Dark.radius = function() return 0 end
  local depth = G.getStackDepth()
  G.push("all")
  local ok, err = pcall(function()
    G.clear(false, false, 1)
    -- (the battle's picture is a little narrower than the field's)
    G.translate(128, 0)
    G.scale(Camera.fx / Camera.fy, 1)
    G.translate(-128, 0)
    scene:draw(me, game.time, 0, 0)
  end)
  while G.getStackDepth() > depth do G.pop() end
  Dark.radius, scene.overlay, scene.block = radius, overlay, block
  for _, k in ipairs(FIELD) do field[k] = kept[k] end
  for _, k in ipairs(SCENE) do scene[k] = seen[k] end
  if ok and dark then
    G.push("all")
    G.setShader()
    G.setDepthMode()
    G.setBlendMode("multiply", "premultiplied")
    G.setColor(World.DIM)
    G.rectangle("fill", 0, 0, 256, 192)
    G.pop()
  end
  return ok, err
end

function World:release() self.maps, self.me, self.of = {}, nil, nil end

return World
