-- sv69_cover.lua: how much of each side's Pokemon SuperVoxel69's world hides at each battle spot,
-- read off its depth (tools/spots_pick.py's --cover). Needs supervoxel69 in mods/.
-- CAND: the spots, as tools/spots_pick.py's --out writes them ("L <name> <map> ...", then
-- "P <class> <x> <y> <dx> <dz> <ty> <tier> <frameH> ..."). SLICE=i/n: every nth layout.
-- Writes SHOT_DIR/cover.txt: "V <class> <x> <y> <dx> <dz> <player 0..1> <enemy 0..1>", or "N ..."
-- where no battle could be stood. Then "D <class> <x> <y> <dx> <dz> <each of a double battle's four 0..1>
-- <how many of them stand on open ground> <how many off it: standsOn>". SHOTS=1: each spot's picture too.
local function env(n) local v = os.getenv(n); if v == "" then return nil end return v end
local G = love.graphics
-- (where a Pokemon stands, looked at a third of a tile either side and a little nearer: "open"; "off"
-- - over water in a land battle, past the map, or wholly in what blocks the way; else "edge")
local function standsOn(grid, x, z, cls)
  local open, blocked = 0, 0
  for _, o in ipairs({ { -0.35, 0 }, { 0.35, 0 }, { 0, 0.3 } }) do
    local c = grid.at(math.floor(x + o[1]), math.floor(z + o[2]))
    local kd = c and c.kind
    if kd == "grass" or kd == "sand" or kd == "floor" or (kd == "water" and cls ~= "land") then open = open + 1
    elseif kd == "blocked" then blocked = blocked + 1 else return "off" end
  end
  return open == 3 and "open" or blocked == 3 and "off" or "edge"
