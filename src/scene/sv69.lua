-- Battle Scene: MODDED - a Gen 3 battle in SuperVoxel69's 3D world.
--
-- While SuperVoxel69's voxels are on (src/fieldworlds.lua), a battle takes place in its world
-- instead of ours, so the battle stands in the world the overworld just showed. Our scene is
-- still built (src/scene/init.lua): its spot, its camera and entrance, the Pokemon's sizes and
-- shadows are ours; SuperVoxel69's own renderer draws the world behind them, reached through its
-- exports (`exports.lib`, its internal modules: it has no public API for this). Its camera is set
-- to the battle's (Voxel3D.camera), its people are left out (Actors.draw / Actors.blobs swapped
-- for the call), and the picture goes where the wallpaper would (hd.world, src/hd.lua; main.lua's
-- hd.sceneRenderer sends a scene marked `sv69` here).
--
-- Every internal used is checked when first asked; any missing (another version) or failing and
-- the battle is drawn in our own world. Its limits: no depth comes back (nothing of its world
-- stands in front of a Pokemon), its world is built to be seen from the south (the Battle Camera
-- does not turn here), and the battle's own weather and terrain are not drawn in it.

local rad, sin, cos, atan = math.rad, math.sin, math.cos, math.atan

return function(deps)
  local Camera = deps.Camera         -- src/scene/camera.lua: the glide, F and the canvas
  local hd = deps.hd
  local findLib = deps.lib           -- () -> SuperVoxel69's exports.lib while its voxels are on, or nil
  local G = love.graphics

  local Sv = { enabled = false }
  Sv.K = 16                          -- SuperVoxel69's world pixels to a walking cell (a tile)
  Sv.FAR = 400                       -- its far plane, in tiles

  -- ---------------------------------------------------------------- SuperVoxel69's internals

  local libKept, parts = nil, nil
  --- SuperVoxel69's parts this needs, or nil (not on, its world not built yet, not Gen 3, another
  --- version without them).
  function Sv.parts()
    local V = findLib and findLib()
    if type(V) ~= "table" then return nil end
    if V ~= libKept then
      libKept, parts = V, false
      local ok, p = pcall(function()
        if V.generation ~= 3 or type(V.require) ~= "function" or type(V.gen3) ~= "function" then return nil end
        local P = {
          V = V, full = V.full, source = V.source,
          Voxel3D = V.require("Voxel3D"), Mat4 = V.require("Mat4"),
          Scene = V.gen3("Scene"), Actors = V.gen3("Actors"),
        }
        if not (type(P.full) == "table" and type(P.source) == "table" and type(P.source.state) == "function"
            and type(P.source.scene) == "table" and type(P.source.scene.render) == "function"
            and type(P.Voxel3D) == "table" and type(P.Voxel3D.available) == "function"
            and type(P.Mat4) == "table" and type(P.Mat4.lookAtInPlace) == "function"
            and type(P.Scene) == "table" and type(P.Scene.placeAt) == "function"
            and type(P.Actors) == "table" and type(P.Actors.draw) == "function"
            and type(P.Actors.blobs) == "function") then return nil end
        return P
      end)
      parts = ok and p or false
      hd.stats.sv69Parts = ok and (p and "ok" or "missing") or ("error: " .. tostring(p))
    end
    if not parts then return nil end
    if parts.full.ready ~= true then return nil end
    local okA, avail = pcall(parts.Voxel3D.available)
    if not (okA and avail) then return nil end
    return parts
  end

  --- Whether a battle now would be drawn in SuperVoxel69's world (MODDED chosen, its voxels on and
  --- its world ready).
  function Sv.active()
    return Sv.enabled == true and Sv.parts() ~= nil
  end

  -- ---------------------------------------------------------------- the camera

  local function frustum(out, l, r, b, t, n, f)
    out[1], out[2], out[3], out[4] = 2 * n / (r - l), 0, (r + l) / (r - l), 0
    out[5], out[6], out[7], out[8] = 0, 2 * n / (t - b), (t + b) / (t - b), 0
    out[9], out[10], out[11], out[12] = 0, 0, -(f + n) / (f - n), -2 * f * n / (f - n)
    out[13], out[14], out[15], out[16] = 0, 0, -1, 0
    return out
  end

  local UP, NORTH = { 0, 1, 0 }, { 0, 0, -1 }
  local fwd, upv = { 0, 0, 0 }, { 0, 0, 0 }
  --- SuperVoxel69's camera (Voxel3D.camera: eye, focus, view, proj, fov, the sky's rays, `cell`)
  --- for pose `pose` (tiles; yaw none) with its focus on the ground at gy world pixels, its rows
  --- leant dz (Gen 3's lean), over the battle canvas's rectangle from (u0, v0), kx, ky screen
  --- pixels a canvas pixel, w x h on screen. Filled into `out`.
  function Sv.camera(P, pose, gy, dz, u0, v0, kx, ky, w, h, out)
    out = out or { eye = {}, focus = {}, view = {}, proj = {}, skyRay = { base = {}, du = {}, dv = {} } }
    local K, F, CX, CY = Sv.K, Camera.F, Camera.CX, Camera.CY
    local pitch, dist = pose.pitch, pose.dist
    local s, c = sin(pitch), cos(pitch)
    local fo, ey = out.focus, out.eye
    fo[1], fo[2], fo[3] = pose.tx * K, gy, pose.tz * K + (dz or 0)
    ey[1], ey[2], ey[3] = fo[1], gy + dist * K * s, fo[3] + dist * K * c
    -- (straight down: up is north)
    P.Mat4.lookAtInPlace(out.view, ey, fo, pitch > rad(89) and NORTH or UP)
    local n, fa = 4, K * Sv.FAR
    local l, r = (u0 - CX) / F * n, (u0 + w / kx - CX) / F * n
    local t, b = (CY - v0) / F * n, (CY - (v0 + h / ky)) / F * n
    frustum(out.proj, l, r, b, t, n, fa)
    out.fov = 2 * atan((Camera.H / 2) / F)
    -- the sky's rays: the top-left pixel's and its steps across and down
    fwd[1], fwd[2], fwd[3] = 0, -s, -c
    upv[1], upv[2], upv[3] = 0, c, -s
    local sky = out.skyRay
    for i = 1, 3 do
      local rt = i == 1 and 1 or 0
      sky.base[i] = fwd[i] + rt * (l / n) + upv[i] * (t / n)
      sky.du[i] = rt * ((r - l) / n)
      sky.dv[i] = -upv[i] * ((t - b) / n)
    end
    -- (world pixels a screen pixel at the focus: SuperVoxel69's `cell`)
    out.cell = kx * F / (dist * K)
    return out
  end

  -- ---------------------------------------------------------------- scenes

  --- Our scene for this battle (src/scene/init.lua's: its spot, camera, sizes and shadows) drawn
  --- in SuperVoxel69's world instead: a scene reading and writing through to ours (its entrance
  --- stepped as ours), or nil (not active, or a mod's battle world: that is drawn as the mod gave).
  local wraps = setmetatable({}, { __mode = "k" })
  function Sv.forBattle(ours)
    if type(ours) ~= "table" or ours.world or not Sv.active() then return nil end
    local s = wraps[ours]
    if not s then
      s = setmetatable({ sv69 = true, ours = ours, look = false, depthTex = false },
        { __index = ours, __newindex = ours })
      wraps[ours] = s
    end
    return s
  end

  --- Whether our scene `ours` is being drawn in SuperVoxel69's world (no Battle Camera turn then).
  function Sv.drawing(ours)
    return type(ours) == "table" and wraps[ours] ~= nil and Sv.active()
  end

  -- ---------------------------------------------------------------- the draw

  local camKept
  local ctx = { cam = { x = 0, y = 0 } }
  local keep = {}
  local function noActors() return 0 end
  local function noBlobs() return nil end

  -- (in a pcall: its people swapped out, its camera set, its world drawn)
  local function drawWorld(P, w, h, vw, vh)
    local fo = camKept.focus
    ctx.cam.x, ctx.cam.y = fo[1] - vw / 2, fo[3] - vh / 2
    ctx.vw, ctx.vh, ctx.width, ctx.height = vw, vh, w, h
    local state = P.source.state(ctx)
    if not state then error("no SuperVoxel69 state", 0) end
    keep.draw, keep.blobs = P.Actors.draw, P.Actors.blobs
    P.Actors.draw, P.Actors.blobs = noActors, noBlobs
    P.Voxel3D.camera = camKept
    local t0 = love.timer.getTime()
    local out = P.source.scene.render(state, w, h, vw, vh)
    hd.stats.sv69Ms = math.floor((love.timer.getTime() - t0) * 10000 + 0.5) / 10
    return out
  end

  --- hd.sceneRenderer for a SuperVoxel69 scene (Scene.render's contract): the world for the
  --- screen rect `box` with the battle canvas's mapping. Returns the canvas and where it goes, or
  --- nil (the composite draws the wallpaper).
  function Sv.render(item, bx, by, bsx, bsy, box)
    local s = item.scene
    local P = Sv.parts()
    if not (s and P) then return nil end
    Sv.last = s
    local rec = item.rec
    local shx, shy = rec.tx + (rec.x or 0) * rec.tsx, rec.ty + (rec.y or 0) * rec.tsy
    local x, y, w, h = box[1], box[2], math.max(1, math.ceil(box[3])), math.max(1, math.ceil(box[4]))
    local u0, v0 = (x - bx) / bsx - shx, (y - by) / bsy - shy
    local o = s.ours
    local pose = Camera.glide(o.from, o.to, o.progress, rawget(s, "svPose"))
    rawset(s, "svPose", pose)
    -- (our pose's flat ground under its target: ours lifts the ground as far south again)
    local ty = pose.ty or 0
    local okP, y3, d3 = pcall(P.Scene.placeAt, pose.tx * Sv.K, (pose.tz - ty) * Sv.K)
    local gy, dz = okP and tonumber(y3) or 0, okP and tonumber(d3) or 0
    pose = Camera.pose(pose.tx, pose.tz - ty, pose.pitch, pose.dist, 0, 0, rawget(s, "svFlat"))
    rawset(s, "svFlat", pose)
    camKept = Sv.camera(P, pose, gy, dz, u0, v0, bsx, bsy, w, h, camKept)
    local vw, vh = w / camKept.cell, h / camKept.cell
    G.push("all")
    keep.cam, keep.draw, keep.blobs = P.Voxel3D.camera, nil, nil
    local ok, out = pcall(drawWorld, P, w, h, vw, vh)
    -- (everything of SuperVoxel69's put back as it was)
    P.Voxel3D.camera = keep.cam
    if keep.draw then P.Actors.draw, P.Actors.blobs = keep.draw, keep.blobs end
    keep.cam, keep.draw, keep.blobs = nil, nil, nil
    G.pop()
    if not ok then
      hd.stats.sv69Error = tostring(out)
      return nil
    end
    if not out then
      hd.stats.sv69Nil = tostring(P.Scene.lastNil or "nothing drawn")
      return nil
    end
    hd.stats.sv69Drawn = (hd.stats.sv69Drawn or 0) + 1
    return out, x, y
  end

  --- (dev) The last scene alone, its whole battle canvas w pixels wide: image data, or nil.
  function Sv.snapshot(w)
    local s = Sv.last
    if not s then return nil end
    local k = w / Camera.W
    local h = math.floor(Camera.H * k + 0.5)
    local item = { scene = s, rec = { tx = 0, ty = 0, x = 0, y = 0, tsx = 1, tsy = 1 } }
    local c = Sv.render(item, 0, 0, k, k, { 0, 0, w, h })
    return c and c:newImageData() or nil
  end

  return Sv
end
