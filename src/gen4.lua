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
-- are as fine as the game's own screen.

local Gen4 = {}

--- The graphics module battle/anim/Draw.lua paints with: love.graphics, but its two canvases stand
--- for finer ones (`dpi()` samples a DS pixel) and its shader is told of it. Where its shader is not
--- the one known here, all is as the game has it.
function Gen4.painter(G, dpi)
  local P = {}
  local fine = {}                    -- the painter's canvas -> { canvas, dpi }
  local real = {}                    -- its shader's stand-in -> the shader
  local able = false
  local function twin(c)
    local t = able and fine[c]
    if not t then return c end
    local d = dpi()
    if t.dpi ~= d then
      if t.canvas then t.canvas:release() end
      t.canvas, t.dpi = G.newCanvas(256, 192, { dpiscale = d }), d
      t.canvas:setFilter(d > 2 and "linear" or "nearest", "nearest")
    end
    return t.canvas
  end
  function P.newCanvas(w, h, settings)
    local c = G.newCanvas(w, h, settings)
    if w == 256 and h == 192 then fine[c] = {} end
    return c
  end
  function P.newShader(source, ...)
    if type(source) ~= "string" then return G.newShader(source, ...) end
    local head = "vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {"
    local a, b = source:find(head, 1, true)
    local shader
    if a then
      local text = source:sub(1, a - 1) .. "uniform float unit;\n"
        .. head:gsub("vec2 px%)", "vec2 at)") .. "\n vec2 px = at*unit;" .. source:sub(b + 1)
      local ok, made = pcall(G.newShader, text, ...)
      if ok then shader, able = made, true end
    end
    if not shader then return G.newShader(source, ...) end
    local stand = {}
    function stand:send(name, value, ...)
      if fine[value] then value = twin(value) end
      return shader:send(name, value, ...)
    end
    real[stand] = shader
    return stand
  end
  function P.setShader(s)
    local shader = s and real[s]
    if not shader then return G.setShader(s) end
    shader:send("unit", 1 / dpi())
    return G.setShader(shader)
  end
  function P.setCanvas(c, ...)
    if fine[c] then return G.setCanvas(twin(c)) end
    return G.setCanvas(c, ...)
  end
  function P.draw(what, ...)
    if fine[what] then what = twin(what) end
    return G.draw(what, ...)
  end
  return setmetatable(P, { __index = G })
end

local function need(t, name)
  if type(t) ~= "table" or type(t[name]) ~= "function" then error("the engine has no " .. name, 0) end
  return t[name]
end

--- deps = { World = src/gen4world.lua, option(key, default), log }. Returns the adapter:
--- install(game), step(game) each frame, apply() the options, remove(); .active, .stats.
function Gen4.new(deps)
  local A = { active = false, enabled = false, stats = {} }
  local G = love.graphics
  local world, undo, nothing = nil, {}, nil
  local fails = 0

  function A.apply() A.enabled = deps.option("battle_scene", "classic") ~= "classic" end

  local function fail(err)
    fails = fails + 1
    A.stats.error = tostring(err)
    if fails == 1 then deps.log:warn("Battle Scene: %s", tostring(err)) end
  end

  -- the battle's picture this frame, or nil: the game's own backdrop
  local spots = setmetatable({}, { __mode = "k" })
  local function backdrop(battle)
    local game = battle.game
    if not (A.enabled and world and fails < 3 and game and game.battle == battle and game.scene) then return nil end
    -- (a panel over the whole screen, the Bag or the party: nothing of the field shows)
    if battle.panel and not game.dualScreen then return nil end
    local spot = spots[battle]
    if spot == nil then
      local ok, s = pcall(world.spot, world, game, battle)
      if not ok then fail(s) end
      spot = ok and s or false
      spots[battle] = spot
      A.stats.spot = spot and ("%d,%d score %.2f"):format(spot.x, spot.z, spot.score) or "none"
    end
    if not spot then return nil end
    local ok, sheet, err = pcall(world.draw, world, game, spot)
    if ok and sheet then
      A.stats.drawn = (A.stats.drawn or 0) + 1
      return sheet
    end
    fail(ok and err or sheet)
    return nil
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
      world = deps.World.new(G)
      nothing = G.newCanvas(1, 1)
      local none = { nothing, nothing, nothing }

      -- (kept on the module: its painter is made once a run and outlives a set of mods)
      local dpiNow = { 2 }
      Draw.woobleviewDpi = Draw.woobleviewDpi or dpiNow
      dpiNow = Draw.woobleviewDpi
      local painter = Draw.woobleviewPainter or Gen4.painter(G, function() return dpiNow[1] end)
      Draw.woobleviewPainter = painter
      for _, name in ipairs({ "frame", "sparkle" }) do
        wrap(Draw, name, function(first)
          return function(g, ...) return first(g == G and painter or g, ...) end
        end)
      end

      wrap(View, "draw", function(first)
        return function(battle, ...)
          local game = battle.game
          dpiNow[1] = 2 * (game and game.modelDpi or 1)
          local ui = battle.ui
          local field = ui and ui.field
          -- (its field is loaded by its first draw, a black frame: nothing to lend it to before)
          local sheet = field and backdrop(battle)
          if not sheet then return first(battle, ...) end
          ui.pictures = ui.pictures or {}
          local pictures = ui.pictures
          local scene, near, far, scenery = field.scene, field.near, field.far, pictures.scenery
          field.scene, field.near, field.far = sheet, none, none
          pictures.scenery = { image = sheet, w = 512, h = 256 }
          local okD, errD = pcall(first, battle, ...)
          field.scene, field.near, field.far, pictures.scenery = scene, near, far, scenery
          if not okD then error(errD, 0) end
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
    world, A.active = nil, false
  end

  return A
end

return Gen4
