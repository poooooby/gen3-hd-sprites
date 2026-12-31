-- Black's or White's battles, in the game: the arena as it opens, the command menu, a move and the Bag,
-- as pictures in SHOT_DIR, with the frame times in driver.log. Set
--   BW_W, BW_H the window   BW_HI=1 High Res Models   BW_DUAL=1 both screens   BW_NOFILL=1 Fill Screen off   BW_NOFIT=1 Battle Fit off
--   BW_OWN=1 the game's own Pokemon   BW_OPEN=n a picture each n frames from the send-out
--   BW_3D=1 Battle Scene on 3D   BW_SURF=1 surfing   BW_FLASH=1 Flash used   BW_SWIRL=1 the way into a battle first
--   BW_FILM=n a picture each n frames of the whole move
--   BW_AT zone:id,x,y       BW_MON, BW_FOE, BW_MOVE species and move   BW_TRAINER a trainer's number, or BW_FORMAT 1 double, 2 triple, 3 rotation: the first such trainer
-- POKEPORT_GAME=black POKEPORT_DRIVER=<this file> lovec . --game=black
return function(game)
  local env, RT, none = os.getenv, require("src.mods.Runtime"), function() end
  local dir = env("SHOT_DIR")
  local f = io.open(dir .. "/driver.log", "w")
  local function log(...) local t = { ... } for i = 1, select("#", ...) do t[i] = tostring(t[i]) end f:write(table.concat(t, " "), "\n") f:flush() end
  local slow, count = {}, 0
  local function frame()
    local t = love.timer.getTime()
    coroutine.yield()
    count = count + 1
    local ms = (love.timer.getTime() - t) * 1000
    if ms > 16 then slow[#slow + 1] = ("%d:%.0f"):format(count, ms) end
  end
  local n = 0
  local function shot(name)
    n = n + 1
    local got, want = false, n
    love.graphics.captureScreenshot(function(d)
      local h = io.open(("%s/%02d_%s.png"):format(dir, want, name), "wb") h:write(d:encode("png"):getString()) h:close() got = true
    end)
    for _ = 1, 5 do frame() if got then break end end
  end
  local ok, err = xpcall(function()
    love.window.setMode(tonumber(env("BW_W") or 1280), tonumber(env("BW_H") or 720), { resizable = true, vsync = 0 })
    love.audio.setVolume(0)
    frame()
    local L, id = game.mods, "gen3-hd-sprites"
    log("mod", L.exports[id] ~= nil)
    L.modOptions = L.modOptions or {}
    L.modOptions[id] = L.modOptions[id] or {}
    L.modOptions[id].fill_screen = env("BW_NOFILL") == nil
    L.modOptions[id].battle_fit = env("BW_NOFIT") == nil
    L.modOptions[id].battle_scene = env("BW_3D") and "overworld" or "classic"
    if env("BW_OWN") then
      local pack = "g9-battle-sprites-gen3"
      L.modOptions[pack] = L.modOptions[pack] or {}
      L.modOptions[pack].enable_battle_sprites = false
      L.events:emit("mod.options_changed", { mod = pack, key = "enable_battle_sprites" })
    end
    L.events:emit("mod.options_changed", { mod = id, key = "fill_screen" })
    game.host.highResModels = env("BW_HI") ~= nil
    game.dualScreen = env("BW_DUAL") ~= nil
    game:applyDisplay()
    local p = require("src.core.game5.Profile").new(game.version)
    p.name, p.stage, p.starter, p.postgame = "Hilbert", 65, 495, true
    local map, x, y = (env("BW_AT") or "zone:41,10,5"):match("([^,]+),(%d+),(%d+)")
    p.map, p.x, p.y, p.dir = map, tonumber(x), tonumber(y), "up"
    p.party = {}
    for i, s in ipairs({ tonumber(env("BW_MON") or 497), 500, 503 }) do p.party[i] = game.battle:mon(s, 40 + i * 5) end
    local move = tonumber(env("BW_MOVE") or 0)
    if move > 0 then p.party[1].moves[1] = { id = move, pp = game.battle:move(move).pp } end
    game.player, game.continue = p, nil
    require("src.core.game5.Lifecycle").write = function() return true end
    game:scene("field")
    if p.services and env("BW_SURF") then p.services.surf = map end
    if p.services and env("BW_FLASH") then p.services.flash = true end
    for _ = 1, 40 do frame() end
    shot("field")
    local trainer = tonumber(env("BW_TRAINER") or 0)
    if env("BW_FORMAT") then
      for i = 1, 600 do
        local ok, t = pcall(game.battle.data.trainer, game.battle.data, i)
        if ok and type(t) == "table" and t.format == tonumber(env("BW_FORMAT")) then trainer = i break end
      end
      log("trainer", trainer)
    end
    count, slow = 0, {}
    game:event(function(g)
      if env("BW_SWIRL") then require("src.core.game5.Encounter").play(g, 1) end
      if trainer > 0 then g:fight("trainer", { trainerId = trainer })
      else g:fight("wild", { mon = g.battle:mon(tonumber(env("BW_FOE") or 506), 20) }) end
    end)
    local b, shots = game.battle, 0
    local each = tonumber(env("BW_OPEN") or 0)
    for i = 1, 3000 do
      frame()
      local e = b.effect
      if each > 0 and game.mode == "battle" and e and e.firstThrow and b.elapsed > 2.4 and i % each == 0 then shot("out") end
      if game.mode == "battle" and i % 55 == 0 and shots < 6 then shots = shots + 1 shot("open") end
      if game.mode == "battle" and b.mode == "commands" then break end
      if i % 20 == 0 then game:press("a") end
    end
    log("opened", b.mode, "slow frames", table.concat(slow, " "))
    for _ = 1, 30 do frame() end
    shot("commands")
    local ex = L.exports[id]
    local hd = ex and ex._core and ex._core()
    log("wide", hd and hd.ds and hd.ds.stats.wide, "fitted", hd and hd.ds and hd.ds.stats.fitted)
    log("spot", hd and hd.ds and hd.ds.stats.spot, "drawn", hd and hd.ds and hd.ds.stats.drawn, "err", hd and hd.ds and hd.ds.stats.error)
    local t = love.timer.getTime()
    for _ = 1, 60 do frame() end
    log("rest frame ms", (love.timer.getTime() - t) / 60 * 1000)
    local function press(key, frames) game:press(key) for _ = 1, frames or 12 do frame() end end
    b.cursor = 2
    press("a", 30)
    shot("bag")
    press("b", 30)
    b.cursor = 1
    press("a")
    shot("moves")
    press("a", 1)
    local film = tonumber(env("BW_FILM") or 0)
    if film > 0 then
      -- (a double battle: the target, then the second Pokemon's move)
      local worst, seen, own = 0, false, b.hero
      for i = 1, 2400 do
        local t0 = love.timer.getTime()
        frame()
        local e = b.effect
        local on = e and e.move and b.elapsed >= 0
        if on then
          seen = seen or e.source
          if e.source == seen then
            worst = math.max(worst, (love.timer.getTime() - t0) * 1000)
            if math.floor(b.elapsed * 60) % film == 0 then shot("film") end
          end
        elseif seen then break
        elseif i % 30 == 0 and b.mode ~= "message" then game:press("a") end
      end
      log("filmed", seen and seen.id, "worst ms", worst)
    else
      for i = 1, 5 do for _ = 1, 30 do frame() end shot("move") end
    end
    log("done")
  end, debug.traceback)
  if not ok then log("ERROR", err) end
  f:close()
  love.event.quit(0)
end
