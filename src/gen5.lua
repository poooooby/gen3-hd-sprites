-- Black and White, Fill Screen. Their battles are already in the game's own 3D arenas, but in a 4:3
-- picture: here they are painted on a layer as wide as the window, as the game does with its field
-- (src/gen4wide.lua). The arena is drawn through the battle's camera whatever it is painted on, so it
-- goes on to the edges by itself; the Pokemon, the gauges and the text stay where the game has them.

local Gen5 = {}

Gen5.DIM = 0.55    -- how much darker the arena is round a menu

--- deps = { Wide = src/gen4wide.lua, option(key, default), log }. Returns the adapter: install(),
--- step(game), apply() the options, remove(); .active, .stats.
function Gen5.new(deps)
  local A = { active = false, fill = false, stats = {} }
  local G, Wide = love.graphics, deps.Wide
  local undo

  function A.apply() A.fill = deps.option("fill_screen", true) == true end
  function A.step() end

  function A.install()
    if A.active then return true end
    local ok, err = pcall(function()
      local View = require("src.core.game5.battle.View")
      local Motion = require("src.core.game5.battle.Motion")
      local Party = require("src.core.game5.battle.BattleParty")
      local FieldLayer = require("src.core.ds.FieldLayer")
      for _, f in ipairs({ { View, "draw" }, { Motion, "camera" }, { Party, "owns" }, { FieldLayer, "draw" } }) do
        if type(f[1]) ~= "table" or type(f[1][f[2]]) ~= "function" then error("the engine has no " .. f[2], 0) end
      end
      local first = View.draw
      local function mine(view, b, time, screen, ...)
        local game = b.game
        if not (A.fill and game and screen ~= 2) then return first(view, b, time, screen, ...) end
        local more = { ... }
        Wide.draw(G, FieldLayer, game, true, game.host, function(layer)
          if not layer then return first(view, b, time, screen, unpack(more)) end
          A.stats.wide = (A.stats.wide or 0) + 1
          G.scale(2)
          local ox, oy = layer.x / 2, layer.y / 2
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
      undo = function() if View.draw == mine then View.draw = first end end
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
