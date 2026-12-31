-- HeartGold and SoulSilver. These games draw nothing through the Renderer the other generations'
-- adapters hook (src/engine.lua): each screen is painted on the game's own 512 x 384 canvas. So this
-- file stands alone: main.lua starts it in their place, and it gives them Battle Scene, battles in
-- the game's own 3D world (src/gen4world.lua).
--
-- The battle's view (src/core/game4/battle/View.lua) draws, in order: the backdrop
-- (ui.field.scene), the ground under each side (far, near), the battlers, the boxes. View.draw is
-- wrapped to lend it the world's picture as the backdrop and nothing for the ground.
--
-- During a move the whole field is painted anew by battle/anim/Draw.lua, from a list of what the
-- move's script made of it: the backdrop is one of its layers (held.scenery, 512 x 256, repeating),
-- shaken, faded and tinted like the rest. It is lent the same picture, so a move plays over the
-- world. That painter works on a canvas of 256 x 192 real pixels, coarser than the world and the
-- battlers beside it: it takes the graphics module as an argument, and is given one whose canvases
-- are as fine as the game's own screen, and as wide as the battle.
--
-- Fill Screen paints the whole battle on a layer as wide as the window (src/gen4wide.lua): the
-- backdrop reaches its edges, the world's picture drawn wider or the game's own one mirrored; the
-- battlers, the boxes and the text stay where the game has them.

local floor, ceil = math.floor, math.ceil

local Gen4 = {}

Gen4.DIM = 0.55    -- how much darker the battle is round a menu

