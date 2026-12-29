-- Where the battle stands (Battle Scene: Overworld): the camera's target on the ground, chosen
-- once per battle so both Pokemon stand on open ground of the kind the battle is fought on,
-- nothing tall stands in front of either, and as little of the screen as can be is outside the
-- map.
--
-- The battle's sprites never move: the camera is placed so the world meets them. Each side's feet
-- (a canvas point) are cast onto the ground through the stage pose, which gives where its feet
-- stand relative to the target; then targets within REACH tiles of the one that puts the
-- player's Pokemon on the player's own cell are scored and the best is kept.
--
-- The search and its weights are adapted from Emerald 3DS's battle stage search
-- (3ds_port/src/voxel/voxel_battle.c, by Zallax and contributors, CC BY-NC-SA 4.0,
-- https://github.com/ZallaxDev/emerald-3ds; see LICENSE), its current version with the relief: a
-- foot on a slope (rock, stairs) and a foot at another height than the target's ground cost, and
-- the camera aims at the target's ground as high as it is (src/scene/relief.lua). Changes here:
-- one camera model for the search and the drawing, tall cells from the upright runs
-- (src/scene/cells.lua) and the buildings' models (src/scene/buildings.lua: how tall each stands
-- over its cells), and no time slicing. A cell's height (cell.liftT, tiles) and slope (cell.slope)
-- come from init.lua's relief placement.
--
-- Ours too: a strict check ranks the targets before their score does (Stage.tier). A target is
-- fair (tier 3) when each side's feet stand on a cell it could stand on in the game - in the map,
-- not a wall, nothing standing there, level and at the target's own height (else the sprite would
-- float over a drop or sink into a rise) and the battle's kind of ground (water for a water
-- battle, dry ground else) - when the camera sees both sides (no model, card, tree or rock, as the
-- occlusion score stands them, across its line to either sprite's middle, lower quarter or feet: so it
-- never stands in a building either) and when nothing stands, and no ground rises, on
-- the line between the two. Tier 2: both feet fair and seen, something between them; tier 1: both
-- feet fair, the view blocked; tier 0: not. The best-scoring target of the highest tier wins, so
-- the soft weights below only choose among the fair ones, and a spot with no fair target within
-- REACH keeps the best it has.
--
-- And Emerald 3DS 0.6.0's open floor (voxel_stage.inc, StageLack): the floor the shot asks for in
-- front of the player's Pokemon (what stands too near south of it cuts the sprite's foot off)
-- and behind each side (what rises too near north of it has its foot low across the sprite, so
-- the Pokemon looks stuck to it rather than standing before it), counted in tiles short and
-- ranked as the pulled-back view's void is: it chooses among the targets, not whether one fits.

local Stage = {}

Stage.REACH = 6
-- (tiles: indoors, where the camera pulled back for a big Pokemon would show the void past the
-- walls, the search looks this far for an open spot)
Stage.REACH_INDOOR = 6
-- indoors the void is also counted as a camera pulled back to this zoom (about the battle's
-- focus, canvas (120, 112)) would show it, each cell at `weight` of the plain view's
Stage.WIDE = { z = 0.6, fx = 120, fy = 112, weight = 0.5 }
-- (tiles: how far out the rings go when no target within REACH is fair, and how far from the
-- camera a ring's target must show only the window's cells; a maze of a room may have its open
-- floor that far off: Dewford's gym's north half, 14 to 19 tiles - Scene.SOUTH keeps them read)
Stage.FAR = 18
Stage.VIEW = 30
-- a best score below this: no stage fits (the battle keeps its wallpaper)
Stage.FLOOR = -40

