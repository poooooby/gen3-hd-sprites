-- Objects drawn as one block of upper-layer subtiles, wherever it lands (Battle Scene: Overworld).
--
-- The grey rock in the sea is four 8x8 tiles of the General tileset (141, 142 over 157, 158,
-- palette 1) drawn on the upper layer over the water. The cartridge has a dozen metatiles that
-- carry it - centred on four cells, half in one cell and half in the next, beside a sandbank, by
-- a shore - but the rock is always the same four tiles in the same square. So it is found by its
-- tiles, not by its metatiles: every place in every layout where the square is drawn, at whatever
-- 8-pixel offset, is one rock. The scene stands a model there (one per offset and per variant of
-- what is drawn of it), on the cells' own ground.
--
-- Ported from Emerald 3DS's scripts/voxel_props.py and the `props` specs of
-- voxel_building_specs.py / gen_voxel_buildings.prop_specs (by Zallax and contributors, CC
-- BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds; see LICENSE). The relief solver has its
-- own copy of the finder (src/scene/relief_solve.lua), which leaves these cells to the models.

local Props = {}
local floor = math.floor

-- name -> the tilesets the tiles are in (short names), the subtile grid row by row (tile ids,
-- false where nothing of the object is drawn) and the palette. A grid entry may be optional, and
-- drawn in a palette of its own: { tile, true, palette } - drawn in some copies, left out in
-- others (the sea stack's corner over a shallow).
Props.OBJECTS = {
  sea_rock = { tileset = "general", palette = 1, grid = { { 141, 142 }, { 157, 158 } } },
  -- on the land: its cell is ground at the level round it
  sand_boulder = { land = true, tileset = "general", palette = 3, grid = { { 88, 89 }, { 104, 105 } } },
  sea_stack = { tileset = "general", palette = 3,
    grid = { { false, 65, 68, { 69, true, 0 } }, { 80, 81, 84, 85 }, { 128, 129, 132, 133 }, { 144, 145, 148, 149 } } },
  -- the same boulder and stack in Fallarbor's beige (Routes 114 and 115): the General's tiles
  -- drawn in the secondary tileset's palette 11
  sand_boulder_fallarbor = { land = true, tileset = "general", secondary = "fallarbor", palette = 11,
    grid = { { 88, 89 }, { 104, 105 } } },
  sea_stack_fallarbor = { tileset = "general", secondary = "fallarbor", palette = 11,
    grid = { { false, 65, 68, { 69, true, 11 } }, { 80, 81, 84, 85 }, { 128, 129, 132, 133 }, { 144, 145, 148, 149 } } },
  -- Fallarbor's own olive rocks, a cell each (Route 113's ash, Fallarbor's dirt, Route 114): the
  -- round rock, and the three pebbles - one behind, two before it
  fallarbor_rock = { land = true, tileset = "general", secondary = "fallarbor", palette = 11, grid = { { 518, 519 }, { 534, 535 } } },
  fallarbor_pebbles = { land = true, tileset = "general", secondary = "fallarbor", palette = 11,
    grid = { { 520, 521 }, { 536, 537 } } },
  -- The caves' loose rocks, a cell each, every one a tile in each of the cave's palettes (brown 6,
  -- grey 7, orange 9, dark 10). Unlike the rocks outside, the cave draws the floor round the rock in
  -- the same tile (`cut_floor`: what of it the lower layer draws alike, reached from the tile's
  -- edge, is the floor, not the rock)
  cave_rocks_brown = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 6,
    grid = { { 640, 641 }, { 656, 657 } } },
  cave_rocks_grey = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 7,
    grid = { { 640, 641 }, { 656, 657 } } },
  cave_rocks_orange = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 9,
    grid = { { 640, 641 }, { 656, 657 } } },
  cave_rocks_dark = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 10,
    grid = { { 640, 641 }, { 656, 657 } } },
  cave_pebbles_brown = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 6,
    grid = { { 519, 520 }, { 535, 536 } } },
  -- (two stones drawn one against the other, a cell each: the one behind - drawn over the cell north
  -- - and the one before it)
  cave_stone_back_brown = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 6,
    grid = { { 794, 795 }, { 810, 811 } } },
  cave_stone_front_brown = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 6,
    grid = { { 826, 827 }, { 842, 843 } } },
  cave_stone_back_dark = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 10,
    grid = { { 794, 795 }, { 810, 811 } } },
  cave_stone_front_dark = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 10,
    grid = { { 826, 827 }, { 842, 843 } } },
  -- (the pale boulder, its last quarter in the dark palette; Shoal Cave's mossy mound)
  cave_boulder_grey = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 7,
    grid = { { 513, 514 }, { 529, { 530, false, 10 } } } },
  cave_moss_mound = { land = true, cut_floor = true, tileset = "general", secondary = "cave", palette = 8,
    grid = { { 734, 735 }, { 750, 751 } } },
  -- the Battle Frontier's flags along its walls: the cloth three tiles across and two down (the
  -- tiles the game animates, 218-223 of the secondary tileset), the pole two tiles under its west
  -- end, each side's tileset its own copy of them
  frontier_flag_east = { land = true, tileset = "general", secondary = "battlefrontieroutsideeast", palette = 11,
    grid = { { 730, 731, 732 }, { 733, 734, 735 }, { 746, false, false }, { 762, false, false } } },
  frontier_flag_west = { land = true, tileset = "general", secondary = "battlefrontieroutsidewest", palette = 11,
    grid = { { 730, 731, 732 }, { 733, 734, 735 }, { 746, false, false }, { 762, false, false } } },
  -- Slateport market's goods, each a cell of the secondary tileset's upper layer over whatever
  -- paving it stands on
  basket_green = { land = true, tileset = "general", secondary = "slateport", palette = 7, grid = { { 518, 519 }, { 534, 535 } } },
  basket_orange = { land = true, tileset = "general", secondary = "slateport", palette = 7, grid = { { 516, 517 }, { 532, 533 } } },
  basket_red = { land = true, tileset = "general", secondary = "slateport", palette = 7, grid = { { 514, 515 }, { 530, 531 } } },
  urn = { land = true, tileset = "general", secondary = "slateport", palette = 7, grid = { { 614, 615 }, { 630, 631 } } },
  fruit = { land = true, tileset = "general", secondary = "slateport", palette = 7, grid = { { 736, 737 }, { 738, 739 } } },
  -- FireRed's and LeafGreen's (src/scene/family.lua names their General "fr:general"; WoobleView's
  -- own reading): the two rocks in Kanto's and the Sevii Islands' seas, each four tiles of the
  -- General in a square at the corner four metatiles share (as Emerald's), on a darker patch of
  -- water - the grey one (Cinnabar's, 0x110-0x119) and the pale one (0x1CB-0x1D4)
  fr_sea_rock = { tileset = "fr:general", palette = 4, grid = { { 420, 421 }, { 422, 423 } } },
  fr_sea_rock_pale = { tileset = "fr:general", palette = 2, grid = { { 173, 174 }, { 189, 190 } } },
  -- the round boulder on land (Routes 11 and 23, Kindle Road, ...): four upper-layer tiles of the
  -- General over whatever ground its cell draws (metatiles 09F / 0A7 / 0AF / 0B7)
  fr_boulder = { land = true, tileset = "fr:general", palette = 1, grid = { { 120, 121 }, { 136, 137 } } },
  -- (the same boulder in Mt Ember's palette, 12: its outside's and summit's, on the grass and sand)
  fr_boulder_ember = { land = true, tileset = "fr:general", palette = 12, grid = { { 120, 121 }, { 136, 137 } } },
  -- the caves' rubble, a cell's cluster of stones (Mt Moon's, every cave tileset's metatiles 283 /
  -- 2B6, on the floor or the sand): tiles 798 / 799 over 814 / 815, palette 8
  fr_rubble = { land = true, tileset = "fr:general", palette = 8, grid = { { 798, 799 }, { 814, 815 } } },
  -- a white picket fence (Pallet Town, Celadon, ...): every post is one 8-pixel column of the
  -- General's upper layer, tile 14 over 30, whatever town tileset's metatiles carry it
  fr_picket = { land = true, tileset = "fr:general", palette = 2, grid = { { 14 }, { 30 } } },
  -- (the same fence seen down its length, as the log fence's (Route 5's by the underground path):
  -- tile 47, a post 4 px across - its cap rows 1-6 - over the body of the one behind; and its ends,
  -- a post seen from the front with the run behind it (15 over 30) or going on south of it (14 over
  -- 31, the next post's cap under its foot))
  fr_picket_side = { land = true, tileset = "fr:general", palette = 2, grid = { { 47 } } },
  fr_picket_end_n = { land = true, tileset = "fr:general", palette = 2, grid = { { 15 }, { 30 } } },
  fr_picket_end_s = { land = true, tileset = "fr:general", palette = 2, grid = { { 14 }, { 31 } } },
  -- a log fence's post (Four Island, ...): tile 46 over 62 of the General, palette 1; and the same
  -- fence seen down its length (a column of posts 8 rows apart, each mostly behind the next):
  -- tile 63, a post's top and the body of the one behind it
  fr_log = { land = true, tileset = "fr:general", palette = 1, grid = { { 46 }, { 62 } } },
  fr_log_side = { land = true, tileset = "fr:general", palette = 1, grid = { { 63 } } },
  -- a house's mailbox: tiles 336 / 337 over 352 / 353 over 368 / 369 of the General
  fr_mailbox = { land = true, tileset = "fr:general", palette = 2, grid = { { 336, 337 }, { 352, 353 }, { 368, 369 } } },
  -- a round shrub a cell across (Cerulean's, the towns' hedgerows): tiles 12 / 13 over 28 / 29 of the
  -- General, palette 0, on the grass (metatile 005: blocked, it stood up as a card, a run of them
  -- one tall card of shrubs)
  fr_bush = { land = true, tileset = "fr:general", palette = 0, grid = { { 12, 13 }, { 28, 29 } } },
  -- Route 23's round stones (the court before Victory Road, by the gates): tiles 680 / 681 over
  -- 696 / 697 of its own tileset (rom_082d4b84), palette 11, over the paving or the grass
  fr_route23_stone = { land = true, tileset = "fr:general", secondary = "fr:rom082d4b84", palette = 11,
    grid = { { 680, 681 }, { 696, 697 } } },
  -- the Safari Zone's wooden stakes: the General's tiles 340 over 356, palette 1, drawn only in the
  -- lower layer of the Safari's cells (308-30A, under a tree's crest): read off it (`lower`), each
  -- 8-pixel column a stake on the grass
  fr_stake = { land = true, lower = true, tileset = "fr:general", secondary = "fr:rom082d4b54", palette = 1,
    grid = { { 340 }, { 356 } } },
}

-- The props the scene models, in the specs' order. `shape`: a Mound (the default;
-- src/scene/models/solids.lua) `rise` times as tall as deep, its lattice `step`, `ring` the
-- colours round its foot on the water (laid flat, never lifted); "lathe" (ProjLathe, its centre
-- moved by the variant's half-cell offset), "dome" (ProjDome, likewise) or "flag" (a card standing
-- at the pole's foot over the whole grid, its cloth `live_tiles` following the game's animation).
-- `clip_art`: every triangle cut to the drawing's box.
Props.SPECS = {
  -- the grey rock in the sea: a low dome, as deep as it is drawn tall below its crest; the water
  -- round it stays the map's own; its foam on the water
  { name = "sea_rock", props = "sea_rock", ground = { 0x170 }, rise = 1.0, step = 2, ring = { { 222, 230, 238 } } },
  -- (FireRed's: the same low dome on the General's plain water, 0x12B; its foam the pale outline)
  { name = "fr_sea_rock", props = "fr_sea_rock", ground = { 0x12B }, rise = 1.0, step = 2, ring = { { 230, 246, 255 } } },
  { name = "fr_sea_rock_pale", props = "fr_sea_rock_pale", ground = { 0x12B }, rise = 1.0, step = 2,
    ring = { { 246, 246, 255 } } },
  -- (FireRed's boulder on land: the same low dome as Emerald's, on its cell's own ground)
  { name = "fr_boulder", props = "fr_boulder", ground = { 0x001 }, rise = 1.0, step = 2 },
  { name = "fr_boulder_ember", props = "fr_boulder_ember", ground = { 0x001 }, rise = 1.0, step = 2 },
  -- (the caves' rubble: a low heap of stones)
  { name = "fr_rubble", props = "fr_rubble", ground = { 0x281 }, rise = 0.6, step = 2 },
  -- (a picket: a post 6 px across, its cap drawn from row 2, its foot at row 12 - a short round post)
  { name = "fr_picket", props = "fr_picket", clip_art = true, ground = { 0x001 }, shape = "lathe",
    lathe = { cx = 4, cz = 10.2, squash = 0.6, seg = 8, profile = { { 0, 3 }, { 6.4, 3 } } } },
  -- (seen down the fence: the same post turned a quarter, 4 px across and 6 deep - its cap's back
  -- drawn at row 1 - each post standing where its cap is drawn; its ends the front's post)
  { name = "fr_picket_side", props = "fr_picket_side", clip_art = true, ground = { 0x001 }, shape = "lathe", extend = 6,
    lathe = { cx = 4, cz = 10.4, squash = 1.5, seg = 8, profile = { { 0, 2 }, { 6.4, 2 } } } },
  { name = "fr_picket_end_n", props = "fr_picket_end_n", clip_art = true, ground = { 0x001 }, shape = "lathe",
    lathe = { cx = 4, cz = 10.2, squash = 0.6, seg = 8, profile = { { 0, 3 }, { 6.4, 3 } } } },
  { name = "fr_picket_end_s", props = "fr_picket_end_s", clip_art = true, ground = { 0x001 }, shape = "lathe",
    lathe = { cx = 4, cz = 10.2, squash = 0.6, seg = 8, profile = { { 0, 3 }, { 6.4, 3 } } } },
  -- (a log post: 6 px across, its cut top drawn rows 2-6, its front's foot at row 12, its grey
  -- shadow under it the ground's; seen down the fence, its top rows 3-6 and the body of the post
  -- behind it over it, each post standing where its top is drawn)
  { name = "fr_log", props = "fr_log", clip_art = true, ground = { 0x001 }, shape = "lathe", ring = { { 123, 123, 131 } },
    lathe = { cx = 3.5, cz = 10.6, squash = 0.8, seg = 8, profile = { { 0, 3.2 }, { 6.1, 3.2 } } } },
  { name = "fr_log_side", props = "fr_log_side", clip_art = true, ground = { 0x001 }, shape = "lathe", extend = 6,
    ring = { { 123, 123, 131 } },
    lathe = { cx = 3.5, cz = 10, squash = 1.0, seg = 8, profile = { { 0, 3.6 }, { 6, 3.6 } } } },
  -- (the mailbox: 12 px across, its arched top drawn from row 2, its front's foot at row 19)
  { name = "fr_mailbox", props = "fr_mailbox", clip_art = true, ground = { 0x001 }, shape = "lathe",
    lathe = { cx = 8, cz = 15.4, squash = 0.6, seg = 12, profile = { { 0, 6 }, { 8, 6 }, { 9.8, 4.5 } } } },
  -- a boulder on the sand or the grass, a cell across (Route 106's beach, Route 111's desert, the
  -- Safari Zone)
  { name = "sand_boulder", props = "sand_boulder", ground = { 0x124 }, rise = 1.0, step = 2 },
  -- the brown stack in the sea: a peak, taller than it is deep; its grey shadow on the water
  { name = "sea_stack", props = "sea_stack", ground = { 0x170 }, rise = 1.6, step = 4, ring = { { 131, 131, 139 } } },
  -- the same stack in Fallarbor's beige: in the sea, and on Route 115's terraces as their mounds
  { name = "sea_stack_fallarbor", props = "sea_stack_fallarbor", ground = { 0x170 }, rise = 1.6, step = 4,
    ring = { { 131, 131, 139 } } },
  -- the boulder in Fallarbor's beige, on the mountain's top
  { name = "sand_boulder_fallarbor", props = "sand_boulder_fallarbor", ground = { 0x241 }, rise = 1.0, step = 2 },
  -- Fallarbor's olive rock, a cell across, on Route 113's ash, the town's dirt and the Fossil
  -- Maniac's tunnel: a dome like the boulder; and its three pebbles
  { name = "fallarbor_rock", props = "fallarbor_rock", ground = { 0x279 }, rise = 1.0, step = 2 },
  { name = "fallarbor_pebbles", props = "fallarbor_pebbles", ground = { 0x218 }, rise = 1.0, step = 2 },
  -- the caves' loose rocks, a cell each (the floor drawn round them in the same tile cut away), each
  -- a dome off its drawing on the cave's floor
  { name = "cave_rocks_brown", props = "cave_rocks_brown", ground = { 0x201 }, rise = 1.0, step = 2 },
  { name = "cave_rocks_grey", props = "cave_rocks_grey", ground = { 0x31B }, rise = 1.0, step = 2 },
  { name = "cave_rocks_orange", props = "cave_rocks_orange", ground = { 0x2DD }, rise = 1.0, step = 2 },
  { name = "cave_rocks_dark", props = "cave_rocks_dark", ground = { 0x2F5 }, rise = 1.0, step = 2 },
  { name = "cave_pebbles_brown", props = "cave_pebbles_brown", ground = { 0x201 }, rise = 1.0, step = 2 },
  { name = "cave_stone_back_brown", props = "cave_stone_back_brown", ground = { 0x201 }, rise = 1.0, step = 2 },
  { name = "cave_stone_front_brown", props = "cave_stone_front_brown", ground = { 0x201 }, rise = 1.0, step = 2 },
  { name = "cave_stone_back_dark", props = "cave_stone_back_dark", ground = { 0x2F5 }, rise = 1.0, step = 2 },
  { name = "cave_stone_front_dark", props = "cave_stone_front_dark", ground = { 0x2F5 }, rise = 1.0, step = 2 },
  { name = "cave_boulder_grey", props = "cave_boulder_grey", ground = { 0x201 }, rise = 1.0, step = 2 },
  { name = "cave_moss_mound", props = "cave_moss_mound", ground = { 0x201 }, rise = 1.0, step = 2 },
  -- a pot, turned smooth: its foot, its belly, a neck under the lip round its dark mouth
  { name = "urn", props = "urn", clip_art = true, ground = { 0x211 }, shape = "lathe",
    lathe = { cx = 8, cz = 13, squash = 0.7, profile = { { 0, 6 }, { 3.5, 8.5 }, { 7, 7.5 }, { 9, 5.1 }, { 10, 5.5 } } } },
  -- the baskets: an oval drawn round, its rim and goods on top, 5 rows of wicker in front; a
  -- smooth drum under its drawing, cut to it
  { name = "basket_green", props = "basket_green", ground = { 0x211 }, shape = "lathe", clip_art = true,
    lathe = { cx = 8, cz = 11, squash = 0.7, seg = 16, profile = { { 0, 8.5 }, { 5, 8.5 } } } },
  { name = "basket_orange", props = "basket_orange", ground = { 0x211 }, shape = "lathe", clip_art = true,
    lathe = { cx = 8, cz = 11, squash = 0.7, seg = 16, profile = { { 0, 8.5 }, { 5, 8.5 } } } },
  { name = "basket_red", props = "basket_red", ground = { 0x211 }, shape = "lathe", clip_art = true,
    lathe = { cx = 8, cz = 11, squash = 0.7, seg = 16, profile = { { 0, 8.5 }, { 5, 8.5 } } } },
  -- (FireRed's round shrub: a dome under its drawing, about as tall as it is wide)
  { name = "fr_bush", props = "fr_bush", clip_art = true, ground = { 0x001 }, shape = "dome",
    dome = { cx = 8, cz = 9, rx = 8, rz = 7, h = 12 } },
  -- (Route 23's round stone: 14 px across, its rim's ellipse rows 0-9 - 0.64 of its width deep -
  -- its front's foot at row 13, its shadow below laid flat: a squat turned stone 4.2 tall, its
  -- rounded top the drawing's)
  { name = "fr_route23_stone", props = "fr_route23_stone", clip_art = true, ground = { 0x28A }, shape = "lathe",
    lathe = { cx = 8, cz = 8.5, squash = 0.64, seg = 14, profile = { { 0, 7 }, { 4.2, 7 } } } },
  -- (the Safari's stake: the log post's shape - 6 px across, its round cap drawn rows 2-6, its foot
  -- row 12, its shadow under it laid flat)
  { name = "fr_stake", props = "fr_stake", clip_art = true, ground = { 0x001 }, shape = "lathe",
    lathe = { cx = 3.5, cz = 10.6, squash = 0.8, seg = 8, profile = { { 0, 3.2 }, { 6.1, 3.2 } } } },
  -- a pile of fruit: a smooth dome under its drawing
  { name = "fruit", props = "fruit", clip_art = true, ground = { 0x211 }, shape = "dome",
    dome = { cx = 8.5, cz = 9, rx = 8.5, rz = 7.5, h = 7 } },
  -- the Battle Frontier's flags, on every wall they stand on: a pole and its cloth, flat - a card
  -- standing at the pole's foot, facing the view; the wall or the cliff under them the map's own
  { name = "frontier_flag_east", props = "frontier_flag_east", ground = { 0x170 }, shape = "flag", live_tiles = { 730, 736 } },
  { name = "frontier_flag_west", props = "frontier_flag_west", ground = { 0x170 }, shape = "flag", live_tiles = { 730, 736 } },
}

local function short(name) return (tostring(name or ""):gsub("^gTileset_", ""):gsub("_", "")):lower() end
Props.short = short

--- The objects in one layout: { { name, sx, sy, present } }, sorted (voxel_props.find): the
--- object's top-left subtile and the grid entries drawn there (present: { ["i,j"] = true } and
--- its key, a string). An object a seam cuts is found from the map that holds its top-left
--- corner; the rest of it is looked for in the map across the seam.
--- L = { w, h, primary, secondary (short names) }; subtiles(L) -> { at, order } (World.subtiles);
--- neighbours(L) -> { { L2, dx, dy } } (World.neighbours).
function Props.find(L, subtiles, neighbours, names)
  local found = {}
  local subsBy = {}
  local w, h = L.w, L.h
  local list = {}
  for name in pairs(Props.OBJECTS) do list[#list + 1] = name end
  table.sort(list)
  for _, name in ipairs(list) do
    local obj = Props.OBJECTS[name]
    if (not names or names[name]) and L.primary == obj.tileset and (obj.secondary or L.secondary) == L.secondary then
      -- (an object drawn in the lower layer read off it: `lower`)
      local lower = obj.lower == true
      local subs = subsBy[lower] or subtiles(L, lower)
      subsBy[lower] = subs
      if not subs then return found end
      local function subAt(sx, sy)
        if sx >= 0 and sx < w * 2 and sy >= 0 and sy < h * 2 then return subs.at[sy * 4096 + sx] end
        local x, y = floor(sx / 2), floor(sy / 2)
        for _, nb in ipairs(neighbours(L)) do
          local B, dx, dy = nb[1], nb[2], nb[3]
          if x - dx >= 0 and x - dx < B.w and y - dy >= 0 and y - dy < B.h then
            if B.primary ~= L.primary then return nil end
            local bs = subtiles(B, lower)
            return bs and bs.at[((y - dy) * 2 + sy % 2) * 4096 + (x - dx) * 2 + sx % 2]
          end
        end
        return nil
      end
      local grid = obj.grid
      local ai, aj, at
      for j, row in ipairs(grid) do
        for i, t in ipairs(row) do
          if not ai and t and type(t) ~= "table" then ai, aj, at = i - 1, j - 1, t end
        end
      end
      for _, k in ipairs(subs.order) do
        if subs.at[k] == at + obj.palette * 1024 then
          local x0, y0 = k % 4096 - ai, floor(k / 4096) - aj
          local present, keys, ok = {}, {}, true
          for j, row in ipairs(grid) do
            for i, t in ipairs(row) do
              if t then
                local want, optional, pal
                if type(t) == "table" then want, optional, pal = t[1], t[2], t[3]
                else want, optional, pal = t, false, obj.palette end
                if subAt(x0 + i - 1, y0 + j - 1) == want + pal * 1024 then
                  present[(i - 1) .. "," .. (j - 1)] = true
                  keys[#keys + 1] = (i - 1) .. "," .. (j - 1)
                elseif not optional then
                  ok = false
                  break
                end
              end
            end
            if not ok then break end
          end
          if ok then
            table.sort(keys)
            found[#found + 1] = { name = name, sx = x0, sy = y0, present = present, key = table.concat(keys, ";") }
          end
        end
      end
    end
  end
  table.sort(found, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    if a.sx ~= b.sx then return a.sx < b.sx end
    if a.sy ~= b.sy then return a.sy < b.sy end
    return a.key < b.key
  end)
  return found
end

--- The cells an object found at subtile (sx, sy) is drawn over: { { x, y } }, and its box
--- (x0, y0, w, h).
function Props.cellsOf(name, sx, sy)
  local grid = Props.OBJECTS[name].grid
  local seen, out = {}, {}
  local x0, y0, x1, y1
  for j, row in ipairs(grid) do
    for i, t in ipairs(row) do
      if t then
        local x, y = floor((sx + i - 1) / 2), floor((sy + j - 1) / 2)
        if not seen[x .. "," .. y] then
          seen[x .. "," .. y] = true
          out[#out + 1] = { x, y }
          x0, y0 = x0 and math.min(x0, x) or x, y0 and math.min(y0, y) or y
          x1, y1 = x1 and math.max(x1, x) or x, y1 and math.max(y1, y) or y
        end
      end
    end
  end
  return out, x0, y0, x1 - x0 + 1, y1 - y0 + 1
end

return Props
