-- The Gen 1 seams (Red, Blue, Yellow), wrapped by src/engine.lua's install once its Renderer
-- seams are checked (Gen1.prepare checks these first, so nothing is wrapped when one is missing):
--
--   BattleState:drawClassic  the ORIGINAL battle layout's draw (src/battle/BattleState.lua); the
--                          battle pass starts here. The battle draws its HUDs and text box into a
--                          gray canvas together with the white field, colours that canvas zone by
--                          zone (drawZonePass), then draws the Pokemon over it. Battle Fit needs
--                          the field and the UI apart (the UI over the scene, after the UI seam):
--                          with the fit on, the field is drawn without them (drawHUDs and
--                          drawTextArea skipped), then the UI seam, then the HUDs and the text box
--                          on a canvas of their own, coloured by the same zone pass.
--
--   Game:draw              a frame whose lowest drawn state is a whole screen of its own (the
--                          title, the intro, Oak's speech, the naming screens, the Pokedex,
--                          the party, the bag, the options, a menu opened over an ORIGINAL
--                          battle ...: an opaque state that is neither the overworld nor a
--                          battle) is a "screen" pass (src/engine.lua's Renderer:beginFrame
--                          wrapper asks Engine.fullScreen): with Fill Screen it fills the screen
--                          as one picture. Not while a WIDE or world-backed battle is on the
--                          stack (the game shows it around the menu).
--
--   WideBattle.draw        the WIDE layout's draw (src/battle/WideBattle.lua, a 304x144 canvas);
--                          the battle pass starts here too (layout "gen1_wide"). Its HUDs and
--                          text box are its own locals, drawn after the Pokemon and the move
--                          animation; each first asks the battle statusHUDVisible or
--                          bottomUIVisible, so with the fit on those are shadowed on the battle
--                          for the frame and the first ask is the UI seam. The intro's party
--                          balls (drawBallRow, drawn before the animation) are held back until
--                          the seam, so they stay with the UI. With the EXTENDED HUD (its HUD
--                          drawn in window space) the battle is drawn the game's usual way.
--
--   BattleState:bgMode     BATTLE BG (the engine's option: WHITE, BLACK or WORLD), what fills the
--                          screen round the 160x144 battle. WORLD leaves the battle see-through
--                          (isOpaque false), so the map is drawn under it and dimmed; with Fill
--                          Screen the battle is the whole screen, there is nothing round it, and
--                          the map drawn and dimmed under the filled battle broke its picture
--                          (with a SHADER FX preset, its top rows ran up the screen). So while
--                          WoobleView fills the battle (Gen1.fillsBattle) a WORLD battle is
--                          answered WHITE, and each battle draw puts isOpaque back in step (a
--                          Fill Screen turned on or off mid-battle). Not for a battle WoobleView
--                          leaves to the game (another mod's arena, Facets, WIDE's EXTENDED HUD).
--
--   DexEntryMenu.draw, SummaryMenu.draw   the Pokedex entry and the summary (the status screen):
--                          a dex pass (src/engine.lua's wrapDex), so a sprite mod's tagged pic is
--                          drawn at window resolution; with Fill Screen they are screen passes
--                          already. Both draw their pic mirrored (sx -1), which the HD frame
--                          follows; a pic in the four shades (every colour mode but ADVANCED) is
--                          coloured by the screen's palettes as the cart's is (spec.shades).
--
-- A battle another mod draws over a world of its own (Terrarium's 3D arena: its
-- BattleState:draw sets the Renderer's world override before the game's draw runs) is drawn the
-- game's usual way, as is any battle whose drawClassic another mod replaced before this one was
-- loaded (it is called through, not around). So is every battle while Facets runs its Game Boy
-- parts (Gen1.facets): its BATTLE BG clears the battle's sheet in drawHUDs and lays its scene
-- under drawZonePass's picture, which the split draw (the HUDs on a canvas of their own) broke
-- (no Pokemon over a scene, its borders round a filled battle). Facets takes the lead: its
-- scenes, boxes and borders round the game's own screen. BATTLE BG WORLD is then the game's too.

local Gen1 = {}

-- The ORIGINAL battle screen (160x144), from pokered's tile layout: the text box's top at row
-- 96 (hlcoord 0,12); the enemy's pic in the 7x7 tile slot at hlcoord 12,0 (x 96-152, feet at
-- y 56); the player's back pic at hlcoord 1,5, its feet on the text box (x 8-64, y 40-96);
-- the enemy's HUD in the zone at tiles 1,0-10,3 and the player's at 9,7-19,11 (with its bracket
-- line). No pads, no wallpaper: the field is the palette's paper colour.
Gen1.LAYOUTS = {
  gen1_og = {
    focus = { 80, 96 }, feetY = 56, feetMax = 58,
    split = 44, spanDefault = { 0, 160 },
    pads = { enemy = { 96, 152 }, player = { 8, 64 } }, inwardMax = 32,
    ui = { enemy = { 8, 0, 88, 32 }, player = { 72, 56, 160, 96 }, text = { -1e4, 96, 1e4, 1e4 } },
    backTopMin = 32, extraMax = 40,
    -- no side shift: the move animations' sprites are placed in the cart's coordinates
    enemyX = 124, playerX = 36, shiftMax = 0,
    ground = false,
    -- the back pic stands on the text box (no pad to tuck): a rising camera lowers it with
    -- the line
    padTop = 96, padRows = 0, padTuck = 0,
    -- a Pokemon's room, clear of the UI (one too big for it is shrunk to fit): the enemy (its
    -- box at x 96-152, from the screen's top) out to its HUD (x 88) and the screen's edge; the
    -- player's up to the enemy's HUD's bottom (row 32: its 64-row box, feet on row 96, is there)
    -- and out to the screen's edge (its box at x 8-72, its own HUD from x 72)
    fitRoom = { enemy = { up = 0, left = 8, right = 8 }, player = { up = 0, left = 8 } },
  },
  -- The WIDE battle screen (304x144, src/battle/WideBattle.lua): the field above row 104
  -- (FIELD_BOTTOM), the message and menu windows below it. Each side is the ORIGINAL's 160x144
  -- placement moved into a region of its own: the player's by (20, 8) (its back pic at x 28-84,
  -- y 48-104, its feet on the windows), the enemy's by (136, 0) (x 232-288, feet at y 56). The
  -- enemy's status panel at (0, 0), 16x4 tiles; the player's at (184, 56), 15x5 tiles, under
  -- the enemy's pic.
  gen1_wide = {
    focus = { 152, 104 }, feetY = 56, feetMax = 58,
    split = 44, spanDefault = { 0, 304 },
    pads = { enemy = { 232, 288 }, player = { 28, 84 } }, inwardMax = 32,
    ui = { enemy = { 0, 0, 128, 32 }, player = { 184, 56, 304, 96 }, text = { -1e4, 104, 1e4, 1e4 } },
    backTopMin = 32, extraMax = 40,
    -- no side shift: the move animations are moved as a group by WideBattle.animationOffset
    enemyX = 260, playerX = 56, shiftMax = 0,
    ground = false,
    padTop = 104, padRows = 0, padTuck = 0,
    -- (the player's 64-row box from row 40, its feet on the windows at 104)
    fitRoom = { enemy = { up = 0, left = 8, right = 8 }, player = { up = 8, left = 8, right = 8 } },
  },
}

local function noop() end

--- Check the Gen 1 seams (raises when one is missing, before anything is wrapped) and return
--- the function that wraps them, which src/engine.lua calls once its own seams are in place.
--- Does WoobleView fill this frame's battle (the battle pass on, Battle Fit and Fill Screen)?
function Gen1.fillsBattle(hd)
  return (hd.enabled.battle and hd.fit.enabled and hd.fit.fill) and true or false
end

--- Is Facets running (enabled for this game; in Red, Blue and Yellow its Game Boy parts: BATTLE
--- BG, BATTLE UI, its windows)? It takes the lead in their battles (see the header). Asked of
--- Engine.modRunning (main.lua) each battle frame until it answers yes, then kept (its wraps
--- stay in place once it has started).
local facetsOn = false
function Gen1.facets(Engine)
  if facetsOn then return true end
  facetsOn = type(Engine.modRunning) == "function" and Engine.modRunning("facets") == true
  return facetsOn
end

function Gen1.prepare(Engine, hd)
  local need, ours = Engine.need, Engine.ours
  local BattleState = require("src.battle.BattleState")
  local drawClassic = need(BattleState, "drawClassic")
  need(BattleState, "drawHUDs")
  need(BattleState, "drawTextArea")
  need(BattleState, "drawZonePass")
  need(BattleState, "colorMode")
  -- BATTLE BG (optional: without it the engine has no WORLD battle to overrule)
  local bgMode = type(BattleState.bgMode) == "function" and BattleState.bgMode or nil
  local okT, Timing = pcall(require, "src.core.Timing")
  if not okT then Timing = nil end
  -- the WIDE layout (optional: without it a WIDE battle is drawn the game's usual way)
  local okW, WideBattle = pcall(require, "src.battle.WideBattle")
  local wideDraw = okW and type(WideBattle) == "table" and type(WideBattle.draw) == "function"
    and type(BattleState.statusHUDVisible) == "function" and type(BattleState.bottomUIVisible) == "function"
    and type(BattleState.drawBallRow) == "function" and WideBattle.draw or nil
  for name, L in pairs(Gen1.LAYOUTS) do hd.layouts[name] = L end
  hd.useLayout("gen1_og")
  Engine.fullScreen, Engine.fieldBusy = nil, nil
  -- the Pokedex entry (also shown over a battle after a catch) and the summary
  Engine.dexModules = { "src.ui.DexEntryMenu", "src.ui.SummaryMenu" }

  -- a whole screen (optional: without it every screen keeps the game's framing)
  local okG, Game = pcall(require, "src.core.Game")
  local gameDraw = okG and type(Game) == "table" and type(Game.draw) == "function" and Game.draw or nil
  local whole = false
  if gameDraw then
    Engine.fullScreen = function() return whole end
  end

  -- the sprites the Renderer draws again over the UI canvas once it is blitted (OG RED's
  -- object-palette sprites: the intro's, the diploma's, a battle's party balls:
  -- PaletteFX.markUiSpriteRedraw), drawn where a filled screen put its UI (hd.uiMap), and
  -- taken off the Renderer's list
  local okPF, PaletteFX = pcall(require, "src.render.PaletteFX")
  Engine.overUi = nil
  if okPF and type(PaletteFX) == "table" and type(PaletteFX.uiSpriteRedraws) == "function" then
    Engine.overUi = function(_, map)
      local list = PaletteFX.uiSpriteRedraws()
      if not (type(list) == "table" and list[1]) then return end
      local G = love.graphics
      local X, U, Uy = map.x, map.sx, map.sy
      G.push("all")
      G.setShader()
      G.setBlendMode("alpha", "alphamultiply")
      for i = 1, #list do
        local r = list[i]
        local c = r.clip
        -- (an upright battle's top band moved up: a sprite above its split goes with it)
        local top = map.banded and r.y < map.split
        local Y = top and map.topY or map.y
        local b = map.banded and (top and map.topBox or map.lowBox) or map.box
        local x1, y1, x2, y2 = b[1], b[2], b[1] + b[3], b[2] + b[4]
        if c then
          x1, y1 = math.max(x1, X + c[1] * U), math.max(y1, Y + c[2] * Uy)
          x2, y2 = math.min(x2, X + (c[1] + c[3]) * U), math.min(y2, Y + (c[2] + c[4]) * Uy)
        end
        if x2 > x1 and y2 > y1 then
          -- (the screen's box over its every pixel; a sprite's own clip as it is)
          if c then G.setScissor(x1, y1, x2 - x1, y2 - y1) else hd.scissorOver(x1, y1, x2 - x1, y2 - y1) end
          local col = r.color
          G.setColor(col and col[1] or 1, col and col[2] or 1, col and col[3] or 1, col and col[4] or 1)
          local sx, sy = U * (r.sx or 1), Uy * (r.sy or 1)
          if r.quad then
            G.draw(r.image, r.quad, X + r.x * U, Y + r.y * Uy, 0, sx, sy)
          else
            G.draw(r.image, X + r.x * U, Y + r.y * Uy, 0, sx, sy)
          end
        end
      end
      G.pop()
      for i = #list, 1, -1 do list[i] = nil end
    end
  end

  -- the HUDs and the text box, on a canvas of their own (the field's size)
  local uiCanvas
  local function canvasFor(w, h)
    if not (uiCanvas and uiCanvas:getWidth() == w and uiCanvas:getHeight() == h) then
      if uiCanvas and uiCanvas.release then pcall(uiCanvas.release, uiCanvas) end
      uiCanvas = hd.real.newCanvas(w, h, { dpiscale = 1 })
      uiCanvas:setFilter("nearest", "nearest")
    end
    return uiCanvas
  end

  -- the window shake drawClassic draws with (SE_SHAKE_SCREEN, the enemy-hit shake)
  local function shake(battle)
    local fx = battle.fx
    local sx = (fx and fx.shakeX) or 0
    local sy = (fx and fx.shakeY) or 0
    if sx == 0 and sy == 0 and fx and fx.shake and fx.shake > 0 then
      sx = (battle.frame or 0) % 4 < 2 and 2 or -2
    end
    return sx, sy
  end

  --- The ORIGINAL battle, its field and its UI apart (see the header). The HUDs and the text box
  --- are the class's own (another mod's wrappers of them included), asked for when drawn.
  local function drawSplit(battle)
    battle.drawHUDs, battle.drawTextArea = noop, noop
    local ok, err = pcall(drawClassic, battle)
    battle.drawHUDs, battle.drawTextArea = nil, nil
    if not ok then error(err, 0) end
    hd.seam("ui")
    local G = love.graphics
    local prev = G.getCanvas()
    local c = canvasFor(160, 144)
    local slide = (battle.introSlide or 0) * ((Timing and Timing.BATTLE_SLIDE_PX_PER_FRAME) or 2)
    G.push("all")
    G.setCanvas(c)
    G.origin()
    G.setScissor()
    G.clear(0, 0, 0, 0)
    G.setColor(1, 1, 1, 1)
    local okU, errU = pcall(function()
      battle:drawHUDs(slide)
      battle:drawTextArea()
    end)
    G.pop()
    G.setCanvas(prev)
    if not okU then error(errU, 0) end
    local sx, sy = shake(battle)
    battle:drawZonePass(c, sx, sy)
    G.setColor(1, 1, 1, 1)
  end

  --- The WIDE battle with its scene and UI apart (see the header): the battle's methods it asks
  --- first for its HUDs and text box are shadowed for the frame (the battle's own, or another
  --- mod's on the instance, are called through), and the first ask is the UI seam.
  local function drawWideSplit(battle, ...)
    local askHUD, askText, ballRow = battle.statusHUDVisible, battle.bottomUIVisible, battle.drawBallRow
    local ownHUD, ownText, ownBall = rawget(battle, "statusHUDVisible"), rawget(battle, "bottomUIVisible"),
      rawget(battle, "drawBallRow")
    local seamed, held = false, nil
    local function seam()
      if seamed then return end
      seamed = true
      hd.seam("ui")
      if held then
        for i = 1, #held do ballRow(battle, unpack(held[i], 1, held[i].n)) end
      end
    end
    battle.statusHUDVisible = function(b, ...) seam(); return askHUD(b, ...) end
    battle.bottomUIVisible = function(b, ...) seam(); return askText(b, ...) end
    battle.drawBallRow = function(b, ...)
      if seamed then return ballRow(b, ...) end
      held = held or {}
      held[#held + 1] = { n = select("#", ...), ... }
    end
    local ok, err = pcall(wideDraw, battle, ...)
    battle.statusHUDVisible, battle.bottomUIVisible, battle.drawBallRow = ownHUD, ownText, ownBall
    if not ok then error(err, 0) end
    -- (a frame that drew no UI, a blanked field: its held balls are still drawn)
    if not seamed and held then
      seamed = true
      for i = 1, #held do ballRow(battle, unpack(held[i], 1, held[i].n)) end
    end
  end

  -- another mod's world under this battle (Terrarium's arena), set for this frame
  local function arena(battle)
    local game = battle.game
    local renderer = game and game.renderer
    return renderer ~= nil and renderer.worldOverride ~= nil
  end
  -- a battle left to the game: another mod's arena, or Facets in the lead (see the header);
  -- counted by which
  local function leftToGame(battle)
    if Gen1.facets(Engine) then
      hd.stats.gen1Facets = (hd.stats.gen1Facets or 0) + 1
      return true
    end
    if arena(battle) then
      hd.stats.gen1Arena = (hd.stats.gen1Arena or 0) + 1
      return true
    end
    return false
  end

  --- Is this frame a whole screen of its own (see the header)? Read off the state stack the
  --- way Game:draw reads it.
  local function wholeScreen(game)
    local stack = game.stack
    if not (type(stack) == "table" and stack.visibleBase and type(stack.states) == "table") then
      return false
    end
    local base = stack:visibleBase()
    local state = stack.states[base]
    if type(state) ~= "table" or state == game.overworld then return false end
    -- a battle draws its own pass; a WIDE battle or a world-backed one shows around a menu
    -- (by the class's own method: a screen's proxy may answer any method name)
    if state.isWideBattleLayout ~= nil and state.isWideBattleLayout == BattleState.isWideBattleLayout then
      return false
    end
    if Game.drawBaseInStack and Game.drawBaseInStack(stack, base) ~= base then return false end
    if Game.wideBattleInStack and Game.wideBattleInStack(stack) then return false end
    return true
  end

  local function drawn(...)
    whole = false
    return ...
  end

  -- the phases that wait for the player (src/battle/BattleState.lua); any other is a turn
  -- playing, and Battle Fit only pulls out meanwhile (hd.setTurn)
  local WAITING = { menu = true, moveSelect = true, mimicSelect = true }

  -- BATTLE BG's WORLD answered WHITE while WoobleView fills the battle (see the header). inBg:
  -- the battle's own extendedHUD asks bgMode again, and is answered the player's setting
  local inBg = false
  local function worldBg(battle, ...)
    local mode = bgMode(battle, ...)
    if mode ~= "world" or inBg or not Gen1.fillsBattle(hd) or Gen1.facets(Engine) then return mode end
    inBg = true
    local okA, onArena = pcall(arena, battle)
    local okE, extended = true, false
    if type(battle.extendedHUD) == "function" then okE, extended = pcall(battle.extendedHUD, battle) end
    inBg = false
    if not okA or onArena or not okE or extended then return mode end
    hd.stats.gen1WorldBg = (hd.stats.gen1WorldBg or 0) + 1
    return "white"
  end
  -- the battle's opacity, as the game sets it from bgMode when it starts (enter)
  local function opaqueInStep(battle)
    if bgMode and type(battle) == "table" and type(battle.isOpaque) == "boolean" then
      local ok, mode = pcall(battle.bgMode, battle)
      if ok and type(mode) == "string" then battle.isOpaque = mode ~= "world" end
    end
  end
  local function noteTurn(battle)
    if not (hd.setTurn and type(battle) == "table") then return end
    -- (a move's animation counts wherever it plays: animPlaying)
    hd.setTurn(not WAITING[battle.phase] or battle.animPlaying == true)
  end

  return function()
    if gameDraw and not ours[gameDraw] then
      Game.draw = function(self, ...)
        local ok, full = pcall(wholeScreen, self)
        whole = ok and full == true
        return drawn(gameDraw(self, ...))
      end
      ours[Game.draw] = true
    end
    if wideDraw and not ours[wideDraw] then
      WideBattle.draw = function(battle, ...)
        opaqueInStep(battle)
        if leftToGame(battle) then return wideDraw(battle, ...) end
        local okE, extended = pcall(battle.extendedHUD, battle)
        if (okE and extended) or not okE then
          hd.stats.gen1WideSkipped = (hd.stats.gen1WideSkipped or 0) + 1
          return wideDraw(battle, ...)
        end
        hd.useLayout("gen1_wide")
        noteTurn(battle)
        local okP, errP = pcall(hd.beginPass, "battle", love.graphics.getCanvas())
        if not okP then hd.fail("battle pass: " .. tostring(errP)) end
        if not (hd.capturing("battle") and hd.fit.enabled) then return wideDraw(battle, ...) end
        local ok, err = pcall(drawWideSplit, battle, ...)
        if not ok then
          hd.fail("Gen 1 WIDE battle: " .. tostring(err))
          return wideDraw(battle, ...)
        end
      end
      ours[WideBattle.draw] = true
    end
    if not ours[drawClassic] then
      BattleState.drawClassic = function(self, ...)
        opaqueInStep(self)
        if leftToGame(self) then return drawClassic(self, ...) end
        hd.useLayout("gen1_og")
        noteTurn(self)
        local okP, errP = pcall(hd.beginPass, "battle", love.graphics.getCanvas())
        if not okP then hd.fail("battle pass: " .. tostring(errP)) end
        -- the field and the UI apart only when the fit draws them apart, and only on the
        -- coloured path (the flat fallback, a blanked field: drawn whole, filling the screen)
        if not (hd.capturing("battle") and hd.fit.enabled) or self.blankForAskName
            or self.blackoutBlank or not self:colorMode() then
          return drawClassic(self, ...)
        end
        local ok, err = pcall(drawSplit, self)
        if not ok then
          hd.fail("Gen 1 battle: " .. tostring(err))
          return drawClassic(self, ...)
        end
      end
      ours[BattleState.drawClassic] = true
    end
    if bgMode and not ours[BattleState.bgMode] then
      BattleState.bgMode = worldBg
      ours[BattleState.bgMode] = true
    end
    hd.fit.available = true
  end
end

return Gen1
