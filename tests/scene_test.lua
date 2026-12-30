-- Headless checks of the battle scene's plain-Lua parts (src/scene/). Run from the mod root:
--   luajit tests/scene_test.lua
local Camera = dofile("src/scene/camera.lua")
local Cells = dofile("src/scene/cells.lua")
local Stage = dofile("src/scene/stage.lua")
local Render = dofile("src/scene/render.lua")

local passed, failed = 0, 0
local function check(cond, msg)
  if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. msg) end
end
local function near(a, b, e) return type(a) == "number" and math.abs(a - b) < (e or 1e-6) end

-- ------------------------------------------------------------------ camera
do
  local p = Camera.pose(10.5, 20.5)
  local u, v = Camera.project(p, 10.5, 0, 20.5)
  check(near(u, 120) and near(v, 80), "the target lands on the canvas's centre")
  local x, z = Camera.ground(p, 30, 140)
  local u2, v2 = Camera.project(p, x, 0, z)
  check(near(u2, 30, 1e-6) and near(v2, 140, 1e-6), "a canvas point cast onto the ground projects back onto itself")
  check(z > 20.5, "...a point low on the canvas is south of the target (nearer the camera)")
  local _, ztop = Camera.ground(p, 120, 0)
  check(ztop < 20.5 - 5, "the canvas's top shows the ground well north of the target")
  check(Camera.ground(Camera.pose(0, 0, math.rad(10)), 120, 0) == nil, "a ray above the horizon meets no ground")
  -- the stage pose's scale: a tile at the target is about 36 canvas pixels across
  local ua = Camera.project(p, 10, 0, 20.5)
  local ub = Camera.project(p, 11, 0, 20.5)
  check(near(ub - ua, Camera.F / 7, 1e-6), "one tile across at the target is F / 7 pixels")

  -- the shader's projection: screen pixel * depth is linear in the view coordinates
  local u0, v0, kx, ky = -40, -20, 6, 6
  local proj = Camera.screenProjection(u0, v0, kx, ky)
  local px, py, pz = 12.25, 0.75, 18.5
  local xc, yc, zc = Camera.view(p, px, py, pz)
  local cu, cv = Camera.project(p, px, py, pz)
  local sx = (proj[1] * xc + proj[2] * zc) / zc
  local sy = (-proj[3] * yc + proj[4] * zc) / zc
  check(near(sx, (cu - u0) * kx, 1e-6) and near(sy, (cv - v0) * ky, 1e-6),
    "the shader's projection puts a point where the canvas mapping does (" .. sx .. ", " .. sy .. ")")
  -- the view rows agree with Camera.view
  local R = Camera.viewRows(p)
  local function row(r) return r[1] * px + r[2] * py + r[3] * pz + r[4] end
  check(near(row(R[1]), xc) and near(row(R[2]), yc) and near(row(R[3]), zc), "the view matrix rows match Camera.view")

  -- the glide: from the field's pose to the stage's
  local from = Camera.pose(5.5, 5.5, Camera.FIELD_PITCH, Camera.FIELD_DIST)
  local to = Camera.pose(4, 2)
  local g0, g1 = Camera.glide(from, to, 0), Camera.glide(from, to, 1)
  check(near(g0.tx, 5.5) and near(g0.pitch, Camera.FIELD_PITCH) and near(g0.dist, Camera.FIELD_DIST),
    "the glide starts at the field's pose")
  check(near(g1.tx, 4) and near(g1.tz, 2) and near(g1.pitch, to.pitch) and near(g1.dist, to.dist),
    "...and ends at the stage's")
  local mid = Camera.glide(from, to, 0.39)
  check(mid.pitch > to.pitch and mid.pitch <= Camera.PITCH_MAX + 1e-9, "...its pitch arcs on the way")
  -- the field's pose shows 10 rows of tiles on the canvas
  local _, zt = Camera.ground(from, 120, 0)
  local _, zb = Camera.ground(from, 120, 160)
  check(near(zb - zt, 10, 1e-6), "straight down, the canvas shows the field's 10 rows (" .. (zb - zt) .. ")")
end

-- ------------------------------------------------------------------- cells
-- a fake map from rows of characters: . floor, g grass, s sand, w water, T blocked, outside: none
local function fakeEnv(map, indoor)
  local h = #map
  local env = { indoor = indoor }
  function env.mid(cx, cy) return (cy * 100 + cx) % 1024, "pair" end
  function env.cell(cx, cy)
    local line = map[cy + 1]
    if cx < 0 or cy < 0 or cy >= h or cx >= #line then return nil end
    local ch = line:sub(cx + 1, cx + 1)
    if ch == "T" then return 1, 0 end
    if ch == "w" then return 2, 0 end
    if ch == "g" then return 0, 0x02 end
    if ch == "s" then return 0, 0x21 end
    return 0, 0
  end
  env.isWall = function(c) return c == 1 end
  env.isWater = function(c) return c == 2 end
  env.isSurfable = function() return false end
  return env
end

