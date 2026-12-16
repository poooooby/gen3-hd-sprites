-- The cable car's poles and cable (Route 112, Mt. Chimney), as models (Battle Scene: Overworld).
--
-- The Lavaridge tileset draws them on the upper layer over the mountain: a pole is three cells
-- tall (its crossbar, its post, its foot with a shadow round it) and the cable a line across the
-- rock, from the map's edge to a pole's crossbar, from one pole to the next, from the last to the
-- station's wall. Painted flat on the relief they would lie on the ground; here they stand.
--
-- What of their tiles the lower layer does not draw alike is theirs: their tiles repeat the rock
-- under them, so the pole and the cable are the pixels that differ from it. The relief goes on
-- under both (their cells drawn less the quarters they are drawn on, the rock of the lower layer
-- behind them; the relief reads those cells as the rock, src/scene/relief_art.lua Art.plain).
--
-- A pole stands on the cell under its foot, like any model. The cable is a thin tube hung between
-- two cells (`span`): at each end it stands on that end's cell - the pole's foot, the cell at the
-- map's edge - and between them on both, by how far along it is. The heights of the ground under
-- the poles differ by whole levels and are the relief's: no single lift would join them.
--
-- Its heights: at a pole, the crossbar's (a cable drawn at row v there stands as far over the
-- pole's foot as v is above the foot's row); at the map's edge, as far over the ground there as at
-- its pole; at the station, level with its pole.
--
-- Ported from Emerald 3DS's scripts/voxel_cable.py (by Zallax and contributors, CC BY-NC-SA 4.0,
-- https://github.com/ZallaxDev/emerald-3ds; see LICENSE). Plain Lua: the drawing comes in as
-- `art` (Cable.models).

