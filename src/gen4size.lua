-- HeartGold and SoulSilver, 3D Sizing: in a 3D battle (src/gen4world.lua) each Pokemon stands at its
-- real size, a map's tile being a metre, nearer the camera larger. The game draws every Pokemon as an
-- 80 x 80 picture of its own size: a Pikachu's is nearly as tall as a Wailord's.
--
-- Unlike the Gen 3 games' sizing (hd.lua's worldSize) no camera pulls back here: the boxes, the
-- moves and their particles are made for a still picture. A foe has 88 rows over its feet, 2.4 m, so
-- the big ones are eased toward that and the small ones raised further.
--
-- A picture is drawn by battle/MotionView.lua (at rest, on its way out of a Ball or into one,
-- fainting) and, during a move, by battle/anim/Draw.lua. Both are given a `draw` that scales the
-- picture about the ground under it, whatever else is done to it.

local min, max, exp = math.min, math.max, math.exp

local Size = {}
Size.__index = Size

-- (as src/hd.lua's: LOVE 12 tells a canvas by isCanvas, LOVE 11 by its type)
local function isCanvas(image)
  if image.isCanvas then return image:isCanvas() end
  return image:typeOf("Canvas")
end

Size.HEAD = 2                 -- rows kept free over a head
Size.OWN_ROWS = 1.25          -- a game's own back is cut off at the text box: its body over its rows
-- by side: the row it is scaled about (the text box's top; the ground), the pixels a metre takes at
-- its feet (World.camera), and Medium's soft ceiling, metres (true to size up to `knee`, eased
-- toward `cap`, the taller still the taller)
Size.own = { x = 64, ground = 144, ppm = 48.9, knee = 1.3, cap = 2.3 }
Size.foe = { x = 192, ground = 90, ppm = 36.3, knee = 1.3, cap = 2.3 }
Size.LEAST = { medium = 0.75, accurate = 0.35 }   -- the smallest, metres (its longest side)
Size.MID, Size.POW = 1.1, 0.7                      -- Minimal: MID * (h / MID) ^ POW

--- How much larger a picture is drawn. h: the Pokemon's height, metres; art = { rows, left, right }:
--- its body at rest in the picture, from its feet up and to either side of its middle; ox, oy: the
--- picture's room past the DS screen; air: the rows it hovers over its ground.
function Size.rule(h, art, side, mode, ox, oy, air)
  local s = Size[side]
  local rows, across = art.rows, art.left + art.right
  if not (h and h > 0 and rows > 0) then return 1 end
  if mode ~= "accurate" and h > s.knee then
    h = s.knee + (s.cap - s.knee) * (1 - exp(-(h - s.knee) / (s.cap - s.knee)))
  end
  local least = (Size.LEAST[mode] or Size.LEAST.medium) * rows / max(rows, across)
  h = max(h, least)
  if mode == "minimal" then h = Size.MID * (h / Size.MID) ^ Size.POW end
  local k = h * s.ppm / rows
  -- (never past the top, nor its middle's far side past the edge or over the other's place)
  k = min(k, (s.ground + oy - Size.HEAD) / (rows + (air or 0)))
  local inner, outer = side == "own" and art.right or art.left, side == "own" and art.left or art.right
  if inner > 0 then k = min(k, 84 / inner) end
  if outer > 0 then k = min(k, (64 + ox + 12) / outer) end
  return k
end

--- A picture's body: { rows, left, right }, read off its pixels once (`paint` draws it, its 80 x 80
--- box's corner at 0, 0), and its lowest row.
function Size.measure(G, paint)
  local M = 48
  local c = G.newCanvas(80 + 2 * M, 80 + 2 * M, { dpiscale = 1 })
  G.push("all")
  G.reset()
  G.setCanvas(c)
  G.clear(0, 0, 0, 0)
  G.translate(M, M)
  local ok = pcall(paint)
  G.pop()
  local x0, x1, y0, y1 = math.huge, -1, math.huge, -1
  if ok then
    local data = c:newImageData()
    data:mapPixel(function(x, y, r, g, b, a)
      if a > 0.5 then x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y) end
      return r, g, b, a
    end)
    data:release()
  end
  c:release()
  if x1 < 0 then return nil end
  return { rows = y1 + 1 - y0, left = max(0, M + 40 - x0), right = max(0, x1 + 1 - M - 40) }
end

--- deps = { G, height(species) -> metres or nil }.
function Size.new(deps)
  return setmetatable({ G = deps.G, height = deps.height, mode = "off", arts = {}, images = setmetatable({}, { __mode = "k" }) }, Size)
end

