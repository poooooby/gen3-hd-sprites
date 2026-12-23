-- The 3D fields other mods draw over the overworld, where Field HD steps aside (main.lua's
-- hd.fieldAside, asked by src/hd.lua as the field's pass begins): its flat full-resolution
-- sprites have no place in their worlds. Each is an engine render pipeline, on while the
-- engine's Pipelines.eligible says it draws (registered, its level above 0, not broken, its
-- `available` gate yes):
--
--   SuperVoxel69 (supervoxel69)   every game's overworld as a voxel world.
--   Papermon (papermon:hd)        FireRed's field in 3D at any of its levels (3D, Original and
--                                 HGSS are all cameras on its 3D world); in Crystal a preview of
--                                 two maps (the player's bedroom, Route 29), the rest left to the
--                                 game.
--
-- In Gold, Silver and Crystal the field steps aside only while one draws: src/gen2.lua's
-- World:drawPipeline wrap counts hd.worldDrawing (hd.worldScoped once it is in place). Where one
-- declines a frame the game draws its own field, and Field HD's sprites with it.
-- Battles, the 3D battle scene and the dex are unaffected.

local FieldWorlds = {}

FieldWorlds.LIST = {
  { id = "supervoxel69", says = "SuperVoxel69's voxels are on" },
  { id = "papermon:hd", says = "Papermon's 3D field is on" },
}

--- The first of them on (its LIST entry), or nil. `Pipelines` is the engine's
--- src.render.Pipelines (nil or false: none).
function FieldWorlds.on(Pipelines)
  if not Pipelines then return nil end
  for _, w in ipairs(FieldWorlds.LIST) do
    if Pipelines.get(w.id) then
      local ok, on = pcall(Pipelines.eligible, w.id)
      if ok and on == true then return w end
    end
  end
  return nil
end

--- The entry the field steps aside for now, or nil.
function FieldWorlds.aside(Pipelines, hd)
  local w = FieldWorlds.on(Pipelines)
  if w and hd.worldScoped and (hd.worldDrawing or 0) <= 0 then return nil end
  return w
end

return FieldWorlds
