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

-- v69: the map's hover (CheckIfFocusedBuilderModule) traces under the mouse but only keeps a module whose
-- StructureActor.ModuleStructure.IsLevelReady(); those actors exist only on the host, so on the guest nothing is
-- ever hovered and nothing can be demolished. The guest picks the module itself: mouse ray
-- (DeprojectMousePositionToWorld) against each builder actor's bounds, nearest hit.
local function ray_box(o, d, org, ext)
  local tmin, tmax = 0, 1e9
  for _, a in ipairs({ "X", "Y", "Z" }) do
    local lo, hi = org[a] - ext[a], org[a] + ext[a]
    if math.abs(d[a]) < 1e-6 then
      if o[a] < lo or o[a] > hi then return nil end
    else
      local t1, t2 = (lo - o[a]) / d[a], (hi - o[a]) / d[a]
      if t1 > t2 then t1, t2 = t2, t1 end
      tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
      if tmin > tmax then return nil end
    end
  end
  return tmin
end

local hovered
local function guest_hover()
  local pc = local_pc()
  local bc = pc and safe(function() return pc.Pawn end)
  if not valid(bc) then hovered = nil; return end
  if safe(function() return bc.IsBuilderSelected end) ~= false or not safe(function() return pc.IsBuilderModeActive end, false) then
    if valid(hovered) then pcall(function() hovered:UpdateModuleIsHovered(false) end) end
    hovered = nil; return
  end
  local o, d = {}, {}
  if not safe(function() return pc:DeprojectMousePositionToWorld(o, d) end, false) then return end
  local best, bt
  for _, b in ipairs(FindAllOf("BP_BUILDER_CLASS_C") or {}) do
    local org, ext = {}, {}
    -- the map's pieces sit near Z = -200000; class templates and leftovers sit at 0
    if valid(b) and pcall(function() b:GetActorBounds(true, org, ext) end) and org.Z and org.Z < -100000 then
      local t = ray_box(o, d, org, ext)
      if t and (not bt or t < bt) then best, bt = b, t end
    end
  end
  if best ~= hovered then
    if valid(hovered) then pcall(function() hovered:UpdateModuleIsHovered(false) end) end
    if best then pcall(function() best:UpdateModuleIsHovered(true) end) end
    hovered = best
  end
  if best then pcall(function() bc.CurrentHoveredBuilder = best end) else pcall(function() bc.CurrentHoveredBuilder = nil end) end
end