local W = {
  void = -60, tall = -16, blocked = -6, waterWanted = 8, waterUnwanted = -12, waterMissing = -8,
  kind = 4, slope = -4, lift = -3,
  nVoid = -3, nTall = -1, nKind = 0.5, nWater = -0.8, nSlope = -0.4,
  -- (want "clear": open ground, a Pokemon sitting in grass the least of it - the grass hides its
  -- feet and crowds the view, Papermon's most of all: under the feet, and each neighbour)
  grass = -10, nGrass = -0.8,
  -- (and bare of anything: a sign, furniture, a model's foot under the feet or round them, or a
  -- wall or block (stood up indoors) round them; and before the foe, in the two rows in front of
  -- its feet, nothing at all - from the camera a block there rises to its feet, a Pokemon stood
  -- on Mauville's gym's entrance statue - its own column the most)
  clutter = -10, nClutter = -1.5, front = -12, frontSide = -3,
  occlude = -24, voidLow = -1.2, voidHigh = -0.5, sight = -6,
  -- (indoors: the share of the screen's lower half that walls, furniture and models between the
  -- camera and the battle cover, foreground)
  fore = -40,
  distance = -0.5,
  -- (a tile of the open floor the shot asks for, Stage.lack)
  lack = -8,
  -- (where no target is fair: the share of a side's sprite hidden from its feet up, per side
  -- (Stage.hiddenShare) - a whole one costs more than every framing fault together, so the
  -- spot that shows the most of both Pokemon, however framed, wins. The cards in front
  -- (occlude) only sum what stands at each cell's southern edge: a block two cells deep,
  -- Dewford's gym's, hid the foe whole while it counted a third of it)
  hidden = -300,
}
Stage.WEIGHTS = W
-- (tiles: how far a foot's ground may lie off the target's, and ground between the two may rise)
Stage.LEVEL = 0.25
-- (tiles: the step along the line between the feet)
Stage.STEP = 0.2
-- (how many lines of sight, from a sprite's feet up to its top, Stage.hiddenShare steps by)
Stage.HIDE_STEPS = 8
-- (the open floor, Emerald 3DS's: how many rows past a side's feet are looked over; how far up
-- a sprite, as a share of it from its top to its feet, the foot of what rises behind it must be
-- drawn; and the most tiles a target is counted short)
Stage.LOOK = 6
Stage.BACK_SHARE = 0.35
Stage.LACK_MAX = 6

local floor, sqrt, max, min = math.floor, math.sqrt, math.max, math.min

-- something stands on the cell: an upright run's card, or a model over half a tile tall
local function tall(c) return c.up or (c.top or 0) > 0.5 end
-- anything at all on the cell: a model's part however low, a sign, furniture (a bridge's deck,
-- walked on, rises nothing)
local function cluttered(c) return c.furniture or c.up or (c.top or 0) > 0.02 end

local function footScore(c, want, groundT)
  if not c or c.kind == "void" then return W.void end
  local s = 0
  if tall(c) then s = s + W.tall end
  if want == "water" then
    s = s + (c.kind == "water" and W.waterWanted or W.waterMissing)
  else
    if c.kind == "water" then s = s + W.waterUnwanted
    elseif c.kind == "blocked" then s = s + W.blocked end
    if want == "clear" then
      if c.kind == "grass" then s = s + W.grass
      elseif c.kind ~= "water" and c.kind ~= "blocked" then s = s + W.kind end
      if cluttered(c) then s = s + W.clutter end
    elseif want and c.kind == want then s = s + W.kind end
  end
  if c.slope then s = s + W.slope end
  return s + W.lift * math.abs((c.liftT or 0) - groundT)
end

local function neighbourScore(grid, cx, cy, want)
  local s = 0
  for dy = -1, 1 do
    for dx = -1, 1 do
      if dx ~= 0 or dy ~= 0 then
        local c = grid.at(cx + dx, cy + dy)
        if not c or c.kind == "void" then
          s = s + W.nVoid
        elseif tall(c) then
          s = s + W.nTall
        end
        if c and c.kind ~= "void" then
          if want == "clear" and (cluttered(c) or c.kind == "blocked") then s = s + W.nClutter end
          if want == "clear" and c.kind == "grass" then s = s + W.nGrass
          elseif want == "clear" and c.kind ~= "water" and c.kind ~= "blocked" then s = s + W.nKind
          elseif want and c.kind == want then s = s + W.nKind
          elseif (c.kind == "water") ~= (want == "water") then s = s + W.nWater end
          if c.slope then s = s + W.nSlope end
        end
      end
    end
  end
  return s
end

-- (want "clear", the foe's: what rises in the two rows in front of its feet)
local function frontScore(grid, cx, cy)
  local s = 0
  for dz = 1, 2 do
    for dx = -1, 1 do
      local c = grid.at(cx + dx, cy + dz)
      if c and c.kind ~= "void" and (cluttered(c) or c.kind == "blocked") then
        s = s + (dx == 0 and W.front or W.frontSide)
      end
    end
  end
  return s
end

-- whether a side's feet may stand on cell c: as Stage.tier says
local function footFair(c, want, groundT)
  if not c or c.kind == "void" or c.kind == "blocked" or tall(c) or c.slope then return false end
  if (want == "water") ~= (c.kind == "water") then return false end
  if c.border and c.kind ~= "water" then return false end
  return math.abs((c.liftT or 0) - groundT) <= Stage.LEVEL
end

-- whether anything stands, or the ground rises, on the line from (ax, az) to (bx, bz) (map
-- cells, continuous), the cells at either end left out
local function lineClear(grid, ax, az, bx, bz, groundT, a, b)
  local dx, dz = bx - ax, bz - az
  local n = math.max(1, math.ceil(sqrt(dx * dx + dz * dz) / Stage.STEP))
  local last
  for i = 0, n do
    local c = grid.at(floor(ax + dx * i / n), floor(az + dz * i / n))
    if c ~= last and c ~= a and c ~= b then
      if not c or c.kind == "void" or c.kind == "blocked" or tall(c) then return false end
      if (c.liftT or 0) > groundT + Stage.LEVEL then return false end
    end
    last = c
  end
  return true
end

-- what stands on cell c as the view meets it, as the occlusion score reads it: a card on the
-- cell's southern edge (or its run's), lifted with the cell - y0, y1, z - or nil. A model, a sign
-- or a border as tall as it stands; a card of an upright run; a tree at its foot row (a tree built
-- off its drawing stands there, its crown over its trunk: Kanto's; Hoenn's lean, c.treeCards);
-- rock stood taller than the ground `footT`, at its depths, and other ground a level up at its
-- top's near edge
local function cardOf(c, footT)
  local dy = c.dy or 0
  local top = c.top or 0
  -- (a cell off every map - past a cave's edge, which has no neighbours - stands at 0, as the
  -- search reads it everywhere)
  local lt = c.liftT or 0
  if c.model or c.sign or c.border then
    if top > 0 then return dy, dy + top, c.cy + 1 + dy end
  elseif c.up then
    return c.up + dy, c.up + 1 + dy, (c.base or c.cy) + 1 + dy
  elseif c.treeFoot and top > 0 then
    return dy, dy + top, c.cy + 1 + dy
  elseif c.s and lt > footT + 0.5 then
    return footT, lt, c.cy + 1 + (c.depthT or lt)
  elseif lt > footT + 0.5 then
    -- (ground a level or more up: its top's north edge, as far south as it is high. A line of
    -- sight comes down from the south, so it meets that edge lowest: what clears it clears all
    -- of that ground - Emerald 3DS's StageLack, "its north face is at z". At the top's south
    -- edge, a terrace a cell south of the player's Pokemon stood under the camera, off the
    -- screen, while its lip hid the Pokemon's legs: Granite Cave's)
    return footT, lt, c.cy + (c.dy or lt)
  end
end

-- how far north (lo, at most 0) and south (hi, at least 0) of their rows the window's cells stand
-- (lifted ground and what stands on it), in tiles, from the target's height up; kept on the grid
local function liftRange(grid)
  if grid.stageLift then return grid.stageLift[1], grid.stageLift[2] end
  local lo, hi = 0, 0
  for j = 0, (grid.h or 0) - 1 do
    local row = grid.rows and grid.rows[j]
    for i = 0, (grid.w or 0) - 1 do
      local c = row and row[i]
      if c then
        local z = max(c.dy or 0, c.liftT or 0, c.depthT or 0)
        if z > hi then hi = z end
        z = min(c.dy or 0, c.liftT or 0)
        if z < lo then lo = z end
        -- (a tree's leant cards: the foot as far south of the row as it stands, the top north)
        for _, k in ipairs(c.treeCards or {}) do
          hi = max(hi, k[3] - c.cy - 1)
          lo = min(lo, k[5] - c.cy)
        end
      end
    end
  end
  grid.stageLift = { lo, hi }
  return lo, hi
end

-- whether the camera at `pose` sees canvas point (u, v) as far as view depth `depth` (where the
-- sprite stands, on ground `footT`): no card stands across the line between (cardOf). Returns
-- false and the cell in the way
local function rayClear(Camera, grid, pose, u, v, depth, footT)
  local ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz = Camera.basis(pose)
  local ka, kb = (u - Camera.CX) / Camera.F, -(v - Camera.CY) / Camera.F
  -- (a step of 1 along this ray is a step of 1 in view depth)
  local dx, dy, dz = rx * ka + ux * kb + fx, uy * kb + fy, rz * ka + uz * kb + fz
  if dz >= -1e-6 then return true end
  local ty = pose.ty or 0
  local tFar = depth - 0.3
  -- (every cell whose card could stand across the line: the rows it passes, widened by how far
  -- south a cell of the window stands at most, and north)
  local lo, hi = liftRange(grid)
  local zNear, zFar = ez + dz * Camera.NEAR, ez + dz * tFar
  local xNear, xFar = ex + dx * Camera.NEAR, ex + dx * tFar
  for cy = floor(zFar - ty - hi) - 1, floor(zNear - ty - lo) + 1 do
    for cx = floor(min(xNear, xFar)) - 1, floor(max(xNear, xFar)) + 1 do
      local c = grid.at(cx, cy)
      local cards = c and c.treeCards
      if cards then
        -- (a tree's crown cards, leant as render.lua stands them: { x0, x1, foot z, foot y, top z,
        -- top y }; the ray meets the card's slant at view depth t, s of the way from its foot)
        for _, k in ipairs(cards) do
          local lz, ly = k[5] - k[3], k[6] - k[4]
          local det = lz * dy - dz * ly
          if det > 1e-9 or det < -1e-9 then
            local bz, by = k[3] - ez, k[4] - ey
            local t = (lz * by - ly * bz) / det
            local s = (dz * by - dy * bz) / det
            if s >= 0 and s <= 1 and t > Camera.NEAR and t < tFar then
              local x = ex + dx * t
              if x >= k[1] and x <= k[2] then return false, c end
            end
          end
        end
      elseif c and c.kind ~= "void" and cards == nil then
        local y0, y1, zc = cardOf(c, footT)
        if zc then
          local t = (zc - ez) / dz
          if t > Camera.NEAR and t < tFar then
            local x, y = ex + dx * t, ey + dy * t
            if x >= cx and x <= cx + 1 and y >= y0 and y <= y1 then return false, c end
          end
        end
      end
    end
  end
  return true
end

-- whether the camera sees a side's sprite (canvas rect r, its feet at canvas point f) standing at
-- foot (x, z): its middle, a quarter up from its bottom, and its feet (a tree's crown or a wall
-- risen in front up to them, under the lower quarter, would have it stand on top of it)
local function seen(Camera, grid, pose, r, x, z, f)
  local ty = pose.ty or 0
  local _, _, depth = Camera.view(pose, x, ty, z + ty)
  if not depth or depth <= Camera.NEAR then return false end
  local u = (r[1] + r[3]) / 2
  local ok, c = rayClear(Camera, grid, pose, u, (r[2] + r[4]) / 2, depth, ty)
  if not ok then return false, c end
  ok, c = rayClear(Camera, grid, pose, u, r[4] - (r[4] - r[2]) / 4, depth, ty)
  if not ok or not f then return ok, c end
  return rayClear(Camera, grid, pose, f[1], f[2], depth, ty)
end
Stage.seen = seen

--- How much of a side's sprite (canvas rect r, its feet at canvas point f, standing at foot
--- (x, z)) the camera at `pose` cannot see from its feet up, 0..1: the share of its height under
--- the first of Stage.HIDE_STEPS lines of sight, from the feet to its top, that nothing stands
--- across; 0 with its feet seen, 1 with none seen. From the feet: 3D Sizing draws a small
--- Pokemon a fraction of its rect's height, standing on its feet - the rect's middle can be
--- clear over a wall that hides it whole
function Stage.hiddenShare(Camera, grid, pose, r, f, x, z)
  local ty = pose.ty or 0
  local _, _, depth = Camera.view(pose, x, ty, z + ty)
  if not depth or depth <= Camera.NEAR then return 1 end
  local h = f[2] - r[2]
  for i = 0, Stage.HIDE_STEPS do
    local k = i / Stage.HIDE_STEPS
    if rayClear(Camera, grid, pose, f[1], f[2] - k * h, depth, ty) then return k end
  end
  return 1
end

--- (the Battle Camera, src/scene/orbit.lua) Whether most of a side's sprite (canvas rect r, its
--- feet standing at (x, z)) is hidden from the camera at `pose`: something stands across both the
--- line to its middle and the line a quarter up from its bottom. What stands in front of less
--- of it is drawn over it (src/hd.lua), the turn going on.
function Stage.hidden(Camera, grid, pose, r, x, z)
  local ty = pose.ty or 0
  local _, _, depth = Camera.view(pose, x, ty, z + ty)
  if not depth or depth <= Camera.NEAR then return true end
  local u = (r[1] + r[3]) / 2
  if rayClear(Camera, grid, pose, u, (r[2] + r[4]) / 2, depth, ty) then return false end
  return not rayClear(Camera, grid, pose, u, r[4] - (r[4] - r[2]) / 4, depth, ty)
