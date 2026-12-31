-- HeartGold and SoulSilver, Fill Screen: battles as wide as the window. Walking about, the game
-- itself fills the window: it paints the field on a layer larger than its 512 x 384 picture
-- (src/core/ds/FieldLayer.lua) and lays the picture over it. Its battles don't: here a battle is
-- painted on that same layer.
--
-- Units: DS pixels, the DS picture at 0,0 to 256,192; ox and oy more on each side.

local Wide = {}

local floor, ceil, max = math.floor, math.ceil, math.max

--- A backdrop that goes round: a canvas repeating every w x h, with what `draw` paints within
--- o.x0..x1, o.y0..y1 where the screen shows it (from -ox, -oy) and its mirror image past that.
--- `keep` is the last one, painted again when its size is right. Returns { image, w, h }.
function Wide.sheet(G, keep, o, draw)
  local ox, oy = o.ox, o.oy
  -- (whole numbers of 64: whole pixels at any samples of the engine's, so no seam where it repeats)
  local w, h = max(512, 64 * ceil((256 + 2 * ox) / 64 + 1)), max(256, 64 * ceil((192 + 2 * oy) / 64 + 1))
  local s = keep
  if not s or s.w ~= w or s.h ~= h or s.dpi ~= o.dpi then
    if s then s.image:release() end
    s = { w = w, h = h, dpi = o.dpi, image = G.newCanvas(w, h, { dpiscale = o.dpi }) }
    s.image:setFilter(o.dpi > 2 and "linear" or "nearest", "nearest")
    s.image:setWrap("repeat", "repeat")
  end
  local cw, ch = o.x1 - o.x0, o.y1 - o.y0
  G.push("all")
  G.reset()
  G.setCanvas(s.image)
  G.clear(0, 0, 0, 1)
  G.setShader(o.shader)
  if o.shader then G.setBlendMode("replace", "premultiplied") end
  -- the screen's left and top margins are at the sheet's far ends, as it repeats
  for i = 0, 1 do
    local left, right = i == 0 and 0 or -ox, i == 0 and w - ox or 0
    for j = 0, 1 do
      local top, bottom = j == 0 and 0 or -oy, j == 0 and h - oy or 0
      if right > left and bottom > top then
        -- (one more, painted over or outside: where a unit isn't whole samples one would be missing)
        G.setScissor(left + i * w, top + j * h, right - left + 1, bottom - top + 1)
        for m = floor((left - o.x0) / cw), floor((right - 0.01 - o.x0) / cw) do
          for n = floor((top - o.y0) / ch), floor((bottom - 0.01 - o.y0) / ch) do
            G.push()
            G.translate(i * w, j * h)
            if m % 2 == 0 then G.translate(m * cw, 0)
            else G.translate(o.x0 + o.x1 + m * cw, 0) G.scale(-1, 1) end
            if n % 2 == 0 then G.translate(0, n * ch)
            else G.translate(0, o.y0 + o.y1 + n * ch) G.scale(1, -1) end
            draw()
            G.pop()
          end
        end
      end
    end
  end
  G.pop()
  return s
end

--- A sheet over the whole layer, `dim` of it darkened (a menu covers the DS picture).
function Wide.lay(G, sheet, dim)
  for x = -sheet.w, 0, sheet.w do
    for y = -sheet.h, 0, sheet.h do G.draw(sheet.image, x, y) end
  end
  if (dim or 0) > 0 then
    G.setColor(0, 0, 0, dim)
    G.rectangle("fill", -sheet.w, -sheet.h, 2 * sheet.w, 2 * sheet.h)
    G.setColor(1, 1, 1)
  end
end

--- A rectangle as wide as the DS picture (a fade, a flash, the text box's ground) goes on to the
--- layer's edges.
function Wide.reach(ox, oy, x, y, w, h)
  if x ~= 0 or w ~= 256 then return x, y, w, h end
  local bottom = y + h
  if bottom >= 192 then bottom = bottom + oy end
  if y <= 0 then y = y - oy end
  return -ox, y, 256 + 2 * ox, bottom - y
end

--- draw() with every such rectangle of love.graphics (G) widened.
function Wide.fills(G, ox, oy, draw)
  local rectangle = G.rectangle
  G.rectangle = function(mode, x, y, w, h, ...)
    if mode == "fill" and x == 0 and w == 256 then x, y, w, h = Wide.reach(ox, oy, x, y, w, h) end
    return rectangle(mode, x, y, w, h, ...)
  end
  local ok, err = pcall(draw)
  G.rectangle = rectangle
  if not ok then error(err, 0) end
end

-- whether the game's own picture is being painted on, and not a copy of it for a wipe
local function onto(G, canvas)
  local now = G.getCanvas()
  while type(now) == "table" do now = now[1] end
  return now ~= nil and now == canvas
end

--- paint(layer) on the engine's layer where the window is larger than the DS picture, or paint(nil).
--- Two screens: the lower one is painted at its own place all the same.
function Wide.draw(G, FieldLayer, game, stencil, options, paint)
  if not (game.canvas and onto(G, game.canvas)) then return paint(nil) end
  FieldLayer.draw(game, 1, options or {}, stencil, function(layer)
    if not layer then return paint(nil) end
    -- (the game darkens what is round a battle, and would lift that slowly from a wide one)
    game.layerVeil = 0
    local own, screen = rawget(game, "screen"), game.screen
    game.screen = screen and function(...)
      screen(...)
      G.origin()
      G.scale(2)
    end
    local ok, err = pcall(paint, layer)
    game.screen = own
    if not ok then error(err, 0) end
  end)
end

return Wide