do
  local map = {
    "..........",
    ".TT.......",
    ".TT...T...",
    "......T...",
    "gggg..T...",
    "gggg......",
    "wwww......",
  }
  local grid = Cells.build(fakeEnv(map), 0, 0, 10, 7)
  check(grid.at(0, 4).kind == "grass" and grid.at(0, 6).kind == "water" and grid.at(1, 1).kind == "blocked"
    and grid.at(5, 5).kind == "floor", "cells take their kinds from collision and behaviour")
  check(grid.at(6, 4).up == 0 and grid.at(6, 3).up == 1 and grid.at(6, 2).up == 2 and grid.at(6, 2).base == 4,
    "a column's blocked run stands from its southern cell up")
  check(grid.at(1, 2).up == 0 and grid.at(1, 1).up == 1 and grid.at(1, 1).base == 2, "...each column on its own")
  check(grid.at(5, 5).up == nil, "open ground stands nothing up")
  -- with env.stands: only a run drawn as leaves stands; a rock, a cliff's edge lies flat
  local env2 = fakeEnv(map)
  env2.mid = function(cx, cy) return cx, "p" end
  env2.stands = function(mid) return mid ~= 6 end
  local g2 = Cells.build(env2, 0, 0, 10, 7)
  check(g2.at(6, 4).up == nil and g2.at(6, 4).kind == "blocked" and g2.at(1, 2).up == 0,
    "a blocked run not drawn as leaves lies flat; a tree's stands")
  check(grid.at(20, 20) == nil, "outside the window: nil")
  local out = Cells.build(fakeEnv(map), -2, 0, 3, 1)
  check(out.at(-1, 0).kind == "blocked", "outside every map, outdoors: blocked (the border stands up)")
  local inside = Cells.build(fakeEnv(map, true), -2, 0, 3, 1)
  check(inside.at(-1, 0).kind == "void", "...indoors: void")
  -- a run longer than RUN_MAX starts again
  local tall = {}
  for i = 1, Cells.RUN_MAX + 2 do tall[i] = "T" end
  local tg = Cells.build(fakeEnv(tall), 0, 0, 1, #tall)
  check(tg.at(0, #tall - 1).up == 0 and tg.at(0, #tall - Cells.RUN_MAX).up == Cells.RUN_MAX - 1
    and tg.at(0, #tall - Cells.RUN_MAX - 1).up == 0, "a run is at most RUN_MAX tall, then another starts")
end

-- -------------------------------------------------------------------- stage
local function field(w, h, fill)
  local m = {}
  for y = 1, h do m[y] = string.rep(fill or "g", w) end
  return m
end
local FEET = { enemy = { 176, 70 }, player = { 72, 114 } }
local SPRITES = { enemy = { 144, 8, 208, 72 }, player = { 40, 48, 104, 112 } }

do
  -- open grass everywhere: the player's Pokemon stands on the player's own cell
  local map = field(60, 60)
  local grid = Cells.build(fakeEnv(map), 0, 0, 60, 60)
  local best = Stage.search(Camera, grid, { player = { cx = 30, cy = 40 }, want = { player = "grass", enemy = "grass" },
    feet = FEET, sprites = SPRITES })
  check(best and math.floor(best.feet.player[1]) == 30 and math.floor(best.feet.player[2]) == 40,
    "open ground: the player's Pokemon stands on the player's cell")
  check(best and best.feet.enemy[2] < best.feet.player[2] and best.feet.enemy[1] > best.feet.player[1],
    "...the foe north-east of it")

  -- a tree line just south of the player: the stage moves so nothing stands in front
  local map2 = field(60, 60)
  for y = 41, 43 do map2[y + 1] = string.rep("T", 60) end
  local grid2 = Cells.build(fakeEnv(map2), 0, 0, 60, 60)
  local c = grid2.at(30, 41)
  check(c.up ~= nil, "(the tree line stands up)")
  local best2 = Stage.search(Camera, grid2, { player = { cx = 30, cy = 40 }, want = { player = "grass", enemy = "grass" },
    feet = FEET, sprites = SPRITES })
  local pf = best2 and grid2.at(math.floor(best2.feet.player[1]), math.floor(best2.feet.player[2]))
  check(pf and pf.kind == "grass", "with trees about: the player's Pokemon still on grass")
  check(best2 and best2.score > Stage.FLOOR, "...a stage that fits")

  -- indoors: a small room in the void; the stage keeps the void off the feet
  local room = {}
  for y = 1, 40 do room[y] = string.rep(" ", 40) end
  for y = 18, 30 do room[y] = string.rep(" ", 14) .. string.rep(".", 12) .. string.rep(" ", 14) end
  local env = fakeEnv(room, true)
  local cellOf = env.cell
  env.cell = function(cx, cy)
    local line = room[cy + 1]
    if not line or cx < 0 or cx >= #line or line:sub(cx + 1, cx + 1) == " " then return nil end
    return cellOf(cx, cy)
  end
  local grid3 = Cells.build(env, 0, 0, 40, 40)
  local best3 = Stage.search(Camera, grid3, { player = { cx = 20, cy = 27 }, feet = FEET, sprites = SPRITES, void = true })
  local p3 = best3 and grid3.at(math.floor(best3.feet.player[1]), math.floor(best3.feet.player[2]))
  local e3 = best3 and grid3.at(math.floor(best3.feet.enemy[1]), math.floor(best3.feet.enemy[2]))
  check(p3 and p3.kind == "floor" and e3 and e3.kind == "floor", "indoors: both sides stand inside the room")
  check(best3 and best3.score > Stage.FLOOR, "...a stage that fits")

  -- a wide room (30 x 16 in the void), the battle started by its west wall: indoors the search
  -- reaches further and counts the void a pulled-back camera would show, so the battle moves
  -- into the room's open middle
  local hall = {}
  for y = 1, 50 do hall[y] = string.rep(" ", 60) end
  for y = 20, 35 do hall[y] = string.rep(" ", 10) .. string.rep(".", 30) .. string.rep(" ", 20) end
  local envH = fakeEnv(hall, true)
  local cellH = envH.cell
  envH.cell = function(cx, cy)
    local line = hall[cy + 1]
    if not line or cx < 0 or cx >= #line or line:sub(cx + 1, cx + 1) == " " then return nil end
    return cellH(cx, cy)
  end
  local gH = Cells.build(envH, 0, 0, 60, 50)
  local optsH = { player = { cx = 12, cy = 32 }, feet = FEET, sprites = SPRITES, void = true }
  local wide = Stage.search(Camera, gH, optsH)
  local wW, rW = Stage.WIDE.weight, Stage.REACH_INDOOR
  Stage.WIDE.weight, Stage.REACH_INDOOR = 0, Stage.REACH
  local plainH = Stage.search(Camera, gH, optsH)
  Stage.WIDE.weight, Stage.REACH_INDOOR = wW, rW
  check(wide.tier == 3 and plainH.tier == 3 and wide.tx >= plainH.tx + 3,
    "indoors: by the west wall the battle moves into the room's middle (x " .. ("%.1f"):format(plainH.tx)
    .. " -> " .. ("%.1f"):format(wide.tx) .. ")")
  check(wide.score > Stage.FLOOR, "...and still fits (its score leaves the pulled-back view out)")

  -- all void: nothing fits
  local none = Cells.build(fakeEnv({ "" }, true), 0, 0, 30, 30)
  local best4 = Stage.search(Camera, none, { player = { cx = 15, cy = 15 }, feet = FEET, sprites = SPRITES, void = true })
  check(best4 and best4.score < Stage.FLOOR, "all void: below the floor (the wallpaper is kept)")
end

-- the strict check (Stage.tier): both feet on level ground they could stand on, nothing between
do
  local function flat(w, h)
    local g = { w = w, h = h, rows = {} }
    for j = 0, h - 1 do
      g.rows[j] = {}
      for i = 0, w - 1 do g.rows[j][i] = { cx = i, cy = j, kind = "floor", liftT = 0 } end
    end
    g.at = function(x, y) local r = g.rows[y]; return r and r[x] end
    return g
  end
  local opts = { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES, want = {} }
  local g = flat(40, 40)
  local open = Stage.search(Camera, g, opts)
  check(open.tier == 3 and open.moved == 0, "open ground: fair where it starts")
  local pf = { math.floor(open.feet.player[1]), math.floor(open.feet.player[2]) }
  local ef = { math.floor(open.feet.enemy[1]), math.floor(open.feet.enemy[2]) }
  local function onFair(b)
    local a, e = g.at(math.floor(b.feet.player[1]), math.floor(b.feet.player[2])),
      g.at(math.floor(b.feet.enemy[1]), math.floor(b.feet.enemy[2]))
    return b.tier == 3 and a.kind == "floor" and e.kind == "floor" and (a.liftT or 0) == b.ty and (e.liftT or 0) == b.ty
  end
  -- the foe's cell a rock wall a level up (it would sink into it), every cell round it as well
  for y = ef[2] - 1, ef[2] + 1 do
    for x = ef[1] - 1, ef[1] + 1 do g.at(x, y).liftT = 1; g.at(x, y).slope = true end
  end
  local function offs(b) return { b.feet.player[1] - b.tx, b.feet.player[2] - b.tz, b.feet.enemy[1] - b.tx,
    b.feet.enemy[2] - b.tz } end
  local off = Stage.tier(Camera, g, open.tx, open.tz, 0, offs(open), {}, SPRITES)
  check(off == 0, "the foe on a rise: not fair there")
  local moved = Stage.search(Camera, g, opts)
  check(onFair(moved) and moved.moved > 0, "...the stage moves to where both stand on the ground (" ..
    tostring(moved.moved) .. " tiles)")
  -- the player's Pokemon over a drop (it would float): a pit under its feet
  local g2 = flat(40, 40)
  for y = pf[2] - 1, pf[2] + 1 do
    for x = pf[1] - 1, pf[1] + 1 do g2.at(x, y).liftT = -1 end
  end
  g = g2
  local drop = Stage.search(Camera, g2, opts)
  check(onFair(drop) and drop.moved > 0, "a drop under the player's Pokemon: the stage moves off it")
  -- a fence between the two (a blocked line one cell wide, east to west): tier 1 there, moved
  local g3 = flat(40, 40)
  local midY = math.floor((open.feet.player[2] + open.feet.enemy[2]) / 2)
  for x = 0, 39 do g3.at(x, midY).kind = "blocked" end
  g = g3
  local t3 = Stage.tier(Camera, g3, open.tx, open.tz, 0, offs(open), {}, SPRITES)
  check(t3 == 2, "a fence between the two: tier 2 (both stand fair, seen)")
  local over = Stage.search(Camera, g3, opts)
  check(onFair(over), "...the stage moves so nothing stands between them")
  -- a water battle: both on water
  local g4 = flat(40, 40)
  for j = 0, 39 do for i = 0, 39 do g4.rows[j][i].kind = j < 22 and "water" or "floor" end end
  local wet = Stage.search(Camera, g4, { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES,
    want = { player = "water", enemy = "water" } })
  local wp = g4.at(math.floor(wet.feet.player[1]), math.floor(wet.feet.player[2]))
  check(wet.tier == 3 and wp.kind == "water", "a water battle: both sides on the water")
  -- nowhere fair: the old choice, below tier 2
  local g5 = flat(40, 40)
  for j = 0, 39 do for i = 0, 39 do if (i + j) % 2 == 0 then g5.rows[j][i].kind = "blocked" end end end
  local none = Stage.search(Camera, g5, opts)
  check(none and none.tier < 3, "nowhere fair: the best score of a lower tier")
  -- a building between the camera and the battle (the camera would stand in it): the view blocked
  local g6 = flat(40, 40)
  for j = pf[2] + 2, pf[2] + 8 do
    for i = 0, 39 do g6.rows[j][i].model, g6.rows[j][i].top = true, 3 end
  end
  g = g6
  check(select(1, Stage.tier(Camera, g6, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 1,
    "a building south of the battle, the camera in it: tier 1 (the view blocked)")
  local clear = Stage.search(Camera, g6, opts)
  check(onFair(clear) and clear.moved > 0, "...the stage moves until the camera sees both sides (" ..
    tostring(clear.moved) .. " tiles)")
  -- ground three levels up between the camera and the player's Pokemon (it stands as far south as
  -- it is high: its front halfway from the feet to the eye), west of the foe's feet
  local g7 = flat(40, 40)
  local ex7, _, ez7 = Camera.basis(Camera.pose(open.tx, open.tz, nil, nil, 0))
  local cy7 = math.floor((open.feet.player[2] + ez7) / 2) - 1 - 3
  for i = 0, pf[1] + 1 do g7.rows[cy7][i].liftT = 3 end
  g = g7
  check(select(1, Stage.tier(Camera, g7, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 1,
    "ground three levels up between the camera and the battle: the view blocked")
  -- a row of trees between the camera and the foe: its foot row stands (built off its drawing, a
  -- tree stands on its trunk row's southern edge, its crown over it); the same cells as a crown
  -- row stand nothing in the view
  local g9 = flat(40, 40)
  local fy = math.floor(open.feet.enemy[2]) + 1
  local fx = math.floor(open.feet.enemy[1])
  for i = fx - 1, fx + 1 do g9.rows[fy][i].top, g9.rows[fy][i].treeFoot = 2.4, true end
  check(select(1, Stage.tier(Camera, g9, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 1,
    "trees standing just in front of the foe: the view blocked")
  for i = fx - 1, fx + 1 do g9.rows[fy][i].treeFoot = nil end
  check(select(1, Stage.tier(Camera, g9, open.tx, open.tz, 0, offs(open), {}, SPRITES)) ~= 1,
    "...as a crown row (no foot) they stand nothing in the view")
  -- Granite Cave: a terrace two levels up the row just south of the player's Pokemon, its top
  -- drawn as far south as it is high. Its near edge, by the camera's line to the feet, hides them
  local g7b = flat(40, 40)
  for i = 0, 39 do g7b.rows[pf[2] + 1][i].liftT, g7b.rows[pf[2] + 1][i].dy = 2, 2 end
  g = g7b
  check(select(1, Stage.tier(Camera, g7b, open.tx, open.tz, 0, offs(open), {}, SPRITES, FEET)) == 1,
    "a terrace two levels up just south of the player's Pokemon: its lip hides the feet")
  local lip = Stage.search(Camera, g7b, opts)
  check(onFair(lip) and lip.moved > 0, "...the stage moves off it (" .. tostring(lip.moved) .. " tiles)")
  local g8 = flat(40, 40)
  for i = 0, 39 do g8.rows[pf[2] + 1][i].model, g8.rows[pf[2] + 1][i].top = true, 0.3 end
  check(select(1, Stage.tier(Camera, g8, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 3,
    "a low fence in front of the player's Pokemon: still seen")
  -- Route 103: small trees two rows south of the player's Pokemon, their crowns leant back over the
  -- row between (render.lua's cards, c.treeCards): the view to its feet crosses them, though an
  -- upright card on the trunk row's edge as tall (1.8) would stand under it
  local TreesS = dofile("src/scene/trees.lua")
  local g10 = flat(40, 40)
  local ty10 = pf[2] + 2
  for i = pf[1] - 1, pf[1] + 1 do
    local c, cards = g10.rows[ty10][i], {}
    TreesS.emit(function(a, _, cc, _, _, _, _, _, what)
      if what == "card" then cards[#cards + 1] = { a[1], cc[1], cc[3], cc[2], a[3], a[2] } end
    end, "petalburg", 0x0C6, i, ty10, TreesS.SMALL, function() return nil end, { noGround = true })
    c.top, c.treeFoot = 1.8, true
  end
  check(select(1, Stage.tier(Camera, g10, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 3,
    "small trees two rows south of the player's Pokemon, stood upright on their edge: under the view")
  for i = pf[1] - 1, pf[1] + 1 do
    local c, cards = g10.rows[ty10][i], {}
    TreesS.emit(function(a, _, cc, _, _, _, _, _, what)
      if what == "card" then cards[#cards + 1] = { a[1], cc[1], cc[3], cc[2], a[3], a[2] } end
    end, "petalburg", 0x0C6, i, ty10, TreesS.SMALL, function() return nil end, { noGround = true })
    c.treeCards = cards
  end
  check(select(1, Stage.tier(Camera, g10, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 1,
    "...their crowns leant back as drawn: the view to its feet blocked")
  local g10m = Stage.search(Camera, g10, opts)
  check(g10m.tier == 3 and g10m.moved > 0, "...the stage moves off them (" .. tostring(g10m.moved) .. " tiles)")
  g10.stageLift = nil
  for i = pf[1] - 1, pf[1] + 1 do g10.rows[ty10][i].treeCards = false end
  check(select(1, Stage.tier(Camera, g10, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 3,
    "...a tree cell with no card (hidden by its mark): nothing stands")
  -- Route 111 by the Winstrates' door: small trees three rows south of the foe, their crowns up to
  -- its feet but under its lower quarter; it would stand on top of them
  local g11 = flat(40, 40)
  local ty11 = ef[2] + 3
  for i = ef[1] - 1, ef[1] + 1 do
    local c, cards = g11.rows[ty11][i], {}
    TreesS.emit(function(a, _, cc, _, _, _, _, _, what)
      if what == "card" then cards[#cards + 1] = { a[1], cc[1], cc[3], cc[2], a[3], a[2] } end
    end, "petalburg", 0x0C6, i, ty11, TreesS.SMALL, function() return nil end, { noGround = true })
    c.treeCards, c.top, c.treeFoot = cards, 1.8, true
  end
  check(select(1, Stage.tier(Camera, g11, open.tx, open.tz, 0, offs(open), {}, SPRITES)) == 3,
    "trees up to the foe's feet: its middle and lower quarter seen")
  check(select(1, Stage.tier(Camera, g11, open.tx, open.tz, 0, offs(open), {}, SPRITES, FEET)) == 1,
    "...its feet hidden: the view blocked")
  local g11m = Stage.search(Camera, g11, opts)
  check(g11m.tier == 3 and g11m.moved > 0, "...the stage moves off them (" .. tostring(g11m.moved) .. " tiles)")
  -- the open floor (Emerald 3DS's StageLack): what the shot asks for, and a wall at the foe's back
  local needs = Stage.needs(Camera, FEET, SPRITES)
  check(near(needs.front, 1.30, 0.01) and near(needs.back.player, 2.05, 0.01) and near(needs.back.enemy, 3.63, 0.01),
    ("the shot asks 1.30 tiles in front per tile high, 2.05 behind ours, 3.63 behind the foe (%.2f, %.2f, %.2f)")
      :format(needs.front, needs.back.player, needs.back.enemy))
  check(open.lack == 0, "open ground: no floor short")
  local g12 = flat(40, 40)
  for y = 0, ef[2] - 1 do
    for i = 0, 39 do g12.rows[y][i].model, g12.rows[y][i].top = true, 3 end
  end
  local short = Stage.lack(g12, open.tx, open.tz, offs(open), needs)
  check(short > 1, "a wall right behind the foe: floor short (" .. short .. " tiles)")
  local g12m = Stage.search(Camera, g12, opts)
  check(g12m.tier == 3 and g12m.lack == 0 and g12m.moved > 0,
    "...the stage moves the battle off the wall (" .. tostring(g12m.moved) .. " tiles)")
  -- nowhere fair (Dewford's gym: a maze of blocks, every view crossing one): a target that hides
  -- a side whole is the last taken, though nearer. A wall stood just in front of the foe, as a
  -- crown's card, which the cards in front (occlusion) leave out and the lines of sight do not
  local g13 = flat(40, 40)
  local wz = ef[2] + 1
  g13.rows[wz][ef[1]].treeCards = { { ef[1] - 2, ef[1] + 3, wz, 0, wz, 3 } }
  local openPose = Camera.pose(open.tx, open.tz, nil, nil, 0)
  check(Stage.hidden(Camera, g13, openPose, SPRITES.enemy, open.feet.enemy[1], open.feet.enemy[2]),
    "(the wall hides the foe where the battle starts)")
  local tier0 = Stage.tier
  Stage.tier = function() return 1, "view" end
  local g13m = Stage.search(Camera, g13, opts)
  Stage.tier = tier0
  local mPose = Camera.pose(g13m.tx, g13m.tz, nil, nil, 0)
  check(Stage.hiddenShare(Camera, g13, openPose, SPRITES.enemy, FEET.enemy, open.feet.enemy[1], open.feet.enemy[2]) == 1,
    "(...from its feet up: all of it)")
  check(g13m.moved > 0
    and Stage.hiddenShare(Camera, g13, mPose, SPRITES.enemy, FEET.enemy, g13m.feet.enemy[1], g13m.feet.enemy[2]) == 0
    and Stage.hiddenShare(Camera, g13, mPose, SPRITES.player, FEET.player, g13m.feet.player[1], g13m.feet.player[2]) == 0,
    "nowhere fair: the stage moves to where both sides show (" .. tostring(g13m.moved) .. " tiles)")
  -- a wall half the foe's rect high, in front of it: the rect's middle seen over it (not hidden,
  -- as the Battle Camera counts it), the half from its feet up not - a small Pokemon drawn there
  local g14 = flat(40, 40)
  local e14 = Camera.pose(open.tx, open.tz, nil, nil, 0)
  local fz14 = open.feet.enemy[2]
  -- (the wall two rows south of the foe, its top found just under the line to the rect's middle)
  local zc14 = math.floor(fz14) + 2
  g14.rows[zc14][ef[1]].treeCards = { { ef[1] - 2, ef[1] + 3, zc14, 0, zc14, 0.1 } }
  local lo14, hi14 = 0, 3
  for _ = 1, 30 do
    local mid = (lo14 + hi14) / 2
    g14.rows[zc14][ef[1]].treeCards[1][6] = mid
    g14.stageLift = nil
    if Stage.hidden(Camera, g14, e14, SPRITES.enemy, open.feet.enemy[1], fz14) then hi14 = mid else lo14 = mid end
  end
  g14.rows[zc14][ef[1]].treeCards[1][6] = lo14 - 0.02
  g14.stageLift = nil
  local sh14 = Stage.hiddenShare(Camera, g14, e14, SPRITES.enemy, FEET.enemy, open.feet.enemy[1], fz14)
  check(not Stage.hidden(Camera, g14, e14, SPRITES.enemy, open.feet.enemy[1], fz14) and sh14 >= 0.375 and sh14 < 1,
    "a wall up to the foe's middle: not hidden by its middle, hidden from its feet up (" .. sh14 .. ")")
  -- a double battle (Dewford's gym: the outer two behind walls the singles' views missed): its
  -- four spots are checked where its Pokemon stand
  local DS = {}
  for _, d in ipairs({ { "player", 32, 80 }, { "enemy", 200, 40 }, { "player", 90, 88 }, { "enemy", 152, 32 } }) do
    local side = d[1]
    local du, dv = d[2] - (side == "player" and 72 or 176), d[3] - (side == "player" and 80 or 40)
    local f, r = FEET[side], SPRITES[side]
    DS[#DS + 1] = { side = side, foot = { f[1] + du, f[2] + dv }, rect = { r[1] + du, r[2] + dv, r[3] + du, r[4] + dv } }
  end
  local spots = Stage.spots(Camera, DS)
  check(spots and #spots == 4 and spots[2].x > open.feet.enemy[1] - open.tx and spots[1].x < open.feet.player[1] - open.tx,
    "(the doubles' outer spots stand outside the singles' feet)")
  -- (a wall two tiles high just south of the outer player spot's feet, ending west of the
  -- singles' player's lines of sight: a card, as a crown's, on the next row's cell)
  local g15 = flat(40, 40)
  local fx15, fz15 = open.tx + spots[1].x, open.tz + spots[1].z
  local ox, oz = math.floor(fx15), math.floor(fz15)
  check(ox < pf[1], "(the outer player spot stands a cell west of the singles' player)")
  g15.rows[oz + 1][ox].treeCards = { { fx15 - 1, fx15 + 0.6, fz15 + 0.7, 0, fz15 + 0.7, 2 } }
  local tierS = Stage.tier(Camera, g15, open.tx, open.tz, 0, offs(open), {}, SPRITES, FEET)
  local tierD = Stage.tier(Camera, g15, open.tx, open.tz, 0, offs(open), {}, SPRITES, FEET, spots)
  check(tierS == 3 and tierD == 1, "a block in front of the outer player spot: fair for singles (" .. tierS ..
    "), its view blocked for a double battle (" .. tierD .. ")")
  local dopts = { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES, want = {}, spots = DS }
  local d15 = Stage.search(Camera, g15, dopts)
  local p15 = Camera.pose(d15.tx, d15.tz, nil, nil, 0)
  local shown = true
  for _, sp in ipairs(spots) do
    if Stage.hiddenShare(Camera, g15, p15, sp.rect, sp.foot, d15.tx + sp.x, d15.tz + sp.z) > 0 then shown = false end
  end
  check(d15.tier == 3 and d15.moved > 0 and shown, "...the double battle's stage moves to where all four show (" ..
    tostring(d15.moved) .. " tiles)")
end

-- the world's scale where each side's feet stand (hd.lua's worldSize): canvas px per tile, F over
-- the ground point's depth on the battle's settled camera
do
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = {} } })
  local s = { to = Camera.pose(10.5, 20.5) }
  local e = Scene.groundScale(s, Scene.FEET.enemy[1], Scene.FEET.enemy[2])
  local p = Scene.groundScale(s, Scene.FEET.player[1], Scene.FEET.player[2])
  check(e and near(e, 33.77, 0.01), "the foe's feet: 33.8 canvas px per tile (" .. tostring(e) .. ")")
  check(p and near(p, 44.66, 0.01), "the player's: 44.7, nearer the camera (" .. tostring(p) .. ")")
  check(near(Scene.groundScale(s, 120, 120), Camera.F / select(3, Camera.view(s.to,
    Camera.ground(s.to, 120, 120), 0, select(2, Camera.ground(s.to, 120, 120))))), "F over the ground point's depth")
  local lifted = { to = Camera.pose(10.5, 22.5, nil, nil, 2) }
  check(near(Scene.groundScale(lifted, 176, 70), e), "on ground two levels up: the same")
  check(Scene.groundScale({ to = Camera.pose(0, 0, math.rad(10)) }, 120, 0) == nil, "above the horizon: none")
  check(Scene.groundScale(nil, 120, 120) == nil and Scene.METRES_PER_TILE == 1, "no scene: none; a tile is a metre")
end

-- ------------------------------------------------------------------- render
do
  local map = { "...", ".T.", "..." }
  local grid = Cells.build(fakeEnv(map), 0, 0, 3, 3)
  local function img(name) return { name = name, getDimensions = function() return 256, 256 end } end
  local under, over = img("under"), img("over")
  local function q(x, y) return { getViewport = function() return x, y, 16, 16 end } end
  local tiles = function()
    return { image = under, overImage = over, slot = function(mid) return mid end,
             quad = function(s) return q(0, 0) end, overQuad = function(s) return q(16, 0) end }
  end
  local lists = Render.vertices(grid, tiles, 1, 1)
  local lo, up = lists.lower[under], lists.upper[over]
  -- 9 ground quads + 1 card, 6 vertices each, per layer
  check(lo and #lo == 60 and up and #up == 60, "each cell lies on the ground, the blocked one stands too (both layers)")
  -- the card: at the run's southern edge (z = base + 1 - origin), one tile high, darker
  -- (cell (1, 1) is the fifth: its ground quad is vertices 25-30, its card 31-36)
  local card = lo[31]
  check(card and near(card[1], 0) and near(card[2], 1) and near(card[3], 1) and near(card[6], Render.CARD_SHADE),
    "the card stands on its cell's southern edge, a tile high, shaded")
  check(near(lo[1][1], -1) and near(lo[1][3], -1), "positions are relative to the origin")
  check(lo[1][4] > 0 and lo[1][4] < 1 / 256, "uvs are kept off the tile's edge")
  -- the view's reach (Scene.VIEW_RANGE): a cell further than `keep` from both points is not built
  local near1 = Render.vertices(grid, tiles, 1, 1, nil, nil, nil, { 0.9, 0.5, 0.5, 0.5, 0.5 })
  local near2 = Render.vertices(grid, tiles, 1, 1, nil, nil, nil, { 0.9, 0.5, 0.5, 2.5, 2.5 })
  check(#(near1.lower[under] or {}) == 6 and near1.dropped == 8 and #(near2.lower[under] or {}) == 12
    and near2.dropped == 7, "past the view's reach of both the player and the battle: not built ("
    .. tostring(near1.dropped) .. ", " .. tostring(near2.dropped) .. ")")
  local built = 0
  local placed = { cx = 2, cy = 2, model = { ref = { w = 1, h = 1 }, image = img("house") } }
  local B = { Buildings = { emit = function() built = built + 1 end }, placements = { placed } }
  Render.vertices(grid, tiles, 1, 1, nil, B, nil, { 0.9, 0.5, 0.5, 0.5, 0.5 })
  local far = built
  Render.vertices(grid, tiles, 1, 1, nil, B, nil, { 0.9, 0.5, 0.5, 2.5, 2.5 })
  check(far == 0 and built == 1, "...nor a building wholly past it; one within it is")
  -- long grass's tufts: a layer of their own (drawn last, leaving no depth: a Pokemon standing in
  -- the grass is never cut out by it), laid north to south; a small tree's crown stays a tree's
  local Trees = dofile("src/scene/trees.lua")
  local timg = img("trees")
  local field = Cells.build(fakeEnv({ "...", "...", "..." }), 0, 0, 3, 3)
  for j = 0, 2 do
    for i = 0, 2 do
      local c = field.rows[j][i]
      c.pair, c.mid = "general__petalburg", (i == 2 and j == 2) and 0x0C6 or 0x015
    end
  end
  local tl = Render.vertices(field, tiles, 0, 0, { Trees = Trees, image = timg, outdoor = true })
  local tufts, crowns = tl.tufts and tl.tufts[timg], tl.trees and tl.trees[timg]
  check(tufts and #tufts == 8 * 6, "long grass: each cell's tuft in the tufts' layer (" .. tostring(tufts and #tufts) .. ")")
  local rising = true
  for k = 2, tufts and #tufts or 0 do
    if tufts[k][3] < tufts[k - 1][3] - 1.5 then rising = false end
  end
  check(rising and tufts[1][3] < tufts[#tufts][3], "... laid north to south")
  local tall = 0
  for _, v in ipairs(crowns or {}) do if v[2] > 0.5 then tall = tall + 1 end end
  check(tall > 0 and tall <= 6, "... a small tree's crown stays in the trees' layer, nothing else standing there")
  local made = {}
  local G = { newMesh = function() local m = { setTexture = function() end }; made[#made + 1] = m; return m end }
  local meshes = Render.meshes(G, tl)
  check(meshes and meshes[#meshes].layer == "tufts", "... the tufts' mesh drawn last")
end

-- -------------------------------------------------------------------- trees
do
  local Trees = dofile("src/scene/trees.lua")
  local sec, general = Trees.tilesets("general__petalburg")
  check(sec == "petalburg" and general == true, "a pair's secondary tileset and whether its primary is General")
  check(select(1, Trees.tilesets("battle_frontier_outside_west")) == nil, "...a name with no pair: none")
  check(Trees.part(sec, 0x1D4) == 0 and Trees.part(sec, 0x1D5) == 1 and Trees.part(sec, 0x1E4) == 2
    and Trees.part(sec, 0x1E7) == 3, "the General's large tree: its four parts")
  check(Trees.part(sec, 0x0C6) == Trees.SMALL and Trees.part(sec, 0x015) == Trees.GRASS, "...a small tree, long grass")
  check(Trees.part(sec, 0x001) == nil and Trees.part(sec, 0x2F8) == nil, "...grass is none, nor another tileset's id")
  check(Trees.part("mossdeep", 0x2F8) == 2 and Trees.laysGround("mossdeep", 0x2F8) == false,
    "Mossdeep's tree in the shallows: its trunk row, over the water the ground lays")
  check(Trees.groundMetatile(sec, 0x00E) == 0x001 and Trees.groundMetatile(sec, 0x1C6) == 0x00D
    and Trees.groundMetatile(sec, 0x087) == 0x087, "a crown's top over grass lays grass; anything else itself")
  check(Trees.groundMetatile("dewford", 0x239) == 0x124, "...a secondary tileset's own")
  -- (Emerald 3DS 0.6.0's: Mossdeep's large round tree on its trunk row, its upper rows their
  -- ground; its 2x2 on the sand; Birth Island's round trees, aligned and half a cell over; the
  -- secret base's shrub, cell by cell as small trees, its top back to grass)
  check(Trees.part("mossdeep", 0x312) == Trees.HUGE and Trees.part("mossdeep", 0x314) == Trees.HUGE
    and Trees.part("mossdeep", 0x30B) == nil and Trees.part("fortree", 0x312) == nil,
    "Mossdeep's 3x3 tree: its trunk row stands, only in Mossdeep's tileset")
  check(Trees.groundMetatile("mossdeep", 0x30B) == 0x001 and Trees.groundMetatile("mossdeep", 0x2F3) == 0x170,
    "...its upper rows lay their ground")
  check(Trees.part("mossdeep", 0x310) == 2 and Trees.part("mossdeep", 0x311) == 3
    and Trees.groundMetatile("mossdeep", 0x308) == 0x121, "Mossdeep's 2x2 tree on the sand")
  check(Trees.part("dewford", 0x339) == Trees.HUGE and Trees.part("dewford", 0x33B) == Trees.HUGE
    and Trees.part("dewford", 0x350) == Trees.HUGE and Trees.part("dewford", 0x331) == nil
    and Trees.part("mossdeep", 0x339) == nil, "Birth Island's 3x3 trees")
  check(Trees.groundMetatile("dewford", 0x329) == 0x170 and Trees.groundMetatile("dewford", 0x337) == 0x1E2,
    "...their upper rows lay their ground")
  check(Trees.part("fortree", 0x270) == Trees.SMALL and Trees.part("fortree", 0x278) == Trees.SMALL
    and Trees.part("mossdeep", 0x271) == nil and Trees.groundMetatile("fortree", 0x27A) == 0x001
    and Trees.groundMetatile("fortree", 0x2DF) == 0x001, "the secret base's shrub: small trees, its top grass")
  do
    local q = {}
    local function hput(a, b, c, d, u0, v0, u1, v1, kind) q[#q + 1] = { a, b, c, d, u0, v0, u1, v1, kind } end
    Trees.emit(hput, "mossdeep", 0x313, 4, 7, Trees.HUGE, function() return nil end)
    check(#q == 2 and q[1][9] == "ground" and q[1][5] == 64 and q[1][6] == 176 and q[2][9] == "card"
      and q[2][5] == 16 and q[2][7] == 32 and q[2][6] == 176 and q[2][8] == 224,
      "a 3x3 tree's middle cell: its slice of the ground, its column of the crown")
    local top, foot = q[2][1], q[2][3]
    check(near(foot[3], 7.75) and near(foot[2], 0) and near(top[2], 0.766044 * 3) and near(foot[3] - top[3], 0.642788 * 3),
      "...three cells long, leant back at 50 degrees from 0.75 into its trunk row")
    q = {}
    Trees.emit(hput, "dewford", 0x33B, 4, 7, Trees.HUGE, function() return nil end, { rock = true })
    check(#q == 2 and q[1][5] == 0 and q[1][6] == 112 and q[2][5] == 80 and q[2][7] == 88
      and near(q[2][1][1], 4.5) and near(q[2][2][1], 5) and near(q[2][3][3] - q[2][1][3], 0.4 * 3 * 44 / 48),
      "...Birth Island's half a cell over: half a column on its half of the cell, steeper against rock")
    q = {}
    Trees.emit(hput, "mossdeep", 0x310, 4, 7, 2, function() return nil end)
    check(q[1][5] == 48 and q[1][6] == 192 and q[2][5] == 64 and q[2][6] == 80,
      "...the 2x2 on the sand: its ground at 48,192, Mossdeep's crown")
    q = {}
    Trees.emit(hput, "fortree", 0x278, 4, 7, Trees.SMALL, function() return nil end)
    check(#q == 2 and q[1][5] == 80 and q[1][6] == 112 and q[2][5] == 48 and q[2][6] == 224
      and near(q[2][3][3], 7.95), "...the shrub opened: the middle's floor, its open column")
  end

  -- Hoenn's art off the cartridge (Trees.gameArt): a piece's pixels read off the tiles, checked
  -- against its checksum; a piece read wrong is left out, and the trees standing with it
  do
    local T = dofile("src/scene/trees.lua")
    -- (one piece: the small tree's crown, 16x32 at 32,32, its left column read off metatile 0x00E's
    -- upper layer on a lattice at 32,32, through a recolouring on its second row)
    local D = { layouts = { petalburg = "LAYOUT_PETALBURG_CITY" },
                entries = { { "petalburg", 0x00E, 1, 0, 0 }, { "petalburg", 0x00E, 1, 0, 0, "ash" } },
                recolour = { ash = { [31] = 1023 } }, pieces = {} }
    local function pick(x, y)
      if x ~= 32 or y < 32 or y > 33 then return 0 end
      return y == 32 and 1 or 2
    end
    local function reader(blue)
      return function(sec)
        if sec ~= "petalburg" then return nil end
        return function(mid, layer, x, y)
          if mid ~= 0x00E or layer ~= 1 or x ~= 0 then return nil end
          return 0, 0, blue, 1
        end
      end
    end
    local sum = 0
    for _ = 1, 2 do sum = (sum * 31 + 31 + 1) % 2147483647 end
    D.pieces[1] = { 32, 32, 16, 32, sum }
    local set = {}
    local n = T.gameArt(D, pick, reader(1), function(x, y, r, g, b) set[#set + 1] = { x, y, r, g, b } end)
    check(n == 1 and #set == 2 and #T.missing == 0, "Hoenn's art: a piece read off the tiles as its checksum says")
    check(set[1][5] == 1 and set[1][4] == 0 and set[2][4] == 1 and set[2][5] == 1,
      "...each pixel the game's colour, or its recolouring")
    check(T.part("petalburg", 0x0C6) == T.SMALL, "...the trees standing with it stand")
    set = {}
    n = T.gameArt(D, pick, reader(0.5), function(x, y, r, g, b) set[#set + 1] = true end)
    check(n == 0 and #set == 0 and #T.missing == 1, "...read wrong (another game's tiles): left out")
    check(T.part("petalburg", 0x0C6) == nil and T.part("petalburg", 0x015) == T.GRASS
      and T.part("petalburg", 0x1D4) == 0, "...a tree standing with it is none; the others stand")
    n = T.gameArt(D, pick, function() return nil end, function() end)
    check(n == 0 and #T.missing == 1, "...a tileset not found: left out")
    -- read whole (Ruby's, Sapphire's): another drawing of the same metatile is taken as it is - its
    -- colours, the nearest a recolouring lists, its upper layer's clear pixels clear and its
    -- leaves where the port's art is clear, in a block the piece reads
    local function rubyReader(sec)
      if sec ~= "petalburg" then return nil end
      return function(mid, layer, x, y)
        if mid ~= 0x00E or layer ~= 1 then return nil end
        if x == 0 and y == 1 then return 0, 0, 0, 0 end
        if x <= 1 then return 0, 0, 0.5, 1 end
        return 0, 0, 0, 0
      end
    end
    local W = {}
    local function alpha(x, y) return 0 end
    local nw
    n, nw = T.gameArt(D, pick, rubyReader, function(x, y, r, g, b, a) W[y * 1000 + x] = { r, g, b, a } end,
      { whole = true, alpha = alpha })
    check(n == 1 and nw == 1 and #T.missing == 0, "...read whole (Ruby's): the piece read")
    local p0, p1, p2 = W[32032], W[32033], W[33032]
    check(p0 and near(p0[3], 16 / 31) and p0[4] == 1 and p1 and p1[4] == 1 and p2 and p2[4] == 0,
      "...its colours, its leaves past the port's outline, its clear pixels clear")
    check(T.part("petalburg", 0x0C6) == T.SMALL, "...the trees standing with it stand")
    n = T.gameArt(D, pick, function() return nil end, function() end, { whole = true, alpha = alpha })
    check(n == 1 and #T.missing == 0, "...read whole, an upper layer's metatile the game lacks: nothing drawn")
    -- (a lower layer's: its block's ground read from the metatile the rest of the block is; none
    -- such, the piece left out)
    local G = { layouts = D.layouts, recolour = {}, pieces = { { 32, 48, 16, 16, 1 } },
                entries = { { "petalburg", 0x001, 0, 0, 0 }, { "petalburg", 0x2A7, 0, 0, 0 } } }
    local function gpick(x, y) return (x == 47 and y == 63) and 2 or 1 end
    local function greader(has)
      return function()
        return function(mid, layer, x, y)
          if layer ~= 0 or not has[mid] then return nil end
          return 0, 1, 0, 1
        end
      end
    end
    W = {}
    n, nw = T.gameArt(G, gpick, greader({ [0x001] = true }), function(x, y, r, g, b, a) W[y * 1000 + x] = { r, g, b, a } end,
      { whole = true, alpha = alpha })
    check(n == 1 and nw == 1 and W[63047] and W[63047][2] == 1 and W[63047][4] == 1,
      "...a lower layer's metatile the game lacks: its block's ground")
    gpick = function() return 2 end
    n = T.gameArt(G, gpick, greader({}), function() end, { whole = true, alpha = alpha })
    check(n == 0 and #T.missing == 1, "...none to read it from: left out")
  end

  -- tall grass's tufts (Trees.tuftArt, voxel_atlas.c TuftClear): the tile read whole, its ground
  -- clear - reached from the edge through the grass's own colours, the leaves' highlight (one of
  -- them too) kept where the outline closes it in; on a low card over the floor laid under it
  do
    local T = dofile("src/scene/trees.lua")
    check(T.tuft("petalburg", 0x00D) == nil, "a tuft: none before its art is read")
    -- (grass 0x001: colours 1 and 2; tall grass 0x00D: a 6x6 outline (3) at 5..10 round a
    -- highlight (2) and a leaf (4); Route 113's ash grass the same; Lavaridge's pair not found)
    local function grass(mid, x, y)
      if mid == 0x001 or mid == 0x218 then return (x + y) % 2 == 0 and 1 or 2 end
      if mid == 0x00D or mid == 0x20A then
        if x < 5 or x > 10 or y < 5 or y > 10 then return (x + y) % 2 == 0 and 1 or 2 end
        if x == 5 or x == 10 or y == 5 or y == 10 then return 3 end
        return x == 7 and 2 or 4
      end
      return nil
    end
    local function readerOf(sec)
      if sec == "lavaridge" then return nil end
      return function(mid, layer, x, y)
        local c = grass(mid, x, y)
        if not c or layer ~= 0 then return nil end
        return 0, c / 31, 0, 1
      end
    end
    local px = {}
    local n = T.tuftArt(readerOf, function(x, y, r, g, b, a) px[y * 128 + x] = { g * 31, a } end)
    check(n == 2 and T.tufts[1] and T.tufts[3] and not T.tufts[2], "a tuft: the tiles read, those found")
    local function at(x, y) local p = px[(160 + y) * 128 + 96 + x]; return p and p[2] end
    check(at(0, 0) == 0 and at(4, 9) == 0 and at(5, 5) == 1 and at(7, 7) == 1 and at(8, 8) == 1,
      "...its ground clear, its outline and the highlight it closes in kept")
    local ash = px[(176 + 7) * 128 + 96 + 7]
    check(ash and ash[2] == 1 and ash[1] == 2 and px[176 * 128 + 96][2] == 0, "...Route 113's ash grass the same")
    local i, floor = T.tuft("petalburg", 0x00D)
    check(i == 1 and floor == 0x001 and T.tuft("fallarbor", 0x20A) == 3 and T.tuft("rustboro", 0x20A) == nil
      and T.tuft("lavaridge", 0x206) == nil, "...the tuft a cell is, and its floor; none where not read")
    local q = {}
    T.tuftCard(function(a, b, c, d, u0, v0, u1, v1, what) q[#q + 1] = { a, b, c, d, u0, v0, u1, v1, what } end, 1, 4, 7)
    check(#q == 1 and q[1][9] == "card" and q[1][5] == 96 and q[1][6] == 160 and q[1][8] == 176
      and near(q[1][1][2], 0.375) and near(q[1][1][3], 7) and near(q[1][3][2], 0) and near(q[1][3][3], 8),
      "...its card: the tile, 6 px up at the cell's north edge, its foot the south edge")
  end

  local quads = {}
  local function put(a, b, c, d, u0, v0, u1, v1, kind) quads[#quads + 1] = { a, b, c, d, u0, v0, u1, v1, kind } end
  -- a whole tree: its trunk row's left cell (part 2) at (10, 5), the crown row above it a tree part
  Trees.emit(put, sec, 0x1E4, 10, 5, 2, function(x, y) return y == 4 and 0 or nil end)
  check(#quads == 2 and quads[1][9] == "ground" and quads[2][9] == "card", "a tree cell lays its ground and one crown row")
  check(near(quads[1][1][1], 10) and near(quads[1][1][3], 5) and quads[1][5] == 32 and quads[1][6] == 16,
    "...its ground from the trunk's art (32, 16: the trunk row's left)")
  local top = quads[2][1]
  check(top[2] > 0 and top[3] < 6.35, "...its crown card leans back from the trunk row's foot")
  -- the crown row covered by something else (a roof): that row is added
  quads = {}
  Trees.emit(put, sec, 0x1E4, 10, 5, 2, function() return nil end)
  check(#quads == 3, "a crown row drawn over by something else is added anyway")
  quads = {}
  Trees.emit(put, sec, 0x1E4, 10, 5, 2, function() return false end)
  check(#quads == 2, "...but not across the map's edge")
  -- a small tree: a trunk plate and a 16:32 crown card
  quads = {}
  Trees.emit(put, sec, 0x0C6, 3, 3, Trees.SMALL, function() return nil end)
  check(#quads == 2 and quads[1][5] == 48 and quads[1][6] == 32 and quads[2][5] == 32 and quads[2][8] == 64,
    "a small tree: its trunk plate (48, 32) and crown (32, 32)-(48, 64)")
  -- against rock: a tuft and a small crown stand up steeper; the relief laying the ground: no plate
  quads = {}
  Trees.emit(put, sec, 0x015, 3, 3, Trees.GRASS, function() return nil end, { rock = true, noGround = true })
  check(#quads == 1 and quads[1][9] == "card" and near(quads[1][1][3], 3.825 - 0.8),
    "a tuft against rock: no plate (the relief's), its top 0.8 back")
  check(select(1, Trees.groundArt(sec, 0x015, Trees.GRASS)) == 96 and select(3, Trees.groundArt("mossdeep", 0x2F8, 2)),
    "the tuft's floor at (96, 32); Mossdeep's shallows tree a decal")
  -- a General tree never stands steeper; a tileset's own does (Mossdeep's)
  quads = {}
  Trees.emit(put, sec, 0x1E4, 10, 5, 2, function(x, y) return y == 4 and 0 or nil end, { rock = true })
  local flat = quads[2][1][3]
  quads = {}
  Trees.emit(put, sec, 0x1E4, 10, 5, 2, function(x, y) return y == 4 and 0 or nil end)
  check(near(flat, quads[2][1][3]), "...a General 2x2 tree's crown keeps its lean against rock")
end

-- the stage search's ground kinds (Emerald 3DS's KindOf, src/scene/cells.lua)
do
  local env = {}
  check(Cells.kindOf(env, 0, 0x02) == "grass" and Cells.kindOf(env, 0, 0x03) == "grass", "tall and long grass are grass")
  check(Cells.kindOf(env, 0, 0xD1) == "floor" and Cells.kindOf({ kanto = true }, 0, 0xD1) == "grass",
    "0xD1: Hoenn's bumpy slope is plain, Kanto's Cycling Road grass is grass")
  check(Cells.kindOf(env, 0, 0x17) == "floor" and Cells.kindOf(env, 0, 0x06) == "sand", "shallow water is plain, deep sand sand")
end

-- how a tree's cell lays its ground on the relief (src/scene/relief.lua treeGround)
do
  local Relief = dofile("src/scene/relief.lua")
  local level, step = {}, {}
  for k = 0, 24 do level[k] = 32; step[k] = k < 10 and 48 or 32 end
  check(Relief.treeGround(level, nil) == nil and Relief.treeGround(step, nil) == "slope",
    "level ground: a plate; a slope a level tall: on the relief")
  check(Relief.treeGround(level, { sides = Relief.FACE_TOP, wall = 0x10 }) == "rock", "a wood on a band's rock: the rock's")
end

-- ---------------------------------------------------------------- signs
do
  local Signs = dofile("src/scene/signs.lua")
  -- a 4x4 square in the middle, and a ring with a hole: the hole is the sign's (closed off)
  local solid = {}
  for y = 6, 9 do for x = 6, 9 do solid[y * 16 + x] = true end end
  local rows = Signs.cutout(solid)
  check(rows[6] == 2 ^ 6 + 2 ^ 7 + 2 ^ 8 + 2 ^ 9 and rows[5] == 0, "a sign's mask: its pixels, row by row")
  local ring = {}
  for y = 2, 5 do for x = 2, 5 do if x == 2 or x == 5 or y == 2 or y == 5 then ring[y * 16 + x] = true end end end
  check(Signs.cutout(ring)[3] == 2 ^ 2 + 2 ^ 3 + 2 ^ 4 + 2 ^ 5, "...a hole closed off from the border is the sign's too")
  -- a map: a post open on three sides (2, 2), one of the same drawing against a wall (5, 2), and a
  -- wall (4, 2) beside it; ground plain sand, posts drawn grey on their lower layer's middle
  local map = { ".....", ".....", "..P.WP", "......" }
  local grid = { x0 = 0, y0 = 0, w = 6, h = 4, rows = {} }
  for j = 0, 3 do
    grid.rows[j] = {}
    for i = 0, 5 do
      local ch = map[j + 1]:sub(i + 1, i + 1)
      grid.rows[j][i] = { cx = i, cy = j, pair = "p", kind = (ch == "P" or ch == "W") and "blocked" or "floor",
        coll = (ch == "P" or ch == "W") and 1 or 0, mid = ch == "P" and 7 or ch == "W" and 8 or 1 }
    end
  end
  function grid.at(x, y) return grid.rows[y] and grid.rows[y][x] end
  local function layers(mid)
    local lo = {}
    for k = 0, 255 do
      local x, y = k % 16, math.floor(k / 16)
      local post = mid == 7 and x >= 6 and x < 10 and y >= 4
      lo[k] = post and { 0.5, 0.5, 0.5 } or (mid == 8 and { 0.6, 0.3, 0.2 }) or { 0.8, 0.7, 0.4 }
    end
    return lo, nil
  end
  -- (2, 2) is a sign event, and its metatile one the game's free-standing sign events are drawn with
  local found = Signs.find(grid, { isWall = function(c) return c == 1 end, layers = layers,
    signAt = function(x, y) return x == 2 and y == 2 end, postAt = function(mid) return mid == 7 end })
  local at = {}
  for _, f in ipairs(found) do at[f.cell.cx .. "," .. f.cell.cy] = f end
  check(#found == 2 and at["2,2"] and at["5,2"] and not at["4,2"],
    "signs: a post open on three sides, and one drawn as a sign event against a wall; not the wall")
  -- with no sign events, a post open on three sides still is one; not one drawn alike against a wall
  found = Signs.find(grid, { isWall = function(c) return c == 1 end, layers = layers })
  check(#found == 1 and found[1].cell.cx == 2, "...with no sign event, only the post open on three sides")
  -- the mountain is never a post: the General tileset's rock, a tile drawn in its colours, a cover
  local function one(mid, pair, opt)
    grid.rows[2][2].mid, grid.rows[2][2].pair = mid, pair
    opt = opt or {}
    opt.isWall = function(c) return c == 1 end
    opt.layers = function(m)
      local lo, up = {}, nil
      for k = 0, 255 do
        local x = k % 16
        if m == 0x300 then lo[k] = { 0xDE / 255, 0xB4 / 255, 0xA4 / 255 }   -- the mountain's top colour
        elseif m == 0x301 then
          lo[k] = { 0.8, 0.7, 0.4 }
          up = up or {}
          if x < 12 then up[k] = { 0.4, 0.4, 0.4 } end                     -- drawn over the player
        elseif m >= 0x64 and m <= 0xBF then lo[k] = (x >= 6 and x < 10) and { 0.5, 0.5, 0.5 } or { 0.8, 0.7, 0.4 }
        else return layers(m) end
      end
      return lo, up
    end
    local f = Signs.find(grid, opt)
    for _, s in ipairs(f) do if s.cell.cx == 2 and s.cell.cy == 2 then return true end end
    return false
  end
  check(not one(0x070, "general__mossdeep", { mountainRock = true }) and one(0x070, "general__mossdeep"),
    "...not the General tileset's mountain rock (a ledge's end), in Hoenn")
  check(not one(0x300, "general__mossdeep"), "...nor a tile drawn in the mountain's colours")
  check(not one(0x301, "general__mossdeep"), "...nor one drawn over the player down the cell (a boulder)")
  check(one(0x070, "general__mossdeep", { mountainRock = true, signAt = function(x, y) return x == 2 and y == 2 end }),
    "...but a sign event always is")
  grid.rows[2][2].mid, grid.rows[2][2].pair = 7, "p"
  check(at["2,2"].rows[4] == 2 ^ 6 + 2 ^ 7 + 2 ^ 8 + 2 ^ 9 and at["2,2"].rows[3] == 0 and at["2,2"].ground == 1,
    "...its silhouette is what the ground round it does not draw; its cell laid with that ground")
  -- a sign drawn as a post's (its upper layer one, pixel for pixel) is that upper layer alone
  local function postLayers(mid)
    local lo, up = layers(mid)
    if mid ~= 7 then return lo, up end
    up = {}
    for k = 0, 15 do up[2 * 16 + k] = { 0.1, 0.2, 0.3 } end
    return lo, up
  end
  local upKey = Signs.upperKey(select(2, postLayers(7)))
  found = Signs.find(grid, { isWall = function(c) return c == 1 end, layers = postLayers,
    signAt = function(x, y) return x == 2 and y == 2 end, postUpper = function(k) return k == upKey end })
  local post
  for _, f in ipairs(found) do if f.cell.cx == 2 and f.cell.cy == 2 then post = f end end
  check(post and post.rows[2] == 2 ^ 16 - 1 and post.rows[4] == 0,
    "...one drawn as a post's sign is its upper layer alone, its lower layer all ground")
  local quads, top = 0, 0
  top = Signs.emit(at["2,2"].rows, 16, function() quads = quads + 1 end)
  check(quads > 0 and quads % 6 == 0 and near(top, 12 / 16), "...a solid of its pixels, as tall as it is drawn")
end

-- ---------------------------------------------------------------- buildings
do
  local K = dofile("src/scene/models/kernel.lua")
  dofile("src/scene/models/solids.lua")(K)
  local specs = dofile("src/scene/models/specs.lua")(K)
  local solidSpecs = dofile("src/scene/models/solid_specs.lua")(K, specs)
  local fortreeSpecs = dofile("src/scene/models/fortree.lua")(K, specs)
  local B = dofile("src/scene/buildings.lua")
  -- the kernel: clipping keeps the coordinates it carries exact
  local half = K.clip({ { 0, 0, 10 }, { 4, 0, 14 }, { 4, 4, 18 }, { 0, 4, 14 } }, 1, 2, true)
  local edge = 0
  for _, p in ipairs(half) do if near(p[1], 2) then edge = edge + 1; check(near(p[3], 12 + p[2]), "a clipped point's carried value is interpolated") end end
  check(#half == 4 and edge == 2, "a square clipped down its middle keeps four corners, two on the cut")
  check(#K.triangulate({ { 0, 0 }, { 4, 0 }, { 4, 4 }, { 2, 1 }, { 0, 4 } }) == 3, "a concave pentagon is three ears")
  -- a tile repeated over a face: one piece per repeat, each a translation of the art
  local pieces = K.tilePieces({ { 0, 0 }, { 20, 0 }, { 20, 8 }, { 0, 8 } }, K.Tile(8, 40, 16, 48))
  check(#pieces == 3, "a 20-wide face over an 8-wide tile: three pieces")
  local ok = true
  for _, pc in ipairs(pieces) do
    for _, p in ipairs(pc) do if p[4] < 40 - 1e-9 or p[4] > 48 + 1e-9 or p[3] < 8 - 1e-9 or p[3] > 16 + 1e-9 then ok = false end end
  end
  check(ok, "...every piece reads inside the tile")
  -- a wall projected: u = X, v = Z - Y
  local mesh = K.build({ K.Walls("w", { { 0, 64 }, { 32, 64 } }, 0, 20) })
  local proj = true
  for _, t in ipairs(mesh.tris) do
    for k = 1, 3 do if not (near(t[k][4], t[k][1]) and near(t[k][5], t[k][3] - t[k][2])) then proj = false end end
  end
  check(#mesh.tris == 2 and proj, "a wall the drawing shows is the drawing projected (u = X, v = Z - Y)")
  -- every spec builds (the same triangles as Emerald 3DS's generator: see DEVELOPMENT.md)
  local built, bad = 0, nil
  -- (a spec read off its drawing gets a made-up one: opaque but for a clear top-left corner)
  local function fakeArt(w, h)
    local a = { w = w * 16, h = h * 16, px = {} }
    for v = 0, a.h - 1 do
      for u = 0, a.w - 1 do
        local o = (v * a.w + u) * 4
        a.px[o + 1], a.px[o + 2], a.px[o + 3], a.px[o + 4] = (u % 7) / 7, (v % 5) / 5, 0.5, (u + v > 6) and 1 or 0
      end
    end
    return a
  end
  local artSpecs = 0
  -- (a spec reading another building's drawing gets a made-up one too)
  -- (and a tile animation's two frames, a metatile's lower layer)
  local artCtx = { layoutArt = function(_, _, _, w, h) return fakeArt(w, h) end,
    animFrames = function()
      return { [0] = function(x, y) return x / 16, y / 16, 0.25 end, [1] = function(x, y) return y / 16, x / 16, 0.75 end }
    end,
    lowerOf = function() return function(x, y) return x / 16, y / 16, 0.5 end end }
  for _, sp in ipairs(specs) do
    local okB, m = pcall(function()
      if sp.parts_art then
        artSpecs = artSpecs + 1
        K.HEIGHTSOLID_LOD = sp.lod
        local art = fakeArt(sp.rect[3], sp.rect[4])
        if sp.name:find("^fortree_bridge") then
          -- (a bridge is read off its planks' colours: a plank across the cell)
          for v = 1, 15 do
            for u = 2, 13 do
              local o = (v * art.w + u) * 4
              art.px[o + 1], art.px[o + 2], art.px[o + 3], art.px[o + 4] = 238 / 255, 246 / 255, 189 / 255, 1
            end
          end
        end
        local okA, parts, tex = pcall(sp.parts_art, art, artCtx)
        K.HEIGHTSOLID_LOD = nil
        assert(okA, parts)
        assert(not tex or (tex.w and tex.h))
        return K.build(parts)
      end
      return K.build(sp.parts())
    end)
    if okB and #m.tris > 0 then built = built + 1 else bad = sp.name .. " " .. tostring(m) end
  end
  check(built == #specs and #specs >= 100 and artSpecs >= 50 and #solidSpecs >= 30,
    "every building spec builds (" .. built .. "/" .. #specs .. ", " .. tostring(bad) .. ")")
  -- solids: a dome cut to a drawn disc stands within its drawing and is closed (walls at its ends)
  do
    local W = 32
    local a = { w = W, h = W, px = {} }
    for v = 0, W - 1 do
      for u = 0, W - 1 do
        local o = (v * W + u) * 4
        local inside = ((u + 0.5 - 16) / 16) ^ 2 + ((v + 0.5 - 16) / 16) ^ 2 <= 1
        a.px[o + 1], a.px[o + 2], a.px[o + 3], a.px[o + 4] = 0.5, 0.5, 0.5, inside and 1 or 0
      end
    end
    local tex = K.withRing(a, {})
    local hs = K.HeightSolid("d", tex, W, K.Volume():dome(16, 20, 15, 10, 12), { depth = { 0, 32 }, step = 1, mirror_z = 20 })
    local m = K.build({ hs })
    local inDrawing, walls, front = true, 0, 0
    for _, t in ipairs(m.tris) do
      if t.tag == "d~proj" then
        front = front + 1
        for k = 1, 3 do
          local u, v = t[k][4], t[k][5]
          if u < -1e-6 or u > W + 1e-6 or v < -1.5 or v > W + 0.01 then inDrawing = false end
        end
      elseif t.tag == "d.wall~behind~proj" then walls = walls + 1 end
    end
    check(front > 0 and walls > 0 and inDrawing, "a HeightSolid: its seen faces read its drawing, walls close its ends")
    -- clip_art cuts a card standing past the drawing to the drawing's box
    local cm = K.mesh()
    cm:poly({ { -8, 0, 40, -8, 40 }, { 40, 0, 40, 40, 40 }, { 40, 48, 40, 40, -8 }, { -8, 48, 40, -8, -8 } }, 1, "c")
    K.clipToArt(cm, a)
    local inside = true
    for _, t in ipairs(cm.tris) do
      for k = 1, 3 do if t[k][4] < 0 or t[k][4] > 32 or t[k][5] < 0 or t[k][5] > 32 then inside = false end end
    end
    check(#cm.tris >= 2 and inside, "clip_art: a card past the drawing is cut to its box")
  end
  local lh
  for _, sp in ipairs(specs) do if sp.name == "littleroot_house_w" then lh = K.build(sp.parts()) end end
  check(lh and #lh.tris == 614, "Littleroot's house: 614 triangles, as the generator makes it")

  -- placing: a 2x2 building over a fake map, its art read from fake layers
  local spec = { name = "hut", layout = "L", rect = { 1, 1, 2, 2 }, ground = { 1 } }
  local refMids = { [1] = { [1] = 10, [2] = 11 }, [2] = { [1] = 12, [2] = 13 } }
  local ctx = { layout = function(id)
    return id == "L" and { pair = "general__x", mid = function(x, y) return (refMids[y] or {})[x] or 1 end } or nil
  end }
  local ref = B.reference(spec, ctx)
  check(ref and ref.w == 2 and ref.template[1] == 10 and ref.template[4] == 13, "a reference reads its template")
  -- layers: ground (1) is plain green; 10..13 draw a roof on their upper layer's top half only
  local src = {
    under = function(m, x, y) if m == 1 or (m >= 10 and m <= 13) then return 0, 1, 0, 1 end end,
    over = function(m, x, y) if m >= 10 and m <= 13 and y < 8 then return 1, 0, 0, 1 end return 0, 0, 0, 0 end,
  }
  local art = B.art(spec, ref, src)
  local function alpha(x, y) return art.px[(y * art.w + x) * 4 + 4] end
  check(art.w == 32 and alpha(3, 3) == 1 and alpha(3, 12) == 0, "its art: the upper layer kept, the ground's quarters clear")
  local core = B.core(spec, ref, art)
  check(#core == 4, "...every cell it draws in is core")
  -- the map: the hut at (5, 3) and a half copy at (9, 3)
  local mapMids = { ["5,3"] = 10, ["6,3"] = 11, ["5,4"] = 12, ["6,4"] = 13, ["9,3"] = 10, ["10,3"] = 11 }
  local grid = { w = 14, h = 8, rows = {} }
  for j = 0, 7 do
    grid.rows[j] = {}
    for i = 0, 13 do grid.rows[j][i] = { cx = i, cy = j, kind = "floor", pair = "general__y", mid = mapMids[i .. "," .. j] or 1 } end
  end
  grid.at = function(x, y) local r = grid.rows[y]; return r and r[x] end
  local md = { spec = spec, ref = ref, core = core, primaryOnly = true, tris = K.build({ K.Walls("w", { { 0, 32 }, { 32, 32 } }, 0, 16) }).tris }
  local found = B.find(grid, { md })
  check(#found == 1 and found[1].cx == 5 and found[1].cy == 3, "it stands where the map draws it whole, not at a half copy")
  md.primaryOnly = false
  check(#B.find(grid, { md }) == 0, "...a building of a secondary tileset stands only over its own pair")
  md.primaryOnly = true
  -- a town's own metatile drawing the building's pixels stands for the template's (not the anchor)
  grid.rows[4][6].mid = 99
  md.art = art
  check(#B.find(grid, { md }) == 0, "a cell drawn otherwise: no building")
  local alike = B.find(grid, { md }, function(m, cell, i, j) return cell.mid == 99 and i == 1 and j == 1 end)
  check(#alike == 1 and alike[1].cx == 5, "...unless that cell draws what the model owns there")
  grid.rows[4][6].mid = 13
  check(B.groundOf(grid, found[1], function() return true end) == 1, "...on the ground round it")
  local tops = B.tops(md)
  check(near(tops["0,1"], 1) and tops["1,1"] ~= nil, "a model's height over its cells, in tiles (the wall: 16 px)")
  -- the stage keeps the feet off a building's cells, as off a card's
  local open = { w = 30, h = 30, rows = {} }
  for j = 0, 29 do
    open.rows[j] = {}
    for i = 0, 29 do open.rows[j][i] = { cx = i, cy = j, kind = "floor" } end
  end
  open.at = function(x, y) local r = open.rows[y]; return r and r[x] end
  local opts = { player = { cx = 15, cy = 20 }, feet = { player = { 72, 114 }, enemy = { 176, 70 } } }
  local free = Stage.search(Camera, open, opts)
  local pf = open.at(math.floor(free.feet.player[1]), math.floor(free.feet.player[2]))
  pf.model, pf.top = true, 2
  local moved = Stage.search(Camera, open, opts)
  check(moved.score < free.score and (moved.tx ~= free.tx or moved.tz ~= free.tz),
    "the stage moves off a building's cell (" .. free.score .. " -> " .. moved.score .. ")")
  local verts = {}
  B.emit(found[1], 5, 3, function(v) verts[#verts + 1] = v end)
  check(#verts == 6 and near(verts[1][1], 0) and near(verts[1][3], 2) and near(verts[3][2], 1),
    "its triangles in tiles from the window's origin, 16 pixels a tile")
end

-- -------------------------------------------------------- hedges, fences, kits
do
  local K = dofile("src/scene/models/kernel.lua")
  local Fence = dofile("src/scene/models/fence.lua")(K)
  local C = dofile("src/scene/models/components.lua")(K, Fence)
  local B = dofile("src/scene/buildings.lua")
  local p, s = C.names("general__battle_frontier_outside_west")
  check(p == "general" and s == "battlefrontieroutsidewest", "a pair's names, as the specs spell tilesets")
  -- a fake map: a hedge run (0x23d) of three cells in Petalburg's tiles, the same tiles in
  -- another town's pair, and a curb of nothing but its plain middle (0x05E)
  local function grid(cells)
    local g = { w = 12, h = 8, rows = {} }
    for j = 0, 7 do
      g.rows[j] = {}
      for i = 0, 11 do
        local c = cells[i .. "," .. j]
        g.rows[j][i] = { cx = i, cy = j, kind = "floor", pair = c and c[2] or "general__petalburg", mid = c and c[1] or 1 }
      end
    end
    g.at = function(x, y) local r = g.rows[y]; return r and r[x] end
    return g
  end
  local g = grid({ ["2,2"] = { 0x23d }, ["3,2"] = { 0x23d }, ["3,3"] = { 0x23d },
                   ["8,2"] = { 0x23d, "general__rustboro" }, ["6,6"] = { 0x05E }, ["7,6"] = { 0x05E } })
  local runs = C.find(g)
  local hedges, curbs = 0, 0
  for _, r in ipairs(runs) do
    if r.spec.name == "hedge" then
      hedges = hedges + 1
      check(r.x0 == 2 and r.y0 == 2 and r.w == 2 and r.h == 2 and r.owned["1,1"] and not r.owned["0,1"],
        "a hedge run: its cells, connected, in its bounding box")
    end
    if r.spec.name == "curb" then curbs = curbs + 1 end
  end
  check(hedges == 1, "...only in its own tileset's towns")
  check(curbs == 0, "a run of nothing but a curb's plain middle is the road, not a curb")
  -- a curb of six cells across: cut into the map's blocks of 4 (cells 1-3, 4-6), each told that
  -- the run goes on past its seam
  local cg = grid({ ["1,4"] = { 0x03D }, ["2,4"] = { 0x03D }, ["3,4"] = { 0x03D }, ["4,4"] = { 0x03D },
                    ["5,4"] = { 0x03D }, ["6,4"] = { 0x03D } })
  local pieces = {}
  for _, r in ipairs(C.find(cg)) do
    if r.spec.name == "curb" then pieces[r.x0] = r end
  end
  local a, b = pieces[1], pieces[4]
  check(a and b and a.w == 3 and b.w == 3 and a.east[0] and not a.west[0] and b.west[0] and not b.east[0],
    "a long run is cut into blocks aligned on its map, each open where the run goes on")
  -- a side face reading one colour throughout is one polygon (PlanPrism's `art`)
  local plainArt = Fence.newArt(4, 16)
  for i = 1, #plainArt.px, 4 do plainArt.px[i], plainArt.px[i + 1], plainArt.px[i + 2], plainArt.px[i + 3] = 0.5, 0.5, 0.5, 1 end
  local function sides(o)
    local n = 0
    for _, t in ipairs(K.build({ K.PlanPrism("post", { { 0, 0 }, { 8, 0 }, { 8, 2 }, { 0, 2 } }, 0, 10, { 0, 2, 16 }, o) }).tris) do
      if t[1][3] == 0 and t[2][3] == 0 and t[3][3] == 0 then n = n + 1 end
    end
    return n
  end
  check(sides({ art = plainArt }) == 2 and sides() > 2,
    "a post's plain back is one quad, not a piece every repeat of its strip")
  -- built from a fake drawing: every cell's upper layer a block 12 rows tall from row 4
  local src = {
    under = function(m) if m then return 0.2, 0.6, 0.2, 1 end end,
    over = function(m, x, y)
      if m == 0x23d and y >= 4 then return 0.1, 0.5, 0.1, 1 end
      return 0, 0, 0, 0
    end,
  }
  local hedgeRun
  for _, r in ipairs(runs) do if r.spec.name == "hedge" then hedgeRun = r end end
  local built = C.build(hedgeRun, src, function(x, y) local c = g.at(x, y); return c and c.mid end, function() return nil end)
  local mesh = built and K.build(built.parts)
  check(mesh and #mesh.tris > 0, "a hedge run builds a solid read off its drawing")
  local tall = 0
  for _, t in ipairs(mesh and mesh.tris or {}) do for k = 1, 3 do tall = math.max(tall, t[k][2]) end end
  check(math.abs(tall - 11) < 1e-6, "...its front the spec's 11 rows tall (" .. tall .. ")")
  -- a fence's rasteriser: a projected wall covers the pixels the drawing shows it on
  local tex = Fence.newArt(16, 16)
  for i = 4, #tex.px, 4 do tex.px[i] = 1 end
  local wall = K.build({ K.Walls("w", { { 2, 12 }, { 10, 12 } }, 0, 6) }).tris
  local cov = Fence.drawnBy(wall, tex, 16, 16)
  check(cov[6 * 16 + 2] and cov[11 * 16 + 9] and not cov[12 * 16 + 5] and not cov[8 * 16 + 11],
    "the pixels a post's front draws at 45 degrees (u = X, v = Z - Y)")
  -- kits: a block found by its corner, top row, end and foot
  local kg = grid({ ["1,1"] = { 0x220, "general__rustboro" }, ["2,1"] = { 0x221, "general__rustboro" },
                    ["3,1"] = { 0x223, "general__rustboro" }, ["1,2"] = { 0x228, "general__rustboro" },
                    ["1,3"] = { 0x240, "general__rustboro" } })
  local specs = dofile("src/scene/models/specs.lua")(K)
  local kits = B.kits(kg, specs.kits, function(pair) return select(2, C.names(pair)) end)
  check(#kits == 1 and kits[1].cx == 1 and kits[1].cy == 1 and kits[1].spec.rect[3] == 3 and kits[1].spec.rect[4] == 3,
    "a Rustboro block: found by its corner, 3 wide to its end, 3 tall to its foot")
  local okK, km = pcall(K.build, kits[1].spec.parts())
  check(okK and #km.tris > 0, "...and built as a flat-roofed block of that size")
end

-- ---------------------------------------------------------------- relief
do
  local Relief = dofile("src/scene/relief.lua")
  local function u16(v) return string.char(v % 256, math.floor(v / 256) % 256) end
  local function u32(v) return u16(v % 65536) .. u16(math.floor(v / 65536)) end
  -- a relief.bin: layout 7, 2 x 1 cells, cell (1, 0) a south face a level tall (its north row
  -- 16 px, its south row 0); one cut variant (the tile's lower half its background), one cut record
  local heights = {}
  for j = 0, 4 do for i = 0, 4 do heights[#heights + 1] = string.char((4 - j) * 4) end end
  local head = "VXL4" .. u16(1) .. u16(5)
  local index = u16(7) .. u16(1) .. u16(2) .. u16(1) .. u32(8 + 14) .. u16(0)
  local cells = string.char(1, 0) .. table.concat(heights)
  local blob = head .. index .. cells
  local rows = ""
  for j = 0, 15 do rows = rows .. u16(j >= 8 and 0xFFFF or 0) end
  local cutTable = u16(1) .. u16(1) .. u16(7) .. u16(0x70) .. rows
    .. u16(7) .. string.char(1, 0) .. u16(0) .. u16(16) .. u16(1) .. u16(0x7C) .. string.char(0xFF, 0)
  local s = blob .. cutTable .. u32(#blob) .. "CUTS"
  local R = Relief.parse(s)
  local L = R and R.layouts[7]
  check(L and L.w == 2 and L.h == 1 and L.cells[1] and L.cells[1][0] == 16 and L.cells[1][24] == 0 and not L.cells[0],
    "relief: a layout's cells read, heights in pixels, row by row")
  local cut = L and L.cuts[1]
  check(cut and cut.variant == 0 and cut.foot == 16 and cut.ground == 1 and cut.wall == 0x7C and cut.sides == 0xFF
    and L.faceTile == 0x7C and R.variants[0].metatile == 0x70 and R.variants[0].rows[8] == 0xFFFF,
    "...its cut record and variant, the map's face tile its commonest wall")
  check(Relief.isSlope(L.cells[1]) and Relief.centre(L.cells[1]) == 8 and Relief.sample(L.cells[1], 0.5, 0) == 16,
    "...a slope, its middle and its points sampled")
  -- faces lean: a column of two faces under a top (32 px) over a floor; each face's points stand as
  -- far south as the top they fall from, the top and the floor where their heights put them
  do
    local function grid(f) local g = {}; for j = 0, 4 do for a = 0, 4 do g[j * 5 + a] = f(j, a) end end; return g end
    local col = { [0] = grid(function() return 32 end), grid(function(j) return 32 - 4 * j end),
                  grid(function(j) return 16 - 4 * j end), grid(function() return 0 end) }
    local function at(x, y) return x == 0 and col[y] or nil end
    local d1, d2 = Relief.lean(at, 0, 1, col[1]), Relief.lean(at, 0, 2, col[2])
    check(d1 and d1[0] == 32 and d1[24] == 24 and d2 and d2[0] == 24 and d2[24] == 16,
      "faces lean: a stack of faces is one slope from its top, a tall one leaning a tile in all")
    check(Relief.lean(at, 0, 0, col[0]) == nil and Relief.lean(at, 0, 3, col[3]) == nil,
      "...the top and the floor keep their place")
  end
  -- hand-set ground (the workshop's marks): a rounded corner meets the slopes beside it, a hollow too
  do
    local sw, west, south = Relief.markedCell(0, 5), Relief.markedCell(0, 3), Relief.markedCell(0, 1)
    local hollow = Relief.markedCell(0, 9)
    local okN, okE, okH = true, true, true
    for i = 0, 4 do
      if sw[i] ~= west[i] then okN = false end                       -- its north edge: the west slope's
      if sw[i * 5 + 4] ~= south[i * 5 + 4] then okE = false end      -- its east edge: the south slope's
      if hollow[4 * 5 + i] ~= west[4 * 5 + i] or hollow[i * 5] ~= south[i * 5] then okH = false end
    end
    check(okN and okE and sw[4] == 16 and sw[20] == 0 and Relief.markedCell(2, 0)[12] == 32,
      "hand-set ground: a rounded corner's edges meet the slopes beside it; a flat cell stands at its level")
    check(okH and hollow[20] == 0 and hollow[4] == 16, "...a hollow's edges meet them too, low at its corner")
  end
  -- a tile cut corner to corner: one 45-degree side; a half cut straight across: none
  local tri = {}
  for j = 0, 15 do
    local r = 0
    for i = 0, 15 do if i + j > 15 then r = r + 2 ^ i end end
    tri[j] = r
  end
  local d = Relief.cutDiagonals(tri)
  check(d.count == 1 and d.a[1] == 1 and d.b[1] == 1, "a cut tile's rock cut along its diagonal")
  check(Relief.cutDiagonals(R.variants[0].rows).count == 0, "...a straight cut has no diagonal")
  local tex = Relief.cutTexture(R.variants[0].rows, function() return { 1, 0, 0 } end)
  check(tex[0] and not tex[8 * 16], "...its texture: the rock drawn, the background clear")
  -- a seam: two maps side by side, the east one's edge a level under the west one's
  local A = { base = 0, w = 1, h = 2, cells = {} }
  local Bm = { base = 0, w = 1, h = 2, cells = {} }
  local function level(v) local g = {} for k = 0, 24 do g[k] = v end return g end
  A.cells[0], A.cells[1] = level(16), level(16)
  check(Relief.seamStep({ L = A, x = 0, y = 0, w = 1, h = 2 }, { L = Bm, x = 1, y = 0, w = 1, h = 2 }) == 16,
    "a seam asks the map beside to stand a level up to meet it")
  -- a cell with cliffs: its south face walled down to the lower ground in front
  local quads = 0
  local B = { quad = function() quads = quads + 1 end, tri = function() quads = quads + 1 end,
              sameMap = function() return true end, cell = function(x, y) return x == 0 and y == 0 and level(16) or nil end,
              cut = function() return nil end, variant = function() return nil end,
              tileUV = function() return 0, 0, 1, 1 end, metatileUV = function() return 0, 0, 1, 1 end,
              cutUV = function() return nil end }
  Relief.cliffWalls(B, 0, 0, level(16), level(16), 0x7C, nil, 0, 0xFF, false)
  check(quads == 12, "...a level-topped cell walls its west, east and south sides down to the ground, a quad a lattice step")
  -- a model round-trips through relief.bin's bytes
  local M = Relief.decode(s)
  check(Relief.encode(M) == s, "...a relief.bin decoded and encoded again is the same bytes")
  check(Relief.pyround(2.5) == 2 and Relief.pyround(3.5) == 4 and Relief.pyround(-0.5) == 0,
    "...heights rounded as Python rounds (half to even)")
end

-- ---------------------------------------------------------------- relief's last passes
do
  local Relief = dofile("src/scene/relief.lua")
  local Post = dofile("src/scene/relief_post.lua")
  local v, order = Post.json('{"b":1,"a":{"y":[1,2],"x":null},"c":true}')
  check(order[v][1] == "b" and order[v][2] == "a" and order[v][3] == "c" and v.a.x == Post.NULL and v.a.y[2] == 2,
    "the hand marks' JSON: objects keep their keys' order, null kept apart from absent")
  -- a cut tile on level ground at 32 px whose foot sank to 0: raised to the ground beside it
  local function level(h) local g = {} for k = 0, 24 do g[k] = h end return g end
  local M = { layouts = { [5] = { w = 3, h = 3, flags = 0, base = 0, cells = {} } }, cuts = {}, edges = {} }
  for k = 0, 8 do M.layouts[5].cells[k] = level(32) end
  M.cuts[5 * 65536 + 1 * 256 + 1] = { 0, 0, 0xFFFF, 0xFFFF, 0xFF, 0 }
  check(Post.cutFeet(M) == 1 and M.cuts[5 * 65536 + 257][2] == 32, "a cut tile's foot raised to the ground round it")
  -- the marks: a level set on a cell with no lattice yet (on one that has its own, a level only
  -- places a piece or a cut), a base on the map
  M.layouts[5].cells[2] = nil
  local world = { index = function(n) return n == "LAYOUT_X" and 5 or nil end, size = function() return 3, 3 end,
                  links = {}, tilesets = function() return "gTileset_General", "gTileset_X" end,
                  metatile = function() return 0 end, isWater = function() return false end }
  local fixes, ord = Post.json('{"layouts":{"LAYOUT_X":{"base":16,"cells":{"2,0":{"level":48}}}}}')
  Post.applyFixes(M, world, fixes, ord)
  check(M.layouts[5].base == 16 and M.layouts[5].cells[2][12] == 48, "the hand marks: a map's base, a cell's level")
  check(Relief.decode(Relief.encode(M)).layouts[5].cells[2][0] == 48, "...and written as relief.bin")
end

-- ---------------------------------------------------------------- props, repeat_at
do
  local Props = dofile("src/scene/props.lua")
  -- a 4x4-cell layout's upper layer in subtiles: a sea rock at an odd offset (subtile 3, 1), a
  -- sea stack at (0, 4) without its optional corner
  local at, order = {}, {}
  local function put(sx, sy, tile, pal)
    local k = sy * 4096 + sx
    at[k] = tile + pal * 1024
    order[#order + 1] = k
  end
  put(3, 1, 141, 1); put(4, 1, 142, 1); put(3, 2, 157, 1); put(4, 2, 158, 1)
  local stack = { { false, 65, 68, false }, { 80, 81, 84, 85 }, { 128, 129, 132, 133 }, { 144, 145, 148, 149 } }
  for j, row in ipairs(stack) do
    for i, t in ipairs(row) do if t then put(i - 1, 4 + j - 1, t, 3) end end
  end
  table.sort(order)
  local L = { w = 4, h = 4, primary = "general", secondary = "petalburg" }
  local found = Props.find(L, function() return { at = at, order = order } end, function() return {} end)
  local rock, st
  for _, f in ipairs(found) do
    if f.name == "sea_rock" then rock = f elseif f.name == "sea_stack" then st = f end
  end
  check(#found == 2 and rock and rock.sx == 3 and rock.sy == 1 and st and st.sx == 0 and st.sy == 4
    and not st.present["3,0"] and st.present["1,0"], "props: a sea rock at an odd offset, a stack without its corner")
  local cells, x0, y0, w, h = Props.cellsOf("sea_rock", 3, 1)
  check(#cells == 4 and x0 == 1 and y0 == 0 and w == 2 and h == 2, "...the odd rock lies over four cells")
  local fal = Props.find({ w = 4, h = 4, primary = "general", secondary = "fallarbor" },
    function() return { at = at, order = order } end, function() return {} end)
  local falStack = false
  for _, f in ipairs(fal) do if f.name == "sea_stack_fallarbor" then falStack = true end end
  check(#fal == 2 and not falStack,
    "...the General's objects in any town; Fallarbor's own stack only in its palette 11")
  -- a mound off a drawn disc: lifted, every point still on its drawing at 45 degrees
  local K = dofile("src/scene/models/kernel.lua")
  dofile("src/scene/models/solids.lua")(K)
  local art = { w = 16, h = 16, px = {} }
  for v = 0, 15 do
    for u = 0, 15 do
      local o = (v * 16 + u) * 4
      local inside = (u - 7.5) ^ 2 + (v - 7.5) ^ 2 < 40
      art.px[o + 1], art.px[o + 2], art.px[o + 3], art.px[o + 4] = 0.5, 0.5, 0.5, inside and 1 or 0
    end
  end
  local m = K.build({ K.Mound("mound", K.withRing(art, {}), { rise = 1.0, step = 2, rows = 16 }) })
  local top, onDrawing = 0, true
  for _, t in ipairs(m.tris) do
    for k = 1, 3 do
      local p = t[k]
      top = math.max(top, p[2])
      if not t.tag:find("behind", 1, true) and math.abs((p[3] - p[2]) - p[5]) > 1e-6 then onDrawing = false end
    end
  end
  check(#m.tris > 0 and top > 3 and onDrawing, "a mound stands up off its drawing, its front where the drawing is")
  -- repeat_at: a spec with owned cells stands only where it is drawn or at its places
  local B = dofile("src/scene/buildings.lua")
  local rows = {}
  for j = 0, 3 do
    rows[j] = {}
    for i = 0, 7 do rows[j][i] = { cx = i, cy = j, mid = (i % 4 == 1 and j == 1) and 7 or 1, pair = "p" } end
  end
  local grid = { w = 8, h = 4, rows = rows, at = function(x, y) return rows[y] and rows[y][x] end }
  local md = { spec = { name = "t", rect = { 1, 1, 1, 1 }, owned = { ["0,0"] = true } }, core = { { 0, 0 } },
               ref = { w = 1, h = 1, template = { 7 }, pair = "p" } }
  check(#B.find(grid, { md }) == 1, "an owned spec stands only at its own rect")
  md.spec.repeat_at = { { 1, 1 }, { 5, 1 } }
  check(#B.find(grid, { md }) == 2, "...and at its repeat_at places")
end

-- ── the Cycling Road (src/scene/models/bridge.lua): its helpers, its merge and its dressing ──
do
  local K = dofile("src/scene/models/kernel.lua")
  local Bridge = dofile("src/scene/models/bridge.lua")(K)
  local r = Bridge.runs({ 1, 2, 3, 7, 8, 10 })
  check(#r == 3 and r[1][1] == 1 and r[1][2] == 3 and r[3][1] == 10, "bridge: runs of sorted integers")
  local s = Bridge.split(10, 40)
  check(#s == 3 and s[1][2] == 16 and s[2][2] == 32 and s[3][2] == 40, "bridge: a span cut where cells end")
  -- two drawn deck columns side by side, rows 0-15 at the deck's height: one face, the drawing's own uvs
  local D = Bridge.DECK
  local function top(u)
    return { pts = { { u, D, D }, { u + 1, D, D }, { u + 1, D, D + 16 }, { u, D, D + 16 } },
             uvs = { { u, 0 }, { u + 1, 0 }, { u + 1, 16 }, { u, 16 } }, tag = "deck.top", at = { u, 0 } }
  end
  local m = Bridge.merge({ top(2), top(3), top(4) })
  -- (projected again, as a slanted wall would be: Emerald 3DS tags it so)
  check(#m == 1 and m[1].pts[2][1] == 5 and m[1].uvs[2][1] == 5 and m[1].tag == "deck.top~proj",
    "bridge: drawn columns of one face merge, exact")
  -- (across a cell's edge they stay apart: a model is a cell)
  check(#Bridge.merge({ top(15), top(16) }) == 2, "bridge: ...but never across a cell's edge")
  -- a deck's side 32 px long dressed with the flank: cut where its 16 columns repeat, and at the rail's foot
  local side = { pts = { { 0, D - 18, 0 }, { 0, D - 18, 32 }, { 0, D + 13, 32 }, { 0, D + 13, 0 } },
                 uvs = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } }, tag = "deck.flank_rail_w~depth", at = { 0, 0 } }
  local t = Bridge.tileFlanks({ side })
  local inBand = true
  for _, f in ipairs(t) do
    for _, uv in ipairs(f.uvs) do
      if uv[1] < -1e-6 or uv[1] > 16 + 1e-6 or uv[2] < -1e-6 or uv[2] > 31 + 1e-6 then inBand = false end
    end
  end
  check(#t == 4 and inBand, "bridge: a dressed side cut into the flank's pieces, each read off the flank")
end

-- ── shadow footprints (gen_voxel_buildings.cell_footprints) ──
do
  local B = dofile("src/scene/buildings.lua")
  -- a roof over the west half of the first cell, 8 px up; a decal on the ground in the second
  local function tri(a, b, c) return { a, b, c, shade = 1 } end
  local md = { ref = { w = 2, h = 1 }, tris = {
    tri({ 0, 8, 0, 0, 0 }, { 8, 8, 0, 0, 0 }, { 8, 8, 16, 0, 0 }), tri({ 0, 8, 0, 0, 0 }, { 8, 8, 16, 0, 0 }, { 0, 8, 16, 0, 0 }),
    tri({ 16, 0.25, 0, 0, 0 }, { 32, 0.25, 0, 0, 0 }, { 32, 0.25, 16, 0, 0 }) } }
  local fp = B.footprints(md)
  local half = fp["0,0"]
  local ok = half and #half == 16
  for z = 1, 16 do if not (ok and half[z] == 255) then ok = false end end
  check(ok, "footprint: a cell half covered sets the bits under the roof, row by row")
  check(fp["1,0"] == false, "footprint: what lies on the ground casts nothing (a box: none)")
end

-- ── rooms (src/scene/models/interiors.lua: gen_voxel_buildings.interior_specs) ──
do
  local K = dofile("src/scene/models/kernel.lua")
  dofile("src/scene/models/solids.lua")(K)
  local Art = dofile("src/scene/relief_art.lua")
  local I = dofile("src/scene/models/interiors.lua")(K, Art)
  check(I.inside({ { 0, 0, 4, 4 } }, 3, 3) and not I.inside({ { 0, 0, 4, 4 } }, 4, 0),
    "room shape: a rectangle holds the pixels whose centres are in it")
  check(I.inside({ { "ellipse", 8, 8, 3, 3 } }, 7, 7) and not I.inside({ { "ellipse", 8, 8, 3, 3 } }, 5, 5),
    "room shape: an ellipse")
  check(I.inside({ { { 0, 0 }, { 8, 0 }, { 0, 8 } } }, 1, 1) and not I.inside({ { { 0, 0 }, { 8, 0 }, { 0, 8 } } }, 6, 6),
    "room shape: a polygon")
  local c = I.counter()
  for _, v in ipairs({ 5, 7, 7, 5, 9 }) do I.cAdd(c, v) end
  check(I.mostCommon(c)[1] == 5 and I.mostCommon(c)[2] == 7, "room counter: ties go to the colour met first")
  -- a room of 2 x 2 cells: floor (metatile 1) and a box drawn on cell (0, 0) (metatile 2), its
  -- dark outline round an orange body
  local F, D, B = 0xCDC58B, 0x404040, 0xD08040
  local cells = {}
  cells[1], cells[2] = {}, {}
  for y = 0, 15 do
    for x = 0, 15 do
      cells[1][y * 16 + x] = F
      local inBox = x >= 2 and x <= 13 and y >= 4
      local edge = x == 2 or x == 13 or y == 4 or y == 15
      cells[2][y * 16 + x] = inBox and (edge and D or B) or F
    end
  end
  local function layout(id, blocks)
    local A = { id = id, w = 2, h = 2, blocks = blocks, primary = "p", secondary = "s" }
    function A.metatile(x, y) return blocks[y * 2 + x] % 1024 end
    function A.cellImage(m) return cells[m] end
    return A
  end
  local layouts = { T = layout("T", { [0] = 2, 1, 1, 1 }), U = layout("U", { [0] = 1, 1, 1, 2 }) }
  local io = { layout = function(name) return layouts[name] end }
  local box = { name = "box", shape = { { 0, 0, 16, 16 } }, height = 6, base = 0, leave = {}, walls = {}, cells = {},
                claim = {}, run = {}, skip = {}, at = {}, card = false }
  local reg = I.registry()
  local pieces = I.room({ name = "t", interior = { layout = "T", ground = { 1 }, pieces = { box } } }, io, reg)
  local p = pieces and pieces[1]
  local onlyBox = p ~= nil
  for k, col in pairs(p and p.art.c or {}) do
    local u, v = k % p.art.w, math.floor(k / p.art.w)
    if v < 16 and col == F then onlyBox = false end
  end
  check(#pieces == 1 and p.rect[1] == 0 and p.rect[3] == 1 and p.rect[4] == 1 and onlyBox,
    "room: a piece claims what its shape holds but the floor, in the cells it covers")
  local md = I.build(p)
  check(#md.tris > 0, "room: the piece is read off its pixels (a box at its foot)")
  I.room({ name = "u", interior = { layout = "U", ground = { 1 }, pieces = {} } }, io, reg)
  local at = p.reused_at and p.reused_at[1]
  check(at and at[1] == "U" and at[2] == 1 and at[3] == 1 and at[4] == 1,
    "room: a piece drawn again tile for tile in a later room stands there, on that room's floor")
end

-- ------------------------------------------------------------- the border
do
  -- a cave ends in its border, a room in black
  local cave = fakeEnv({ "..." }, true)
  cave.walled = false
  check(Cells.build(cave, -1, 0, 1, 1).at(-1, 0).kind == "blocked", "a cave (not walled): past the map, its border")
  -- the hand marks' edge fills: { layout, edge, flags, first, last, top, m0..m3 }
  local Relief = dofile("src/scene/relief.lua")
  local edges = {
    { 7, 1, 2, -1, -1, 32, 10, 11, 12, 13 },        -- west, all of it, top 32
    { 7, 4, 2 + 16 * 2, 2, 3, -80, 20, 21, 22, 23 }, -- north, columns 2-3, metatile 1 water
  }
  local f = Relief.edgeFillAt(edges, 7, 6, 5, -1, 2)
  check(f and f.metatile == 11 and f.hasTop and f.top == 32 and not f.water,
    "edge fill: west of the map, phased from its corner as the border block is")
  local g = Relief.edgeFillAt(edges, 7, 6, 5, 3, -2)
  check(g and g.metatile == 21 and g.water and g.top == -80, "...north, in its stretch; its water bit")
  check(Relief.edgeFillAt(edges, 7, 6, 5, 1, -1) == nil, "...north, past its stretch: none")
  local h = Relief.edgeFillAt(edges, 7, 6, 5, -1, -1)
  check(h and h.metatile == 13, "...past a corner: the west edge's first")
  check(Relief.edgeFillAt(edges, 8, 6, 5, -1, 2) == nil, "...another map's: none")

  -- the emitter: a 3x3 map in a window two rows deep north, one round the rest
  local function img(name) return { name = name, getDimensions = function() return 256, 256 end } end
  local under, over = img("under"), img("over")
  local function q(x, y) return { getViewport = function() return x, y, 16, 16 end } end
  local tiles = function()
    return { image = under, overImage = over, slot = function(mid) return mid end,
             quad = function() return q(0, 0) end, overQuad = function() return q(16, 0) end }
  end
  local function setup(make)
    local grid = Cells.build(fakeEnv({ "...", "...", "..." }), -1, -2, 5, 6)
    for j = 0, grid.h - 1 do
      for i = 0, grid.w - 1 do
        local c = grid.rows[j][i]
        if c.coll == nil then
          c.border = make(c)
          c.lifted, c.dy, c.up = true, c.border.level, nil
        end
      end
    end
    return Render.vertices(grid, tiles, 0, 0).lower[under] or {}
  end
  local function land(level, shift, extra)
    local b = { mid = 7, water = false, level = level, shift = shift, base = 0, drawn = 0, courses = 2,
                steps = true, mids = { [0] = 7, [1] = 7 } }
    for k, v in pairs(extra or {}) do b[k] = v end
    return b
  end
  -- the quads (6 vertices) whose every vertex passes `p`
  local function count(l, p)
    local n = 0
    for k = 1, #l, 6 do
      local all = true
      for v = k, k + 5 do if not p(l[v]) then all = false end end
      if all then n = n + 1 end
    end
    return n
  end
  local S = Render.SHADE
  local l1 = setup(function() return land(0, 0) end)
  check(count(l1, function(v) return near(v[2], 2) and v[1] >= 1 and v[1] <= 2 and v[3] >= -1 and v[3] <= 0 end) == 1,
    "border: a cell stands two courses at its level, its top two up")
  check(count(l1, function(v) return near(v[6], S.south) and near(v[3], 0) and v[1] >= 1 and v[1] <= 2 end) == 2,
    "...its south face, a course at a time, where it meets the map")
  check(count(l1, function(v) return near(v[6], S.south) and near(v[3], -1) end) == 0,
    "...none against the belt behind it")
  -- a belt laid as the drawing: three courses, three rows south, no faces
  local l2 = setup(function() return land(0, 0, { drawn = 3, courses = 3, steps = false }) end)
  check(count(l2, function(v) return near(v[2], 3) and v[1] >= 1 and v[1] <= 2 and v[3] >= 2 and v[3] <= 3 end) == 1,
    "a belt laid as drawn: its top its courses up, as many rows south")
  check(count(l2, function(v) return v[6] < 0.99 end) == 0, "...and no faces: the map's own close the steps")
  -- water at a fill's top, its shift the edge cell's
  local l3 = setup(function(c)
    return { mid = 9, water = true, level = 0.5, shift = 0, base = 0, drawn = 0, courses = 2, mids = { [0] = 9 } }
  end)
  check(count(l3, function(v) return near(v[2], 0.5) and v[1] >= 1 and v[1] <= 2 and v[3] >= -1 and v[3] <= 0 end) == 1,
    "a belt of water lies flat at its level, its shift rows south")
  check(count(l3, function(v) return v[6] < 0.99 and v[2] >= 0.5 end) == 0, "...and shows no faces")
  -- steps, the north wall, the skirt: (1, -1) a level up, its west and north neighbours at 0
  local l4 = setup(function(c)
    if c.cx == 1 and c.cy == -1 then return land(1, 1) end
    return land(0, 0)
  end)
  check(count(l4, function(v) return near(v[6], S.west) and near(v[1], 1) and v[2] >= 0 and v[2] <= 1
    and v[3] >= 0 and v[3] <= 1 end) == 1, "border steps: a face down to the lower cell west of it")
  check(count(l4, function(v) return near(v[6], S.north) and near(v[3], 0) and v[2] >= 2 and v[2] <= 3 end) == 1,
    "...a north wall from the row behind's courses up to its own, a band a level")
  check(count(l4, function(v) return near(v[6], 1) and near(v[2], 2) and v[1] >= 1 and v[1] <= 2
    and v[3] >= -1 and v[3] <= 0 end) == 1, "...that row's top run on to it")
  check(count(l4, function(v) return near(v[6], S.south) and v[1] >= 1 and v[1] <= 2 and near(v[3], 0)
    and v[2] >= 0 and v[2] <= 1 end) == 4,
    "skirt: the map's edge cell closes the step up to the belt over it, point by point of its lattice")
  check(count(l1, function(v) return near(v[6], S.south) and near(v[3], 0) and v[2] <= 1.0001 and v[1] >= 1
    and v[1] <= 2 end) == 1, "...none where the belt stands at the edge's level (only the belt's own course)")
end

-- ------------------------------------------------------- seams between maps
do
  local function img(name) return { name = name, getDimensions = function() return 256, 256 end } end
  local under = img("under")
  local function q(x, y) return { getViewport = function() return x, y, 16, 16 end } end
  local tiles = function()
    return { image = under, overImage = img("over"), slot = function(mid) return mid end,
             quad = function() return q(0, 0) end, overQuad = function() return q(16, 0) end }
  end
  -- two maps a column wide, the south one a level lower
  local grid = Cells.build(fakeEnv({ ".", "." }), 0, 0, 1, 2)
  local a, b = grid.at(0, 0), grid.at(0, 1)
  a.rmap, a.mapLift, a.dy = { L = {} }, 0, 0
  b.rmap, b.mapLift, b.dy = { L = {} }, -1, -1
  local l = Render.vertices(grid, tiles, 0, 0).lower[under] or {}
  local walls, others = 0, 0
  for k = 1, #l, 6 do
    if near(l[k][6], Render.SHADE.south) then
      local ok = true
      for v = k, k + 5 do
        if not (near(l[v][3], 1) and l[v][2] >= -1 - 1e-9 and l[v][2] <= 1e-9) then ok = false end
      end
      if ok then walls = walls + 1 end
    elseif l[k][6] < 0.99 then
      others = others + 1
    end
  end
  check(walls == 4, "seam: the higher map's edge cell hangs its drawing down to the lower map, point by point")
  check(others == 0, "...and the lower one stands nothing up to it")
end

-- the ground under a placement (Buildings.groundPlan): a model 2 x 1 cells, a 16-pixel box over its
-- west cell, nothing over its east one (its drawing clear there), on a 6 x 5 map at (2, 2)
do
  local Buildings = dofile("src/scene/buildings.lua")
  local function model(spec)
    local px = {}
    for y = 0, 15 do
      for x = 0, 31 do px[(y * 32 + x) * 4 + 4] = x < 16 and 1 or 0 end
    end
    local function v(x, y, z) return { x, y, z, x, 15 } end
    return { spec = spec, ref = { w = 2, h = 1, template = { 10, 11 } }, art = { w = 32, h = 16, px = px },
             tris = { { v(0, 16, 0), v(16, 16, 0), v(16, 16, 16) }, { v(0, 16, 0), v(16, 16, 16), v(0, 16, 16) } } }
  end
  -- the map: grass (1) round it, a path (5) along its north, the sea (7) south; it paints 13 and 12
  -- in the model's cells where the template has 10 and 11
  local blocks = {}
  for y = 0, 4 do
    for x = 0, 5 do blocks[y * 6 + x] = y == 1 and 5 or y >= 3 and 7 or 1 end
  end
  blocks[2 * 6 + 2], blocks[2 * 6 + 3] = 13, 12
  local function ctx(extra)
    local m = { id = "LAYOUT_TEST", w = 6, h = 5, px = 2, py = 2, odd = true,
                block = function(x, y) return blocks[y * 6 + x] end,
                painted = { [1] = true, [5] = true, [7] = true, [12] = true, [13] = true },
                seamless = { [1] = true, [5] = true, [7] = true },
                water = function(g) return g == 7 end,
                rgb = function(g) local t = {}; for k = 0, 255 do t[k] = g end; return t end }
    for k, val in pairs(extra or {}) do m[k] = val end
    return m
  end
  local md0 = model({ ground = { 5 } })
  check(Buildings.cellTop(md0, 0, 0) == 1 and Buildings.cellTop(md0, 1, 0) == 0,
    "a model's height over a cell, as Emerald 3DS keeps it: its box's 16 pixels, nothing beside it")
  local plan = Buildings.groundPlan(model({ ground = { 5 } }), ctx())
  check(plan.patched[1] and not plan.patched[0],
    "the map's paint is laid in a cell it paints otherwise only where nothing of the model stands")
  -- (the ring: the path's 4 cells north, the grass's 2 west and east, the sea's 4 south)
  check(plan.ground == 5, "the ground is the open land round it the most of, not the sea: " .. tostring(plan.ground))
  plan = Buildings.groundPlan(model({ ground = { 5 }, patch_own = true }), ctx())
  check(plan.patched[0] and plan.patched[1], "patch_own lays the map's paint in every cell of it")
  plan = Buildings.groundPlan(model({ ground = { 1 }, ground_fixed = true }), ctx())
  check(plan.ground == 1, "ground_fixed lays its first ground where the map paints it")
  plan = Buildings.groundPlan(model({ ground = { 9 }, ground_fixed = true }), ctx())
  check(plan.ground == 5, "...and not where the map paints none of it")
  plan = Buildings.groundPlan(model({ ground = { 5 }, cell_ground = { { 1, 0, 5 } } }), ctx())
  check(plan.chosen[1] == 5 and not plan.patched[1], "cell_ground lays a metatile of its choosing whole")
  -- relief_bare: the east cell stands nothing; the reference's upper layer draws in its first quarter
  local refP = { entries = function() return {} end, subtiles = function(m, layer)
    local s = {}
    for q = 0, 3 do
      local blk = {}
      for t = 0, 63 do blk[t], blk[64 + t] = 0, (q == 0 and m == 11 and t == 9) and 3 or 0 end
      s[q] = blk
    end
    return s
  end }
  plan = Buildings.groundPlan(model({ ground = { 5 }, relief_bare = true }), ctx({ refP = refP }))
  check(plan.bare[1] == 1 and plan.bare[0] == nil and not plan.patched[1],
    "relief_bare: the cell it stands nothing over is bare (its quarters to leave out), no patch's")
end

-- where buildings stand (Buildings.find, find_placements): a 1 x 1 model drawn by metatile 600 of
-- pair A; 700 draws it alike (alike says so). Every match stands, overlapping or not, model by
-- model, top to bottom and left to right.
do
  local Buildings = dofile("src/scene/buildings.lua")
  local function grid(cells)        -- cells: rows of { mid, pair }
    local rows = {}
    for j, row in ipairs(cells) do
      rows[j - 1] = {}
      for i, c in ipairs(row) do rows[j - 1][i - 1] = { cx = i - 1, cy = j - 1, mid = c[1], pair = c[2] } end
    end
    local g = { w = #cells[1], h = #cells, rows = rows }
    function g.at(x, y) return rows[y] and rows[y][x] end
    return g
  end
  local function md(name, extra)
    local spec = { name = name }
    for k, v in pairs(extra or {}) do spec[k] = v end
    return { spec = spec, ref = { w = 1, h = 1, template = { 600 }, pair = "general__a" }, core = { { 0, 0 } },
             primaryOnly = false }
  end
  local alike = function(_, cell) return cell.mid == 700 end
  local A, B = "general__a", "general__b"
  local a1, a2 = md("one"), md("two")
  local found = Buildings.find(grid({ { { 600, A }, { 700, A } } }), { a1, a2 }, alike, function(x, y) return x, y, "L" end)
  check(#found == 4 and found[1].model == a1 and found[1].cx == 0 and found[2].model == a1 and found[2].cx == 1
    and found[3].model == a2, "two models over one cell both stand, model by model (no overlap rule)")
  found = Buildings.find(grid({ { { 700, A } } }), { md("one", { layout = "L", rect = { 0, 0, 1, 1 } }), md("two") },
    alike, function(x, y) return x, y, "L" end)
  check(#found == 1 and found[1].model.spec.name == "one",
    "a look-alike anchor stands, but not at another spec's own copy (_canonical_at)")
  found = Buildings.find(grid({ { { 700, B } } }), { md("tent", { anywhere = true }), md("house") }, alike)
  check(#found == 1 and found[1].model.spec.name == "tent", "`anywhere`: in another secondary tileset's tiles")
  found = Buildings.find(grid({ { { 700, A } } }), { md("bush", { owned = { ["0,0"] = true } }) }, alike)
  check(#found == 0, "a spec with owned cells never stands as a look-alike")
end

-- the layouts a script swaps in (World.swappedIn, relief_input's alternateBlocks)
do
  local World = dofile("src/scene/world.lua")({ Roles = {}, json = function() end })
  local function layout(mids)
    local bytes = {}
    for i, m in ipairs(mids) do bytes[i] = string.char(m % 256, math.floor(m / 256)) end
    return { w = 2, h = 2, grid = table.concat(bytes) }
  end
  local base, alt = layout({ 1, 2, 3, 4 }), layout({ 1, 9, 3, 8 })
  local function live(mids) return function(x, y) return mids[y * 2 + x + 1] end end
  check(World.swappedIn(base, { alt }, live({ 1, 9, 3, 8 })) == alt, "a map drawing an alternate's cells is drawn with it")
  check(World.swappedIn(base, { alt }, live({ 5, 9, 7, 8 })) == alt,
    "...whatever else the game has written over the cells it shares with the base")
  check(World.swappedIn(base, { alt }, live({ 1, 9, 3, 4 })) == nil, "...but not when one of its own cells is missing")
  check(World.swappedIn(base, { alt }, live({ 1, 2, 3, 4 })) == nil, "a map drawing its own layout is its own")
  local Input = dofile("src/scene/relief_input.lua")
  local function baked(cells) return { w = 2, h = 1, at = function(x) return cells[x + 1][1], cells[x + 1][2], 0 end } end
  local blocks = Input.alternateBlocks({ w = 2, h = 1, blocks = { [0] = 5 + 1024, [1] = 6 } },
    baked({ { 5, 1 }, { 7, 4 } }), baked({ { 5, 1 }, { 6, 0 } }), function(c) return c == 4 end)
  check(blocks[0] == 5 + 1024 and blocks[1] == 7 + 1024,
    "an alternate's cell keeps the base's collision bits where it is the base's, else its code says")
end

-- the light (src/scene/light.lua, Emerald 3DS's BaseLightFor / FogLight / SetGrade, voxel_grade.c)
do
  local Haze = dofile("src/scene/light.lua")
  local W = Haze.WEATHER
  local clear = Haze.light({})
  check(clear.haze == 0.14 and clear.start == 1.05 and clear.ramp == 0.60, "no weather: their clear-day haze")
  check(near(clear.rgb[1], 210 / 255) and near(clear.rgb[3], 250 / 255), "...fading to their pale sky colour")
  check(Haze.light({ indoor = true }).haze == 0, "indoors no haze")
  check(Haze.light({ weather = W.SUNNY }).haze == 0.12, "sun: a lighter haze")
  local r = Haze.range(clear, 10)
  check(near(r[1], 10.5) and near(r[2], 16.5) and r[3] == 0.14,
    "the haze starts 1.05 eye distances off and is full 0.6 further")
  local ash = { currWeather = W.VOLCANIC_ASH, ashSpritesCreated = true, currBlendEVA = 16 }
  local a = Haze.light({ weather = W.VOLCANIC_ASH, state = ash })
  check(a.haze == 0.50 and near(a.rgb[1], 0.66) and near(a.start, 0.75) and near(a.ramp, 0.90), "ash come in: their ash haze")
  ash.currBlendEVA = 8
  check(near(Haze.light({ weather = W.VOLCANIC_ASH, state = ash }).haze, 0.32), "...halfway in, halfway mixed")
  ash.ashSpritesCreated = false
  check(Haze.light({ weather = W.VOLCANIC_ASH, state = ash }).haze == 0.14, "...before its sprites, the clear haze")
  local rain = { currWeather = W.RAIN, curRainSpriteIndex = 12 }
  check(near(Haze.light({ weather = W.RAIN, state = rain }).haze, 0.39), "rain: 0.30 and 0.18 of its drops")
  local fog = { currWeather = W.FOG_HORIZONTAL, fogHSpritesCreated = true, currBlendEVA = 12 }
  check(near(Haze.light({ weather = W.FOG_HORIZONTAL, state = fog }).rgb[1], 0.80), "fog: a pale veil")
  check(near(Haze.light({ weather = W.FOG_HORIZONTAL, state = fog, cave = true }).rgb[1], 0.10), "...blue-black underground")
  local r5, g5, b5 = Haze.saturate5(20, 10, 5)
  check(r5 == 22 and g5 == 9 and b5 == 3, "the texture grade pushes each 5-bit channel 1.3x from the luma")
  check(select(1, Haze.saturate5(16, 16, 16)) == 16, "...and leaves a grey alone")
  check(select(2, Haze.saturate5(31, 0, 0)) == 0 and Haze.saturate5(31, 0, 0) == 31, "...clamped to the 5 bits")
  local sun = Haze.light({ weather = W.SUNNY })
  check(near(sun.sun[1], 1.04) and near(sun.shade[3], 1.05) and near(sun.rays, 0.14), "sun: warm sun tint, the clear shade tint")
  local inside = Haze.light({ indoor = true })
  check(inside.sun[1] == 1 and inside.shade[3] == 1 and inside.bloom == 0, "indoors the grade is the identity")
end

-- the sun (src/scene/lighting.lua, Emerald 3DS's voxel_lighting.c)
do
  local Lighting = dofile("src/scene/lighting.lua")
  -- flat ground, one box two tiles tall at (5, 5)
  local L = Lighting.new({
    cell = function(x, z) if x == 5 and z == 5 then return { top = 2 } end return {} end,
    surfaceAt = function() return 0 end, signOccludes = function() return false end, ceiling = 2.01 })
  check(near(L.face(0, 1, 0), 1), "level ground faces the sun fully")
  check(near(L.face(0, 0, 1), 0.70), "a south wall is turned away: the ambient")
  check(near(L.face(-1, 0, 0), 0.70 + 0.30 * 0.85), "a west wall: 0.85 of the sun")
  check(L.lit(6.5, 0, 6.5) == false, "a point south-east of a box is in its shadow")
  check(L.lit(4.5, 0, 6.5) == true and L.lit(6.5, 0, 4.5) == true, "...not one west or north of it")
  check(L.lit(9.5, 0, 9.5) == true, "...nor one past its reach")
  check(near(L.sample(6.5, 0, 6.5), 0.70), "a shadowed point gets the ambient")
  check(near(L.sample(5.5, 0, 6.2), 0.70 * (1 - 0.035)), "...and a little less at the box's foot")
  local tris = {}
  L.face4(function(a, b, c) tris[#tris + 1] = { a, b, c } end, { off = { 0, 0, 0 }, refine = true },
    { 6, 0, 5, 0, 0, 1, 1 }, { 7, 0, 5, 1, 0, 1, 1 }, { 7, 0, 6, 1, 1, 1, 1 }, { 6, 0, 6, 0, 1, 1, 1 })
  check(#tris == 8, "level ground a shadow's edge crosses is cut in four")
  local m = L.modelShade({ 0, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, 0.80)
  check(near(m, 0.70 + 0.30 * 0.85), "a model's west-shaded face is lit as a west face")
  local t = Lighting.buildSurface({ w = 1, h = 1, base = 0, heights = function()
    local g = {}
    for k = 0, 24 do g[k] = 16 end
    return g
  end }, 5)
  check(near(t.top, 1) and near(Lighting.surfaceAt(t, 0.5, 1.5, 5, 0), 1), "a level's relief stands a tile high a row south")
end

-- the light in the air (src/scene/sunfx.lua)
do
  local F = dofile("src/scene/sunfx.lua")
  check(near(F.rayStrength(0, 1), 1) and F.rayStrength(1, 0) == 0, "the rays: full in the top left corner, gone in the far one")
  check(F.impact(0.5, 0.78) == 0 and F.impact(1, 0.78) == 0, "no landing burst in flight or once landed")
  check(near(F.impact(0.78 + 0.22 * 0.1, 0.78), math.exp(-0.5) * 0.9, 1e-4), "...and its decay as it lands")
end

-- the weather in the scene (src/scene/weather.lua)
do
  local W = dofile("src/scene/weather.lua")
  local L = dofile("src/scene/light.lua")
  local F = dofile("src/scene/sunfx.lua")
  check(near(W.offset(0, 5, 2, 24), 1 - 2 / 24) and near(W.offset(4.8, 5, 0, 24), 0), "a group's offset: the drift less the box's corner, wrapped")
  local streaks, flakes = W.particles(F.moteRandom, false), W.particles(F.moteRandom, true)
  check(#streaks == W.STREAKS * 6 and #flakes == W.FLAKES * 12, "768 streaks of two triangles, 512 flakes of four")
  local s = streaks[1]
  check(s[4] >= 0.55 and s[4] <= 1 and streaks[3][4] == 0 and streaks[3][6] >= 38 / 64, "a streak bright at its head, gone at its tail")
  check(s[1] >= 0 and s[1] < 1 and s[5] < 0 and streaks[2][5] > 0, "...at a place in its box, across both ways")
  local sheet = W.sheet(12)
  check(#sheet == 8 * 8 * 6, "a bank's sheet: 8 x 8 cells")
  local rim, mid = 1, 0
  for _, v in ipairs(sheet) do
    if math.abs(v[1]) == 32 and math.abs(v[3]) == 32 then rim = math.min(rim, v[9]) end
    if v[1] == 0 and v[3] == 0 then mid = v[9] end
  end
  check(rim == 0 and near(mid, 1), "...whole in its middle, gone at its rim")
  local lo, hi = 255, 0
  W.makeFog(L.dappleNoise, function(_, _, v) lo, hi = math.min(lo, v), math.max(hi, v) end)
  check(lo == 0 and hi > 200, "the fog's wisps: clear gaps between the banks")
  local across, along = W.vectors(W.KINDS.rain.groups[1], { 0, -0.5, -0.866 }, { 1, 0, 0 }, { 0, 0.866, -0.5 })
  local v = W.KINDS.rain.groups[1].velocity
  local dot = across[1] * v[1] + across[2] * v[2] + across[3] * v[3]
  check(math.abs(dot) < 1e-6 and along[2] > 0, "a streak lies along its fall, across it as the camera sees it")
  local fa = W.vectors(W.KINDS.ash.groups[1], { 0, -0.5, -0.866 }, { 1, 0, 0 }, { 0, 0.866, -0.5 })
  check(near(fa[1], 0.12) and fa[2] == 0, "a flake turned to the camera")
end

-- the shot: the diorama's blur and the entrance (src/scene/screenfx.lua)
do
  local S = dofile("src/scene/screenfx.lua")
  local a = S.intro(0, 0, 0.78)
  check(a.speed == 0 and a.flight == 0 and a.bars == 0 and a.impact == 0, "nothing before the glide")
  local m = S.intro(0.39, 40, 0.78)
  check(near(m.speed, 1) and near(m.flight, 1) and near(m.bars, 1), "mid-flight: full speed, at the top of the arc, the bars closed")
  local l = S.intro(0.78 + 0.22 * 0.1, 80, 0.78)
  check(l.speed == 0 and near(l.impact, math.exp(-0.5) * 0.9, 1e-4) and near(l.bars, 1), "landing: the flash, the bars still closed")
  check(S.intro(1, 120, 0.78).bars == 0, "landed: the bars gone")
  local lines = S.streaks(m, 400, 192)
  local clear = #lines == 12
  for _, s in ipairs(lines) do
    if math.abs(s[2] - 192 * 0.55) < 24 then clear = false end
  end
  check(clear, "twelve speed lines, none across the battlers' band")
  -- (each pass one mesh written once and drawn once: a mesh rewritten between draws stalls a
  -- phone's GPU)
  local meshes, draws, writes = 0, 0, 0
  local function mesh(n)
    meshes = meshes + 1
    return { n = n, setVertices = function(self, v) writes = writes + 1; self.verts = #v end,
             setVertexMap = function(self, map) self.map = map end,
             setDrawRange = function(self, a, b) self.range = { a, b } end,
             setTexture = function(self, tex) self.tex = tex end }
  end
  local last
  local G = { newMesh = function(n) return mesh(n) end, draw = function(m) draws = draws + 1; last = m end,
              setCanvas = function() end, setDepthMode = function() end, setShader = function() end,
              setBlendMode = function() end, setColor = function() end, rectangle = function() end }
  S.atmosphere(G, {}, 960, 540, m, 450, 450)
  check(draws == 1 and writes == 1 and last.verts == 16 * 4 and last.range[2] == 96 and last.tex == nil
    and last.map[4] == 1 and last.map[6] == 4 and last.map[7] == 5,
    "mid-flight: the speed lines and the vignette, one mesh written once, one draw (" .. draws .. " draws, "
    .. tostring(last and last.verts) .. " vertices)")
  local copy = { getWidth = function() return 427 end, getHeight = function() return 240 end }
  S.diorama(G, {}, copy, 960, 540, 1)
  check(draws == 2 and writes == 2 and last.verts == 4 * 4 and last.range[2] == 24 and last.tex == copy,
    "the diorama's four taps: one draw of the copy")
  S.bars(G, 0, 0, 960, 540, 1)
  check(draws == 3 and writes == 3 and last.verts == 4 * 4, "the cinema bars: one draw")
  S.atmosphere(G, {}, 960, 540, m, 450, 450)
  check(meshes == 3 and draws == 4, "... each pass's mesh kept from frame to frame")
end

-- the engine's cache, by its own constants (src/scene/cache.lua): no root without the engine's
-- module, the root it names when it is there, and the reads under it
do
  local Cache = dofile("src/scene/cache.lua")
  local savedP, savedD = package.loaded["src.core.game3.cache_paths"], package.loaded["src.core.game3.dataset"]
  package.loaded["src.core.game3.cache_paths"], package.loaded["src.core.game3.dataset"] = nil, nil
  check(Cache.root() == nil and Cache.read("map_tree/census.json") == nil, "no engine module: no cache root, no reads")
  local asked = {}
  package.loaded["src.core.game3.cache_paths"] = { CACHE_ROOT = "R", NATIVE_ROOT = "R/nat" }
  package.loaded["src.core.game3.dataset"] = { cache = function()
    return { read = function(_, p) asked[#asked + 1] = p; return "bytes:" .. p end }
  end }
  check(Cache.root() == "R" and Cache.native() == "R/nat", "the root and the native tree are the engine's")
  check(Cache.read("map_tree/census.json") == "bytes:R/map_tree/census.json", "a read is under the root")
  check(Cache.readNative("layouts/x.mid") == "bytes:R/nat/layouts/x.mid", "a native read is under the native tree")
  package.loaded["src.core.game3.cache_paths"] = { CACHE_ROOT = "S" }
  check(Cache.native() == "S/native", "...which is the root's native/ when the engine names none")
  package.loaded["src.core.game3.cache_paths"], package.loaded["src.core.game3.dataset"] = savedP, savedD
end

-- Emerald's maps' prints (src/scene/prints.lua): Ruby and Sapphire hold Emerald's models, rooms and
-- hand marks where they draw the same
do
  local Prints = dofile("src/scene/prints.lua")
  check(Prints.fnv("") == 2166136261 and Prints.fnv("a") == 0xe40c292c, "FNV-1a, 32 bits")
  -- a 10x9 layout of metatile 1, one cell (9, 8) changed: its 8x8 block (1, 1) differs, no other
  local function at(changed) return function(x, y) return (changed and x == 9 and y == 8) and 2 or 1 end end
  local em, ru = Prints.chunks(10, 9, at(false)), Prints.chunks(10, 9, at(true))
  check(em:match("^10x9:") and #em == #"10x9:" + 4 * 8, "a layout's print: its size and one print per 8x8 block")
  check(em:sub(1, 5 + 24) == ru:sub(1, 5 + 24) and em:sub(-8) ~= ru:sub(-8), "a changed cell changes its own block's print only")
  local C = Prints.checker({ layouts = { LAYOUT_A = em, LAYOUT_B = "4x4:00000000" },
                             rects = { [Prints.rectKey("LAYOUT_A", { 1, 1, 2, 1 })] = Prints.ids({ 1, 1 }, 2) } })
  local r = C.layout("LAYOUT_A", 10, 9, at(true))
  check(r.size and not r.same and r.ok(0, 0) and r.ok(9, 0) and not r.ok(8, 8) and r.ok(7, 8),
    "a layout the same size: each cell holds where its block is Emerald's")
  check(C.layout("LAYOUT_A2", 10, 9, at(false)).same == false and C.layout("LAYOUT_B", 5, 4, at(false)).size == false,
    "a layout Emerald lacks, or draws another size, holds nowhere")
  check(C.layout("LAYOUT_C", 10, 9, at(false)) ~= nil and C.layout("LAYOUT_A", 10, 9, at(false)) == r,
    "a layout's record is kept by name")
  check(C.rect("LAYOUT_A", { 1, 1, 2, 1 }, { 1, 1 }) and not C.rect("LAYOUT_A", { 1, 1, 2, 1 }, { 1, 3 })
    and not C.rect("LAYOUT_A", { 0, 0, 2, 1 }, { 1, 1 }), "a reference rectangle holds where it draws Emerald's metatiles")
  local all = Prints.checker(nil)
  check(all.rect("X", { 0, 0, 1, 1 }, { 9 }) and all.layout("X", 3, 3, at(false)).same, "another game's checker holds everything")
  all.record(true)
  all.rect("LAYOUT_A", { 1, 1, 2, 1 }, { 1, 1 })
  check(all.recorded[Prints.rectKey("LAYOUT_A", { 1, 1, 2, 1 })] == Prints.ids({ 1, 1 }, 2), "...and records the rectangles asked of it")
  -- Emerald's hand marks kept where Ruby draws Emerald's (src/scene/relief_post.lua)
  local Post = dofile("src/scene/relief_post.lua")
  -- (LAYOUT_A redrawn in one block of four keeps its marks; drawn redrawn in three of four, it
  -- keeps them only in its one block drawn as Emerald's)
  local mostly = C.layout("LAYOUT_A_MOSTLY", 10, 9, function(x, y) return (x >= 8 or y >= 8) and 2 or 1 end)
  check(math.abs(r.share - 0.75) < 1e-9, "a layout's share of blocks drawn as Emerald's")
  local function run(rec)
    local f, o = Post.json('{"layouts":{"LAYOUT_A":{"base":16,"terraces":{"0,0":{"level":1},"9,8":{"level":2}},' ..
      '"behind":{"8,8":1}},"LAYOUT_B":{"terraces":{"0,0":{"level":1}}},"LAYOUT_GONE":{"base":16}}}')
    local recs = { LAYOUT_A = rec, LAYOUT_B = C.layout("LAYOUT_B", 5, 4, at(false)) }
    return Post.trustedFixes(f, o, function(name) return recs[name] end), f, o
  end
  local dropped, f1, o1 = run(r)
  local A = f1.layouts.LAYOUT_A
  check(dropped == 2 and A and A.base == 16 and A.terraces["0,0"] and A.terraces["9,8"] and A.behind["8,8"],
    "a layout redrawn in a few places keeps its marks, and its own numbers")
  check(f1.layouts.LAYOUT_B == nil and f1.layouts.LAYOUT_GONE == nil and #o1[f1.layouts] == 1,
    "a layout drawn another size or not there loses its marks; the orders follow")
  mostly.share = 0.25
  local dropped2, f2, o2 = run({ size = true, same = false, share = 0.25, ok = function(x, y) return x < 8 and y < 8 end })
  local A2 = f2.layouts.LAYOUT_A
  check(dropped2 == 4 and A2.base == 16 and A2.terraces["0,0"] and A2.terraces["9,8"] == nil and next(A2.behind) == nil
    and #o2[A2.terraces] == 1, "one mostly redrawn keeps its marks only where its block is Emerald's")
  -- (the open-air list: only the game's own layouts - Ruby has no Navel Rock, and applyFixes
  -- stops at a name it doesn't know, the whole relief with it)
  local f3, o3 = Post.json('{"open_air":["LAYOUT_A","LAYOUT_GONE"],"layouts":{}}')
  local dropped3 = Post.trustedFixes(f3, o3, function(name) return name == "LAYOUT_A" and r or nil end)
  check(dropped3 == 1 and #f3.open_air == 1 and f3.open_air[1] == "LAYOUT_A",
    "the open-air list keeps only the layouts the game has")
end

-- the game's tileset family (src/scene/family.lua): Emerald's cuts and FireRed's
do
  local Family = dofile("src/scene/family.lua")
  local R, K = Family.of("emerald"), Family.of("firered")
  check(R == Family.RSE and Family.of("nope") == R, "Emerald and anything unknown are RSE")
  local Ru, Sa = Family.of("ruby"), Family.of("sapphire")
  check(Ru.primaryMetatiles == 512 and Ru.attrBytes == 2 and Sa.behaviour == R.behaviour and not Family.kanto("ruby"),
    "Ruby and Sapphire cut their tilesets as Emerald does")
  check(Family.prefixOf(Ru, "RU_ROUTE101") == "RU_" and Family.prefixOf(Sa, "SA_ROUTE101") == "SA_"
    and Family.prefixOf(Ru, "EM_ROUTE101") == nil and Family.normal(Ru, "RU_LITTLEROOT_TOWN") == "LITTLEROOTTOWN",
    "Ruby's and Sapphire's maps are named RU_ / SA_")
  check(K == Family.FRLG and Family.of("leafgreen") == K and Family.kanto("firered") and not Family.kanto("emerald"),
    "FireRed and LeafGreen are FRLG")
  check(R.primaryMetatiles == 512 and K.primaryMetatiles == 640 and R.primaryPals == 6 and K.primaryPals == 7,
    "the primaries end at 512 / 640 metatiles and 6 / 7 palettes")
  local a, b = R.split(511)
  local c, d = K.split(600)
  local e, f = K.split(641)
  check(a == 0 and b == 511 and c == 0 and d == 600 and e == 1 and f == 1, "a metatile splits by its family's cut")
  -- an Emerald attribute: behaviour 0x21 (sand), layer 1; a FireRed one: behaviour 0x1B9, layer 2
  local em = string.char(0x00, 0x00, 0x21, 0x10)
  check(R.attribute(em, 1) == 0x1021 and R.behaviour(R.attribute(em, 1)) == 0x21 and R.layer(0x1021) == 1,
    "Emerald's attribute is a u16: behaviour its low byte, layer its top nibble")
  check(R.attribute(em, 2) == 0, "...and 0 past the table")
  local fr = string.char(0, 0, 0, 0, 0xB9, 0x01, 0x00, 0x40)
  local av = K.attribute(fr, 1)
  check(av == 0x400001B9 and K.behaviour(av) == 0x1B9 and K.layer(av) == 2,
    "FireRed's attribute is a u32: behaviour bits 0-8, layer bits 29-30")
  local p, s = R.pairNames("general__petalburg")
  check(p == "general" and s == "petalburg", "Emerald's pair names as they always were")
  local p2, s2 = K.pairNames("general__rom_082d4b0c")
  check(p2 == "fr:general" and s2 == "fr:rom_082d4b0c", "FireRed's are its own: Hoenn's General is never them")
  check(Family.prefixOf(K, "SEVII_ONE_ISLAND") == "SEVII_" and Family.prefixOf(K, "EM_X") == nil
    and Family.prefixOf(R, "EM_ROUTE101") == "EM_", "each family's map prefixes")
  check(Family.normal(K, "FR_ROUTE_2_VIRIDIAN_FOREST_NORTH_ENTRANCE") == Family.normal(K, "Route2_ViridianForest_NorthEntrance"),
    "a baked layout's name and pret's match as the engine matches them")
  -- relief_art's pair reads FireRed's cuts: a metatile past 512 is still the primary's
  local Art = dofile("src/scene/relief_art.lua")
  local function ts(name, family)
    local meta = {}
    for _ = 1, 700 do meta[#meta + 1] = string.rep("\0", 16) end
    local attrs = {}
    for i = 0, 699 do attrs[#attrs + 1] = family.attrBytes == 4 and string.char(i % 256, 0, 0, 0) or string.char(i % 256, 0) end
    return { name = name, tiles = "", palettes = {}, metatiles = table.concat(meta), attributes = table.concat(attrs),
             family = family }
  end
  local Pk = Art.pair(ts("p", K), ts("s", K))
  check(Pk.NUM_PRIMARY == 640 and Pk.behaviour(600) == 600 % 256 and Pk.behaviour(650) == 10,
    "a FireRed pair reads metatile 600 off its primary, 650 off its secondary")
  local Pr = Art.pair(ts("p", R), ts("s", R))
  check(Pr.NUM_PRIMARY == 512 and Pr.behaviour(600) == 88, "an Emerald pair cuts at 512")
end

-- ------------------------------------------------------------------ the workshop's tuning
do
  local Tune = dofile("src/scene/tune.lua")
  local g = Tune.group("firered", "trees")
  check(g.lean == 50 and g.height == 1 and g.sink == 0.10 and g.foot == nil,
    "with no tune file a game's settings are the models' own")
  Tune.set("firered", "trees", "lean", 65.123456)
  check(Tune.group("leafgreen", "trees").lean == 65.1235, "a setting is kept to four places, and LeafGreen shares FireRed's")
  Tune.set("firered", "trees", "lean", 200)
  check(Tune.group("firered", "trees").lean == 90, "...and held to its range")
  Tune.setMark("firered", "FR_ROUTE_2", 6, 0, "trees", "lean", 25)
  Tune.setMark("firered", "FR_ROUTE_2", 6, 0, "trees", "hide", true)
  local m = Tune.markAt("firered", "FR_ROUTE_2", 6, 0)
  check(m and m.trees.lean == 25 and m.hide == true and Tune.hasMarks("firered"), "a cell's mark: a setting and hide")
  local src = Tune.source("firered")
  local T2 = dofile("src/scene/tune.lua")
  T2.put("firered", assert(load(src))())
  local m2 = T2.markAt("firered", "FR_ROUTE_2", 6, 0)
  check(T2.group("firered", "trees").lean == 90 and m2 and m2.trees.lean == 25 and m2.hide == true,
    "the saved file reads back as it was")
  Tune.setMark("firered", "FR_ROUTE_2", 6, 0, "trees", "lean", nil)
  Tune.setMark("firered", "FR_ROUTE_2", 6, 0, "trees", "hide", nil)
  check(Tune.markAt("firered", "FR_ROUTE_2", 6, 0) == nil and not Tune.hasMarks("firered"), "a mark cleared is gone")
  check(not Tune.hasMarks("emerald") and Tune.group("emerald", "trees").lean == 50, "...and Emerald's are its own")
  -- the props' settings: each spec's group by its shape, each as read (1, 0) until set
  local Props = dofile("src/scene/props.lua")
  Tune.useProps(Props.SPECS)
  local pl = Tune.group("firered", Tune.propGroup("fr_log"))
  local pm = Tune.group("firered", Tune.propGroup("fr_sea_rock"))
  check(pl.radius == 1 and pl.height == 1 and pl.squash == 1 and pl.stand == 0 and pm.rise == 1
    and Tune.DEFS[Tune.propGroup("frontier_flag_east")] == nil, "a prop's settings: by its shape, as read until set (a flag has none)")
  Tune.set("firered", Tune.propGroup("fr_log"), "radius", 1.25)
  local T3 = dofile("src/scene/tune.lua")
  T3.useProps(Props.SPECS)
  T3.put("firered", assert(load(Tune.source("firered")))())
  check(T3.group("firered", "prop_fr_log").radius == 1.25, "...and saved with the game's")
end

-- ------------------------------------------------------------------ Kanto's trees
do
  local Trees = dofile("src/scene/trees.lua")
  local FR = dofile("src/scene/games/firered.lua")
  local Tune = dofile("src/scene/tune.lua")
  -- Hoenn's tree drawn with no settings and with Emerald's defaults: the same, to the bit
  local function cards(tree, mid, mark)
    local out = {}
    Trees.emit(function(a, b, c, d, u0, v0, u1, v1, kind)
      out[#out + 1] = table.concat({ a[1], a[2], a[3], b[2], c[2], c[3], d[3], u0, v0, v1, kind }, ",")
    end, tree, mid, 5, 5, 0, function() return 2 end, { mark = mark })
    return table.concat(out, ";")
  end
  local hoenn = cards("petalburg", 0x1D4)
  Trees.useTune(Tune.group("emerald", "trees"))
  check(cards("petalburg", 0x1D4) == hoenn, "Hoenn's tree with Emerald's default settings is drawn exactly as before")
  Trees.useTune(nil)
  -- Kanto's: FireRed's family and tree
  Trees.useFamily({ primaryMetatiles = 640, namespace = "fr:", pairNames = function(pair)
    local p, s = tostring(pair):match("^([^_]+)__(.+)$")
    return p and "fr:" .. p, s and "fr:" .. s
  end })
  Trees.useGame(FR)
  local sec, general = Trees.tilesets("general__pallet_town")
  check(general == true and Trees.part(sec, 0x01C) == 0 and Trees.part(sec, 0x01F) == 1 and Trees.part(sec, 0x024) == 2
    and Trees.part(sec, 0x017) == 3, "Kanto's General tree: its four parts, alone or stacked")
  check(Trees.part(sec, 0x0E1) == nil and Trees.part(sec, 0x1D4) == nil and Trees.part(sec, 0x2A0) == nil,
    "...nothing of Hoenn's tables, nor a secondary's")
  check(Trees.groundMetatile(sec, 0x00E) == 0x001 and Trees.groundMetatile(sec, 0x024) == 0x024,
    "the tip over grass lays grass; a tree's cell its own")
  -- the art: a tree on grass - its crown in the upper layers, its skirt over its shadow and its
  -- trunk (the game's trunk colour) in the trunk row's lower layer
  local GRASS, LEAF, SHADE = { 0.4, 0.8, 0.6 }, { 0.2, 0.6, 0.1 }, { 0.1, 0.3, 0.1 }
  local TRUNK = { 0x41 / 255, 0x39 / 255, 0x31 / 255 }
  local function px(mid, layer, x, y)
    if mid == 0x00E or mid == 0x00F then
      if layer == 1 then if y >= 4 then return LEAF[1], LEAF[2], LEAF[3], 1 end return nil end
      return GRASS[1], GRASS[2], GRASS[3], 1
    elseif mid == 0x01E or mid == 0x01F then
      if layer == 1 then return LEAF[1], LEAF[2], LEAF[3], 1 end
      return GRASS[1], GRASS[2], GRASS[3], 1
    elseif mid == 0x024 or mid == 0x025 then
      if layer == 1 then return nil end
      local cx = mid == 0x024 and x or x + 16
      if y >= 8 and y < 12 and cx >= 13 and cx < 19 then return TRUNK[1], TRUNK[2], TRUNK[3], 1 end
      if y < 6 then return LEAF[1], LEAF[2], LEAF[3], 1 end
      if y < 14 then return SHADE[1], SHADE[2], SHADE[3], 1 end
      return GRASS[1], GRASS[2], GRASS[3], 1
    end
  end
  local img = {}
  local n = Trees.kantoArt(px, function(x, y, r, g, b, a) img[y * 128 + x] = { r, g, b, a } end)
  local function at(x, y) return img[y * 128 + x] end
  check(n > 0 and Trees.KANTO_QUADS and #Trees.KANTO_QUADS > 0, "Kanto's tree: its crown read, cut into quads (" .. n .. ")")
  check(at(3, 14) and at(3, 14)[2] == LEAF[2] and at(3, 2) == nil, "...the tip's leaves on the crown, the sky over it clear")
  check(at(16, 33) and at(16, 33)[2] == LEAF[2] and at(16, 45) == nil,
    "the skirt the cone covers on the crown; the shadow below it not")
  check(at(32 + 16, 41)[2] == SHADE[2] and at(32 + 16, 33)[2] == at(32 + 16, 46)[2] and at(32 + 1, 46)[2] == GRASS[2],
    "the ground: the shadow flat under the trunk; behind the tree's foot its front turned about it; the grass round it")
  local tr = Trees.KANTO_TRUNK
  check(tr and tr.x0 == 13 and tr.x1 == 19 and at(64 + 15, 41) and at(64 + 15, 41)[1] == TRUNK[1],
    "the trunk on its own card, upright")
  -- the model: stood once a tree, from its crown row's west cell
  local function count(m, part, above)
    local quads, standing = 0, 0
    Trees.emit(function(a, b, c, d, u0, v0, u1, v1, kind)
      quads = quads + 1
      if kind == "card" then standing = standing + 1 end
    end, sec, m, 5, 5, part, function(x, y) if y == 4 then return above end return nil end, {})
    return quads, standing
  end
  local _, west = count(0x01E, 0)
  local eq, east = count(0x01F, 1)
  local _, trunkRow = count(0x024, 2, 0)
  check(west == #Trees.KANTO_QUADS + 1 and east == 0 and eq == 1 and trunkRow == 0,
    "the tree stands from its crown row's west cell (its crown and its trunk); the others lay their ground")
  local _, lone = count(0x024, 2, nil)
  check(lone == west, "a trunk row with no crown row over it (something drawn over it) stands the tree")
  local function edge(outside)
    local standing = 0
    Trees.emit(function(a, b, c, d, u0, v0, u1, v1, kind) if kind == "card" then standing = standing + 1 end end,
      sec, 0x024, 5, 5, 2, function() return false, outside end, {})
    return standing
  end
  check(edge(true) == west and edge(nil) == 0,
    "a trunk row whose crown row is past the scene's window stands the tree; one across a map's edge doesn't")
  check(select(2, cards(sec, 0x01E, { hide = true }):gsub("card", "")) == 0, "a hidden tree keeps its ground alone")
  -- the further a tree stands from the battle (Trees.detailAt), the bigger its crown's quads:
  -- fewer of them, still holding every texel of the crown
  Trees.detailAt = { 6, 6 }
  local _, near = count(0x01E, 0)
  Trees.detailAt = { 6 + 12, 6 }
  local _, mid = count(0x01E, 0)
  Trees.detailAt = { 6, 6 + 30 }
  local _, far = count(0x01E, 0)
  Trees.detailAt = nil
  check(near == west and mid < near and far < mid and far > 1,
    ("a tree far from the battle: its crown in fewer quads (%d, %d, %d)"):format(near, mid, far))
  local K0 = Trees.species[0]
  local covered = true
  for _, lv in ipairs(K0.detail) do
    for _, q in ipairs(Trees.KANTO_QUADS) do
      local inside = false
      for _, c in ipairs(lv.quads) do
        if c[1] <= q[1] and c[2] <= q[2] and c[3] >= q[3] and c[4] >= q[4] then inside = true end
      end
      if not inside then covered = false end
    end
  end
  check(covered, "...each coarser quad set covering every quad of the full crown")
  -- seen at 45 degrees, every point of the crown is drawn where its texel is
  local C = Trees.kantoCone()
  local exact = true
  for _, q in ipairs(Trees.KANTO_QUADS) do
    for _, c in ipairs({ { q[1], q[2] }, { q[3], q[4] } }) do
      local y, z = Trees.kantoFront(C, c[1], c[2])
      if math.abs((z - y) - c[2]) > 1e-3 then exact = false end
    end
  end
  check(exact, "the crown's corners stand where the drawing puts them at 45 degrees")
  -- the workshop's settings for Kanto's trees (a shallower crown, standing further south) shape
  -- the tree away from 45 degrees only
  Trees.useTune({ depth = 0.5, stand = 3 })
  local keyTuned = Trees.artKey()
  Trees.kantoArt(px, function() end)
  local C2, exact2 = Trees.kantoCone(), true
  for _, q in ipairs(Trees.KANTO_QUADS) do
    for _, c in ipairs({ { q[1], q[2] }, { q[3], q[4] } }) do
      local y, z = Trees.kantoFront(C2, c[1], c[2])
      if math.abs((z - y) - c[2]) > 1e-3 then exact2 = false end
    end
  end
  Trees.useTune(nil)
  check(exact2 and C2.s == C.s * 0.5 and C2.cz == C.cz + 3 and keyTuned ~= Trees.artKey(),
    "the workshop's crown depth and stand reshape a Kanto tree, still exact at 45 degrees")
  Trees.kantoArt(px, function() end)
  -- a forest's own tree (Viridian Forest's, 3 wide): its parts only in its own tileset, found by
  -- the maps drawn with it
  Trees.resolveForests(function(id) return id == "LAYOUT_VIRIDIAN_FOREST" and "general__rom_forest" or nil end)
  local fsec = Trees.tilesets("general__rom_forest")
  local fp = Trees.part(fsec, 0x291)
  local c1, r1, w1, k1 = Trees.partCell(fp)
  local c2, r2 = Trees.partCell(Trees.part(fsec, 0x2A5))
  check(fp and c1 == 1 and r1 == 0 and w1 == 3 and k1 == 1 and c2 == 2 and r2 == 1
    and Trees.part("fr:rom_elsewhere", 0x291) == nil and Trees.partCell(2) == 0,
    "a forest's tree: its 3x2 parts in its own tileset alone; the General tree's still 2x2")
  check(Trees.groundMetatile(fsec, 0x289) == 0x009 and Trees.groundMetatile(sec, 0x289) == 0x289,
    "...its tip over the grass lays the grass")
  Trees.useGame(nil)
  Trees.useFamily(nil)
end

-- ------------------------------------------------------------------ FireRed's rooms
do
  local R = dofile("src/scene/models/interior_specs_firered.lua")
  local ok, names = true, {}
  for _, r in ipairs(R) do
    local seen = {}
    if not (r.name and r.interior and r.interior.layout and r.interior.layout:match("^LAYOUT_") and #r.interior.pieces > 0) then ok = false end
    for _, pc in ipairs(r.interior.pieces) do
      if seen[pc.name] then ok = false end
      seen[pc.name] = true
      if type(pc.shape) ~= "table" then ok = false end
    end
    names[#names + 1] = r.name
  end
  check(ok and #R >= 4, "FireRed's room specs: each names its layout, its pieces named once (" .. table.concat(names, ", ") .. ")")
  check(type(R.ids) == "table" and type(R.swaps) == "table", "...with the ids and swaps tables the rooms job reads")
end

-- ── caves (src/scene/relief_caves.lua): levels counted off the pieces ──
do
  local Caves = dofile("src/scene/relief_caves.lua")
  -- a 7 x 7 cave: floor (1); a ridge 3 wide (rim 2-4, its top 5 between sides 6 / 7, its face 8-10)
  -- standing one level; void (0): a column at its west edge, and a cell against the ridge's east side
  local P = { [2] = "NW", [3] = "N", [4] = "NE", [6] = "W", [7] = "E", [5] = nil, [8] = "SW", [9] = "F", [10] = "SE",
              [0] = "void" }
  local rows = {
    { 0, 1, 1, 1, 1, 1, 1 },
    { 0, 1, 2, 3, 4, 1, 1 },
    { 0, 1, 6, 5, 7, 0, 1 },
    { 0, 1, 6, 5, 7, 1, 1 },
    { 0, 1, 8, 9, 10, 1, 1 },
    { 0, 1, 1, 1, 1, 1, 1 },
    { 0, 1, 1, 1, 1, 1, 1 },
  }
  local blocks = {}
  for y = 0, 6 do for x = 0, 6 do blocks[y * 7 + x] = rows[y + 1][x + 1] end end
  local L = { name = "LAYOUT_TEST_CAVE", w = 7, h = 7, blocks = blocks }
  local C = { layouts = { "LAYOUT_TEST_" }, face = 9, ground = 1, pieces = P }
  local lv, kinds, conf = Caves.read(L, C)
  check(#conf == 0, "a cave's ridge: every join agrees (" .. #conf .. " disagree)")
  check(lv[0 * 7 + 1] == 0 and lv[6 * 7 + 6] == 0, "...its floor is level 0")
  check(lv[2 * 7 + 3] == 1 and lv[1 * 7 + 3] == 1, "...its top and its rim stand a level up (the face one row deep)")
  check(lv[2 * 7 + 2] == 0 and lv[4 * 7 + 3] == 0, "...its sides and its face rise from the floor (their base 0)")
  check(lv[2 * 7 + 5] == 1 and lv[0] == 0 and lv[6 * 7] == 0,
    "...the void stands as high as the rock it meets (the side's top), and at the floor's level beside the floor")
  local g = Caves.lattice(lv[4 * 7 + 3], kinds[4 * 7 + 3])
  check(g[0] == 16 and g[20] == 0, "...a face's lattice falls a level from its north edge to its south")
  g = Caves.lattice(lv[2 * 7 + 2], kinds[2 * 7 + 2])
  check(g[0] == 0 and g[4] == 16, "...a west side's rises a level from its west edge to its east")
  -- the rim's back: not joined to the floor behind it, whatever the floor says
  check(lv[1 * 7 + 2] == 1 and lv[0 * 7 + 2] == 0, "...a rim's north edge is a step (the top's back)")
  -- the model: the ridge's cells lifted, a wall record where a cell stands over its neighbour, the rim's back
  local M = { layouts = {}, cuts = {}, variants = {}, nVariants = 0 }
  local n = Caves.apply(M, { layouts = { [5] = L } }, C)
  local t = M.layouts[5]
  check(n == 1 and t and t.cells[2 * 7 + 3] ~= nil and t.cells[6 * 7 + 6] == nil,
    "Caves.apply: the cave added, its rock lifted, its floor left flat")
  local back = M.cuts[5 * 65536 + 3 * 256 + 1]
  check(back and back[3] == 1 and back[4] == 9 and back[2] == 0, "...a rim's record: the floor behind run on, the face's drawing for its wall")
  local side = M.cuts[5 * 65536 + 4 * 256 + 3]
  check(side == nil, "...a side falling to the floor needs no wall")
  check(Caves.covers(C, "LAYOUT_TEST_CAVE") and not Caves.covers(C, "LAYOUT_ROUTE_1"), "...only the layouts the table names")
  -- a thin wall's head against a taller face: its north edge a step
  local P2 = { [9] = "F", [11] = "NW", [12] = "NE", [13] = "TW", [14] = "TE" }
  local rows2 = { { 9, 9, 9, 9 }, { 9, 9, 9, 9 }, { 1, 11, 12, 1 }, { 1, 13, 14, 1 }, { 1, 1, 1, 1 } }
  local b2 = {}
  for y = 0, 4 do for x = 0, 3 do b2[y * 4 + x] = rows2[y + 1][x + 1] end end
  local lv2, _, conf2 = Caves.read({ name = "LAYOUT_TEST_2", w = 4, h = 5, blocks = b2 }, { pieces = P2 })
  check(#conf2 == 0 and lv2[4 * 4] == 0 and lv2[2 * 4] == 0 and lv2[0] == 1,
    "a wall two faces deep stands two levels over the floor at its foot")
  -- a floor walled two faces deep along most of its edge and one tile at its end (a west side):
  -- the wall's many edges outvote the end's one, so the floor lies two levels down
  local rowsV = { { 1, 1, 1, 1, 1, 1 }, { 9, 9, 9, 9, 9, 1 }, { 9, 9, 9, 9, 9, 1 }, { 5, 5, 5, 5, 6, 1 } }
  local bV = {}
  for y = 0, 3 do for x = 0, 5 do bV[y * 6 + x] = rowsV[y + 1][x + 1] end end
  local lvV, _, confV = Caves.read({ name = "LAYOUT_TEST_V", w = 6, h = 4, blocks = bV }, { pieces = { [9] = "F", [6] = "W" } })
  check(lvV[0] == 0 and lvV[3 * 6] == -2 and #confV == 1,
    "a two-face wall outvotes a one-tile end: the floor two levels under the rock")
  -- a rim strip between a two-tile side (whose top is a level over the floor) and the floor it runs
  -- into: the rims join each other, then the floor, and the step stands at the side
  local rowsR = { { 7, 7, 1, 1, 1 }, { 7, 7, 1, 1, 1 }, { 7, 3, 3, 3, 1 } }
  local bR = {}
  for y = 0, 2 do for x = 0, 4 do bR[y * 5 + x] = rowsR[y + 1][x + 1] end end
  local lvR, _, confR = Caves.read({ name = "LAYOUT_TEST_R", w = 5, h = 3, blocks = bR }, { pieces = { [7] = "E", [3] = "N" } })
  check(lvR[2 * 5 + 1] == lvR[2 * 5 + 4] and lvR[2 * 5 + 3] == lvR[2 * 5 + 4] and #confR == 1 and confR[1][1] == 0
    and confR[1][2] == 2, "a rim strip lies level with the floor it runs into, its step at the side")
  -- a whole name ("$") covers that layout alone; a group's hand marks set a cell's kind by sight
  local CX = { layouts = { "LAYOUT_PEAK$" }, pieces = { [9] = "F" }, groups = { { layouts = { "LAYOUT_PEAK$" }, over = true, face = 77,
    pieces = { [9] = "F" }, marks = { LAYOUT_PEAK = { ["1,1"] = "." } } } } }
  check(Caves.covers(CX, "LAYOUT_PEAK") and not Caves.covers(CX, "LAYOUT_PEAK_PATH"),
    "a whole name covers its layout and not the names it begins")
  check(Caves.groupWith(CX, "LAYOUT_PEAK", "face").face == 77 and Caves.groupWith(CX, "LAYOUT_PEAK", "ground") == nil,
    "...its group gives its own face where it sets one")
  local bX = { [0] = 1, 1, 1, 9, 9, 9, 1, 1, 1 }
  local _, kX = Caves.read({ name = "LAYOUT_PEAK", w = 3, h = 3, blocks = bX }, CX)
  local _, kY = Caves.read({ name = "LAYOUT_PEAK_PATH", w = 3, h = 3, blocks = bX }, CX)
  check(kX[3] == "F" and kX[4] == nil and kX[5] == "F" and kY[4] == "F", "...and its marks set a cell flat by sight, there alone")
  -- a side's head (the rim's corner over a side): it falls as the side does, its north edge a step
  local P3 = { [2] = "HW", [3] = "N", [4] = "HE", [6] = "W", [7] = "E", [8] = "SW", [9] = "F", [10] = "SE" }
  local rows3 = { { 1, 1, 1, 1, 1 }, { 1, 2, 3, 4, 1 }, { 1, 6, 5, 7, 1 }, { 1, 8, 9, 10, 1 }, { 1, 1, 1, 1, 1 } }
  local b3 = {}
  for y = 0, 4 do for x = 0, 4 do b3[y * 5 + x] = rows3[y + 1][x + 1] end end
  local L3 = { name = "LAYOUT_TEST_3", w = 5, h = 5, blocks = b3 }
  local lv3, k3, conf3 = Caves.read(L3, { pieces = P3 })
  local hw = Caves.lattice(lv3[1 * 5 + 1], k3[1 * 5 + 1])
  local w0 = Caves.lattice(lv3[2 * 5 + 1], k3[2 * 5 + 1])
  check(#conf3 == 0 and lv3[1 * 5 + 2] == 1 and hw[0] == 0 and hw[4] == 16 and hw[20] == w0[0] and hw[24] == w0[4],
    "a side's head falls as its side does, meeting it and the rim beside it")
  -- standing taller or sheer (C.stand, C.sheer): heights apart from the drawing's depths
  local g2 = Caves.standing(0, "F", 2)
  local d2 = Caves.depths(0, "F", 2)
  check(g2[0] == 32 and g2[20] == 16 and d2[0] == 16 and d2[20] == 0,
    "standing two tiles a level: a face's drawing a tile tall at the top of its wall, at its drawn depths")
  local gs, ds = Caves.standing(0, "W", 1, true), Caves.depths(0, "W", 1, true)
  check(gs[0] == 16 and gs[4] == 16 and ds[0] == 16, "...a sheer side: a flat top, standing back with its top")
  check(Caves.standing(0, "W")[0] == 0 and Caves.standing(0, "W")[4] == 16, "...neither: the lattice, as drawn")
  -- the depths through the relief file and back
  local Relief = dofile("src/scene/relief.lua")
  local g = {}
  for k = 0, 24 do g[k] = 16 end
  local d = {}
  for k = 0, 24 do d[k] = k % 5 * 2 end
  local M2 = { layouts = { [7] = { w = 4, h = 4, flags = 0x8000, base = 0, belt = 0, ease = 0, level = false,
                                   cells = { [5] = g } } }, cuts = {}, variants = {}, nVariants = 0,
               depths = { [7 * 65536 + 1 * 256 + 1] = d } }
  local back = Relief.decode(Relief.encode(M2))
  local dd = back and back.depths and back.depths[7 * 65536 + 1 * 256 + 1]
  check(dd and dd[0] == 0 and dd[4] == 8 and dd[24] == 8, "a relief's depths: written and read back")
  local V = Relief.view(back)
  check(V.layouts[7].depths and V.layouts[7].depths[5] == dd, "...and the renderer's view keys them by cell")
  local M3 = { layouts = { [7] = { w = 4, h = 4, flags = 0, base = 0, belt = 0, ease = 0, level = false,
                                   cells = { [5] = g } } }, cuts = {}, variants = {}, nVariants = 0 }
  check(not Relief.encode(M3):find("DPTH", 1, true), "...a relief with none writes no depths (Emerald's bytes unchanged)")
  -- another build's relief over ours (relief_run.lua Run.borrow): its layouts, cuts and edges taken
  local Run = dofile("src/scene/relief_run.lua")({ Relief = Relief })
  local ours = { layouts = { [7] = { w = 4, h = 4, cells = { [5] = g } }, [8] = { w = 2, h = 2, cells = {} } },
    variants = { [0] = { layout = 7, metatile = 1, rows = {} } }, nVariants = 1,
    cuts = { [7 * 65536 + 1 * 256 + 1] = { 0, 0, 0, 0, 0, 0 }, [8 * 65536] = { 0, 0, 0, 0, 0, 0 } },
    edges = { { 7, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, { 8, 0, 0, 0, 0, 0, 0, 0, 0, 0 } }, depths = { [7 * 65536 + 257] = d } }
  local them = { layouts = { [7] = { w = 4, h = 4, cells = {} } },
    variants = { [0] = { layout = 7, metatile = 2, rows = {} } }, nVariants = 1,
    cuts = { [7 * 65536 + 2 * 256 + 2] = { 0, 3, 4, 5, 6, 7 }, [7 * 65536 + 3] = { Relief.NO_VARIANT, 0, 0, 0, 0, 0 } },
    edges = { { 7, 1, 0, 0, 0, 0, 0, 0, 0, 0 } } }
  local taken = Run.borrow(ours, them)
  check(taken[7] and not taken[8] and ours.layouts[7] == them.layouts[7] and ours.layouts[8].w == 2,
    "borrowed relief: the layouts it gives taken, ours kept elsewhere")
  check(ours.cuts[7 * 65536 + 257] == nil and ours.cuts[8 * 65536] and ours.cuts[7 * 65536 + 514][1] == 1
    and ours.cuts[7 * 65536 + 3][1] == Relief.NO_VARIANT and ours.nVariants == 2 and ours.variants[1].metatile == 2,
    "...its cut tiles for ours there, their variants after ours")
  check(#ours.edges == 2 and ours.edges[1][1] == 8 and ours.edges[2][2] == 1 and not ours.depths[7 * 65536 + 257],
    "...its edges for ours there, our depths there dropped")
end

-- ------------------------------------------------------------------ first-run prompt
-- (src/prompt.lua: each 3D game asked once - the mod's cache is the install's, shared by every game -
-- and with 3D battles already on, only a world not yet built is asked about)
do
  local savedLove = love
  love = love or { graphics = {}, timer = { getTime = os.clock } }
  local game = "emerald"
  local layers = {}
  local fakes = {
    ["src.core.GameVersion"] = { get = function() return game end },
    ["src.core.game3.field"] = { running = true },
    ["src.core.game3.battle"] = { isActive = function() return false end },
    ["src.core.game3.runtime"] = { uiBusy = function() return false end },
    ["src.ui.game3.stack"] = {
      _layers = layers,
      push = function(id, l) layers[#layers + 1] = { id = id, layer = l } end,
      pop = function(id) for i = #layers, 1, -1 do if layers[i].id == id then table.remove(layers, i) end end end,
      top = function() return layers[#layers] end,
    },
  }
  local saved = {}
  for k, v in pairs(fakes) do saved[k] = package.loaded[k]; package.loaded[k] = v end
  local files, opts = {}, { battle_scene = "classic" }
  local mod = {
    cache = { exists = function(_, p) return files[p] ~= nil end, write = function(_, p, s) files[p] = s end,
              delete = function(_, p) files[p] = nil end },
    options = { get = function(_, k) return opts[k] end },
  }
  local runState = "idle"
  local run = { state = function() return runState end, start = function() runState = "ready" end,
                rebuildFlag = function(g) return "state/rebuild_" .. g end }
  local P = dofile("src/prompt.lua")({ mod = mod, Scene = { reliefRun = run } })
  local F = fakes["src.core.game3.field"]
  local function settle()
    F.running = false; P._tick()
    F.running = true
    for _ = 1, P.QUIET_FRAMES do P._tick() end
  end
  local function press(b)
    local top = layers[#layers]
    top.layer.handleInput({ wasPressed = function(_, k) return k == b end })
  end
  settle()
  check(P.phase() == "ask3d", "prompt: a first run in Emerald asks about 3D battles")
  press("b")
  check(P.phase() == nil and files["state/first_run_asked"], "...No thanks closes it, Emerald's flag (the old name) kept")
  settle()
  check(P.phase() == nil, "...and Emerald is not asked again")
  game = "ruby"
  settle()
  check(P.phase() == "ask3d", "...Ruby, opened for the first time, asks too (its own flag)")
  press("b")
  check(files["state/first_run_asked_ruby"] ~= nil, "...and keeps its own answer")
  -- 3D battles on (chosen in another game): a world still building is offered, a built one is not
  opts.battle_scene = "overworld"
  game, runState = "firered", "running"
  settle()
  check(P.phase() == "askBuild", "...FireRed with 3D on and its world unbuilt asks only to build it")
  press("b")
  check(P.phase() == nil and files["state/first_run_asked_firered"] ~= nil, "...Later closes it and keeps the answer")
  game, runState = "leafgreen", "idle"
  settle()
  check(P.phase() == nil and files["state/first_run_asked_leafgreen"] ~= nil,
    "...LeafGreen with its world already built asks nothing (its relief served from the cache)")
  -- an update that builds a game's world differently (relief_run.lua's flag): asked once, to rebuild
  -- (Sapphire asked in an earlier session; this one's relief start flagged the rebuild)
  game, files["state/first_run_asked_sapphire"], files["state/rebuild_sapphire"] = "sapphire", "asked", "1"
  settle()
  check(P.phase() == "askBuild", "...Sapphire, asked before, its cache moved on: asked once to rebuild it")
  press("b")
  check(P.phase() == nil and files["state/rebuild_sapphire"] == nil, "...Later closes it, the flag gone")
  settle()
  check(P.phase() == nil, "...and it is not asked again")
  game = "red"
  settle()
  check(P.phase() == nil and files["state/first_run_asked_red"] == nil, "...a game with no 3D world asks nothing")
  -- Papermon's field on (deps.aside): its world is the battles', so nothing is asked, nor marked
  -- asked - the question comes once Papermon is off
  local pmOn = true
  local PA = dofile("src/prompt.lua")({ mod = mod, Scene = { reliefRun = run }, aside = function() return pmOn end })
  P = PA
  game, opts.battle_scene, runState = "firered", "classic", "running"
  files["state/first_run_asked_firered"] = nil
  settle()
  check(P.phase() == nil and files["state/first_run_asked_firered"] == nil,
    "...Papermon's field on: no 3D question in FireRed, and it is not marked asked")
  opts.battle_scene = "overworld"
  settle()
  check(P.phase() == nil, "...nor the offer to build its world with 3D battles on")
  pmOn = false
  settle()
  check(P.phase() == "askBuild", "...Papermon off: the offer comes as usual")
  press("b")
  for k in pairs(fakes) do package.loaded[k] = saved[k] end
  love = savedLove
end

-- ------------------------------------------------------------------ an old cache's files pruned
-- (relief_run.lua: each game's record of its last relief file and models folder; when its key
-- moves on, the old one's files are deleted a few a frame and the rebuild question flagged)
do
  local files = {}
  local cache = {
    read = function(_, p) return files[p] end, write = function(_, p, s) files[p] = s end,
    delete = function(_, p) files[p] = nil end, exists = function(_, p) return files[p] ~= nil end,
  }
  local function runFor(rules)
    local R = dofile("src/scene/relief_run.lua")({
      cache = cache, version = { get = function() return "ruby" end },
      readCache = function(rel) return rel == "map_tree/census.json" and "census" or nil end,
      modelsDir = function(k) return "models/v7/" .. k end,
      modelFiles = function() return { "rs_gym.lua", "rs_gym.rgba", "rooms.index" } end,
    })
    R.RULES.ruby = rules
    return R
  end
  local R1 = runFor(2)
  local RV = ("relief/v%d/"):format(R1.VERSION)
  R1.start()
  local key1 = "ruby-r2-" .. R1.gameKey():match("%-(%x+)$")
  check(files["state/cache_ruby"] == RV .. key1 .. ".bin\nmodels/v7/" .. key1
    and files["state/rebuild_ruby"] == nil, "cache record: a game's first build noted, nothing to rebuild")
  for _, f in ipairs({ RV .. key1 .. ".bin", RV .. key1 .. ".ticks",
                       "models/v7/" .. key1 .. "/rs_gym.lua", "models/v7/" .. key1 .. "/rooms.index" }) do files[f] = "x" end
  files["state/first_run_asked_ruby"] = "asked"
  local R2 = runFor(3)
  R2.start()
  check(files["state/rebuild_ruby"] ~= nil and files["state/cache_ruby"]:find("ruby%-r3%-"),
    "...its rules bumped: the rebuild flagged, the record moved on")
  check(files[RV .. key1 .. ".bin"] ~= nil, "...the old files deleted a few a frame, not at once")
  local left = R2.pruneStep(2)
  check(left == 3 and files[RV .. key1 .. ".bin"] == nil, "...two a step (" .. tostring(left) .. " left)")
  check(R2.pruneStep(100) == 0 and files[RV .. key1 .. ".ticks"] == nil
    and files["models/v7/" .. key1 .. "/rs_gym.lua"] == nil and files["models/v7/" .. key1 .. "/rooms.index"] == nil
    and files["state/first_run_asked_ruby"] ~= nil, "...then the rest: the old relief and models, nothing else")
  files["state/cache_ruby"] = "../../outside.bin\nstate"
  files["state/rebuild_ruby"] = nil
  local R3 = runFor(4)
  R3.start()
  check(R3.pruneStep(100) == 0 and files["state/first_run_asked_ruby"] ~= nil,
    "...a record naming anything but a relief file or a models folder deletes nothing")
end

-- ------------------------------------------------------------------ cache only (Papermon)
-- (relief_run.lua deps.cacheOnly: while another mod's world is the battles' - Papermon's field on -
-- a relief already kept is read, none is built, and the cache is looked in once, not every frame)
do
  local files, reads = {}, 0
  local cache = {
    read = function(_, path) if path:find("^relief/") then reads = reads + 1 end return files[path] end,
    write = function(_, path, s) files[path] = s end,
    delete = function(_, path) files[path] = nil end, exists = function(_, path) return files[path] ~= nil end,
  }
  local only = true
  local R = dofile("src/scene/relief_run.lua")({
    cache = cache, version = { get = function() return "firered" end },
    readCache = function(rel) return rel == "map_tree/census.json" and "census" or nil end,
    -- (a stand-in for the solver: a build would begin)
    Terraces = {}, WorldMaps = {},
    cacheOnly = function() return only end,
  })
  R.start()
  local st, why = R.state()
  check(st == "idle" and why == "cache only" and reads == 1,
    "relief cache only: nothing kept, none built (" .. tostring(st) .. ", " .. tostring(why) .. ")")
  R.start(); R.start()
  check(reads == 1, "...and the cache is not looked in again every frame (" .. reads .. " reads)")
  only = false
  R.start()
  check(R.state() == "running", "...Papermon off: the build begins as usual")
end

-- ------------------------------------------------------------------ the 3D cache's versions
-- A player's 3D cache is built once and read back until its key changes: Run.VERSION, a game's
-- Run.RULES (the land) or Scene.MODELS_VERSION (buildings and rooms). A change to what is built
-- without a bump leaves players on the old world. tests/cache_guard.txt keeps those versions and a
-- hash of every file the caches are built from (comments and blank lines left out): change one and
-- this fails until you either bump a version (the change alters what is built) or record the new
-- hash as it is (it does not). CACHE_GUARD_WRITE=1 writes the line shown.
do
  local Prints = dofile("src/scene/prints.lua")
  local function listing(cmd)
    local out = {}
    local p = io.popen(cmd)
    if p then
      for line in p:lines() do out[#out + 1] = (line:gsub("\\", "/"):gsub("%s+$", "")) end
      p:close()
    end
    return out
  end
  local GLOBS = { { "src/scene", "lua" }, { "src/scene/models", "lua" }, { "src/scene/games", "lua" },
                  { "assets/scene", "json" }, { "assets/scene", "bin" } }
  local files = {}
  for _, gl in ipairs(GLOBS) do
    -- (a POSIX shell's ls, or Windows' dir, as io.popen's shell has it)
    local names = package.config:sub(1, 1) == "\\"
      and listing(('dir /b "%s\\*.%s" 2>nul'):format(gl[1]:gsub("/", "\\"), gl[2]))
      or listing(("ls %s/*.%s 2>/dev/null"):format(gl[1], gl[2]))
    for _, name in ipairs(names) do
      files[#files + 1] = name:find("/") and name or (gl[1] .. "/" .. name)
    end
  end
  -- (only what a cache is built from: the camera, the light, the weather, the screen effects, the
  -- drawing, the trees and their art, the workshop's tuning, the Battle Camera, the stages and
  -- the battle spots worked out ahead are read fresh every session)
  local FRESH = { camera = true, stage = true, render = true, light = true, lighting = true, sunfx = true,
                  weather = true, screenfx = true, tune = true, cache = true, trees = true, trees_game = true,
                  battle_weather = true, orbit = true, sv69 = true, papermon = true, stages = true,
                  stages_firered = true }
  local h, n = 2166136261, 0
  table.sort(files)
  for _, path in ipairs(files) do
    local base = path:match("([^/]+)%.%w+$")
    if base and not FRESH[base] and not base:find("_tune$") and not base:find("^spots") then
      local f = io.open(path, "rb")
      local s = f and f:read("*a") or ""
      if f then f:close() end
      if path:find("%.lua$") then
        local kept = {}
        for line in (s:gsub("\r\n", "\n") .. "\n"):gmatch("([^\n]*)\n") do
          if not line:find("^%s*%-%-") and line:find("%S") then kept[#kept + 1] = line end
        end
        s = table.concat(kept, "\n")
      elseif not path:find("%.bin$") then
        s = s:gsub("\r\n", "\n")   -- (text as git checks it out on any machine)
      end
      h = Prints.fnv(path .. "\0" .. s .. "\0", h)
      n = n + 1
    end
  end
  local Run = dofile("src/scene/relief_run.lua")({})
  local rules = {}
  for g, r in pairs(Run.RULES) do rules[#rules + 1] = g .. "=" .. r end
  table.sort(rules)
  local initText = io.open("src/scene/init.lua", "rb"):read("*a")
  local mv = initText:match("Scene%.MODELS_VERSION%s*=%s*(%d+)")
  local line = ("relief=v%d %s models=v%s inputs=%08x"):format(Run.VERSION, table.concat(rules, ","), tostring(mv), h)
  local g = io.open("tests/cache_guard.txt", "rb")
  local want = g and g:read("*a"):match("[^\r\n]+") or ""
  if g then g:close() end
  if os.getenv("CACHE_GUARD_WRITE") == "1" then
    local w = io.open("tests/cache_guard.txt", "wb")
    w:write(line, "\n")
    w:close()
    want = line
  end
  check(n > 40, "cache guard: the files the 3D cache is built from were found (" .. n .. ")")
  if want ~= line then
    print("  the 3D cache's inputs or versions changed:")
    print("    was " .. want)
    print("    now " .. line)
    print("  If the change alters the land, bump Run.VERSION or the game's Run.RULES (relief_run.lua);")
    print("  if it alters buildings or rooms, Scene.MODELS_VERSION (scene/init.lua). Then (or if it")
    print("  alters neither) run CACHE_GUARD_WRITE=1 luajit tests/scene_test.lua to record it.")
  end
  check(want == line, "cache guard: the 3D cache's inputs match their recorded versions (tests/cache_guard.txt)")

  -- The stages worked out ahead (assets/scene/stages_firered.bin, src/scene/stages.lua) and the
  -- battle spots (assets/scene/spots_<game>.bin) are the search's over the world the cache's inputs make, through the stage search and the camera: a
  -- change to any of those may move a battle's stage, and the table must be made again (or the
  -- change found to move none). tests/stage_guard.txt keeps their hash; STAGE_GUARD_WRITE=1
  -- writes it.
  local hs = h
  for _, path in ipairs({ "src/scene/stage.lua", "src/scene/camera.lua" }) do
    local f = io.open(path, "rb")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    local kept = {}
    for l in (s:gsub("\r\n", "\n") .. "\n"):gmatch("([^\n]*)\n") do
      if not l:find("^%s*%-%-") and l:find("%S") then kept[#kept + 1] = l end
    end
    hs = Prints.fnv(path .. "\0" .. table.concat(kept, "\n") .. "\0", hs)
  end
  local sline = ("stages=%08x"):format(hs)
  g = io.open("tests/stage_guard.txt", "rb")
  local swant = g and g:read("*a"):match("[^\r\n]+") or ""
  if g then g:close() end
  if os.getenv("STAGE_GUARD_WRITE") == "1" then
    local w = io.open("tests/stage_guard.txt", "wb")
    w:write(sline, "\n")
    w:close()
    swant = sline
  end
  if swant ~= sline then
    print("  what the battle stages worked out ahead come from changed (" .. swant .. " -> " .. sline .. "):")
    print("  if a battle's stage may move, make the table and the spots again (DEVELOPMENT.md); then")
    print("  (or if none moves) run STAGE_GUARD_WRITE=1 luajit tests/scene_test.lua to record it.")
  end
  check(swant == sline, "stage guard: the stage table's inputs match their recorded hash (tests/stage_guard.txt)")
end

-- the time of day (src/scene/light.lua: Emerald 3DS's CtrDayNight_At / _Moonlight / LightFor)
do
  local L = dofile("src/scene/light.lua")
  local noon, night, morning, evening = L.cycle(720), L.cycle(23 * 60), L.cycle(6 * 60), L.cycle(1050)
  check(near(noon.rgb[1], 1) and near(noon.daylight, 1) and near(noon.glow, 0), "time of day: noon is the plain day")
  check(near(night.rgb[1], 0.66) and near(night.rgb[3], 0.92) and near(night.daylight, 0) and near(night.glow, 1),
    "time of day: night the cool tint, no daylight, full glow")
  check(near(morning.rgb[2], 0.94) and near(morning.daylight, 0.75), "time of day: the morning's warm tint")
  check(near(evening.rgb[3], 0.65) and near(evening.daylight, 0.35), "time of day: the evening's orange")
  local half = L.cycle(540)   -- halfway from morning (480) to day (600): smoothstep 0.5
  check(near(half.daylight, 0.875), "time of day: eased between keys")
  check(near(L.cycle(1440 + 720).daylight, 1), "time of day: minutes wrap at midnight")
  check(near(L.moon(night), 0.06) and near(L.moon(noon), 0), "time of day: moonlight only at night")
  local lit = L.dayNight(L.light({ weather = 0 }), night)
  local day = L.light({ weather = 0 })
  check(near(lit.sun[1], day.sun[1] * 0.66 * 0.94) and near(lit.rays, 0) and near(lit.dappleLow, 1)
    and near(lit.moon[3], 136 / 255 * 0.06), "time of day: night dims the sun, stops the rays and dapples, adds the moon")
  local same = L.dayNight(L.light({ weather = 0 }), noon)
  check(near(same.sun[1], day.sun[1]) and near(same.rays, day.rays) and near(same.moon[1], 0),
    "time of day: the day leaves the light as it was")
  local sky = L.sky({ 0.8, 0.9, 1.0 }, night)
  check(sky[3] < 1.0 and sky[1] < 0.8 * 0.7, "time of day: the sky darkened at night")
end

-- the clock (src/clock.lua): WoobleDex's Clock Source and Day & Night when it is installed, else
-- the game's
do
  local makeClock = dofile("src/clock.lua")
  local dex, stored = nil, {}
  local mod = { game = { mods = { modOptions = { national_dex_gen3 = stored } } } }
  function mod:find(id) return id == "national_dex_gen3" and dex or nil end
  local C = makeClock(mod)
  check(C.source() == "game" and C.allowed(), "clock: no WoobleDex, the game's clock")
  dex = { exports = { clockSource = function() return "device" end } }
  check(C.source() == "device", "clock: WoobleDex's Clock Source (its export)")
  dex = { exports = {} }
  stored.clock_source = "device"
  check(C.source() == "device", "clock: ... or its stored option")
  stored.day_night = false
  check(not C.allowed(), "clock: WoobleDex's Day & Night off, no time of day")
  stored.day_night = true
  check(C.allowed(), "clock: ... on, the time of day")
  local m = C.read("device")
  check(type(m) == "number" and m >= 0 and m < 1440, "clock: a minute of the day (" .. tostring(m) .. ")")
end

-- the battle's own weather and terrain (src/scene/battle_weather.lua)
do
  local BW = dofile("src/scene/battle_weather.lua")
  local L = dofile("src/scene/light.lua")
  local Wx = dofile("src/scene/weather.lua")
  local W = L.WEATHER
  -- easing: in over FADE seconds, a new kind waits for the old one to go
  local k, a = BW.ease(nil, 0, "rain", BW.FADE / 2)
  check(k == "rain" and near(a, 0.5), "a battle's rain comes in over its fade")
  k, a = BW.ease("rain", 1, "sun", BW.FADE / 4)
  check(k == "rain" and near(a, 0.75), "a new weather waits while the old one goes")
  k, a = BW.ease("rain", 0.1, "sun", BW.FADE / 4)
  check(k == "sun" and a == 0, "... then takes its place")
  k, a = BW.ease("sun", 0.5, nil, BW.FADE)
  check(k == "sun" and a == 0 or k == nil, "a weather gone fades out")
  -- the field ids the battle's weather is drawn as
  local id, st = BW.fieldFor("rain", 0.5, nil, nil, L)
  check(id == W.RAIN and L.class(id) == "rain" and near(L.amount(st), 0.5), "battle rain: the field's rain at its amount")
  local storm = { currWeather = W.RAIN_THUNDERSTORM, curRainSpriteIndex = 24, colorMapIndex = 19 }
  id, st = BW.fieldFor("rain", 0.2, W.RAIN_THUNDERSTORM, storm, L)
  check(id == W.RAIN_THUNDERSTORM and near(L.amount(st), 1) and L.lightning(st) == 1,
    "battle rain in a thunderstorm keeps the storm, its drops and its bolts")
  id, st = BW.fieldFor("sand", 1, W.RAIN, { currWeather = W.RAIN, curRainSpriteIndex = 24 }, L)
  check(id == W.SANDSTORM and near(L.amount(st), 1), "battle sand over a rainy route: the sandstorm")
  id = BW.fieldFor("sun", 1, W.RAIN, { currWeather = W.RAIN }, L)
  check(L.class(id) == "sun", "battle sun clears the route's rain")
  check(BW.fieldFor("hail", 1, W.RAIN, nil, L) == nil, "battle hail: nothing of the field's")
  -- the sun's and hail's light
  local clear = L.light({ weather = W.SUNNY })
  local hot = L.battle(L.light({ weather = W.SUNNY }), "sun", 1)
  check(hot.sun[1] > clear.sun[1] and hot.rays > clear.rays and hot.bloom > clear.bloom, "battle sun: harsher than a sunny route")
  local cold = L.battle(L.light({}), "hail", 1)
  check(cold.sun[3] > cold.sun[1] and cold.rays == 0 and cold.haze > clear.haze, "hail: a cold grey light")
  check(Wx.KINDS.hail and Wx.KINDS.hail.groups[1].velocity[2] > Wx.KINDS.rain.groups[1].velocity[2]
    and Wx.KINDS.hail.groups[1].width > Wx.KINDS.rain.groups[1].width, "hail falls slower and thicker than rain")
  -- read from the battle's state, WoobleDex's terrain, eased on the scene
  local battleSt = { weather = "SUNNY" }
  local mods = {
    ["src.core.game3.battle"] = { isActive = function() return true end, _st = battleSt },
    ["src.core.game3.battle.rules"] = { weather = { kind = function(w)
      return ({ SUNNY = "SUN", RAINY = "RAIN", SANDSTORM = "SAND", HAIL = "HAIL" })[w] end } },
  }
  BW.req = function(name) return mods[name] end
  BW.terrainOf = function(st) return st == battleSt and "GRASSY" or nil end
  local s = {}
  local wk, wa, tc, ta = BW.frame(s, 10)
  check(wk == "sun" and wa == 0 and tc == BW.TERRAIN.GRASSY and ta == 0, "a battle's sun and Grassy Terrain read")
  wk, wa, tc, ta = BW.frame(s, 10.6)
  check(near(wa, 0.1 / BW.FADE) and near(ta, 0.1 / BW.FADE), "... coming in (a frame's step at most a tenth of a second)")
  for t = 11, 13, 0.05 do wk, wa, tc, ta = BW.frame(s, t) end
  check(wa == 1 and ta == 1, "... in full")
  check(BW.glow(1, 0) > 0 and BW.glow(1, BW.BREATH / 4) > BW.glow(1, 3 * BW.BREATH / 4), "the terrain's glow breathes")
  mods["src.core.game3.battle"].isActive = function() return false end
  for t = 13, 16, 0.05 do wk, wa, tc, ta = BW.frame(s, t) end
  check(wa == 0 and ta == 0, "the battle over: they fade out")
  BW.req, BW.terrainOf = nil, nil
  -- each terrain's rim (deeper than its glow, the patch's outline) and the motes it sheds
  local outlined, shed = true, true
  local function luma(c) return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3] end
  for name, c in pairs(BW.TERRAIN) do
    if not (c.rim and luma(c.rim) < luma(c) * 0.75 and c.lift and c.lift >= 0 and c.lift <= 0.5) then outlined = false end
    if not (BW.MOTES[c.motes] and BW.SHAPES[c.motes]) then shed = false; print("  no motes for " .. name) end
  end
  check(outlined, "each terrain's rim: deeper than its glow")
  check(shed, "each terrain sheds its own motes (Grassy leaves, Electric sparks, Misty puffs, Psychic rings)")
  check(BW.TERRAIN.MISTY.lift < BW.TERRAIN.ELECTRIC.lift, "... Misty's pale pink lifts the ground little (no whitening)")
  local verts = BW.moteVerts("leaves")
  local kind, shape = BW.MOTES.leaves, BW.SHAPES.leaves
  local inBox, lo, hi = true, 1, 0
  for _, v in ipairs(verts) do
    for k = 1, 4 do if not (v[k] >= 0 and v[k] < 1) then inBox = false end end
    lo, hi = math.min(lo, v[3]), math.max(hi, v[3])
  end
  check(#verts == kind.count * #shape and inBox, "a mote mesh: each mote's corners, its seeds in [0, 1)")
  check(lo < 0.05 and hi > 0.95, "... their lives spread across the cycle (none all at once)")
  check(BW.moteVerts("nothing") == nil, "... none for an unknown kind")
  -- drawn: once, the blend put back; nothing with no glow or no terrain
  local drawn, blend = 0, nil
  local G = {
    newShader = function() return { send = function() end } end,
    newMesh = function() return {} end,
    setShader = function() end, setDepthMode = function() end, setColor = function() end,
    setBlendMode = function(m) blend = m end,
    draw = function() drawn = drawn + 1 end,
  }
  local o = { view = {}, proj = {}, depth = {}, fog = {}, haze = {}, seconds = 1e6, right = { 1, 0, 0 }, up = { 0, 1, 0 } }
  local seg, at = { 0, 0, 4, 0 }, { 0, 1.9 }
  check(BW.motes(G, o, BW.TERRAIN.ELECTRIC, seg, at, 0) == false and drawn == 0, "motes: none with the glow gone")
  check(BW.motes(G, o, nil, seg, at, 1) == false and drawn == 0, "... none without a terrain")
  check(BW.motes(G, o, BW.TERRAIN.ELECTRIC, seg, at, 0.8) == true and drawn == 1 and blend == "alpha"
    and BW.lastMotes == "sparks", "... Electric's sparks drawn, the blend put back")
end

-- the Battle Camera (src/scene/orbit.lua): the battlers anchored on the ground, the view turned
-- about their middle by the right stick or a right-mouse drag, kept in view, nothing in front
do
  local Orbit = dofile("src/scene/orbit.lua")
  local FEET = { enemy = { 176, 70 }, player = { 72, 114 } }
  local SPRITES = { enemy = { 144, 8, 208, 72 }, player = { 40, 48, 104, 112 } }
  Orbit.Camera, Orbit.Stage, Orbit.FEET, Orbit.SPRITES = Camera, Stage, FEET, SPRITES
  Orbit.enabled = true
  local pad = { x = 0, y = 0, down = false }
  Orbit.readPad = function() return pad.x, pad.y, pad.down end
  local t = 100
  local function frame(st, allowed)
    Orbit.foot(st, "enemy", "enemy", 176, 70)
    Orbit.foot(st, "player", "player", 72, 114)
    t = t + 1 / 60
    return Orbit.step(st, t, allowed ~= false)
  end
  local function hold(st, n) local L for _ = 1, n do L = frame(st) end return L end
  local s = { to = Camera.pose(20.5, 30.5), progress = 1 }
  local L = frame(s)
  local to = s.to
  check(not L.on and L.pose.tx == to.tx and L.pose.tz == to.tz and L.pose.pitch == to.pitch
    and L.pose.dist == to.dist and L.pose.yaw == 0, "Battle Camera: at rest its pose is the battle's own")
  local fe, fp = L.feet.enemy, L.feet.player
  check(fe.u == 176 and fe.v == 70 and fe.r == 1 and fp.u == 72 and fp.v == 114 and fp.r == 1,
    "... each battler where it always stands, at its own size")
  local u, v = Camera.project(to, fe.x, 0, fe.z)
  check(near(u, 176, 1e-6) and near(v, 70, 1e-6), "a battler's anchor is its feet's ground")

  pad.x = 0.15
  L = hold(s, 30)
  check(L.yaw == 0 and not L.on, "the stick's dead zone does nothing")
  pad.x = -1
  L = hold(s, 240)
  check(near(L.yaw, -Orbit.YAW_MAX, 1e-9) and L.on, "a held stick turns the view as far as 45 degrees, no further")
  pad.x = 0
  L = hold(s, 120)
  check(near(L.eyaw, -Orbit.YAW_MAX, 1e-9), "... and it stays where it is left")
  fe, fp = L.feet.enemy, L.feet.player
  local gx, gz = Camera.ground(L.pose, fe.u, fe.v, 0)
  local hx, hz = Camera.ground(L.pose, fp.u, fp.v, 0)
  check(near(gx, fe.x, 1e-6) and near(gz, fe.z, 1e-6) and near(hx, fp.x, 1e-6) and near(hz, fp.z, 1e-6),
    "turned, each battler is drawn standing on its own ground")
  check(fe.u ~= 176 and fp.u ~= 72, "... which the turn has moved across the canvas")
  local function box(f)
    local F, B = FEET[f.side], SPRITES[f.side]
    return f.u + (B[1] - F[1]) * f.r, f.v + (B[2] - F[2]) * f.r, f.u + (B[3] - F[1]) * f.r, f.v + (B[4] - F[2]) * f.r
  end
  local ok = true
  for _, f in ipairs({ fe, fp }) do
    local a, b, c, d = box(f)
    if a < -0.6 or b < -0.6 or c > 240.6 or d > 112.6 then ok = false end
  end
  check(ok and L.em >= 1, "... both battlers kept inside the view over the text box (pulled back " .. L.em .. ")")
  check(Orbit.badness(s, L.yaw, L.pitch) == 0, "... neither covering the other")

  pad.down = true
  L = frame(s)
  pad.down = false
  L = hold(s, 240)
  check(L.yaw == 0 and L.eyaw == 0 and L.epitch == L.p0 and not L.on and L.feet.enemy.u == 176,
    "R3 brings the view back to rest, exactly")

  -- turned the other way the two stand side by side
  pad.x = 1
  L = hold(s, 240)
  pad.x = 0
  check(near(L.yaw, Orbit.YAW_MAX, 1e-9) and L.feet.enemy.u - L.feet.player.u > 100,
    "turned the other way, the two stand side by side")
  pad.down = true
  frame(s)
  pad.down = false
  hold(s, 240)
  -- a nearer battler covering a farther one: bigger Pokemon, turned until they line up
  Orbit.SPRITES = { enemy = { 112, -40, 240, 72 }, player = { 0, 0, 144, 114 } }
  pad.x = -1
  L = hold(s, 240)
  pad.x = 0
  check(L.yaw < 0 and L.yaw > -Orbit.YAW_MAX and Orbit.badness(s, L.yaw, L.pitch) == 0
    and Orbit.badness(s, -Orbit.YAW_MAX, L.pitch) > 0,
    ("big ones: the turn stops before the nearer covers the farther (%.1f degrees)"):format(math.deg(L.yaw)))
  Orbit.SPRITES = SPRITES
  pad.down = true
  frame(s)
  pad.down = false
  hold(s, 240)

  pad.y = -1
  L = hold(s, 240)
  check(L.pitch >= Orbit.PITCH_MIN - 1e-9 and L.pitch < L.p0,
    ("the stick pushed up lowers the camera, no lower than 10 degrees (%.1f)"):format(math.deg(L.pitch)))
  pad.y = 1
  L = hold(s, 400)
  check(near(L.pitch, Orbit.PITCH_MAX, 1e-9), "... pulled down raises it, no higher than 75 degrees")
  check(L.flat > 1, "... the shadows rounder seen from above")
  pad.y = 0
  L = frame(s, false)
  check(not L.on and L.yaw == 0 and L.pitch == L.p0 and L.feet.player.u == 72,
    "not allowed (the entrance, the option off): at rest at once")

  -- the mouse: a right-button drag turns it, a double-click recentres; ignored when no 3D battle
  hold(s, 2)
  check(Orbit.pointer({ source = "mouse", phase = "pressed", button = 2 }, t) == true,
    "a right-button press over a 3D battle is the camera's")
  Orbit.pointer({ source = "mouse", phase = "moved", dx = -60, dy = 0 }, t)
  Orbit.pointer({ source = "mouse", phase = "released", button = 2 }, t)
  L = hold(s, 5)
  check(near(L.yaw, -60 * Orbit.MOUSE, 1e-9), "... its drag turns the view")
  Orbit.pointer({ source = "mouse", phase = "pressed", button = 2 }, t + 0.01)
  Orbit.pointer({ source = "mouse", phase = "released", button = 2 }, t + 0.01)
  Orbit.pointer({ source = "mouse", phase = "pressed", button = 2 }, t + 0.1)
  Orbit.pointer({ source = "mouse", phase = "released", button = 2 }, t + 0.1)
  L = hold(s, 5)
  check(L.yaw == 0, "... a double-click recentres it")

  -- Camera Invert: the stick's and the drag's turn (X) and tilt (Y) swapped
  Orbit.invertX, Orbit.invertY = true, true
  pad.x = -0.6
  L = hold(s, 30)
  pad.x = 0
  check(L.yaw > 0, "Camera Invert X: the stick pushed left turns the view the other way")
  local p1 = L.pitch
  Orbit.pointer({ source = "mouse", phase = "pressed", button = 2 }, t)
  Orbit.pointer({ source = "mouse", phase = "moved", dx = 0, dy = 40 }, t)
  Orbit.pointer({ source = "mouse", phase = "released", button = 2 }, t)
  L = hold(s, 5)
  check(near(L.pitch, p1 - 40 * Orbit.MOUSE, 1e-9), "Camera Invert Y: a drag down tilts the view the other way")
  Orbit.invertX, Orbit.invertY = false, false
  Orbit.recentre(s)
  L = hold(s, 30)
  check(L.yaw == 0 and L.pitch == L.p0, "... and back at rest")
  check(Orbit.pointer({ source = "mouse", phase = "pressed", button = 1 }, t) == false, "a left click is the game's")
  check(Orbit.pointer({ source = "mouse", phase = "pressed", button = 2 }, t + 60) == false,
    "no 3D battle shown: the right button is the game's")
  hold(s, 240)

  -- a finger (touch screens): a drag turns it, a pinch zooms it, a double tap recentres; a tap
  -- is never the camera's, and a touch by the on-screen controls starts nothing
  do
    local savedLove = love
    love = { graphics = { getDimensions = function() return 540, 1200 end } }
    local side = 540
    local function T(phase, id, x, y, at, taken)
      return Orbit.pointer({ source = "touch", phase = phase, id = id, x = x, y = y }, at or t, taken)
    end
    local nearHits = {}
    Orbit.nearControls = function(x, y, margin)
      nearHits[#nearHits + 1] = margin
      return y >= 900
    end
    hold(s, 2)
    check(T("pressed", "f1", 200, 300) == false, "touch: a finger's press over a 3D battle is never the camera's")
    check(near(nearHits[#nearHits], Orbit.TOUCH_BUFFER * side, 1e-9),
      "... the controls' margin asked for: a share of the window's shorter side")
    check(T("moved", "f1", 203, 300) == false, "... a move within the slop is not (it may be a tap)")
    check(T("moved", "f1", 260, 300) == true, "... past it, a drag: its moves are the camera's")
    check(T("released", "f1", 260, 300) == true, "... and its release")
    L = hold(s, 5)
    check(near(L.yaw, 60 / side * Orbit.TOUCH_TURN, 1e-9),
      ("... the drag turns the view (%.1f degrees for 60 px)"):format(math.deg(L.yaw)))
    check(T("pressed", "f2", 250, 400, t) == false and T("released", "f2", 250, 400, t) == false,
      "a tap is not the camera's")
    check(T("pressed", "f2", 255, 404, t + 0.1) == false and T("released", "f2", 255, 404, t + 0.1) == false,
      "... nor a second")
    L = hold(s, 5)
    check(L.yaw == 0, "... but a double tap recentres it")
    -- by the on-screen controls (the stub: from y 900 down)
    T("pressed", "f3", 200, 950)
    check(T("moved", "f3", 400, 950) == false and T("released", "f3", 400, 950) == false,
      "a finger pressed by the on-screen controls is not followed")
    L = hold(s, 5)
    check(L.yaw == 0, "... its drag turns nothing")
    T("pressed", "f4", 200, 300, t, true)
    check(T("moved", "f4", 400, 300) == false, "a press something else took is not followed")
    T("released", "f4", 400, 300)
    T("pressed", "f5", 200, 300, t + 60)
    check(T("moved", "f5", 400, 300, t + 60) == false, "no 3D battle shown: a finger is the game's")
    T("released", "f5", 400, 300, t + 60)
    -- a pinch
    hold(s, 2)
    T("pressed", "a", 200, 300); T("pressed", "b", 300, 300)
    check(T("moved", "b", 400, 300) == true, "a pinch's moves are the camera's")
    T("released", "a", 200, 300); T("released", "b", 400, 300)
    L = hold(s, 60)
    check(L.zoom < 1, ("... spread apart, it zooms in (%.2f)"):format(L.zoom))
    T("pressed", "a", 200, 300); T("pressed", "b", 400, 300)
    for i = 1, 20 do T("moved", "b", 400 - i * 8, 300); hold(s, 1) end
    T("released", "a", 200, 300); T("released", "b", 240, 300)
    L = hold(s, 120)
    check(L.zoom > 1, ("... pinched together, out (%.2f)"):format(L.zoom))
    check(next(Orbit._touch.fingers) == nil and Orbit._touch.n == 0, "... and no finger left followed")
    Orbit.nearControls = nil
    love = savedLove
    Orbit.recentre(s)
    hold(s, 240)
  end
  -- the columns the screen shows (Orbit.columns: an upright screen's, fewer than the canvas's):
  -- a turned view pulls back further to keep each battler inside them
  do
    local p0 = Orbit.look(s).p0
    local m0 = Orbit.fit(s, Orbit.YAW_MAX, p0)
    Orbit.columns = { 60, 180 }
    local m1 = Orbit.fit(s, Orbit.YAW_MAX, p0)
    Orbit.columns = nil
    check(m1 > m0, ("the columns on screen: a turned view pulls back to keep them inside (%.2f, %.2f)"):format(m0, m1))
  end

  -- a wall stands between the turned camera and the player's Pokemon: the turn stops before it
  local s2 = { to = Camera.pose(20.5, 30.5), progress = 1 }
  frame(s2)
  local Lt = Orbit.look(s2)
  local yawW = -math.rad(30)
  local m = Orbit.fit(s2, yawW, Lt.p0)
  local pose = {}
  do
    -- (the rig as Orbit turns it, rebuilt here: the target turned about the middle)
    local mx, mz = (Lt.feet.enemy.x + Lt.feet.player.x) / 2, (Lt.feet.enemy.z + Lt.feet.player.z) / 2
    local c, sn = math.cos(yawW), math.sin(yawW)
    local dx, dz = s2.to.tx - mx, s2.to.tz - mz
    Camera.pose(mx + dx * c + dz * sn, mz - dx * sn + dz * c, Lt.p0, s2.to.dist * m, 0, yawW, pose)
  end
  local ex, _, ez = Camera.basis(pose)
  local ax, az = Lt.feet.player.x, Lt.feet.player.z
  local cells = {}
  for i = 1, 2 do
    local wx, wz = ax + (ex - ax) * (0.3 + 0.1 * i), az + (ez - az) * (0.3 + 0.1 * i)
    local cx, cy = math.floor(wx), math.floor(wz) - 1
    -- (one cell across: the battle's own view passes beside it)
    cells[cy * 1000 + cx] = { cx = cx, cy = cy, model = true, top = 4, kind = "blocked" }
  end
  s2.grid = { w = 0, h = 0, at = function(cx, cy) return cells[cy * 1000 + cx] end }
  check(Orbit.badness(s2, 0, Lt.p0) == 0 and Orbit.badness(s2, yawW, Lt.p0) >= 1,
    "a wall between the turned camera and a battler counts against the turn")
  pad.x = -1
  L = hold(s2, 240)
  pad.x = 0
  check(L.yaw > yawW, ("... the turn stops before it (%.1f degrees)"):format(math.deg(L.yaw)))

  -- a double battle: its battlers' own anchors, the sides' singles feet only setting the middle
  local s3 = { to = Camera.pose(20.5, 30.5), progress = 1 }
  local function frame3()
    Orbit.foot(s3, "enemy", "enemy", 176, 70, true)
    Orbit.foot(s3, "player", "player", 72, 114, true)
    Orbit.foot(s3, 0, "player", 32, 114)
    Orbit.foot(s3, 2, "player", 90, 122)
    Orbit.foot(s3, 1, "enemy", 200, 70)
    Orbit.foot(s3, 3, "enemy", 152, 62)
    t = t + 1 / 60
    return Orbit.step(s3, t, true)
  end
  pad.x = -1
  for _ = 1, 60 do L = frame3() end
  pad.x = 0
  check(L.on and L.feet[0].u ~= 32 and L.feet[3].u ~= 152 and L.feet[0].r ~= 1,
    "a double battle's four battlers each turn with the view")
  Orbit.readPad, Orbit.enabled = nil, false
end

-- the Battle Camera's giants: a Pokemon drawn giant (Galar Rising's Dynamax) given room in the
-- world, its anchor eased away from the other side, still on its ground; back when it shrinks
do
  local Orbit = dofile("src/scene/orbit.lua")
  local FEET = { enemy = { 176, 70 }, player = { 72, 114 } }
  local SPRITES = { enemy = { 144, 8, 208, 72 }, player = { 40, 48, 104, 112 } }
  Orbit.Camera, Orbit.Stage, Orbit.FEET, Orbit.SPRITES = Camera, Stage, FEET, SPRITES
  Orbit.enabled = true
  Orbit.readPad = function() return 0, 0, false, 0 end
  local t = 900
  local s = { to = Camera.pose(20.5, 30.5), progress = 1 }
  local function frame(gP, gE)
    Orbit.foot(s, "enemy", "enemy", 176, 70)
    Orbit.foot(s, "player", "player", 72, 114)
    if gP then Orbit.giant(s, "player", gP) end
    if gE then Orbit.giant(s, "enemy", gE) end
    t = t + 1 / 60
    return Orbit.step(s, t, true)
  end
  local L = frame()
  local fe, fp = L.feet.enemy, L.feet.player
  local function apart() return math.sqrt((fe.x - fp.x) ^ 2 + (fe.z - fp.z) ^ 2) end
  local d0 = apart()
  check(not L.on and not L.pushed, "giants: none, the battle at rest")
  for _ = 1, 240 do L = frame(1, 1) end
  check(near(apart(), d0 + 2 * Orbit.GIANT_SPREAD, 1e-3) and L.on and L.pushed,
    ("both giant: each stands %.1f tiles further from the other (%.2f -> %.2f)"):format(Orbit.GIANT_SPREAD, d0, apart()))
  local gx, gz = Camera.ground(L.pose, fp.u, fp.v, 0)
  check(near(gx, fp.x, 1e-6) and near(gz, fp.z, 1e-6), "... drawn on its own ground there")
  check(fp.u < 72 and fe.u > 176, "... the player's giant toward the left, the foe's toward the right")
  check(near(L.mid[1], (fe.bx + fp.bx) / 2, 1e-9), "... the camera still turns about where they stood")
  for _ = 1, 240 do L = frame(1, nil) end
  check(near(apart(), d0 + Orbit.GIANT_SPREAD, 1e-3), "one giant: only it stands further off")
  L = frame(0.5, nil)
  check(apart() > d0 and apart() < d0 + Orbit.GIANT_SPREAD, "... eased as it grows and shrinks")
  for _ = 1, 400 do L = frame() end
  check(near(apart(), d0, 1e-9) and not L.on and fp.u == 72, "shrunk: back on its own spot, the battle at rest exactly")
  Orbit.readPad, Orbit.enabled = nil, false
end

-- the Battle Camera's zoom: the mouse wheel and the left stick's up and down; zoomed in no
-- nearer than keeps most of each battler in view, out no farther than FAR
do
  local Orbit = dofile("src/scene/orbit.lua")
  local FEET = { enemy = { 176, 70 }, player = { 72, 114 } }
  local SPRITES = { enemy = { 144, 8, 208, 72 }, player = { 40, 48, 104, 112 } }
  Orbit.Camera, Orbit.Stage, Orbit.FEET, Orbit.SPRITES = Camera, Stage, FEET, SPRITES
  Orbit.enabled = true
  local pad = { x = 0, y = 0, down = false, ly = 0 }
  Orbit.readPad = function() return pad.x, pad.y, pad.down, pad.ly end
  local t = 500
  local s = { to = Camera.pose(20.5, 30.5), progress = 1 }
  local function frame()
    Orbit.foot(s, "enemy", "enemy", 176, 70)
    Orbit.foot(s, "player", "player", 72, 114)
    t = t + 1 / 60
    return Orbit.step(s, t, true)
  end
  local function hold(n) local L for _ = 1, n do L = frame() end return L end
  local L = hold(2)
  check(Orbit.wheel(1, t) == true and Orbit.wheel(1, t + 60) == false,
    "zoom: the wheel is the camera's over a 3D battle, the window's elsewhere")
  L = hold(60)
  check(near(L.zoom, Orbit.ZOOM_STEP, 1e-9) or L.zoom > Orbit.ZOOM_STEP,
    ("a notch up zooms in (as far as keeps them in view: %.3f)"):format(L.zoom))
  for _ = 1, 6 do Orbit.wheel(-1, t) hold(1) end
  L = hold(120)
  check(L.zoom > 1 and L.em > 1 and L.on and L.feet.enemy.r < 1,
    ("notches down zoom out: the camera farther, the battlers smaller (%.2f)"):format(L.em))
  for _ = 1, 40 do Orbit.wheel(-1, t) hold(1) end
  L = hold(120)
  check(L.zoom <= Orbit.ZOOM_MAX + 1e-9 and L.em <= Orbit.FAR + 1e-9, "... no farther than its reach")
  for _ = 1, 60 do Orbit.wheel(1, t) hold(1) end
  L = hold(180)
  local ok = true
  for _, f in pairs({ L.feet.enemy, L.feet.player }) do
    local F, B = FEET[f.side], SPRITES[f.side]
    local u0, v0 = f.u + (B[1] - F[1]) * f.r, f.v + (B[2] - F[2]) * f.r
    local u1, v1 = f.u + (B[3] - F[1]) * f.r, f.v + (B[4] - F[2]) * f.r
    local w = math.min(u1, math.max(240, B[3])) - math.max(u0, math.min(0, B[1]))
    local h = math.min(v1, math.max(112, B[4])) - math.max(v0, math.min(0, B[2]))
    if w * h < (Orbit.KEEP - 0.02) * (u1 - u0) * (v1 - v0) then ok = false end
  end
  check(L.zoom >= Orbit.ZOOM_MIN - 1e-9 and ok,
    ("zoomed all the way in, most of each battler stays in view (%.2f)"):format(L.em))
  local zIn = L.zoom
  Orbit.wheel(-1, t)
  L = hold(5)
  check(L.zoom > zIn, "... and a notch back out takes effect at once (no notches saved up)")
  pad.down = true
  frame()
  pad.down = false
  L = hold(240)
  check(L.zoom == 1 and L.ezoom == 1 and not L.on, "R3 brings the zoom back too")
  pad.ly = 1
  L = hold(60)
  pad.ly = 0
  check(L.zoom > 1, "the left stick pulled down zooms out")
  pad.ly = -1
  L = hold(240)
  pad.ly = 0
  check(L.zoom < 1, "... pushed up, in")
  pad.ly = -0.15
  local z0 = L.zoom
  L = hold(30)
  pad.ly = 0
  check(L.zoom == z0, "... its dead zone does nothing")
  L = frame()
  Orbit.enabled = false
  L = frame()
  check(L.zoom == 1 and L.ezoom == 1 and not L.on, "the option off: unzoomed at once")
  -- the left stick off the game's menus while the camera has it (its default up and down)
  local input = { effectiveStickBindings = { leftstick_up = "up", leftstick_down = "down",
    leftstick_left = "left", lsup = "up", lsdown = "down" } }
  local e = input.effectiveStickBindings
  Orbit.gateSticks(input, true)
  check(e.leftstick_up == nil and e.leftstick_down == nil and e.lsup == nil and e.leftstick_left == "left",
    "the left stick's up and down are the camera's in a 3D battle; its left and right the menus'")
  Orbit.gateSticks(input, true)
  Orbit.gateSticks(input, false)
  check(e.leftstick_up == "up" and e.leftstick_down == "down" and e.lsdown == "down", "... given back after")
  -- (the engine rebuilt its bindings meanwhile: the new table is its own)
  Orbit.gateSticks(input, true)
  input.effectiveStickBindings = { leftstick_up = "up", leftstick_down = "down" }
  Orbit.gateSticks(input, true)
  check(input.effectiveStickBindings.leftstick_up == nil, "... a rebuilt table taken too")
  Orbit.gateSticks(input, false)
  check(input.effectiveStickBindings.leftstick_up == "up", "... and given back")
  Orbit.readPad, Orbit.enabled = nil, false
end

-- a world a mod gives a battle (Scene.setWorld, exports.registerBattleWorld): its floor about the
-- stage, its sky picture, its haze; the map's build never asked
do
  local savedLove = love
  local function texture(w, h)
    return { typeOf = function(_, t) return t == "Texture" end, getDimensions = function() return w, h end,
             setFilter = function() end, setWrap = function() end }
  end
  local meshes, wraps = {}, 0
  love = {
    graphics = {},
    timer = { getTime = function() return 1 end },
    image = { newImageData = function(w, h)
      local px = {}
      return { setPixel = function(_, x, y, r, g, b, a) px[y * w + x] = { r, g, b, a } end, px = px, w = w, h = h }
    end },
  }
  local real = {
    newMesh = function(_, list, _, usage) local m = { list = list, usage = usage, v = {}, sets = 0,
      setTexture = function(self, t) self.tex = t end,
      setVertex = function(self, i, ...) self.v[i] = { ... }; self.sets = self.sets + 1 end }
      meshes[#meshes + 1] = m; return m end,
    newImage = function(data) local t = texture(data.w or 1, data.h or 1); t.data = data
      t.setWrap = function() wraps = wraps + 1 end; return t end,
    -- (no canvases here: the shadows are left out)
    newCanvas = function() error("no canvas") end,
  }
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, Render = Render, Stage = Stage, Cells = Cells,
    hd = { real = real, stats = {} } })
  Scene.enabled = true
  local sky = texture(256, 160)
  check(Scene.setWorld("max_raids_ultra_blue", { sky = sky, ground = { 0.2, 0.5, 0.6 }, haze = { 0.6, 0.8, 0.85 } }),
    "a mod's world: registered by its terrain key")
  local ok, why = Scene.setWorld("x", { sky = {}, ground = { 0, 0, 0 }, haze = { 0, 0, 0 } })
  check(ok == false and why:find("sky"), "... a sky that is no Image refused (" .. tostring(why) .. ")")
  ok, why = Scene.setWorld("x", { sky = sky, ground = { 0, 0, 0 } })
  check(ok == false and why:find("haze"), "... no haze refused")
  ok, why = Scene.setWorld("x", { sky = sky, ground = "teal", haze = { 0, 0, 0 } })
  check(ok == false and why:find("ground"), "... a ground neither a colour nor an Image refused")
  check(Scene.setWorld(7, {}) == false and Scene.worlds.x == nil, "... a key that is no string refused; nothing kept")
  check(Scene.setWorld("x", { sky = sky, ground = { 2, -1, 0.5 }, haze = { 0, 0, 0 }, light = { 1, 0.9, 0.9 } })
    and Scene.worlds.x.ground[1] == 1 and Scene.worlds.x.ground[2] == 0 and Scene.worlds.x.tint[2] == 0.9,
    "... colours clamped to 0..1, the light kept as the floor's tint")
  check(Scene.setWorld("x", nil) and Scene.worlds.x == nil, "... a nil spec takes it away")
  local st = {}
  local s = Scene.forBattle(st, "max_raids_ultra_blue", sky)
  check(s and s.world == Scene.worlds.max_raids_ultra_blue and #s.meshes == 1 and s.meshes[1].layer == "world",
    "a battle on that key: the mod's world, one floor mesh")
  if s then
    local list, lo, hi = meshes[#meshes].list, math.huge, -math.huge
    local flat = true
    for _, v in ipairs(list) do
      if v[2] ~= 0 then flat = false end
      lo, hi = math.min(lo, v[1], v[3]), math.max(hi, v[1], v[3])
    end
    check(flat and lo == -Scene.WORLD_REACH and hi == Scene.WORLD_REACH, "... the floor flat, " ..
      Scene.WORLD_REACH .. " tiles every way about the stage")
    local px = s.meshes[1].image.data.px
    local c = px[0]
    check(c and math.abs(c[1] / 0.2 - c[3] / 0.6) < 1e-9 and math.abs(c[1] / 0.2 - 1) <= Scene.WORLD_GRAIN,
      "... its art the ground's colour in soft streaks")
    check(s.to.tx == 0 and s.to.tz == 0 and s.to.pitch == Camera.STAGE_PITCH and s.from.pitch == Camera.FIELD_PITCH,
      "... the camera at the battle's own pose, gliding down from overhead")
    Scene.step(s, -240)
    local sliding = s.landed
    Scene.step(s, 0)
    check(sliding == false and s.landed == true, "... its sides sliding in, then landed")
    Scene.step(s, -8)
    check(s.landed == true, "... for good")
    -- the battlers' shadows: one only under a Pokemon that is out, or a trainer standing there
    local timer0, now = love.timer, 0
    love.timer = { getTime = function() return now end }
    local p = { [0] = { visible = true, oy = 0 }, { visible = true, oy = 0 } }
    local anim = { _present = p, _stage = { trainer = { player = {}, enemy = {} } } }
    local fight = { player = { mon = { hp = 9 } }, enemy = { mon = { hp = 0 } } }
    local function later(sec)
      for _ = 1, sec * 50 do now = now + 0.02; Scene.shades(s, anim, fight) end
      return s.shade
    end
    local sh = Scene.shades(s, anim, fight)
    check(sh[0] == 1 and sh[1] == 1 and sh[3] == 0 and sh.enemy == 1, "... a shadow under each Pokemon out, a foe being hit too")
    p[1].oy = 8
    sh = later(0.06)
    check(sh[1] > 0.4 and sh[1] < 0.8 and sh[0] == 1, "... a foe sinking away knocked out: its shadow fading")
    p[1].visible, p[1].oy = false, 0
    sh = later(1)
    check(sh[1] == 0 and sh.enemy == 0 and sh.player == 1, "... gone once it has fainted")
    anim._stage.trainer.enemy = { visible = true, ox = 40 }
    check(later(1).enemy == 0, "... none while its trainer walks back on")
    anim._stage.trainer.enemy.ox = 0
    check(later(1).enemy == 1, "... there while they stand")
    anim._stage.trainer.enemy.visible = false
    check(later(1).enemy == 0, "... and none once they have left")
    p[1].visible = true
    check(later(1).enemy == 1, "... back under the next Pokemon out")
    love.timer = timer0
    check(s.dissolve == Scene.WORLD_DISSOLVE and s.haze[2] == 0.8 and s.shadows ~= nil,
      "... dissolving into its sky, hazing into its haze, the battlers' shadows kept")
    check(Scene.forBattle(st, "max_raids_ultra_blue", sky) == s, "... built once a battle")
  end
  local before = #meshes
  check(Scene.forBattle({}, "grass", sky) == nil and #meshes == before, "another key: the map's build, never the world's")
  -- the floor's dissolve as the camera sees it: the foe's feet on solid floor, the canvas's top
  -- row past it (the sky shows there)
  local rest = Camera.pose(0, 0)
  local function depthAt(u, v)
    local x, z = Camera.ground(rest, u, v)
    return select(3, Camera.view(rest, x, 0, z))
  end
  local D = Scene.WORLD_DISSOLVE
  check(depthAt(176, 70) < D[1] * rest.dist and depthAt(120, 0) > D[2] * rest.dist * 0.95,
    "... at rest the foe's feet on solid floor, the top row into the sky")
  -- the sky picture over the canvas: covering it, turning with the yaw, mirrored side by side
  local draws = {}
  local G = { setShader = function() end, setDepthMode = function() end, setColor = function() end,
    draw = function(_, x, y, _, kx, ky) draws[#draws + 1] = { x = x, y = y, kx = kx, ky = ky } end }
  local proj = Camera.screenProjection(0, 0, 4, 4)
  local scene = { skyImage = sky, to = rest }
  Render.skyPicture(G, scene, rest, proj, 960, 640)
  local d = draws[1]
  check(#draws == 1 and d.kx == d.ky and d.x <= 0 and d.x + 256 * d.kx >= 960 and d.y <= 0
    and d.y + 160 * d.ky >= 640, "the sky picture: one copy covering the canvas at rest")
  draws = {}
  Render.skyPicture(G, scene, Camera.pose(0, 0, nil, nil, nil, math.rad(40)), proj, 960, 640)
  local mirrored = false
  for _, e in ipairs(draws) do if e.kx < 0 then mirrored = true end end
  check(#draws >= 2 and mirrored, "... turned 40 degrees: it slides, a mirrored copy beside it")
  draws = {}
  Render.skyPicture(G, scene, Camera.pose(0, 0, math.rad(5)), proj, 960, 640)
  d = draws[1]
  check(d and d.y <= 0 and d.y + 160 * d.ky >= 640, "... tilted up: it falls, never leaving a gap")

  -- its props: cards standing on the floor, x across and z away from the camera from the battle's
  -- middle, h tall, facing the camera as it turns; a soft shadow under each that asks for one
  local palm, rock = texture(64, 128), texture(100, 50)
  local base = { sky = sky, ground = { 0.2, 0.5, 0.6 }, haze = { 0.6, 0.8, 0.85 } }
  local function with(fields)
    local t = {}
    for k, v in pairs(base) do t[k] = v end
    for k, v in pairs(fields) do t[k] = v end
    return t
  end
  ok, why = Scene.setWorld("p", with({ props = { { image = {}, x = 0, z = 3, h = 2 } } }))
  check(ok == false and why:find("props%[1%]%.image"), "props: one with no Image refused (" .. tostring(why) .. ")")
  ok, why = Scene.setWorld("p", with({ props = { { image = palm, x = 0, z = Scene.WORLD_REACH + 1, h = 2 } } }))
  check(ok == false and why:find("within"), "... one past the floor's reach refused")
  ok, why = Scene.setWorld("p", with({ props = { { image = palm, x = 0, z = 3, h = 0 } } }))
  check(ok == false and why:find("%.h"), "... one with no height refused")
  local many = {}
  for i = 1, Scene.WORLD_PROPS_MAX + 1 do many[i] = { image = palm, x = 0, z = 3, h = 1 } end
  ok, why = Scene.setWorld("p", with({ props = many }))
  check(ok == false and why:find("at most"), "... more than " .. Scene.WORLD_PROPS_MAX .. " refused")
  ok, why = Scene.setWorld("p", with({ wallpaper = "big" }))
  check(ok == false and why:find("wallpaper"), "... a wallpaper that is no Image refused")
  check(Scene.setWorld("p", with({ props = {
    { image = palm, x = -3, z = 4, h = 3 }, { image = palm, x = 3, z = 5, h = 2.5 },
    { image = rock, x = 0, z = 8, h = 1, shadow = false } } })), "... three props on two pictures kept")
  check(Scene.worlds.p.props[1].z == -4, "... z away from the camera: the world's north")
  local s2 = Scene.forBattle({}, "p", sky)
  local layers = {}
  for i, m in ipairs(s2 and s2.meshes or {}) do layers[i] = m.layer end
  check(s2 and table.concat(layers, " ") == "world propShadows props props" and s2.cards == 3,
    "... built: the floor, the shadows, a card mesh a picture (" .. table.concat(layers, " ") .. ")")
  if s2 then
    local sm, pm = s2.meshes[2].mesh, s2.meshes[3]
    check(#sm.list == 12 and sm.list[1][2] > 0 and sm.list[1][2] < 0.05,
      "... two shadows (the rock asked for none), flat just over the floor")
    local a0 = s2.meshes[2].image.data.px[32 * 64 + 32][4]
    local a1 = s2.meshes[2].image.data.px[0][4]
    check(a0 and a1 and a0 > 0.9 * Scene.SHADOW_ALPHA and a1 == 0, "... the shadow soft: darkest in its middle, none at its rim")
    check(pm.mesh.usage == "dynamic" and pm.src == palm and pm.mesh.tex == palm and #pm.cards == 2,
      "... the palm's two cards in one mesh, drawn from its picture until our copy is made")
    -- at rest: its foot on the floor at its spot, its top h up, leant back away from the camera, as
    -- wide as its picture is for its length
    local v = pm.mesh.v
    local L = Scene.WORLD_PROP_LEAN
    local len = 3 / math.cos(L)
    local function near(x, y) return math.abs(x - y) < 1e-6 end
    check(near(v[3][1], -3 + len * 0.5 / 2) and v[3][2] == 0 and near(v[3][3], -4) and near(v[6][1], -3 - len * 0.5 / 2)
      and near(v[1][2], 3) and near(v[1][3], -4 - 3 * math.tan(L)) and v[1][4] == 0 and v[1][5] == 0,
      "... a card at rest: foot at (x, -z), top h up and leant back, its picture's width for its length")
    local sets = pm.mesh.sets
    Render.faceCards(pm, Camera, Camera.pose(0, 0))
    check(pm.mesh.sets == sets, "... not set again while the camera has not turned")
    Render.faceCards(pm, Camera, Camera.pose(0, 0, nil, nil, nil, math.rad(90)))
    check(pm.mesh.sets == sets + 12 and near(v[3][1], -3) and near(v[3][3], -4 - len * 0.5 / 2),
      "... turned 90 degrees (its right the world's north): the card turned to face it")
    check(s2.propFog == Scene.WORLD_PROP_FOG and s2.propMist == Scene.WORLD_PROP_MIST
      and s2.dissolve == Scene.WORLD_DISSOLVE,
      "... the props hazing their own way, their feet misted past the floor, the floor dissolving as ever")
  end
  -- the wallpaper: our copy, larger, drawn when Battle Scene is off (none without a canvas)
  check(Scene.wallpaperFor("p") == nil and Scene.wallpaperFor(nil) == nil, "a world with no wallpaper: none")
  local big = texture(1024, 640)
  check(Scene.setWorld("w", with({ wallpaper = big })) and Scene.wallpaperFor("w") == nil
    and Scene.worlds.w.art.wallpaper == false, "... one we could not copy (no canvas here): none, not asked again")
  local blend
  local okCanvas = {
    newImageData = function() return { w = 1024, h = 640 } end, release = function() end,
  }
  real.newCanvas = function() return okCanvas end
  for _, n in ipairs({ "push", "pop", "setCanvas", "origin", "setScissor", "setShader", "setDepthMode", "clear",
                       "setColor", "draw" }) do real[n] = real[n] or function() end end
  real.setBlendMode = function(a, b) blend = a .. "/" .. b end
  Scene.worlds.w.art.wallpaper = nil
  local wp = Scene.wallpaperFor("w")
  check(wp and wp ~= big and wp.data.w == 1024 and blend == "replace/premultiplied" and Scene.wallpaperFor("w") == wp,
    "... with one: our copy, exact (straight alpha kept), made once")
  real.newCanvas = function() error("no canvas") end
  love = savedLove
end

-- the stages worked out ahead (src/scene/stages.lua): a table as tools/stage_pack.py packs one
do
  local Stages = dofile("src/scene/stages.lua")({ decompress = function(b) return (b:gsub("^Z", "")) end })
  local function le(n, v)
    local s = {}
    for i = 1, n do s[i] = string.char(v % 256); v = math.floor(v / 256) end
    return table.concat(s)
  end
  local function s16(v) return le(2, v < 0 and v + 65536 or v) end
  -- (the records in columns, a many-byte number's in byte planes)
  local function columns(recs)
    local planes = {}
    local function put(c, bytes)
      for k = 1, #bytes do
        local p = c + k - 1
        planes[p] = (planes[p] or "") .. bytes:sub(k, k)
      end
    end
    for _, r in ipairs(recs) do
      put(1, le(4, r[1])); put(5, string.char(r[2] % 256)); put(6, string.char(r[3] % 256))
      put(7, string.char(r[4])); put(8, s16(r[5] * 256)); put(10, s16(r[6] * 256))
    end
    return le(4, #recs) .. table.concat(planes)
  end
  local fp = Stages.fingerprint("grid", "pair")
  -- (two layouts, width 10 and 4, the room's map setting two cells as it loads; keys sorted: cell
  -- * 32 + player kind * 5 + enemy kind)
  local K = Stages.KIND
  local head = "WVST" .. string.char(2) .. le(2, 2)
    .. string.char(5) .. "ROUTE" .. le(4, fp) .. le(2, 10) .. le(4, 0) .. le(4, 3) .. le(2, 0)
    .. string.char(4) .. "ROOM" .. le(4, 7) .. le(2, 4) .. le(4, 3) .. le(4, 1) .. le(2, 2)
    .. le(4, 1 * 4 + 3) .. le(2, 0) .. le(4, 2 * 4 + 0) .. le(2, 1023)
  local body = columns({
    { (2 * 10 + 3) * 32 + K.grass * 5 + K.grass, -3, 6, 3, 1.25, 0.5 },
    { (2 * 10 + 3) * 32 + K.grass * 5 + K.water, 0, 0, 255, 0, 0 },
    { (5 * 10 + 1) * 32 + K.water * 5 + K.water, 2, -1, 2, -0.5, -2 },
    { (1 * 4 + 2) * 32 + K.floor * 5 + K.floor, 1, 1, 3, 0, 0 },
  })
  check(Stages.load("Z" .. head .. body) == true and Stages.loaded(), "stage table: read (through its decompress)")
  local r = Stages.lookup("ROUTE", 3, 2, "grass", "grass")
  check(r and r.dx == -3 and r.dz == 6 and r.tier == 3 and r.ty == 1.25 and r.frameH == 0.5,
    "... a cell's stage, negatives and fractions as packed")
  check(Stages.lookup("ROUTE", 3, 2, "grass", "water") == false, "... a stage the search found none for: false")
  r = Stages.lookup("ROUTE", 1, 5, "water", "water")
  check(r and r.dx == 2 and r.dz == -1 and r.ty == -0.5 and r.frameH == -2, "... the last of a layout's records")
  r = Stages.lookup("ROOM", 2, 1, "floor", "floor")
  check(r and r.dx == 1 and r.dz == 1, "... another layout's, its own width")
  check(Stages.lookup("ROUTE", 3, 2, "sand", "grass") == nil and Stages.lookup("ROUTE", 4, 2, "grass", "grass") == nil
    and Stages.lookup("CAVE", 0, 0, "floor", "floor") == nil and Stages.lookup("ROUTE", 3, 2, "lava", "grass") == nil,
    "... nothing it has: nil (the search)")
  check(Stages.setAt("ROOM", 3, 1) == 0 and Stages.setAt("ROOM", 0, 2) == 1023 and Stages.setAt("ROOM", 1, 1) == nil
    and Stages.setAt("ROUTE", 3, 2) == nil and Stages.setAt("CAVE", 0, 0) == nil,
    "... the cells a map's scripts set as it loads, as the stages saw them (metatile 0 too)")
  check(Stages.knows("ROUTE", fp) and not Stages.knows("ROUTE", fp + 1) and not Stages.knows("CAVE", fp),
    "... a layout's stages held only where it is as the table's")
  check(Stages.fingerprint("grid", "pair") == fp and Stages.fingerprint("grie", "pair") ~= fp and fp >= 0,
    "... its fingerprint: the same for the same layout")
  check(Stages.load(head:gsub("^WVST.", "WVST\1") .. body) == false and not Stages.loaded()
    and Stages.lookup("ROUTE", 3, 2, "grass", "grass") == nil, "... another version's: none read")
  check(Stages.load(nil) == false and Stages.load("garbage") == false and Stages.load(head .. le(4, 4)) == false,
    "... no table, no table's bytes, or a table cut short: none")
end

-- a model's texture a cell at a time (Buildings.cellPixels): as texPixels has it there, off the
-- image data or the texture's numbers; Buildings.find's tick after each cell
do
  local Buildings = dofile("src/scene/buildings.lua")
  local W, H = 32, 16
  local data = { getWidth = function() return W end, getHeight = function() return H end,
                 getPixel = function(_, x, y) return x / 64, y / 64, (x + y) / 128, (x + y) % 2 end }
  local md = { _data = data }
  local whole = Buildings.texPixels({ _data = data })
  local px = Buildings.cellPixels(md, 1, 0)
  local same = #px == 1024
  for y = 0, 15 do
    for x = 0, 15 do
      local o, q = (y * 16 + x) * 4, (y * W + 16 + x) * 4
      for k = 1, 4 do if px[o + k] ~= whole.px[q + k] then same = false end end
    end
  end
  check(same and md.texPx == nil, "a model's cell read off its image data as texPixels has it, the whole never kept")
  check(Buildings.cellPixels(md, 1, 0) == px, "... kept a cell at a time")
  local past = Buildings.cellPixels(md, 2, 0)
  check(past[4] == 0 and past[1024] == 0, "... past the texture: clear")
  local art = { _data = data, texPx = { w = W, h = H, px = whole.px } }
  local fromArt = Buildings.cellPixels(art, 1, 0)
  check(fromArt[5] == px[5] and fromArt[1023] == px[1023], "... or off the texture's numbers where the model has them")
  local rows = {}
  for j = 0, 1 do
    rows[j] = {}
    for i = 0, 2 do rows[j][i] = { cx = i, cy = j, mid = 5, pair = "general__a" } end
  end
  local g = { w = 3, h = 2, rows = rows, at = function(x, y) return rows[y] and rows[y][x] end }
  local ticks = 0
  Buildings.find(g, {}, nil, nil, nil, function() ticks = ticks + 1 end)
  check(ticks == 6, "Buildings.find: its tick called after each cell (" .. ticks .. ")")
end

-- a battle's world built through its transition (Scene.preStep, a slice a frame), finished as the
-- battle asks for it, or dropped
do
  local saved = {}
  local names = { "src.core.game3.battle_transition", "src.core.game3.player", "src.core.game3.runtime" }
  for _, n in ipairs(names) do saved[n] = package.loaded[n] end
  local BT = { on = false, _opts = { wild = true } }
  function BT.isActive() return BT.on end
  local Player = { cellX = 4, cellY = 7, facing = "up" }
  package.loaded["src.core.game3.battle_transition"] = BT
  package.loaded["src.core.game3.player"] = Player
  package.loaded["src.core.game3.runtime"] = { getSession = function() return { map = "ROUTE" } end }
  local stats = {}
  local savedLove = love
  love = { timer = { getTime = os.clock } }
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = stats } })
  Scene.enabled = true
  check(Scene.preStep() == false and Scene._ahead() == nil, "no transition: no build ahead (the warm-up's frame)")
  BT.on = true
  Scene.noAhead = true
  check(Scene.preStep() == true and Scene._ahead() == nil, "... Scene.noAhead: none, the warm-up still waits")
  Scene.noAhead = nil
  Scene.preWanted = function() return false end
  check(Scene.preStep() == true and Scene._ahead() == nil, "... none where another mod draws the battle (preWanted)")
  Scene.preWanted = nil
  check(Scene.preStep() == true and Scene._ahead() and Scene._ahead().at == "ROUTE:4:7:up:false"
    and Scene._ahead().frames == 1, "... one started for the transition, where the player stands")
  local p = Scene._ahead()
  Scene.preStep()
  check(Scene._ahead() == p, "... the same transition: the same build")
  BT._opts = { wild = true }
  Scene.preStep()
  check(Scene._ahead() ~= p, "... another transition: another build")
  -- (no engine map here: the build finds none, and the battle builds as it would have)
  Player.cellX = 5
  Scene.forBattle({}, nil, nil)
  check(Scene._ahead() == nil and stats.sceneAhead == "dropped: moved", "... dropped when the player stands elsewhere")
  Player.cellX = 4
  Scene.preStep()
  Scene.forBattle({}, nil, nil)
  check(stats.sceneAhead and stats.sceneAhead:find("^dropped: ") and stats.scene == "no map",
    "... a build that made nothing: dropped, the battle built as ever (" .. tostring(stats.sceneAhead) .. ")")
  Scene.preStep()
  Scene.forBattle({}, nil, nil, true)
  check(stats.sceneAhead == "dropped: stage-only", "... never for a stage-only battle (another mod's world)")
  BT.on = false
  Scene.preStep()
  check(Scene._ahead() == nil, "... none kept past the battle")
  Scene.introAt = os.clock()
  check(Scene.preStep() == true, "the battle's swoop drawn just now: the warm-up still waits")
  Scene.introAt = os.clock() - Scene.INTRO_HOLD - 1
  check(Scene.preStep() == false, "... and goes on once it is over")
  Scene.introAt = nil
  for _, n in ipairs(names) do package.loaded[n] = saved[n] end
  love = savedLove
end

-- -------------------------------------------------------------------- battle spots
do
  local Spots = dofile("src/scene/spots.lua")()
  local text = table.concat({
    "WVSP 1",
    "L LAYOUT_A 40 30",
    "P land 10 10 0 -3 0 3 160 10.5 10.5 1a2b",
    "P land 30 20 1 -3 0 3 160 30.5 20.5 3c4d",
    "P fish 12 25 0 -4 0 2 160 12.5 25.5 5e6f",
    "L LAYOUT_B 10 10",
    "P land 5 5 0 -3 0 3 160 5.5 5.5 7a8b",
    "L LAYOUT_D 40 10",
    "P land 5 5 0 -3 0 3 160 5.5 5.5 7a8b H",
    "P land 30 5 0 -3 0 3 160 30.5 5.5 7a8b",
    "P surf 8 5 0 -3 0 3 160 8.5 5.5 7a8b H",
    "L LAYOUT_E 40 10",
    "P land 5 5 0 -3 0 3 160 5.5 5.5 7a8b P",
    "P land 30 5 0 -3 0 3 160 30.5 5.5 7a8b",
  }, "\n")
  local t = Spots.read(text)
  check(t and t.layouts.LAYOUT_A and #t.layouts.LAYOUT_A.spots == 3 and #t.layouts.LAYOUT_B.spots == 1,
    "spots: a file reads into its layouts")
  local s = t.layouts.LAYOUT_A.spots[2]
  check(s.class == "land" and s.x == 30 and s.dz == -3 and s.frameH == 160 and s.hash == "3c4d",
    "...every field of a spot")
  check(Spots.read("WVSP 9\n") == nil and Spots.read(nil) == nil, "...another version or no file: no table")
  check(Spots.nearest(t, "LAYOUT_A", "land", 12, 11) == t.layouts.LAYOUT_A.spots[1], "the nearest spot of the class")
  check(Spots.nearest(t, "LAYOUT_A", "land", 27, 18) == t.layouts.LAYOUT_A.spots[2], "...the other one nearer it")
  check(Spots.nearest(t, "LAYOUT_A", "fish", 12, 11) == t.layouts.LAYOUT_A.spots[3], "...of its class only")
  check(Spots.nearest(t, "LAYOUT_A", "surf", 12, 11) == nil, "...none of the class: searched live")
  check(Spots.nearest(t, "LAYOUT_A", "land", 10 + Spots.REACH + 2, 10) == nil
    or Spots.nearest(t, "LAYOUT_A", "land", 10 + Spots.REACH + 2, 10) ~= t.layouts.LAYOUT_A.spots[1],
    "...one out of reach is not used")
  check(Spots.nearest(t, "LAYOUT_B", "land", 5 + Spots.REACH + 1, 5) == nil, "...out of every spot's reach: none")
  check(Spots.nearest(t, "LAYOUT_C", "land", 1, 1) == nil, "...a map with no spots: none")
  -- (another mod's world, `far`: no search of its own there)
  local D = t.layouts.LAYOUT_D.spots
  check(Spots.nearest(t, "LAYOUT_B", "land", 5 + Spots.REACH + 1, 5, true) == t.layouts.LAYOUT_B.spots[1],
    "...another mod's world: however far it is")
  check(D[1].hidden == true and D[2].hidden == nil and Spots.nearest(t, "LAYOUT_D", "land", 5, 5) == D[1],
    "...one its world hides a Pokemon at: ours as any")
  check(Spots.nearest(t, "LAYOUT_D", "land", 5, 5, true) == D[2], "...there the next clear one")
  check(Spots.nearest(t, "LAYOUT_D", "surf", 8, 5, true) == D[3], "...or it, with no other")
  local E = t.layouts.LAYOUT_E.spots
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5, true, true) == E[2], "...outdoors good ground further off before poor near")
  E[2].pfx = 5.5 + Spots.ROAM + 1
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5, true, true) == E[1], "...but not the far end of a long route")
  E[2].pfx = 30.5
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5, true) == E[1] and Spots.nearest(t, "LAYOUT_E", "land", 5, 5) == E[1],
    "...a room's nearest, and our own world's, as ever")
  check(Spots.classOf({ player = "grass", enemy = "grass" }) == "land" and Spots.classOf({ enemy = "water" }) == "fish"
    and Spots.classOf({ enemy = "water" }, true) == "surf", "a battle's class from its want")
  local mids = { [0] = { [0] = 1, 2 }, { [0] = 3, 4 } }
  local function midAt(i, j) return mids[j][i] end
  local h1 = Spots.hashWith(2, 2, midAt)
  check(h1 == Spots.hashWith(2, 2, midAt), "a window's hash is the same for the same cells")
  mids[1][1] = 5
  check(h1 ~= Spots.hashWith(2, 2, midAt), "...and changes when a cell does (a script set a tile)")
  check(Spots.hashWith(2, 2, function() return nil end) ~= Spots.hashWith(2, 2, function() return 0 end),
    "...no tile is not tile 0")

  -- want "clear": both on open ground, not in the grass beside it
  local map = field(60, 60, "g")
  for y = 1, 60 do map[y] = string.rep("g", 34) .. string.rep(".", 26) end
  local grid = Cells.build(fakeEnv(map), 0, 0, 60, 60)
  local best = Stage.search(Camera, grid, { player = { cx = 34, cy = 40 }, want = { player = "clear", enemy = "clear" },
    feet = FEET, sprites = SPRITES })
  local a = best and grid.at(math.floor(best.feet.player[1]), math.floor(best.feet.player[2]))
  local e = best and grid.at(math.floor(best.feet.enemy[1]), math.floor(best.feet.enemy[2]))
  check(a and e and a.kind ~= "grass" and e.kind ~= "grass", "want clear: both Pokemon off the grass ("
    .. tostring(a and a.kind) .. ", " .. tostring(e and e.kind) .. ")")
  local grassy = Stage.search(Camera, grid, { player = { cx = 34, cy = 40 }, want = { player = "grass", enemy = "grass" },
    feet = FEET, sprites = SPRITES })
  local ga = grassy and grid.at(math.floor(grassy.feet.player[1]), math.floor(grassy.feet.player[2]))
  check(ga and ga.kind == "grass", "...where want grass keeps them in it")
end

do
  -- a battle at a spot gets its own copy of the scene kept there: its swoop from the start, its
  -- camera and look its own, the built world (grid, meshes) shared
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = {} } })
  local grid = {}
  local scene = { progress = 1, frames = 40, key = "old", projKept = {}, poseKept = {}, look = {}, grid = grid,
    hazeOff = true, haze = { 1, 1, 1 } }
  local c = Scene._keptK.copy({ scene = scene, spot = {} }, "new", nil)
  check(c ~= scene and c.progress == 0 and c.frames == 0 and c.key == "new" and c.keptCopy == true,
    "kept scene: a battle's copy starts its swoop afresh")
  check(c.projKept == nil and c.poseKept == nil and c.look == nil and c.grid == grid,
    "...its camera its own, the world shared")
  check(c.haze ~= scene.haze and type(c.haze) == "table", "...a haze off the battle's own wallpaper where the map has none")
  check(scene.progress == 1 and scene.projKept ~= nil and scene.look ~= nil, "...the kept scene untouched")
end

do
  -- the rooms just built let go of once the cache keeps them, once a session
  local released, kept = 0, true
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = {} },
    World = { releaseArt = function() released = released + 1 end } })
  Scene.cacheModels = true
  Scene.modelCache = { exists = function(n) return kept and n == "rooms.index" end }
  local function st(t) t.errors = t.errors or {}; return t end
  kept = false
  check(not Scene._releaseRooms(st({ done = true })), "rooms built but not on disk: held")
  kept = true
  check(not Scene._releaseRooms(st({})), "...nor while they are being built")
  check(not Scene._releaseRooms(st({ done = true, cached = true })), "...nor those read off the cache")
  check(not Scene._releaseRooms(st({ done = true, errors = { "x" } })), "...nor with an error")
  check(Scene._releaseRooms(st({ done = true })) and released == 1, "built and kept: let go of, the art with them")
  check(not Scene._releaseRooms(st({ done = true })) and released == 1, "...once a session")
end
do
  -- the garbage of what is built ahead: collected near the engine's ceiling only, in full only
  -- behind a black screen and once enough is made
  local G3 = { GC_CEILING_KB = 1e9 }
  local was = package.loaded["src.core.Game3"]
  package.loaded["src.core.Game3"] = G3
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = {} } })
  check(not Scene._tidy() and not Scene._tidyHidden("warp"), "tidy: far from the ceiling, nothing")
  G3.GC_CEILING_KB = collectgarbage("count")
  check(Scene._tidy() == true, "...near it, a little")
  for _ = 1, 1e5 do if G3._gcNextKB then break end Scene._tidy() end
  check(G3._gcNextKB and G3._gcNextKB >= G3.GC_CEILING_KB, "...a cycle done: the ceiling as the engine sets it")
  G3.GC_CEILING_KB, G3._gcNextKB, Scene.TIDY_NEW_KB = collectgarbage("count"), nil, 0
  check(not Scene._tidyHidden("connection") and not Scene._tidyHidden(nil), "...in full never across a border")
  check(Scene._tidyHidden("warp") == true, "...but through a door")
  Scene.TIDY_NEW_KB = 1e9
  check(not Scene._tidyHidden("warp"), "...and not again until enough is made")
  package.loaded["src.core.Game3"] = was
end
do
  -- a cached model read a piece at a time (a build run a slice a frame): the same table as read
  -- whole, cut between two triangles however small the pieces
  local Scene = dofile("src/scene/init.lua")({ Camera = Camera, hd = { real = {}, stats = {} } })
  local parts = { "return {primaryOnly=false,texW=4,texH=2,core={{0,1},{2,3},},tris={" }
  for i = 1, 40 do
    parts[#parts + 1] = ("{{%d,0.5,-1,0.25,1},{%d,1,2,0,0},{3,%d,4,1,0.5},shade=%g},"):format(i, -i, i * 2, i / 40)
  end
  parts[#parts + 1] = "},live={pair=\"a/b\",mid=7,frames=2,texels={1,0.5,}}}"
  local src = table.concat(parts)
  local whole = assert(load(src))()
  local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
  end
  for _, piece in ipairs({ 1, 50, 300, 1e9 }) do
    Scene.MODEL_PIECE = piece
    local md = Scene._modelInPieces(src)
    check(md and #md.tris == 40 and same(md, whole), "model in pieces of " .. piece .. ": the same table as read whole")
  end
  check(Scene._modelInPieces("return {texW=1}") == nil, "...a source not as written: nil, read whole")
end

print(("%d/%d checks passed (battle scene)"):format(passed, passed + failed))
if failed > 0 then os.exit(1) end
