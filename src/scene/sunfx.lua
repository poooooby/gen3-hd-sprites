-- The bloom over a battle world a mod gave: the brightest parts glowing softly into their
-- surroundings, and a burst of it as the camera lands; and the weather's particles' random numbers.
-- Drawn into the world's own canvas after the world, so the battle's Pokemon stay over it.
--
-- Ported from Emerald 3DS's src/voxel/ctr_voxel.c (MoteRandom, the battle intro's impact) and
-- src/3ds_video.c (VoxelBloomPrepare, VoxelBloomCompose), by Zallax and contributors, CC BY-NC-SA
-- 4.0, https://github.com/ZallaxDev/emerald-3ds (see LICENSE). Every number is theirs. Changes: in
-- LOVE; the bloom's quarter-size picture made by halving the canvas until it is near their 400 wide,
-- then the quarter with the threshold, so a large window averages as their screen does.

local SunFx = {}

SunFx.GAME_W, SunFx.GAME_H = 400, 240       -- CTR_GAME_WIDTH x HEIGHT

SunFx.BLOOM_THRESHOLD = 0.85
SunFx.LANDING_BLOOM = 0.7     -- the landing's burst, at its height

local floor, exp = math.floor, math.exp

--- The battle intro's landing (CtrVoxel_BattleIntro's impact) at glide progress u, the share
--- `travel` of it the flight.
function SunFx.impact(u, travel)
  local q = (u - travel) / (1 - travel)
  q = q < 0 and 0 or q > 1 and 1 or q
  return (q > 0 and q < 1) and exp(-5 * q) * (1 - q) or 0
end

local MOTE_MOD = 4294967296
local bit = require("bit")
local function mul32(a, b)
  local alo, ahi = a % 65536, floor(a / 65536) % 65536
  return (alo * b + ((ahi * b) % 65536) * 65536) % MOTE_MOD
end
local function u32(n) return n % MOTE_MOD end
--- MoteRandom: a fixed pseudo-random number in 0..1 for mote i.
function SunFx.moteRandom(i, salt)
  local h = u32(bit.bxor(bit.tobit(mul32(i, 2654435761)), bit.tobit(mul32(salt, 2246822519))))
  h = mul32(u32(bit.bxor(bit.tobit(h), bit.rshift(bit.tobit(h), 15))), 2246822519)
  h = u32(bit.bxor(bit.tobit(h), bit.rshift(bit.tobit(h), 13)))
  return (h % 65536) / 65535
end

local THRESHOLD = [[
uniform float uThreshold;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec3 c = Texel(tex, tc).rgb;
  return vec4(clamp((c - uThreshold) * 4.0, 0.0, 1.0), 1.0);
}
]]

local shaders = {}
local function shader(G, key, src)
  if shaders[key] == nil then
    local ok, sh = pcall(G.newShader, src)
    shaders[key] = ok and sh or false
  end
  return shaders[key] or nil
end

-- the bloom (VoxelBloomPrepare / Compose): the picture at a quarter of their screen, keeping only
-- what is brighter than the threshold, stretched back over it and added
local chain = {}
local function canvasOf(G, k, w, h)
  local c = chain[k]
  if not c or c:getWidth() ~= w or c:getHeight() ~= h then
    if c and c.release then pcall(c.release, c) end
    c = G.newCanvas(w, h, { dpiscale = 1 })
    c:setFilter("linear", "linear")
    chain[k] = c
  end
  return c
end
--- VoxelBloomPrepare: what of the picture in `target` is brighter than the threshold, at a
--- quarter of their screen (a canvas of ours), or nil when there is no bloom to add. With `F`
--- (src/scene/screenfx.lua) and a `stamp`, its halving steps are F.halfOf's, shared with the
--- diorama's copy.
function SunFx.bloomPrepare(G, target, w, h, strength, F, stamp)
  local th = shader(G, "threshold", THRESHOLD)
  if not th or strength <= 0.005 then return nil end
  G.setDepthMode("always", false)
  G.setShader()
  G.setBlendMode("replace", "premultiplied")
  G.setColor(1, 1, 1, 1)
  -- halved until the picture is no wider than their screen's 400 (each step a 2x2 average)
  local cur, cw, ch, k = target, w, h, 0
  while cw > SunFx.GAME_W do
    local nw, nh = math.max(1, floor(cw / 2)), math.max(1, floor(ch / 2))
    k = k + 1
    local c
    if F and F.halfOf and stamp ~= nil then
      c = F.halfOf(G, target, w, h, k, stamp)
    else
      c = canvasOf(G, k, nw, nh)
      G.setCanvas(c)
      G.draw(cur, 0, 0, 0, nw / cw, nh / ch)
    end
    cur, cw, ch = c, nw, nh
  end
  -- the quarter of their screen, the threshold kept
  local bw = floor(SunFx.GAME_W / 4)
  local bh = math.max(1, floor(bw * h / w + 0.5))
  local small = canvasOf(G, "bloom", bw, bh)
  G.setCanvas(small)
  G.setShader(th)
  th:send("uThreshold", SunFx.BLOOM_THRESHOLD)
  G.draw(cur, 0, 0, 0, bw / cw, bh / ch)
  G.setShader()
  return small
end

--- VoxelBloomCompose: the prepared glow stretched back over the picture in `target`, added.
function SunFx.bloomCompose(G, target, w, h, small, strength)
  if not small or strength <= 0.005 then return end
  local bw, bh = small:getWidth(), small:getHeight()
  G.setDepthMode("always", false)
  G.setShader()
  G.setCanvas(target)
  G.setBlendMode("add", "alphamultiply")
  G.setColor(1, 1, 1, strength)
  G.draw(small, 0, 0, 0, w / bw, h / bh)
  G.setColor(1, 1, 1, 1)
end

--- This frame's bloom: the light's own, and the landing's burst dying away with its flash
--- (`impact`, 0..1).
function SunFx.bloomStrength(light, impact)
  local b = (light and light.bloom or 0) + SunFx.LANDING_BLOOM * (impact or 0)
  return b > 1 and 1 or b
end

return SunFx