end

-- whether what the camera at `pose` shows lies inside the window of cells, as far as `reach`
-- tiles from the eye: the canvas's corners (and a margin either side, for a wider screen) cast
-- onto the target's ground
-- (canvas pixels across, and down as a share of its height)
local CORNERS = { { -40, 1 }, { 280, 1 }, { -40, 0 }, { 280, 0 }, { 120, 1 } }
local function inWindow(Camera, grid, pose, reach)
  local ex, _, ez = Camera.basis(pose)
  local ty = pose.ty or 0
  for _, k in ipairs(CORNERS) do
    local x, z = Camera.ground(pose, k[1], k[2] * Camera.H, ty)
    if x then
      local d = sqrt((x - ex) ^ 2 + (z - ez) ^ 2)
      if d > reach then x, z = ex + (x - ex) * reach / d, ez + (z - ez) * reach / d end
      if not grid.at(floor(x), floor(z - ty)) then return false end
    end
  end
  return true
end

--- How fair target (tx, tz) is, its ground at groundT, the feet `off` = { px, pz, ex, ez } from
--- it, the sprites' canvas rects `sprites` ({ player = {u0, v0, u1, v1}, enemy = ... }; without
--- them the view is not checked; `feet` their canvas feet points, { player = {u, v}, enemy = ... },
--- checked as well when given): 3 both sides stand on fair ground, seen, nothing between them;
--- 2 seen, something between them; 1 stand fair; 0 not. And why not (for the stats): "player",
--- "enemy" (that side's feet), "view" (and the cell in the way) or "between".
function Stage.tier(Camera, grid, tx, tz, groundT, off, want, sprites, feet, spots)
  want = want or {}
  feet = feet or {}
  local px, pz, ex, ez = off[1], off[2], off[3], off[4]
  local a = grid.at(floor(tx + px), floor(tz + pz))
  local b = grid.at(floor(tx + ex), floor(tz + ez))
  if spots then
    -- (a double battle: its four spots, Stage.spots, stand where the sides' singles feet only
    -- set the middle)
    for _, sp in ipairs(spots) do
      if not footFair(grid.at(floor(tx + sp.x), floor(tz + sp.z)), want[sp.side], groundT) then return 0, sp.side end
    end
    if sprites then
      local pose = Camera.pose(tx, tz + groundT, nil, nil, groundT)
      for _, sp in ipairs(spots) do
        local ok, c = seen(Camera, grid, pose, sp.rect, tx + sp.x, tz + sp.z, sp.foot)
        if not ok then return 1, "view", c end
      end
    end
    for _, p in ipairs(spots) do
      if p.side == "player" then
        for _, e in ipairs(spots) do
          if e.side == "enemy" then
            local ax, az, bx, bz = tx + p.x, tz + p.z, tx + e.x, tz + e.z
            if not lineClear(grid, ax, az, bx, bz, groundT, grid.at(floor(ax), floor(az)), grid.at(floor(bx), floor(bz))) then
              return 2, "between"
            end
          end
        end
      end
    end
    return 3
  end
  if not footFair(a, want.player, groundT) then return 0, "player" end
  if not footFair(b, want.enemy, groundT) then return 0, "enemy" end
  if sprites then
    local pose = Camera.pose(tx, tz + groundT, nil, nil, groundT)
    local okP, cp = seen(Camera, grid, pose, sprites.player, tx + px, tz + pz, feet.player)
    if not okP then return 1, "view", cp end
    local okE, ce = seen(Camera, grid, pose, sprites.enemy, tx + ex, tz + ez, feet.enemy)
    if not okE then return 1, "view", ce end
  end
  if not lineClear(grid, tx + px, tz + pz, tx + ex, tz + ez, groundT, a, b) then return 2, "between" end
  return 3
end

-- the share of rect r (u0, v0, u1, v1) that the screen rect a..b covers
local function overlap(r, au, av, bu, bv)
  local w = min(r[3], bu) - max(r[1], au)
  local h = min(r[4], bv) - max(r[2], av)
  if w <= 0 or h <= 0 then return 0 end
  return (w * h) / ((r[3] - r[1]) * (r[4] - r[2]))
end

-- how much of a side's sprite the cards standing in front of its feet cover (0..1)
local function occlusion(Camera, grid, pose, foot, rect)
  local share = 0
  local fc = grid.at(foot.cx, foot.cy)
  local footT = fc and fc.liftT or 0
  for cy = foot.cy + 1, foot.cy + 7 do
    for cx = foot.cx - 5, foot.cx + 5 do
      local c = grid.at(cx, cy)
      local y0, y1, z
      local dy = c and c.dy or 0
      if c and (c.model or c.sign or c.border) then
        -- a model: as tall as it stands over the cell, from the cell's southern edge
        if (c.top or 0) > 0 then y0, y1, z = 0, c.top, cy + 1 end
      elseif c and c.up then
        y0, y1, z = c.up, c.up + 1, c.base + 1
      elseif c and c.s and (c.liftT or 0) > footT + 0.5 then
        -- rock stood taller than drawn (a cave's: its drawing stands back at its depths, cell.depthT)
        y0, y1, z, dy = footT, c.liftT, cy + 1 + (c.depthT or c.liftT), 0
      end
      if z then
        -- (lifted with its cell: a point h up stands h south)
        y0, y1, z = y0 + dy, y1 + dy, z + dy
        local u0, v0 = Camera.project(pose, cx, y1, z)
        local u1, v1 = Camera.project(pose, cx + 1, y0, z)
        if u0 and u1 then
          share = share + overlap(rect, min(u0, u1), min(v0, v1), max(u0, u1), max(v0, v1))
          if share >= 1 then return 1 end
        end
      end
    end
  end
  return share
end

-- indoors, how much of the screen's lower half (canvas rows 80-160) the cards standing between
-- the camera and the target cover (cardOf: walls, furniture, models, as the view meets them),
-- 0..1: a spot by a room's entrance, framed by its walls, is not open
local LOWER = { 0, 80, 240, 160 }
local function foreground(Camera, grid, pose, tx, tz, footT)
  local _, _, ez = Camera.basis(pose)
  local ty = pose.ty or 0
  local share = 0
  local area = (LOWER[3] - LOWER[1]) * (LOWER[4] - LOWER[2])
  for cy = floor(tz - ty), floor(ez - ty) + 1 do
    for cx = floor(tx) - 12, floor(tx) + 12 do
      local c = grid.at(cx, cy)
      if c and c.kind ~= "void" and not c.treeCards then
        local y0, y1, zc = cardOf(c, footT)
        if zc and y1 > y0 then
          local u0, v0 = Camera.project(pose, cx, y1, zc)
          local u1, v1 = Camera.project(pose, cx + 1, y0, zc)
          if u0 and u1 then
            local w = min(max(u0, u1), LOWER[3]) - max(min(u0, u1), LOWER[1])
            local h = min(max(v0, v1), LOWER[4]) - max(min(v0, v1), LOWER[2])
            if w > 0 and h > 0 then
              share = share + w * h / area
              if share >= 1 then return 1 end
            end
          end
        end
      end
    end
  end
  return share
end
Stage.foreground = foreground

-- how many cells of rock stood taller than drawn (a cave's: cell.s, its drawing at its depths)
-- rise over the camera's line of sight to the target, between the two: the rock would fill the view
local function sightBlocked(Camera, grid, pose)
  local ex, ey, ez = Camera.basis(pose)
  if ez <= pose.tz + 0.5 then return 0 end
  local n = 0
  for cy = floor(pose.tz), floor(ez) do
    for cx = floor(pose.tx) - 2, floor(pose.tx) + 2 do
      local c = grid.at(cx, cy)
      if c and c.s and c.liftT then
        local z = cy + 0.5 + (c.depthT or c.liftT)
        if z > pose.tz and z < ez then
          local yr = pose.ty + (ey - pose.ty) * (z - pose.tz) / (ez - pose.tz)
          if c.liftT > yr then n = n + 1 end
        end
      end
    end
  end
  return n
end

-- the void on the screen around a target; indoors (`wide`) also as the camera pulled back to
-- Stage.WIDE's zoom would show it, at its weight (the canvas it shows, about its focus).
-- Returns the plain view's and the extra the pulled-back view sees
local function voidOnScreen(Camera, grid, pose, tx, tz, wide)
  local s, extra = 0, 0
  local bx, bz = floor(tx), floor(tz)
  local z = wide and Stage.WIDE.z or 1
  local fx, fy = Stage.WIDE.fx, Stage.WIDE.fy
  local u0, u1 = fx - fx / z, fx + (Camera.W - fx) / z
  local v0, v1 = fy - fy / z, fy + (Camera.H - fy) / z
  -- (the pulled-back view reaches further every way, south too: the screen's foot past the feet)
  local reachX, reachN, reachS = math.ceil(10 / z), math.ceil(10 / z), math.ceil(4 / z) + 2
  if not wide then reachS = 4 end
  for cy = bz - reachN, bz + reachS do
    for cx = bx - reachX, bx + reachX do
      local c = grid.at(cx, cy)
      if not c or c.kind == "void" then
        local u, v = Camera.project(pose, cx + 0.5, 0, cy + 0.5)
        if u and u >= u0 and u <= u1 and v >= v0 and v <= v1 then
          local w = (v > Camera.CY and W.voidLow or W.voidHigh)
          if u >= 0 and u <= Camera.W and v >= 0 and v <= Camera.H then
            s = s + w
          else
            extra = extra + w * Stage.WIDE.weight
          end
        end
      end
    end
  end
  return s, extra
end

-- how tall what stands on cell c is, as the open floor counts it: a model's top, an upright
-- run's card
local function standing(c)
  local h = c.top or 0
  if c.up and c.up + 1 > h then h = c.up + 1 end
  return h
end

--- What the shot asks of the floor (Emerald 3DS's StageSearch_Init), from the sides' canvas feet
--- and sprite rects (Stage.search's opts.feet, opts.sprites): `front`, the tiles of floor a thing
--- a tile high needs south of the player's Pokemon's feet before the line of sight to them clears
--- it; `back`, the tiles each side needs north of its feet before what rises there has its foot
--- Stage.BACK_SHARE of the way down its sprite.
function Stage.needs(Camera, feet, sprites)
  local rest = Camera.pose(0, 0)
  local _, ey, ez = Camera.basis(rest)
  local _, pz = Camera.ground(rest, feet.player[1], feet.player[2])
  if not pz or ey <= 0 then return nil end
  local back = {}
  for _, side in ipairs({ "player", "enemy" }) do
    local f, r = feet[side], sprites[side]
    local _, fz = Camera.ground(rest, f[1], f[2])
    local _, lz = Camera.ground(rest, f[1], r[2] + Stage.BACK_SHARE * (f[2] - r[2]))
    back[side] = (fz and lz) and max(0, fz - lz) or 0
  end
  return { front = (ez - pz) / ey, back = back }
end

--- A double battle's spots (Stage.search's opts.spots: { side, foot = { u, v }, rect = { u0, v0,
--- u1, v1 } } each, canvas) with where each foot stands off the target, x and z tiles, as the rest
--- pose casts it; nil when one cannot be cast.
function Stage.spots(Camera, list)
  local rest = Camera.pose(0, 0)
  local out = {}
  for i, sp in ipairs(list) do
    local x, z = Camera.ground(rest, sp.foot[1], sp.foot[2])
    if not x then return nil end
    out[i] = { side = sp.side, foot = sp.foot, rect = sp.rect, x = x, z = z }
  end
  return #out > 0 and out or nil
end

--- How many tiles of open floor target (tx, tz) is short of, its feet `off` = { px, pz, ex, ez }
--- from it, `needs` the shot's (Stage.needs), as Emerald 3DS's StageLack counts them: the worst
--- of what stands within Stage.LOOK rows south of the player's Pokemon's feet (across both sides'
--- columns and one more either way) nearer than its height asks, plus, for each side, how much
--- nearer than its need the nearest thing standing north of its feet (its column and one either
--- side) is. At most Stage.LACK_MAX.
function Stage.lack(grid, tx, tz, off, needs)
  local px, pz, ex, ez = off[1], off[2], off[3], off[4]
  local fz = tz + pz
  local iz = floor(fz)
  local worst = 0
  for x = floor(tx + min(px, ex)) - 1, floor(tx + max(px, ex)) + 1 do
    for z = iz + 1, iz + Stage.LOOK do
      local c = grid.at(x, z)
      if c and tall(c) then
        local asks = standing(c) * needs.front - (z - fz)
        if asks > worst then worst = asks end
      end
    end
  end
  local short = worst
  for i = 1, 2 do
    local need = needs.back[i == 1 and "player" or "enemy"]
    local sx, sz = tx + off[2 * i - 1], tz + off[2 * i]
    local cx, cz = floor(sx), floor(sz)
    local w = 0
    for z = cz - 1, cz - Stage.LOOK, -1 do
      -- (the nearest one is the one in the picture: its south face at z + 1)
      local gap = sz - (z + 1)
      if gap >= need then break end
      for x = cx - 1, cx + 1 do
        local c = grid.at(x, z)
        if c and tall(c) then w = need - max(gap, 0); break end
      end
      if w > 0 then break end
    end
    short = short + w
  end
  return min(short, Stage.LACK_MAX)
end

--- Search. opts:
---   player = { cx, cy }          the player's cell
---   want = { player = kind|nil, enemy = kind|nil }
---   feet = { player = { u, v }, enemy = { u, v } }       canvas points
---   sprites = { player = { u0, v0, u1, v1 }, enemy = {...} }   canvas rects
---   void = true                  the window has void cells (indoors): count them on screen
---   spots = { { side, foot = { u, v }, rect = { u0, v0, u1, v1 } }, ... }   a double battle's
---                                four, canvas (Scene.DOUBLE_SPOTS): they stand fair, seen and
---                                shown instead of the sides' singles feet, which only set the
---                                middle (the target, and the open floor's count)
--- Returns { tx, tz, ty, score, tier, why, moved, lack, feet = { player = {x, z}, enemy = {x, z} } }
--- (tier and why: Stage.tier's, 3 fair; moved: tiles from the target that stands the player's Pokemon on
--- the player's cell; lack: Stage.lack's tiles short) (the target and where
--- each side's feet stand, in map cells; ty the target's ground height, tiles: the camera aims at
--- (tx, ty, tz + ty)), or nil when the feet cannot be cast.
function Stage.search(Camera, grid, opts)
  local rest = Camera.pose(0, 0)
  local px, pz = Camera.ground(rest, opts.feet.player[1], opts.feet.player[2])
  local ex, ez = Camera.ground(rest, opts.feet.enemy[1], opts.feet.enemy[2])
  if not (px and ex) then return nil end
  local want = opts.want or {}
  -- the target that stands the player's Pokemon on the player's own cell
  local t0x, t0z = opts.player.cx + 0.5 - px, opts.player.cy + 0.5 - pz
  local off = { px, pz, ex, ez }
  local needs = opts.sprites and Stage.needs(Camera, opts.feet, opts.sprites)
  local spots = opts.spots and Stage.spots(Camera, opts.spots)
  local best
  -- one target, dx, dz tiles off; `ring`: past REACH, where only a fair one (tier 3) may become
  -- the best - in a double battle any that ranks better (its four spread wider than a narrow
  -- room's open floor: Dewford's gym has no fair one, and what shows the most of them may lie
  -- further out)
  local function consider(dx, dz, ring)
    local tx, tz = t0x + dx, t0z + dz
    local tc = grid.at(floor(tx), floor(tz))
    local groundT = tc and tc.liftT or 0
    local tier, why = Stage.tier(Camera, grid, tx, tz, groundT, off, want, opts.sprites, opts.feet, spots)
    if ring and not spots and tier < 3 then return end
    if ring and best and tier < best.tier then return end
    -- (that far out, the view may reach past the window of cells: only a target it does not)
    if ring and not inWindow(Camera, grid, Camera.pose(tx, tz + groundT, nil, nil, groundT), Stage.VIEW) then return end
    local pf = { cx = floor(tx + px), cy = floor(tz + pz) }
    local ef = { cx = floor(tx + ex), cy = floor(tz + ez) }
    local s = W.distance * sqrt(dx * dx + dz * dz)
    if spots then
      -- (a double battle: each spot's ground, at half a side's weight)
      for _, sp in ipairs(spots) do
        local cx, cy = floor(tx + sp.x), floor(tz + sp.z)
        s = s + 0.5 * (footScore(grid.at(cx, cy), want[sp.side], groundT) + neighbourScore(grid, cx, cy, want[sp.side]))
      end
    else
      s = s + footScore(grid.at(pf.cx, pf.cy), want.player, groundT)
        + footScore(grid.at(ef.cx, ef.cy), want.enemy, groundT)
      s = s + neighbourScore(grid, pf.cx, pf.cy, want.player) + neighbourScore(grid, ef.cx, ef.cy, want.enemy)
      if want.enemy == "clear" then s = s + frontScore(grid, ef.cx, ef.cy) end
    end
    -- (what is left only takes away: a target already behind the best is not looked at closely;
    -- the best is ranked with the pulled-back view's void, `rank`, but `score` leaves it out: a
    -- small room still fits, Stage.FLOOR)
    if not best or tier > best.tier or (tier == best.tier and s > best.rank) then
      local pose = Camera.pose(tx, tz + groundT, nil, nil, groundT)
      if opts.sprites and spots then
        for _, sp in ipairs(spots) do
          s = s + 0.5 * W.occlude * occlusion(Camera, grid, pose, { cx = floor(tx + sp.x), cy = floor(tz + sp.z) }, sp.rect)
        end
      elseif opts.sprites then
        s = s + W.occlude * occlusion(Camera, grid, pose, pf, opts.sprites.player)
        s = s + W.occlude * occlusion(Camera, grid, pose, ef, opts.sprites.enemy)
      end
      local wideVoid = 0
      if opts.void then
        local plain
        plain, wideVoid = voidOnScreen(Camera, grid, pose, tx, tz, true)
        s = s + plain
        -- (walls framing the view in front, as by an entrance: ranked, as the pulled-back void is)
        wideVoid = wideVoid + W.fore * foreground(Camera, grid, pose, tx, tz, groundT)
      end
      s = s + W.sight * sightBlocked(Camera, grid, pose)
      local short = needs and Stage.lack(grid, tx, tz, off, needs) or 0
      local rank = s + wideVoid + W.lack * short
      if opts.sprites and tier < 2 and spots then
        for _, sp in ipairs(spots) do
          rank = rank + W.hidden * Stage.hiddenShare(Camera, grid, pose, sp.rect, sp.foot, tx + sp.x, tz + sp.z)
        end
      elseif opts.sprites and tier < 2 then
        rank = rank + W.hidden * (Stage.hiddenShare(Camera, grid, pose, opts.sprites.player, opts.feet.player, tx + px, tz + pz)
          + Stage.hiddenShare(Camera, grid, pose, opts.sprites.enemy, opts.feet.enemy, tx + ex, tz + ez))
      end
      if not best or tier > best.tier or (tier == best.tier and rank > best.rank) then
        best = { tx = tx, tz = tz, ty = groundT, score = s, rank = rank, tier = tier, why = why,
                 moved = sqrt(dx * dx + dz * dz), lack = short,
                 feet = { player = { tx + px, tz + pz }, enemy = { tx + ex, tz + ez } } }
      end
    end
  end
  -- (indoors, further: an open spot whose pulled-back view stays in the room)
  local reach = opts.void and Stage.REACH_INDOOR or Stage.REACH
  for dz = -reach, reach do
    for dx = -reach, reach do consider(dx, dz) end
  end
  -- nothing fair that near: ring by ring further out, the nearest ring with a fair target
  local r = reach
  while best and best.tier < 3 and r < Stage.FAR do
    r = r + 1
    for d = -r, r do
      consider(d, -r, true); consider(d, r, true)
      if d > -r and d < r then consider(-r, d, true); consider(r, d, true) end
    end
  end
  return best
end

return Stage
