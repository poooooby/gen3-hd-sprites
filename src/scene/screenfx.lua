-- The battle scene as a shot (Battle Scene: 3D): the diorama's tilt-shift blur, drawn into the
-- world's canvas after it, under the battle's own picture.
--
-- Ported from Emerald 3DS's src/3ds_video.c (VoxelDiorama, DioramaTap), by Zallax and contributors,
-- CC BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds (see LICENSE). Every number is theirs,
-- measured on their 400 x 240 screen, which is the world's canvas here (its height their 240 rows).
-- Changes: in LOVE; the taps sample a copy of the world at their screen's size (each tap is a 2x2
-- average of their pixels, half a pixel off either way).

local ScreenFx = {}

local floor, max = math.floor, math.max

ScreenFx.GAME_H = 240                    -- their screen's rows (CTR_GAME_HEIGHT)
ScreenFx.DIORAMA_TOP = 100               -- rows blurred at the top
ScreenFx.DIORAMA_BOTTOM = 56             -- ... and at the bottom
-- each band's two taps: { offset (their pixels), alpha at the edge }
ScreenFx.DIORAMA_TAPS = { top = { { 0.5, 0.67 }, { -0.5, 0.50 } }, bottom = { { 0.5, 0.60 }, { -0.5, 0.45 } } }

-- a canvas of ours, kept between frames
local canvases = {}
local function canvasOf(G, key, w, h)
  local c = canvases[key]
  if not c or c:getWidth() ~= w or c:getHeight() ~= h then
    if c and c.release then pcall(c.release, c) end
    c = G.newCanvas(w, h, { dpiscale = 1 })
    c:setFilter("linear", "linear")
    canvases[key] = c
  end
  return c
end

--- The picture in `target` (w x h) halved k times (a 2x2 average each step), each step drawn at
--- most once a `stamp` (Render.after's: a frame's finish) - the bloom (src/scene/sunfx.lua) and
--- the copy below take the same steps off the same picture. The caller has set the drawing up as
--- they do (no shader, no depth, replace, white).
local halved = { n = 0 }
function ScreenFx.halfOf(G, target, w, h, k, stamp)
  if halved.stamp ~= stamp or halved.target ~= target then
    halved.stamp, halved.target, halved.n = stamp, target, 0
  end
  while halved.n < k do
    local i = halved.n + 1
    local src = i == 1 and target or halved[i - 1]
    local pw, ph = i == 1 and w or src:getWidth(), i == 1 and h or src:getHeight()
    local nw, nh = max(1, floor(pw / 2)), max(1, floor(ph / 2))
    local c = canvasOf(G, "half" .. i, nw, nh)
    G.setCanvas(c)
    G.draw(src, 0, 0, 0, nw / pw, nh / ph)
    halved[i], halved.n = c, i
  end
  return halved[k]
end

--- The world's picture in `target` (w x h) at their screen's size: its height their 240 rows
--- (halved, a 2x2 average each step, while twice that or more - ScreenFx.halfOf's steps when
--- `stamp` is given - then scaled the rest of the way). Returns the copy, or nil.
function ScreenFx.copy(G, target, w, h, stamp)
  local th = ScreenFx.GAME_H
  local tw = max(1, floor(w * th / h + 0.5))
  G.setDepthMode("always", false)
  G.setShader()
  G.setBlendMode("replace", "premultiplied")
  G.setColor(1, 1, 1, 1)
  local cur, cw, ch, k = target, w, h, 0
  while ch >= 2 * th do
    local nw, nh = max(1, floor(cw / 2)), max(1, floor(ch / 2))
    k = k + 1
    local c
    if stamp ~= nil then
      c = ScreenFx.halfOf(G, target, w, h, k, stamp)
    else
      c = canvasOf(G, "half" .. k, nw, nh)
      G.setCanvas(c)
      G.draw(cur, 0, 0, 0, nw / cw, nh / ch)
    end
    cur, cw, ch = c, nw, nh
  end
  local out = canvasOf(G, "copy", tw, th)
  G.setCanvas(out)
  G.draw(cur, 0, 0, 0, tw / cw, th / ch)
  return out
end

