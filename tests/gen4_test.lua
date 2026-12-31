-- luajit tests/gen4_test.lua -- HeartGold's battle world without the game: the camera, the battle
-- spots, the move painter's finer canvases, and every engine function put back on removal.
local passed, failed = 0, 0
local function check(ok, what)
  if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end
local function close(a, b, eps) return math.abs(a - b) < (eps or 1e-6) end

local World = dofile("src/gen4world.lua")
local Gen4 = dofile("src/gen4.lua")

-- the camera: the ground under each battler is drawn at its feet
local shot, at = World.camera()
local pitch = (65536 - shot.angle) / 65536 * 2 * math.pi
local tan = math.tan(shot.fov / 65536 * 2 * math.pi)
for who, p in pairs(World.FEET) do
  local dx, dz = at[who][1], at[who][2]
  local depth = 1 / shot.inv - dz * math.cos(pitch)
  check(close(128 + dx / (depth * tan) * 96, p[1], 0.1), who .. "'s feet across")
  check(close(96 + dz * math.sin(pitch) / (depth * tan) * 96, p[2], 0.1), who .. "'s feet down")
  check(depth > shot.near, who .. " is past the near plane")
end

-- a map of 40 x 30 tiles from its rows: . ground, # wall, " grass, ~ water, _ ledge, = bridge
local function fake(rows)
  local kinds = { ["."] = 0, ["#"] = 0x8000, ['"'] = 2, ["~"] = 16, _ = 0x8000 + 59, ["="] = 115 }
  local w = {}
  function w:bounds() return 0, 0, #rows[1], #rows end
  function w:cell() return { map = 1 } end
  function w:tile(_, x, z) return kinds[(rows[z + 1] or ""):sub(x + 1, x + 1)] end
  function w:height() return 0 end
  function w:canStand(_, x, z, _, state)
    local t = self:tile(1, x, z)
    if not t or t >= 0x8000 then return false end
    if t == 115 then return true end
    return (t == 16) == (state ~= nil and state.travel == "surf")
  end
  return w
end
local function map(f)
  local rows = {}
  for z = 0, 29 do
    local r = {}
    for x = 0, 39 do r[x + 1] = f(x, z) end
    rows[z + 1] = table.concat(r)
  end
  return fake(rows)
end
local w = World.new({}, nil)
local function search(world, water, x, z)
  return World.search(world, 1, water, w.need, w.most, function() end, x, z)
end

