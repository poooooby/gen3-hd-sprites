-- The battle scene's camera (Battle Scene: 3D), in the battle canvas's own pixels.
--
-- The world is in tiles: x east, y up, z south; a cell (cx, cy) of the map covers x in
-- [cx, cx + 1], z in [cy, cy + 1], its ground at y = 0. The camera looks north (yaw 0), pitched
-- down by `pitch` (radians below the horizon), from `dist` tiles back along its view ray from
-- the target (tx, tz) on the ground. Its picture at rest is the 240x160 battle canvas: a
-- vertical field of view of 35 degrees over the canvas's 160 rows, the target on the canvas's
-- centre. So a point of the world lands on a canvas pixel exactly as the battle's sprites do,
-- and whatever mapping puts the canvas on the screen (Battle Fit's zoom, Fill Screen) puts the
-- world there with it.
--
-- The stage pose (pitch 30 degrees, 7 tiles back, 35 degree field of view) is adapted from Emerald
-- 3DS by Zallax and contributors (CC BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds); see
-- LICENSE.

local Camera = {}

local rad = math.rad
local sin, cos, tan = math.sin, math.cos, math.tan

Camera.FOV = rad(35)
Camera.W, Camera.H = 240, 160
Camera.CX, Camera.CY = 120, 80
-- the focal length in canvas pixels
Camera.F = (Camera.H / 2) / tan(Camera.FOV / 2)
Camera.NEAR, Camera.FAR = 0.25, 120

-- the battle's pose: where the stage search aims it
Camera.STAGE_PITCH, Camera.STAGE_DIST = rad(30), 7

--- A pose: { tx, tz, pitch, dist, ty, yaw } (ty: the target's height, 0 when not given; on lifted
--- ground its tz is as far south again; yaw: radians the view turns east of
--- north, 0 when not given - the battle always looks north; the dev shots turn). out: a kept
--- table filled instead of a new one.
function Camera.pose(tx, tz, pitch, dist, ty, yaw, out)
  out = out or {}
  out.tx, out.tz, out.pitch, out.dist = tx, tz, pitch or Camera.STAGE_PITCH, dist or Camera.STAGE_DIST
  out.ty, out.yaw = ty or 0, yaw or 0
  return out
end

--- The eye, and the view's right, up and forward vectors: ex, ey, ez, rx, rz, ux, uy, uz, fx,
--- fy, fz (right has no y).
function Camera.basis(p)
  local s, c = sin(p.pitch), cos(p.pitch)
  local sy, cy = sin(p.yaw or 0), cos(p.yaw or 0)
  -- forward: north turned by yaw, pitched down; right: east turned with it
  local fx, fy, fz = -sy * c, -s, -cy * c
  local rx, rz = cy, -sy
  -- up = right x forward
  local ux, uy, uz = -rz * fy, rz * fx - rx * fz, rx * fy
  local ex, ey, ez = p.tx - p.dist * fx, (p.ty or 0) - p.dist * fy, p.tz - p.dist * fz
  return ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz
end

--- The camera's coordinates of a world point: right, up, depth (along the view).
function Camera.view(p, x, y, z)
  local ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz = Camera.basis(p)
  local dx, dy, dz = x - ex, y - ey, z - ez
  return dx * rx + dz * rz, dx * ux + dy * uy + dz * uz, dx * fx + dy * fy + dz * fz
end

--- A world point on the canvas: u, v (pixels) and its depth; nil when behind the camera.
function Camera.project(p, x, y, z)
  local xc, yc, zc = Camera.view(p, x, y, z)
  if zc <= Camera.NEAR then return nil end
  return Camera.CX + Camera.F * xc / zc, Camera.CY - Camera.F * yc / zc, zc
end

--- Where the ray through canvas pixel (u, v) meets the ground (y = h, default 0): x, z; nil when
--- it never does (at or above the horizon).
function Camera.ground(p, u, v, h)
  local ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz = Camera.basis(p)
  local a, b = (u - Camera.CX) / Camera.F, -(v - Camera.CY) / Camera.F
  -- direction: right * a + up * b + forward
  local dx, dy, dz = rx * a + ux * b + fx, uy * b + fy, rz * a + uz * b + fz
  if dy >= -1e-6 then return nil end
  local t = ((h or 0) - ey) / dy
  return ex + dx * t, ez + dz * t
end

--- The view matrix as four rows (world point -> right, up, depth, 1), for a shader (out: four
--- kept rows filled instead).
local function row4(r, a, b, c, d)
  if not r then return { a, b, c, d } end
  r[1], r[2], r[3], r[4] = a, b, c, d
  return r
end
function Camera.viewRows(p, out)
  local ex, ey, ez, rx, rz, ux, uy, uz, fx, fy, fz = Camera.basis(p)
  out = out or {}
  out[1] = row4(out[1], rx, 0, rz, -(ex * rx + ez * rz))
  out[2] = row4(out[2], ux, uy, uz, -(ex * ux + ey * uy + ez * uz))
  out[3] = row4(out[3], fx, fy, fz, -(ex * fx + ey * fy + ez * fz))
  out[4] = row4(out[4], 0, 0, 0, 1)
  return out
end

--- The shader's projection for a screen rectangle: the canvas-space rectangle starting at
--- (u0, v0) drawn kx, ky screen pixels to a canvas pixel. Returns { kx * F, kx * (CX - u0),
--- ky * F, ky * (CY - v0) } (a screen pixel times depth is linear in the view coordinates, so
--- the GPU interpolates the ground perspective-correct), and the depth's a, b (clip z = a * depth
--- + b, depth NEAR..FAR to -1..1). (outP, outD: kept tables filled instead)
function Camera.screenProjection(u0, v0, kx, ky, outP, outD)
  local F, n, f = Camera.F, Camera.NEAR, Camera.FAR
  local P, D = outP or {}, outD or {}
  P[1], P[2], P[3], P[4] = kx * F, kx * (Camera.CX - u0), ky * F, ky * (Camera.CY - v0)
  D[1], D[2] = (f + n) / (f - n), -2 * f * n / (f - n)
  return P, D
end

return Camera
