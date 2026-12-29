-- The relief, built once a game in the background (Battle Scene: Overworld, and any later 3D
-- view of the overworld: nothing here knows of battles).
--
-- Emerald 3DS builds its relief offline (gen_voxel_relief.py, voxel_terraces.py, its hand marks)
-- and ships the result. WoobleView builds the same bytes in the game from the player's own
-- cartridge, the first time a game is played: the solver (src/scene/relief_solve.lua and parts),
-- the terraces (src/scene/relief_terraces.lua), the last passes (src/scene/relief_post.lua), run
-- in a coroutine a few milliseconds a frame while the player walks about, and the result kept in
-- the mod's cache (mod.cache: keyed by the game and a fingerprint of its map data, and this
-- pipeline's version), so every later session reads it in a frame.
--
-- Run.install(deps) hooks core.update. deps = { Relief, Post, WorldMaps, Terraces (the three
-- relief_terraces* modules, optional: without them only a cached relief is served), Caves
-- (src/scene/relief_caves.lua, optional), models(name)
-- -> { [Solve.K(x, y)] = true } the cells the building models own in a layout (or nil), fixes
-- (the hand marks' JSON text), cache
-- (mod.cache), hooks (mod.hooks), version (GameVersion-like: get() -> game id), readCache(rel)
-- (the engine cache's bytes at a path under its root, for the fingerprint), onReady(bytes), onFrame() (called every frame
-- first: the scene's model warm-up), log }.
--
--   Run.state() -> "idle" | "cached" | "running" | "ready" | "failed", detail
--   Run.start()    begin (or serve the cache) for the current game; no-op while running
--   Run.progress() how far a build has come, 0..1 (for the Build 3D Cache bar)
--   Run.clear()    the cached relief deleted, back to idle (Clear 3D Cache)
-- deps.wanted() (optional): whether to start at all - the frame hook starts the build only then
-- (the battle scene on).

return function(deps)
  local Relief, Post, WorldMaps, Terraces = deps.Relief, deps.Post, deps.WorldMaps, deps.Terraces
  local Run = { VERSION = 2, SLICE = 0.003, _ticks = 0, _phaseTicks = 0 }

  local state, detail = "idle", nil
  local co, clock
  local game, key, phases

  -- ── progress by the work done ────────────────────────────────────────
  -- The build makes the same ticks for the same map data on every device; what a tick costs differs
  -- by phase (a world tick does far more than an export one), so each phase's ticks are weighted by
  -- its cost. Measured in a whole Emerald build on a desktop (ms a tick; 117030 ticks, 87 s):
  Run.TICK_COST = { groups = 0.32, world = 1.96, export = 0.37, terraces = 1.61, finish = 1.05 }
  -- each phase's ticks in a whole build, by game (the build counts its own and keeps them beside the
  -- relief, `<key>.ticks`: other map data under the same game reads those instead)
  Run.TICKS = {
    emerald = { groups = 1279, world = 8602, export = 82887, terraces = 43214, finish = 419 },
    -- (FireRed's, measured the same way; LeafGreen draws the same maps)
    firered = { groups = 558, world = 5230, export = 45288, terraces = 13593, finish = 13401 },
    leafgreen = { groups = 558, world = 5230, export = 45288, terraces = 13593, finish = 13401 },
    -- (Ruby's and Sapphire's: Emerald's rules over their maps, measured the same way)
    ruby = { groups = 428, world = 6765, export = 65819, terraces = 21002, finish = 203 },
    sapphire = { groups = 428, world = 6765, export = 65819, terraces = 21002, finish = 203 },
  }
  -- the version of a game's own relief rules (its piece tables: src/scene/games/), in its cache key
  -- beside the map data's fingerprint, so a relief built by older rules is built again. Emerald's
  -- rules are Emerald 3DS's, its key as it always was
  -- (r11: the cells new building models own - the harbors' gantries, Two Island's stall, Trainer
  -- Tower - take the level south of them; r12: a cave's rims join their floor before its walls;
  -- r15: FireRed 3DS's relief over ours where it gives one, Run.borrow)
  -- (Ruby's and Sapphire's: Emerald's rules over their maps, kept where they draw Emerald's -
  -- src/scene/prints.lua - so their prints' version)
  Run.RULES = { firered = 15, leafgreen = 15, ruby = 2, sapphire = 2 }
  -- Hoenn's games: Emerald 3DS's rules (its terraces, sea ramps and hand marks) read their maps
  Run.HOENN = { emerald = true, ruby = true, sapphire = true }
  -- the phase a finished one leads to (src/scene/world_maps.lua and the pipeline below name them)
  local function nextBucket(name)
    if name == "groups" then return "world" end
    if name == "world" then return "export" end
    if name == "export" or name:find("^terraces:") then return "terraces" end
    return "finish"
  end
  local function bucketOf(name)
    if name == "groups" or name == "world" or name == "export" then return name end
    if name:find("^terraces:") then return "terraces" end
    return "finish"
  end
  local work = { done = 0, total = nil, bucket = "groups", ticks = {} }
  local function workOf(counts)
    if type(counts) ~= "table" then return nil end
    local w = 0
    for b, cost in pairs(Run.TICK_COST) do w = w + (tonumber(counts[b]) or 0) * cost end
    return w > 0 and w or nil
  end
  local function ticksKey() return key and (key:gsub("%.bin$", ".ticks")) or nil end
  local function readTicks()
    local k = ticksKey()
    local ok, text = pcall(function() return k and deps.cache and deps.cache:read(k) end)
    if not (ok and type(text) == "string") then return nil end
    local counts = {}
    for b, n in text:gmatch("(%a+)%s+(%d+)") do counts[b] = tonumber(n) end
    return next(counts) and counts or nil
  end
  local function writeTicks()
    local k = ticksKey()
    if not (k and deps.cache) then return end
    local lines = {}
    for b in pairs(Run.TICK_COST) do lines[#lines + 1] = ("%s %d"):format(b, work.ticks[b] or 0) end
    table.sort(lines)
    pcall(function() deps.cache:write(k, table.concat(lines, "\n")) end)
  end

  local function log(fmt, ...)
    if deps.log and deps.log.info then pcall(deps.log.info, deps.log, "[relief] " .. fmt, ...) end
  end

  -- FNV-1a over a string, 32 bits
  local function fnv(s, h)
    h = h or 2166136261
    for i = 1, #s do
      h = bit.bxor(h, s:byte(i))
      h = (h * 16777619) % 4294967296
    end
    return h
  end

  -- (the fingerprint read and hashed once a game: its map data does not change while it runs,
  -- and every model's file asks for the key - gameKey() - so it is kept)
  local keyId, keyOf, gameKeyOf
  local function cacheKey()
    local V = deps.version
    if not (V and V.get) then return nil end
    local okG, id = pcall(V.get)
    if not (okG and type(id) == "string") then return nil end
    if id == keyId then return keyOf, id end
    -- (paths under the engine's cache root)
    local census = deps.readCache and deps.readCache("map_tree/census.json")
    if type(census) ~= "string" then return nil end
    local files = deps.readCache("native/layout_files.lua") or ""
    local fp = fnv(files, fnv(census))
    keyId = id
    local rules = Run.RULES[id]
    keyOf = ("relief/v%d/%s%s-%08x.bin"):format(Run.VERSION, id, rules and ("-r" .. rules) or "", fp)
    gameKeyOf = keyOf:match("/([^/]+)%.bin$")
    return keyOf, id
  end

  -- (M: the bytes already decoded, when they are - decoding a cached relief twice as a save
  -- opened cost a phone a second frame of it)
  local function ready(bytes, how, M)
    state, detail = "ready", how
    if deps.onReady then pcall(deps.onReady, bytes, M) end
  end

  -- the whole pipeline, run inside the coroutine
  local function pipeline()
    local tick = function()
      -- (the work done: the build makes the same ticks on every device - Run.progress)
      Run._ticks = Run._ticks + 1
      local t = clock()
      -- (dev: Run.watch = seconds; every stretch between two ticks longer than that, where it
      -- ended and the heap then, in Run.gaps)
      if Run.watch then
        if t - Run._lastTick > Run.watch then
          Run.gaps[#Run.gaps + 1] = { (t - Run._lastTick) * 1000, debug and debug.traceback("", 2) or "?",
                                      collectgarbage and collectgarbage("count") / 1024 or 0,
                                      phases[#phases] or "-" }
        end
        Run._lastTick = t
      end
      if t - Run._sliceStart >= Run.SLICE then coroutine.yield() end
    end
    local function phase(name)
      local t = clock()
      -- (its time and its ticks: what each phase costs a tick, for Run.TICK_COST)
      local n = Run._ticks - Run._phaseTicks
      phases[#phases + 1] = ("%s %.0f ms %d t"):format(name, (t - Run._phaseAt) * 1000, n)
      Run._phaseAt, Run._phaseTicks = t, Run._ticks
      -- (the work done so far, by the phase's cost a tick; and the phase now under way)
      local b = bucketOf(name)
      work.ticks[b] = (work.ticks[b] or 0) + n
      work.done = work.done + n * (Run.TICK_COST[b] or 1)
      work.bucket = nextBucket(name)
    end
    -- (Emerald 3DS's hand marks are Emerald's layouts': no other game's, whatever its names, but
    -- Ruby's and Sapphire's where they draw Emerald's - each mark kept where its cell's block is
    -- Emerald's, src/scene/prints.lua - once the maps are read)
    local hoenn = Run.HOENN[keyId] == true
    local fixes, order = Post.json(hoenn and deps.fixes or "{}", tick)
    local trustFixes
    if hoenn and keyId ~= "emerald" then
      trustFixes = function(input)
        local C = deps.prints and deps.prints()
        if not C then
          fixes, order = Post.json("{}", tick)
          return fixes, order
        end
        local dropped = Post.trustedFixes(fixes, order, function(name)
          local L = input.byName[name]
          if not L then return nil end
          return C.layout(name, L.w, L.h, function(x, y) return L.blocks[y * L.w + x] end)
        end)
        log("%s: Emerald's hand marks kept where its maps draw Emerald's (%d dropped)", keyId, dropped)
        return fixes, order
      end
    end
    local model, S = WorldMaps.solve({
      trustFixes = trustFixes,
      tick = tick, phase = phase,
      -- (the terraces: their three parts join the solve; the hand marks, the buildings' cells)
      parts = Terraces,
      fixes = fixes, fixesOrder = order, jsonNull = Post.NULL, Relief = Relief,
      models = deps.models and function(name) return deps.models(name, tick) end or nil,
    })
    if not model then return nil, S end
    phase("export")
    if S.T then
      S.T.apply(model)
      phase("terraces")
    end
    -- (another game's buildings stand on the ground their doors open onto: each cell a building
    -- model owns takes the level of the first cell south of the building, whatever the drawing
    -- round it says - Lavender's tower is drawn between two rock bands, its door on the town's
    -- path - or the level its spec gives it (a number, pixels: Trainer Tower's platform on the rock,
    -- its porch down on the grass). Emerald 3DS's own rules read its houses' levels; Emerald's
    -- relief is theirs)
    local function standBuildings(only)
      local floor_ = math.floor
      for id, t in pairs(model.layouts) do
        local L = (not only or only[id]) and S.input.layouts[id]
        local own = L and deps.models(L.name, tick)
        if own and next(own) then
          local function K(x, y) return (y + 4096) * 16384 + (x + 4096) end
          for k in pairs(own) do
            local x, y = k % 16384 - 4096, floor_(k / 16384) - 4096
            if x >= 0 and y >= 0 and x < t.w and y < t.h then
              local yy = y + 1
              while yy < t.h and own[K(x, yy)] do yy = yy + 1 end
              local below = yy < t.h and t.cells[yy * t.w + x] or nil
              local level = below and Relief.centre(below) or 0
              if type(own[k]) == "number" then level = own[k] end
              if level == 0 then
                t.cells[y * t.w + x] = nil
              else
                local g = {}
                for n = 0, 24 do g[n] = level end
                t.cells[y * t.w + x] = g
              end
              model.cuts[id * 65536 + x * 256 + y] = nil
            end
          end
          tick()
        end
      end
    end
    if not hoenn and deps.models then standBuildings(nil) end
    -- (another game's caves, counted off their own tilesets' pieces: src/scene/relief_caves.lua)
    local G = S.Solve and S.Solve.game
    if not hoenn and deps.Caves and G and G.caves then
      deps.Caves.apply(model, S.input, G.caves, tick, deps.Roles and deps.Roles.WATER_NAMES)
      phase("caves")
    end
    -- (FireRed 3DS's relief, where it gives a layout one: its levels, cut tiles and edges over
    -- ours, our own kept where it has none - Mt Ember's outside; our building models' cells then
    -- stand on the ground before their doors again. deps.borrowed(game): its relief.bin's bytes)
    local lent = not hoenn and deps.borrowed and deps.borrowed(keyId)
    local theirs = type(lent) == "string" and Relief.decode(lent, tick) or nil
    if theirs then
      local taken = Run.borrow(model, theirs)
      if deps.models then standBuildings(taken) end
      phase("borrowed")
    end
    -- the last passes, over the maps as the solver read them
    local input = S.input
    local links = S.mapLinks()
    local MB = input.behaviours
    local waterRaw = {}
    for _, n in ipairs(deps.Roles and deps.Roles.WATER_NAMES or {}) do
      if MB[n] then waterRaw[MB[n]] = true end
    end
    local world = {
      index = function(name) local L = input.byName[name]; return L and L.id end,
      size = function(name) local L = input.byName[name]; return L.w, L.h end,
      links = links,
      tilesets = function(name) local L = input.byName[name]; return L.primary.name, L.secondary.name end,
      metatile = function(name, x, y) local L = input.byName[name]; return L.blocks[y * L.w + x] % 1024 end,
      isWater = function(name, m)
        local L = input.byName[name]
        -- (the tileset family's cut and attribute: src/scene/family.lua; Emerald's without one)
        local F = L.primary.family
        local NP = F and F.primaryMetatiles or 512
        local ts = m < NP and L.primary or L.secondary
        local i = m - (m < NP and 0 or NP)
        local a = ts.attributes
        if F then return waterRaw[F.behaviour(F.attribute(a, i))] == true and a ~= nil and #a > 0 end
        if not a or 2 * i + 2 > #a then return false end
        return waterRaw[a:byte(2 * i + 1)] == true
      end,
    }
    -- (Emerald's sea ramps and hand marks: its own maps')
    if hoenn then Post.seaRamps(model, world) end
    tick()
    Post.cutFeet(model)
    tick()
    if hoenn then Post.applyFixes(model, world, fixes, order, tick) end
    phase("post")
    local bytes = Relief.encode(model, Post.seamEases(model, world), tick)
    phase("encode")
    return bytes
  end

  --- Another build's relief (a decoded VXL4) over a model, in place: each layout it gives takes
  --- its cells, cut tiles (their variants appended to ours) and edges, ours dropped there with our
  --- depths. Returns the layouts taken ({ [id] = true }).
  function Run.borrow(model, B)
    local floor_ = math.floor
    local taken = {}
    for id, t in pairs(B.layouts) do model.layouts[id], taken[id] = t, true end
    for k in pairs(model.cuts) do if taken[floor_(k / 65536)] then model.cuts[k] = nil end end
    if model.depths then
      for k in pairs(model.depths) do if taken[floor_(k / 65536)] then model.depths[k] = nil end end
    end
    local edges = {}
    for _, e in ipairs(model.edges or {}) do if not taken[e[1]] then edges[#edges + 1] = e end end
    for _, e in ipairs(B.edges or {}) do edges[#edges + 1] = e end
    model.edges = edges
    local at = model.nVariants or 0
    for k = 0, (B.nVariants or 0) - 1 do model.variants[at + k] = B.variants[k] end
    model.nVariants = at + (B.nVariants or 0)
    for k, c in pairs(B.cuts) do
      model.cuts[k] = { c[1] ~= Relief.NO_VARIANT and c[1] + at or c[1], c[2], c[3], c[4], c[5], c[6] }
    end
    return taken
  end

  -- ── an older build's files: deleted once a game's cache moves on ──
  -- A version bump (Run.VERSION, Run.RULES, the models' version) or new map data gives a game a
  -- new cache: the old one is never read again, and the mod's cache cannot list a folder, so each
  -- game's own record (Run.recordFor) names the relief file and the models folder it used last.
  -- When they change, the old ones' files are deleted a few a frame (Run.PRUNE_PER_FRAME, by the
  -- frame hook) and Run.rebuildFlag(game) is written, for the prompt's one question about it.
  Run.PRUNE_PER_FRAME = 8
  local pruneQ, pruneAt, pruneN = {}, 1, 0
  local noted = {}
  function Run.recordFor(g) return "state/cache_" .. tostring(g) end
  function Run.rebuildFlag(g) return "state/rebuild_" .. tostring(g) end
  local function cacheRead(p)
    local ok, s = pcall(function() return deps.cache and deps.cache:read(p) end)
    return ok and type(s) == "string" and s or nil
  end
  local function cacheWrite(p, s) pcall(function() if deps.cache then deps.cache:write(p, s) end end) end
  -- (only what a record can name: a relief file or a models folder's files - never anything else)
  local function prune(path)
    if type(path) == "string" and (path:find("^relief/v%d+/[%w%-_]+%.[%a]+$") or path:find("^models/v%d+/[%w%-_]+/")) then
      pruneN = pruneN + 1
      pruneQ[pruneN] = path
    end
  end
  local function noteKey()
    if noted[game] then return end
    noted[game] = true
    local models = deps.modelsDir and deps.modelsDir(gameKeyOf) or ""
    local now = key .. "\n" .. models
    local rec = Run.recordFor(game)
    local old = cacheRead(rec)
    if old == now then return end
    if old and old ~= "" then
      local oldRelief, oldModels = old:match("^([^\n]*)\n?(.*)$")
      if oldRelief and oldRelief ~= key then
        prune(oldRelief)
        prune((oldRelief:gsub("%.bin$", ".ticks")))
      end
      if oldModels and oldModels ~= "" and oldModels ~= models and deps.modelFiles then
        local okF, files = pcall(deps.modelFiles, oldModels)
        for _, name in ipairs(okF and files or {}) do prune(oldModels .. "/" .. name) end
      end
      cacheWrite(Run.rebuildFlag(game), "1")
      log("%s: the cache moved on (%s); the old one's %d files to delete", game, key, pruneN - pruneAt + 1)
    end
    cacheWrite(rec, now)
  end
  --- Delete up to n of the old files queued (the frame hook's share). Returns how many are left.
  local function delete(p) if deps.cache and deps.cache.delete then deps.cache:delete(p) end end
  function Run.pruneStep(n)
    if pruneAt > pruneN then return 0 end
    local stop = math.min(pruneN, pruneAt + (n or Run.PRUNE_PER_FRAME) - 1)
    for i = pruneAt, stop do
      pcall(delete, pruneQ[i])
      pruneQ[i] = nil
    end
    pruneAt = stop + 1
    if pruneAt > pruneN then pruneAt, pruneN = 1, 0 end
    return pruneN - pruneAt + 1
  end

  -- (the cache key last looked in while only the cache was wanted: deps.cacheOnly)
  local lookedIn
  function Run.start()
    if state == "running" or state == "ready" then return end
    clock = (love and love.timer and love.timer.getTime) or os.clock
    local k, id = cacheKey()
    if not k then state, detail = "idle", "no game"; return end
    key, game = k, id
    noteKey()
    -- (cache only, and this game's cache was looked in already: not again every frame)
    local only = deps.cacheOnly and deps.cacheOnly() == true
    if only and lookedIn == k then state, detail = "idle", "cache only"; return end
    local okR, cached = pcall(function() return deps.cache and deps.cache:read(key) end)
    local M = okR and type(cached) == "string" and #cached > 16 and Relief.decode(cached) or nil
    if M then
      ready(cached, "cached", M)
      log("%s: relief read from the cache (%d KiB)", game, math.floor(#cached / 1024))
      return
    end
    -- (deps.cacheOnly(): another mod's world is the battles' - Papermon's - so none is built)
    if only then
      lookedIn = k
      state, detail = "idle", "cache only"
      return
    end
    if not (Terraces and WorldMaps) then
      state, detail = "idle", "no solver"
      return
    end
    phases = {}
    Run._phaseAt = clock()
    Run._startAt = Run._phaseAt
    Run._ticks, Run._phaseTicks = 0, 0
    -- (the whole build's work: this map data's own counts if a build kept them, else the game's)
    work = { done = 0, bucket = "groups", ticks = {},
             total = workOf(readTicks()) or workOf(Run.TICKS[game]) }
    co = coroutine.create(pipeline)
    state, detail = "running", nil
    log("%s: building the relief in the background", game)
  end

  --- One slice of the build: at most Run.SLICE seconds of it.
  function Run.step()
    if state ~= "running" or not co then return end
    Run._sliceStart = clock()
    Run._lastTick = Run._sliceStart
    local ok, bytes, why = coroutine.resume(co)
    if not ok then
      state, detail = "failed", tostring(bytes)
      log("relief build failed: %s", tostring(bytes))
      co = nil
    elseif coroutine.status(co) == "dead" then
      co = nil
      if bytes then
        pcall(function() if deps.cache then deps.cache:write(key, bytes) end end)
        writeTicks()
        ready(bytes, "built")
        log("%s: relief built (%d KiB): %s", game, math.floor(#bytes / 1024), table.concat(phases, ", "))
      else
        state, detail = "failed", tostring(why)
        log("relief build failed: %s", tostring(why))
      end
    end
  end

  function Run.state() return state, detail, phases end

  --- The phase under way while running ("groups", "world", "export", "terraces", "finish"), or nil.
  function Run.phase() return state == "running" and work.bucket or nil end

  -- how far a build has come, 0..1: the work done (each phase's ticks by its cost a tick) over the
  -- whole build's (Run.TICKS, or the counts a build of this map data kept). The same ticks come on
  -- every device, so the bar moves at a steady pace wherever it runs - on a phone a phase that
  -- takes a larger share of the time no longer stalls it (and the time left with it).
  -- Without a known whole, by the phases passed instead (their shares of a desktop build's time:
  -- the groups 2%, the world 21%, the export 35%, the 29 terrace groups 42%), creeping on within a
  -- phase at the pace kept so far.
  Run.TERRACE_GROUPS = 29
  Run.GUESS_SECONDS = 90      -- a whole build's time, before the world's phase has measured it
  function Run.progress()
    if state == "ready" then return 1 end
    if state ~= "running" or not phases then return 0 end
    if work.total then
      local now = work.done + (Run._ticks - Run._phaseTicks) * (Run.TICK_COST[work.bucket] or 1)
      return math.max(0, math.min(now / work.total, 0.995))
    end
    local p, terraces = 0, 0
    local groups, world, export = false, false, false
    for i = 1, #phases do
      local ph = phases[i]
      if ph:find("^groups ") then p = math.max(p, 0.02); groups = true
      elseif ph:find("^world ") then p = math.max(p, 0.23); world = true
      elseif ph:find("^export ") then p = math.max(p, 0.58); export = true
      elseif ph:find("^terraces:") then terraces = terraces + 1 end
    end
    local tShare = 0.415 / Run.TERRACE_GROUPS
    p = p + tShare * math.min(terraces, Run.TERRACE_GROUPS)
    -- the phase under way: its share, and how far into it by the pace so far
    local share = not groups and 0.02 or not world and 0.21 or not export and 0.35
      or terraces < Run.TERRACE_GROUPS and tShare or 0.005
    local now = clock and clock() or 0
    local start, at = Run._startAt or now, Run._phaseAt or now
    -- (the groups' phase is too short to judge the pace by: the guess until the world's is done)
    local perShare = p >= 0.23 and (at - start) / p or Run.GUESS_SECONDS
    local into = perShare > 0 and (now - at) / (perShare * share) or 0
    return math.min(p + share * math.min(0.95, math.max(0, into)), 0.995)
  end

  --- Forget the relief (Clear cache): the cached file deleted, the state back to idle, so the next
  --- start builds it again.
  function Run.clear()
    co, phases = nil, nil
    local k = cacheKey()
    if k and deps.cache and deps.cache.delete then pcall(deps.cache.delete, deps.cache, k) end
    state, detail = "idle", "cleared"
  end

  --- "<game>-<fingerprint>" of the current game's map data (what the cache is keyed by), or nil.
  function Run.gameKey()
    if not cacheKey() then return nil end
    return gameKeyOf
  end

  --- Hook the engine's frame; start when a game is up.
  function Run.install()
    if not (deps.hooks and deps.hooks.wrap) then return false end
    deps.hooks:wrap("core.update", function(next, g, dt)
      next(g, dt)
      if deps.onFrame then pcall(deps.onFrame) end
      if pruneN > 0 then Run.pruneStep() end
      -- (only while it is wanted: deps.wanted(), the battle scene on)
      if state == "idle" and (not deps.wanted or deps.wanted()) then Run.start() end
      Run.step()
    end)
    return true
  end

  return Run
end
