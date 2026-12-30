-- Drawing a battle world a mod gave (src/scene/init.lua Scene.setWorld): its floor, its props and
-- their shadows as meshes, made once per battle, drawn each frame at window resolution through the
-- camera (src/scene/camera.lua). The props rise with the glide (`rise`: their heights are scaled
-- by it, like a pop-up book).
--
-- The vertex shader puts a point on the screen as the camera puts it on the canvas: a screen
-- pixel times the depth is linear in the view coordinates, so it goes through LOVE's own
-- projection (which knows whether it draws to a canvas or the window) with the depth as w, and
-- the ground is interpolated perspective-correct. Emerald 3DS's grade (src/scene/light.lua): a
-- vertex's shade picks its tint between the light's shade and sun tints, and distance fades into
-- the haze colour.

local Render = {}

Render.SHADE_LOW = 0.62     -- Emerald 3DS's VOXEL_GRADE_SHADE_LOW (src/scene/light.lua)

local SHADER = [[
varying float vDepth;
varying vec3 vTint;
varying vec3 vWorld;
#ifdef VERTEX
uniform mat4 uView;
uniform vec4 uProj;
uniform vec2 uDepth;
uniform float uRise;
uniform vec3 uSunTint;
uniform vec3 uShadeTint;
uniform vec2 uGrade;
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  vec4 q = vertex_position;
  q.y *= uRise;
  vWorld = q.xyz;
  vec4 c = uView * q;
  float w = c.z;
  vDepth = w;
  // (Emerald 3DS's grade, voxel.v.pica: how sunlit the vertex is picks its tint, cool in
  // shadow, warm in sun; the shade rides in the vertex colour)
  float shade = VertexColor.r;
  float t = clamp(shade * uGrade.x + uGrade.y, 0.0, 1.0);
  vTint = shade * (uShadeTint + (uSunTint - uShadeTint) * t);
  vec4 p = transform_projection * vec4(uProj.x * c.x + uProj.y * w, -uProj.z * c.y + uProj.w * w, 0.0, w);
  p.z = uDepth.x * w + uDepth.y;
  return p;
}
#endif
#ifdef PIXEL
uniform vec3 uHaze;
uniform vec3 uFog;
// (a mod's world, Scene.worlds: the floor dissolving into the sky picture behind it from view
// depth x to y; y <= x, never)
uniform vec2 uDissolve;
// (its props' soft shadows: the picture's own colour and alpha, faded by the haze and the
// dissolve, no cut-out)
uniform float uSoft;
// (its props standing past where the floor has dissolved: their feet in a mist of the haze x
// tiles deep, as deep as the floor under them is gone between view depths y and z)
uniform vec3 uMist;
// (a battle's terrain, src/scene/battle_weather.lua: a glow on the ground round the line between
// the battlers' feet - uTerrainSeg their xz, uTerrain its colour and strength, uTerrainAt the
// ground's height, the glow's reach and its rim's middle and half width (shares of the reach),
// uTerrainRim the rim's colour and how far the glow lifts the ground toward its own)
uniform vec4 uTerrainSeg;
uniform vec4 uTerrain;
uniform vec4 uTerrainAt;
uniform vec4 uTerrainRim;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec4 t = Texel(tex, tc);
  if (uSoft > 0.5) {
    float sf = clamp((vDepth - uFog.x) / (uFog.y - uFog.x), 0.0, 1.0) * uFog.z;
    float sa = uDissolve.y > uDissolve.x ? 1.0 - smoothstep(uDissolve.x, uDissolve.y, vDepth) : 1.0;
    return vec4(t.rgb, t.a * (1.0 - sf) * sa);
  }
  if (t.a < 0.5) discard;
  vec3 lit = t.rgb * vTint;
  if (uTerrain.w > 0.0) {
    vec2 a = uTerrainSeg.xy, ab = uTerrainSeg.zw - uTerrainSeg.xy, d = vWorld.xz - a;
    float along = clamp(dot(d, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
    float r = length(d - ab * along) / uTerrainAt.y;
    float h = 1.0 - smoothstep(0.5, 1.5, abs(vWorld.y - uTerrainAt.x));
    float g = (1.0 - smoothstep(0.30, uTerrainAt.z, r)) * h * uTerrain.w;
    // (the fill: the ground in the terrain's colour at its own brightness, and lifted toward it)
    vec3 luma = vec3(0.299, 0.587, 0.114);
    float y = dot(lit, luma);
    vec3 hue = uTerrain.rgb * (1.25 * y / max(dot(uTerrain.rgb, luma), 0.05));
    lit = mix(lit, hue, 0.7 * g) + uTerrain.rgb * (uTerrainRim.w * g);
    // (the rim: a thin band in the deeper colour, the patch's outline on any ground)
    float e = (1.0 - smoothstep(0.0, uTerrainAt.w, abs(r - uTerrainAt.z))) * h * min(1.0, 1.4 * uTerrain.w);
    lit = mix(lit, uTerrainRim.rgb * (0.55 + 0.6 * y), 0.85 * e);
  }
  if (uMist.x > 0.0) {
    float gone = uMist.z > uMist.y ? smoothstep(uMist.y, uMist.z, vDepth) : 0.0;
    lit = mix(lit, uHaze, gone * (1.0 - smoothstep(0.0, uMist.x, vWorld.y)));
  }
  float f = clamp((vDepth - uFog.x) / (uFog.y - uFog.x), 0.0, 1.0) * uFog.z;
  float a = uDissolve.y > uDissolve.x ? 1.0 - smoothstep(uDissolve.x, uDissolve.y, vDepth) : 1.0;
  return vec4(mix(lit, uHaze, f), a);
}
#endif
]]

