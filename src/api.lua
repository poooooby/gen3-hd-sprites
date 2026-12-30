-- mod.exports: what other mods use.
--
--   local hd = mod:find("gen3-hd-sprites")
--   if hd and hd.exports.isActive() then ... end
--
--   tag(image, spec)      draw this image at window resolution wherever a battle or the
--                         field draws it. spec (all optional):
--                           scale    = k        size multiplier (1 = the size it is drawn at)
--                           anchor   = "feet"   scale about the bottom-centre of the drawn quad
--                                               (field sprites); otherwise about `lowPivot`
--                           texture  = img      draw this image instead (a full-resolution
--                           quad     = q        frame of the low-res image that is tagged), its
--                           pivot    = {x, y}   pivot standing where the low-res image's
--                           lowPivot = {x, y}   lowPivot (default {32, 32}, the engine's pic origin)
--                           quadPivots = { [quad] = {x, y, scale} }  a draw through one of these
--                                               quads scales about its own point (quad-local)
--                                               instead of lowPivot / the feet, e.g. a sprite
--                                               drawn cut short; `scale` (optional) replaces the
--                                               spec's scale for it (1 = a slice already drawn at
--                                               its final size). Read at draw time, so it may grow.
--                           filter   = "nearest" (default) or "linear"
--                           top      = n        the first row of art in the frame (quad pixels),
--                                               the highest over the animation; Battle Fit fits
--                                               the art, not the frame's empty margin (default 0)
--                           side     = "enemy" (default) or "player": whose Pokemon it is
--                           body     = {x0, y0, x1, y1}  (side "player") its resting body box
--                                               (quad pixels): Battle Fit keeps its top at or
--                                               below the tallest cart back sprite's (y 52) and,
--                                               when it can, at most 30% of it under the
--                                               player's HP box and text box
--   untag(image)
--   tagOf(image)          the spec an image was tagged with, or nil: a mod that draws a tagged
--                         pic outside the battle, field and Pokedex passes (PlayNav's Super
--                         Training rides the player's back pic on its own top screen) can draw
--                         the full-resolution texture itself instead of the low-res stand-in
--   isActive()            the engine seams were found and wrapped
--   enabled(pass)         "battle", "field" or "dex" (the Pokedex screens): is it on (the
--                         player's options)
--   setEnabled(pass, on)
--   cap(pass)             most tagged draws (layers) a pass may use before the rest are drawn
--                         on the game's pixels, at their own size: battle 8, field 12, dex 8. Each
--                         layer is one window-sized canvas. On the field a tagged draw wholly off
--                         the screen takes none.
--   setCap(pass, n)       change it (1..32)
--   stats()               counters for debugging: splits, composites, flattened, overCap,
--                         offCanvas
--   features              { quadPivots = true, dex = true, battleFit = true, flip = true,
--                         shades = true, shadow = true }: what this version supports (shadow:
--                         a tag's contact shadow, spec.shadow, drawn under its frame)
--   fitEnabled()          Battle Fit is on: the battle scene zooms out so tall sprites fit
--                         under the top of the screen (the UI is never zoomed)
--   setFit(on)            turn Battle Fit on or off (it pulls back to 40% at most); the old
--                         "off" / "fit" / "tall" still work, "fit" and "tall" meaning on
--   sceneZoom()           the battle scene's zoom this frame (1 = none)
--   sceneEnabled() / setScene(on)   Battle Scene (Gen 3): battles over the overworld in 2.5D
--                         (needs Battle Fit)
--   realSizes() / setRealSizes(on)  3D Sizing: in the 3D world the Pokemon at their real size
--                         and the battle fitted round them; off, drawn as in classic battles
--   sizeMode() / setSizeMode(m)  3D Sizing's choice: "off", "minimal", "medium" or "accurate"
--                         (setRealSizes(true) keeps the last of the three on)
--   fillEnabled() / setFill(on)   Fill Screen: the battle scene fills the screen, its UI
--                         docked to the bottom at its own scale (needs Battle Fit)
--   uiMap()               where this frame's UI canvas went when WoobleView placed it (Fill
--                         Screen, a card), else nil (the Renderer's own blit: its arguments say).
--                         For a mod drawing over the UI at window resolution: valid from the UI
--                         canvas's blit until the next frame begins (render.hud included). The
--                         live table: read it, never write it or keep it. UI canvas pixel (x, y) is at
--                         window (map.x + x * map.sx, Y + y * map.sy), Y = map.topY when
--                         map.banded and y < map.split (an upright battle's top band, moved up),
--                         else map.y; clip to map.box (or topBox / lowBox by band), {x, y, w, h}.
--                         map.winSerial == map.serial: a battle intro's black bars went across
--                         the whole view, open between window rows map.winTop and map.winBottom
--                         (else they are in the UI's own place).
--                         The Renderer may blit the UI canvas again in the same frame: the
--                         first is the one placed, the rest are taken as done.
--   battlerRect(key)      a battle Pokemon's body box as this frame drew it on the window: x0, y0,
--                         x1, y1 (window px) | nil when it wasn't drawn through WoobleView this
--                         frame (no Battle Fit, a pass flattened, a Fill Screen card). key: its
--                         side ("player" / "enemy"), or in a double battle its battler id (0..3).
--                         Whatever the fit, 3D Sizing or the 3D world made of it. Valid from the
--                         battle's blit until the next frame begins (render.hud included).
--   holdHud(who, on)      hold the battle's HUD where it is (Fill Screen: the foe's HP box) while
--                         `who` (any key of the caller's) holds it - a Pokemon drawn giant for a
--                         while (Galar Rising's Dynamax): the camera still pulls back for it, the
--                         box stays; let go by every holder, it eases on from there.
--   reserveBottom(who, y) on an upright screen, keep the battle (Fill Screen) above window row y:
--                         `who` (any key of the caller's) draws from there down - a touch panel.
--                         The picture docks on that row as on the touch controls' top, whatever the
--                         Pokemon's sizes, instead of standing centred. Call it each frame it holds
--                         (it lapses 10 frames after the last call); y nil lets go.
--                         features.reserveBottom.
--   claimBattleText(who, on)  Gen 3: `who` (any key of the caller's) draws the battle's text box
--                         and menus itself: the Battle Text Box stands down for the cart's own (which
--                         the caller leaves out), the scene framed to the cart's row 112. Call it
--                         each frame it holds (it lapses 10 frames after the last call); on false
--                         lets go. features.claimBattleText.
--   boxDrop()             Gen 3: canvas rows the player's HP boxes (battlers 0 and 2) are drawn lower
--                         this frame, while the battle hides its text box; 0 as a rule. For a mod
--                         drawing those boxes itself. features.boxDrop.
--   giant(id, info)       a battle Pokemon drawn giant for a while (Galar Rising's Dynamax), by
--                         battler id (0..3; singles 0 the player's, 1 the foe's); info = { scale =
--                         its draw's scale over its own, dx =, dy = canvas px its centre moves, image
--                         = the picture drawn in its place (a Gigantamax form's: tagged, its lowPivot
--                         at its feet) or nil, grow = 0..1 how far grown }, read each call (a table
--                         the caller may keep and reuse); nil: back to its own size. Battle Fit
--                         frames it where it rests at that size, whatever a move does to it; in the
--                         3D world with 3D Sizing it stands toward the tallest Pokemon's height as
--                         it grows. Call it each frame it is drawn so (before the battle's draw).
--   battleWeatherDrawn()  true when the 3D battle scene drew the battle's own weather and terrain
--                         this frame or the last (Battle Scene on, a battle up, its world drawn:
--                         rain, sun, sandstorm, hail; WoobleDex's terrains). A mod that draws its
--                         own weather over battles (Galar Rising's) stands down then. Also
--                         features.battleWeather.
--   barTop()              the UI canvas row where the Battle Text Box's bar starts (124) on a
--                         frame it was drawn (this frame or the last), else nil (no bar: the
--                         cart's text box at row 112, or none). features.barTop.
--   registerBattleWorld(key, spec)  give the battles whose terrain key (BattleChrome's sheet
--                         key) is `key` a world of the caller's in the 3D battle scene, in place of
--                         the map round the player: spec = { sky = Image (the far backdrop, shown
--                         over the battle's top quarter and turning with the camera; any size, drawn
--                         to cover the view, side by side copies mirrored), ground = { r, g, b } or
--                         Image (the floor: a colour in soft streaks, or a picture tiled every 6
--                         tiles), haze = { r, g, b } (what the floor fades into before it dissolves
--                         into the sky: the colour the sky picture's foot should meet it in), light
--                         = { r, g, b } (optional: the floor's and props' tint), props = { { image
--                         = Image (straight alpha, its foot at the bottom middle), x, z, h, shadow
--                         = false (optional: none) }, ... } (optional, at most 64: cards standing on
--                         the floor, x tiles right and z tiles away from the camera from the
--                         battle's middle, h tiles tall, a tile a metre; at rest the foe's feet
--                         stand about (1.7, 0.6), the player's Pokemon's about (-1.1, -1.5), and a
--                         16:9 window shows about 2.5 tiles either side at the foe and up to about 3
--                         tiles back, more on a tall screen or with the Battle Camera tilted; each
--                         faces the camera as it turns, hazes gently with distance, stands in the
--                         haze's mist past where the floor dissolves, hides a battler behind it, a
--                         soft shadow under it), wallpaper = Image (optional: framed as the
--                         terrain's 256 x 160 wallpaper, larger - 1024 x 640, say - drawn sharp in
--                         its place when Battle Scene is off and Battle Fit on) }; colours 0..1.
--                         The pictures are copied (theirs left as they are) as first drawn. nil spec
--                         takes it away; a battle already shown keeps the world it was built with.
--                         The camera, its entrance, the 3D battlers, shadows, Battle Fit and Fill
--                         Screen are as anywhere; no field weather or time of day, the battle's own
--                         weather and terrain still. The world only while Battle Scene is on
--                         Overworld; else the battle draws its terrain sheet (or the wallpaper) as
--                         ever. Returns true, or false and why.
--                         features.battleWorld.
--   battleWorldShown()    the key of the registered world the 3D battle scene drew this frame or
--                         the last, else nil (so a mod knows its own wallpaper was replaced).

return function(mod, hd, state)
  local exports = {}
  exports.version = 2
  exports.features = { quadPivots = true, dex = true, battleFit = true, tagOf = true, flip = true,
                       shades = true, uiMap = true, speciesSize = true, shadow = true, frame = true,
                       battlerRect = true, holdHud = true, giant = true, battleWeather = true,
                       barTop = true, battleWorld = true, reserveBottom = true,
                       claimBattleText = true, boxDrop = true }
  exports.tag = function(image, spec) return hd.tag(image, spec) end
  exports.untag = function(image) return hd.untag(image) end
  exports.tagOf = function(image) return hd.tagOf(image) end
  -- (off while it is down after a failure, hd.down: a sprite mod then draws its own plain
  -- sprites, not the stand-ins it leaves for this mod to draw over)
  exports.isActive = function() return state.active == true and not hd.down() end
  -- (and off for a pass it steps aside from, a screen OmniUI draws (src/omni.lua): there the game
  -- draws the sprite mod's pic itself, so it hands over its plain sprite, not a stand-in)
  exports.enabled = function(pass)
    if not (state.active == true and hd.enabled[pass] == true and not hd.down()) then return false end
    -- (peeked, not asked: asking would keep a claimed pass held, src/omni.lua)
    local ok, aside = pcall(function() return hd.asidePeek ~= nil and hd.asidePeek(pass) end)
    return not (ok and aside == true)
  end
  exports.setEnabled = function(pass, on)
    if hd.enabled[pass] ~= nil then hd.enabled[pass] = on and true or false end
  end
  exports.cap = function(pass) return hd.caps[pass] end
  exports.setCap = function(pass, n)
    n = tonumber(n)
    if hd.caps[pass] ~= nil and n then hd.caps[pass] = math.max(1, math.min(32, math.floor(n))) end
    return hd.caps[pass]
  end
  exports.fitEnabled = function()
    return state.active == true and hd.enabled.battle == true and hd.fit.enabled == true and not hd.down()
  end
  exports.setFit = function(on)
    hd.fit.enabled = hd.fit.available == true and on ~= nil and on ~= false and on ~= "off"
  end
  exports.fillEnabled = function()
    return exports.fitEnabled() and hd.fit.fill == true
  end
  exports.setFill = function(on)
    hd.fit.fill = on and hd.fit.fillAllowed ~= false and true or false
  end
  -- Battle Scene (Gen 3): the battle over the overworld in 2.5D
  exports.sceneEnabled = function()
    return exports.fitEnabled() and hd.scene ~= nil and hd.scene.enabled == true
  end
  exports.setScene = function(on)
    if hd.scene then hd.scene.enabled = on and true or false end
  end
  exports.realSizes = function() return hd.fit.worldSizes ~= false end
  exports.setRealSizes = function(on) hd.fit.worldSizes = on and true or false end
  exports.sizeMode = function()
    return hd.fit.worldSizes == false and "off" or (hd.fit.sizeMode or "medium")
  end
  exports.setSizeMode = function(m)
    if m == "off" then hd.fit.worldSizes = false return end
    if m ~= "minimal" and m ~= "accurate" then m = "medium" end
    hd.fit.worldSizes, hd.fit.sizeMode = true, m
  end
  -- (tests: the core itself, its fit and world sizes)
  exports._core = function() return hd end
  -- (tests: aim the current battle scene's settled camera at map cell (tx, tz), pitch in
  -- degrees, distance in tiles; nil to leave the stage's)
  exports._sceneLook = function(tx, tz, pitch, dist, yaw)
    local s = hd.scene and hd.scene.last
    local Camera = hd.scene and hd.scene.Camera
    if not (s and Camera) then return false end
    s.to = Camera.pose(tx, tz, pitch and math.rad(pitch) or nil, dist, s.to and s.to.ty or 0,
      yaw and math.rad(yaw) or 0)
    s.progress, s.landed = 1, true
    return true
  end
  -- (dev: a relief.bin's bytes for the scene to draw, src/scene/relief.lua; read by the driver)
  exports._sceneRelief = function(bytes)
    return hd.scene and hd.scene.setReliefBytes and hd.scene.setReliefBytes(bytes) or false
  end
  -- (dev: WoobleView's prompt ticked by hand - a driver's frames skip core.update - and its
  -- phase up, or nil)
  exports._promptTick = function(dt)
    if hd.prompt then hd.prompt._tick(dt) end
    return hd.prompt and hd.prompt.phase() or nil
  end
  exports._promptWhy = function() return hd.prompt and hd.prompt._why() or "no prompt module" end
  -- (dev: the 3D cache cleared, as Clear 3D Cache does)
  exports._cacheClear = function()
    return hd.scene and hd.scene.cacheClear and pcall(hd.scene.cacheClear) or false
  end
  exports._sceneWarm = function(mapId)
    local s = hd.scene
    if not (s and s.warm) then return nil end
    local n = mapId == "all" and s.warmAll() or s.warm(mapId)
    while s.warmStep() > 0 do end
    return n
  end
  -- (dev: a readied model's parts and their bounds, by spec name) -> { { tag, n, x0, y0, z0, x1, y1, z1 } }
  exports._sceneModelBounds = function(name)
    local s = hd.scene
    local md = s and s.modelOf and s.modelOf(name)
    if not md then return nil end
    local by, order = {}, {}
    for _, t in ipairs(md.tris) do
      local tag = tostring(t.tag or "?"):gsub("%..*$", "")
      local b = by[tag]
      if not b then b = { tag = tag, n = 0, 1e9, 1e9, 1e9, -1e9, -1e9, -1e9 }; by[tag] = b; order[#order + 1] = b end
      b.n = b.n + 1
      for k = 1, 3 do
        local p = t[k]
        b[1], b[2], b[3] = math.min(b[1], p[1]), math.min(b[2], p[2]), math.min(b[3], p[3])
        b[4], b[5], b[6] = math.max(b[4], p[1]), math.max(b[5], p[2]), math.max(b[6], p[3])
      end
    end
    return order
  end
  -- (dev: a model's art as rows of '#' (drawn) and '.' (cleared ground))
  exports._sceneModelArt = function(name)
    local s = hd.scene
    local md = s and s.modelOf and s.modelOf(name)
    if not md then return nil end
    local art, rows = md.art, {}
    for y = 0, art.h - 1 do
      local r = {}
      for x = 0, art.w - 1 do r[#r + 1] = art.px[(y * art.w + x) * 4 + 4] >= 0.5 and "#" or "." end
      rows[#rows + 1] = table.concat(r)
    end
    return rows
  end
  -- (dev: a readied model, built afresh with its texture kept: { tris, art, tex, spec }, for the
  -- proofs, tests/model_check.lua)
  exports._sceneModel = function(name)
    local s = hd.scene
    return s and s.modelOf and s.modelOf(name, true) or nil
  end
  -- (dev: every building spec's name, in order)
  exports._sceneSpecNames = function()
    local s = hd.scene
    return s and s.specNames and s.specNames() or {}
  end
  -- (dev: a model's art itself, { w, h, px }, built afresh)
  exports._sceneModelArtRaw = function(name)
    local s = hd.scene
    local md = s and s.modelOf and s.modelOf(name)
    return md and md.art or nil
  end
  -- (dev: false lays the ground under buildings by the old rule - the commonest spec ground round
  -- each, the map's paint in every cell it paints otherwise - for before-and-after shots)
  exports._sceneGroundPlan = function(on)
    if hd.scene then hd.scene.groundPlanOff = on == false end
  end
  -- (dev: a metatile's two layers at a pixel, through the scene's pixel source) -> r,g,b,a, r,g,b,a
  exports._scenePixel = function(pair, mid, x, y)
    local s = hd.scene
    local okN, NativeTileset = pcall(require, "src.core.game3.tileset_native")
    local src = s and s._pixelSource and okN and NativeTileset and s._pixelSource(NativeTileset, pair)
    if not src then return nil end
    local r0, g0, b0, a0 = src.under(mid, x, y)
    local r1, g1, b1, a1 = src.over(mid, x, y)
    return r0, g0, b0, a0, r1, g1, b1, a1
  end
  -- (dev: one slice of the relief's background build, as the frame hook runs it; the drivers
  -- call it since their frames skip the engine's update hook) -> state, detail, phases
  exports._reliefStep = function(watch)
    local run = hd.scene and hd.scene.reliefRun
    if not run then return nil end
    -- (dev: watch = seconds, the stretches between ticks longer than that, in run.gaps)
    if watch and not run.watch then run.watch, run.gaps = watch, {} end
    local st = run.state()
    if st == "idle" then run.start() end
    run.step()
    return run.state()
  end
  -- (dev: n of an older cache's files deleted, as the frame hook does a few a frame) -> how many left
  exports._reliefPrune = function(n)
    local run = hd.scene and hd.scene.reliefRun
    return run and run.pruneStep and run.pruneStep(n) or 0
  end
  -- (dev: a layout's bridge read afresh - its blocks, the curb's height, the read - and a block's
  -- triangles)
  exports._bridgeBlocks = function(name)
    if not (hd.scene and hd.scene._bridgeBlocks) then return nil end
    return hd.scene._bridgeBlocks(name)
  end
  -- (a layout's deck table, for an overworld that lifts its walkers; dev: the models standing in a
  -- layout, their footprints and tops)
  exports.sceneDecks = function(name)
    return hd.scene and hd.scene.decks and hd.scene.decks(name) or nil
  end
  exports._findWhy = function(name, spec, x, y)
    return hd.scene and hd.scene._findWhy and hd.scene._findWhy(name, spec, x, y) or nil
  end
  exports._layoutModels = function(name, runs)
    return hd.scene and hd.scene._layoutModels and hd.scene._layoutModels(name, runs) or nil
  end
  exports._layoutCover = function(name)
    if not (hd.scene and hd.scene._layoutCover) then return nil, "no scene" end
    return hd.scene._layoutCover(name)
  end
  -- (dev: tests/drivers/emerald_prints.lua) the game's prints checker (src/scene/prints.lua) and
  -- every layout's prints
  exports._scenePrints = function()
    return hd.scene and hd.scene.prints and hd.scene.prints() or nil
  end
  exports._layoutPrints = function()
    if not (hd.scene and hd.scene._layoutPrints) then return nil end
    return hd.scene._layoutPrints()
  end
  -- (dev: the rooms read afresh up to `upto`, and a piece's model)
  exports._rooms = function(upto)
    if not (hd.scene and hd.scene._rooms) then return nil end
    return hd.scene._rooms(upto)
  end
  exports._roomsJob = function(budget, fresh, watch)
    return hd.scene and hd.scene._roomsJob and hd.scene._roomsJob(budget, fresh, watch)
  end
  exports._roomLayout = function(name)
    return hd.scene and hd.scene._roomLayout and hd.scene._roomLayout(name)
  end
  exports._roomBuild = function(piece, bare)
    return hd.scene and hd.scene._roomBuild and hd.scene._roomBuild(piece, bare)
  end
  exports._bridgeJob = function(name, budget, fresh, watch)
    return hd.scene and hd.scene._bridgeJob and hd.scene._bridgeJob(name, budget, fresh, watch)
  end
  exports._bridgeMesh = function(block, curbHeight)
    return hd.scene and hd.scene._bridgeMesh and hd.scene._bridgeMesh(block, curbHeight)
  end
  -- (dev: the Scene Workshop, tests/drivers/workshop.lua - the tuning, the last scene, built again
  -- after a change, drawn from any pose, and where the mod's files are; and a scene built for a
  -- made-up battle state, tests/drivers/stage_census.lua)
  exports._workshop = function()
    local s = hd.scene
    if not s then return nil end
    return { Tune = s.Tune, Camera = s.Camera, Trees = s.Trees, Relief = s.Relief, last = function() return s.last end, rebuild = s._rebuild,
             view = s._view, path = mod.path, game = s._game, forBattle = s.forBattle, Stage = s.Stage, FEET = s.FEET, SPRITES = s.SPRITES,
             setMinute = function(m) s.timeOverride = m end }
  end
  -- (tests: the current battle scene alone, as image data w x h)
  exports._sceneShot = function(w, h)
    return hd.scene and hd.scene.snapshot and hd.scene.snapshot(w, h) or nil
  end
  exports.uiMap = function() return hd.uiLive == true and hd.uiMap or nil end
  exports.holdHud = function(who, on) if hd.holdHud then hd.holdHud(who, on) end end
  exports.reserveBottom = function(who, y) if hd.reserveBottom then hd.reserveBottom(who, y) end end
  -- (who draws the battle's text box in our place -> the frame it was last said: src/gen3.lua's wanted)
  local claims = {}
  exports.claimBattleText = function(who, on)
    if who ~= nil then claims[who] = on and (hd.frames or 0) or nil end
  end
  hd.textClaimed = function()
    for who, at in pairs(claims) do
      if (hd.frames or 0) - at <= 10 then return true end
      claims[who] = nil
    end
    return false
  end
  exports.boxDrop = function() return hd.stats and tonumber(hd.stats.boxDrop) or 0 end
  exports.giant = function(id, info) if hd.setGiant then hd.setGiant(id, info) end end
  -- whether the 3D battle scene drew the battle's own weather and terrain this frame or the last
  -- (Battle Scene on, a battle up, the world drawn: src/scene/battle_weather.lua) - a mod that
  -- draws its own weather over battles stands down then
  -- the UI canvas row (of its 240 x 160, as uiMap maps it) where the Battle Text Box's bar
  -- starts, on a frame it was drawn (this frame or the last); nil when no bar was drawn (Battle
  -- Text Box off, the bottom UI hidden, no battle pass, OmniUI's battle). A mod clipping its own
  -- picture at the text box's top (the cart's row 112) clips there instead.
  exports.barTop = function()
    local f = hd.barDrawn
    if f ~= nil and f >= (hd.frames or 0) - 1 then return hd.barRow end
    return nil
  end
  exports.battleWeatherDrawn = function()
    local S = hd.scene
    local f = S and S.drawnFrame
    return S ~= nil and S.enabled == true and f ~= nil and f >= (hd.frames or 0) - 1
  end
  exports.registerBattleWorld = function(key, spec)
    local S = hd.scene
    if not (S and S.setWorld) then return false, "no battle scene" end
    return S.setWorld(key, spec)
  end
  exports.battleWorldShown = function()
    local S = hd.scene
    local f = S and S.worldFrame
    if S ~= nil and S.enabled == true and f ~= nil and f >= (hd.frames or 0) - 1 then return S.worldKey end
    return nil
  end
  exports.battlerRect = function(key)
    local r = hd.battlerRects and hd.battlerRects[key]
    if not (r and r.on) then return nil end
    return r[1], r[2], r[3], r[4]
  end
  exports.sceneZoom = function()
    if not exports.fitEnabled() then return 1 end
    return hd.fit.z
  end
  exports.stats = function()
    local s = {}
    for k, v in pairs(hd.stats) do s[k] = v end
    return s
  end
  mod.exports = exports
end