--- The graphics module battle/anim/Draw.lua paints with: love.graphics, but its two canvases stand
--- for finer and wider ones (`view()`: samples a DS pixel, the DS pixels more on each side, the backdrop) and
--- its shader is told of it. Where its shader is not the one known here, all is as the game has it.
--- `put(image, ...)`: draws one of its pictures that is not the backdrop (default: G.draw).
function Gen4.painter(G, view, put)
  put = put or function(...) return G.draw(...) end
  local P = {}
  local fine = {}                    -- the painter's canvas -> { canvas, dpi, ox, oy }
  local real = {}                    -- its shader's stand-in -> the shader
  local able = false
  local current                      -- the shader painting
  local ALL = { -4096, -4096, 4096, 4096 }
  local quads = setmetatable({}, { __mode = "k" })   -- its quad's stand-in -> { quad, at = its viewport }
  local function twin(c)
    local t = able and fine[c]
    if not t then return c end
    local d, ox, oy = view()
    ox, oy = ox or 0, oy or 0
    if t.dpi ~= d or t.ox ~= ox or t.oy ~= oy then
      if t.canvas then t.canvas:release() end
      t.canvas = G.newCanvas(256 + 2 * ox, 192 + 2 * oy, { dpiscale = d })
      t.dpi, t.ox, t.oy = d, ox, oy
      t.canvas:setFilter(d > 2 and "linear" or "nearest", "nearest")
    end
    return t.canvas, ox, oy
  end
  function P.newCanvas(w, h, settings)
    local c = G.newCanvas(w, h, settings)
    if w == 256 and h == 192 then fine[c] = {} end
    return c
  end
  function P.newShader(source, ...)
    if type(source) ~= "string" then return G.newShader(source, ...) end
    local head, lookup = "vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {", "Texel(mask,px/vec2(256.0,192.0))"
    local a, b = source:find(head, 1, true)
    local shader
    if a then
      local body = source:sub(b + 1)
      local m, n = body:find(lookup, 1, true)
      -- (the window of a move that covers one side of the picture ends with the picture's edge)
      if m then body = body:sub(1, m - 1) .. "Texel(mask,(clamp(px,vec2(0.5),vec2(255.5,191.5))+more)/(vec2(256.0,192.0)+2.0*more))" .. body:sub(n + 1) end
      local text = source:sub(1, a - 1) .. "uniform float unit;\nuniform vec2 more;\nuniform vec4 cell;\n"
        .. head:gsub("vec2 px%)", "vec2 at)") .. "\n vec2 px = at*unit - more;\n if (px.x < cell.x || px.y < cell.y || px.x >= cell.z || px.y >= cell.w) discard;" .. body
      local ok, made = pcall(G.newShader, text, ...)
      if ok then shader, able = made, true end
    end
    if not shader then return G.newShader(source, ...) end
    local stand = {}
    function stand:send(name, value, ...)
      if fine[value] then value = twin(value) end
      if name == "box" and type(value) == "table" then
        value = { value[1] <= 0 and -4096 or value[1], value[2] <= 0 and -4096 or value[2],
                  value[3] >= 255 and 4096 or value[3], value[4] >= 191 and 4096 or value[4] }
      end
      return shader:send(name, value, ...)
    end
    real[stand] = shader
    return stand
  end
  function P.setShader(s)
    local shader = s and real[s]
    if not shader then return G.setShader(s) end
    local d, ox, oy = view()
    shader:send("unit", 1 / d)
    shader:send("more", { ox or 0, oy or 0 })
    shader:send("cell", ALL)
    current = shader
    return G.setShader(shader)
  end
  function P.setCanvas(c, ...)
    if not fine[c] then return G.setCanvas(c, ...) end
    local t, ox, oy = twin(c)
    G.setCanvas(t)
    if ox and (ox > 0 or oy > 0) then
      G.origin()
      G.translate(ox, oy)
    end
  end
  function P.newQuad(...)
    local stand = {}
    function stand:setViewport(...) quads[stand].at = { ... } end
    quads[stand] = { quad = G.newQuad(...), at = { ... } }
    return stand
  end
  -- The backdrop repeats, and is looked up through a quad as wide as the picture, whole or a line at a
  -- time: it goes on to the edges. A move's own background is made for the DS picture, with anything
  -- at all past it: beside the picture its mirror image is painted.
  local function mirrored(ox, oy, paint)
    if not current then return paint() end
    for m = floor(-ox / 256), ceil(ox / 256) do
      for n = floor(-oy / 192), ceil(oy / 192) do
        -- (cut by the shader: a scissor takes whole units alone, a gap or a double line at 3.75
        -- samples to one)
        current:send("cell", { m * 256, n * 192, (m + 1) * 256, (n + 1) * 192 })
        G.push()
        if m % 2 == 0 then G.translate(m * 256, 0) else G.translate((m + 1) * 256, 0) G.scale(-1, 1) end
        if n % 2 == 0 then G.translate(0, n * 192) else G.translate(0, (n + 1) * 192) G.scale(1, -1) end
        paint()
        G.pop()
      end
    end
    current:send("cell", ALL)
  end
  local function wide(image)
    return image and type(image) ~= "string" and image.getWidth and image:getWidth() >= 256
  end
  function P.draw(what, a, b, c, ...)
    if fine[what] then
      local t, ox, oy = twin(what)
      if ox and a == nil and (ox > 0 or oy > 0) then return G.draw(t, -ox, -oy) end
      return G.draw(t, a, b, c, ...)
    end
    local _, ox, oy, scenery = view()
    ox, oy = ox or 0, oy or 0
    local kept = a ~= nil and quads[a]
    -- (not able: no shader of the game's was made for the wide picture. The backdrop alone, drawn with
    -- none by another mod's moves, goes on to the edges all the same)
    local plain = kept and what == scenery and G.getShader and G.getShader() == nil
    if not (able or plain) or ox <= 0 and oy <= 0 then
      if not kept then return put(what, a, b, c, ...) end
      kept.quad:setViewport(unpack(kept.at))
      return put(what, kept.quad, b, c, ...)
    end
    if not kept then
      if not (wide(what) and (a == nil or type(a) == "number")) then return put(what, a, b, c, ...) end
      return mirrored(ox, oy, function() G.draw(what, a, b) end)
    end
    local x, y, w, h, sw, sh = unpack(kept.at)
    if what == scenery and w == 256 then
      local top = h == 192 and oy or 0
      kept.quad:setViewport(x - ox, y - top, w + 2 * ox, h + 2 * top, sw, sh)
      return G.draw(what, kept.quad, (b or 0) - ox, (c or 0) - top)
    end
    kept.quad:setViewport(x, y, w, h, sw, sh)
    if wide(what) and (b == nil or type(b) == "number") then
      return mirrored(ox, oy, function() G.draw(what, kept.quad, b or 0, c or 0) end)
    end
    return put(what, kept.quad, b, c, ...)
  end
  return setmetatable(P, { __index = G })
end

local function need(t, name)
  if type(t) ~= "table" or type(t[name]) ~= "function" then error("the engine has no " .. name, 0) end
  return t[name]
end

--- deps = { World = src/gen4world.lua, Wide = src/gen4wide.lua, Size = src/gen4size.lua,
--- height(species), option(key, default), log }. Returns the adapter:
--- install(game), step(game) each frame, apply() the options, remove(); .active, .stats.
function Gen4.new(deps)
  local A = { active = false, enabled = false, stats = {} }
  local G = love.graphics
  local world, undo, nothing = nil, {}, nil
  local fails = 0

  local Wide = deps.Wide
  local FieldLayer
  local size = deps.Size and deps.Size.new({ G = G, height = deps.height }) or nil
  A.size = size
  function A.apply()
    if size then size.mode = deps.option("scene_sizes", "medium") end
    A.enabled = deps.option("battle_scene", "classic") ~= "classic"
    A.fill = Wide ~= nil and FieldLayer ~= nil and deps.option("fill_screen", true) == true
    if world then world.wide = A.fill end
  end

  local function fail(err)
    fails = fails + 1
    A.stats.error = tostring(err)
    if fails == 1 then deps.log:warn("Battle Scene: %s", tostring(err)) end
  end

  -- the battle's picture this frame (a sheet), or nil: the game's own backdrop
  local spots = setmetatable({}, { __mode = "k" })
  local function backdrop(battle, layer)
    local game = battle.game
    if not (A.enabled and world and fails < 3 and game and game.battle == battle and game.scene) then return nil end
    -- (a panel over the whole screen, the Bag or the party: nothing of the field shows)
    if battle.panel and not game.dualScreen then return layer and world.sheet and spots[battle] and world.sheet or nil end
    local spot = spots[battle]
    if spot == nil then
      local ok, s = pcall(world.spot, world, game, battle)
      if not ok then fail(s) end
      spot = ok and s or false
      spots[battle] = spot
      A.stats.spot = spot and ("%g,%g score %.2f"):format(spot.x, spot.z, spot.score) or "none"
    end
    if not spot then return nil end
    -- (over land's end, seen on a tall screen: the colour the game has behind its outdoor backdrops)
    local field = battle.ui and battle.ui.field
    if field and field.row and field.row.screen and field.row.screen < 9 then spot.sky = field.fill end
    local ok, sheet, err = pcall(world.draw, world, game, spot, layer)
    if ok and sheet then
      A.stats.drawn = (A.stats.drawn or 0) + 1
      return sheet
    end
    fail(ok and err or sheet)
    return nil
  end

  -- the game's own backdrop as wide as the layer: alone, and with the ground under both sides as the
  -- moves have it. Painted once for each battle's field and each size.
  local own = {}
  local function classic(field, layer)
    local ox, oy, dpi = layer.x / 2, layer.y / 2, 2 * layer.modelDpi
    if own.field ~= field or own.ox ~= ox or own.oy ~= oy or own.dpi ~= dpi then
      local o = { ox = ox, oy = oy, dpi = dpi, x0 = 0, y0 = 0, x1 = 256, y1 = 144 }
      -- (the picture ends under the text box)
      local quad = G.newQuad(0, 0, 256, 144, field.scene:getDimensions())
      own.bare = Wide.sheet(G, own.bare, o, function() G.draw(field.scene, quad) end)
      own.whole = Wide.sheet(G, own.whole, o, function() G.draw(field.scene, quad) end)
      -- (the ground isn't mirrored: each Pokemon has one)
      G.push("all")
      G.reset()
      G.setCanvas(own.whole.image)
      for i = 1, 2 do G.draw(field.far[i], 64 + i * 64, 56) end
      for i = 1, 3 do G.draw(field.near[i], (i - 1) * 64, 120) end
      G.pop()
      own.field, own.ox, own.oy, own.dpi = field, ox, oy, dpi
    end
    return own.bare, own.whole
  end

  -- whether a menu covers the battle's picture (one screen: View.draw's own rule)
  local function covered(battle)
    if battle.game.dualScreen then return false end
    if battle.panel then return true end
    return battle.phase == "choose" and battle.menu ~= "field" and battle.ui.bottomShown ~= false
  end

  -- a module's function replaced, the first one kept for remove()
  local function wrap(module, name, make)
    local first = need(module, name)
    module[name] = make(first)
    local mine = module[name]
    undo[#undo + 1] = function() if module[name] == mine then module[name] = first end end
  end

  function A.install()
    if A.active then return true end
    local ok, err = pcall(function()
      local View = require("src.core.game4.battle.View")
      local Draw = require("src.core.game4.battle.anim.Draw")
      local Widgets = require("src.core.game4.battle.Widgets")
      need(View, "draw") need(Draw, "frame") need(Draw, "sparkle") need(Widgets, "new")
      -- (an engine without the layer: its battles stay 4:3)
      local okL, L = pcall(require, "src.core.ds.FieldLayer")
      FieldLayer = okL and type(L) == "table" and type(L.draw) == "function" and L or nil
      world = deps.World.new(G, Wide)
      nothing = G.newCanvas(1, 1)
      local none = { nothing, nothing, nothing }

      -- (kept on the module: its painter is made once a run and outlives a set of mods)
      local now = { 2, 0, 0 }
      Draw.woobleviewView = Draw.woobleviewView or now
      now = Draw.woobleviewView
      local painter = Draw.woobleviewPainter or Gen4.painter(G, function() return now[1], now[2], now[3], now[4] end,
        function(...) if now.put then return now.put(...) end return G.draw(...) end)
      Draw.woobleviewPainter = painter
      for _, name in ipairs({ "frame", "sparkle" }) do
        wrap(Draw, name, function(first)
          return function(g, ...) return first(g == G and painter or g, ...) end
        end)
      end

      -- 3D Sizing (an engine without what it draws through: the game's own sizes)
      if size then
        local okS, Motion, Show, Animation, Portrait, Shiny = pcall(function()
          local M, S = require("src.core.game4.battle.MotionView"), require("src.core.game4.battle.anim.Show")
          local An, P = require("src.core.game4.battle.Animation"), require("src.core.game4.battle.Portrait")
          local Sh = require("src.core.game4.battle.Shiny")
          need(M, "battler") need(S, "picture") need(Sh, "of")
          for _, n in ipairs({ "body", "look", "center", "doll" }) do need(An, n) end
          for _, n in ipairs({ "get", "timing", "shadow" }) do need(P, n) end
          return M, S, An, P, Sh
        end)
        if okS then
          size.Animation, size.Portrait, size.Shiny = Animation, Portrait, Shiny
          wrap(Motion, "battler", function(first)
            return function(g, battle, mon)
              if not (size.on and g == G) then return first(g, battle, mon) end
              return size:battler(first, g, battle, mon)
            end
          end)
          wrap(Show, "picture", function(first)
            return function(show, pic, ...) return size:seen(show, pic, first(show, pic, ...)) end
          end)
          now.put = function(...) return size:paint(G.draw, ...) end
          undo[#undo + 1] = function() now.put = nil end
        else deps.log:warn("3D Sizing: %s", tostring(Motion)) end
      end

      wrap(View, "draw", function(first)
        local function paint(battle, layer, ...)
          local game, ui = battle.game, battle.ui
          now[1] = 2 * (layer and layer.modelDpi or game and game.modelDpi or 1)
          now[2], now[3] = layer and layer.x / 2 or 0, layer and layer.y / 2 or 0
          local field = ui and ui.field
          -- (its field is loaded by its first draw, a black frame: nothing to lend it to before)
          local sheet = field and backdrop(battle, layer)
          if not sheet and not (layer and field) then return first(battle, ...) end
          ui.pictures = ui.pictures or {}
          local pictures = ui.pictures
          local scene, near, far, scenery = field.scene, field.near, field.far, pictures.scenery
          local whole = sheet
          if size and size.Animation then
            size.on = sheet ~= nil and size.mode ~= "off"
            size.ox, size.oy = now[2], now[3]
            if size.on then
              local okS, errS = pcall(size.begin, size, battle)
              if not okS then size.on = false fail(errS) end
            end
          end
          if sheet then field.near, field.far = none, none
          else sheet, whole = classic(field, layer) end
          field.scene = layer and nothing or sheet.image
          pictures.scenery = { image = whole.image, w = whole.w, h = whole.h }
          now[4] = whole.image
          local args = { ... }
          local function draw()
            if layer then
              G.push("all")
              G.scale(2)
              G.setColor(1, 1, 1)
              Wide.lay(G, sheet, covered(battle) and Gen4.DIM or 0)
              G.pop()
            end
            return first(battle, unpack(args))
          end
          local okD, errD
          if layer then okD, errD = pcall(Wide.fills, G, now[2], now[3], draw) else okD, errD = pcall(draw) end
          field.scene, field.near, field.far, pictures.scenery = scene, near, far, scenery
          if size then size.on, size.battle = false, nil end
          if not okD then error(errD, 0) end
        end
        return function(battle, ...)
          local game = battle.game
          if not (A.fill and game and game.battle == battle) then return paint(battle, nil, ...) end
          local args = { ... }
          Wide.draw(G, FieldLayer, game, false, game.options, function(layer) paint(battle, layer, unpack(args)) end)
        end
      end)
    end)
    if not ok then
      A.remove()
      return false, err
    end
    A.active = true
    A.apply()
    return true
  end

  --- Each frame: the map's battle spots searched a little while its field is up, and a battle's
  --- world made ready during the swirl into it.
  local made
  function A.step(game)
    if not (A.active and A.enabled and world and type(game) == "table") or game.title then return end
    local battle = game.battle
    if battle then
      if not battle.transition or made == battle then return end
      local ok, done = pcall(world.ready, world, game, battle)
      if not ok then fail(done) end
      if done or not ok then made = battle end
      return
    end
    made = nil
    local ok, err = pcall(world.plan, world, game)
    if not ok then fail(err) end
  end

  function A.remove()
    for i = #undo, 1, -1 do undo[i]() end
    undo = {}
    if world then world:release() end
    for _, k in ipairs({ "bare", "whole" }) do if own[k] then own[k].image:release() end end
    own, world, A.active = {}, nil, false
  end

  return A
end

return Gen4
