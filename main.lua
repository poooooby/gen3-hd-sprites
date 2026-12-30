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
  local makeClock = loadSibling(mod, "src/clock.lua")
  local Clock = type(makeClock) == "function" and makeClock(mod) or nil

  -- the engine does not register a mod's options from its manifest: define them here
  local schema = loadSibling(mod, "options.lua")
  -- (Battle Scene is Gen 3's alone: Red to Crystal never show its rows. The engine sets the game
  -- before it loads mods, and loads them again for another game)
  -- (Fill Screen is not Gold, Silver and Crystal's: their battles stay in the game's own frame)
  if type(schema) == "table" and Engine.generation() < 3 then
    local gen3Only = { battle_scene = true, scene_build = true, scene_clear = true, scene_blur = true,
                       scene_cache = true, battle_textbox = true, scene_daytime = true, scene_sizes = true,
                       battle_camera = true, camera_invert = true }
    if Engine.generation() == 2 then gen3Only.fill_screen = true end
    local kept = {}
    for _, row in ipairs(schema) do
      if not (type(row) == "table" and gen3Only[row.key]) then kept[#kept + 1] = row end
    end
    schema = kept
  end
  if type(schema) == "table" and mod.options and mod.options.define then
    pcall(mod.options.define, mod.options, schema)
  end

  local hd = HD.new(love.graphics, { log = mod.log })
  local state = { active = false }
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

  -- optional: Battle Scene (Gen 3's battles over the overworld in 2.5D, src/scene/)
  local SceneInit = loadSibling(mod, "src/scene/init.lua")
  -- (where the engine keeps the player's cartridge data, by its own constants: src/scene/cache.lua)
  local SceneCache = loadSibling(mod, "src/scene/cache.lua")
  -- (the game's tileset family: Emerald's or FireRed's cuts, src/scene/family.lua)
  local SceneFamily = loadSibling(mod, "src/scene/family.lua")
  -- (each game's own tables, read off its own drawing; Emerald's are Emerald 3DS's, in the modules)
  local SceneGames = {}
  do
    local fr = loadSibling(mod, "src/scene/games/firered.lua", true)
    if type(fr) == "table" then SceneGames.firered, SceneGames.leafgreen = fr, fr end
  end
  local sceneDeps = {
    Cache = SceneCache,
    Family = SceneFamily,
    Games = SceneGames,
    -- (Emerald's maps' prints: where Ruby and Sapphire draw Emerald's, its models and marks hold)
    Prints = loadSibling(mod, "src/scene/prints.lua", true),
    EmeraldPrints = loadSibling(mod, "src/scene/games/emerald_prints.lua", true),
    Camera = loadSibling(mod, "src/scene/camera.lua"),
    Cells = loadSibling(mod, "src/scene/cells.lua"),
    Stage = loadSibling(mod, "src/scene/stage.lua"),
    Render = loadSibling(mod, "src/scene/render.lua"),
    -- (optional: Emerald 3DS's light - grade and haze; without it a haze of WoobleView's own)
    Light = loadSibling(mod, "src/scene/light.lua"),
    -- (optional: Emerald 3DS's sun, its shadows baked into the meshes)
    Lighting = loadSibling(mod, "src/scene/lighting.lua"),
    -- (optional: the sun's rays, its dust in the air, bloom)
    SunFx = loadSibling(mod, "src/scene/sunfx.lua"),
    -- (optional: the rain, sand, ash and fog in the scene)
    Weather = loadSibling(mod, "src/scene/weather.lua"),
    -- (optional: the battle's own weather and WoobleDex's terrains in the scene)
    BattleWeather = loadSibling(mod, "src/scene/battle_weather.lua", true),
    -- (optional: the Battle Camera, the 3D battle's view turned by the player)
    Orbit = loadSibling(mod, "src/scene/orbit.lua", true),
    -- (optional: the diorama's blur and the entrance's effects)
    ScreenFx = loadSibling(mod, "src/scene/screenfx.lua"),
    -- (optional: without it trees stand as cut-outs too)
    Trees = loadSibling(mod, "src/scene/trees.lua"),
    -- (where Hoenn's tree art is read off the cartridge: tools/pack_trees.py's)
    TreesGame = loadSibling(mod, "src/scene/trees_game.lua"),
    -- (optional: without them buildings stand as cut-outs)
    Buildings = loadSibling(mod, "src/scene/buildings.lua"),
    Kernel = loadSibling(mod, "src/scene/models/kernel.lua"),
    -- (optional: without it signs, lamps and boulders lie flat)
    Signs = loadSibling(mod, "src/scene/signs.lua"),
    Relief = loadSibling(mod, "src/scene/relief.lua"),
    -- (Emerald 3DS's cell roles, over the game's own layouts: src/scene/world.lua)
    Roles = loadSibling(mod, "src/scene/roles.lua"),
    -- (optional: without it sea rocks and boulders lie flat)
    Props = loadSibling(mod, "src/scene/props.lua"),
    path = mod.path,
    hd = hd,
  }
  -- (the Scene Workshop's tuning, src/scene/tune.lua, and each game's tune file it wrote; optional)
  do
    local Tune = loadSibling(mod, "src/scene/tune.lua", true)
    if type(Tune) == "table" then
      for _, file in ipairs({ "emerald", "firered" }) do
        Tune.put(file, loadSibling(mod, "src/scene/games/" .. file .. "_tune.lua", true))
      end
      sceneDeps.Tune = Tune
    end
  end
  -- (the battle's terrain: WoobleDex's exports.battle.terrainOf, version 1, while it runs)
  if type(sceneDeps.BattleWeather) == "table" then
    sceneDeps.BattleWeather.terrainOf = function(st)
      local found = mod:find("national_dex_gen3")
      local b = found and type(found.exports) == "table" and found.exports.battle
      if type(b) ~= "table" or type(b.terrainOf) ~= "function" then return nil end
      return b.terrainOf(st)
    end
  end
  local specsOf = loadSibling(mod, "src/scene/models/specs.lua")
  local fenceOf = loadSibling(mod, "src/scene/models/fence.lua")
  local componentsOf = loadSibling(mod, "src/scene/models/components.lua")
  -- (optional: the solids round things are read off, and their specs)
  local solidsOf = loadSibling(mod, "src/scene/models/solids.lua")
  local solidSpecsOf = loadSibling(mod, "src/scene/models/solid_specs.lua")
  -- (optional: Fortree's tree houses, bridges and palms)
  local fortreeOf = loadSibling(mod, "src/scene/models/fortree.lua")
  -- (optional: the cable car's poles and cable, Route 112's and Mt. Chimney's)
  local cableOf = loadSibling(mod, "src/scene/models/cable.lua", true)
  if type(specsOf) == "function" and sceneDeps.Kernel then
    local okS = type(solidsOf) == "function" and pcall(solidsOf, sceneDeps.Kernel)
    local ok, specs = pcall(specsOf, sceneDeps.Kernel)
    -- (FireRed's own buildings, read off its own drawing: src/scene/models/specs_firered.lua)
    local frOf = loadSibling(mod, "src/scene/models/specs_firered.lua", true)
    -- (with Emerald 3DS's helpers - flat_block and the rest - which its specs share)
    local okF, frSpecs = pcall(function()
      return type(frOf) == "function" and frOf(sceneDeps.Kernel, ok and type(specs) == "table" and specs.helpers or nil) or nil
    end)
    if okF and type(frSpecs) == "table" then
      sceneDeps.SpecsByGame = { firered = frSpecs, leafgreen = frSpecs }
    elseif not okF then
      mod.log:warn("FireRed's building specs: %s", tostring(frSpecs))
    end
    if ok and type(specs) == "table" then
      sceneDeps.Specs = specs
      if okS and type(solidSpecsOf) == "function" then pcall(solidSpecsOf, sceneDeps.Kernel, specs) end
      if type(fortreeOf) == "function" then pcall(fortreeOf, sceneDeps.Kernel, specs) end
      if okS and type(cableOf) == "function" then
        local okK, cable = pcall(cableOf, sceneDeps.Kernel)
        if okK and type(cable) == "table" then sceneDeps.Cable = cable end
      end
      -- (Ruby's and Sapphire's: Emerald's - held where they draw Emerald's maps - and our own, read
      -- off their own drawing where they draw otherwise: src/scene/models/specs_rs.lua)
      local rsOf = loadSibling(mod, "src/scene/models/specs_rs.lua", true)
      local okR, rs = pcall(function() return type(rsOf) == "function" and rsOf(sceneDeps.Kernel, specs.helpers, specs) or nil end)
      if not okR then mod.log:warn("Ruby's and Sapphire's building specs: %s", tostring(rs)) end
      -- (its named fields too: the kits - Rustboro's blocks - and the helpers)
      local list = {}
      for k, v in pairs(specs) do if type(k) ~= "number" then list[k] = v end end
      for _, s in ipairs(specs) do list[#list + 1] = s end
      for _, s in ipairs(okR and type(rs) == "table" and rs or {}) do
        s.own = true
        list[#list + 1] = s
      end
      sceneDeps.SpecsByGame = sceneDeps.SpecsByGame or {}
      sceneDeps.SpecsByGame.ruby, sceneDeps.SpecsByGame.sapphire = list, list
    end
    local okF, fence = pcall(fenceOf, sceneDeps.Kernel)
    if okF and type(fence) == "table" and type(componentsOf) == "function" then
      local okC, comps = pcall(componentsOf, sceneDeps.Kernel, fence)
      if okC and type(comps) == "table" then sceneDeps.Components = comps end
    end
    -- (optional: Route 110's Cycling Road, read off the drawing the way the cartridge composes it)
    local bridgeOf = loadSibling(mod, "src/scene/models/bridge.lua")
    local okB, bridge = pcall(function() return type(bridgeOf) == "function" and bridgeOf(sceneDeps.Kernel) end)
    if okB and type(bridge) == "table" then sceneDeps.Bridge = bridge end
  end
  -- (the drawings as pret composes them: the relief's, the bridge's)
  sceneDeps.Art = loadSibling(mod, "src/scene/relief_art.lua")
  -- (optional: the rooms' walls and furniture, read off their drawing)
  if sceneDeps.Kernel and sceneDeps.Art then
    local interiorsOf = loadSibling(mod, "src/scene/models/interiors.lua")
    local okI, interiors = pcall(function()
      return type(interiorsOf) == "function" and interiorsOf(sceneDeps.Kernel, sceneDeps.Art)
    end)
    local rooms = loadSibling(mod, "src/scene/models/interior_specs.lua")
    if okI and type(interiors) == "table" and type(rooms) == "table" then
      sceneDeps.Interiors, sceneDeps.RoomSpecs = interiors, rooms
    end
    -- (FireRed's and LeafGreen's own rooms, our reading, once there are any: Emerald 3DS's are
    -- Emerald's. Without them FireRed's rooms lie flat as drawn)
    local frRooms = loadSibling(mod, "src/scene/models/interior_specs_firered.lua", true)
    if okI and type(interiors) == "table" and type(frRooms) == "table" then
      sceneDeps.RoomSpecsByGame = { firered = frRooms, leafgreen = frRooms }
    end
    -- (Ruby's and Sapphire's: Emerald 3DS's rooms where they draw Emerald's, and our own reading of
    -- the rooms they draw otherwise, each in the place of Emerald's of the same layout:
    -- src/scene/models/interior_specs_rs.lua)
    local rsRoomsOf = loadSibling(mod, "src/scene/models/interior_specs_rs.lua", true)
    if okI and type(interiors) == "table" and type(rooms) == "table" then
      local okR, own = pcall(function() return type(rsRoomsOf) == "function" and rsRoomsOf(rooms.helpers, rooms) or {} end)
      if not okR then mod.log:warn("Ruby's and Sapphire's rooms: %s", tostring(own)); own = {} end
      -- (an own room stands in for Emerald's of its layout, or of the name it `replaces`)
      local byLayout, placed = {}, {}
      for _, r in ipairs(own) do
        r.own = true
        local key = r.replaces or r.interior.layout
        byLayout[key] = byLayout[key] or {}
        table.insert(byLayout[key], r)
      end
      local list = { ids = rooms.ids, swaps = rooms.swaps, helpers = rooms.helpers }
      for _, r in ipairs(rooms) do
        local mine = byLayout[r.name] or byLayout[r.interior.layout]
        if not mine then list[#list + 1] = r
        elseif not placed[mine] then
          placed[mine] = true
          for _, m in ipairs(mine) do list[#list + 1] = m end
        end
      end
      for _, r in ipairs(own) do
        local mine = byLayout[r.replaces or r.interior.layout]
        if not placed[mine] then
          placed[mine] = true
          for _, m in ipairs(mine) do list[#list + 1] = m end
        end
      end
      sceneDeps.RoomSpecsByGame = sceneDeps.RoomSpecsByGame or {}
      sceneDeps.RoomSpecsByGame.ruby, sceneDeps.RoomSpecsByGame.sapphire = list, list
    end
  end
  local worldOf = loadSibling(mod, "src/scene/world.lua")
  local Post = loadSibling(mod, "src/scene/relief_post.lua")
  -- (JSON read with relief_post's own decoder: the engine's belongs to its link code)
  local json = Post and function(text) return (Post.json(text)) end or nil
  if type(worldOf) == "function" and sceneDeps.Roles and json then
    local okW, world = pcall(worldOf, { Roles = sceneDeps.Roles, json = json, Art = sceneDeps.Art,
                                              Signs = sceneDeps.Signs, Cache = SceneCache, Family = SceneFamily,
                                              Input = loadSibling(mod, "src/scene/relief_input.lua") })
    if okW and type(world) == "table" then sceneDeps.World = world end
  end
  -- the battle stages worked out ahead (src/scene/stages.lua): FireRed's, LeafGreen's too where
  -- its maps are FireRed's (the table's fingerprints say), read the first time a battle asks
  do
    local stagesOf = loadSibling(mod, "src/scene/stages.lua", true)
    if type(stagesOf) == "function" then
      local okS, Stages = pcall(stagesOf, { decompress = function(bytes)
        return love.data.decompress("string", "zlib", bytes)
      end })
      if okS and type(Stages) == "table" then
        sceneDeps.Stages = Stages
        sceneDeps.stageBytes = function(game)
          if game ~= "firered" and game ~= "leafgreen" then return nil end
          local okR, b = pcall(function() return mod:read("assets/scene/stages_firered.bin") end)
          return okR and b or nil
        end
      end
    end
  end
  -- the battle spots worked out ahead (src/scene/spots.lua): a game's own file, read the first time
  -- a battle asks (LeafGreen reads FireRed's, Ruby and Sapphire their own; a window not as the
  -- file's maps draw it is searched live)
  do
    local spotsOf = loadSibling(mod, "src/scene/spots.lua", true)
    if type(spotsOf) == "function" then
      local okS, Spots = pcall(spotsOf, { decompress = function(bytes)
        return love.data.decompress("string", "zlib", bytes)
      end })
      if okS and type(Spots) == "table" then
        sceneDeps.Spots = Spots
        sceneDeps.spotBytes = function(game)
          -- (LeafGreen and Sapphire read FireRed's and Ruby's: a cell drawn otherwise fails the
          -- window's hash and that battle searches live)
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
      -- (no battle built ahead while another mod's world is the battles': those are stage-only)
      Scene.preWanted = function() return not (Engine.worldAside and Engine.worldAside()) end
      hd.sceneRenderer = Scene.render
      hd.sceneOverlay = Scene.overlay
    end
  end
  -- Battle Scene: MODDED - a battle in SuperVoxel69's world while its voxels are on
  -- (src/scene/sv69.lua): its scenes (`sv69`) drawn by it, the others by ours. Its library asked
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
        local sceneRender, sceneOverlay = hd.sceneRenderer, hd.sceneOverlay
        hd.sceneRenderer = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.sv69 then
            -- (its swoop held clear of the warm-ups as ours is, Scene.preStep)
            if Engine.Scene.noteSwoop then Engine.Scene.noteSwoop(s.ours) end
            return Sv.render(item, ...)
          end
          if sceneRender then return sceneRender(item, ...) end
          return nil
        end
        hd.sceneOverlay = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.sv69 then return end
          if sceneOverlay then return sceneOverlay(item, ...) end
        end
      elseif not okV then
        mod.log:warn("src/scene/sv69.lua: %s", tostring(Sv))
      end
    end
  end
  -- Battle Scene with Papermon's field on (src/scene/papermon.lua): battles in its world through
  -- its battle views (Papermon's exports.battle), its scenes (`papermon`) drawn by them; never in
  -- ours (src/gen3.lua's sceneFor)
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
        local sceneRender, sceneOverlay = hd.sceneRenderer, hd.sceneOverlay
        hd.sceneRenderer = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.papermon then
            -- (its sweep held clear of the warm-ups as ours is, Scene.preStep)
            if Engine.Scene.noteSwoop then Engine.Scene.noteSwoop(s.ours) end
            return Pm.render(item, ...)
          end
          if sceneRender then return sceneRender(item, ...) end
          return nil
        end
        hd.sceneOverlay = function(item, ...)
          local s = type(item) == "table" and item.scene
          if type(s) == "table" and s.papermon then return end
          if sceneOverlay then return sceneOverlay(item, ...) end
        end
      elseif not okP then
        mod.log:warn("src/scene/papermon.lua: %s", tostring(Pm))
      end
    end
  end
  -- the relief, built once a game in the background and cached (src/scene/relief_run.lua): the
  -- solver (src/scene/relief_solve.lua and parts), the terraces (relief_terraces.lua, optional:
  -- without it only a cached relief is served) and the last passes (relief_post.lua)
  local reliefRun
  if Engine.Scene and sceneDeps.Relief and sceneDeps.Roles then
    local Art, Input = sceneDeps.Art or loadSibling(mod, "src/scene/relief_art.lua"), loadSibling(mod, "src/scene/relief_input.lua")
    local Solve = loadSibling(mod, "src/scene/relief_solve.lua")
    if Solve and Solve.GAMES then
      for id, G in pairs(SceneGames) do Solve.GAMES[id] = G end
    end
    local parts = { loadSibling(mod, "src/scene/relief_drawn.lua"), loadSibling(mod, "src/scene/relief_shape.lua"),
                    loadSibling(mod, "src/scene/relief_cuts.lua"), loadSibling(mod, "src/scene/relief_world.lua") }
    local worldMapsOf = loadSibling(mod, "src/scene/world_maps.lua")
    -- (the terraces: three parts of the solve, all or none)
    local Terraces
    do
      local a, b, c = loadSibling(mod, "src/scene/relief_terraces.lua", true),
        loadSibling(mod, "src/scene/relief_terraces_fit.lua", true), loadSibling(mod, "src/scene/relief_terraces_out.lua", true)
      if a and b and c then Terraces = { a, b, c } end
    end
    local runOf = loadSibling(mod, "src/scene/relief_run.lua")
    local okM, WorldMaps = pcall(function()
      return worldMapsOf({ Solve = Solve, Art = Art, Input = Input, Roles = sceneDeps.Roles, parts = parts, json = json,
                           Cache = SceneCache, Family = SceneFamily })
    end)
    if Post and okM and type(WorldMaps) == "table" and type(runOf) == "function" then
      local okV, GameVersion = pcall(require, "src.core.GameVersion")
      local okR, run = pcall(runOf, {
        Relief = sceneDeps.Relief, Post = Post, WorldMaps = WorldMaps, Terraces = Terraces, Roles = sceneDeps.Roles,
        Caves = loadSibling(mod, "src/scene/relief_caves.lua", true),
        fixes = mod:read("assets/scene/relief_fixes.json"),
        -- (FireRed 3DS's relief, laid over ours where it gives a layout one: FireRed and
        -- LeafGreen draw the same maps)
        borrowed = function(game)
          if game ~= "firered" and game ~= "leafgreen" then return nil end
          local okB, b = pcall(function() return mod:read("assets/scene/firered_relief.bin") end)
          return okB and b or nil
        end,
        cache = mod.cache, hooks = mod.hooks, log = mod.log,
        version = okV and GameVersion or nil,
        -- (rel under the engine's cache root: src/scene/cache.lua)
        readCache = function(rel) return SceneCache and SceneCache.read(rel) or nil end,
        onReady = function(bytes, M) Engine.Scene.setReliefBytes(bytes, M) end,
        models = function(name, tick) return Engine.Scene.modelCells(name, tick) end,
        -- (Ruby's and Sapphire's check of their maps against Emerald's prints: src/scene/prints.lua)
        prints = function() return Engine.Scene.prints and Engine.Scene.prints() or nil end,
        -- (a battle's transition on: its world built ahead instead, Scene.preStep)
        onFrame = function()
          if Engine.Scene.preStep and Engine.Scene.preStep() then return end
          -- (another mod's world turned on with models still queued: they wait until it is off)
          if Engine.worldAside and Engine.worldAside() then return end
          Engine.Scene.warmStep()
        end,
        -- (a game key's models folder, and the files an older one can hold: its cache's record, and
        -- the pruning of an old one once the cache moves on, relief_run.lua)
        modelsDir = function(k) return "models/v" .. Engine.Scene.MODELS_VERSION .. "/" .. k end,
        modelFiles = function(dir)
          return Engine.Scene.modelFiles(function(name) return mod.cache:read(dir .. "/" .. name) end)
        end,
        -- (built only while the battle scene is on: a player who keeps Classic never pays for it)
        wanted = function() return Engine.Scene.enabled == true end,
        -- (another mod's world the battles': a relief already kept is read for the stage search,
        -- none is built)
        cacheOnly = function() return Engine.worldAside and Engine.worldAside() == true end,
      })
      if okR and type(run) == "table" then
        reliefRun = run
        Engine.Scene.reliefRun = run
        -- (the models' cache: the mod's, under the same game key as the relief's)
        Engine.Scene.modelCache = {
          read = function(name)
            local k = run.gameKey()
            local okC, b = pcall(function() return k and mod.cache:read("models/v" .. Engine.Scene.MODELS_VERSION .. "/" .. k .. "/" .. name) end)
            return okC and b or nil
          end,
          write = function(name, bytes)
            local k = run.gameKey()
            return k and pcall(function() mod.cache:write("models/v" .. Engine.Scene.MODELS_VERSION .. "/" .. k .. "/" .. name, bytes) end)
          end,
          delete = function(name)
            local k = run.gameKey()
            return k and pcall(function() mod.cache:delete("models/v" .. Engine.Scene.MODELS_VERSION .. "/" .. k .. "/" .. name) end)
          end,
          exists = function(name)
            local k = run.gameKey()
            local okE, e = pcall(function() return k and mod.cache:exists("models/v" .. Engine.Scene.MODELS_VERSION .. "/" .. k .. "/" .. name) end)
            return okE and e == true
          end,
        }
      else
        mod.log:warn("relief: the background build is off (%s)", tostring(run))
      end
    else
      mod.log:warn("relief: the background build is off (%s)", tostring(okM and (Post and "no runner" or "no post passes") or WorldMaps))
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
  -- (Papermon's field the one that is on, any of its views: our own world is never a battle's)
  function Engine.papermonField()
    local w = Engine.fieldWorld and Engine.fieldWorld()
    return type(w) == "table" and w.id == "papermon:hd"
  end
  -- (another mod's world the battles', so nothing of ours is built, warmed or asked about:
  -- Papermon's field on, or SuperVoxel69's voxels with Battle Scene on MODDED)
  function Engine.worldAside()
    if Engine.papermonField() then return true end
    return Engine.Sv ~= nil and Engine.Sv.on() == true
  end
  -- (the 3D field that is on, its FieldWorlds.LIST entry, or nil: Battle Scene MODDED draws in
  -- SuperVoxel69's)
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
    -- (Battle Scene: OVERWORLD our world; MODDED SuperVoxel69's while its voxels are on, else ours)
    local sceneMode = option("battle_scene", "classic")
    if Engine.Sv then Engine.Sv.enabled = sceneMode == "modded" end
    if Engine.Pm then Engine.Pm.enabled = sceneMode == "overworld" or sceneMode == "modded" end
    if Engine.Scene then
      Engine.Scene.enabled = sceneMode == "overworld" or sceneMode == "modded"
      Engine.Scene.cacheModels = option("scene_cache", true) ~= false
      -- (Emerald 3DS's diorama blur, its strength 0..1: their default is the full blur)
      Engine.Scene.blur = option("scene_blur", true) ~= false and 1 or 0
      -- (the time of day the scene is lit by: src/clock.lua, the game's clock or WoobleDex's)
      Engine.Scene.timeOfDay = Clock and option("scene_daytime", true) ~= false and Clock.minute or nil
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
  if Engine.Scene then
    mod.events:on("map.entered", function(ev)
      if not (ev and ev.mapId and Engine.Scene.enabled) then return end
      -- (another mod's world the battles', never ours - nothing of ours is readied
      -- or cached; a battle's stage search readies only what it looks at, src/gen3.lua's sceneFor)
      if Engine.worldAside and Engine.worldAside() then return end
      if Engine.Scene._tidyHidden then pcall(Engine.Scene._tidyHidden, ev.via) end
      -- (this map's models first; then, Scene Cache on, every town's built and kept that the
      -- cache does not hold yet)
      pcall(Engine.Scene.warm, ev.mapId)
      if Engine.Scene.cacheModels and Engine.Scene.warmAll then pcall(Engine.Scene.warmAll) end
    end)
  end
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
  if reliefRun then
    local okI, hooked = pcall(reliefRun.install)
    if not (okI and hooked) then mod.log:warn("relief: no frame hook (%s)", tostring(hooked)) end
  end
  pcall(install)

  -- WoobleView's own prompts (src/prompt.lua): the first-run question about 3D battles (each 3D game, once),
  -- the 3D cache's progress bar, short notices
  local Prompt
  if Engine.Scene then
    local promptOf = loadSibling(mod, "src/prompt.lua")
    local okP, p = pcall(function() return type(promptOf) == "function" and promptOf({ mod = mod, Scene = Engine.Scene,
      -- (no 3D question or build offer while another mod's world is the battles')
      aside = function() return Engine.worldAside and Engine.worldAside() == true end }) end)
    if okP and type(p) == "table" then
      Prompt = p
      hd.prompt = p
      local okI, err = pcall(Prompt.install)
      if not okI then mod.log:warn("prompt: %s", tostring(err)) end
    end
  end

  mod.events:on("mod.options_changed", function(ev)
    if not (ev and ev.mod == mod.id) then return end
    applyOptions()
    -- Build 3D Cache and Clear 3D Cache: rows pressed in the options (each set to "go"), run and
    -- set back (the Build row when its build ends)
    if Prompt and ev.value == "go" then
      local okV, GV = pcall(require, "src.core.GameVersion")
      local game3d = okV and GV.get and Prompt.GAMES_3D and Prompt.GAMES_3D[GV.get()] == true
      if ev.key == "scene_build" then
        if not game3d then
          Prompt.notify("The 3D cache is built in Ruby, Sapphire, Emerald, FireRed and LeafGreen")
          Prompt.setOption("scene_build", "idle")
        elseif not Prompt.build() then
          Prompt.setOption("scene_build", "idle")
        end
      elseif ev.key == "scene_clear" then
        Prompt.clear()
        Prompt.setOption("scene_clear", "idle")
      end
    end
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
