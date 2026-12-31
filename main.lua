-- gen3-hd-sprites: draws tagged sprites at WINDOW resolution in Gen 3 battles and on the
-- field, so a sprite mod can show its art at any size without the game's pixel grid
-- resampling it. Other mods use it through mod.exports (src/api.lua):
--
--   local hd = mod:find("gen3-hd-sprites")
--   if hd and hd.exports.isActive() then
--     hd.exports.tag(image, { scale = 0.6, anchor = "feet" })
--   end
--
-- Only images a mod tags are touched; with nothing tagged, or this mod off, every frame
-- is drawn exactly as the game draws it. See src/hd.lua for how a frame is split and
-- composited, and README.md for the API.

local function loadSibling(mod, name, optional)
  local source = mod:read(name)
  if not source then
    if not optional then mod.log:error("%s is missing -- reinstall the mod", name) end
    return nil
  end
  local chunk, err = load(source, "@" .. mod.path .. "/" .. name)
  if not chunk then
    mod.log:error("%s failed to compile (%s) -- reinstall the mod", name, tostring(err))
    return nil
  end
  local ok, result = pcall(chunk)
  if not ok then
    mod.log:error("%s errored while loading (%s) -- reinstall the mod", name, tostring(result))
    return nil
  end
  return result
end

return function(mod)
  local HD = loadSibling(mod, "src/hd.lua")
  local Engine = loadSibling(mod, "src/engine.lua")
  local Api = loadSibling(mod, "src/api.lua")
  if not (HD and Engine and Api) then return end
  -- the generations it draws, each by its own adapter (src/engine.lua picks the game's)
  Engine.adapters[1] = loadSibling(mod, "src/gen1.lua")
  Engine.adapters[2] = loadSibling(mod, "src/gen2.lua")
  Engine.adapters[3] = loadSibling(mod, "src/gen3.lua")
  -- is another mod running (enabled for this game and started)? Through the engine's mod:find: a
  -- mod's package.loaded is not the engine's, and holds no other mod's modules
  Engine.modRunning = function(id)
    local ok, found = pcall(function() return mod:find(id) end)
    return ok and found ~= nil
  end
  -- optional: without it the player's pad is the game's own (cut at the text box)
  Engine.Pads = loadSibling(mod, "src/pads.lua")
  Engine.Bar = loadSibling(mod, "src/bar.lua")

  -- the engine does not register a mod's options from its manifest: define them here
  local schema = loadSibling(mod, "options.lua")
  -- (Battle Scene is Gen 3's alone: Red to Crystal never show its rows. The engine sets the game
  -- before it loads mods, and loads them again for another game)
  -- (Fill Screen is not Gold, Silver and Crystal's: their battles stay in the game's own frame)
  if type(schema) == "table" and Engine.generation() < 3 then
    local gen3Only = { battle_scene = true, scene_blur = true, battle_textbox = true, scene_sizes = true,
                       battle_camera = true, camera_invert = true }
    if Engine.generation() == 2 then gen3Only.fill_screen = true end
    local kept = {}
    for _, row in ipairs(schema) do
      if not (type(row) == "table" and gen3Only[row.key]) then kept[#kept + 1] = row end
    end
    schema = kept
  end
  -- (HeartGold and SoulSilver: Fill Screen, and Battle Scene in the game's own 3D world; Black and
  -- White: the same, and Battle Fit)
  if type(schema) == "table" and Engine.generation() >= 4 then
    local kept = {}
    for _, row in ipairs(schema) do
      if type(row) == "table" and row.key == "battle_scene" and Engine.generation() == 4 then
        row.description = "3D: battles take place in the game's own 3D world, at an open spot near where they started, moves and all. Places with no room for two Pokemon keep the game's own backgrounds. CLASSIC: the game's own battle backgrounds."
        kept[#kept + 1] = row
      elseif type(row) == "table" and row.key == "battle_scene" and Engine.generation() == 5 then
        row.description = "3D: battles take place on the map itself, at an open spot near where they started, the game's own battle camera moving through it. Places with no room for two Pokemon, and a few with moving floors, keep the game's own arenas. CLASSIC: the game's own battle arenas."
        kept[#kept + 1] = row
      elseif type(row) == "table" and row.key == "fill_screen" then
        row.description = "Battles fill your whole screen, out to the sides, as the game does while you walk about: the battle's background goes on to the edges, and shows darkened round the menus that cover it. Off: the game's 4:3 battle screen with bars beside it."
        kept[#kept + 1] = row
      elseif type(row) == "table" and row.key == "scene_sizes" and Engine.generation() == 4 then
        row.description = "With Battle Scene on 3D, the Pokemon stand in the world sized by their real heights, a tile about a metre (double battles: the usual sizes). MEDIUM: real sizes, the biggest scaled down to fit the screen and the smallest raised so they are easy to see. MINIMAL: as MEDIUM, drawn toward the middle: small ones a little less small, big ones a little less big. ACCURATE: every Pokemon's real height, scaled down only to fit the screen. OFF: the usual sizes."
        kept[#kept + 1] = row
      elseif type(row) == "table" and row.key == "battle_fit" and Engine.generation() == 5 then
        row.description = "A battle Pokemon whose head would leave the top of the screen is drawn just small enough to show it. Every other one keeps the game's size. Off: the game's own sizes, whatever they cut off."
        kept[#kept + 1] = row
      end
    end
    schema = kept
  end
  if type(schema) == "table" and mod.options and mod.options.define then
    pcall(mod.options.define, mod.options, schema)
  end

  local hd = HD.new(love.graphics, { log = mod.log })
  local state = { active = false }
  -- how tall a Pokemon of HeartGold's stands, metres (3D Sizing): as WoobleDex measured it, else the
  -- game's own Pokedex height
  local function heightOf4(self)
    local dex, own = nil, {}
    return function(cart, species)
      if own[species] ~= nil then return own[species] or nil end
      if dex == nil then
        local ok, found = pcall(function() return self:find("national_dex_gen3") end)
        local e = ok and type(found) == "table" and found.exports
        dex = type(e) == "table" and type(e.artHeightOf) == "function" and e.artHeightOf or false
      end
      local ok, h = pcall(function()
        local Species = require("src.core.game4.Species")
        local id = species
        if Species.added(species) then
          id = require("src.mods.DSRecords").id(species, "species", 4, require("src.mods.DSHost").game().data)
        end
        local row = dex and id and dex(id)
        if row and tonumber(row.standing) then return tonumber(row.standing) end
        return require("src.core.game4.dex.Data").new(cart, {}):measure("height", species) / 10
      end)
      own[species] = ok and type(h) == "number" and h > 0 and h or false
      return own[species] or nil
    end
  end
  -- HeartGold, SoulSilver, Black and White share none of what follows (src/gen4.lua, src/gen5.lua): theirs is started here, and
  -- the exports answer that nothing is drawn sharp, so a sprite mod draws its own way
  if Engine.generation() >= 4 then
    local four = Engine.generation() == 4
    local Adapter = loadSibling(mod, four and "src/gen4.lua" or "src/gen5.lua")
    local World, Wide = loadSibling(mod, four and "src/gen4world.lua" or "src/gen5world.lua"), loadSibling(mod, "src/gen4wide.lua")
    if Engine.generation() <= 5 and Adapter and Wide and (World or not four) then
      local ds = Adapter.new({ World = World, Wide = Wide, log = mod.log,
        Size = four and loadSibling(mod, "src/gen4size.lua") or nil, height = four and heightOf4(mod) or nil, option = function(key, default)
        local ok, v = pcall(function() return mod.options:get(key) end)
        if ok and v ~= nil then return v end
        return default
      end })
      hd.ds = ds
      mod.events:on("game.ready", function()
        local ok, why = ds.install()
        if not ok then mod.log:warn("not active: %s -- battles are drawn the game's usual way", tostring(why)) end
      end, 0)
      mod.events:on("session.ending", function() ds.remove() end)
      mod.events:on("mod.options_changed", function(ev) if ev and ev.mod == mod.id then ds.apply() end end)
      mod.hooks:wrap("core.update", function(next, g, dt)
        next(g, dt)
        ds.step(g)
      end)
    end
    return Api(mod, hd, state)
  end
  -- the screens OmniUI draws, where WoobleView steps aside (src/omni.lua; optional)
  do
    local omniOf = loadSibling(mod, "src/omni.lua", true)
    local okO, Omni = pcall(function() return type(omniOf) == "function" and omniOf(mod) or nil end)
    if okO and type(Omni) == "table" then
      hd.aside, hd.asideTick, hd.asidePeek = Omni.aside, Omni.tick, Omni.peek
      -- (a battle OmniUI lays its UI over, WoobleView drawing the picture: Omni.over)
      hd.over = Omni.over
    end
  end
  -- the battles Papermon's Battle Scenes add-on sets in 3D, where WoobleView steps aside too
  -- (src/pmbattles.lua; optional)
  do
    local pmbOf = loadSibling(mod, "src/pmbattles.lua", true)
    local okP, Pmb = pcall(function() return type(pmbOf) == "function" and pmbOf(mod) or nil end)
    if okP and type(Pmb) == "table" then Pmb.join(hd) end
  end

  -- optional: Battle Scene (Gen 3's battles in another mod's 3D world, src/scene/)
  local SceneInit = loadSibling(mod, "src/scene/init.lua")
  local sceneDeps = {
    Camera = loadSibling(mod, "src/scene/camera.lua"),
    Cells = loadSibling(mod, "src/scene/cells.lua"),
    Stage = loadSibling(mod, "src/scene/stage.lua"),
    Render = loadSibling(mod, "src/scene/render.lua"),
    -- (optional, all for a battle world a mod gives, Scene.setWorld: its light and haze, the bloom,
    -- the battle's own weather and WoobleDex's terrains in it, the blur and the entrance's effects)
    Light = loadSibling(mod, "src/scene/light.lua"),
    SunFx = loadSibling(mod, "src/scene/sunfx.lua"),
    Weather = loadSibling(mod, "src/scene/weather.lua"),
    BattleWeather = loadSibling(mod, "src/scene/battle_weather.lua", true),
    ScreenFx = loadSibling(mod, "src/scene/screenfx.lua"),
    -- (optional: the Battle Camera, the 3D battle's view turned by the player)
    Orbit = loadSibling(mod, "src/scene/orbit.lua", true),
    hd = hd,
  }
  -- (the battle's terrain: WoobleDex's exports.battle.terrainOf, version 1, while it runs)
  if type(sceneDeps.BattleWeather) == "table" then
    sceneDeps.BattleWeather.terrainOf = function(st)
      local found = mod:find("national_dex_gen3")
      local b = found and type(found.exports) == "table" and found.exports.battle
      if type(b) ~= "table" or type(b.terrainOf) ~= "function" then return nil end
      return b.terrainOf(st)
    end
  end
  -- the battle spots worked out ahead (src/scene/spots.lua): a game's own file, read the first time
  -- a battle asks
  do
    local spotsOf = loadSibling(mod, "src/scene/spots.lua", true)
    if type(spotsOf) == "function" then
      local okS, Spots = pcall(spotsOf, { decompress = function(bytes)
        return love.data.decompress("string", "zlib", bytes)
      end })
      if okS and type(Spots) == "table" then
        sceneDeps.Spots = Spots
        sceneDeps.spotBytes = function(game)
          -- (LeafGreen's and Sapphire's maps are FireRed's and Ruby's)
          if game == "leafgreen" then game = "firered" elseif game == "sapphire" then game = "ruby" end
          if type(game) ~= "string" or not game:match("^%a+$") then return nil end
          local okR, b = pcall(function() return mod:read("assets/scene/spots_" .. game .. ".bin") end)
          return okR and b or nil
        end
      end
    end
  end
  if SceneInit and sceneDeps.Camera and sceneDeps.Cells and sceneDeps.Stage and sceneDeps.Render then
    local ok, Scene = pcall(SceneInit, sceneDeps)
    if ok and type(Scene) == "table" then
      Engine.Scene = Scene
      hd.scene = Scene
      hd.sceneRenderer = Scene.render
    end
  end
  -- a battle in SuperVoxel69's world while its voxels are on (src/scene/sv69.lua): its scenes
  -- (`sv69`) drawn by it, a mod's battle world by ours. Its library asked
  -- only while SuperVoxel69 is the 3D field that is on (src/fieldworlds.lua, Engine.fieldWorld)
  do
    local svOf = loadSibling(mod, "src/scene/sv69.lua", true)
    if type(svOf) == "function" and Engine.Scene and sceneDeps.Camera then
      local okV, Sv = pcall(svOf, { Camera = sceneDeps.Camera, hd = hd, feet = Engine.Scene.FEET, lib = function()
        local w = Engine.fieldWorld and Engine.fieldWorld()
        if not (w and w.id == "supervoxel69") then return nil end
        local okF, found = pcall(function() return mod:find("supervoxel69") end)
        local ex = okF and type(found) == "table" and found.exports
        return type(ex) == "table" and ex.lib or nil
      end })
      if okV and type(Sv) == "table" then
        Engine.Sv = Sv
        hd.sv69 = Sv
        -- (a spot its world hides a Pokemon at is none: src/scene/spots.lua's "H")
        Engine.Scene.hiddenOut = Sv.on
        local sceneRender = hd.sceneRenderer
        hd.sceneRenderer = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.sv69 then
            Engine.Scene.noteOpening(s.ours)
            return Sv.render(item, ...)
          end
          if sceneRender then return sceneRender(item, ...) end
          return nil
        end
      elseif not okV then
        mod.log:warn("src/scene/sv69.lua: %s", tostring(Sv))
      end
    end
  end
  -- a battle in Papermon's world while its field is on (src/scene/papermon.lua), through its battle
  -- views (Papermon's exports.battle), its scenes (`papermon`) drawn by them
  do
    local pmOf = loadSibling(mod, "src/scene/papermon.lua", true)
    if type(pmOf) == "function" and Engine.Scene and sceneDeps.Camera then
      local okP, Pm = pcall(pmOf, { Camera = sceneDeps.Camera, hd = hd, feet = Engine.Scene.FEET,
        api = function()
          if not Engine.papermonField() then return nil end
          -- (its 3D view only: Original and HGSS look through other lenses)
          local P = Engine.pipelines and Engine.pipelines()
          local okL, level = pcall(function() return P and P.level("papermon:hd") end)
          if not (okL and level == 1) then return nil end
          local okF, found = pcall(function() return mod:find("papermon") end)
          local ex = okF and type(found) == "table" and found.exports
          return type(ex) == "table" and ex.battle or nil
        end })
      if okP and type(Pm) == "table" then
        Engine.Pm = Pm
        hd.papermon = Pm
        -- (a spot its scenery hides a Pokemon at is none: src/scene/spots.lua's "M")
        Engine.Scene.paperOn = Pm.active
        local sceneRender = hd.sceneRenderer
        hd.sceneRenderer = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.papermon then
            Engine.Scene.noteOpening(s.ours)
            return Pm.render(item, ...)
          end
          if sceneRender then return sceneRender(item, ...) end
          return nil
        end
      elseif not okP then
        mod.log:warn("src/scene/papermon.lua: %s", tostring(Pm))
      end
    end
  end
  local function option(key, default)
    local ok, v = pcall(function() return mod.options and mod.options:get(key) end)
    if ok and v ~= nil then return v end
    return default
  end
  -- Another mod's 3D field (SuperVoxel69's voxels, Papermon's field: src/fieldworlds.lua): while
  -- one is on (its render pipeline switched on and running on this device: the engine's
  -- Pipelines.eligible) Field HD steps aside, its flat full-resolution sprites having no place in
  -- that world. Asked by the field's pass as it begins (hd.fieldAside, src/hd.lua): their hotkeys
  -- and options switch them as you play, and while SuperVoxel69 builds its world it holds the
  -- frame's update, so no update hook would see it.
  local FieldWorlds = loadSibling(mod, "src/fieldworlds.lua", true)
  local Pipelines
  local function pipelines()
    if Pipelines == nil then
      local okP, P = pcall(require, "src.render.Pipelines")
      Pipelines = okP and type(P) == "table" and type(P.eligible) == "function" and type(P.get) == "function"
        and P or false
    end
    return Pipelines
  end
  Engine.pipelines = pipelines
  -- (Papermon's field the one that is on, any of its views)
  function Engine.papermonField()
    local w = Engine.fieldWorld and Engine.fieldWorld()
    return type(w) == "table" and w.id == "papermon:hd"
  end
  -- (the 3D field that is on, its FieldWorlds.LIST entry, or nil)
  function Engine.fieldWorld()
    if not (type(FieldWorlds) == "table" and FieldWorlds.on) then return nil end
    return FieldWorlds.on(pipelines())
  end
  local asideFor = nil
  function hd.fieldAside()
    if not (type(FieldWorlds) == "table" and FieldWorlds.aside) then return false end
    local w = FieldWorlds.aside(pipelines(), hd)
    if w ~= asideFor then
      asideFor = w
      if w then mod.log:info("Field HD steps aside: %s", w.says) else mod.log:info("Field HD is back") end
    end
    return w ~= nil
  end
  local function applyOptions()
    hd.enabled.battle = option("battle_hd", true) ~= false
    hd.enabled.field = option("field_hd", true) ~= false
    hd.enabled.dex = option("dex_hd", true) ~= false
    -- (a value saved by the old Off / Fit Sprites / Fit Tall Too choice reads as off or on)
    local fit = option("battle_fit", true)
    hd.fit.enabled = hd.fit.available and fit ~= "off" and fit ~= false
    -- (never in Gold, Silver and Crystal, fit.fillAllowed: their filled battle stretched what
    -- other mods draw for the game's own screen, Facets' battle scenes, at another size)
    hd.fit.fillAllowed = Engine.generation() ~= 2
    hd.fit.fill = hd.fit.fillAllowed and option("fill_screen", true) ~= false
    hd.barEnabled = option("battle_textbox", true) ~= false
    -- (3D Sizing: the 3D world's sizing; off, its battlers drawn and framed as outside it)
    -- (Off / Minimal / Medium / Accurate; a value saved by the old On / Off toggle reads as
    -- Medium / Off)
    local sizes = option("scene_sizes", "medium")
    if sizes == true or sizes == nil then sizes = "medium" elseif sizes == false then sizes = "off" end
    if sizes ~= "off" and sizes ~= "minimal" and sizes ~= "accurate" then sizes = "medium" end
    hd.fit.worldSizes = sizes ~= "off"
    hd.fit.sizeMode = sizes ~= "off" and sizes or hd.fit.sizeMode
    -- (the screens before the game starts, and the whole screens opened over the field, are
    -- only captured to fill the screen)
    hd.enabled.boot = hd.enabled.battle and hd.fit.enabled and hd.fit.fill
    hd.enabled.screen = hd.enabled.boot
    -- (Battle Scene: 3D, saved as "overworld"; an old save's "modded" the same, src/upgrade.lua)
    local scene3d = option("battle_scene", "classic") ~= "classic"
    if Engine.Sv then Engine.Sv.enabled = scene3d end
    if Engine.Pm then Engine.Pm.enabled = scene3d end
    if Engine.Scene then
      Engine.Scene.enabled = scene3d
      -- (Emerald 3DS's diorama blur, its strength 0..1: their default is the full blur)
      Engine.Scene.blur = option("scene_blur", true) ~= false and 1 or 0
      -- (the Battle Camera: the right stick or a right-mouse drag turns the 3D battle's view)
      if Engine.Scene.Orbit then
        local O = Engine.Scene.Orbit
        O.enabled = option("battle_camera", true) ~= false
        -- (Camera Invert: the stick's and the drag's left-right and up-down swapped)
        local inv = option("camera_invert", "off")
        O.invertX, O.invertY = inv == "x" or inv == "both", inv == "y" or inv == "both"
      end
    end
  end

  local function install()
    if state.active then return end
    local ok, why = Engine.install(hd)
    if ok then
      state.active = true
      applyOptions()
      mod.log:info("drawing tagged sprites at window resolution (battle %s, field %s, Pokedex %s, Battle Fit %s)",
        hd.enabled.battle and "on" or "off", hd.enabled.field and "on" or "off",
        hd.enabled.dex and "on" or "off",
        hd.fit.enabled and "on" or (hd.fit.available and "off" or "unavailable"))
    elseif not state.warned then
      state.warned = true
      mod.log:warn("not active: %s -- every sprite is drawn the game's usual way", tostring(why))
    end
  end

  mod.events:on("game.ready", function() install() end, 0)
  -- the Battle Camera's mouse: a right-button drag over a 3D battle turns its view, the wheel zooms
  -- it; and a finger's: a drag turns it, a pinch zooms it, clear of the on-screen controls
  -- (src/scene/orbit.lua)
  if Engine.Scene and Engine.Scene.Orbit and mod.hooks and mod.hooks.wrap then
    local Orbit = Engine.Scene.Orbit
    Orbit.nearControls = Engine.nearTouchControls
    mod.hooks:wrap("input.pointer", function(next, g, ev)
      local now = love.timer and love.timer.getTime() or 0
      -- (a finger's press is never the camera's: whatever else wants it has it first, the
      -- camera following the finger only when nothing took it)
      if type(ev) == "table" and ev.source == "touch" and ev.phase == "pressed" then
        local taken = next(g, ev)
        pcall(Orbit.pointer, ev, now, taken)
        return taken
      end
      local okO, ours = pcall(Orbit.pointer, ev, now)
      if okO and ours then return true end
      return next(g, ev)
    end)
    -- (the left stick's up and down zoom the view meanwhile, off the game's menus: Orbit.gateSticks)
    mod.hooks:wrap("core.update", function(next, g, dt)
      next(g, dt)
      local now = love.timer and love.timer.getTime() or 0
      local okL, live = pcall(Orbit.liveAt, now)
      pcall(Orbit.gateSticks, type(g) == "table" and g.input, okL and live and Orbit.enabled)
    end)
    -- (and its wheel zooms the view; elsewhere the window's own zoom)
    mod.hooks:wrap("input.wheel", function(next, g, dy)
      local okO, ours = pcall(Orbit.wheel, dy, love.timer and love.timer.getTime() or 0)
      if okO and ours then return true end
      return next(g, dy)
    end)
  end
  pcall(install)

  -- an older WoobleView's leftovers put right, once a game is up (src/upgrade.lua)
  do
    local upgradeOf = loadSibling(mod, "src/upgrade.lua", true)
    local okU, Upgrade = pcall(function() return type(upgradeOf) == "function" and upgradeOf({ mod = mod, option = option }) end)
    if okU and type(Upgrade) == "table" and mod.hooks and mod.hooks.wrap then
      local options, done = false, false
      mod.hooks:wrap("core.update", function(next, g, dt)
        next(g, dt)
        if done or not state.active then return end
        if not options then
          options = true
          pcall(Upgrade.options, g)
        end
        local ok, all = pcall(Upgrade.step)
        done = not ok or all
      end)
    end
  end

  mod.events:on("mod.options_changed", function(ev)
    if not (ev and ev.mod == mod.id) then return end
    applyOptions()
  end)

  -- a WOOBLEVIEW row on the game's OPTION screen that opens this mod's settings page
  -- (optional: missing or broken, the Mod Manager still has it)
  local makeShortcut = loadSibling(mod, "src/shortcut.lua", true)
  if type(makeShortcut) == "function" then
    local okS, err = pcall(function() makeShortcut({ mod = mod, generation = Engine.generation }).install() end)
    if not okS then mod.log:warn("OPTION shortcut is off: %s", tostring(err)) end
  end

  Api(mod, hd, state)
end
