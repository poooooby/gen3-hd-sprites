-- The light in a battle world a mod gave (Scene.setWorld) by the battle's own weather: the colour
-- grade's sun and shade tints, the distance haze and the bloom's strength.
--
-- Ported from Emerald 3DS's src/voxel/ctr_voxel.c (the VoxelLight struct, BaseLightFor, LightMix,
-- SetGrade, DappleNoise) and src/voxel/voxel_world.c (VoxelWorld_Weather, _WeatherAmount), by
-- Zallax and contributors, CC BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds (see LICENSE).
-- Every number is theirs but Light.BATTLE's.
--
-- The grade (their voxel.v.pica): a vertex's shade picks how sunlit it is,
-- t = clamp((shade - 0.62) / 0.38, 0, 1), and its colour is shade * lerp(shade tint, sun tint, t):
-- cool in shadow, warm in sun. The haze starts a little beyond the player and grows towards the
-- top of the screen, relative to the eye's distance from the target, so a camera framed from
-- further away hazes the same share of the screen: at view depth d,
-- clamp((d - eye * start) / (eye * ramp), 0, 1) * haze.

local Light = {}

-- VOXEL_HAZE_START / _RAMP (x the eye-to-target distance), _MAX, _COLOUR (0xFFFAE6D2, ABGR)
Light.HAZE_START, Light.HAZE_RAMP, Light.HAZE_MAX = 1.05, 0.60, 0.14
Light.HAZE_COLOUR = { 0xD2 / 255, 0xE6 / 255, 0xFA / 255 }

-- pokeemerald's weather ids (include/constants/weather.h) a battle's weather is drawn as
local W = { SUNNY = 2, RAIN = 3, SANDSTORM = 8 }
Light.WEATHER = W
local MAX_RAIN_SPRITES = 24
local CLASS = { [W.SUNNY] = "sun", [W.RAIN] = "rain", [W.SANDSTORM] = "sand" }

--- VoxelWorld_Weather: the class of a weather id ("clear" for none and the rest).
function Light.class(weather) return CLASS[weather] or "clear" end

--- VoxelWorld_WeatherAmount over a weather state (gWeatherPtr's fields, src/scene/battle_weather.lua's):
--- how far rain or a sandstorm has come in, 0..1.
function Light.amount(S)
  local w = S and S.currWeather
  if w == W.RAIN then return (S.curRainSpriteIndex or 0) / MAX_RAIN_SPRITES end
  if w == W.SANDSTORM and S.sandstormSpritesCreated then return math.min((S.currBlendEVA or 0) / 16, 1) end
  return 0
end

local SCALARS = { "haze", "bloom", "start", "ramp" }
local COLOURS = { "sun", "shade", "rgb" }

--- LightMix: `light` turned to b by t (0..1), every field, in place.
local function mix(light, b, t)
  for _, k in ipairs(SCALARS) do light[k] = light[k] + (b[k] - light[k]) * t end
  for _, k in ipairs(COLOURS) do
    local c = light[k]
    for i = 1, 3 do c[i] = c[i] + (b[k][i] - c[i]) * t end
  end
  return light
end

-- a sandstorm: the sun a warm smudge, the shadows filled with the dust's own glow, and the distance
-- gone into ochre
local SAND = { sun = { 1.04, 0.93, 0.76 }, shade = { 0.96, 0.86, 0.72 }, rgb = { 0.86, 0.70, 0.48 }, haze = 0.72,
               start = 0.55, ramp = 0.95, bloom = 0.16 }

-- WoobleView's own (not Emerald 3DS's): a battle's sun (Sunny Day, Drought, a Max Flare) is a
-- harsh, warm glare; its hail a cold grey under the clouds, the distance whitened by the ice
-- (src/scene/battle_weather.lua)
Light.BATTLE = {
  sun = { sun = { 1.24, 1.07, 0.80 }, shade = { 1.04, 0.97, 0.86 }, rgb = { 1.00, 0.86, 0.64 }, haze = 0.26,
          start = 0.95, ramp = 0.60, bloom = 0.26 },
  hail = { sun = { 0.84, 0.90, 1.00 }, shade = { 0.80, 0.88, 1.02 }, rgb = { 0.80, 0.86, 0.94 }, haze = 0.40,
           start = 0.80, ramp = 0.80, bloom = 0.10 },
}

