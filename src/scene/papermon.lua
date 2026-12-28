-- Battle Scene with Papermon: a FireRed or LeafGreen battle in Papermon's 3D field.
--
-- While Papermon's field is the one that is on (src/fieldworlds.lua), WoobleView's own world is
-- never drawn for a battle. A battle Papermon's Battle Scenes add-on takes is the add-on's
-- (src/pmbattles.lua). The rest, with Battle Scene on Overworld or Modded, take place in
-- Papermon's world when its 3D view lends battle views (its exports.battle, api 1, with tilt;
-- Papermon's docs/Battle Views.md), and on the game's wallpaper when it does not (src/gen3.lua's
-- sceneFor).
--
-- Our scene is built stage-only (Scene.forBattle's stageOnly): our stage search picks the spot
-- and the pose at rest, so the Pokemon keep the sizes and places they have in ours (3D Sizing
-- reads our camera). Papermon draws its field through our camera: the sweep from its own field
-- view (FIELD_*: over the player, its pitch and lens) down to the pose at rest, then the Battle
-- Camera within Pm.look's limits. The last pixels are moved so its ground under each side's feet
-- meets the sprites' (exports.battle.project): its ground and ours differ a little in height.
-- Its limits: no depth comes back (nothing of its world stands in front of a Pokemon), and the
-- battle's own weather and terrain are not drawn in it.

local max, ceil, rad, tan, atan = math.max, math.ceil, math.rad, math.tan, math.atan

return function(deps)
  local Camera = deps.Camera         -- src/scene/camera.lua: the canvas, the lens and the poses
  local hd = deps.hd
  local findApi = deps.api           -- () -> Papermon's exports.battle while its 3D field is on, or nil
  local FEET = deps.feet             -- Scene.FEET: each side's feet, canvas points
  local G = love.graphics

  local Pm = { enabled = false }
  -- Papermon's own field view, where the sweep starts: its pitch, its lens over the screen's
  -- height, the tiles from the screen's top to its bottom, and where the player's feet are
  Pm.FIELD_PITCH, Pm.FIELD_LENS, Pm.FIELD_TALL = rad(48.68), rad(16.18), 10
  Pm.FIELD_FEET = { 0.5, 0.73 }
  -- (canvas pixels the picture reaches past the screen's edges: room for the feet's nudge, which
  -- goes no further)
  Pm.SLACK = 8

  -- ---------------------------------------------------------------- Papermon

  --- Papermon's battle views (exports.battle, api 1, taking our camera: tilt) while its 3D field
  --- is on, or nil.
  function Pm.api()
    local api = findApi and findApi()
    if type(api) ~= "table" or api.api ~= 1 or api.tilt ~= true or type(api.draw) ~= "function"
        or type(api.project) ~= "function" then return nil end
    return api
  end

  --- Whether a battle now would be drawn in Papermon's world (Battle Scene on, its views lent).
  function Pm.active()
    return Pm.enabled == true and Pm.api() ~= nil
  end

  -- ---------------------------------------------------------------- scenes

  --- Our stage-only scene `ours` drawn in Papermon's world: a scene reading and writing through
  --- to ours, or nil (not active, or a mod's battle world: as that mod gave it).
  local wraps = setmetatable({}, { __mode = "k" })
  function Pm.forBattle(ours)
    if type(ours) ~= "table" or ours.world or type(ours.stage) ~= "table" or not Pm.active() then return nil end
    local s = wraps[ours]
    if not s then
      s = setmetatable({ papermon = true, ours = ours, depthTex = false, pmStage = ours.stage },
        { __index = ours, __newindex = ours })
      wraps[ours] = s
    end
    return s
  end

  --- Whether our scene `ours` is being drawn in Papermon's world.
  function Pm.drawing(ours)
    return type(ours) == "table" and wraps[ours] ~= nil and Pm.active()
  end

  -- The Battle Camera's reach there, narrower than ours. Its models stand up well seen low, but
  -- from high over they look laid flat, and a world built to be seen from the south turns only a
  -- little. Its views draw past the horizon and leave out what is right under the lens, so the
  -- top of the view may rise ABOVE over the horizon; a wider lens (Battle Fit zoomed out for a
  -- giant) tilts less. Zoomed out only a little.
  Pm.ABOVE = rad(3.5)
  Pm.TILT = { rad(14), rad(55) }    -- floor and top
  Pm.TURN = rad(20)                 -- how far it turns either way (ours: 45)
  Pm.LOOK = { yawMax = Pm.TURN, pitchMin = Pm.TILT[1], pitchMax = Pm.TILT[2], zoomMax = 1.3 }
  -- (twice the angle from the view's centre up to the screen's top, the last picture's)
  local lens = Camera.FOV
  --- The Battle Camera's limits in Papermon's world (Orbit.step's), or nil: no Battle Camera there
  --- (no views lent).
  function Pm.look()
    local api = Pm.api()
    if not api then return nil end
    local L = Pm.LOOK
    L.yawMax = api.turn == true and Pm.TURN or 0
    L.pitchMax = Pm.TILT[2]
    L.pitchMin = max(Pm.TILT[1], lens / 2 - Pm.ABOVE)
    return L
  end

  -- ---------------------------------------------------------------- the draw

  local function smoother(t) return t * t * t * (t * (t * 6 - 15) + 10) end

  -- where a world point (tiles) lands in Papermon's last view: canvas pixels, its picture `hc`
  -- canvas rows tall and `wc` wide, centred on the canvas's centre
  local function onCanvas(api, x, z, wc, hc)
    local fu, fv = api.project(x - 0.5, z - 0.78)
    if not fu then return nil end
    return Camera.CX + (fu - 0.5) * wc, Camera.CY + (fv - 0.5) * hc
  end

  -- the camera Papermon draws through for scene `s` at sweep step q (the picture `hc` canvas rows
  -- tall, the screen `screenH`): the view's centre (tiles), its height there (tiles), pitch, lens
  -- over the picture's rows, turn; and the Battle Camera's look while it is moved
  local view = {}
  local function cameraFor(s, q, hc, screenH)
    local o = s.ours
    local ours = 2 * atan((hc / 2) / Camera.F)
    local L = o.look
    if L and L.on and L.pose and L.pose.dist then
      local pose = L.pose
      view.tx, view.tz = pose.tx, pose.tz - (pose.ty or 0)
      view.tall, view.pitch, view.fov, view.yaw = hc * pose.dist / Camera.F, pose.pitch, ours, pose.yaw
      return view, L
    end
    -- the sweep: from Papermon's field view over the player to our pose at rest
    local to = o.to
    local fx, fz = (o.ox or 0) + Pm.FIELD_FEET[1], (o.oz or 0) + Pm.FIELD_FEET[2]
    local rx, rz = to.tx, to.tz - (to.ty or 0)
    local tall0 = Pm.FIELD_TALL * hc / screenH
    local tall1 = hc * to.dist / Camera.F
    local lens0 = 2 * atan(tan(Pm.FIELD_LENS / 2) * hc / screenH)
    view.tx, view.tz = fx + (rx - fx) * q, fz + (rz - fz) * q
    view.tall = tall0 * (tall1 / tall0) ^ q
    view.pitch = Pm.FIELD_PITCH + (to.pitch - Pm.FIELD_PITCH) * q
    view.fov = lens0 + (ours - lens0) * q
    view.yaw = to.yaw or 0
    return view, nil
  end

  -- the picture: Papermon's view for scene `s` at sweep step q, copied (its own canvas is the
  -- field's too), with where it lies on the canvas; drawn again only when the camera moves
  local pic = { canvas = nil }

  -- its ground under the sides' feet onto the sprites', in its last view (the picture `wc` x
  -- `hc`): canvas pixels to move it by, each way no more than the picture reaches past the screen
  -- (SLACK). The sprites' feet are each side's rest spot, or where the Battle Camera's look `L`
  -- puts them
  local function nudge(api, st, wc, hc, L)
    local du, dv, n, said = 0, 0, 0, {}
    for _, side in ipairs({ "player", "enemy" }) do
      local p = st.feet and st.feet[side]
      local u, w
      if p then u, w = onCanvas(api, p[1], p[2], wc, hc) end
      local f = L and L.feet and L.feet[side]
      local fu, fv = FEET[side][1], FEET[side][2]
      if f and f.u then fu, fv = f.u, f.v end
      if u and w then
        du, dv, n = du + fu - u, dv + fv - w, n + 1
        said[#said + 1] = ("%s %.1f,%.1f"):format(side, u, w)
      end
    end
    if n > 0 then du, dv = du / n, dv / n end
    hd.stats.papermonFeet = table.concat(said, "; ")
    local m = Pm.SLACK
    return math.max(-m, math.min(m, du)), math.max(-m, math.min(m, dv))
  end

  -- per scene: the nudge at rest, measured on the view at rest asked for as the battle begins
  -- (Papermon streams a place in over some frames, so the place the sweep ends on is asked for
  -- first); the sweep eases it in
  local rested = setmetatable({}, { __mode = "k" })
  local function picture(api, s, q, bx, by, bsx, bsy, shx, shy)
    local st = s.pmStage
    -- (it covers the whole screen, in canvas pixels, its views the field's shape, centred on the
    -- canvas's centre wherever the battle lays the canvas; SLACK over for the nudge)
    local sw, sh = G.getDimensions()
    local aspect = sw / math.max(1, sh)
    local screenH = sh / bsy
    local u0, u1 = -bx / bsx - shx, (sw - bx) / bsx - shx
    local v0, v1 = -by / bsy - shy, (sh - by) / bsy - shy
    local halfW = max(Camera.CX - u0, u1 - Camera.CX) + Pm.SLACK
    local halfH = max(Camera.CY - v0, v1 - Camera.CY) + Pm.SLACK
    local hc = ceil(max(Camera.H, 2 * halfH, 2 * halfW / aspect))
    local wc = hc * aspect
    lens = 2 * atan(max(0, Camera.CY - v0) / Camera.F)
    local rest = rested[s.ours]
    if not rest then
      local r = cameraFor(s, 1, hc, screenH)
      G.push("all")
      local okR, image = pcall(api.draw, r.tx - 0.5, r.tz - 0.78, r.tall, r.pitch, r.fov,
        r.yaw ~= 0 and api.turn == true and r.yaw or nil)
      G.pop()
      rest = { 0, 0 }
      if okR and image then rest[1], rest[2] = nudge(api, st, wc, hc, nil) end
      rested[s.ours] = rest
    end
    local v, L = cameraFor(s, q, hc, screenH)
    if pic.s == s and pic.q == q and pic.hc == hc and pic.canvas and pic.tx == v.tx and pic.tz == v.tz
        and pic.tall == v.tall and pic.pitch == v.pitch and pic.fov == v.fov and pic.yaw == v.yaw then
      return pic
    end
    local yaw = v.yaw ~= 0 and api.turn == true and v.yaw or nil
    G.push("all")
    local okD, image = pcall(api.draw, v.tx - 0.5, v.tz - 0.78, v.tall, v.pitch, v.fov, yaw)
    G.pop()
    if not (okD and image) then
      hd.stats.papermonError = okD and "no view" or tostring(image)
      return nil
    end
    -- (the Battle Camera moved: measured on this view; else the rest's, eased in by the sweep)
    local du, dv
    if L then du, dv = nudge(api, st, wc, hc, L) else du, dv = q * rest[1], q * rest[2] end
    hd.stats.papermonNudge = ("%.1f, %.1f"):format(du, dv)
    local iw, ih = image:getDimensions()
    local c = pic.canvas
    if not c or c:getWidth() ~= iw or c:getHeight() ~= ih then
      if c then c:release() end
      c = G.newCanvas(iw, ih)
    end
    G.push("all")
    G.setCanvas(c)
    G.origin()
    G.setShader()
    G.setScissor()
    G.setColor(1, 1, 1, 1)
    G.setBlendMode("replace", "premultiplied")
    G.draw(image)
    G.pop()
    pic.canvas, pic.s, pic.q, pic.hc, pic.wc, pic.du, pic.dv = c, s, q, hc, wc, du, dv
    pic.tx, pic.tz, pic.tall, pic.pitch, pic.fov, pic.yaw = v.tx, v.tz, v.tall, v.pitch, v.fov, v.yaw
    hd.stats.papermonDrawn = (hd.stats.papermonDrawn or 0) + 1
    return pic
  end

  -- the picture laid on `target` as the battle lays it: the canvas's mapping (bx, by, bsx, bsy;
  -- shx, shy the record's shift), the target's top-left at screen (x, y)
  local function lay(target, p, bx, by, bsx, bsy, shx, shy, x, y)
    local u0, v0 = (x - bx) / bsx - shx, (y - by) / bsy - shy
    local iw, ih = p.canvas:getDimensions()
    G.push("all")
    G.setCanvas(target)
    G.origin()
    G.setShader()
    G.setScissor()
    G.clear(0, 0, 0, 1)
    G.setColor(1, 1, 1, 1)
    G.setBlendMode("alpha")
    G.draw(p.canvas, (Camera.CX + p.du - u0) * bsx, (Camera.CY + p.dv - v0) * bsy, 0,
      p.wc / iw * bsx, p.hc / ih * bsy, iw / 2, ih / 2)
    G.pop()
  end

  -- (dev: the last mapping, for Pm.screenOf / Pm.screenView)
  local lastMap = {}
  local out
  --- hd.sceneRenderer for a Papermon scene (Scene.render's contract): the world for the screen
  --- rect `box` with the battle canvas's mapping. Returns the canvas and where it goes, or nil
  --- (the composite draws the wallpaper).
  function Pm.render(item, bx, by, bsx, bsy, box)
    local s = item.scene
    local api = Pm.api()
    if not (s and api and s.pmStage) then return nil end
    Pm.last = s
    local rec = item.rec
    local shx, shy = rec.tx + (rec.x or 0) * rec.tsx, rec.ty + (rec.y or 0) * rec.tsy
    local x, y, w, h = box[1], box[2], max(1, ceil(box[3])), max(1, ceil(box[4]))
    local q = smoother(math.max(0, math.min(1, s.ours.progress or 1)))
    local p = picture(api, s, q, bx, by, bsx, bsy, shx, shy)
    if not p then return nil end
    if not out or out:getWidth() ~= w or out:getHeight() ~= h then
      if out then out:release() end
      out = G.newCanvas(w, h)
    end
    lay(out, p, bx, by, bsx, bsy, shx, shy, x, y)
    lastMap.bx, lastMap.by, lastMap.bsx, lastMap.bsy, lastMap.shx, lastMap.shy = bx, by, bsx, bsy, shx, shy
    return out, x, y
  end

  --- (dev) Where Papermon's last view puts world point (x, z) (tiles) on the screen, through its
  --- project and the battle's mapping: screen pixels, or nil.
  function Pm.screenOf(x, z)
    local api, m = Pm.api(), lastMap
    if not (api and pic.canvas and m.bsx) then return nil end
    local u, v = onCanvas(api, x, z, pic.wc, pic.hc)
    if not u then return nil end
    return m.bx + (u + pic.du + m.shx) * m.bsx, m.by + (v + pic.dv + m.shy) * m.bsy
  end

  --- (dev) Where the battle puts canvas point (u, v) on the screen, through the last mapping.
  function Pm.screenOfCanvas(u, v)
    local m = lastMap
    if not m.bsx then return nil end
    return m.bx + (u + m.shx) * m.bsx, m.by + (v + m.shy) * m.bsy
  end

  --- (dev) Papermon's last view on a w x h screen as the battle lays it: a new canvas, or nil.
  function Pm.screenView(w, h)
    local m = lastMap
    if not (pic.canvas and m.bsx) then return nil end
    local c = G.newCanvas(w, h)
    lay(c, pic, m.bx, m.by, m.bsx, m.bsy, m.shx, m.shy, 0, 0)
    return c
  end

  --- (dev) The last scene alone, its whole battle canvas w pixels wide: image data, or nil.
  function Pm.snapshot(w)
    local s = Pm.last
    if not s then return nil end
    local k = w / Camera.W
    local h = math.floor(Camera.H * k + 0.5)
    local item = { scene = s, rec = { tx = 0, ty = 0, x = 0, y = 0, tsx = 1, tsy = 1 } }
    pic.s = nil
    local c = Pm.render(item, 0, 0, k, k, { 0, 0, w, h })
    return c and c:newImageData() or nil
  end

  return Pm
end