local function hook_guest(log)
  local ok, err = pcall(function()
    RegisterHook(BUILDER .. ":BuildNewModule", function(ctx)
      local bc = ctx:get()
      GT_delay(1, function() pcall(on_build, log, bc); return true end)
    end)
  end)
  log("build: guest hook BuildNewModule -> " .. (ok and "ok" or tostring(err)))
  -- v69: demolition. Holding X runs BuilderCharacter.StartToPressDestructionBtn (checks, sets
  -- ModuleChoosenToDestruct and IsDestructingHold); after 2 s UpdateDestruction calls DestructModule ->
  -- BuilderMenuLibrary.DestructModule, a host job that on the guest would destroy replicated actors and could
  -- kill the player (SetCharacterDead, LostInSpace). Hooks here run after the function, too late to stop it,
  -- so the guest takes over the hold: after StartToPress it notes the module and clears IsDestructingHold (the
  -- game's countdown never runs), counts 2 s itself, and sends "del|module id|x,y,z" unless the key was
  -- released (StopToPressDestructionBtn).
  local hold
  local ok2, err2 = pcall(function()
    RegisterHook(BUILDER .. ":StartToPressDestructionBtn", function(ctx)
      local bc = ctx:get()
      if safe(function() return bc.IsDestructingHold end) ~= true then return end
      local b = safe(function() return bc.ModuleChoosenToDestruct end)
      pcall(function() bc.IsDestructingHold = false end)
      if not valid(b) then return end
      local me = { b = b, id = safe(function() return b.ModuleID end), t = 0 }
      hold = me
      GT_loop(100, function()
        if hold ~= me then return true end
        me.t = me.t + 0.1
        pcall(function() bc.DestructionProgress = me.t end)
        if me.t < 2 then return false end
        hold = nil
        pcall(function() bc:StopToPressDestructionBtn() end)
        local l = safe(function() return b:K2_GetActorLocation() end)
        if not (me.id and l) then log("build: could not read the module to demolish"); return true end
        log("build: guest asks the host to demolish module " .. me.id .. string.format(" at %.0f,%.0f,%.0f", l.X, l.Y, l.Z))
        local msg = string.format("del|%d|%f,%f,%f", me.id, l.X, l.Y, l.Z)
        pcall(function() package.loaded["channel"].to_host(log, msg) end)
        return true
      end)
    end)
    RegisterHook(BUILDER .. ":StopToPressDestructionBtn", function() hold = nil end)
  end)
  log("build: guest hooks demolition hold -> " .. (ok2 and "ok" or tostring(err2)))
  -- The game's hover check runs every frame and empties CurrentHoveredBuilder when its own trace finds no
  -- "ready" module (always, on the guest); after it, put back the module guest_hover picked. Runs every frame
  -- while the map is open: one property write, nothing else.
  local function keep(ctx)
    if hovered then pcall(function() ctx:get().CurrentHoveredBuilder = hovered end) end
  end
  local ok3, err3 = pcall(function() RegisterHook(BUILDER .. ":CheckIfFocusedBuilderModule", keep, keep) end)
  log("build: guest hook CheckIfFocusedBuilderModule -> " .. (ok3 and "ok" or tostring(err3)))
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
-- 38 on the host, none on the guest) exist only on the host. So the host keeps one hidden test brush per module
-- class (spawned like the map's brush), moves it to the guest's transform, waits for its overlaps, asks the same
-- two questions, then parks it far below the ship so it never blocks a real module. One test at a time; a
-- waiting placement check (chk) is replaced by a newer one, a build check always runs.
-- shortcut: lifts (structure type 5, CheckLiftConnection) are refused when they have no plain connection.
local testers, busy, queue = {}, false, {}
local PARK = { X = 0, Y = 0, Z = -300000 }

local function run_test(log, gs, id, t, cb)
  local o = {}
  pcall(function() StaticFindObject(LIB):ReturnBuilderBrushFromType(id, gs, o) end)
  local cls = o.BuilderClass
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  if not (valid(cls) and valid(GS)) then cb(nil, "no brush class"); return false end
  local key = safe(function() return cls:GetFullName() end, tostring(id))
  local b = testers[key]
  if not valid(b) then
    b = safe(function() return GS:FinishSpawningActor(GS:BeginDeferredActorSpawnFromClass(gs, cls, t, 1, nil), t) end)
    if not valid(b) then cb(nil, "could not place a test brush"); return false end
    pcall(function() b:InitializeBuilderBrush() end)
    pcall(function() b:SetActorHiddenInGame(true) end)
    testers[key] = b
  else
    pcall(function() b:K2_SetActorTransform(t, false, {}, true) end)
  end
  GT_delay(250, function()
    local ov = {}
    pcall(function() b:CheckIsNotOverlapping(ov) end)
    local conn = safe(function() return b:HasBuilderBrushConnection() end, false)
    pcall(function() b:K2_SetActorLocation(PARK, false, {}, true) end)
    cb(ov.IsOverlapping == false and conn == true, "connected=" .. tostring(conn) .. ", overlapping=" .. tostring(ov.IsOverlapping))
    return true
  end)
  return true
end

local function test_spot(log, gs, id, tr, q, sc, cb, replaceable)
  local t = { Translation = { X = tr[1], Y = tr[2], Z = tr[3] }, Rotation = { X = q[1], Y = q[2], Z = q[3], W = q[4] },
    Scale3D = { X = sc[1], Y = sc[2], Z = sc[3] } }
  local function start(j)
    busy = true
    local function done(ok, why)
      busy = false
      pcall(j.cb, ok, why)
      local nxt = table.remove(queue, 1)
      if nxt then start(nxt) end
    end
    if not run_test(log, gs, j.id, j.t, done) then busy = false end
  end
  local job = { id = id, t = t, cb = cb, replaceable = replaceable }
  if not busy then start(job); return end
  if replaceable then
    for i = #queue, 1, -1 do if queue[i].replaceable then table.remove(queue, i) end end
  end
  queue[#queue + 1] = job
end

check_place = function(log, gs, id, tr, q, sc, ok_fn)
  test_spot(log, gs, id, tr, q, sc, function(ok, why)
    if not ok then log("build: module " .. id .. " refused by the host's map check (" .. tostring(why) .. ")"); return end
    local okf, err = pcall(ok_fn)
    if not okf then log("build: error " .. tostring(err)) end
  end)
end

-- v71: "chk|seq|id|level|t|q|s" from the guest while its brush moves; answer "chk|seq|1" or "chk|seq|0".
function M.on_chk(log, body)
  local seq, ok = body:match("^chk|(%d+)|([01])$")
  if seq then M.answer = { seq = tonumber(seq), ok = ok == "1" } end
end

function M.check_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local seq, id, tr, q, sc = body:match("^chk|(%d+)|(%-?%d+)|%-?%d+|([^|]+)|([^|]+)|([^|]+)$")
    local gs = FindFirstOf("Genesis_GameState_C")
    if not (seq and valid(gs)) then return end
    test_spot(log, gs, tonumber(id), nums(tr), nums(q), nums(sc), function(ok, why)
      local ch = package.loaded["channel"]
      if ch and valid(sender) then ch.to_guest_quiet(sender, "chk|" .. seq .. "|" .. (ok and "1" or "0")) end
    end, true)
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

-- v69: the module the guest's map pointed at: same module id, builder actor within 2 units of its position
-- (builder actors are replicated, their names differ between the two sides).
local function demolish(log, body)
  local id, pos = body:match("^del|(%-?%d+)|([^|]+)$")
  if not id then log("build: bad request " .. body); return end
  id, pos = tonumber(id), nums(pos)
  local gs = FindFirstOf("Genesis_GameState_C")
  -- The checks of BuilderCharacter.StartToPressDestructionBtn that use data the guest lacks, redone here:
  -- bridge (type 10) never, a module powering down or damaged, the last module of type 2,
  -- the engine (type 8) while the bridge's engine is running.
  local function refused(b)
    local ty = safe(function() return b.ShipStructureType end)
    if ty == 10 then return "bridge" end
    if safe(function() return b.IsPowerDown end) == true then return "powering down" end
    if (safe(function() return b.DestructionLevel end, 0) or 0) >= 1 then return "damaged" end
    if ty == 2 then
      local n = 0
      for _, o in ipairs(FindAllOf("BP_BUILDER_CLASS_C") or {}) do if safe(function() return o.ShipStructureType end) == 2 then n = n + 1 end end
      if n <= 1 then return "last module of its kind" end
    end
    if ty == 8 then
      local st = safe(function() return gs.BridgeModule.EngineStatus end)
      if st == 1 or st == 2 or st == 3 then return "engine running" end
    end
  end
  for _, b in ipairs(FindAllOf("BP_BUILDER_CLASS_C") or {}) do
    if valid(b) and safe(function() return b.ModuleID end) == id then
      local l = safe(function() return b:K2_GetActorLocation() end)
      if l and math.abs(l.X - pos[1]) < 2 and math.abs(l.Y - pos[2]) < 2 and math.abs(l.Z - pos[3]) < 2 then
        local why = refused(b)
        if why then log("build: module " .. id .. " not demolished (" .. why .. ")"); return end
        local ok, err = pcall(function() StaticFindObject(LIB):DestructModule(b, true, gs) end)
        log("build: host demolished module " .. id .. " for the guest -> " .. (ok and "ok" or tostring(err)))
        return
      end
    end
  end
  log("build: module " .. id .. " to demolish not found on the host")
end

function M.demolish_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local ok, err = pcall(demolish, log, body)
    if not ok then log("build: error " .. tostring(err)) end
  end)
end

function M.build_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local ok, err = pcall(build, log, body)
    if not ok then log("build: error " .. tostring(err)) end
  end)
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then ch.handlers["build"] = M.build_for_guest; ch.handlers["del"] = M.demolish_for_guest; ch.handlers["chk"] = M.check_for_guest end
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
  -- The map's placement check fails on the guest (no connection data, see run_test). v71: while a brush is out
  -- the guest sends its transform to the host when it changes (at most every 300 ms) and shows the host's
  -- answer: IsBuildingPossible and the brush's green/red. Until the answer for the current spot arrives the
  -- spot counts as refused. The host checks again when the build request comes.
  local sent_key, sent_at, seq = nil, 0, 0
  GT_loop(100, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    local pc = local_pc()
    local brush = pc and safe(function() return pc.CurrentBuilderBrush end)
    if not valid(brush) then sent_key = nil; return false end
    local bc = safe(function() return pc.Pawn end)
    if not valid(bc) then return false end
    local id = safe(function() return bc.CurrentModuleID end)
    local lvl = safe(function() return pc.CurrentSpaceShipLevel end, 0)
    local t = safe(function() return brush:GetTransform() end)
    if not (id and t) then return false end
    local tr, q, sc = t.Translation, t.Rotation, t.Scale3D
    local key = string.format("%d|%d|%.1f,%.1f,%.1f|%.4f,%.4f,%.4f,%.4f|%.2f,%.2f,%.2f", id, lvl, tr.X, tr.Y, tr.Z, q.X, q.Y, q.Z, q.W, sc.X, sc.Y, sc.Z)
    sent_at = sent_at + 100
    if key ~= sent_key and sent_at >= 300 then
      seq = seq + 1
      M.asked = { seq = seq, key = key }
      sent_key, sent_at = key, 0
      pcall(function() package.loaded["channel"].to_host(log, "chk|" .. seq .. "|" .. key, true) end)
    end
    local a = M.answer
    local ok = a ~= nil and M.asked ~= nil and a.seq == M.asked.seq and a.ok and key == M.asked.key
    if safe(function() return bc.IsBuildingPossible end) ~= ok or M.shown ~= ok then
      pcall(function() bc.IsBuildingPossible = ok end)
      pcall(function() brush:UpdateCurrentBuilderBrushMesh(lvl, ok) end)
      M.shown = ok
    end
    return false
  end)
  GT_loop(100, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    pcall(guest_hover)
    return false
  end)
  local said = false
  GT_loop(2000, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    local gs = FindFirstOf("Genesis_GameState_C")
    if not valid(gs) then return false end
    -- v70: once the host's numbers arrive (shipstats.lua) the guest's check uses them, the flag goes off
    local st = package.loaded["shipstats"]
    local want = not (st and st.stats)
    if safe(function() return gs.IsRessourceCheatActive end) ~= want then
      pcall(function() gs.IsRessourceCheatActive = want end)
      if want and not said then log("build: guest map allowed to pick modules (the host checks the costs)"); said = true end
      if not want then log("build: guest map checks costs with the host's numbers") end
    end
    return false
  end)
  log("build: installed")
end
return M