local list = search(map(function() return "." end), false, 5, 5)
check(#list > 1 and #list <= World.LIST, "an open map has a few spots")
check(list[1].score == 1, "...the best all open")
for i = 1, #list do for j = i + 1, #list do
  check(math.max(math.abs(list[i].x - list[j].x), math.abs(list[i].z - list[j].z)) >= World.APART, "...apart")
end end
-- the void past a wall is open ground to the game
local room = map(function(x) return x == 18 and "#" or "." end)
local found, reach = search(room, false, 5, 5)
local inside = #found > 0
for _, s in ipairs(found) do if s.x >= 18 then inside = false end end
check(inside, "no spot past a wall")
check(reach(3, 3) and not reach(30, 5), "...and it knows which side was searched")
found = search(map(function(_, z) return z == 14 and "_" or "." end), false, 5, 2)
local over = false
for _, s in ipairs(found) do if s.z > 14 then over = true end end
check(over, "a ledge is jumped over, and the spots are spread out")
found = search(map(function(x) return x < 20 and '"' or "." end), false, 5, 5)
check(#found > 0 and found[1].x > 20, "open ground before tall grass")
check(#search(map(function() return "=" end), false, 5, 5) == 0, "no spot on or under a bridge")
check(#search(map(function() return "~" end), false, 5, 5) == 0, "none on foot on water")
check(#search(map(function() return "~" end), true, 5, 5) > 0, "...but surfing")
check(#search(map(function(x, z) return x < 3 and z < 3 and "." or "#" end), false, 1, 1) == 0, "none in a cupboard")

-- the move painter: its canvases finer, its shader told, and unchanged where the shader isn't known
local made, sent, drew = {}, {}, nil
local G = {
  newCanvas = function(a, b, s)
    local c = { w = a, h = b, dpi = s and s.dpiscale, setFilter = function() end }
    c.release = function() c.gone = true end
    made[#made + 1] = c
    return c
  end,
  newShader = function(src) return { src = src, send = function(_, k, v) sent[k] = v end } end,
  setShader = function(s) G_shader = s end,
  setCanvas = function(c) G_canvas = c end,
  draw = function(c) drew = c end,
  clear = function() return "clear" end,
}
local dpi = 2
local known = "uniform Image mask;\nvec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) { return color; }"
local P = Gen4.painter(G, function() return dpi end)
local shader = P.newShader(known)
local canvas = P.newCanvas(256, 192, { dpiscale = 1 })
P.setCanvas(canvas)
check(G_canvas ~= canvas and G_canvas.dpi == 2, "a finer canvas is painted on")
local first = G_canvas
P.draw(canvas, 0, 0)
check(drew == first, "...and is the one drawn")
P.setShader(shader)
check(G_shader ~= shader and close(sent.unit, 0.5), "the shader is told of its pixels")
shader:send("mask", canvas)
check(sent.mask == first, "...and given the finer mask")
dpi = 4
P.setCanvas(canvas)
check(G_canvas.dpi == 4 and first.gone, "made again when the screen's samples change")
check(P.clear() == "clear", "all else is the game's own")
P = Gen4.painter(G, function() return dpi end)
P.newShader("something else")
canvas = P.newCanvas(256, 192)
P.setCanvas(canvas)
check(G_canvas == canvas, "an unknown shader: as the game has it")
do
  -- another mod's move draws the backdrop with no shader: it reaches the edges; with one, as the game has it
  local bound, got, at = nil, nil, nil
  local H = setmetatable({
    getShader = function() return bound end,
    newQuad = function(...) local q = { ... } q.setViewport = function(_, ...) got = { ... } end return q end,
    draw = function(_, _, x, y) at = { x, y } end,
  }, { __index = G })
  local plain = Gen4.painter(H, function() return 1, 40, 10, "field" end)
  local quad = plain.newQuad(0, 0, 256, 192, 512, 256)
  plain.draw("field", quad, 0, 0)
  check(got[1] == -40 and got[3] == 336 and got[4] == 212 and at[1] == -40 and at[2] == -10, "a backdrop drawn with no shader reaches the edges")
  bound = {}
  plain.draw("field", quad, 0, 0)
  check(got[1] == 0 and got[3] == 256 and at[1] == 0, "...and with a shader not known, as the game has it")
end

-- installed: a battle's backdrop lent and taken back; off, dark or removed: the game's own
love = { graphics = G }
local seen
local ui = { field = { scene = "own", near = "n", far = "f" }, pictures = { scenery = "s" } }
local View = { draw = function(b) seen = { b.ui.field.scene, b.ui.pictures.scenery } if b.boom then error("boom") end end }
local Draw = { frame = function(g) seen = g end, sparkle = function() end }
package.loaded["src.core.game4.battle.View"] = View
package.loaded["src.core.game4.battle.anim.Draw"] = Draw
package.loaded["src.core.game4.battle.Widgets"] = { new = function() end }
local view, frame = View.draw, Draw.frame
local spot, option = { x = 1, z = 1, score = 1 }, "overworld"
local fakeWorld = { new = function() return {
  ready = function() readied = (readied or 0) + 1 return readied == 2 end,
  spot = function() return spot end, draw = function() return { image = "sheet", w = 512, h = 256 } end, plan = function() end, release = function() end } end }
local A = Gen4.new({ World = fakeWorld, log = { warn = function() end }, option = function() return option end })
check(A.install() and A.active, "installed")
local game = { scene = {}, modelDpi = 1 }
local function battle() local b = { game = game, ui = ui } game.battle = b return b end
View.draw(battle())
check(seen[1] == "sheet" and seen[2].image == "sheet", "the world is lent as the backdrop")
check(ui.field.scene == "own" and ui.field.near == "n" and ui.pictures.scenery == "s", "...and taken back")
ui.field = nil
local draws = {}
A.remove()
View.draw = function(b)
  draws[#draws + 1] = b.ui.field and b.ui.field.scene or "none"
  b.ui.field = b.ui.field or { scene = "own" }
end
A.install()
View.draw(battle())
View.draw(battle())
check(#draws == 2 and draws[1] == "none" and draws[2] == "sheet", "the world from the frame after its field is loaded")
A.remove()
View.draw, ui.field = view, { scene = "own", near = "n", far = "f" }
A.install()
local b = battle()
b.transition = true
A.step(game)
A.step(game)
check(readied == 2, "a battle's world is made ready during the swirl")
A.step(game)
check(readied == 2, "...once")
b = battle()
b.boom = true
check(not pcall(View.draw, b) and ui.field.scene == "own", "...after an error too")
Draw.frame(G)
check(seen ~= G and seen.newCanvas ~= G.newCanvas, "moves are painted finer")
spot = nil
View.draw(battle())
check(seen[1] == "own", "no spot: the game's own backdrop")
spot, option = { x = 1, z = 1, score = 1 }, "classic"
A.apply()
View.draw(battle())
check(seen[1] == "own", "CLASSIC: the game's own backdrop")
A.remove()
check(View.draw == view and Draw.frame == frame, "removed: the engine's own functions back")

-- Fill Screen: rectangles as wide as the DS picture go on to the layer's edges, others stay
local Wide = dofile("src/gen4wide.lua")
local function same(a, b) for i = 1, 4 do if a[i] ~= b[i] then return false end end return true end
check(same({ Wide.reach(40, 10, 0, 0, 256, 192) }, { -40, -10, 336, 212 }), "a fade covers the whole layer")
check(same({ Wide.reach(40, 10, 0, 144, 256, 48) }, { -40, 144, 336, 58 }), "the text box's ground goes down and out")
check(same({ Wide.reach(40, 10, 0, 40, 256, 8) }, { -40, 40, 336, 8 }), "a band only out")
check(same({ Wide.reach(40, 10, 16, 144, 216, 32) }, { 16, 144, 216, 32 }), "a box stays")
local filled
local R = { rectangle = function(_, x, _, w) filled = { x, w } end }
local rectangle = R.rectangle
Wide.fills(R, 40, 0, function() R.rectangle("fill", 0, 0, 256, 192) end)
check(filled[1] == -40 and filled[2] == 336 and R.rectangle == rectangle, "love's own rectangle widened and put back")
check(not pcall(Wide.fills, R, 40, 0, function() error("x") end) and R.rectangle == rectangle, "...after an error too")

-- a sheet: every spot of the screen painted where the sheet, repeating, is looked up
local function sheets(ox, oy, x0, y0, x1, y1)
  local tx, ty, sx, sy, stack, box, spots = 0, 0, 1, 1, {}, nil, {}
  local S = {}
  local function nop() end
  S.newCanvas = function() return { setFilter = nop, setWrap = nop, release = nop } end
  S.reset, S.setCanvas, S.clear, S.setShader, S.setBlendMode = nop, nop, nop, nop, nop
  S.push = function() stack[#stack + 1] = { tx, ty, sx, sy } end
  S.pop = function() tx, ty, sx, sy = unpack(table.remove(stack)) end
  S.translate = function(x, y) tx, ty = tx + sx * x, ty + sy * y end
  S.scale = function(x, y) sx, sy = sx * x, sy * y end
  S.setScissor = function(...) box = { ... } end
  local s
  s = Wide.sheet(S, nil, { ox = ox, oy = oy, dpi = 2, x0 = x0, y0 = y0, x1 = x1, y1 = y1 }, function()
    spots[#spots + 1] = { tx, ty, sx, sy, box }
  end)
  -- the picture's own point shown at a point of the screen
  return function(px, py)
    local x, y, found = px % s.w, py % s.h, nil
    for _, p in ipairs(spots) do
      local b = p[5]
      local u, v = (x - p[1]) / p[3], (y - p[2]) / p[4]
      if x >= b[1] and x < b[1] + b[3] and y >= b[2] and y < b[2] + b[4] and u >= x0 and u <= x1 and v >= y0 and v <= y1 then found = { u, v } end
    end
    return found
  end
end
local world = sheets(46, 2, -46, -2, 302, 194)
for _, p in ipairs({ { 0.5, 0.5 }, { -45.5, -1.5 }, { 301.5, 193.5 }, { 128.5, 96.5 }, { -0.5, 100.5 } }) do
  local at = world(p[1], p[2])
  check(at and close(at[1], p[1]) and close(at[2], p[2]), "the world where the screen shows it " .. p[1])
end
local flat = sheets(46, 60, 0, 0, 256, 144)
local at = flat(-10.5, 20.5)
check(at and close(at[1], 10.5) and close(at[2], 20.5), "past the left edge the game's backdrop mirrored")
at = flat(266.5, 150.5)
check(at and close(at[1], 245.5) and close(at[2], 137.5), "...and past the right and the bottom")

-- Fill Screen on: painted on the engine's layer, the game's own functions back after
local layer = { x = 80, y = 0, width = 672, height = 384, modelDpi = 1 }
local engineLayer = { draw = function(g, _, _, _, paint) g.layer = layer paint(layer) end }
package.loaded["src.core.ds.FieldLayer"] = engineLayer
G.getCanvas = function() return { { "lcd" } } end
G.origin = function() end
G.push, G.pop, G.setColor, G.rectangle = function() end, function() end, function() end, function() end
G.scale = function() end
local laid
local wideOf = {}
for k, v in pairs(Wide) do wideOf[k] = v end
wideOf.lay = function(_, sheet, dim) laid = { sheet.image, dim } end
spot, option = { x = 1, z = 1, score = 1 }, "overworld"
local fill = true
A = Gen4.new({ World = fakeWorld, Wide = wideOf, log = { warn = function() end },
  option = function(key) if key == "fill_screen" then return fill end return option end })
check(A.install() and A.fill, "installed with Fill Screen")
game = { scene = {}, modelDpi = 1, canvas = "lcd", screen = function() end }
View.draw(battle())
check(laid and laid[1] == "sheet" and laid[2] == 0 and seen[1] ~= "sheet", "the world laid over the layer, not under the picture alone")
check(game.layerVeil == 0 and ui.field.scene == "own", "...and all is put back")
b = battle()
b.phase, b.menu = "choose", "command"
View.draw(b)
check(laid[2] > 0, "darker round a menu")
G.getCanvas = function() return "a wipe's copy" end
laid = nil
View.draw(battle())
check(not laid and seen[1] == "sheet", "a copy of the picture stays 4:3")
G.getCanvas = function() return { { "lcd" } } end
fill = false
A.apply()
View.draw(battle())
check(not laid, "Fill Screen off: 4:3")
A.remove()
check(View.draw == view, "removed")

-- a cave that needs Flash: lit while the battle's world is drawn, dim until Flash was used
do
  local Weather = { dark = function(kind) return kind == 11 end }
  local own, kept = Weather.dark, package.loaded["src.core.game4.field.Weather"]
  package.loaded["src.core.game4.field.Weather"] = Weather
  local kind, seen, shade = 11, nil, nil
  local cave = { world = { weather = function() return kind end }, player = { flags = {} } }
  local function draw(s) seen, shade = Weather.dark(11), s end
  World.lit(cave, 1, draw)
  check(seen == false and shade == World.DIM and Weather.dark == own, "a dark cave: drawn lit, dim, and dark again after")
  cave.player.flags["2419"] = true
  World.lit(cave, 1, draw)
  check(seen == false and shade == nil, "...as it is once Flash has lit it")
  check(not pcall(World.lit, cave, 1, function() error("no") end) and Weather.dark == own, "...dark again after an error")
  kind = 0
  World.lit(cave, 1, draw)
  check(seen == true and shade == nil, "...any other map left alone")
  package.loaded["src.core.game4.field.Weather"] = kept
end

-- the Ecruteak Gym: one spot, by its door, its fog off only while the battle's world is drawn
do
  local kept = package.loaded["src.core.game4.EcruteakGym"]
  local Gym = { map = 80 }
  package.loaded["src.core.game4.EcruteakGym"] = Gym
  local seen, glow = 80, nil
  local function draw(_, g) seen, glow = Gym.map, g end
  World.lit({}, 80, draw)
  check(seen == nil and glow == World.GLOW and Gym.map == 80, "the gym of fog: drawn lit, in its glow, and foggy again after")
  check(not pcall(World.lit, {}, 80, function() error("no") end) and Gym.map == 80, "...foggy again after an error")
  local inGym = { scene = {}, world = { height = function(_, map, x, z) return map == 80 and x == 15 and z == 51 and 3 end },
    player = { map = 80, x = 9, z = 12 } }
  local s = World.spot({}, inGym, { terrain = 0 })
  check(s == World.GYM and s.y == 3, "...its one spot, from anywhere in it")
  package.loaded["src.core.game4.EcruteakGym"] = kept
end

-- Black and White
local Gen5 = dofile("src/gen5.lua")
local calls = {}
local View5 = { draw = function(_, _, _, screen) calls[#calls + 1] = { screen, game.layer } end }
package.loaded["src.core.game5.battle.View"] = View5
local actor5 = function(b, _, back) return { scale = b.effect and 0.5 or 2, ground = 124, back = back } end
local Motion5 = { camera = function() return "camera" end, actor = actor5 }
package.loaded["src.core.game5.battle.Motion"] = Motion5
package.loaded["src.core.game5.battle.BattleParty"] = { owns = function(mode) return mode == "party" end }
local draw5, arena = View5.draw, 0
local B = Gen5.new({ Wide = Wide, log = { warn = function() end }, option = function() return true end })
check(B.install() and B.active, "Black: installed")
do -- a move's backdrop past the DS picture: on where its sheet is filled, mirrored elsewhere
  local quad = { setViewport = function(q, ...) q.at = { ... } end }
  local image = { getWidth = function() return 512 end, getHeight = function() return 512 end }
  local put = {}
  local function paint(_, q, x, y, _, sx, sy) put[#put + 1] = { q.at[1], q.at[3], x, y, sx, sy } end
  Gen5.backdrop(paint, quad, image, 10, 0, 40, 0, true, false)
  check(#put == 1 and put[1][1] == -30 and put[1][2] == 336 and put[1][3] == -40, "a backdrop filled across goes on")
  put = {}
  Gen5.backdrop(paint, quad, image, 0, 7, 40, 0, false, true)
  check(#put == 3 and put[1][3] == 0 and put[1][5] == -1 and put[2][3] == 0 and put[2][5] == 1 and put[3][3] == 512 and put[3][5] == -1,
    "...one that isn't: its mirror image on either side")
end
local scene = { art = { background = function() arena = arena + 1 end } }
game.layer = nil
View5.draw(scene, { game = game, mode = "commands" }, 0, nil)
check(calls[1][2] == layer and arena == 0, "...a battle on the layer")
View5.draw(scene, { game = game, mode = "party" }, 0, nil)
check(arena == 1, "...the arena round the party")
game.layer = nil
View5.draw(scene, { game = game, mode = "commands" }, 0, 2)
check(calls[3][1] == 2 and calls[3][2] == nil, "...the lower screen left alone")
-- Battle Fit there: a head that would pass the top, about the ground
local got
local view5 = { art = { background = function() end, pose = function(_, mon)
  return { baseline = mon.rows }, nil, { translate_y = 0, scale_y = 4096 } end } }
B.remove()
View5.draw = function(_, b) got = Motion5.actor(b, b.mon, true) end
B.install()
game.layer = nil
View5.draw(view5, { game = game, mon = { rows = 40 } }, 0, 2)
check(got.scale == 2, "Black: a Pokemon that fits keeps its size")
View5.draw(view5, { game = game, mon = { rows = 100 } }, 0, 2)
check(close(got.scale * 100, 124 - Gen5.HEAD), "...a tall one ends under the top")
View5.draw(view5, { game = game, mon = { rows = 100 }, effect = {} }, 0, 2)
check(close(got.scale * 100, (124 - Gen5.HEAD) / 4), "...measured at rest while it comes out of its Ball")
B.remove()
do -- doubles on two screens: no swelling while the camera draws back (more room on the way than at its ends)
  local kept = package.loaded["src.core.game5.battle.Camera"]
  package.loaded["src.core.game5.battle.Camera"] = { action = {} }
  local small, large = {}, {}
  Motion5.isMulti = function() return true end
  Motion5.menuView = function(b) local u = math.min(1, b.elapsed) return nil, u, large, b.cut and large or small end
  Motion5.actor = function(b) local u = math.min(1, b.elapsed) return { scale = 2 - u, ground = 83 + 40 * u } end
  local plain = Motion5.actor
  B.install()
  local function at(elapsed, more)
    local b = { game = game, mon = { rows = 100 }, mode = "moves", elapsed = elapsed, format = 1 }
    for k, v in pairs(more or {}) do b[k] = v end
    View5.draw(view5, b, 0, 2)
    return got.scale
  end
  check(close(at(0), 0.8) and close(at(1), 1) and at(0.5) <= 1 and at(0.9) <= 1, "Black, doubles: between its sizes at the two ends")
  check(close(at(1, { cut = true, mode = "commands", pageBefore = "target", heroBefore = 1, hero = 2 }), 1), "...its last size as the next one's turn begins")
  B.remove()
  check(Motion5.actor == plain, "...and removed")
  Motion5.isMulti, Motion5.menuView, Motion5.actor = nil, nil, actor5
  package.loaded["src.core.game5.battle.Camera"] = kept
end
check(Motion5.actor == actor5, "...and removed")

-- Black and White: the map under a battle
do
  local World5 = dofile("src/gen5world.lua")
  local need, most = World5.needs(), 0
  for _, n in ipairs(need) do most = most + n[3] end
  -- a map drawn in letters: . floor, g tall grass, # wall, ~ water, ^ higher floor
  local function map(rows, o)
    o = o or {}
    local kinds = { ["."] = { 1, 0 }, g = { 4, 4 }, ["#"] = { 1, 1 }, ["~"] = { 63, 2 }, ["^"] = { 1, 0, 32 } }
    local field = { ids = {} }
    local function at(x, y) return kinds[rows[y + 1] and rows[y + 1]:sub(x + 1, x + 1) or ""] end
    package.loaded["src.core.game5.field.Forest"] = { height = function(_, _, x, y)
      local k = at(math.floor(x + 0.5), math.floor(y + 0.5)) return k and k[3] or 0 end }
    function field:zone() return { indoor = o.indoor ~= false, matrix = { width = 1, height = 1 } } end
    function field:cell(_, cx, cy) if cx == 0 and cy == 0 then return 1, 1 end end
    function field:mapName() return "m" end
    function field:block() return {} end
    function field:isRailMap() return false end
    function field:curtains() return o.curtains end
    function field:surface(_, x, y) local k = at(x, y) if k then return k[1], k[2] end end
    return field
  end
  local function spots(field, x, y, water)
    return World5.search(field, { map = "m", x = x, y = y }, water or false, need, most, function() end)
  end
  local room = {}
  for y = 1, 20 do room[y] = "####################" end
  for y = 3, 17 do room[y] = "##..............####" end
  local list, reach = spots(map(room), 5, 5)
  check(#list >= 1 and close(list[1].score, 1), "map battles: open ground is a whole spot")
  check(reach(5, 5) and not reach(0, 0), "...of the ground the player reaches")
  local own, clear = true, true
  for _, s in ipairs(list) do
    if s.z - 3 < 2 or s.z + 2 > 16 then own = false end
    if s.z + 7 > 16 or s.x + 4 > 15 then clear = false end
  end
  check(own, "...both Pokemon on it")
  check(clear, "...and nothing before the camera, where there is room for that")
  check(#spots(map({ "#####", "#...#", "#...#", "#...#", "#####" }), 2, 2) == 0, "...none in a cramped room")
  local steps = {}
  for y = 1, 20 do steps[y] = room[y] end
  for y = 3, 9 do steps[y] = "##^^^^^^^^^^^^^^####" end
  local split = true
  for _, s in ipairs((spots(map(steps), 5, 14))) do
    local up, down = s.z - 3 <= 8, s.z + 2 <= 8
    if up ~= down then split = false end
  end
  check(split, "...both on the same height")
  local sea = {}
  for y = 1, 20 do sea[y] = room[y]:gsub("%.", "~") end
  check(#spots(map(sea), 5, 5) == 0 and #spots(map(sea), 5, 5, true) >= 1, "...on water only while surfing")
  local hung = true
  for _, s in ipairs((spots(map(room, { curtains = { { x = 2, y = 9 }, { x = 9, y = 9 } } }), 5, 5))) do
    if s.z <= 9 and s.z + 5 >= 9 or s.z > 9 and s.z - 3 <= 9 then hung = false end
  end
  check(hung, "...no closed curtain in the way")
  -- the battle's camera handed on: a point of the battle lands where the battle itself draws it
  local e, t = { x = 6.7, y = 6.7, z = 17.3 }, { x = 0, y = 2.6, z = 0 }
  local x, y, z = e.x - t.x, e.y - t.y, e.z - t.z
  local r = math.sqrt(x * x + z * z)
  local d = math.sqrt(r * r + y * y)
  local cos, sin, pitch, up = z / r, x / r, y / d, r / d
  local fy = 400
  local v = World5.look({ lens = { own = {} } }, { eye = e, target = t, right = { x = cos, y = 0, z = -sin },
    back = { x = sin * up, y = pitch, z = cos * up }, up = { x = -sin * pitch, y = up, z = -cos * pitch } }, 30, 40, fy)
  local px, py, pz = 0.5, World5.FLOOR, 7
  local dx, dy, dz = px - e.x, py - e.y, pz - e.z
  local depth = -(sin * dx + cos * dz)
  local far = up * depth - pitch * dy
  local X, Y = 128 + fy * (cos * dx - sin * dz) / far, 96 - fy * (pitch * depth + up * dy) / far
  -- (the field's: its shader's own steps, src/core/game5/field/Scene.lua)
  local K = World5.K
  local wx, wy, wz = (30 - v.x) * 16 + px * K, -v.raised, (40 - v.z) * 16 + pz * K
  local ax, az = wx * v.rx + wz * v.rz, -wx * v.rz + wz * v.rx
  local q = 1 - (wy * v.sin + az * v.cos) * v.inv
  check(close(128 + v.scale * ax / q, X) and close(96 + v.scale * (az * v.sin - wy * v.cos) / q, Y),
    "...the camera's picture of the map is the battle's own")
  package.loaded["src.core.game5.field.Forest"] = nil
end

-- 3D Sizing
local Size = dofile("src/gen4size.lua")
local function tall(h, rows, side, mode, oy) return rows * Size.rule(h, { rows = rows, left = rows / 2, right = rows / 2 }, side, mode, 43, oy or 0, 0) end
check(tall(0.4, 45, "foe", "medium") < tall(1, 60, "foe", "medium"), "sizes: the taller is drawn taller")
check(tall(3.5, 80, "foe", "medium") < tall(5.8, 60, "foe", "medium"), "...the giants too")
check(tall(5.8, 60, "foe", "accurate") <= 90 - Size.HEAD + 1e-6, "...never past the top")
check(tall(5.8, 60, "foe", "accurate", 60) > 90, "...but on a tall screen")
check(tall(0.4, 45, "own", "medium") > tall(0.4, 45, "foe", "medium"), "...nearer the camera larger")
check(tall(0.4, 45, "foe", "minimal") > tall(0.4, 45, "foe", "medium") and tall(5.8, 60, "own", "minimal") < tall(5.8, 60, "own", "medium"), "...Minimal toward the middle")
check(tall(0.2, 45, "foe", "accurate") < tall(0.2, 45, "foe", "medium"), "...Accurate leaves the small ones small")
check(Size.rule(1, { rows = 0, left = 0, right = 0 }, "foe", "medium", 0, 0, 0) == 1, "...no picture: as it is")
do
  -- the spot it is scaled about stays where the game draws it, turned and stretched
  local at, G2 = { 1, 0, 0 }, {}
  function G2.push() end
  function G2.pop() end
  function G2.translate(x, y) at[2], at[3] = at[2] + at[1] * x, at[3] + at[1] * y end
  function G2.scale(k) at[1] = at[1] * k end
  local seen
  local x, y, r, sx, sy, ox, oy, px, py = 100, 50, 0.7, 1.5, 0.5, 40, 40, 40, 75
  Size.scaled(G2, 3, px, py, function() seen = { at[1], at[2], at[3] } end, "image", x, y, r, sx, sy, ox, oy)
  local u, v = (px - ox) * sx, (py - oy) * sy
  local X, Y = x + u * math.cos(r) - v * math.sin(r), y + u * math.sin(r) + v * math.cos(r)
  check(seen[1] == 3 and close(seen[1] * X + seen[2], X) and close(seen[1] * Y + seen[3], Y), "...about its feet, however it is turned")
end

print(string.format("%d/%d checks passed (gen3-hd-sprites gen4)", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