--- What a Pokemon of the battle is scaled by (1: as the game draws it), its side and the box row of
--- the ground under it.
function Size:of(battle, mon)
  local side = mon == battle.ally and "own" or mon == battle.foe and "foe" or nil
  if not side or not self.on or battle.double then return 1 end
  local A, P, Shiny = self.Animation, self.Portrait, self.Shiny
  local body, back = A.body(battle, mon), side == "own"
  local look = A.look(battle, mon)
  local key = look .. side .. tostring(body.female)
  local art = self.arts[key]
  if art == nil then
    local image = P.get(battle.cart, look, back, 1, body.female, Shiny.of(battle.player, mon), "battle", mon)
    art = image and Size.measure(self.G, function() self.G.draw(image, 40, 40, 0, 1, 1, 40, 40) end) or false
    -- (one of the game's own, by its being the plain picture)
    if art and back and art.rows > 0 and image.typeOf and not isCanvas(image) then
      art.rows = art.rows * Size.OWN_ROWS
    end
    self.arts[key] = art
  end
  local h = art and self.height(battle.cart, body.species)
  local air = back and 0 or P.timing(battle.cart, body.species, false).shadowHeight
  local center = A.center(battle, mon)
  local ground = Size[side].ground - (center.y - 40)
  if not (art and h) then return 1, side, ground end
  return Size.rule(h, art, side, self.mode, self.ox or 0, self.oy or 0, air), side, ground
end

--- Draws as `draw(image, ...)` does, `k` times larger about the point px, py of the 80 x 80 picture.
function Size.scaled(G, k, px, py, draw, image, ...)
  local a, b, c, d, e, f, g, h = ...
  local x, y, r, sx, sy, ox, oy
  if type(a) == "number" then x, y, r, sx, sy, ox, oy = a, b, c, d, e, f, g
  else x, y, r, sx, sy, ox, oy = b, c, d, e, f, g, h end
  x, y, r, sx = x or 0, y or 0, r or 0, sx or 1
  sy, ox, oy = sy or sx, ox or 0, oy or 0
  -- where that point is drawn, and the scale about it
  local u, v = (px - ox) * sx, (py - oy) * sy
  local cos, sin = math.cos(r), math.sin(r)
  local X, Y = x + u * cos - v * sin, y + u * sin + v * cos
  G.push()
  G.translate(X, Y)
  G.scale(k)
  G.translate(-X, -Y)
  draw(image, ...)
  G.pop()
end

--- MotionView.battler, scaled.
function Size:battler(first, g, battle, mon)
  local k, side, ground = self:of(battle, mon)
  if k == 1 or self.Animation.doll(battle, mon) then return first(g, battle, mon) end
  local G, center = self.G, self.Animation.center(battle, mon)
  local stand = self.stand or setmetatable({}, { __index = G })
  self.stand = stand
  function stand.draw(image, a, b, c, ...)
    if type(a) == "number" then
      if select(3, ...) == 32 then       -- (its shadow, on the ground)
        return Size.scaled(G, k, 32 - self.Portrait.timing(battle.cart, self.Animation.body(battle, mon).species, false).shadowXOffset,
          12, G.draw, image, a, b, c, ...)
      end
      return Size.scaled(G, k, 40, ground, G.draw, image, a, b, c, ...)
    end
    -- (sinking as it faints: cut from below, so its way down is scaled with it)
    return Size.scaled(G, k, 40, ground - (c - (center.y - 40)), G.draw, image, a, b, c, ...)
  end
  local ok, err = pcall(first, stand, battle, mon)
  if not ok then error(err, 0) end
end

--- A move's frame begins: the foe's shadow, which it draws before anything else of the foe's.
function Size:begin(battle)
  self.battle = battle
  if not self.on or battle.double then return end
  local info = self.Portrait.timing(battle.cart, self.Animation.body(battle, battle.foe).species, false)
  local image = self.Portrait.shadow(battle.cart, info.shadowSize)
  if image then self.images[image] = { k = (self:of(battle, battle.foe)), x = 32 - info.shadowXOffset, ground = 12 } end
end

--- A move's pictures of the battlers (Show.picture): remembered, for `paint` to scale.
function Size:seen(show, pic, image)
  if not (image and self.battle) or type(pic) == "table" and pic.mode == 2 then return image end
  local at = show.battlers[type(pic) == "table" and pic.battler or pic]
  if not at then return image end
  local k, _, ground = self:of(self.battle, at.mon)
  local kept = self.images[image] or {}
  kept.k, kept.ground = k, ground
  self.images[image] = kept
  return image
end

function Size:paint(draw, image, ...)
  local at = self.on and self.images[image]
  if not at or at.k == 1 or not at.ground then return draw(image, ...) end
  return Size.scaled(self.G, at.k, at.x or 40, at.ground, draw, image, ...)
end

return Size