Render.FORMAT = {
  { "VertexPosition", "float", 3 },
  { "VertexTexCoord", "float", 2 },
  { "VertexColor", "byte", 4 },
}

local shader       -- nil: not made yet; false: this device cannot make it
function Render.shader(G)
  if shader == nil then
    local ok, sh = pcall(G.newShader, SHADER)
    shader = ok and sh or false
    Render.shaderError = not ok and tostring(sh) or nil
  end
  return shader or nil
end

local target, targetW, targetH
-- the world's depth, kept readable where the GPU can (the Battle Camera's occlusion: what of the
-- world stands in front of a battler draws over it, src/hd.lua); false where it cannot
local depthTarget
--- Draw the scene into a canvas of ours w x h (screen pixels) and return it, or nil.
---   scene.meshes ({ mesh, image, layer = "world" / "propShadows" / "props", cards, lean }),
---   scene.ox, scene.oz (the meshes' origin, in map cells)
---   pose (Camera.pose, in map cells), proj/depth (Camera.screenProjection), rise (0..1)
---   haze { r, g, b } (what the distance fades to), fog { start, end, max } (view depth, tiles),
---   sky { r, g, b } (behind the world; the haze when not given), light (src/scene/light.lua:
---   its sun and shade tints; nil: neither, the shade alone)
-- (the frame's tables, kept between frames: the shader copies what it is sent, and Render.after's
-- effects read them the same frame)
local drawPose, drawView, drawGrade, afterO = {}, {}, {}, { eye = {}, forward = {}, right = {}, up = {} }
-- (the terrain glow's uniforms, kept: src/scene/battle_weather.lua)
local drawTerrainSeg, drawTerrain, drawTerrainAt, drawTerrainRim = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 1.9, 0.9, 0.07 }, { 0, 0, 0, 0 }
local ONE3 = { 1, 1, 1 }
local drawDissolve = { 0, 0 }
-- (a mod's world's props: their fog, src/scene/init.lua WORLD_PROP_FOG, and no dissolve)
local drawPropFog, NO_DISSOLVE = { 0, 1, 0 }, { 0, 0 }
local drawMist, NO_MIST = { 0, 0, 0 }, { 0, 0, 0 }

--- A mod's world's props (src/scene/init.lua propMeshes): each card of mesh entry `m` (m.cards
--- { x, z, h, width }, m.lean) stood on its foot facing the camera of pose `p` across, leant back
--- m.lean away from it, its top h above the floor. Set again only when the camera has turned
--- (the vertices written in place: no garbage).
function Render.faceCards(m, Camera, p)
  local yaw = p.yaw or 0
  if m.faced == yaw then return end
  m.faced = yaw
  local _, _, _, rx, rz, _, _, _, fx, _, fz = Camera.basis(p)
  local fl = math.sqrt(fx * fx + fz * fz)
  if fl < 1e-6 then fx, fz, fl = 0, -1, 1 end
  fx, fz = fx / fl, fz / fl
  local s, c = math.sin(m.lean or 0), math.cos(m.lean or 0)
  local mesh = m.mesh
  for i, card in ipairs(m.cards) do
    local x, z, h, wd = card[1], card[2], card[3], card[4]
    local len = h / c
    local hx, hz = rx * wd / 2, rz * wd / 2
    local ux, uz = fx * s * len, fz * s * len
    local k = (i - 1) * 6
    -- top left, top right, foot right; top left, foot right, foot left
    mesh:setVertex(k + 1, x - hx + ux, h, z - hz + uz, 0, 0, 1, 1, 1, 1)
    mesh:setVertex(k + 2, x + hx + ux, h, z + hz + uz, 1, 0, 1, 1, 1, 1)
    mesh:setVertex(k + 3, x + hx, 0, z + hz, 1, 1, 1, 1, 1, 1)
    mesh:setVertex(k + 4, x - hx + ux, h, z - hz + uz, 0, 0, 1, 1, 1, 1)
    mesh:setVertex(k + 5, x + hx, 0, z + hz, 1, 1, 1, 1, 1, 1)
    mesh:setVertex(k + 6, x - hx, 0, z - hz, 0, 1, 1, 1, 1, 1)
  end
end

-- a mod's world's sky picture (scene.skyImage, src/scene/init.lua Scene.worlds) behind it: over
-- the canvas SKY_COVER times as big as covers it, turning with the camera's yaw as a sky at the
-- horizon does (side by side copies mirrored in turn, so it never shows a seam) and rising and
-- falling with its pitch, never leaving a gap at the top or bottom
Render.SKY_COVER = 1.25
-- (the rest pitch the picture is placed for: the battle's own)
local function tanOf(a) return math.tan(math.max(-1.5, math.min(1.5, a or 0))) end
function Render.skyPicture(G, scene, p, proj, w, h)
  local img = scene.skyImage
  local iw, ih = img:getDimensions()
  if iw <= 0 or ih <= 0 then return end
  local k = math.max(w / iw, h / ih) * Render.SKY_COVER
  local sw, sh = iw * k, ih * k
  local rest = scene.to and scene.to.pitch or p.pitch
  local spare = (sh - h) / 2
  local dy = proj[3] * (tanOf(rest) - tanOf(p.pitch))
  local y = -spare + math.max(-spare, math.min(spare, dy))
  local x = (w - sw) / 2 - (p.yaw or 0) * proj[1]
  -- (the copy at x, and as many either side as reach the canvas's edges)
  local n0 = -math.ceil(math.max(0, x) / sw)
  local n1 = math.ceil(math.max(0, w - (x + sw)) / sw)
  G.setShader()
  G.setDepthMode("always", false)
  G.setColor(1, 1, 1, 1)
  for i = n0, n1 do
    local left = x + i * sw
    if i % 2 == 0 then
      G.draw(img, left, y, 0, k, k)
    else
      G.draw(img, left + sw, y, 0, -k, k)
    end
  end
end

function Render.draw(G, Camera, scene, pose, proj, depth, rise, haze, fog, w, h, sky, light)
  local sh = Render.shader(G)
  if not (sh and scene.meshes) then return nil end
  w, h = math.max(1, math.ceil(w)), math.max(1, math.ceil(h))
  if not target or targetW ~= w or targetH ~= h then
    if target and target.release then pcall(target.release, target) end
    target = G.newCanvas(w, h, { dpiscale = 1 })
    target:setFilter("linear", "linear")
    targetW, targetH = w, h
    if depthTarget and depthTarget.release then pcall(depthTarget.release, depthTarget) end
    depthTarget = false
    local okF, formats = pcall(function() return G.getCanvasFormats and G.getCanvasFormats(true) end)
    if okF and type(formats) == "table" and formats.depth24 then
      local okD, d = pcall(G.newCanvas, w, h, { format = "depth24", readable = true, dpiscale = 1 })
      if okD and d then
        depthTarget = d
        if d.setFilter then d:setFilter("nearest", "nearest") end
      end
    end
  end
  -- (this draw's depth, readable, or nil: Render.depth)
  Render.depth = depthTarget or nil
  local p = Camera.pose(pose.tx - scene.ox, pose.tz - scene.oz, pose.pitch, pose.dist, pose.ty, pose.yaw, drawPose)
  G.push("all")
  if depthTarget then
    G.setCanvas({ target, depthstencil = depthTarget })
  else
    G.setCanvas({ target, depth = true })
  end
  G.origin()
  G.setScissor()
  sky = sky or haze
  G.clear(sky[1], sky[2], sky[3], 1, false, 1)
  if scene.skyImage then Render.skyPicture(G, scene, p, proj, w, h) end
  G.setDepthMode("lequal", true)
  -- (cards face the camera, the ground faces up: neither may be culled)
  if G.setMeshCullMode then G.setMeshCullMode("none") end
  G.setBlendMode("alpha", "alphamultiply")
  G.setColor(1, 1, 1, 1)
  G.setShader(sh)
  sh:send("uView", "row", Camera.viewRows(p, drawView))
  sh:send("uProj", proj)
  sh:send("uDepth", depth)
  sh:send("uRise", math.max(0.001, rise or 1))
  sh:send("uHaze", haze)
  sh:send("uFog", fog)
  local dis = scene.dissolve
  if dis then
    drawDissolve[1], drawDissolve[2] = dis[1] * p.dist, dis[2] * p.dist
  else
    drawDissolve[1], drawDissolve[2] = 0, 0
  end
  sh:send("uDissolve", drawDissolve)
  sh:send("uSoft", 0)
  sh:send("uMist", NO_MIST)
  local pf = scene.propFog
  if pf then
    drawPropFog[1], drawPropFog[2], drawPropFog[3] = pf[1] * p.dist, pf[2] * p.dist, pf[3] * (fog[3] or 1)
    drawMist[1], drawMist[2], drawMist[3] = scene.propMist or 0, drawDissolve[1], drawDissolve[2]
  end
  sh:send("uSunTint", light and light.sun or ONE3)
  sh:send("uShadeTint", light and light.shade or ONE3)
  local low = Render.SHADE_LOW
  drawGrade[1], drawGrade[2] = 1 / (1 - low), -low / (1 - low)
  sh:send("uGrade", drawGrade)
  -- (a battle's terrain glowing between the battlers' feet, cast onto the ground through the pose)
  local glow, seg = light and light.terrain and light.terrainGlow or 0, drawTerrainSeg
  if glow > 0 and light.terrainFeet then
    local fp, fe = light.terrainFeet.player, light.terrainFeet.enemy
    local gy = p.ty or 0
    local px, pz = Camera.ground(p, fp[1], fp[2], gy)
    local ex, ez = Camera.ground(p, fe[1], fe[2], gy)
    if px and ex then
      seg[1], seg[2], seg[3], seg[4] = px, pz, ex, ez
      local c = light.terrain
      drawTerrain[1], drawTerrain[2], drawTerrain[3], drawTerrain[4] = c[1], c[2], c[3], glow
      drawTerrainAt[1], drawTerrainAt[2] = gy, light.terrainRadius or 1.9
      drawTerrainAt[3], drawTerrainAt[4] = light.terrainRimAt or 0.9, light.terrainRimWidth or 0.07
      local rim = c.rim or c
      drawTerrainRim[1], drawTerrainRim[2], drawTerrainRim[3], drawTerrainRim[4] = rim[1], rim[2], rim[3], c.lift or 0.4
    else
      glow = 0
    end
  end
  if glow <= 0 then drawTerrain[4] = 0 end
  sh:send("uTerrainSeg", seg)
  sh:send("uTerrain", drawTerrain)
  sh:send("uTerrainAt", drawTerrainAt)
  sh:send("uTerrainRim", drawTerrainRim)
  local mode = "plain"
  for _, m in ipairs(scene.meshes) do
    local layer = m.layer
    -- (a mod's world's props: their own fog, never dissolving; their shadows the floor's dissolve,
    -- soft, leaving no depth)
    local mm = (layer == "props" or layer == "propShadows") and layer or "plain"
    if mm ~= mode then
      sh:send("uFog", mm == "plain" and fog or drawPropFog)
      sh:send("uDissolve", mm == "props" and NO_DISSOLVE or drawDissolve)
      sh:send("uSoft", mm == "propShadows" and 1 or 0)
      sh:send("uMist", mm == "props" and drawMist or NO_MIST)
      G.setDepthMode("lequal", mm ~= "propShadows")
      mode = mm
    end
    if layer == "props" and m.cards then Render.faceCards(m, Camera, p) end
    G.draw(m.mesh)
  end
  G.setDepthMode("lequal", true)
  if light then Render.after(G, Camera, target, p, proj, depth, haze, fog, w, h, light) end
  G.pop()
  return target
end

--- After the world, in Emerald 3DS's order (CtrVoxel_Draw, then RenderBattleWorld): the sand's dust
--- lying in the scene, the rain, sand or hail (src/scene/weather.lua), the terrain's motes; then the
--- picture's finish - the diorama's blur, the entrance's zoom blur, the bloom (src/scene/sunfx.lua),
--- the speed lines and vignette, the landing's flash (src/scene/screenfx.lua). `light` also carries
--- the frame's weather (weather, weatherAmount), `intro` (ScreenFx.intro), `diorama` (the blur's
--- strength), `introLow` (true: the vignette runs to the canvas's foot) and `introBar` (the Battle
--- Text Box's top on the canvas, or nil: the vignette and the lines end there).
local afterStamp = 0
function Render.after(G, Camera, target, p, proj, depth, haze, fog, w, h, light)
  local ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz = Camera.basis(p)
  local o = afterO
  o.light, o.Camera, o.pose, o.view, o.proj, o.depth = light, Camera, p, Camera.viewRows(p, drawView), proj, depth
  o.seconds, o.w, o.h, o.fog, o.haze = light.seconds or 0, w, h, fog, haze
  local e, f, r, u = o.eye, o.forward, o.right, o.up
  e[1], e[2], e[3], f[1], f[2], f[3] = ex, ey, ez, fx, fy, fz
  r[1], r[2], r[3], u[1], u[2], u[3] = rx, 0, rz, ux, uy, uz
  local W, S, F = Render.Weather, Render.SunFx, Render.ScreenFx
  if W and (light.weatherAmount or 0) > 0 then
    -- (the sand's dust: sheets sweeping along the ground)
    if light.weather == "sand" then pcall(W.banks, G, o, W.SAND_BANKS, W.SAND_COLOUR, light.weatherAmount) end
    pcall(W.draw, G, o, light.weather, light.weatherAmount, 0)
  end
  -- (the terrain's motes rising from its glow, src/scene/battle_weather.lua: where Render.draw
  -- laid the glow this frame)
  local BW = Render.BattleWeather
  if BW and BW.motes and light.terrain and drawTerrain[4] > 0 then
    local ok, err = pcall(BW.motes, G, o, light.terrain, drawTerrainSeg, drawTerrainAt, drawTerrain[4])
    if not ok then BW.moteError = tostring(err) end
  end
  -- the finish: the bloom taken from the world as it stands, the blurs laid over it, then the
  -- bloom added
  local intro = light.intro
  local impact = intro and intro.impact or light.impact or 0
  local bloom = S and S.bloomStrength(light, impact) or 0
  local okB, glow = false, nil
  -- (this finish's stamp: the bloom and the copy share their halving steps, ScreenFx.halfOf)
  afterStamp = afterStamp + 1
  if S then okB, glow = pcall(S.bloomPrepare, G, target, w, h, bloom, F, afterStamp) end
  if F then
    local blur = light.diorama or 0
    local speed = intro and intro.speed or 0
    if blur > 0.005 or speed >= 0.04 then
      local okC, copy = pcall(F.copy, G, target, w, h, afterStamp)
      if okC and copy then
        pcall(F.diorama, G, target, copy, w, h, blur)
        -- (about the camera's target: the canvas's middle, where the battle's sprites stand)
        pcall(F.zoomBlur, G, target, copy, w, h, proj[2], proj[4], speed)
      end
    end
  end
  if S and okB and glow then pcall(S.bloomCompose, G, target, w, h, glow, bloom) end
  if F and intro then
    -- (the text box's line, GBA row 112, on the canvas; the Battle Text Box's top when it is
    -- drawn, which spans the screen)
    local floorY, low = proj[4] + 32 * proj[3] / Camera.F, nil
    if light.introBar then floorY = light.introBar; low = floorY else low = light.introLow and h or floorY end
    pcall(F.atmosphere, G, target, w, h, intro, floorY, low)
    pcall(F.flash, G, target, w, h, intro.impact)
  end
end

return Render