-- quads gathered and drawn in one go: a pass (the diorama's taps) fills its own mesh once a frame
-- and draws it once. One mesh rewritten between draws - a quad at a time - had a phone's GPU wait
-- on each draw before the next write.
local batches = {}
--- (dev, tests) each pass's mesh writes and draws so far: { [pass] = { writes, draws } }
ScreenFx.counts = {}
local function batchOf(key)
  local b = batches[key]
  if not b then
    b = { pool = {}, n = 0, cap = 0 }
    batches[key] = b
  end
  b.n = 0
  b.key = key
  return b
end
local function vert(b, x, y, u, v, c)
  local n = b.n + 1
  b.n = n
  local t = b.pool[n]
  if not t then
    t = { 0, 0, 0, 0, 1, 1, 1, 1 }
    b.pool[n] = t
  end
  t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8] = x, y, u, v, c[1], c[2], c[3], c[4]
end
-- a quad's corners (top left, top right, bottom left, bottom right colours): four vertices, its two
-- triangles from the mesh's vertex map
local function quad(b, x0, y0, x1, y1, u0, v0, u1, v1, tl, tr, bl, br)
  vert(b, x0, y0, u0, v0, tl); vert(b, x1, y0, u1, v0, tr); vert(b, x1, y1, u1, v1, br)
  vert(b, x0, y1, u0, v1, bl)
end
local function flush(G, b, texture)
  local n = b.n
  if n == 0 then return end
  if not b.mesh or b.cap < n then
    if b.mesh and b.mesh.release then pcall(b.mesh.release, b.mesh) end
    b.cap = max(n, 64)
    b.mesh = G.newMesh(b.cap, "triangles", "stream")
    local map = {}
    for q = 0, b.cap / 4 - 1 do
      local v = q * 4
      map[#map + 1], map[#map + 2], map[#map + 3] = v + 1, v + 2, v + 3
      map[#map + 1], map[#map + 2], map[#map + 3] = v + 1, v + 3, v + 4
    end
    b.mesh:setVertexMap(map)
  end
  local m = b.mesh
  -- (the pool whole - never more than the mesh holds - the draw range this frame's quads)
  m:setVertices(b.pool)
  m:setDrawRange(1, n / 4 * 6)
  if texture then m:setTexture(texture) else m:setTexture() end
  G.draw(m)
  local c = ScreenFx.counts[b.key] or { 0, 0 }
  c[1], c[2] = c[1] + 1, c[2] + 1
  ScreenFx.counts[b.key] = c
end

-- a band of the copy over the canvas half a pixel off, its alpha from `edge` at one end of the
-- band to none at the other (white, as the copy is drawn)
local function tap(b, copy, w, h, y0, y1, d, aTop, aBottom)
  local cw, ch = copy:getWidth(), copy:getHeight()
  local du, dv = d / cw, d / ch
  local v0, v1 = y0 / h + dv, y1 / h + dv
  local top, bottom = { 1, 1, 1, aTop }, { 1, 1, 1, aBottom }
  quad(b, 0, y0, w, y1, du, v0, 1 + du, v1, top, top, bottom, bottom)
end

--- VoxelDiorama: the tilt-shift of a miniature. The camera looks north, so the top of the picture
--- is the distance and the bottom the nearest ground; both are blurred, most at the edge and not at
--- all by the focus band round the battle. Over `target`, from `copy` (ScreenFx.copy), at
--- `strength` (0..1).
function ScreenFx.diorama(G, target, copy, w, h, strength)
  if not copy or strength <= 0.005 then return end
  local k = h / ScreenFx.GAME_H
  G.setCanvas(target)
  G.setDepthMode("always", false)
  G.setShader()
  G.setBlendMode("alpha", "alphamultiply")
  G.setColor(1, 1, 1, 1)
  local top, bottom = ScreenFx.DIORAMA_TOP * k, h - ScreenFx.DIORAMA_BOTTOM * k
  local b = batchOf("diorama")
  for _, t in ipairs(ScreenFx.DIORAMA_TAPS.top) do tap(b, copy, w, h, 0, top, t[1], t[2] * strength, 0) end
  for _, t in ipairs(ScreenFx.DIORAMA_TAPS.bottom) do tap(b, copy, w, h, bottom, h, t[1], 0, t[2] * strength) end
  flush(G, b, copy)
end

return ScreenFx
