-- Trees in the battle scene (Battle Scene: OVERWORLD): the General tileset's trees, and the ones
-- some secondary tilesets draw on their own, stood up as their models instead of lying flat.
--
-- Adapted from Emerald 3DS's 3ds_port/src/voxel/voxel_tree.c (by Zallax and contributors,
-- CC BY-NC-SA 4.0, https://github.com/ZallaxDev/emerald-3ds; see LICENSE), with its tree art
-- (assets/scene/trees.png, packed by tools/pack_trees.py at the places the port packs it; the
-- pixels it takes from the game's own drawing are read off the player's cartridge instead,
-- Trees.gameArt):
--
--   * a 2x2 tree's four cells (its crown row, parts 0 and 1, and its trunk row, 2 and 3) each
--     lay their ground from the tree's own art (the trunk and its shadow) and carry a row of its
--     crown: a card leant back at 50 degrees, fixed in the world, its foot sunk a little into
--     the trunk row; where the other row's cell is not a tree part (a hedge, a roof drawn over
--     it), that row of the crown is added anyway;
--   * a small tree's trunk cell lays its trunk's ground and carries a 16:32 crown card, and long
--     grass a tuft leant back the same way (the secret base's shrub stands as small trees, each
--     its own column of the shrub);
--   * a 3x3 round tree (Mossdeep's, Birth Island's) stands from its trunk row: each of its cells
--     lays its slice of the ground and carries its column of the whole crown, three cells long;
--   * tall grass lays the ground it grows on, and over it the tile itself on one low card, its
--     ground clear (Trees.tuft: voxel_tree.c kTufts, voxel_atlas.c TuftClear, voxel_mesh_builder.c
--     EmitTufts), on level ground only;
--   * a cell whose drawing is only a crown's top over something else lays that something else
--     (groundMetatile): the crown comes from the tree.
--
--   * against rock or higher ground behind it (AgainstRock, worked out by src/scene/init.lua off
--     the cells' roles and relief) a small tree's crown and a tuft stand up steeper (run 0.8),
--     and a tileset's own large tree's (0.4); where the relief lays a tree's ground (on a band's
--     rock, or on a one-level slope: EmitGround, src/scene/relief.lua's treeStep) no flat plate.
--
-- Changes from the port: written in Lua for LOVE; a secondary tileset is told by its name (the
-- engine's tileset pair, "general__petalburg").

local Trees = {}

-- the atlas's size in texels: Hoenn's art 128 x 256 (Emerald 3DS 0.6.0's), Kanto's square
Trees.DIM, Trees.DIM_H = 128, 256
Trees.SMALL, Trees.GRASS, Trees.HUGE = 4, 5, 6
local SECONDARY = 0x200     -- (the family's: Trees.useFamily)
-- The game's tileset family (src/scene/family.lua; nil: Emerald's). Hoenn's trees below are read
-- off Hoenn's tilesets only: FireRed's are named apart (Family's pairNames), so none is taken
-- for them
Trees.family = nil
function Trees.useFamily(F)
  Trees.family = F
  SECONDARY = F and F.primaryMetatiles or 0x200
end

-- Another game's own tree (src/scene/games/<game>.lua's `trees`; nil: Hoenn's, below): Kanto's
-- General tree is built as Hoenn's is - 2x2, a crown row whose upper layer covers the player over a
-- trunk row, stacked through the woods - and stands as the same model, its art read off the
-- player's own tiles (Trees.kantoArt). { general = the primary's name, parts = { [mid] = part },
-- alone = { tip, crown, trunk } (the tree alone on grass: each a row's two metatiles), ground =
-- { [mid] = mid } (a cell drawing only a crown's tip over something else) }
Trees.kanto = nil
-- The game's tree species: [0] its General tree (Trees.kanto, 2x2), [1..] a forest tileset's own
-- (`trees.forests`: { layouts = { LAYOUT_X, ... } (the maps drawn with it: their secondary tileset,
-- Trees.resolveForests), w (cells across), parts = { [mid] = row * w + col } (row 0 the crown
-- row, 1 the trunk row), alone, ground, cone, trunk } as the General tree's). A species' art lies
-- in the tree atlas at its own place (art); a forest's parts are numbered from FOREST_PART (8 a
-- species), so the General tree's stay 0-3. A tree drawn four rows tall (the Safari Zone's: its
-- crown's crest drawn in the cell over its tip row) names that row `alone.crest`: its art is 64
-- texels tall, and it stands from one row higher.
local FOREST_PART, FOREST_SPAN = 16, 8
Trees.species = nil
Trees.forestBySec = {}
-- (the rows a species' tree is drawn on: its crest row, if any, its tip, crown and trunk rows)
local function rowsOf(alone)
  if not alone then return {} end
  if alone.crest then return { alone.crest, alone.tip, alone.crown, alone.trunk } end
  return { alone.tip, alone.crown, alone.trunk }
end
Trees.rowsOf = rowsOf
local function speciesArt(k, w, n, dim)
  n = n or 3
  if k == 0 then
    return { crownX = 0, crownY = 16, rowPx = 16, groundX = 32, groundY = 16, foot = 0.70, tip = 16,
             texX = 0, texY = 0, groundTexX = 32, trunkX = 64 }
  end
  -- (below the General tree's: crown, ground and trunk side by side, each 16 a row tall; the crown
  -- row's ground at groundY, the rows above it over it)
  local y = 64 * k
  local over = 16 * (n - 2)
  -- (the trunk's card at trunkX + its own column, from column trunkMin: a tree 2 or more across
  -- stands its trunk past its first 16 columns, over the ground's end; a one-wide tree's past it)
  local trunkX, trunkMin = 32 * w - 16, 16
  if w == 1 then trunkX, trunkMin = 32, 0 end
  -- (in a wider atlas, past the ground whole: a trunk forked out over its first columns - the
  -- Safari Zone's - stands every column)
  if 48 * w <= (dim or 128) then trunkX, trunkMin = 32 * w, 0 end
  return { crownX = 0, crownY = y + over, rowPx = 16, groundX = 16 * w, groundY = y + over, foot = 0.70, tip = over,
           texX = 0, texY = y, groundTexX = 16 * w, trunkX = trunkX, trunkMin = trunkMin }
end
function Trees.useGame(G)
  local K = type(G) == "table" and type(G.trees) == "table" and G.trees or nil
  -- (the same game again: its species as they are, their tilesets found and their art read)
  if K and K == Trees.kanto and Trees.species then return end
  Trees.kanto = K
  Trees.species, Trees.forestBySec, Trees.forestsResolved = nil, {}, false
  -- (the atlas: the General tree's and one forest's in 128 x 128 as Hoenn's art; more, 256 or 512 -
  -- square, the tree meshes' uvs being texels over Trees.DIM)
  local dim = 128
  for k, f in ipairs(K and K.forests or {}) do
    local need = k * 64 + 16 * #rowsOf(f.alone)
    while dim < need and dim < 512 do dim = dim * 2 end
  end
  Trees.KANTO_W, Trees.KANTO_H = dim, dim
  Trees.DIM = K and Trees.KANTO_W or 128
  Trees.DIM_H = K and Trees.KANTO_H or 256
  if K then
    local S = { [0] = { w = 2, parts = K.parts, alone = K.alone, ground = K.ground, cone = K.cone, trunk = K.trunk,
                        rows = 3, art = speciesArt(0, 2) } }
    for k, f in ipairs(K.forests or {}) do
      local n = f.alone and f.alone.crest and 4 or 3
      if k * 64 + 16 * n <= Trees.KANTO_H and (f.w or 3) * 16 * 2 + 16 <= 128 then
        S[k] = { w = f.w or 3, parts = f.parts, alone = f.alone, ground = f.ground, cone = f.cone, trunk = f.trunk,
                 layouts = f.layouts, tipToo = f.tipToo, groundColours = f.groundColours, leavesBelow = f.leavesBelow,
                 leafGround = f.leafGround, rows = n,
                 art = speciesArt(k, f.w or 3, n, Trees.KANTO_W) }
      end
    end
    Trees.species = S
    -- (each species' crown in the atlas, graded brighter as the tree texture loads)
    local crowns = {}
    for k = 0, #S do crowns[#crowns + 1] = { S[k].art.texX, S[k].art.texY, S[k].w * 16, 16 * S[k].rows } end
    Trees.KANTO_CROWNS = crowns
  else
    Trees.KANTO_CROWNS = { { 0, 0, 32, 48 } }
  end
end

--- The forests' tilesets, as this game names them: pairOf(layoutId) -> the engine's tileset pair
--- of a layout the species names (nil: unknown). Their parts are read only in these tilesets.
function Trees.resolveForests(pairOf)
  Trees.forestBySec = {}
  local S = Trees.species
  if not S then return end
  for k = 1, #S do
    for _, id in ipairs(S[k].layouts or {}) do
      local pair = pairOf(id)
      local sec = pair and Trees.tilesets(pair)
      if sec then
        Trees.forestBySec[sec] = k
        S[k].pair = S[k].pair or pair
      end
    end
  end
  Trees.forestsResolved = true
end

--- A large tree part's place in its tree: col, row (0 crown row, 1 trunk row), the tree's width
--- (cells), its species (0 the General tree); nil for SMALL, GRASS or none.
function Trees.partCell(part)
  if type(part) ~= "number" then return nil end
  if part >= FOREST_PART then
    local k = math.floor((part - FOREST_PART) / FOREST_SPAN) + 1
    local S = Trees.species and Trees.species[k]
    if not S then return nil end
    local loc = (part - FOREST_PART) % FOREST_SPAN
    return loc % S.w, math.floor(loc / S.w), S.w, k
  end
  if part >= 0 and part <= 3 then return part % 2, math.floor(part / 2), 2, 0 end
  return nil
end

-- The workshop's settings (src/scene/tune.lua: lean, height, foot, sink), the game's; nil: the
-- models' own constants
Trees.tune = nil
function Trees.useTune(t) Trees.tune = t end
--- What a Kanto tree's art is read for (its cone's settings): the art is read again when it changes.
function Trees.artKey()
  local t = Trees.tune
  return ("%s:%s"):format(tostring(t and t.depth or 1), tostring(t and t.stand or 0))
end

--- The secondary tileset of an engine tileset pair ("general__petalburg" -> "petalburg"),
--- without underscores; and whether the pair's primary is the General tileset.
function Trees.tilesets(pair)
  local p, s
  if Trees.family and Trees.family.namespace then
    p, s = Trees.family.pairNames(pair)
    if not p then return nil, false end
    -- (Kanto's: its own General, by its family's name; Hoenn's tables never)
    local K = Trees.kanto
    return (s:gsub("_", "")):lower(), K ~= nil and p:lower() == tostring(K.general):lower()
  else
    p, s = tostring(pair or ""):match("^([^_]+)__(.+)$")
  end
  if not p then return nil, false end
  return (s:gsub("_", "")):lower(), p:lower() == "general"
end

-- Fortree's houses, decks and bridges stand in the treetops: the cells they are drawn on are a
-- small tree's each (a bridge's plank 256, and 257, the same plank trodden down while the player
-- stands on it)
local function fortreeWood(m)
  return (m >= 0x224 and m <= 0x226) or (m >= 0x22B and m <= 0x22F) or (m >= 0x233 and m <= 0x237)
    or (m >= 0x23B and m <= 0x23F) or m == 0x243 or (m >= 0x245 and m <= 0x247) or m == 0x256 or m == 0x257
end

local TRUNK_JUNGLE, TRUNK_GRASS_ROAD, TRUNK_VOLCAN, TRUNK_GENERAL, TRUNK_ACCESS = 0, 1, 2, 3, 4
local TRUNK_ASH, TRUNK_EVERGRANDE = 5, 6
local TRUNKS = { [0] = { 48, 48 }, { 80, 16 }, { 64, 32 }, { 48, 32 }, { 112, 32 }, { 112, 128 }, { 112, 144 } }

-- where a small trunk's ground is packed, for the trunks a secondary tileset draws on its own
-- ground; nil for any other metatile
local function smallTrunkGround(sec, m)
  if sec == "fortree" and m == 0x253 then return TRUNK_JUNGLE end
  if sec == "fortree" and (m == 0x22A or fortreeWood(m)) then return TRUNK_GENERAL end
  if sec == "mauville" and m == 0x226 then return TRUNK_GRASS_ROAD end
  if (sec == "rustboro" and m == 0x307) or (sec == "lavaridge" and m == 0x201) then return TRUNK_ACCESS end
  if sec == "lavaridge" and (m == 0x218 or m == 0x21A or m == 0x3B8 or m == 0x203) then return TRUNK_VOLCAN end
  -- (Mt Chimney's ashen small tree: on the soil, 2CC, and inside its wood, 2CD, where the next
  -- crown overlaps the trunk)
  if sec == "lavaridge" and (m == 0x2CC or m == 0x2CD) then return TRUNK_ASH end
  -- (Ever Grande's small tree on its own grass, at a wood's edge)
  if sec == "evergrande" and m == 0x26A then return TRUNK_EVERGRANDE end
  return nil
end

-- Jagged Pass's large trees: the General's large tree drawn by Lavaridge's tileset on its soil,
-- green and ashen, both rows parts as the General's are (upper row alone, in a wood and in front
-- of the rock; lower row alone, in a wood and under the next tree's leaves): part, ashen
local LAVARIDGE_LARGE = {
  [0x2C0] = { 0, true }, [0x2C2] = { 0, true }, [0x2CE] = { 0, true },
  [0x2C1] = { 1, true }, [0x2C3] = { 1, true }, [0x2CF] = { 1, true },
  [0x2C8] = { 2, true }, [0x2CA] = { 2, true }, [0x2B6] = { 2, true }, [0x2BF] = { 2, true },
  [0x2C9] = { 3, true }, [0x2CB] = { 3, true }, [0x2B7] = { 3, true }, [0x2BE] = { 3, true },
  [0x2D8] = { 0, false }, [0x2DA] = { 0, false }, [0x2E4] = { 0, false },
  [0x2D9] = { 1, false }, [0x2DB] = { 1, false }, [0x2E5] = { 1, false },
  [0x2E0] = { 2, false }, [0x2E2] = { 2, false }, [0x2D6] = { 2, false },
  [0x2E1] = { 3, false }, [0x2E3] = { 3, false }, [0x2D7] = { 3, false },
}
local function lavaridgeLarge(sec, m)
  local t = sec == "lavaridge" and LAVARIDGE_LARGE[m]
  if t then return t[1], t[2] end
  return nil
end

-- a large round tree's trunk row, 3x3: Mossdeep's (312-314) and Birth Island's (Dewford's
-- 338-33A). Its cell's slice of the crown, in texels from the art's left edge: 0, 16 or 32, and
-- for Birth Island's trees drawn half a cell over, four cells each, -8, 8, 24 and 40 (33B or 33F,
-- 33C, 33D, 33E or 350): the cells at either end hold half a column. And its art: the crown's
-- and the trunk row's ground's places, the ground's grass either side (margin) for the trees
-- half a cell over, and the crown's drawn rows down to its trunk's foot
local HUGE_MOSSDEEP = { crownX = 0, crownY = 176, groundX = 48, groundY = 176, margin = 0, rows = 48 }
local HUGE_BIRTH = { crownX = 80, crownY = 192, groundX = 0, groundY = 112, margin = 8, rows = 44 }
local BIRTH_SLICES = { [0x338] = 0, [0x339] = 16, [0x33A] = 32, [0x33B] = -8, [0x33F] = -8, [0x33C] = 8,
                       [0x33D] = 24, [0x33E] = 40, [0x350] = 40 }
local function hugeSlice(sec, m)
  if sec == "mossdeep" and m >= 0x312 and m <= 0x314 then return (m - 0x312) * 16, HUGE_MOSSDEEP end
  if sec == "dewford" and BIRTH_SLICES[m] then return BIRTH_SLICES[m], HUGE_BIRTH end
  return nil
end
--- A 3x3 tree's trunk-row cell: its slice of the crown (texels from the art's left edge, -8 to
--- 40), or nil.
function Trees.hugeSlice(sec, m)
  if Trees.kanto or m < SECONDARY then return nil end
  return (hugeSlice(sec, m))
end

-- the secret base's shrub of Route 119 and 120 (Fortree's): its row, left end (270), middle (271,
-- also twice) and right end (272), and the middle opened (278): its column of the art (3 the
-- opened middle); each cell stands as a small tree, its own column of the shrub a card two cells
-- long
local SHRUB = { [0x270] = 0, [0x271] = 1, [0x272] = 2, [0x278] = 3 }
local function shrubColumn(sec, m)
  return sec == "fortree" and SHRUB[m] or nil
end

-- a secondary tileset's own 2x2 trees (Mossdeep's round tree, Route 113's leaning one): only the
-- trunk row is a tree part (2 left, 3 right), and the kind of ground it stands on
local OWN_GRASS, OWN_SHALLOWS, OWN_SOIL, OWN_ASH, OWN_SAND = 0, 1, 2, 3, 4
local OWN = {
  mossdeep = {
    [0x322] = { 2, OWN_GRASS }, [0x326] = { 2, OWN_GRASS }, [0x355] = { 2, OWN_GRASS },
    [0x323] = { 3, OWN_GRASS }, [0x327] = { 3, OWN_GRASS }, [0x356] = { 3, OWN_GRASS },
    [0x2F8] = { 2, OWN_SHALLOWS }, [0x324] = { 2, OWN_SHALLOWS },
    [0x2F9] = { 3, OWN_SHALLOWS }, [0x325] = { 3, OWN_SHALLOWS },
    [0x310] = { 2, OWN_SAND }, [0x311] = { 3, OWN_SAND },
  },
  fallarbor = {
    [0x20E] = { 2, OWN_SOIL }, [0x26C] = { 2, OWN_SOIL }, [0x273] = { 2, OWN_SOIL }, [0x2CA] = { 2, OWN_SOIL },
    [0x2CF] = { 2, OWN_SOIL },
    [0x20F] = { 3, OWN_SOIL }, [0x26B] = { 3, OWN_SOIL }, [0x274] = { 3, OWN_SOIL }, [0x2CB] = { 3, OWN_SOIL },
    [0x2CE] = { 3, OWN_SOIL },
    [0x20C] = { 2, OWN_ASH }, [0x26E] = { 2, OWN_ASH }, [0x275] = { 2, OWN_ASH },
    [0x20D] = { 3, OWN_ASH }, [0x26D] = { 3, OWN_ASH }, [0x276] = { 3, OWN_ASH },
  },
}
local function ownLarge(sec, m)
  local t = OWN[sec] and OWN[sec][m]
  if t then return t[1], t[2] end
  return nil
end
--- Whether a secondary tileset's 2x2 tree: its own (Mossdeep's, the leaning one) or the General's
--- drawn by it (Jagged Pass's). Against rock it stands up steeper.
function Trees.secondaryLarge(sec, m)
  if Trees.kanto or m < SECONDARY then return false end
  return ownLarge(sec, m) ~= nil or lavaridgeLarge(sec, m) ~= nil
end
local OWN_GROUND = {
  -- (and the 2x2 tree's on the sand; the large round tree's upper rows: over grass, the sea, a
  -- ledge's edge and the cliff's top corners)
  mossdeep = { [0x2F0] = 0x19E, [0x2F1] = 0x19E, [0x2F8] = 0x19E, [0x2F9] = 0x19E, [0x324] = 0x19E, [0x325] = 0x19E,
               [0x31A] = 0x001, [0x31B] = 0x001, [0x31C] = 0x07C, [0x31D] = 0x07C, [0x31E] = 0x002, [0x31F] = 0x002,
               [0x308] = 0x121, [0x309] = 0x121,
               [0x302] = 0x001, [0x303] = 0x001, [0x304] = 0x001, [0x30A] = 0x001, [0x30B] = 0x001, [0x30C] = 0x001,
               [0x2F2] = 0x170, [0x2F3] = 0x170, [0x2F4] = 0x170, [0x2FB] = 0x002, [0x301] = 0x002, [0x305] = 0x002,
               [0x2FA] = 0x0D3, [0x2FC] = 0x0D4 },
  -- (Birth Island's large round trees' upper rows: over the sea, a ledge's edge, grass and the
  -- lighter grass's corners)
  dewford = { [0x328] = 0x170, [0x329] = 0x170, [0x32A] = 0x170, [0x330] = 0x002, [0x331] = 0x002, [0x332] = 0x002,
              [0x32B] = 0x001, [0x32C] = 0x001, [0x32D] = 0x001, [0x340] = 0x001,
              [0x333] = 0x001, [0x334] = 0x001, [0x335] = 0x001, [0x348] = 0x001,
              [0x32E] = 0x1D0, [0x32F] = 0x1D2, [0x336] = 0x1E0, [0x337] = 0x1E2 },
  fallarbor = { [0x204] = 0x218, [0x205] = 0x218, [0x206] = 0x279, [0x207] = 0x279, [0x214] = 0x271,
                [0x215] = 0x271, [0x2C2] = 0x269, [0x2C3] = 0x269, [0x2CC] = 0x170, [0x2CD] = 0x170 },
}

-- the General tileset's parts
local GENERAL = {
  -- the secret base's tree: its upper row, and the lower closed or opened
  [0x01E] = 0, [0x01F] = 1, [0x026] = 2, [0x036] = 2, [0x027] = 3, [0x037] = 3,
  [0x1D4] = 0, [0x1D6] = 0, [0x1D5] = 1, [0x1D7] = 1,
  [0x1DC] = 2, [0x1DE] = 2, [0x1E4] = 2, [0x1E6] = 2,
  [0x1DD] = 3, [0x1DF] = 3, [0x1E5] = 3, [0x1E7] = 3,
  -- a large tree's lower row under a small tree's canopy top
  [0x1EC] = 2, [0x1ED] = 3,
  -- a lower row under the canopy top of a tree one column to the side (staggered woods)
  [0x1F3] = 2, [0x1F2] = 3,
  -- an upper row in front of a fence or rock (the Safari Zone's)
  [0x1FC] = 0, [0x1FD] = 1,
  -- small trees: a wood's edge, and inside it where the next crown overlaps the trunk
  [0x016] = 4, [0x017] = 4, [0x0C6] = 4, [0x0C7] = 4, [0x1F4] = 4, [0x1F5] = 4,
  [0x015] = 5,   -- long grass
}

local artRead, partOf
--- The tree part a metatile is (0-3 a 2x2 tree's, SMALL, GRASS), or nil.
function Trees.part(sec, m)
  local part = partOf(sec, m)
  -- (Hoenn's: none whose art could not be read off the cartridge, Trees.gameArt)
  if part and not Trees.kanto and Trees.missing and Trees.missing[1] and not artRead(sec, m, part) then
    return nil
  end
  return part
end
function partOf(sec, m)
  if Trees.kanto then
    if m < SECONDARY and Trees.kanto.parts[m] then return Trees.kanto.parts[m] end
    -- (a species drawn in the primary's tiles, in its maps' tilesets only: Four Island's saplings)
    local k = Trees.forestBySec[sec]
    local S = k and Trees.species and Trees.species[k]
    local loc = S and not S.failed and S.parts[m]
    return loc and FOREST_PART + (k - 1) * FOREST_SPAN + loc or nil
  end
  if m >= SECONDARY then
    local part = ownLarge(sec, m)
    if part then return part end
    part = lavaridgeLarge(sec, m)
    if part then return part end
    if hugeSlice(sec, m) then return Trees.HUGE end
    if shrubColumn(sec, m) then return Trees.SMALL end
    if sec == "dewford" and (m == 0x23A or m == 0x243) then return Trees.SMALL end
    if smallTrunkGround(sec, m) then return Trees.SMALL end
    if sec == "fortree" and (m == 0x208 or (m >= 0x281 and m <= 0x283)) then return Trees.GRASS end
    return nil
  end
  return GENERAL[m]
end

--- Whether a tree part's cell lays its own ground (not over water the ground pass lays).
function Trees.laysGround(sec, m)
  if Trees.kanto then return true end
  if m >= SECONDARY then
    local part, ground = ownLarge(sec, m)
    if part and ground == OWN_SHALLOWS then return false end
  end
  return true
end

local LAVARIDGE_TIPS = {
  [0x2D0] = 0x271, [0x2D1] = 0x271, [0x2DE] = 0x271, [0x2DF] = 0x271, [0x2C4] = 0x271,
  [0x2D2] = 0x274, [0x2D3] = 0x274, [0x31A] = 0x274, [0x31B] = 0x274,
  [0x2D4] = 0x278, [0x2E6] = 0x278, [0x2C5] = 0x278,
  [0x2D5] = 0x27A, [0x2E7] = 0x27A, [0x2C7] = 0x27A,
  [0x2DC] = 0x279, [0x2DD] = 0x279, [0x2C6] = 0x279,
}

local GENERAL_GROUND = {
  [0x1C6] = 0x00D, [0x1C7] = 0x00D,   -- tall grass without canopy
  [0x1CE] = 0x001, [0x1CF] = 0x001,   -- ordinary grass
  [0x00E] = 0x001, [0x00F] = 0x001, [0x040] = 0x001,   -- a small tree's canopy top
  [0x01D] = 0x002,                    -- ledge edge
  [0x025] = 0x00D,                    -- tall grass
  [0x02D] = 0x0A1,                    -- reflective water
  [0x035] = 0x170, [0x193] = 0x170,   -- calm water
  [0x0CE] = 0x091,                    -- rock wall, sand base
}

--- The metatile the ground under a cell is drawn with: a crown's top over something else is
--- that something else.
function Trees.groundMetatile(sec, m)
  if Trees.kanto then
    if m < SECONDARY then return Trees.kanto.ground and Trees.kanto.ground[m] or m end
    local k = Trees.forestBySec[sec]
    local S = k and Trees.species and Trees.species[k]
    return S and not S.failed and S.ground and S.ground[m] or m
  end
  if m >= SECONDARY then
    local own = OWN_GROUND[sec] and OWN_GROUND[sec][m]
    if own then return own end
    if sec == "dewford" and m == 0x239 then return 0x124 end
    if (sec == "rustboro" and m == 0x2C0) or (sec == "lilycove" and m == 0x277) then return 0x079 end
    if sec == "lavaridge" and (m == 0x211 or m == 0x20B) then return m == 0x211 and 0x079 or 0x07D end
    -- (Jagged Pass and Mt Chimney: the tips of a large crown, and the ashen small crown's top, over
    -- the cell north of the tree - its soil, the rock's edge or the rock's foot)
    local lv = sec == "lavaridge" and LAVARIDGE_TIPS[m]
    if lv then return lv end
    if sec == "battlefrontieroutsidewest" and m == 0x3F8 then return 0x204 end
    if sec == "mauville" and m == 0x2C1 then return 0x205 end
    if sec == "evergrande" and m == 0x262 then return 0x222 end
    if sec == "fortree" and (m == 0x316 or m == 0x317) then return 0x001 end
    if sec == "fortree" and (m == 0x244 or (m >= 0x248 and m <= 0x24A) or (m >= 0x250 and m <= 0x252)
        or m == 0x241 or m == 0x25C or m == 0x273) then
      return 0x001
    end
    -- (the secret base shrub's top, over grass and over the wood behind it)
    if sec == "fortree" and ((m >= 0x279 and m <= 0x27B) or m == 0x2D7 or m == 0x2DF or m == 0x2E7) then
      return 0x001
    end
    if sec == "fortree" and (m == 0x24B or m == 0x24C) then return 0x261 end
    return m
  end
  return GENERAL_GROUND[m] or m
end

-- a 2x2 tree's art: its crown (rows of rowPx texels), its trunk's ground, and how far into the
-- trunk row the crown's foot stands
local LARGE = { crownX = 0, crownY = 0, rowPx = 18, groundX = 32, groundY = 0, foot = 0.35 }
local BASE = { crownX = 0, crownY = 64, rowPx = 16, groundX = 96, groundY = 0, foot = 0.66 }
local BASE_OPEN = { crownX = 32, crownY = 64, rowPx = 16, groundX = 96, groundY = 0, foot = 0.66 }
local OWN_ART = {
  [OWN_GRASS] = { crownX = 64, crownY = 64, rowPx = 16, groundX = 64, groundY = 80, foot = 1.15 },
  [OWN_SHALLOWS] = { crownX = 64, crownY = 64, rowPx = 16, groundX = 96, groundY = 80, foot = 0.95, decal = true },
  [OWN_SOIL] = { crownX = 96, crownY = 64, rowPx = 16, groundX = 0, groundY = 80, foot = 1.00 },
  [OWN_ASH] = { crownX = 96, crownY = 64, rowPx = 16, groundX = 32, groundY = 80, foot = 1.00 },
  [OWN_SAND] = { crownX = 64, crownY = 64, rowPx = 16, groundX = 48, groundY = 176, foot = 0.95 },
}
-- Jagged Pass's large trees: the General's crown on the soil's own trunk (tree_trunk_soil.png at
-- 64,128), and the ashen tree (its crown at 0,128, tree_trunk_ash.png at 32,128)
local SOIL_TREE = { crownX = 0, crownY = 0, rowPx = 18, groundX = 64, groundY = 128, foot = 0.35 }
local ASH_TREE = { crownX = 0, crownY = 128, rowPx = 18, groundX = 32, groundY = 128, foot = 0.35 }
-- Kanto's tree in its art (Trees.kantoArt): the ground of its rows (tip, crown, trunk) at (32, 0), each
-- part cell's from its row (the crown and the trunk: Trees.kantoTree)
local KANTO_ART = { crownX = 0, crownY = 16, rowPx = 16, groundX = 32, groundY = 16, foot = 0.70, tip = 16 }
-- (laid in an atlas of the Hoenn art's size: the tree meshes' uvs are texels over Trees.DIM)
Trees.KANTO_W, Trees.KANTO_H = 128, 128
-- the art's crowns (graded brighter as the tree texture loads: src/scene/light.lua gradeTrees)
Trees.KANTO_CROWNS = { { 0, 0, 32, 48 } }

local function largeArt(sec, m)
  if Trees.kanto then return KANTO_ART end
  if m >= SECONDARY then
    local part, ground = ownLarge(sec, m)
    if part then return OWN_ART[ground] end
    local lp, ash = lavaridgeLarge(sec, m)
    if lp then return ash and ASH_TREE or SOIL_TREE end
  end
  if m == 0x01E or m == 0x01F or m == 0x026 or m == 0x027 then return BASE end
  if m == 0x036 or m == 0x037 then return BASE_OPEN end
  return LARGE
end

local BASE_HEIGHT = -0.10

-- The emitters hand quads to put(a, b, c, d, u0, v0, u1, v1, kind): corners { x, y, z } in map
-- cells (a the texture's top left, then clockwise), the uv rect in atlas texels; kind "ground"
-- (a plate on the cell) or "card" (leaves, a tuft).

local function ground(put, x, z, u0, v0, u1, v1, lift)
  local y = lift or 0
  put({ x, y, z }, { x + 1, y, z }, { x + 1, y, z + 1 }, { x, y, z + 1 }, u0, v0, u1, v1, "ground")
end

-- a setting: the cell's mark's, else the game's (Trees.tune), else nil (the model's own)
local function setting(mark, key)
  local m = mark and mark.trees
  if m and m[key] ~= nil then return m[key] end
  local t = Trees.tune
  return t and t[key] or nil
end

-- one row of a large crown over the cell (x, y), column col, row row of a tree whose trunk row
-- is y - row + 1; and above the crown row, the tip the art has (art.tip texels, Kanto's: drawn in
-- the cell above the tree)
local function crownCard(put, art, x, y, col, row, steep, mark)
  local u0 = art.crownX + col * 16
  local v0 = art.crownY + row * art.rowPx
  local length = art.rowPx / 8 * (setting(mark, "height") or 1)
  -- (against rock or higher ground behind the trunk, a tileset's own tree stands up steeper)
  local lean = setting(mark, "lean")
  local up, back = 0.766044, 0.642788
  if lean and lean ~= 50 then up, back = math.sin(math.rad(lean)), math.cos(math.rad(lean)) end
  local rise, run = up * length, (steep and 0.4 or back) * length
  local baseZ = y - row + 1 + (setting(mark, "foot") or art.foot)
  local sink = setting(mark, "sink")
  local base = sink and -sink or BASE_HEIGHT
  local top, bottom = 1 - row * 0.5, 0.5 - row * 0.5
  put({ x, base + top * rise, baseZ - top * run },
      { x + 1, base + top * rise, baseZ - top * run },
      { x + 1, base + bottom * rise, baseZ - bottom * run },
      { x, base + bottom * rise, baseZ - bottom * run },
      u0, v0, u0 + 16, v0 + art.rowPx, "card")
  if row == 0 and art.tip then
    local tip = 1 + art.tip / (2 * art.rowPx)
    put({ x, base + tip * rise, baseZ - tip * run },
        { x + 1, base + tip * rise, baseZ - tip * run },
        { x + 1, base + top * rise, baseZ - top * run },
        { x, base + top * rise, baseZ - top * run },
        u0, v0 - art.tip, u0 + 16, v0, "card")
  end
end

-- a small tree's or a tuft's art: its card's top left, its ground's, whether it is Dewford's, and
-- whether the shrub's
local function smallArt(sec, m, part)
  local grass = part == Trees.GRASS
  -- (the shrub: shrub_crown.png at 0,224, shrub_crown_open.png at 48,224, on shrub_floor.png at
  -- 64,112, the opened middle on the middle's)
  local shrub = not grass and shrubColumn(sec, m)
  if shrub then return shrub * 16, 224, 64 + (shrub == 3 and 1 or shrub) * 16, 112, false, true end
  local trunk = not grass and smallTrunkGround(sec, m) or nil
  local dewford = not grass and m >= SECONDARY and trunk == nil
  -- (the ashen small tree its own crown, tree_small_crown_ash.png at 96,128)
  local ash = trunk == TRUNK_ASH
  local cx = grass and 80 or dewford and 64 or ash and 96 or 32
  local cy = dewford and 0 or ash and 128 or 32
  local tx = trunk and TRUNKS[trunk][1] or cx + 16
  local ty = trunk and TRUNKS[trunk][2] or cy
  return cx, cy, tx, ty, dewford, false
end

-- a small tree's trunk cell (its 16:32 crown leant back on it) or a long grass tuft; against rock
-- (o.rock) it stands up steeper, its top at the trunk cell's back edge; o.noGround: the relief
-- lays its ground
local function smallCell(put, sec, m, x, y, part, o)
  local cx, cy, tx, ty, dewford, shrub = smallArt(sec, m, part)
  if not o.noGround then ground(put, x, y, tx, ty, tx + 16, ty + 16) end
  local rise, run = 1.532089, o.rock and 0.8 or 1.285575
  local baseZ = y + (dewford and 0.975 or shrub and 0.95 or 0.825)
  put({ x, BASE_HEIGHT + rise, baseZ - run }, { x + 1, BASE_HEIGHT + rise, baseZ - run },
      { x + 1, BASE_HEIGHT, baseZ }, { x, BASE_HEIGHT, baseZ },
      cx, cy, cx + 16, cy + 32, "card")
end

-- a 3x3 tree's trunk-row cell: its slice of the trunk row's ground, and its column of the whole
-- crown (trunk included), up to 16x48 texels, three cells long at the 2x2 crowns' 50 degrees,
-- steeper against rock (o.rock); a slice past the crown's edge (-8, 40) is half a column, standing
-- on its half of the cell. Its foot stands 0.75 into the trunk row, the trunk's drawn foot on the
-- middle of its shadow, not sunk (its roots reach the art's last row)
local function hugeCell(put, sec, m, x, y, o)
  local slice, art = hugeSlice(sec, m)
  local gx = art.groundX + art.margin + slice
  if not o.noGround then ground(put, x, y, gx, art.groundY, gx + 16, art.groundY + 16) end
  if o.mark and o.mark.hide then return end
  local length = 3 * art.rows / 48
  local rise, run = 0.766044 * length, (o.rock and 0.4 or 0.642788) * length
  local baseZ = y + 0.75
  local c0, c1 = math.max(slice, 0), math.min(slice + 16, 48)
  local x0, x1 = x + (c0 - slice) / 16, x + (c1 - slice) / 16
  put({ x0, rise, baseZ - run }, { x1, rise, baseZ - run }, { x1, 0, baseZ }, { x0, 0, baseZ },
      art.crownX + c0, art.crownY, art.crownX + c1, art.crownY + art.rows, "card")
end

--- Where a tree part's cell lays its ground from the art: the 16x16 texels' top left (tx, ty), and
--- whether it is a decal over water (laid just off the surface, never on the relief).
function Trees.groundArt(sec, m, part)
  if part == Trees.SMALL or part == Trees.GRASS then
    local _, _, tx, ty = smallArt(sec, m, part)
    return tx, ty, false
  end
  if part == Trees.HUGE then
    local slice, art = hugeSlice(sec, m)
    return art.groundX + art.margin + slice, art.groundY, false
  end
  if Trees.kanto then
    local col, row, _, k = Trees.partCell(part)
    local art = Trees.species[k].art
    return art.groundX + col * 16, art.groundY + row * 16, false
  end
  local art = largeArt(sec, m)
  return art.groundX + (part % 2) * 16, art.groundY + math.floor(part / 2) * 16, art.decal == true
end

-- ── Hoenn's art off the cartridge ──
-- The pieces of the art whose pixels could not be read as they should be (Trees.gameArt): { { x,
-- y, w, h } } in atlas texels; nil or empty: all read
Trees.missing = nil
local function missingIn(x, y, w, h)
  for _, r in ipairs(Trees.missing) do
    if x < r[1] + r[3] and r[1] < x + w and y < r[2] + r[4] and r[2] < y + h then return true end
  end
  return false
end
-- whether the art a part stands with is all read: its cell's ground and its crown
function artRead(sec, m, part)
  local tx, ty = Trees.groundArt(sec, m, part)
  if missingIn(tx, ty, 16, 16) then return false end
  if part == Trees.SMALL or part == Trees.GRASS then
    local cx, cy = smallArt(sec, m, part)
    return not missingIn(cx, cy, 16, 32)
  end
  if part == Trees.HUGE then
    local _, art = hugeSlice(sec, m)
    return not missingIn(art.crownX, art.crownY, 48, art.rows)
  end
  local art = largeArt(sec, m)
  local tip = art.tip or 0
  return not missingIn(art.crownX, art.crownY - tip, 32, 2 * art.rowPx + tip)
end

--- Hoenn's tree art: what tools/pack_trees.py took from the game's own drawing, read off the
--- player's tiles into the atlas. D: src/scene/trees_game.lua's table; pick(x, y) -> the entry
--- an atlas texel is read from (0: none, the shipped art's own); readerOf(sec) -> read(mid,
--- layer, x, y) -> r, g, b, a (0..1; nil where the tileset has none) for a secondary tileset's
--- pair, or nil (not found); set(x, y, r, g, b, a) writes a texel. A piece whose pixels do not
--- sum to its checksum (a hack's tiles) is left as shipped and listed in Trees.missing: its trees
--- are not stood up (Trees.part). With opts.whole (Ruby's and Sapphire's: the same trees on the
--- same metatiles, drawn a little apart) such a piece is read whole instead, as Kanto's trees
--- are: each texel the game's own at its place, and the upper layer's outline the game's - its
--- clear pixels clear, and where the port's art is clear (opts.alpha(x, y), the shipped texel's
--- alpha) the upper layer of a block the piece reads drawn whole. A metatile the game lacks draws
--- nothing on the upper layer; on the lower, the piece's ground on its lattice is read from the
--- metatile supplying most of it (none such: the piece is left out). Returns the pieces read,
--- and of them those read whole.
function Trees.gameArt(D, pick, readerOf, set, opts)
  local floor = math.floor
  local function c5(v) return floor(floor(v * 255 + 0.5) / 8) end
  local readers = {}
  local function readerFor(E)
    local read = readers[E[1]]
    if read == nil then
      read = readerOf(E[1]) or false
      readers[E[1]] = read
    end
    return read
  end
  local whole = opts and opts.whole and opts.alpha
  -- (a recolouring, read whole, of a colour it does not list: the nearest it lists)
  local function recolour(name, c)
    local T = D.recolour and D.recolour[name]
    if not T then return nil end
    if T[c] or not whole then return T[c] end
    local r, g, b = floor(c / 1024), floor(c / 32) % 32, c % 32
    local best, bd
    for key in pairs(T) do
      local d = (floor(key / 1024) - r) ^ 2 + (floor(key / 32) % 32 - g) ^ 2 + (key % 32 - b) ^ 2
      if not bd or d < bd or (d == bd and key < best) then best, bd = key, d end
    end
    return best and T[best]
  end
  local xs, ys, cs, as = {}, {}, {}, {}
  -- a piece read whole into xs.. (k texels); nil where a tile it reads is not the game's
  local function readWhole(x0, y0, w, h)
    local k = 0
    -- (the upper layers' blocks it reads: [entry] = { [block] = true })
    local blocks, uppers = {}, {}
    local function take(x, y, E, r, g, b, a)
      k = k + 1
      xs[k], ys[k] = x, y
      if (a or 1) <= 0.5 then cs[k], as[k] = 0, 0; return true end
      local c = c5(r) * 1024 + c5(g) * 32 + c5(b)
      if E[6] then c = recolour(E[6], c) end
      if not c then return false end
      cs[k], as[k] = c, 1
      return true
    end
    -- (a lower layer's texel whose metatile the game lacks: the piece's ground on its lattice -
    -- the packer's ground is one metatile tiled across the piece - read from the metatile that
    -- supplies most of it: [lattice] = { [entry] = texels })
    local supply, lacking = {}, {}
    local function blockOf(_, _, E)
      return E[4] % 16 * 16 + E[5] % 16
    end
    for y = y0, y0 + h - 1 do
      for x = x0, x0 + w - 1 do
        local e = pick(x, y)
        local E = e > 0 and D.entries[e]
        if E then
          local read = readerFor(E)
          local r, g, b, a
          if read then r, g, b, a = read(E[2], E[3], (x - E[4]) % 16, (y - E[5]) % 16) end
          if E[3] == 1 then
            local B = blocks[e]
            if not B then B = {}; blocks[e] = B; uppers[#uppers + 1] = e end
            B[floor((x - E[4]) / 16) * 4096 + floor((y - E[5]) / 16)] = true
            -- (the upper layer of a metatile it lacks: nothing drawn there)
            if not r then r, g, b, a = 0, 0, 0, 0 end
          elseif r then
            local key = blockOf(x, y, E)
            local S = supply[key]
            if not S then S = {}; supply[key] = S end
            S[e] = (S[e] or 0) + 1
          end
          if r then
            if not take(x, y, E, r, g, b, a) then return nil end
          else
            lacking[#lacking + 1] = { x, y, E }
          end
        end
      end
    end
    for _, t in ipairs(lacking) do
      local x, y, E = t[1], t[2], t[3]
      local S, best, most = supply[blockOf(x, y, E)], nil, 0
      for e, count in pairs(S or {}) do
        if count > most or (count == most and e < best) then best, most = e, count end
      end
      local F = best and D.entries[best]
      if not F then return nil end
      local r, g, b, a = readerFor(F)(F[2], 0, (x - F[4]) % 16, (y - F[5]) % 16)
      if not (r and take(x, y, F, r, g, b, a)) then return nil end
    end
    for y = y0, y0 + h - 1 do
      for x = x0, x0 + w - 1 do
        if pick(x, y) == 0 and whole(x, y) <= 0.5 then
          for _, e in ipairs(uppers) do
            local E = D.entries[e]
            if blocks[e][floor((x - E[4]) / 16) * 4096 + floor((y - E[5]) / 16)] then
              local read = readerFor(E)
              local r, g, b, a
              if read then r, g, b, a = read(E[2], 1, (x - E[4]) % 16, (y - E[5]) % 16) end
              if r and (a or 1) > 0.5 then
                if not take(x, y, E, r, g, b, a) then return nil end
                break
              end
            end
          end
        end
      end
    end
    return k
  end
  local missing, n, nWhole = {}, 0, 0
  for _, p in ipairs(D.pieces) do
    local x0, y0, w, h = p[1], p[2], p[3], p[4]
    local sum, k, ok = 0, 0, true
    for y = y0, y0 + h - 1 do
      for x = x0, x0 + w - 1 do
        local e = pick(x, y)
        if e > 0 then
          local E = D.entries[e]
          local read = E and readerFor(E)
          local r, g, b, a
          if read then r, g, b, a = read(E[2], E[3], (x - E[4]) % 16, (y - E[5]) % 16) end
          if not r or (a or 1) <= 0.5 then ok = false; break end
          local c = c5(r) * 1024 + c5(g) * 32 + c5(b)
          sum = (sum * 31 + c + 1) % 2147483647
          if E[6] then
            c = D.recolour[E[6]] and D.recolour[E[6]][c]
            if not c then ok = false; break end
          end
          k = k + 1
          xs[k], ys[k], cs[k], as[k] = x, y, c, 1
        end
      end
      if not ok then break end
    end
    ok = ok and sum == p[5]
    if not ok and whole then
      k = readWhole(x0, y0, w, h)
      if k then ok, nWhole = true, nWhole + 1 end
    end
    if ok then
      n = n + 1
      for i = 1, k do
        local c = cs[i]
        set(xs[i], ys[i], floor(c / 1024) / 31, floor(c / 32) % 32 / 31, c % 32 / 31, as[i])
      end
    else
      missing[#missing + 1] = { x0, y0, w, h }
    end
  end
  Trees.missing = missing
  return n, nWhole
end

-- ── tall grass's tufts (voxel_tree.c kTufts, voxel_atlas.c TuftClear) ──
-- Tall grass (the General's 00D, Lavaridge's on Jagged Pass's soil, and the ash-covered grass of
-- Route 113 and Jagged Pass, drawn as the General's) lays the ground it grows on (its floor), and
-- over it the tile's own drawing on one low card, less its ground: the tile read off the
-- player's tiles whole (Trees.tuftArt), into the atlas at TUFT_SPOTS.
local TUFTS = {
  { nil, 0x00D, 0x001 },               -- (nil: the General's own, on every map of it)
  { "lavaridge", 0x206, 0x271 },       -- Jagged Pass: on its soil
  { "fallarbor", 0x20A, 0x218 },       -- the ash-covered grass: Route 113's on its ash,
  { "lavaridge", 0x207, 0x271 },       -- Jagged Pass's on its soil
}
-- the General's tall grass and the grass it grows on: what every tuft's outline is read from
local TUFT_SHAPE, TUFT_SHAPE_FLOOR = 0x00D, 0x001
local TUFT_SPOTS = { { 96, 160 }, { 112, 160 }, { 96, 176 }, { 112, 176 } }
-- the card's height at its north edge, tiles: 6 px
Trees.TUFT_HEIGHT = 0.375
-- [i] = true where tuft i's art was read (Trees.tuftArt); nil: none
Trees.tufts = nil

--- The tuft a cell's ground metatile m (groundMetatile's) is, and its floor: the metatile laid
--- under it; nil for any other, or one whose art was not read.
function Trees.tuft(sec, m)
  if Trees.kanto or not Trees.tufts then return nil end
  for i, t in ipairs(TUFTS) do
    if t[2] == m and (t[1] == nil or t[1] == sec) and Trees.tufts[i] then return i, t[3] end
  end
  return nil
end

--- Read the tufts into the atlas: readerOf(sec) -> read(mid, layer, x, y) -> r, g, b, a, or nil,
--- as Trees.gameArt's (the General's own off Petalburg's pair); set(x, y, r, g, b, a). Each is
--- the tile composed (its upper layer over its lower), the ground it grows on clear: what is
--- reached from the tile's edge through the colours of the General's grass (TuftClear - the
--- leaves' highlights are one of those too, but closed in by their outline). Nothing is clear
--- where the pair has neither tile. Sets Trees.tufts; returns the tufts read.
function Trees.tuftArt(readerOf, set)
  local floor = math.floor
  local function c5(v) return floor(floor(v * 255 + 0.5) / 8) end
  local readers = {}
  local function composite(read, mid)
    local px = {}
    for i = 0, 255 do
      local x, y = i % 16, floor(i / 16)
      local r, g, b, a = read(mid, 1, x, y)
      if not (r and (a or 1) > 0.5) then r, g, b, a = read(mid, 0, x, y) end
      if not (r and (a or 1) > 0.5) then return nil end
      px[i] = c5(r) * 1024 + c5(g) * 32 + c5(b)
    end
    return px
  end
  local function clearOf(read)
    local shape, ground = composite(read, TUFT_SHAPE), composite(read, TUFT_SHAPE_FLOOR)
    local clear = {}
    if not (shape and ground) then return clear end
    local grass = {}
    for i = 0, 255 do grass[ground[i]] = true end
    -- (from the tile's edge; a pixel is queued once)
    local stack, queued = {}, {}
    for i = 0, 255 do
      local x, y = i % 16, floor(i / 16)
      if x == 0 or x == 15 or y == 0 or y == 15 then stack[#stack + 1] = i; queued[i] = true end
    end
    while #stack > 0 do
      local at = stack[#stack]
      stack[#stack] = nil
      if grass[shape[at]] then
        clear[at] = true
        local x, y = at % 16, floor(at / 16)
        for _, s in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
          local nx, ny = x + s[1], y + s[2]
          local k = ny * 16 + nx
          if nx >= 0 and nx < 16 and ny >= 0 and ny < 16 and not queued[k] then
            queued[k] = true
            stack[#stack + 1] = k
          end
        end
      end
    end
    return clear
  end
  local read, n = {}, 0
  for i, t in ipairs(TUFTS) do
    local sec = t[1] or "petalburg"
    local rd = readers[sec]
    if rd == nil then
      rd = readerOf(sec) or false
      readers[sec] = rd
    end
    local px = rd and composite(rd, t[2])
    if px then
      local clear = clearOf(rd)
      local sx, sy = TUFT_SPOTS[i][1], TUFT_SPOTS[i][2]
      for k = 0, 255 do
        local c = px[k]
        set(sx + k % 16, sy + floor(k / 16), floor(c / 1024) / 31, floor(c / 32) % 32 / 31, c % 32 / 31,
            clear[k] and 0 or 1)
      end
      read[i] = true
      n = n + 1
    end
  end
  Trees.tufts = read
  return n
end

--- Emit tuft i's card at (x, y) (map cells), on the ground laid under it (EmitTufts): stood up
--- TUFT_HEIGHT at its north edge, its foot the cell's south edge; leant as the ground it stands
--- on (src/scene/relief.lua's LEAN, 1: its top straight over the north edge), so seen as the
--- map is drawn the tile is the tile it was.
function Trees.tuftCard(put, i, x, y)
  local s = TUFT_SPOTS[i]
  local h = Trees.TUFT_HEIGHT
  put({ x, h, y }, { x + 1, h, y }, { x + 1, 0, y + 1 }, { x, 0, y + 1 },
      s[1], s[2], s[1] + 16, s[2] + 16, "card")
end

--- Emit a tree part's cell at (x, y) (map cells). partAt(x, y) -> the tree part of another cell
--- of the same map, or nil (for the crown's other row); false outside this map (and a second
--- value, true, outside the scene's window). o: { rock (it stands against rock or
--- higher ground: AgainstRock), noGround (the relief lays its ground: on the rock of a band, or
--- on a one-level slope), mark (the cell's workshop mark, src/scene/tune.lua: its settings, or
--- hide: its ground alone) }, or nil.
function Trees.emit(put, sec, m, x, y, part, partAt, o)
  o = o or {}
  if Trees.kanto and part ~= Trees.SMALL and part ~= Trees.GRASS then
    -- Kanto's: each cell lays its row's ground (the shadow flat), and the tree stands once, from
    -- its crown row's west cell (or its trunk row's: a crown row drawn over by something else, or
    -- past the scene's window)
    local col, row, w, k = Trees.partCell(part)
    local S = Trees.species[k]
    local art = S.art
    -- (a forest's trunk row drawn where no crown row is over it - the top of its stack, where the
    -- next tree's tip is drawn alike - is that tip: its ground, and no tree)
    local above, outside
    if row == 1 then above, outside = partAt(x, y - 1) end
    local tipOnly = k > 0 and row == 1 and above == nil and outside ~= true and S.tipToo and S.tipToo[m]
    if not o.noGround then
      local u0, v0 = art.groundX + col * 16, art.groundY + (tipOnly and -1 or row) * 16
      ground(put, x, y, u0, v0, u0 + 16, v0 + 16, 0)
    end
    if o.mark and o.mark.hide then return end
    if tipOnly then return end
    if col == 0 and (row == 0 or above == nil or outside == true) then
      Trees.kantoTree(put, x, (row == 0 and y or y - 1) - (S.rows or 3) + 2, k)
    end
    return
  end
  if part == Trees.SMALL or part == Trees.GRASS then
    smallCell(put, sec, m, x, y, part, o)
    return
  end
  if part == Trees.HUGE then
    hugeCell(put, sec, m, x, y, o)
    return
  end
  local mark = o.mark
  local art = largeArt(sec, m)
  local col, row = part % 2, math.floor(part / 2)
  local u0, v0 = art.groundX + col * 16, art.groundY + row * 16
  -- over the water: its roots and shadow just off the surface
  if art.decal then
    ground(put, x, y, u0, v0, u0 + 16, v0 + 16, 0.02)
  elseif not o.noGround then
    ground(put, x, y, u0, v0, u0 + 16, v0 + 16, 0)
  end
  -- (only a secondary tileset's 2x2 tree stands up steeper; its crown row's card stands at its trunk
  -- row's lift, o.crownDy over the cell's own, so a crown over a terrace's edge is not split)
  local own = not Trees.kanto and m >= SECONDARY and ownLarge(sec, m) ~= nil
  local steep = o.rock and Trees.secondaryLarge(sec, m)
  if mark and mark.hide then return end
  local cput = put
  local dy = o.crownDy
  if dy and dy ~= 0 then
    cput = function(a, b, c, d, ...)
      local function up(p) return { p[1], p[2] + dy, p[3] + dy } end
      return put(up(a), up(b), up(c), up(d), ...)
    end
  end
  crownCard(cput, art, x, y, col, row, steep, mark)
  -- the crown's other row, when that row's cell is something else drawn over the tree (a General
  -- tree's only inside its own map: across the edge the next map's cells answer; a tileset's own
  -- tree's always, as its crown row is never a part)
  local other = row == 0 and y + 1 or y - 1
  local partner = row == 0 and part + 2 or part - 2
  local otherPart = partAt(x, other)     -- a part, nil (none), or false (outside this map)
  if otherPart == partner then return end
  if not own and otherPart == false then return end
  crownCard(cput, art, x, other, col, 1 - row, steep, mark)
end

-- ── Kanto's tree as its own model ─────────────────────────────────────────
-- Built off its drawing as the rooms' pieces are (src/scene/models/interiors.lua): every texel of
-- it stands where the GBA's 45-degree view puts it, so seen from there the tree is its drawing.
-- In texels of the alone tree from its tip row's top (32 x 48; x east, v the drawing's row, y up,
-- z south, v = z - y):
--   * the crown is turned about the axis (axis, depth), squashed to `squash` of its width in depth:
--     `radius` wide at its skirt, which stands so its front edge is drawn at row `skirt`, rising to
--     its tip at row `tip`, as wide at each height as the drawn crown is on the row its side is
--     drawn on (its outline the drawing's). Its front is cut into quads by the drawing's columns and rows, each
--     corner the point of the cone (or, past its outline, of the plane through its axis; under its
--     skirt, of the skirt's edge straight down) that the view puts there, its texels the drawing's:
--     the tip and crown rows' upper layers, and of the trunk row what the cone covers;
--   * the trunk is a card upright at its drawn foot (its front), from the ground into the cone, its texels the
--     trunk's colours (the game's `trunk`), carried up each column where the cone hides it;
--   * the ground under each row is that row's lower layer: the trunk row's with what the cone and
--     the trunk cover taken off it: behind the tree's foot the shadow's drawn front turned about
--     that row (its back, as round as its front), else the first of the ground below it in its
--     column (the shadow, laid flat); under the leaves of the rows above, the tip row's grass.
-- the crown's half-width on each row of the drawing (Trees.kantoArt), its outline's
Trees.KANTO_PROFILE = nil
local function coneOf(k)
  local S = Trees.species and Trees.species[k or 0]
  local c = S and S.cone
  if not c then return nil end
  -- (the game's workshop settings: the crown's depth and where the tree stands, Tune.DEFS.trees)
  local t = Trees.tune
  -- (the profile's rows: the tip and crown rows', and a crest row's)
  local last = 16 * ((S.rows or 3) - 1) - 1
  local C = { ax = c.axis, cz = c.depth + (t and t.stand or 0), s = c.squash * (t and t.depth or 1), R0 = c.radius,
              w = S.profile, last = last }
  -- (read off the drawing, the skirt is as wide as the crown's widest row: the radius meets it)
  if C.w and C.w[last] then C.R0 = C.w[last] end
  C.h0 = C.cz + C.s * C.R0 - c.skirt
  C.top = C.cz - c.tip
  C.lid = c.lid
  if c.solid then
    -- (a solid crown, `cone.solid`: a closed ellipsoid about (axis, yc, depth), R0 wide, s * R0
    -- deep and b tall, seen at 45 degrees from its top (drawn at row `tip`) to its front's lowest
    -- (row `skirt`): b + sqrt(Rz^2 + b^2) rows)
    local L = c.skirt - c.tip
    local Rz = C.s * C.R0
    local b = math.max(4, (L * L - Rz * Rz) / (2 * L))
    C.solid, C.Rz, C.b = true, Rz, b
    C.yc = C.cz - c.tip - b
    C.h0, C.top = C.yc - b, C.yc + b
  end
  return C
end
Trees.kantoCone = coneOf
-- (its side, seen at 45 degrees, is drawn on the row cz - y: the radius there is the drawn
-- crown's half-width on that row, or a straight cone's without the drawing)
local function coneRadius(C, y)
  if y <= C.h0 then return C.R0 end
  if y >= C.top then return 0 end
  local w = C.w
  if w then
    local v = C.cz - y - 0.5
    -- (above the drawing's top row - a dome's top, seen from above - closing to its apex)
    if v < 0 then return math.min(C.R0, (w[0] or 0) * (C.top - y) / math.max(1e-6, C.top - (C.cz - 0.5))) end
    -- (past the profile's rows - a tree stood further south: the workshop's stand - its widest)
    if v >= C.last then return C.R0 end
    local v0 = math.floor(v)
    local a, b = w[v0] or 0, w[v0 + 1] or C.R0
    return math.min(C.R0, a + (b - a) * (v - v0))
  end
  return C.R0 * (C.top - y) / (C.top - C.h0)
end
--- The point of the crown's front the 45-degree view draws at (x, v): y, z (texels), and whether
--- it is on the cone (not under its skirt nor past its outline).
function Trees.kantoFront(C, x, v)
  local dx = x - C.ax
  if C.solid then
    -- (the ellipsoid's nearest point on the line y = t, z = v + t, else the axis' plane)
    local k = 1 - (dx / C.R0) ^ 2
    local ib, iz = 1 / (C.b * C.b), 1 / (C.Rz * C.Rz)
    local A = ib + iz
    local B = -2 * C.yc * ib + 2 * (v - C.cz) * iz
    local K = C.yc * C.yc * ib + (v - C.cz) ^ 2 * iz - k
    local disc = B * B - 4 * A * K
    if k <= 0 or disc < 0 then return C.cz - v, C.cz, false end
    local y = (-B + math.sqrt(disc)) / (2 * A)
    return y, v + y, true
  end
  local function at(y)
    local R = coneRadius(C, y)
    local d = R * R - dx * dx
    return C.cz + (d > 0 and C.s * math.sqrt(d) or 0), d
  end
  -- (z - y falls as y rises: the one y it is v)
  local lo, hi = -64, 192
  for _ = 1, 32 do
    local mid = (lo + hi) / 2
    if at(mid) - mid > v then lo = mid else hi = mid end
  end
  local y = (lo + hi) / 2
  local z, d = at(y)
  return y, z, y >= C.h0 - 1e-6 and y <= C.top and d >= 0
end

-- the art's places: the crown's texels at (0, 0), the ground's at (32, 0), the trunk's at (64, 0)
local KANTO_TRUNK_X = 64
-- the crown's quads (Trees.kantoArt: those holding a texel of it) and the trunk's card, in texels
Trees.KANTO_QUADS = nil
Trees.KANTO_TRUNK = nil
local QUAD_W, QUAD_H = 4, 3
-- A tree further than `from` tiles from the battle (Trees.detailAt, its middle's distance) has its
-- crown in quads `scale` times as big: the same art and outline, its bulge in fewer steps. Kanto's
-- maps lie in thick forest borders - hundreds of trees in a battle's window, most far off in
-- the haze - each a hundred quads at full detail, each corner lit: a phone took seconds to
-- build them.
Trees.DETAIL = { { from = 8, scale = 2 }, { from = 16, scale = 4 } }
-- (the battle's middle, in map cells, while a scene is built: nil, every tree in full)
Trees.detailAt = nil

--- A tree of species k (0 or nil: the General tree) standing with the top left of its tip row at
--- the cell (x, z) (map cells).
function Trees.kantoTree(put, x, z, k)
  k = k or 0
  local S = Trees.species and Trees.species[k]
  local C = coneOf(k)
  if not (S and C) then return end
  local art = S.art
  local W, H = S.w * 16, 16 * (S.rows or 3)
  local function P(u, v)
    local y, zz = Trees.kantoFront(C, u, v)
    return { x + u / 16, y / 16, z + zz / 16 }
  end
  if C.solid then
    Trees.solidTree(put, x, z, S, C)
    return
  end
  local quads, lidQuads = S.quads, S.lidQuads
  local at = Trees.detailAt
  if at and S.detail then
    local dx, dz = x + W / 32 - at[1], z + H / 32 - at[2]
    local d2 = dx * dx + dz * dz
    for i = #Trees.DETAIL, 1, -1 do
      local f = Trees.DETAIL[i].from
      if d2 > f * f and S.detail[i] then
        quads, lidQuads = S.detail[i].quads, S.detail[i].lidQuads
        break
      end
    end
  end
  if not quads then
    quads = {}
    for v = 0, H - 1, QUAD_H do
      for u = 0, W - 1, QUAD_W do quads[#quads + 1] = { u, v, u + QUAD_W, math.min(H, v + QUAD_H) } end
    end
  end
  local tx, ty = art.texX, art.texY
  for _, q in ipairs(quads) do
    put(P(q[1], q[2]), P(q[3], q[2]), P(q[3], q[4]), P(q[1], q[4]), tx + q[1], ty + q[2], tx + q[3], ty + q[4], "card")
  end
  -- (a dome's lid, `cone.lid` texels up: the crown's texels laid level there, each where the
  -- 45-degree view draws it, so it hides behind the front there and closes the crown seen from
  -- above; only the quads whose front stands at least that high)
  local lid = C.lid
  if lid and lidQuads then
    local function L(u, v) return { x + u / 16, lid / 16, z + (v + lid) / 16 } end
    for _, q in ipairs(lidQuads) do
      put(L(q[1], q[2]), L(q[3], q[2]), L(q[3], q[4]), L(q[1], q[4]), tx + q[1], ty + q[2], tx + q[3], ty + q[4], "card")
    end
  end
  local tr = S.trunkCard
  if tr then
    -- (upright at its foot, from the ground into the cone)
    local y1 = tr.foot - tr.top
    local zz = z + tr.foot / 16
    put({ x + tr.x0 / 16, y1 / 16, zz }, { x + tr.x1 / 16, y1 / 16, zz },
        { x + tr.x1 / 16, 0, zz }, { x + tr.x0 / 16, 0, zz },
        art.trunkX + tr.x0, ty + tr.top, art.trunkX + tr.x1, ty + tr.foot, "card")
  end
end

-- A solid crown's mesh: SOLID_RING quads round, SOLID_BANDS from its foot to its top.
Trees.SOLID_RING, Trees.SOLID_BANDS = 24, 12

--- A species with a solid crown (`cone.solid`): the crown a closed ellipsoid (Trees.kantoCone),
--- each point of it showing the texel the 45-degree view draws there - its front as seen, its
--- back as its front mirrored (v = depth + |z - depth| - y) - so from the GBA's view it is the
--- drawing and from anywhere else a round crown; the trunk a box of its card's texels, as deep as
--- it is from the axis to its drawn foot, up into the crown.
function Trees.solidTree(put, x, z, S, C)
  local art = S.art
  local tx, ty = art.texX, art.texY
  local N, M = Trees.SOLID_RING, Trees.SOLID_BANDS
  local cos, sin, pi, abs = math.cos, math.sin, math.pi, math.abs
  -- (each corner in texels and its texel: x east, y up, z south)
  local ring = {}
  for j = 0, M do
    local phi = -pi / 2 + pi * j / M
    local row = {}
    for i = 0, N do
      local th = 2 * pi * i / N
      local px = C.ax + C.R0 * cos(phi) * cos(th)
      local py = C.yc + C.b * sin(phi)
      local pz = C.cz + C.Rz * cos(phi) * sin(th)
      row[i] = { px, py, pz, px, C.cz + abs(pz - C.cz) - py }
    end
    ring[j] = row
  end
  local function W(p) return { x + p[1] / 16, p[2] / 16, z + p[3] / 16 } end
  for j = 0, M - 1 do
    for i = 0, N - 1 do
      local a, b, c, d = ring[j + 1][i], ring[j + 1][i + 1], ring[j][i + 1], ring[j][i]
      -- (the quad's texels: its corners' along each side)
      local u0, u1 = (a[4] + d[4]) / 2, (b[4] + c[4]) / 2
      local v0, v1 = (a[5] + b[5]) / 2, (c[5] + d[5]) / 2
      put(W(a), W(b), W(c), W(d), tx + u0, ty + v0, tx + u1, ty + v1, "card")
    end
  end
  local tr = S.trunkCard
  if tr then
    local y1 = (tr.foot - tr.top) / 16
    local x0, x1 = x + tr.x0 / 16, x + tr.x1 / 16
    local zf = z + tr.foot / 16
    local zb = z + math.min(tr.foot - 1, 2 * C.cz - tr.foot) / 16
    local u0, u1, v0, v1 = art.trunkX + tr.x0, art.trunkX + tr.x1, ty + tr.top, ty + tr.foot
    put({ x0, y1, zf }, { x1, y1, zf }, { x1, 0, zf }, { x0, 0, zf }, u0, v0, u1, v1, "card")
    put({ x1, y1, zb }, { x0, y1, zb }, { x0, 0, zb }, { x1, 0, zb }, u0, v0, u1, v1, "card")
    put({ x0, y1, zb }, { x0, y1, zf }, { x0, 0, zf }, { x0, 0, zb }, u0, v0, u1, v1, "card")
    put({ x1, y1, zf }, { x1, y1, zb }, { x1, 0, zb }, { x1, 0, zf }, u0, v0, u1, v1, "card")
  end
end

--- Kanto's tree art (Trees.KANTO_W x KANTO_H), read off the player's own tiles: px(mid, layer, x, y)
--- -> r, g, b, a (0-1; nil or a < 0.5 where that layer draws nothing), set(x, y, r, g, b, a).
--- Read off the tree alone on grass (Trees.kanto.alone), as above; sets Trees.KANTO_QUADS and
--- KANTO_TRUNK. Returns the number of crown texels (0: nothing read).
function Trees.kantoArt(px, set, k)
  k = k or 0
  local K = Trees.species and Trees.species[k]
  local A = K and K.alone
  local C = coneOf(k)
  if not (A and A.tip and A.crown and A.trunk and C) then return 0 end
  local art = K.art
  local rows = rowsOf(A)
  local W, H = K.w * 16, 16 * #rows
  local tx, ty, gx, trX = art.texX, art.texY, art.groundTexX, art.trunkX
  -- (each texel at its place in the atlas: the trunk's only where its card's room is)
  local function put(x0, x, v, r, g, b, a)
    if x0 == trX and (x < (k == 0 and 0 or art.trunkMin or 16) or trX + x >= Trees.KANTO_W) then return end
    set(x0 + x, ty + v, r, g, b, a)
  end
  -- (colours told apart as the GBA draws them, 5 bits a channel: readers widen them to 8 bits
  -- their own ways)
  local function key(r, g, b)
    return math.floor(r * 31 + 0.5) * 1024 + math.floor(g * 31 + 0.5) * 32 + math.floor(b * 31 + 0.5)
  end
  local trunkColour = {}
  for _, c in ipairs(K.trunk or {}) do
    trunkColour[key(math.floor(c / 65536) / 255, math.floor(c / 256) % 256 / 255, c % 256 / 255)] = true
  end
  local function layer(x, v, l)
    local m = rows[math.floor(v / 16) + 1][math.floor(x / 16) + 1]
    local r, g, b, a = px(m, l, x % 16, v % 16)
    if r and (l == 0 or (a and a >= 0.5)) then return r, g, b end
  end
  -- (a species that draws its tree whole on the upper layer, its grass and its shadow too: those
  -- colours there are ground, not leaves - its `groundColours`)
  local groundColour = {}
  for _, c in ipairs(K.groundColours or {}) do
    groundColour[key(math.floor(c / 65536) / 255, math.floor(c / 256) % 256 / 255, c % 256 / 255)] = true
  end
  -- (a species whose leaves the game draws under the player too - its metatiles' layer type -
  -- takes them off either layer: what is drawn, less its ground's colours; `leavesBelow`)
  local function leaf(x, v)
    local r, g, b = layer(x, v, 1)
    if not r and K.leavesBelow then r, g, b = layer(x, v, 0) end
    if r and not groundColour[key(r, g, b)] then return r, g, b end
  end
  -- (what is drawn there, the upper layer over the lower)
  local function drawn(x, v)
    local r, g, b = layer(x, v, 1)
    if r then return r, g, b end
    return layer(x, v, 0)
  end
  -- the rows read as the trunk row is (what is drawn: the trunk, the cone's cover or the ground):
  -- the trunk row's, and any under the skirt's front edge
  local low = math.min(H - 16, math.floor(K.cone.skirt or (H - 1)) + 1)
  -- the crown's outline: its half-width on each row of the tip and crown rows (and a crest row's;
  -- never narrowing down the drawing)
  local w, widest = {}, 0
  for v = 0, H - 17 do
    for x = 0, W - 1 do
      if v < low and leaf(x, v) then widest = math.max(widest, math.abs(x + 0.5 - C.ax) + 0.5) end
    end
    w[v] = widest
  end
  K.profile = w
  if k == 0 then Trees.KANTO_PROFILE = w end
  C = coneOf(k)
  local crown, n = {}, 0
  local covered, trunk = {}, {}
  -- (the trunk's columns: those its colours reach down into the lower half of it - a fork's
  -- branches, drawn only under the crown, are not the trunk's card: seen from behind they would
  -- stand a board; they lie with the ground)
  local trunkCol = {}
  do
    local lowest, top, foot = {}, math.huge, -math.huge
    for v = low, H - 1 do
      for x = 0, W - 1 do
        local lr, lg, lb = drawn(x, v)
        if lr and trunkColour[key(lr, lg, lb)] then
          lowest[x] = v; top, foot = math.min(top, v), math.max(foot, v + 1)
        end
      end
    end
    for x, v in pairs(lowest) do if v >= (top + foot) / 2 then trunkCol[x] = true end end
  end
  local tx0, tx1, ttop, tfoot = math.huge, -math.huge, math.huge, -math.huge
  for v = 0, H - 1 do
    for x = 0, W - 1 do
      if v < low then
        local r, g, b = leaf(x, v)
        if r then crown[v * W + x] = { r, g, b } end
      else
        local lr, lg, lb = drawn(x, v)
        if lr and trunkCol[x] and trunkColour[key(lr, lg, lb)] then
          trunk[v * W + x] = { lr, lg, lb }
          tx0, tx1, ttop, tfoot = math.min(tx0, x), math.max(tx1, x + 1), math.min(ttop, v), math.max(tfoot, v + 1)
        elseif lr and (select(3, Trees.kantoFront(C, x + 0.5, v + 0.5)) or (C.solid and leaf(x, v))) then
          -- (what the crown covers, or - a solid crown's - its leaves drawn past it: not ground)
          crown[v * W + x] = { lr, lg, lb }
          covered[v * W + x] = true
        end
      end
    end
  end
  for i, c in pairs(crown) do put(tx, i % W, math.floor(i / W), c[1], c[2], c[3], 1); n = n + 1 end
  if C.solid then
    -- (a solid crown shows a texel at every point of it: the rows over the skirt filled out, each
    -- empty texel the nearest leaf's)
    local fill, frontier = {}, {}
    for i, c in pairs(crown) do fill[i] = c; frontier[#frontier + 1] = i end
    while #frontier > 0 do
      local nextF = {}
      for _, i in ipairs(frontier) do
        local x0, v0 = i % W, math.floor(i / W)
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
          local xx, vv = x0 + d[1], v0 + d[2]
          local j = vv * W + xx
          if xx >= 0 and xx < W and vv >= 0 and vv < low and not fill[j] then
            fill[j] = fill[i]; nextF[#nextF + 1] = j
            put(tx, xx, vv, fill[i][1], fill[i][2], fill[i][3], 1)
          end
        end
      end
      frontier = nextF
    end
  end
  -- the ground: each row's lower layer, the trunk row's with the cone and the trunk taken off it;
  -- under the tip and crown rows' leaves the grass the tip row draws there (a reader may give a
  -- crown row's lower layer with its leaves)
  -- (the shadow is an ellipse about where the tree stands: its back, hidden under the crown, is
  -- its drawn front turned about that row)
  local function bare(x, v)
    return v >= low and v <= H - 1 and not covered[v * W + x] and not trunk[v * W + x]
  end
  for x = 0, W - 1 do
    local fill
    for v = H - 1, 0, -1 do
      local r, g, b = drawn(x, v)
      if v < low and leaf(x, v) then
        -- (or the species' own grass, where its tip row's lower layer is something else: Four
        -- Island's sapling's tip is drawn over the fence)
        if K.leafGround then r, g, b = px(K.leafGround, 0, x % 16, v % 16) else r, g, b = layer(x, v % 16, 0) end
        -- (a solid crown's: the shadow's back, its drawn front turned about the tree's row)
        local mv = math.floor(2 * C.cz - v - 1 + 0.5)
        if C.solid and bare(x, mv) then r, g, b = drawn(x, mv) end
      end
      if v >= low and (covered[v * W + x] or trunk[v * W + x]) then
        local mv = math.floor(2 * C.cz - v - 1 + 0.5)
        if v < C.cz and bare(x, mv) then
          r, g, b = drawn(x, mv)
        elseif fill then
          r, g, b = fill[1], fill[2], fill[3]
        end
      elseif v >= low and r then
        fill = { r, g, b }
      end
      if r then put(gx, x, v, r, g, b, 1) end
    end
  end
  -- the trunk's card: its texels, carried up each column into the cone
  K.trunkCard = nil
  if k == 0 then Trees.KANTO_TRUNK = nil end
  if tx1 > tx0 then
    -- (it reaches 2 texels into the skirt)
    -- (a solid crown's: 4 texels into it)
    local top = math.floor(tfoot - C.h0 - (C.solid and 4 or 2))
    for x = tx0, tx1 - 1 do
      -- (the column's own topmost trunk texel, carried up)
      local colTop
      for v = low, H - 1 do if not colTop and trunk[v * W + x] then colTop = v end end
      for v = top, H - 1 do
        local c = trunk[v * W + x]
        if not c and colTop and v < colTop then
          if C.solid or select(3, Trees.kantoFront(C, x + 0.5, v + 0.5)) then
            -- (up the column where the cone hides it: seen at 45 degrees, nothing of it shows)
            c = trunk[colTop * W + x]
          else
            -- (between the skirt and the trunk's top: what is drawn there, the shade under the crown)
            local r, g, b = drawn(x, v)
            if r then c = { r, g, b } end
          end
        end
        if c and v < tfoot then put(trX, x, v, c[1], c[2], c[3], 1) end
      end
    end
    K.trunkCard = { x0 = tx0, x1 = tx1, top = top, foot = tfoot }
    if k == 0 then Trees.KANTO_TRUNK = K.trunkCard end
  end
  -- the crown's quads: those holding a texel of it, at each detail (Trees.DETAIL: QUAD_W x
  -- QUAD_H texels, then twice and four times as big for the trees further off); a lid's, those
  -- whose front stands at least as high as it
  local function quadsOf(qw, qh)
    local quads = {}
    for v = 0, H - 1, qh do
      for u = 0, W - 1, qw do
        local v1, u1 = math.min(H, v + qh), math.min(W, u + qw)
        local any = false
        for yy = v, v1 - 1 do
          for xx = u, u1 - 1 do if crown[yy * W + xx] then any = true end end
        end
        if any then quads[#quads + 1] = { u, v, u1, v1 } end
      end
    end
    return quads
  end
  local function lidOf(quads)
    if not C.lid then return nil end
    local lidQuads = {}
    for _, q in ipairs(quads) do
      local high = true
      for _, c in ipairs({ { q[1], q[2] }, { q[3], q[2] }, { q[3], q[4] }, { q[1], q[4] } }) do
        if Trees.kantoFront(C, c[1], c[2]) < C.lid then high = false end
      end
      if high then lidQuads[#lidQuads + 1] = q end
    end
    return lidQuads
  end
  local quads = quadsOf(QUAD_W, QUAD_H)
  K.quads = quads
  if k == 0 then Trees.KANTO_QUADS = quads end
  K.lidQuads = lidOf(quads)
  K.detail = {}
  for i, d in ipairs(Trees.DETAIL) do
    local q = quadsOf(QUAD_W * d.scale, QUAD_H * d.scale)
    K.detail[i] = { quads = q, lidQuads = lidOf(q) }
  end
  return n
end

return Trees