--- The battle's sun or hail laid over `light` by `amount` (0..1), in place.
function Light.battle(light, kind, amount)
  local b = Light.BATTLE[kind]
  if not (b and light and amount and amount > 0) then return light end
  return mix(light, b, math.min(amount, 1))
end

-- a colour set in place (t), or a new one
local function set3(t, a, b, c)
  if not t then return { a, b, c } end
  t[1], t[2], t[3] = a, b, c
  return t
end

-- (a light's own fields: the rest - the frame's, src/scene/init.lua - cleared from a kept table)
local BASE = { sun = true, shade = true, rgb = true, haze = true, bloom = true, start = true, ramp = true }

--- BaseLightFor: the light under weather `weather` (an id or nil) in weather state `state`:
--- { sun, shade, rgb (the haze's colour), haze, start, ramp, bloom }. (out: a table of the caller's,
--- kept between frames, filled instead of a new one, its colours too)
function Light.light(weather, state, out)
  local light = out or {}
  if out then
    for k in pairs(out) do if not BASE[k] then out[k] = nil end end
  end
  light.sun = set3(light.sun, 1.00, 0.99, 0.95)
  light.shade = set3(light.shade, 0.93, 0.97, 1.05)
  light.rgb = set3(light.rgb, Light.HAZE_COLOUR[1], Light.HAZE_COLOUR[2], Light.HAZE_COLOUR[3])
  light.haze, light.bloom = Light.HAZE_MAX, 0.07
  light.start, light.ramp = Light.HAZE_START, Light.HAZE_RAMP
  local class = Light.class(weather)
  if class == "sun" then
    light.sun = set3(light.sun, 1.04, 1.01, 0.93)
    light.haze, light.bloom = 0.12, 0.10
  elseif class == "rain" then
    -- overcast: the air grey with rain, the distance goes sooner, colder
    light.sun, light.shade = set3(light.sun, 0.81, 0.88, 0.98), set3(light.shade, 0.82, 0.89, 1.00)
    light.rgb = set3(light.rgb, 0.62, 0.68, 0.76)
    light.haze, light.bloom, light.start = 0.30 + 0.18 * Light.amount(state), 0.08, 0.85
  elseif class == "sand" then
    mix(light, SAND, Light.amount(state))
  end
  return light
end

--- SetGrade's fog for an eye that far from its target (tiles, along the line of sight): the
--- render's { start, end, max } in view depth (out: a kept table filled instead).
function Light.range(light, eye, out)
  local s = eye * light.start
  return set3(out, s, s + eye * light.ramp, light.haze)
end

-- ── value noise (ctr_voxel.c DappleLattice, DappleNoise) ──

local bit = require("bit")
local TWO32 = 4294967296
-- a 32-bit product, wrapped, of two numbers 0 .. 2^32 - 1
local function mul32(a, b)
  local alo, ahi = a % 65536, math.floor(a / 65536) % 65536
  return (alo * b + ((ahi * b) % 65536) * 65536) % TWO32
end
local function u32(n) return n % TWO32 end
local function xorShift(h, s) return u32(bit.bxor(bit.tobit(h), bit.rshift(bit.tobit(h), s))) end

--- DappleLattice: a lattice point's value, repeating every `period` cells.
function Light.lattice(x, y, period, seed)
  local h = u32(mul32(x % period, 374761393) + mul32(y % period, 668265263) + mul32(seed, 2246822519))
  h = mul32(xorShift(h, 13), 1274126177)
  h = xorShift(h, 16)
  return (h % 65536) / 65535
end

local function quintic(t) return t * t * t * (t * (t * 6 - 15) + 10) end
--- DappleNoise: tileable value noise at (u, v), repeating every `period` lattice cells (the sand's
--- dust banks are made of it, src/scene/weather.lua).
function Light.noise(u, v, period, seed)
  local x, y = math.floor(u), math.floor(v)
  local fx, fy = quintic(u - x), quintic(v - y)
  local L = Light.lattice
  local a, b = L(x, y, period, seed), L(x + 1, y, period, seed)
  local c, d = L(x, y + 1, period, seed), L(x + 1, y + 1, period, seed)
  local top, bottom = a + (b - a) * fx, c + (d - c) * fx
  return top + (bottom - top) * fy
end
return Light
