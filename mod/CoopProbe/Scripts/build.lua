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
local check_place, pay_and_spawn
local function nums(s) local t = {}; for v in s:gmatch("[^,]+") do t[#t + 1] = tonumber(v) end; return t end

local function build(log, body)
  local id, lvl, tr, q, sc = body:match("^build|(%-?%d+)|(%-?%d+)|([^|]+)|([^|]+)|([^|]+)$")
  if not id then log("build: bad request " .. body); return end
  id, lvl, tr, q, sc = tonumber(id), tonumber(lvl), nums(tr), nums(q), nums(sc)
  local gs = FindFirstOf("Genesis_GameState_C")
  if not valid(gs) then return end
  check_place(log, gs, id, tr, q, sc, function() pay_and_spawn(log, gs, id, lvl, tr, q, sc) end)
end

-- The map's own check (BP_PlayerController tick): CheckIsNotOverlapping and ModuleBuilder.HasBuilderBrushConnection
-- on the brush. On the guest it always says "no connection": the connection data (BuildModeDivider actors,
-- 38 on the host, none on the guest) exist only on the host. So the host spawns a brush of the same class at
-- the guest's transform, waits for its overlaps, asks the same two questions, and destroys it.
-- shortcut: lifts (structure type 5, CheckLiftConnection) are refused when they have no plain connection.
check_place = function(log, gs, id, tr, q, sc, ok_fn)
  local o = {}
  pcall(function() StaticFindObject(LIB):ReturnBuilderBrushFromType(id, gs, o) end)
  local cls = o.BuilderClass
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  if not (valid(cls) and valid(GS)) then log("build: no brush class for module " .. id .. ", not built"); return end
  local t = { Translation = { X = tr[1], Y = tr[2], Z = tr[3] }, Rotation = { X = q[1], Y = q[2], Z = q[3], W = q[4] },
    Scale3D = { X = sc[1], Y = sc[2], Z = sc[3] } }
  local b = safe(function() return GS:FinishSpawningActor(GS:BeginDeferredActorSpawnFromClass(gs, cls, t, 1, nil), t) end)
  if not valid(b) then log("build: could not place a test brush, not built"); return end
  pcall(function() b:InitializeBuilderBrush() end)
  GT_delay(300, function()
    local ov = {}
    pcall(function() b:CheckIsNotOverlapping(ov) end)
    local conn = safe(function() return b:HasBuilderBrushConnection() end, false)
    pcall(function() b:K2_DestroyActor() end)
    if ov.IsOverlapping ~= false or conn ~= true then
      log("build: module " .. id .. " refused by the host's map check (connected=" .. tostring(conn) .. ", overlapping=" .. tostring(ov.IsOverlapping) .. ")")
    else
      local ok, err = pcall(ok_fn)
      if not ok then log("build: error " .. tostring(err)) end
    end
    return true
  end)
end

pay_and_spawn = function(log, gs, id, lvl, tr, q, sc)
  -- 1. costs, as BuildNewModule (CheckResourceCosts, RemoveItemsFromStorage). ReturnModuleFromID fills the out
  -- table with the struct's fields; MaterialCosts comes back as a Lua table of params ({ElementID, Amount}).
  -- Element 502 is energy: checked against GetAvailableEnergy, never taken from storage (the game skips it too).
  -- Materials are checked and taken one by one with numbers only (passing the cost table back to
  -- RemoveItemsFromStorage crashed the host in a test).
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
  -- The guest's map checks materials with EnergyLibrary.CheckResourceCosts against its own game state,
  -- whose storage is empty, and refuses every module. That function answers "enough" when
  -- GameState.IsRessourceCheatActive is set, so the guest's local copy gets it; the host still checks
  -- and pays (build_for_guest). shortcut: the guest's map shows any module as affordable, upgrade by
  -- copying the host's storage to the guest.
  -- The map's placement check fails on the guest (no connection data, see check_place), so the guest's
  -- builder keeps IsBuildingPossible set and the brush green while a brush is out; the host decides.
  -- shortcut: the guest sees every spot as buildable, a refused build only shows in the log. Upgrade: send the
  -- brush position to the host and show its answer.
  GT_loop(100, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    local pc = local_pc()
    local brush = pc and safe(function() return pc.CurrentBuilderBrush end)
    if not valid(brush) then return false end
    local bc = safe(function() return pc.Pawn end)
    if not valid(bc) or safe(function() return bc.IsBuildingPossible end) ~= false then return false end
    pcall(function() bc.IsBuildingPossible = true end)
    pcall(function() brush:UpdateCurrentBuilderBrushMesh(pc.CurrentSpaceShipLevel, true) end)
    return false
  end)
  local said = false
  GT_loop(2000, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    local gs = FindFirstOf("Genesis_GameState_C")
    if not valid(gs) then return false end
    if safe(function() return gs.IsRessourceCheatActive end) ~= true then
      pcall(function() gs.IsRessourceCheatActive = true end)
      if not said then log("build: guest map allowed to pick modules (the host checks the costs)"); said = true end
    end
    return false
  end)
  log("build: installed")
end
return M
