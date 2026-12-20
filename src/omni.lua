-- OmniUI (mod id omni_ui) redraws the game's screens in its own high-resolution style: the
-- battle's HP boxes and text box, the party, the bag, the Pokedex, the menus, the title. On a
-- screen it draws WoobleView steps aside: no Battle Fit, no Fill Screen, no Battle Text Box, no
-- 3D battle and no HD pass there, so the game draws that screen its own way under OmniUI's
-- picture. The field goes on as usual: OmniUI only lays its menus and dialogue over it.
--
-- Except a battle whose picture OmniUI leaves to the game, its own answer: its exported
-- themedStage(game) false (Gen 3: the game's background and stage, OmniUI's HP cards and console
-- over them in the game's frame; Red to Crystal get OmniUI's themed arena). There WoobleView
-- draws the battle - Battle Fit, the sizes, Fill Screen, the 3D Battle Scene - under OmniUI's UI
-- (Omni.over), without what would sit where OmniUI's UI goes: no Battle Text Box (its console is
-- in the text box's place), and the game's rows kept in the game's frame (its cards and console
-- are laid there; the scene fills the screen around them). An OmniUI without that export is
-- stepped aside from, as before.
--
-- Which screen OmniUI draws is its own answer, ModernOverlay.getActiveScreen (nil when it
-- yields the screen), asked only while OmniUI runs (mod:find: then require hands back the module
-- it loaded - a mod's package.loaded is not the engine's) with its MODERN HIGH-RES UI option on.
-- Asked once a frame.
--
-- A screen it claims stays stepped aside until that kind of pass stops coming (a frame without
-- it): OmniUI's message box over an evolution comes and goes, and the screen would otherwise
-- switch between filled and not with it.

return function(mod)
  local Omni = {}
  local ID = "omni_ui"
  local MODULE = "mods.omni_ui.core.ModernOverlay"

  local frame = 1
  local askedAt, kindAt = 0, nil
  -- [pass] = the last frame it was asked, and whether it was stepped aside then
  local lastAsked, held = {}, {}

  local function overlayOn()
    local ok, v = pcall(function()
      local o = mod.game and mod.game.mods and mod.game.mods.modOptions
      return o and o[ID] and o[ID].overlay
    end)
    -- (its default is on: no stored value reads as on)
    return not (ok and v == false)
  end

  local function installed()
    local ok, found = pcall(function() return mod:find(ID) end)
    return ok and found ~= nil
  end

  --- OmniUI's screen kind this frame ("battle", "party", "dialogue", ...), or nil when it draws
  --- nothing of its own (not installed, its overlay off, or it yields the screen).
  function Omni.kind()
    if askedAt == frame then return kindAt end
    askedAt, kindAt = frame, nil
    if not (installed() and overlayOn()) then return nil end
    -- (OmniUI running has loaded it: require hands back its own copy)
    local okR, O = pcall(require, MODULE)
    if not (okR and type(O) == "table" and type(O.getActiveScreen) == "function") then return nil end
    local game = mod.game or O.currentGame
    local ok, kind = pcall(O.getActiveScreen, game)
    if ok and type(kind) == "string" then kindAt = kind end
    return kindAt
  end

  -- OmniUI's themedStage export (its battle's picture is its own), found once; nil while it has
  -- none (an older OmniUI, or not running yet)
  local themed
  local function themedStage()
    if themed then return themed end
    local ok, f = pcall(function()
      local found = mod:find(ID)
      return found and found.exports and found.exports.themedStage
    end)
    if ok and type(f) == "function" then themed = f end
    return themed
  end

  --- Does OmniUI leave this pass's picture to the game, laying only its own UI over it? The
  --- battle's, when its themedStage(game) answers false (asked once a frame).
  local sharedAt, sharedNow = 0, false
  function Omni.shares(pass)
    if pass ~= "battle" then return false end
    if sharedAt == frame then return sharedNow end
    sharedAt, sharedNow = frame, false
    local f = themedStage()
    if not f then return false end
    local okO, O = pcall(require, MODULE)
    local game = mod.game or (okO and type(O) == "table" and O.currentGame) or nil
    local ok, v = pcall(f, game)
    sharedNow = ok and v == false
    return sharedNow
  end

  -- Does OmniUI claim this pass's screen this frame (held while the pass keeps coming)?
  local function claimed(pass)
    if lastAsked[pass] == frame then return held[pass] == true end
    local was = lastAsked[pass] == frame - 1 and held[pass]
    lastAsked[pass] = frame
    held[pass] = Omni.kind() ~= nil or was == true
    return held[pass]
  end

  --- Does WoobleView step aside from this pass this frame? Never the field's, nor a battle whose
  --- picture OmniUI leaves to the game (Omni.over).
  function Omni.aside(pass)
    if pass == "field" or pass == nil then return false end
    return claimed(pass) and not Omni.shares(pass)
  end

  --- Is this pass one WoobleView draws with OmniUI's UI over it (a battle OmniUI leaves the
  --- picture of to the game)? Then no Battle Text Box, and the game's rows kept in its frame.
  --- From the battle's first frame, not only once OmniUI claims it: the battle is laid out one
  --- way throughout (claimed only after its intro, it jumped from filled to the frame).
  function Omni.over(pass)
    if pass ~= "battle" then return false end
    return installed() and overlayOn() and Omni.shares(pass)
  end

  --- What Omni.aside(pass) answers this frame, without counting as asked: for the exports
  --- (enabled), which a sprite mod may ask every frame on any screen. Recorded, those asks would
  --- keep a claimed pass held after OmniUI lets it go.
  function Omni.peek(pass)
    if pass == "field" or pass == nil then return false end
    local was
    if lastAsked[pass] == frame then was = held[pass] == true
    else was = (lastAsked[pass] == frame - 1 and held[pass] == true) or Omni.kind() ~= nil end
    return was and not Omni.shares(pass)
  end

  --- A frame is over (hd.endFrame).
  function Omni.tick()
    frame = frame + 1
  end

  return Omni
end