return function(K)
  local Cable = {}
  local floor, sqrt, cos, sin, pi = math.floor, math.sqrt, math.cos, math.sin, math.pi
  local min, max = math.min, math.max

  Cable.SECONDARY = "lavaridge"
  local PALETTE = 8
  local POLE_TILES, CABLE_TILES = {}, {}
  for _, t in ipairs({ 521, 522, 537, 538, 553, 554, 569, 570 }) do POLE_TILES[t] = true end
  for _, t in ipairs({ 768, 769, 784, 785, 786 }) do CABLE_TILES[t] = true end

  -- the pole, read off its drawing (16 x 48 from the cell over its crossbar's first row): the
  -- crossbar a bar along x of RADIUS_BAR, its centre drawn BAR_DROP rows under its first; the post
  -- RADIUS_POST across, a sleeve of RADIUS_FOOT round its foot (drawn from SLEEVE_AT rows under
  -- the crossbar's first); its plan SQUASH as deep as wide; the foot's front drawn FRONT rows over
  -- the drawing's last (the shadow's)
  local RADIUS_BAR, BAR_DROP, RADIUS_POST, RADIUS_FOOT = 2.5, 3.0, 3.0, 4.0
  local SLEEVE_AT, SQUASH, FRONT = 23, 0.75, 1.0
  -- the cable: a tube of this radius (drawn 3 rows across at 45 degrees)
  local RADIUS_CABLE = 1.25

  --- What a layout's pole and cable tiles draw that the lower layer under them does not: { [Y *
  --- 65536 + X] = { rgb (0xRRGGBB), kind ("pole" or "cable") } } in the layout's pixels.
  --- art: { w, h, metatile(x, y), entries(m), layerPixels(m, layer), cellImage(m, lowerOnly) }.
  function Cable.drawn(art)
    local out, any = {}, false
    for cy = 0, art.h - 1 do
      for cx = 0, art.w - 1 do
        local m = art.metatile(cx, cy)
        local e = art.entries(m)
        local kinds, has = {}, false
        for q = 0, 3 do
          local en = e and e[4 + q]
          if en then
            local t, pal = en % 1024, floor(en / 4096) % 16
            kinds[q] = pal == PALETTE and (POLE_TILES[t] and "pole" or CABLE_TILES[t] and "cable") or nil
            has = has or kinds[q] ~= nil
          end
        end
        if has then
          local up, lo = art.layerPixels(m, 1), art.cellImage(m, true)
          for j = 0, 15 do
            for i = 0, 15 do
              local kind = kinds[floor(j / 8) * 2 + floor(i / 8)]
              local c = up[j * 16 + i]
              if kind and c and c ~= lo[j * 16 + i] then
                out[(cy * 16 + j) * 65536 + cx * 16 + i] = { c, kind }
                any = true
              end
            end
          end
        end
      end
    end
    return out, any
  end

  -- the 8-connected groups of a set of pixel keys (Y * 65536 + X), each a list, in key order
  local function components(set)
    local keys = {}
    for k in pairs(set) do keys[#keys + 1] = k end
    table.sort(keys)
    local left, out = {}, {}
    for _, k in ipairs(keys) do left[k] = true end
    for _, start in ipairs(keys) do
      if left[start] then
        left[start] = nil
        local comp, todo = { start }, { start }
        while #todo > 0 do
          local p = table.remove(todo)
          local x, y = p % 65536, floor(p / 65536)
          for dy = -1, 1 do
            for dx = -1, 1 do
              local n = (y + dy) * 65536 + x + dx
              if left[n] then
                left[n] = nil
                comp[#comp + 1] = n
                todo[#todo + 1] = n
              end
            end
          end
        end
        out[#out + 1] = comp
      end
    end
    return out
  end

  --- A layout's poles and spans (voxel_cable.find). A pole: { cell = { x, y } of its foot, rect,
  --- pixels, top, bottom (its drawing's first and last rows), axis x, foot z, x0, x1 } in map
  --- pixels. A span: { pixels, line = { a, b } (v = a + b x), a, b = ends { kind, x, h, cell },
  --- x0, x1 }.
  function Cable.find(art, px)
    local poleSet, cable = {}, {}
    for k, d in pairs(px) do
      if d[2] == "pole" then poleSet[k] = true else cable[#cable + 1] = k end
    end
    local poles = {}
    for _, comp in ipairs(components(poleSet)) do
      local xmin, xmax, ymin, ymax = math.huge, -math.huge, math.huge, -math.huge
      for _, k in ipairs(comp) do
        local x, y = k % 65536, floor(k / 65536)
        xmin, xmax, ymin, ymax = min(xmin, x), max(xmax, x), min(ymin, y), max(ymax, y)
      end
      local cx = floor(floor((xmin + xmax) / 2) / 16)
      local fy = floor(ymax / 16)
      poles[#poles + 1] = { cell = { cx, fy }, rect = { cx, fy - 2, 1, 3 }, pixels = comp, top = ymin, bottom = ymax,
                            axis = cx * 16 + 8.0, foot = ymax - FRONT - RADIUS_FOOT * SQUASH + 0.5,
                            x0 = cx * 16, x1 = cx * 16 + 16 }
    end
    table.sort(poles, function(a, b) return a.axis < b.axis end)
    local W = art.w * 16
    -- the cable between the map's west edge, each pole's crossbar and the east
    local bounds = { { -1, nil } }
    for _, p in ipairs(poles) do bounds[#bounds + 1] = { p.x0, p } end
    bounds[#bounds + 1] = { W + 1, nil }
    local spans = {}
    for n = 1, #bounds - 1 do
      local pa, xb, pb = bounds[n][2], bounds[n + 1][1], bounds[n + 1][2]
      local lo, hi = pa and pa.x1 or 0, xb
      local pts, cols, xs = {}, {}, {}
      for _, k in ipairs(cable) do
        local x = k % 65536
        if lo <= x and x < hi then
          pts[#pts + 1] = k
          if not cols[x] then cols[x] = {}; xs[#xs + 1] = x end
          table.insert(cols[x], floor(k / 65536))
        end
      end
      if #pts > 0 then
        table.sort(xs)
        local count = #xs
        local cxs, vs = {}, {}
        local mx, mv = 0, 0
        for i, x in ipairs(xs) do
          local s = 0
          for _, y in ipairs(cols[x]) do s = s + y end
          vs[i], cxs[i] = s / #cols[x] + 0.5, x + 0.5
          mx, mv = mx + cxs[i], mv + vs[i]
        end
        mx, mv = mx / count, mv / count
        local sxx, sxv = 0, 0
        for i = 1, count do
          sxx = sxx + (cxs[i] - mx) ^ 2
          sxv = sxv + (cxs[i] - mx) * (vs[i] - mv)
        end
        local b = sxx ~= 0 and sxv / sxx or 0.0
        local a = mv - b * mx
        local function ending(pole, side)
          if pole then
            local x = pole.axis
            return { "pole", x, pole.foot - (a + b * x), pole.cell }
          end
          if (side == 0 and xs[1] == 0) or (side == 1 and xs[count] == W - 1) then
            local x = side == 0 and 0.0 or W
            local X = side == 0 and 0 or art.w - 1
            return { "edge", x, nil, { X, floor(floor(min(max(a + b * x, 0), art.h * 16 - 1)) / 16) } }
          end
          return { "free", side == 0 and xs[1] or xs[count] + 1, nil, nil }
        end
        local ea, eb = ending(pa, 0), ending(pb, 1)
        -- (a cable no pole holds: none such)
        if ea[1] == "pole" or eb[1] == "pole" then
          -- the end no pole holds: at the edge as high over its ground as the other over its pole's;
          -- at the station, level with its pole (and hung from it alone)
          if ea[1] ~= "pole" then ea = { ea[1], ea[2], eb[3], ea[1] == "edge" and ea[4] or eb[4] } end
          if eb[1] ~= "pole" then eb = { eb[1], eb[2], ea[3], eb[1] == "edge" and eb[4] or ea[4] } end
          spans[#spans + 1] = { pixels = pts, line = { a, b }, a = ea, b = eb, x0 = xs[1], x1 = xs[count] + 1 }
        end
      end
    end
    return poles, spans
  end

  -- a ring of `seg` points round p across the unit directions e1, e2, its drawing projected
  local function ring(p, e1, e2, r, seg, half)
    local out = {}
    for i = 0, seg - 1 do
      local t = 2 * pi * (i + (half and 0.5 or 0)) / seg
      local c, s = cos(t), sin(t)
      local x = p[1] + r * (c * e1[1] + s * e2[1])
      local y = p[2] + r * (c * e1[2] + s * e2[2])
      local z = p[3] + r * (c * e1[3] + s * e2[3])
      out[i + 1] = { x, y, z, x, z - y }
    end
    return out
  end

  -- a tube between two rings, its ends closed
  local function tube(mesh, lo, hi, tag)
    local n = #lo
    for i = 1, n do
      local j = i % n + 1
      mesh:poly({ lo[i], lo[j], hi[j], hi[i] }, 1.0, tag)
    end
    local back = {}
    for i = n, 1, -1 do back[#back + 1] = lo[i] end
    mesh:poly(back, 1.0, tag)
    mesh:poly(hi, 1.0, tag)
  end

  --- A pole's crossbar: a bar along x through (y, z), round, its drawing projected (x, z - y).
  function Cable.PoleBar(name, x0, x1, y, z, r, seg)
    seg = seg or 8
    return { name = name, emit = function(_, mesh)
      local rr = r / cos(pi / seg)
      tube(mesh, ring({ x0, y, z }, { 0, 1, 0 }, { 0, 0, 1 }, rr, seg), ring({ x1, y, z }, { 0, 1, 0 }, { 0, 0, 1 }, rr, seg),
        name .. "~proj")
    end }
  end

  --- The shadow drawn round a pole's foot: the drawing laid flat on the ground (a hair over it),
  --- over the rectangle x0-x1, z0-z1.
  function Cable.Decal(name, x0, x1, z0, z1, y)
    y = y or 0.1
    return { name = name, emit = function(_, mesh)
      local q = {}
      for k, p in ipairs({ { x0, z0 }, { x1, z0 }, { x1, z1 }, { x0, z1 } }) do q[k] = { p[1], y, p[2], p[1], p[2] - y } end
      mesh:poly(q, 1.0, name .. "~proj")
    end }
  end

  --- A cable: a straight tube from (x0, h0) to (x1, h1) over its drawn line v = a + b x (model
  --- pixels), each point (x, h, v + h): the 45-degree view sees it on its line whatever h is.
  function Cable.Tube(name, x0, x1, line, h0, h1, r, seg)
    r, seg = r or RADIUS_CABLE, seg or 6
    local function point(x)
      local f = (x - x0) / (x1 - x0)
      local h = h0 + (h1 - h0) * f
      return { x, h, line[1] + line[2] * x + h }
    end
    return { name = name, emit = function(_, mesh)
      local p0, p1 = point(x0), point(x1)
      local d = { p1[1] - p0[1], p1[2] - p0[2], p1[3] - p0[3] }
      local L = sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
      d = { d[1] / L, d[2] / L, d[3] / L }
      -- two directions across the tube (up x d, d x e1)
      local e1 = { d[3], 0, -d[1] }
      local n1 = sqrt(e1[1] ^ 2 + e1[3] ^ 2)
      e1 = { e1[1] / n1, 0, e1[3] / n1 }
      local e2 = { d[2] * e1[3] - d[3] * e1[2], d[3] * e1[1] - d[1] * e1[3], d[1] * e1[2] - d[2] * e1[1] }
      local rr = r / cos(pi / seg)
      tube(mesh, ring(p0, e1, e2, rr, seg, true), ring(p1, e1, e2, rr, seg, true), name .. "~proj")
    end }
  end

  -- a drawing of some of the layout's pixels over a rectangle of cells: { w, h, px (RGBA 0-1) }
  local function artOf(px, keys, rect)
    local x, y, w, h = rect[1], rect[2], rect[3], rect[4]
    local W, H = w * 16, h * 16
    local a = { w = W, h = H, px = {} }
    for i = 1, W * H * 4 do a.px[i] = 0 end
    for _, k in ipairs(keys) do
      local X, Y = k % 65536 - x * 16, floor(k / 65536) - y * 16
      if X >= 0 and Y >= 0 and X < W and Y < H then
        local c = px[k][1]
        local o = (Y * W + X) * 4
        a.px[o + 1], a.px[o + 2], a.px[o + 3], a.px[o + 4] = floor(c / 65536) / 255, floor(c / 256) % 256 / 255, c % 256 / 255, 1
      end
    end
    return a
  end

  local function rectOf(keys)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, k in ipairs(keys) do
      local x, y = floor((k % 65536) / 16), floor(floor(k / 65536) / 16)
      x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
    end
    return { x0, y0, x1 - x0 + 1, y1 - y0 + 1 }
  end

  -- the cells of a drawing with something on them: { "i,j" = true } and a list { { i, j } }
  local function ownedOf(a, w, h)
    local owned, core = {}, {}
    for j = 0, h - 1 do
      for i = 0, w - 1 do
        local hit = false
        for v = 0, 15 do
          for u = 0, 15 do
            if a.px[((j * 16 + v) * a.w + i * 16 + u) * 4 + 4] > 0 then hit = true; break end
          end
          if hit then break end
        end
        if hit then
          owned[i .. "," .. j] = true
          core[#core + 1] = { i, j }
        end
      end
    end
    return owned, core
  end

  local function round(x) return floor(x + 0.5) end

  --- Every model of a layout's cable car (voxel_cable.specs): { { name, rect = { x, y, w, h } (its
  --- map's cells), art, parts (a list), owned, core, span = { ax, ay, bx, by, x0, x1 } or nil } },
  --- a pole per pole and a cable per span, each standing where it is drawn; {} without any.
  function Cable.models(art, short)
    local px, any = Cable.drawn(art)
    if not any then return {} end
    local poles, spans = Cable.find(art, px)
    local out = {}
    for _, pole in ipairs(poles) do
      local x, y, w, h = pole.rect[1], pole.rect[2], pole.rect[3], pole.rect[4]
      local a = artOf(px, pole.pixels, pole.rect)
      local ox, oy = x * 16, y * 16
      local top = pole.top - oy
      local cx, cz = pole.axis - ox, pole.foot - oy
      local barY = cz - (top + BAR_DROP)
      local sleeve = cz + RADIUS_FOOT * SQUASH - (top + SLEEVE_AT)
      local owned, core = ownedOf(a, w, h)
      out[#out + 1] = { name = ("cable_car_pole_%s_%d_%d"):format(short, x, y), rect = pole.rect, art = a,
        owned = owned, core = core,
        parts = { K.ProjLathe("post", cx, cz, { { 0.0, RADIUS_FOOT }, { sleeve, RADIUS_FOOT }, { sleeve, RADIUS_POST },
                                                { barY, RADIUS_POST } }, SQUASH, 12),
                  Cable.PoleBar("bar", cx - 7.5, cx + 7.5, barY, cz, RADIUS_BAR),
                  Cable.Decal("shadow", cx - 5.5, cx + 5.5, cz - 1.0, h * 16.0) } }
    end
    for _, s in ipairs(spans) do
      local rect = rectOf(s.pixels)
      local x, y, w, h = rect[1], rect[2], rect[3], rect[4]
      local ox, oy = x * 16, y * 16
      local a = artOf(px, s.pixels, rect)
      local la, lb = s.line[1], s.line[2]
      local line = { la + lb * ox - oy, lb }
      local ka, xa, ha, ca = s.a[1], s.a[2], s.a[3], s.a[4]
      local kb, xb, hb, cb = s.b[1], s.b[2], s.b[3], s.b[4]
      -- the tube from its drawing's first column to its last (into the crossbar at a pole)
      local t0 = (s.x0 - (ka == "pole" and 2 or 0)) - ox
      local t1 = (s.x1 + (kb == "pole" and 2 or 0)) - ox
      local hA = ha + (hb - ha) * (t0 + ox - xa) / (xb - xa)
      local hB = ha + (hb - ha) * (t1 + ox - xa) / (xb - xa)
      local owned, core = ownedOf(a, w, h)
      -- hung from the end cells: the pole's foot or the edge's cell (the station's end from its pole
      -- alone)
      local same = ca[1] == cb[1] and ca[2] == cb[2]
      out[#out + 1] = { name = ("cable_car_cable_%s_%d_%d"):format(short, x, y), rect = rect, art = a,
        owned = owned, core = core, parts = { Cable.Tube("cable", t0, t1, line, hA, hB) },
        span = { ca[1] - x, ca[2] - y, cb[1] - x, cb[2] - y, round(xa - ox), same and round(xa - ox) + 16 or round(xb - ox) } }
    end
    return out
  end

  return Cable
end
