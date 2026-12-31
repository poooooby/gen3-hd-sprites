-- HeartGold's 3D battles, in the game: for each place the field, the battle at rest, four frames of a
-- move and the field again, as pictures in SHOT_DIR, with frame times in driver.log. Set
--   HG_AT     map,x,z[,how] places joined by ; (0,0: the map's middle, how w: its first door,
--             surf: on the water, t68: against trainer 68)
--   HG_FILM=n   a picture each n frames of the send-out and of what a move does   HG_FAINT=1 the foe at 1 HP
--   HG_FLASH=1   a dark cave lit with Flash
--   HG_BALL=n   a Ball thrown in place of a move (1 the Master Ball)
--   HG_MON, HG_SIZE   the player's species, 3D Sizing's choice
--   HG_MOVE, HG_FOE   the move used and the foe's species     HG_OFF=1   Battle Scene CLASSIC
--   HG_HI=1   High Res Models    HG_DUAL=1   both screens     HG_OPEN    pictures of the opening
--   HG_NOFILL=1   Fill Screen off    HG_W, HG_H   the window
-- POKEPORT_GAME=heartgold POKEPORT_DRIVER=<this file> lovec . --game=heartgold
return function(game)
  -- (a driver takes the place of the game's own update: its mods' core.update is called here)
  local RT, none = require("src.mods.Runtime"), function() end
  local function frame() RT.call("core.update", none, game, 1 / 60) coroutine.yield() end
  local dir=os.getenv("SHOT_DIR"); local f=io.open(dir.."/driver.log","w")
  local function log(...) local t={...}; for i=1,select("#",...) do t[i]=tostring(t[i]) end f:write(table.concat(t," "),"\n"); f:flush() end
  local env=os.getenv
  local ok,err=xpcall(function()
    love.window.setMode(tonumber(env("HG_W") or 1280),tonumber(env("HG_H") or 720),{resizable=true,vsync=0}); frame(); love.audio.setVolume(0)
    local g,L=love.graphics,game.mods
    local ex=L.exports["gen3-hd-sprites"]
    log("mod",ex~=nil)
    local n=0
    local function shot(name) n=n+1; local got; local want=n
      g.captureScreenshot(function(d) local h=io.open(("%s/%02d_%s.png"):format(dir,want,name),"wb"); h:write(d:encode("png"):getString()); h:close(); got=true end)
      for _=1,5 do frame(); if got then break end end end
    local id="gen3-hd-sprites"
    L.modOptions=L.modOptions or {}; L.modOptions[id]=L.modOptions[id] or {}; L.modOptions[id].fill_screen=env("HG_NOFILL")==nil; L.modOptions[id].battle_scene=env("HG_OFF") and "classic" or "overworld"
    L.modOptions[id].scene_sizes=env("HG_SIZE") or "medium"; L.events:emit("mod.options_changed",{mod=id,key="battle_scene",value="overworld"})
    game.options.highResModels=env("HG_HI")~=nil; game.options.dualScreen=env("HG_DUAL")~=nil; game:applyOptions(game.options)
    local Profile=require("src.core.game4.Profile"); local Roster=require("src.core.game4.battle.Roster")
    game.title=nil
    for at in (env("HG_AT") or "38,363,420"):gmatch("[^;]+") do
    local m,x,z,how=at:match("(%d+),(%d+),(%d+)%D?(.*)")
    if x=="0" and how=="w" then local s=game.world:warps(tonumber(m))[1]; x,z=s.x,s.z elseif x=="0" then -- the open tile nearest the map's middle
      local W,M=game.world,tonumber(m); local x0,z0,x1,z1=W:bounds(M); local bd
      for zz=z0,z1-1 do for xx=x0,x1-1 do if W:canStand(M,xx,zz,nil,how=="surf" and {travel="surf"} or nil,true) then
        local d=(xx-(x0+x1)/2)^2+(zz-(z0+z1)/2)^2; if not bd or d<bd then bd,x,z=d,xx,zz end end end end
    end
    local p=Profile.new(0,"Ethan"); Profile.prepare(p)
    p.map,p.x,p.z,p.dir,p.starter=tonumber(m),tonumber(x),tonumber(z),"up",155
    if env("HG_FLASH") then p.flags=p.flags or {}; p.flags["2419"]=true end
    if how=="surf" then p.travel="surf" end
    p.party={{species=tonumber(env("HG_MON") or 157),level=60,moves={tonumber(env("HG_MOVE") or 33),52},pid=0,ot="Ethan",otId=p.trainerId},{species=130,level=60,moves={57},pid=0,ot="Ethan",otId=p.trainerId}}
    Roster.prepare(game.cart,p); game.player=p; game:place(); game.fade,game.areaTimer=nil,0
    if game.events then game.events.thread=nil end
    local worst,at0=0
    for i=1,90 do local t=love.timer.getTime(); frame(); local d=(love.timer.getTime()-t)*1000; if i>10 and d>worst then worst=d end end
    log(at,"field worst ms",worst); shot("field_"..m)
    if how:match("^t%d") then game:challenge("trainer",tonumber(how:sub(2)),function() end)
    else game:startBattle(tonumber(env("HG_FOE") or 19),30) end
    local b=game.battle; if not b then log("no battle") else
    local film,filmed=tonumber(env("HG_FILM") or 0),0
    local slow={}; local k,seen=0,false; local nextShot=0
    for i=1,5000 do local t=love.timer.getTime(); frame(); local d=(love.timer.getTime()-t)*1000
      if d>14 then slow[#slow+1]=("%d:%.0f"):format(i,d) end
      if not b.transition and not seen then seen=i; nextShot=i end
      if seen and i>=nextShot and k<(tonumber(env("HG_OPEN") or 3)) then k=k+1; shot("open"); nextShot=i+45 end
      if b.phase=="choose" and not b.resume and not b.anim and not b.transition then break end
      if film>0 and i%film==0 and b.anim and b.anim.kind=="send" and filmed<14 then filmed=filmed+1; shot("send") end
      if i%20==0 and not b.anim then game:keypressed("z"); game:keyreleased("z") end end
    local hd=ex._core and ex._core(); if hd and hd.ds then log("spot",hd.ds.stats.spot,"drawn",hd.ds.stats.drawn,"err",hd.ds.stats.error) end
    log("opened; slow frames",table.concat(slow," "))
    for _=1,40 do frame() end
    if not game.dualScreen then b.menu="command"; for _=1,3 do frame() end; shot("menu"); b.menu="field" end; for _=1,3 do frame() end; shot("rest")
    local t=love.timer.getTime(); for _=1,60 do frame() end log("rest frame ms",(love.timer.getTime()-t)/60*1000)
    if env("HG_FAINT") then b.foe.hp=1 end
    filmed=0; local s=0
    -- (a Ball thrown: 1 the Master Ball, 4 a Poke Ball)
    local ball=tonumber(env("HG_BALL") or 0)
    if ball>0 then require("src.core.game4.Inventory").add(p,ball,5); log("thrown",b:_throw(ball,"BALL")) else b:_act(b.ally.moves[1]) end
    local worst=0
    for i=1,2500 do local t=love.timer.getTime(); frame(); local d=(love.timer.getTime()-t)*1000; if d>worst then worst=d end; local a=b.anim
      if a and a.kind=="move" and s<4 and a.frame>=4+s*(tonumber(env("HG_STEP") or 9)) then s=s+1; shot("move") end
      if game.battle~=b then break end
      if film>0 and i%film==0 and a and filmed<24 and (a.kind=="move" and next(a.bars or {}) or a.kind=="capture") then filmed=filmed+1; shot("film") end
      if (s==4 or ball>0 and i>60) and b.phase=="choose" and not a then break end
      if i%20==0 and not a then game:keypressed("z"); game:keyreleased("z") end end
    log("move shots",s,"worst ms",worst); if game.battle==b then shot("after") end end
    game.battle=nil
    for _=1,20 do frame() end; shot("field_back")
    end
    log("done")
  end,debug.traceback)
  if not ok then log("ERROR",err) end
  f:close(); love.event.quit(0)
end