end
local function body(game, log)
  local U = dofile("tests/drivers/util.lua")
  love.window.setMode(480, 320, { resizable = true, vsync = 0 })
  U.wait(10)
  local ex = game.mods.exports["gen3-hd-sprites"]
  local hd = ex._core(); local Sc = hd.scene
  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  local o = game.mods.modOptions["gen3-hd-sprites"] or {}; game.mods.modOptions["gen3-hd-sprites"] = o
  o.battle_scene = "modded"
  game.mods.events:emit("mod.options_changed", { mod = "gen3-hd-sprites", key = "battle_scene", value = "modded" })
  game:_handleBootAction({ action = "new_game", name = "HD", gender = 0 }); U.wait(30)
  local Map, Player = require("src.core.game3.map"), require("src.core.game3.player")
  local sess = require("src.core.game3.runtime").getSession()
  local full = game.mods.exports["supervoxel69"].lib.full
  local Sv = hd.sv69
  -- (every spot as if its window were unchanged)
  Sc._spotK.stands = function() return true end
  local K, W, H = 2, 480, 320
  local mask = G.newCanvas(W, H, { format = "rgba8" })
  local sh = G.newShader([[
uniform Image dt; uniform vec2 ab; uniform vec4 at; uniform vec2 foot; uniform float bias;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 d = (sc - at.xy) / at.zw;
  float w = ab.y / (Texel(dt, d).r * 2.0 - 1.0 - ab.x);
  return vec4(w < foot.x - bias ? 1.0 : 0.0, w < foot.y - bias ? 1.0 : 0.0, 0.0, 1.0);
}]])
  local white = G.newCanvas(1, 1)
  -- (where a common-sized Pokemon is drawn, up from its feet: battle canvas pixels)
  local BOX = { player = { 72, 114, 14, 30 }, enemy = { 176, 70, 9, 20 } }
  local slice, of = (env("SLICE") or "1/1"):match("(%d+)/(%d+)"); slice, of = tonumber(slice), tonumber(of)
  local out = io.open(env("SHOT_DIR") .. "/cover.txt", "w")
  local t0, n, bad, k, skip, L = love.timer.getTime(), 0, 0, 0, false, nil
  for line in io.lines(env("CAND")) do
    local p = {}; for w in line:gmatch("%S+") do p[#p + 1] = w end
    if p[1] == "L" then
      k = k + 1; skip = (k - 1) % of ~= slice - 1
      if not skip then
        L = p[2]
        local ok = pcall(Map.load, nil, game, p[3], { x = 1, y = 1, facing = "up" })
        if not ok then skip = true; log("not loaded " .. L) else
          local t = love.timer.getTime()
          U.wait(2)
          while love.timer.getTime() - t < 120 do pcall(full.step, game); U.wait(1); if full.ready then break end end
          for _ = 1, 12 do pcall(full.step, game); U.wait(1) end
          if not full.ready then skip = true; log("not ready " .. L) end
          out:write("L " .. L .. "\n"); out:flush()
        end
      end
    elseif not skip then
      local cls, x, y = p[2], tonumber(p[3]), tonumber(p[4])
      sess.x, sess.y = x, y
      Player.cellX, Player.cellY, Player.px, Player.py, Player.targetX, Player.targetY = x, y, x * 16, y * 16, x, y
      Player.surfing = cls == "surf"; Player.moving = false; Player.facing = "up"
      local spot = { class = cls, x = x, y = y, dx = tonumber(p[5]), dz = tonumber(p[6]), ty = tonumber(p[7]), tier = tonumber(p[8]), frameH = tonumber(p[9]), hash = "-" }
      local was = Sc.spotNow; Sc.spotNow = function() return spot, x, y end
      local ok, s = pcall(Sc.forBattle, {}, nil, nil, true); Sc.spotNow = was
      local ok2, sv = pcall(Sv.forBattle, ok and s or nil)
      if ok and s and s.spot and ok2 and sv then
        s.progress = 1
        local item = { scene = sv, rec = { tx = 0, ty = 0, x = 0, y = 0, tsx = 1, tsy = 1 } }
        local c = Sv.render(item, 0, 0, K, K, { 0, 0, W, H })
        local fd = rawget(sv, "footDepth")
        if c and sv.depthTex and fd and fd.player and fd.enemy then
          G.push("all"); G.reset(); G.setCanvas(mask); G.setShader(sh); G.setBlendMode("replace", "premultiplied")
          sh:send("dt", sv.depthTex); sh:send("ab", sv.depthAB); sh:send("at", sv.depthAt)
          sh:send("foot", { fd.player, fd.enemy }); sh:send("bias", hd.OCC_BIAS or 0.75)
          G.draw(white, 0, 0, 0, W, H); G.pop()
          local img = mask:newImageData()
          local function cov(b, ch)
            local h, t = 0, 0
            for yy = (b[2] - b[4]) * K, b[2] * K - 1, 2 do for xx = (b[1] - b[3]) * K, (b[1] + b[3]) * K - 1, 2 do
              local r, g = img:getPixel(xx, yy); t = t + 1; if (ch == 1 and r or g) > 0.5 then h = h + 1 end
            end end
            return h / t
          end
          local cp, ce = cov(BOX.player, 1), cov(BOX.enemy, 2)
          local d, open4, off4 = {}, 0, 0
          local tx, tz = s.stage.tx, s.stage.tz
          for i, ds in ipairs(Sc.DOUBLE_SPOTS) do
            local b = BOX[ds.side]
            d[i] = ("%.2f"):format(cov({ ds.foot[1], ds.foot[2], b[3], b[4] }, ds.side == "player" and 1 or 2))
            local gx, gz = Sc.Camera.ground(Sc.Camera.pose(0, 0), ds.foot[1], ds.foot[2])
            local on = gx and standsOn(s.grid, tx + gx, tz + gz, cls) or "off"
            if on == "open" then open4 = open4 + 1 elseif on == "off" then off4 = off4 + 1 end
          end
          out:write(("D %s %d %d %d %d %s %d %d\n"):format(cls, x, y, spot.dx, spot.dz, table.concat(d, " "), open4, off4))
          img:release()
          out:write(("V %s %d %d %d %d %.3f %.3f\n"):format(cls, x, y, spot.dx, spot.dz, cp, ce))
          n = n + 1; if cp > 0.1 or ce > 0.1 then bad = bad + 1 end
          if env("SHOTS") then c:newImageData():encode("png", "x.png"); local d = love.filesystem.read("x.png"); local f = io.open(env("SHOT_DIR") .. "/" .. L .. "_" .. cls .. "_" .. x .. "_" .. y .. "_field.png", "wb"); f:write(d); f:close(); love.filesystem.remove("x.png")
            log(("%s %s %d,%d player %.2f enemy %.2f"):format(L, cls, x, y, cp, ce)) end
        else out:write(("N %s %d %d %s\n"):format(cls, x, y, tostring(hd.stats.sv69Error or hd.stats.sv69Nil or "no depth"))) end
      else out:write(("N %s %d %d no scene %s\n"):format(cls, x, y, tostring(not ok and s or "")):gsub("\n(.)", " %1") .. "") end
      if n % 25 == 0 then U.wait(1) end
    end
  end
  out:close()
  log(("done %d checked, %d hidden, %.0f s"):format(n, bad, love.timer.getTime() - t0))
end
return function(game)
  local dir = os.getenv("SHOT_DIR")
  local f = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local p = {}
    for i = 1, select("#", ...) do p[#p + 1] = tostring((select(i, ...))) end
    local s = table.concat(p, " "); print("[driver]", s); f:write(s, "\n"); f:flush()
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  f:close(); love.event.quit()
end
