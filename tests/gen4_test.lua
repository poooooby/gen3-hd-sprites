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
local w = World.new({})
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
  spot = function() return spot end, draw = function() return "sheet" end, plan = function() end, release = function() end } end }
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

print(string.format("%d/%d checks passed (gen3-hd-sprites gen4)", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
