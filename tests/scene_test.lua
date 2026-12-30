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

-- the strict check (Stage.tier): both feet on ground they could stand on, nothing between
do
  local function flat(w, h)
    local g = { w = w, h = h, rows = {} }
    for j = 0, h - 1 do
      g.rows[j] = {}
      for i = 0, w - 1 do g.rows[j][i] = { cx = i, cy = j, kind = "floor" } end
    end
    g.at = function(x, y) local r = g.rows[y]; return r and r[x] end
    return g
  end
  -- (a blocked run `n` cells tall, its southern cell at (x, y))
  local function wall(g, x, y, n)
    for k = 0, (n or 1) - 1 do
      local c = g.at(x, y - k)
      c.kind, c.up, c.base = "blocked", k, y
    end
  end
  local opts = { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES, want = {} }
  local g = flat(40, 40)
  local open = Stage.search(Camera, g, opts)
  check(open.tier == 3 and open.moved == 0, "open ground: fair where it starts")
  local pf = { math.floor(open.feet.player[1]), math.floor(open.feet.player[2]) }
  local ef = { math.floor(open.feet.enemy[1]), math.floor(open.feet.enemy[2]) }
  local off = { open.feet.player[1] - open.tx, open.feet.player[2] - open.tz, open.feet.enemy[1] - open.tx,
    open.feet.enemy[2] - open.tz }
  local function tierOf(grid, feet, spots) return (Stage.tier(Camera, grid, open.tx, open.tz, off, {}, SPRITES, feet, spots)) end
  local function onFair(grid, b)
    local a, e = grid.at(math.floor(b.feet.player[1]), math.floor(b.feet.player[2])),
      grid.at(math.floor(b.feet.enemy[1]), math.floor(b.feet.enemy[2]))
    return b.tier == 3 and a.kind == "floor" and e.kind == "floor"
  end
  -- the foe's cell blocked, every cell round it as well
  for y = ef[2] - 1, ef[2] + 1 do for x = ef[1] - 1, ef[1] + 1 do wall(g, x, y) end end
  check(tierOf(g) == 0, "the foe in a wall: not fair there")
  local moved = Stage.search(Camera, g, opts)
  check(onFair(g, moved) and moved.moved > 0, "...the stage moves to where both stand on the ground (" ..
    tostring(moved.moved) .. " tiles)")
  -- a fence between the two (a blocked line one cell wide, east to west)
  local g3 = flat(40, 40)
  local midY = math.floor((open.feet.player[2] + open.feet.enemy[2]) / 2)
  for x = 0, 39 do g3.at(x, midY).kind = "blocked" end
  check(tierOf(g3) == 2, "a fence between the two: tier 2 (both stand fair, seen)")
  check(onFair(g3, Stage.search(Camera, g3, opts)), "...the stage moves so nothing stands between them")
  -- a water battle: both on water
  local g4 = flat(40, 40)
  for j = 0, 39 do for i = 0, 39 do g4.rows[j][i].kind = j < 22 and "water" or "floor" end end
  local wet = Stage.search(Camera, g4, { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES,
    want = { player = "water", enemy = "water" } })
  local wp = g4.at(math.floor(wet.feet.player[1]), math.floor(wet.feet.player[2]))
  check(wet.tier == 3 and wp.kind == "water", "a water battle: both sides on the water")
  -- nowhere fair: the best of a lower tier
  local g5 = flat(40, 40)
  for j = 0, 39 do for i = 0, 39 do if (i + j) % 2 == 0 then g5.rows[j][i].kind = "blocked" end end end
  local none = Stage.search(Camera, g5, opts)
  check(none and none.tier < 3, "nowhere fair: the best score of a lower tier")
  -- a building between the camera and the battle (the camera would stand in it): the view blocked
  local g6 = flat(40, 40)
  for i = 0, 39 do wall(g6, i, pf[2] + 3, 3) end
  check(tierOf(g6) == 1, "a building just south of the battle: tier 1 (the view blocked)")
  local clear = Stage.search(Camera, g6, opts)
  check(onFair(g6, clear) and clear.moved > 0, "...the stage moves until the camera sees both sides (" ..
    tostring(clear.moved) .. " tiles)")
  -- the open floor (Emerald 3DS's StageLack): what the shot asks for, and a wall at the foe's back
  local needs = Stage.needs(Camera, FEET, SPRITES)
  check(near(needs.front, 1.30, 0.01) and near(needs.back.player, 2.05, 0.01) and near(needs.back.enemy, 3.63, 0.01),
    ("the shot asks 1.30 tiles in front per tile high, 2.05 behind ours, 3.63 behind the foe (%.2f, %.2f, %.2f)")
      :format(needs.front, needs.back.player, needs.back.enemy))
  check(open.lack == 0, "open ground: no floor short")
  local g12 = flat(40, 40)
  for i = 0, 39 do wall(g12, i, ef[2] - 1, 6) end
  local short = Stage.lack(g12, open.tx, open.tz, off, needs)
  check(short > 1, "a wall right behind the foe: floor short (" .. short .. " tiles)")
  local g12m = Stage.search(Camera, g12, opts)
  check(g12m.tier == 3 and g12m.lack == 0 and g12m.moved > 0,
    "...the stage moves the battle off the wall (" .. tostring(g12m.moved) .. " tiles)")
  -- nowhere fair (Dewford's gym: a maze of blocks, every view crossing one): a target that hides
  -- a side whole is the last taken, though nearer
  local g13 = flat(40, 40)
  for i = ef[1] - 1, ef[1] + 1 do wall(g13, i, ef[2] + 3, 3) end
  local function shares(b)
    local pose = Camera.pose(b.tx, b.tz)
    return Stage.hiddenShare(Camera, g13, pose, SPRITES.enemy, FEET.enemy, b.feet.enemy[1], b.feet.enemy[2]),
      Stage.hiddenShare(Camera, g13, pose, SPRITES.player, FEET.player, b.feet.player[1], b.feet.player[2])
  end
  check(shares(open) == 1, "(a wall hides the foe where the battle starts, from its feet up: all of it)")
  local tier0 = Stage.tier
  Stage.tier = function() return 1, "view" end
  local g13m = Stage.search(Camera, g13, opts)
  Stage.tier = tier0
  local he, hp = shares(g13m)
  check(g13m.moved > 0 and he == 0 and hp == 0,
    "nowhere fair: the stage moves to where both sides show (" .. tostring(g13m.moved) .. " tiles)")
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
  check(spots and #spots == 4 and spots[2].x > off[3] and spots[1].x < off[1],
    "(the doubles' outer spots stand outside the singles' feet)")
  local g15 = flat(40, 40)
  local ox, oz = math.floor(open.tx + spots[1].x), math.floor(open.tz + spots[1].z)
  check(ox < pf[1], "(the outer player spot stands a cell west of the singles' player)")
  wall(g15, ox, oz)
  check(tierOf(g15, FEET) == 3 and tierOf(g15, FEET, spots) == 0,
    "a block where the outer player spot stands: fair for singles, not for a double battle")
  local d15 = Stage.search(Camera, g15, { player = { cx = 20, cy = 20 }, feet = FEET, sprites = SPRITES, want = {}, spots = DS })
  local p15 = Camera.pose(d15.tx, d15.tz)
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

-- the stage search's ground kinds (Emerald 3DS's KindOf, src/scene/cells.lua)
do
  local env = {}
  check(Cells.kindOf(env, 0, 0x02) == "grass" and Cells.kindOf(env, 0, 0x03) == "grass", "tall and long grass are grass")
  check(Cells.kindOf(env, 0, 0xD1) == "floor" and Cells.kindOf({ kanto = true }, 0, 0xD1) == "grass",
    "0xD1: Hoenn's bumpy slope is plain, Kanto's Cycling Road grass is grass")
  check(Cells.kindOf(env, 0, 0x17) == "floor" and Cells.kindOf(env, 0, 0x06) == "sand", "shallow water is plain, deep sand sand")
end

-- the light (src/scene/light.lua, Emerald 3DS's BaseLightFor / FogLight / SetGrade, voxel_grade.c)
do
  local Light = dofile("src/scene/light.lua")
  local W = Light.WEATHER
  local clear = Light.light()
  check(clear.haze == 0.14 and clear.start == 1.05 and clear.ramp == 0.60, "no weather: their clear-day haze")
  check(near(clear.rgb[1], 210 / 255) and near(clear.rgb[3], 250 / 255), "...fading to their pale sky colour")
  check(Light.light(W.SUNNY).haze == 0.12, "sun: a lighter haze")
  local r = Light.range(clear, 10)
  check(near(r[1], 10.5) and near(r[2], 16.5) and r[3] == 0.14,
    "the haze starts 1.05 eye distances off and is full 0.6 further")
  local out = {}
  check(Light.light(W.SUNNY, nil, out) == out and out.haze == 0.12, "...written into the table given")
  check(near(Light.light(W.SUNNY).sun[1], 1.04), "sun: warm sun tint")
end

-- the bloom's strength (src/scene/sunfx.lua)
do
  local F = dofile("src/scene/sunfx.lua")
  check(F.bloomStrength({ bloom = 0.4 }) == 0.4 and F.bloomStrength({ bloom = 3 }) == 1 and F.bloomStrength(nil) == 0,
    "the bloom: the light's own, at most whole")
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
  W.makeFog(L.noise, function(_, _, v) lo, hi = math.min(lo, v), math.max(hi, v) end)
  check(lo == 0 and hi > 200, "the fog's wisps: clear gaps between the banks")
  local across, along = W.vectors(W.KINDS.rain.groups[1], { 0, -0.5, -0.866 }, { 1, 0, 0 }, { 0, 0.866, -0.5 })
  local v = W.KINDS.rain.groups[1].velocity
  local dot = across[1] * v[1] + across[2] * v[2] + across[3] * v[3]
  check(math.abs(dot) < 1e-6 and along[2] > 0, "a streak lies along its fall, across it as the camera sees it")
  local fa = W.vectors(W.KINDS.ash.groups[1], { 0, -0.5, -0.866 }, { 1, 0, 0 }, { 0, 0.866, -0.5 })
  check(near(fa[1], 0.12) and fa[2] == 0, "a flake turned to the camera")
end

-- the shot: the diorama's blur (src/scene/screenfx.lua)
do
  local S = dofile("src/scene/screenfx.lua")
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
  local copy = { getWidth = function() return 427 end, getHeight = function() return 240 end }
  S.diorama(G, {}, copy, 960, 540, 1)
  check(draws == 1 and writes == 1 and last.verts == 4 * 4 and last.range[2] == 24 and last.tex == copy
    and last.map[4] == 1 and last.map[6] == 4 and last.map[7] == 5,
    "the diorama's four taps: one draw of the copy")
  S.diorama(G, {}, copy, 960, 540, 1)
  check(meshes == 1 and draws == 2, "... its mesh kept from frame to frame")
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
  local id, st = BW.fieldFor("rain", 0.5, L)
  check(L.class(id) == "rain" and near(L.amount(st), 0.5), "battle rain: the field's rain at its amount")
  id, st = BW.fieldFor("sand", 1, L)
  check(id == W.SANDSTORM and near(L.amount(st), 1), "battle sand: the sandstorm")
  id = BW.fieldFor("sun", 1, L)
  check(L.class(id) == "sun", "battle sun: the field's sun")
  check(BW.fieldFor("hail", 1, L) == nil, "battle hail: nothing of the field's")
  -- the sun's and hail's light
  local clear = L.light(W.SUNNY)
  local hot = L.battle(L.light(W.SUNNY), "sun", 1)
  check(hot.sun[1] > clear.sun[1] and hot.bloom > clear.bloom, "battle sun: harsher than a sunny route")
  local cold = L.battle(L.light(), "hail", 1)
  check(cold.sun[3] > cold.sun[1] and cold.haze > clear.haze, "hail: a cold grey light")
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
-- stage, its sky picture, its haze; the map never asked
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
  local s = Scene.forBattle(st, "max_raids_ultra_blue")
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
    check(s.to.tx == 0 and s.to.tz == 0 and s.to.pitch == Camera.STAGE_PITCH,
      "... the camera at the battle's own pose")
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
    check(Scene.forBattle(st, "max_raids_ultra_blue") == s, "... built once a battle")
  end
  local before = #meshes
  check(Scene.forBattle({}, "grass") == nil and #meshes == before, "another key: never the world's")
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
  local s2 = Scene.forBattle({}, "p")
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
    "L LAYOUT_F 40 10",
    "P land 5 5 0 -3 0 3 160 5.5 5.5 7a8b M",
    "P land 30 5 0 -3 0 3 160 30.5 5.5 7a8b PM",
    "P land 20 5 0 -3 0 3 160 20.5 5.5 7a8b H",
    "L LAYOUT_E 40 10",
    "P land 5 5 0 -3 0 3 160 5.5 5.5 7a8b P",
    "P land 30 5 0 -3 0 3 160 30.5 5.5 7a8b",
    "A ONE LAYOUT_A",
    "A TWO LAYOUT_A",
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
  check(Spots.nearest(t, "LAYOUT_A", "surf", 12, 11) == nil, "...none of the class: none")
  check(Spots.nearest(t, "LAYOUT_B", "land", 500, 5) == t.layouts.LAYOUT_B.spots[1], "...however far it is")
  check(Spots.nearest(t, "LAYOUT_C", "land", 1, 1) == nil, "...a map with no spots: none")
  local D = t.layouts.LAYOUT_D.spots
  check(D[1].hidden == true and D[2].hidden == nil and Spots.nearest(t, "LAYOUT_D", "land", 5, 5) == D[2],
    "...one the world hides a Pokemon at: the next clear one")
  check(Spots.nearest(t, "LAYOUT_D", "surf", 8, 5) == D[3], "...or it, with no other")
  local F = t.layouts.LAYOUT_F.spots
  check(F[1].paper and not F[1].hidden and F[2].paper and F[2].poor and not F[3].paper,
    "...what Papermon's world hides, marked apart")
  check(Spots.nearest(t, "LAYOUT_F", "land", 5, 5, false, true) == F[3]
    and Spots.nearest(t, "LAYOUT_F", "land", 5, 5, false) == F[1], "...each world's own hidden ones left out")
  check(Spots.isHidden(F[1], true) and not Spots.isHidden(F[1]) and Spots.isHidden(F[3]) and not Spots.isHidden(F[3], true),
    "...isHidden: by the world the battle is drawn in")
  local E = t.layouts.LAYOUT_E.spots
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5, true) == E[2], "...outdoors good ground further off before poor near")
  E[2].pfx = 5.5 + Spots.ROAM + 1
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5, true) == E[1], "...but not the far end of a long route")
  E[2].pfx = 30.5
  check(Spots.nearest(t, "LAYOUT_E", "land", 5, 5) == E[1], "...a room's nearest")
  check(Spots.layoutOf(t, "B") == "LAYOUT_B" and Spots.layoutOf(t, "TWO") == "LAYOUT_A"
    and Spots.layoutOf(t, "NONE") == nil, "a map that shares another's layout reads its spots")
  check(Spots.classOf({ player = "grass", enemy = "grass" }) == "land" and Spots.classOf({ enemy = "water" }) == "fish"
    and Spots.classOf({ player = "water", enemy = "water" }) == "surf", "a battle's class from its want")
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

