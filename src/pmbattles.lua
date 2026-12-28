-- Papermon's Battle Scenes add-on (mod id papermon_battles) sets single battles in FireRed and
-- LeafGreen in a 3D scene of its own, with its own names, HP bars and Pokemon. A battle it takes,
-- WoobleView steps aside from as from a screen OmniUI draws (src/omni.lua): no Battle Fit, no
-- Fill Screen, no Battle Text Box, no Battle Scene and no HD pass, so the game draws the battle
-- its own way for the add-on to set. The battles it leaves (double battles, the Safari Zone,
-- ghosts, link battles; all of them with its option or Papermon off) are WoobleView's as ever.
--
-- Which battles it takes is its own answer. It takes one by hiding the game's names and HP bars:
-- the battle.status_hud_visible hook, wrapped at priority 1000 so that it answers last and leaves
-- a battle whose bars another mod already hid. WoobleView wraps the same hook just under it
-- (UNDER) and just over it (OVER), handing every answer on unchanged: shown under it and hidden
-- over it is a battle it took. The host asks as it draws the battle, after that frame's battle
-- pass has begun, so an answer holds for the next frame too.
--
-- A battle it took stays its own to the end, even through the frames it lets the game draw
-- (Oak's advice in the first battle dims the screen, and the add-on shows the game's own picture
-- then): WoobleView drawing those frames would set the battle in another world for a moment. The
-- host asks every frame of a battle and never between battles, so asks a few frames apart begin
-- a new battle, which is WoobleView's again unless the add-on takes that one.

return function(mod)
  local Pmb = { ID = "papermon_battles", UNDER = 999, OVER = 1001 }
  local frame, takenAt = 1, -10
  -- (this ask's answer under the add-on; nil outside an ask)
  local under
  -- (the last ask's frame, and whether this battle was taken: kept until a gap in the asks)
  local askedAt, held = -10, false
  Pmb.GAP = 3

  local function installed()
    local ok, found = pcall(function() return mod:find(Pmb.ID) end)
    return ok and found ~= nil
  end

  if mod.hooks and mod.hooks.wrap then
    mod.hooks:wrap("battle.status_hud_visible", function(nextHud, st)
      local v = nextHud(st)
      under = v
      return v
    end, Pmb.UNDER)
    mod.hooks:wrap("battle.status_hud_visible", function(nextHud, st)
      under = nil
      local v = nextHud(st)
      if frame - askedAt > Pmb.GAP then held = false end
      askedAt = frame
      if v == false and under ~= false and installed() then held = true end
      if held then takenAt = frame end
      under = nil
      return v
    end, Pmb.OVER)
  end

  --- Does the add-on draw this pass this frame (a battle it took, asked about this frame or the
  --- last)?
  function Pmb.aside(pass)
    return pass == "battle" and takenAt >= frame - 1
  end

  --- A frame is over (hd.endFrame).
  function Pmb.tick()
    frame = frame + 1
  end

  --- Join hd's step-aside (OmniUI's, when there is one) with the add-on's: a pass either draws
  --- is stepped aside from. Each is asked every time, so each keeps its own count of the frames.
  function Pmb.join(hd)
    local aside, tick, peek = hd.aside, hd.asideTick, hd.asidePeek
    hd.aside = function(pass)
      local other = aside ~= nil and aside(pass) == true
      return Pmb.aside(pass) or other
    end
    hd.asidePeek = function(pass)
      local other = peek ~= nil and peek(pass) == true
      return Pmb.aside(pass) or other
    end
    hd.asideTick = function()
      if tick then tick() end
      Pmb.tick()
    end
  end

  return Pmb
end
