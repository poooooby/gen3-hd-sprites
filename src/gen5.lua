-- Black and White, Fill Screen. Their battles are already in the game's own 3D arenas, but in a 4:3
-- picture: here they are painted on a layer as wide as the window, as the game does with its field
-- (src/gen4wide.lua). The arena is drawn through the battle's camera whatever it is painted on, so it
-- goes on to the edges by itself; the Pokemon, the gauges and the text stay where the game has them.
--
-- Battle Fit: a Pokemon whose head would pass the top of the picture is drawn just small enough to
-- show it, about the spot it stands on. The menus of the one-screen view stand it high up, still at
-- twice its art's size, though its platform is as far away as 1.3 times.

local Gen5 = {}

Gen5.DIM = 0.55    -- how much darker the arena is round a menu
Gen5.HEAD = 3      -- the rows kept free over a head

--- The size, 1 or less, at which a Pokemon `rows` tall over the ground (in its art), drawn `scale`
--- times with its feet at `ground`, stays under the row `top`.
function Gen5.fitted(rows, scale, ground, top)
  local room, tall = ground - top - Gen5.HEAD, rows * scale
  if tall <= 0 or room <= 0 or tall <= room then return 1 end
  return room / tall
end

--- The rows of a picture over the ground, at rest: `at` is Art:pose's (its frames' own box),
--- `frame` its movement.
function Gen5.rows(at, frame)
  return at.baseline * (frame.scale_y or 4096) / 4096 - (frame.translate_y or 0)
end

--- deps = { Wide = src/gen4wide.lua, option(key, default), log }. Returns the adapter: install(),
--- step(game), apply() the options, remove(); .active, .stats.
function Gen5.new(deps)
  local A = { active = false, fill = false, fit = false, stats = {} }
  local G, Wide = love.graphics, deps.Wide
  local undo

  function A.apply()
    A.fill = deps.option("fill_screen", true) == true
    A.fit = deps.option("battle_fit", true) == true
  end
  function A.step() end

  function A.install()
    if A.active then return true end
    local ok, err = pcall(function()
      local View = require("src.core.game5.battle.View")
      local Motion = require("src.core.game5.battle.Motion")
      local Party = require("src.core.game5.battle.BattleParty")
      local FieldLayer = require("src.core.ds.FieldLayer")
      for _, f in ipairs({ { View, "draw" }, { Motion, "camera" }, { Motion, "actor" }, { Party, "owns" }, { FieldLayer, "draw" } }) do
        if type(f[1]) ~= "table" or type(f[1][f[2]]) ~= "function" then error("the engine has no " .. f[2], 0) end
      end
      local top, art = 0, nil      -- the picture's first row, and its art, while a battle is drawn
      local actor = Motion.actor
      -- (the battle with nothing under way: a Pokemon's size at rest under this camera, which its
      -- way out of the Ball or into one is measured by)
      local still, of = {}, {}
      setmetatable(still, of)
      still.effect = false
      local function fitted(b, mon, back, camera, compact, ...)
        local p = actor(b, mon, back, camera, compact, ...)
        if not (A.fit and art and type(mon) == "table") then return p end
        of.__index = b
        local rest = b.effect and actor(still, mon, back, camera, compact, ...) or p
        local at, _, frame = art:pose(mon, 0, back)
        local size = Gen5.fitted(Gen5.rows(at, frame), rest.scale, rest.ground, top)
        if size < 1 then
          p.scale = p.scale * size
          A.stats.fitted = size
        end
        return p
      end
      Motion.actor = fitted
      local draw = View.draw
      local function first(view, ...)
        art = view.art
        local ok, err = pcall(draw, view, ...)
        art, top = nil, 0
        if not ok then error(err, 0) end
      end
      local function mine(view, b, time, screen, ...)
        local game = b.game
        if not (A.fill and game and screen ~= 2) then return first(view, b, time, screen, ...) end
        local more = { ... }
        Wide.draw(G, FieldLayer, game, true, game.host, function(layer)
          if not layer then return first(view, b, time, screen, unpack(more)) end
          A.stats.wide = (A.stats.wide or 0) + 1
          G.scale(2)
          local ox, oy = layer.x / 2, layer.y / 2
          top = -oy
          -- (one screen: the Bag and the party cover the arena, which isn't drawn then)
          if not screen and (Party.owns(b.mode) or b.mode == "bag") then
            view.art:background(b, b.age, Motion.camera(b, true))
            G.setColor(0, 0, 0, Gen5.DIM)
            G.rectangle("fill", -ox, -oy, 256 + 2 * ox, 192 + 2 * oy)
            G.setColor(1, 1, 1)
            return first(view, b, time, screen, unpack(more))
          end
          Wide.fills(G, ox, oy, function() first(view, b, time, screen, unpack(more)) end)
        end)
      end
      View.draw = mine
      undo = function()
        if View.draw == mine then View.draw = draw end
        if Motion.actor == fitted then Motion.actor = actor end
      end
    end)
    if not ok then return false, err end
    A.active = true
    A.apply()
    return true
  end

  function A.remove()
    if undo then undo() end
    undo, A.active = nil, false
  end

  return A
end

return Gen5
