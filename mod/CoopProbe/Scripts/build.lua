-- v67: building from the guest's map. The map runs on the guest (v57), but BuilderCharacter.BuildNewModule
-- needs the server: Genesis_GameState.RemoveItemsFromStorage and SpawnNewBuilderModule both start with
-- HasAuthority. The guest reads what it was about to build (module id, brush transform, ship level) when
-- BuildNewModule runs and sends "build|id|level|tx,ty,tz|qx,qy,qz,qw|sx,sy,sz"; the host does the three steps
-- of BuildNewModule (pay the costs, spawn the builder module, ModuleCountToLoad + 1). The new levels then reach
-- the guest through v66 (lvl+), with colours, passages and doors (paint.lua).
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local BUILDER = "/Game/EdenAlpha1/Blueprints/Player/BuilderCharacter.BuilderCharacter_C"
local LIB = "/Game/EdenAlpha1/Blueprints/Library/BuilderMenuLibrary.Default__BuilderMenuLibrary_C"

------------------------------------------------------------------ guest
local function local_pc()
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and safe(function() return pc:IsLocalController() end, false) then return pc end
  end
end

local function on_build(log, bc)
  local pc = local_pc()
  local brush = pc and safe(function() return pc.CurrentBuilderBrush end)
  if not valid(brush) then log("build: guest pressed build with no module selected"); return end
  local id = safe(function() return bc.CurrentModuleID end)
  local lvl = safe(function() return pc.CurrentSpaceShipLevel end, 0)
  local t = safe(function() return brush:GetTransform() end)
  if not (id and t) then log("build: could not read the module to build"); return end
  local tr, q, s = t.Translation, t.Rotation, t.Scale3D
  local msg = string.format("build|%d|%d|%f,%f,%f|%f,%f,%f,%f|%f,%f,%f", id, lvl, tr.X, tr.Y, tr.Z, q.X, q.Y, q.Z, q.W, s.X, s.Y, s.Z)
  log("build: guest asks the host to build module " .. id .. " on level " .. lvl)
  pcall(function() package.loaded["channel"].to_host(log, msg) end)
  -- If BuildNewModule got as far as ModuleCountToLoad + 1 on the stand-in game mode (v57), nothing lowers
  -- it on the guest, and above 0 the map refuses to build ("loading").
  local cdo = StaticFindObject("/Game/EdenAlpha1/Blueprints/FirstPersonGameMode.Default__FirstPersonGameMode_C")
  if valid(cdo) then pcall(function() cdo.ModuleCountToLoad = 0 end) end
end

local function hook_guest(log)
  local ok, err = pcall(function()
    RegisterHook(BUILDER .. ":BuildNewModule", function(ctx)
      local bc = ctx:get()
      GT_delay(1, function() pcall(on_build, log, bc); return true end)
    end)
  end)
  log("build: guest hook BuildNewModule -> " .. (ok and "ok" or tostring(err)))
  return ok
end

------------------------------------------------------------------ host
local function nums(s) local t = {}; for v in s:gmatch("[^,]+") do t[#t + 1] = tonumber(v) end; return t end

local function build(log, body)
  local id, lvl, tr, q, sc = body:match("^build|(%-?%d+)|(%-?%d+)|([^|]+)|([^|]+)|([^|]+)$")
  if not id then log("build: bad request " .. body); return end
  id, lvl, tr, q, sc = tonumber(id), tonumber(lvl), nums(tr), nums(q), nums(sc)
  local gs = FindFirstOf("Genesis_GameState_C")
  if not valid(gs) then return end
  -- 1. costs, as BuildNewModule (CheckResourceCosts, RemoveItemsFromStorage). ReturnModuleFromID fills the out
  -- table with the struct's fields; MaterialCosts comes back as a Lua table of params ({ElementID, Amount}).
  -- Element 502 is energy: checked against GetAvailableEnergy, never taken from storage (the game skips it too).
  -- Materials are checked and taken one by one with numbers only (passing the cost table back to
  -- RemoveItemsFromStorage stopped the host's Lua runner in a test).
  local info = {}
  local okc, errc = pcall(function() StaticFindObject(LIB):ReturnModuleFromID(id, gs, info) end)
  local list = okc and info.MaterialCosts_9_C704614A45A5E5CA4C63B0992AAB09FB
  if type(list) ~= "table" then log("build: could not read the costs of module " .. id .. " (" .. tostring(errc) .. "), not built"); return end
  local energy, items, desc = 0, {}, {}
  for _, v in pairs(list) do
    local e = safe(function() return v:get() end, v)
    local el = safe(function() return e.ElementID_8_2FA3431240C349BADCB84EB7C27F1284 end)
    local n = safe(function() return e.Amount_6_AB060EB54DBACCC09D93B89254760439 end)
    if not (el and n) then log("build: unreadable cost of module " .. id .. ", not built"); return end
    if el == 502 then energy = energy + n else items[#items + 1] = { el, n } end
    desc[#desc + 1] = el .. "x" .. n
  end
  local avail = safe(function() return gs:GetAvailableEnergy() end)
  if energy > 0 and not (type(avail) == "number" and avail >= energy) then
    log("build: module " .. id .. " needs " .. energy .. " energy, the host has " .. tostring(avail) .. ": not built"); return
  end
  for _, it in ipairs(items) do
    local out = {}
    pcall(function() gs:HasStorageItems(it[1], it[2], out) end)
    if out.Yes ~= true then log("build: module " .. id .. " needs " .. it[2] .. " of element " .. it[1] .. ", not in storage: not built"); return end
  end
  for _, it in ipairs(items) do
    for _ = 1, it[2] do pcall(function() gs:RemoveOneItemFromStorage(it[1], {}) end) end
  end
  log("build: module " .. id .. " costs " .. table.concat(desc, " ") .. " (energy available " .. tostring(avail) .. "), paid")
  -- 2. spawn, as PlaceSelectedBuilderBrush does (brush transform, 1 unit lower)
  local t = { Translation = { X = tr[1], Y = tr[2], Z = tr[3] - 1 }, Rotation = { X = q[1], Y = q[2], Z = q[3], W = q[4] },
    Scale3D = { X = sc[1], Y = sc[2], Z = sc[3] } }
  local out = {}
  local oks, errs = pcall(function() gs:SpawnNewBuilderModule(id, t, lvl, false, true, out) end)
  log("build: host built module " .. id .. " for the guest -> " .. (oks and tostring(out.NewBuilder) or tostring(errs)))
  -- 3. as BuildNewModule: one more module to load
  local gm = FindFirstOf("FirstPersonGameMode_C")
  if valid(gm) then pcall(function() gm.ModuleCountToLoad = gm.ModuleCountToLoad + 1 end) end
end

function M.build_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local ok, err = pcall(build, log, body)
    if not ok then log("build: error " .. tostring(err)) end
  end)
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then ch.handlers["build"] = M.build_for_guest end
  local tries = 0
  GT_loop(2000, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    tries = tries + 1
    -- the class loads with the guest's world
    if StaticFindObject(BUILDER) then return hook_guest(log) end
    return tries > 120
  end)
  log("build: installed")
end
return M