-- which world a battle is drawn in (src/gen3.lua's sceneFor), and an older version's leftovers
-- (src/upgrade.lua)
do
  local files, gone = {
    ["state/cache_emerald"] = "relief/v2/emerald-ab12.bin\nmodels/v8/emerald-ab12",
    ["state/cache_ruby"] = "../save.dat\nmodels/../../x",
    ["models/v8/emerald-ab12/rooms.index"] = 'R{{name="a",room="LAYOUT_LAB",x=1},{name="b",room="LAYOUT_LAB"}}',
    ["models/v8/emerald-ab12/room_LAYOUT_LAB.dat"] = "x", ["models/v8/emerald-ab12/room_LAYOUT_LAB.rgba"] = "x",
    ["models/v8/emerald-ab12/littleroot_lab.lua"] = "x", ["relief/v2/emerald-ab12.bin"] = "x",
    ["state/first_run_asked"] = "1", ["state/first_run_asked_firered"] = "1", ["keep.txt"] = "x",
  }, {}
  local mod = { id = "gen3-hd-sprites", cache = {
    read = function(_, p) return files[p] end,
    write = function() return true end,
    delete = function(_, p) gone[#gone + 1] = p; files[p] = nil end },
    read = function(_, p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end }
  local values, set = { battle_scene = "modded", scene_sizes = false }, {}
  package.loaded["src.mods.ManagerState"] = { setOption = function(_, id, k, v) set[k] = id == mod.id and v or nil end }
  local make = dofile("src/upgrade.lua")
  local function option(k, d) if values[k] == nil then return d end return values[k] end
  local U = make({ mod = mod, option = option })
  U.options({})
  check(set.battle_scene == "overworld" and set.scene_sizes == "off", "upgrade: MODDED saved as 3D, the old Off as OFF")
  values, set = { battle_scene = "classic", scene_sizes = "medium" }, {}
  U.options({})
  check(next(set) == nil, "...choices that still are left alone")
  package.loaded["src.mods.ManagerState"] = nil
  check(U.step() == false and #gone == U.PER_FRAME, "...the old 3D cache deleted a few files a frame")
  check(files["state/cache_emerald"] ~= nil, "...its record not before its files")
  local n = 0
  while not U.step() do n = n + 1; if n > 1000 then break end end
  local left = {}
  for k in pairs(files) do left[#left + 1] = k end
  check(#left == 1 and left[1] == "keep.txt", "...then all of it, nothing else (" .. table.concat(left, " ") .. ")")
  local clean = true
  for _, p in ipairs(gone) do if p:find("..", 1, true) then clean = false end end
  check(clean, "...and nothing a record cannot name")
end

print(("%d/%d checks passed (battle scene)"):format(passed, passed + failed))
if failed > 0 then os.exit(1) end
