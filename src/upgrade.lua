-- What an older WoobleView left behind, put right once: a saved option whose choices changed, and
-- the files of the 3D world WoobleView built and kept on the device up to 0.22 (it builds none).
--
-- The mod's cache cannot list a folder, so each game's old record (state/cache_<game>) names the
-- relief file and the models folder it used; a models folder's files are the buildings by name
-- (assets/old_3d_cache.txt) and the rooms its own rooms.index names. A few are deleted a frame, the
-- record last: a game closed halfway goes on the next time.
--
-- deps = { mod, option(key, default) -> value }.

return function(deps)
  local mod, option = deps.mod, deps.option
  local U = { PER_FRAME = 8 }
  U.GAMES = { "emerald", "ruby", "sapphire", "firered", "leafgreen" }

  --- Set an option of ours as the Mod Manager does (saved, its event sent). True when it was.
  function U.setOption(game, key, value)
    local okM, MS = pcall(require, "src.mods.ManagerState")
    if not (game and okM and type(MS) == "table" and MS.setOption) then return false end
    -- (Gen 3 keeps its saved options in game.options: the manager's own proxy)
    local proxy = setmetatable({ save = type(game.options) == "table" and { options = game.options } or game.save },
      { __index = game })
    local m = setmetatable({ game = proxy, notify = function() end }, { __index = MS })
    return (pcall(MS.setOption, m, mod.id, key, value))
  end

  --- The options whose saved value is no choice any more, set to what it means: 3D Sizing's old
  --- On / Off, Battle Scene's MODDED (3D).
  function U.options(game)
    local sizes = option("scene_sizes", "medium")
    if type(sizes) == "boolean" then U.setOption(game, "scene_sizes", sizes and "medium" or "off") end
    if option("battle_scene", "classic") == "modded" then U.setOption(game, "battle_scene", "overworld") end
  end

  -- the names of the rooms' files a rooms.index names
  local function rooms(blob)
    if type(blob) ~= "string" or #blob < 2 then return {} end
    local text = blob:sub(2)
    if blob:sub(1, 1) == "Z" then
      local ok, t = pcall(love.data.decompress, "string", "zlib", text)
      text = ok and t or ""
    end
    local out = {}
    for name in text:gmatch('room="([%w_]+)"') do out[name] = true end
    return out
  end

  --- Every old file there may be, in the order to delete them.
  function U.files()
    local cache, out = mod.cache, {}
    local function read(p)
      local ok, s = pcall(cache.read, cache, p)
      return ok and type(s) == "string" and s or nil
    end
    for _, g in ipairs(U.GAMES) do
      local rec = read("state/cache_" .. g)
      if rec then
        local relief, models = rec:match("^([^\n]*)\n?(.*)$")
        -- (only what a record can name)
        if relief:find("^relief/v%d+/[%w%-_]+%.bin$") then
          out[#out + 1] = relief
          out[#out + 1] = (relief:gsub("%.bin$", ".ticks"))
        end
        if models:find("^models/v%d+/[%w%-_]+$") then
          local dir = models .. "/"
          for name in (mod:read("assets/old_3d_cache.txt") or ""):gmatch("%S+") do
            out[#out + 1] = dir .. name .. ".lua"
            out[#out + 1] = dir .. name .. ".rgba"
          end
          out[#out + 1] = dir .. "LAYOUT_ROUTE110.bridge"
          out[#out + 1] = dir .. "LAYOUT_ROUTE110.bridge.rgba"
          for name in pairs(rooms(read(dir .. "rooms.index"))) do
            out[#out + 1] = dir .. "room_" .. name .. ".dat"
            out[#out + 1] = dir .. "room_" .. name .. ".rgba"
          end
          out[#out + 1] = dir .. "rooms.index"
        end
        out[#out + 1] = "state/rebuild_" .. g
        out[#out + 1] = "state/cache_" .. g
      end
      out[#out + 1] = g == "emerald" and "state/first_run_asked" or "state/first_run_asked_" .. g
    end
    return out
  end

  local list, at
  --- A frame's share of the deleting. True once nothing is left to do.
  function U.step()
    if not (mod.cache and mod.cache.read and mod.cache.delete) then return true end
    if not list then list, at = U.files(), 1 end
    for i = at, math.min(#list, at + U.PER_FRAME - 1) do pcall(mod.cache.delete, mod.cache, list[i]) end
    at = at + U.PER_FRAME
    if at <= #list then return false end
    list = {}
    return true
  end

  return U
end
