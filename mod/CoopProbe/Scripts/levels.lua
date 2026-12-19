-- Experiment: copy the host's dynamic streaming levels (ship modules) to the client.
-- Same-PC only: goes through Mods/CoopProbe/levels.txt. A real mod will send this over the network.
local M = {}
local FILE = COOP_BASE .. "levels.txt"
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

local function quat_to_rot(q)  -- same math as FQuat::Rotator
  local X, Y, Z, W = q.X, q.Y, q.Z, q.W
  local sp = Z * X - W * Y
  local yawY, yawX = 2 * (W * Z + X * Y), 1 - 2 * (Y * Y + Z * Z)
  local R2D = 180 / math.pi
  local pitch, yaw, roll
  yaw = math.atan(yawY, yawX) * R2D
  if sp < -0.4999995 then pitch = -90; roll = -yaw - 2 * math.atan(X, W) * R2D
  elseif sp > 0.4999995 then pitch = 90; roll = yaw - 2 * math.atan(X, W) * R2D
  else pitch = math.asin(2 * sp) * R2D
       roll = math.atan(-2 * (W * X + Y * Z), 1 - 2 * (X * X + Y * Y)) * R2D end
  return pitch, yaw, roll
end

-- the local controller of the current world: after a map change FindAllOf can still return the
-- old (menu) controller, whose world is being destroyed. Prefer the one that possesses a pawn.
local function world_of_local_pc()
  local first
  for _, pc in ipairs(FindAllOf("PlayerController") or {}) do
    if pc:IsValid() and safe(function() return pc:IsLocalController() end, false) then
      local pawn = safe(function() return pc.Pawn end)
      if pawn and safe(function() return pawn:IsValid() end, false) then return pc, pc:GetWorld() end
      first = first or pc
    end
  end
  if first then return first, first:GetWorld() end
end

local function instance_number(sl)
  local a = safe(function() return sl.WorldAsset:ToString() end, "") or ""
  local p = safe(function() return sl.PackageNameToLoad:ToString() end, "") or ""
  return tonumber(a:match("_LevelInstance_(%d+)") or p:match("_LevelInstance_(%d+)") or ""), a
end

local function drop(sl)
  pcall(function() sl:SetShouldBeLoaded(false) end)
  pcall(function() sl:SetShouldBeVisible(false) end)
  pcall(function() sl:SetIsRequestingUnloadAndRemoval(true) end)
end

-- Level instance names come from a per-process counter (no name override in 4.23). Make the guest's
-- next number equal the host's first one by loading and dropping throwaway instances far away.
local function align_counter(log, pc, cdo, pkg, want)
  local far = { X = 0, Y = 0, Z = -500000 }
  local rot = { Pitch = 0, Yaw = 0, Roll = 0 }
  local probe = safe(function() return cdo:LoadLevelInstance(pc, pkg, far, rot, {}) end)
  local k, raw = probe and instance_number(probe)
  if not k then log("align: could not read the guest's instance number (" .. tostring(raw) .. "), loading as is"); if probe then drop(probe) end; return true end
  drop(probe)
  if k + 1 == want then log("align: guest counter already matches the host (" .. want .. ")"); return true end
  if k + 1 > want then
    log("align: guest counter (" .. (k + 1) .. ") is past the host's (" .. want .. "): restart the guest's game, go to the main menu and press F8 there")
    return false
  end
  local extra = want - k - 1
  for _ = 1, extra do
    local d = safe(function() return cdo:LoadLevelInstance(pc, pkg, far, rot, {}) end)
    if d then drop(d) end
  end
  log("align: skipped " .. extra .. " instance numbers, guest now continues at " .. want)
  return true
end

-- one streaming level -> "name|x|y|z|pitch|yaw|roll|instance", its position key, and the log fields
local function line_of(sl)
    local pkg = safe(function() return sl.PackageNameToLoad:ToString() end, "")
    local asset = safe(function() return sl.WorldAsset:ToString() end, "")
    local lvl = safe(function() return sl:GetLoadedLevel() end)
    local lvlpkg = safe(function() return lvl:GetOuter():GetOuter():GetFName():ToString() end, "?")
    local inst = lvlpkg:match("([^/]+)$") or ""
    local t = sl.LevelTransform
    local loc, rot = t.Translation, t.Rotation
    local p, y, r = quat_to_rot(rot)
    local name = (pkg ~= "" and pkg ~= "None") and pkg or asset
    return string.format("%s|%f|%f|%f|%f|%f|%f|%s", name, loc.X, loc.Y, loc.Z, p, y, r, inst),
      string.format("%.0f,%.0f,%.0f", loc.X, loc.Y, loc.Z), pkg, asset, lvlpkg, loc, p, y, r, inst
end

function M.export(log, nowrite)
  local pc, world = world_of_local_pc()
  if not world then log("export: no world"); return end
  local out, n = {}, 0
  world.StreamingLevels:ForEach(function(i, e)
    local line, _, pkg, asset, lvlpkg, loc, p, y, r = line_of(e:get())
    log(string.format("  [%d] pkg=%s asset=%s loadedPkg=%s loc=%.1f,%.1f,%.1f rot=%.1f,%.1f,%.1f",
      i, pkg, asset, lvlpkg, loc.X, loc.Y, loc.Z, p, y, r))
    table.insert(out, line)
    n = n + 1
  end)
  if nowrite then log("levels listed: " .. n); return end
  local f = io.open(FILE, "w"); f:write(table.concat(out, "\n")); f:close()
  log("export: wrote " .. n .. " levels to " .. FILE)
end

local function lli_params()
  local fn = StaticFindObject("/Script/Engine.LevelStreamingDynamic:LoadLevelInstance")
  local names = {}
  if fn and fn:IsValid() then
    fn:ForEachProperty(function(prop) table.insert(names, prop:GetFName():ToString()) end)
  end
  return names
end

-- v54: the host sends its ship layout over the message channel ("lvl|i|n|line"), so the guest no
-- longer needs the host's levels.txt (different PCs). The file stays as a fallback on one PC.
M.recv, M.recv_n, M.recv_count = {}, nil, 0
M.adds, M.dels = {}, {}
function M.on_line(log, body)
  local add = body:match("^lvl%+|(.*)$")
  -- v89: expedition levels (sky, planet) crashed the guest when loaded this way; not loaded for now
  if add and add:find("/Expeditions/", 1, true) then log("levels: expedition level not loaded on the guest: " .. add:match("^[^|]*")); return end
  -- v89: orders wait while the guest changes map; a newer order for the same spot replaces an older one (a
  -- removal sent on the way to a planet, applied after the ship's reload, dropped the piece just requested: crash)
  local function spot(line)
    local x, y, z = line:match("^[^|]+|([^|]+)|([^|]+)|([^|]+)")
    if x then return string.format("%.0f,%.0f,%.0f", tonumber(x), tonumber(y), tonumber(z)) end
  end
  local function without(list, key, f)
    local out = {}
    for _, v in ipairs(list) do if f(v) ~= key then out[#out + 1] = v end end
    return out
  end
  if add then
    local k = spot(add)
    if k then M.dels = without(M.dels, k, function(v) return v end) end
    M.adds[#M.adds + 1] = add
    return
  end
  local del = body:match("^lvl%-|(.*)$")
  if del then
    M.adds = without(M.adds, del, spot)
    M.dels[#M.dels + 1] = del
    return
  end
  local i, n, line = body:match("^lvl|(%d+)|(%d+)|(.*)$")
  i, n = tonumber(i), tonumber(n)
  if not (i and n and line) then return end
  if M.recv_n ~= n then M.recv, M.recv_n, M.recv_count = {}, n, 0 end
  if not M.recv[i] then M.recv[i] = line; M.recv_count = M.recv_count + 1 end
  if M.recv_count == n then log("levels: received the host's ship layout (" .. n .. " pieces)") end
end
function M.received_all() return M.recv_n ~= nil and M.recv_count == M.recv_n end

function M.send(log, ch, pc)
  local f = io.open(FILE, "r"); if not f then log("levels: nothing to send (" .. FILE .. " missing)"); return false end
  local lines = {}
  for line in f:lines() do if line ~= "" then lines[#lines + 1] = line end end
  f:close()
  for i, line in ipairs(lines) do ch.to_guest_quiet(pc, "lvl|" .. i .. "|" .. #lines .. "|" .. line) end
  log("levels: sent " .. #lines .. " ship pieces to the guest")
  local known = {}
  for _, line in ipairs(lines) do
    local x, y, z = line:match("^[^|]+|([^|]+)|([^|]+)|([^|]+)|")
    if x then known[string.format("%.0f,%.0f,%.0f", tonumber(x), tonumber(y), tonumber(z))] = true end
  end
  M.known = M.known or {}
  M.known[pc:GetFName():ToString()] = { pc = pc, keys = known }
  if not M.watching then M.watching = true; GT_loop(3000, function() pcall(M.host_watch, log, ch); return false end) end
  return true
end

-- v66: modules built or removed during play. The host compares its streaming levels with what each guest
-- has, and sends "lvl+|line" (load it) or "lvl-|x,y,z" (drop it). Colours, passages and doors of a new
-- module then follow by themselves (paint.lua).
function M.host_watch(log, ch)
  local _, world = world_of_local_pc()
  if not world then return end
  local now, lines = {}, {}
  world.StreamingLevels:ForEach(function(_, e)
    local sl = e:get()
    -- wait until it is loaded: the line carries the loaded instance name
    if safe(function() return sl:GetLoadedLevel():IsValid() end, false) then
      local line, key = line_of(sl)
      now[key] = true; lines[key] = line
    end
  end)
  for name, g in pairs(M.known or {}) do
    if safe(function() return g.pc:IsValid() end, false) then
      -- in instance-number order: the guest's counter must hand out the same numbers
      local new = {}
      for key, line in pairs(lines) do
        if not g.keys[key] then new[#new + 1] = { key = key, line = line, n = tonumber(line:match("_LevelInstance_(%d+)$") or "") or 0 } end
      end
      table.sort(new, function(a, b) return a.n < b.n end)
      for _, it in ipairs(new) do
        if ch.to_guest_quiet(g.pc, "lvl+|" .. it.line) then g.keys[it.key] = true; log("levels: new ship piece -> " .. name .. ": " .. it.line) end
      end
      for key in pairs(g.keys) do
        if not now[key] and ch.to_guest_quiet(g.pc, "lvl-|" .. key) then g.keys[key] = nil; log("levels: ship piece removed -> " .. name .. ": " .. key) end
      end
    else M.known[name] = nil end
  end
end

local FAR, ZERO = { X = 0, Y = 0, Z = -500000 }, { Pitch = 0, Yaw = 0, Roll = 0 }
-- next instance number of this process (uses one up), or nil
function M.read_counter(pc, pkg)
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  local probe = safe(function() return cdo:LoadLevelInstance(pc, pkg or "/Game/Maps/Structure/hm_Divider_Glass", FAR, ZERO, {}) end)
  if not probe then return nil end
  local n = tonumber(safe(function() return probe:GetWorldAssetPackageFName():ToString() end, ""):match("_LevelInstance_(%d+)$") or "")
  drop(probe)
  return n and n + 1
end

-- use up count instance numbers (host, before it rebuilds the ship: keeps its numbers ahead of the guest's)
function M.burn(pc, count)
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  for _ = 1, count do
    local d = safe(function() return cdo:LoadLevelInstance(pc, "/Game/Maps/Structure/hm_Divider_Glass", FAR, ZERO, {}) end)
    if d then drop(d) end
  end
end

function M.guest_apply(log)
  if #M.adds == 0 and #M.dels == 0 then return end
  -- v89: loading a level while the guest is changing map crashed it (travel.lua sets busy_until)
  local tr = package.loaded["travel"]
  if tr and tr.busy_until and os.time() < tr.busy_until then return end
  local pc, world = world_of_local_pc()
  if not world then return end
  -- v90: the map can change before travel.lua (1 s tick) sets busy_until: never load in the tick the world changed
  local wname = safe(function() return world:GetFullName() end, "?")
  if wname ~= M.apply_world then M.apply_world = wname; M.next_n = nil; return end
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  -- The engine names instances from a per-process counter; the server drops a client that reports an
  -- instance name it does not have. v90: read the real counter from a throwaway instance (its package name is
  -- set at once); the old guess (highest loaded + 1) was wrong after an expedition (guess 63, real 125).
  if not M.next_n and #M.adds > 0 then
    M.next_n = M.read_counter(pc)
    log("levels: guest instance counter read: next " .. tostring(M.next_n))
  end
  local function num(l) return tonumber(l:match("_LevelInstance_(%d+)$") or "") or 0 end
  table.sort(M.adds, function(a, b) return num(a) < num(b) end)
  -- v90: a big gap (after an expedition) is skipped 50 at a time with a small module: ~240 in one go crashed the guest
  local gap = M.adds[1] and M.next_n and num(M.adds[1]) - M.next_n or 0
  if gap > 50 then
    M.burn(pc, 50)
    M.next_n = M.next_n + 50
    log("levels: skipped 50 instance numbers, " .. (gap - 50) .. " to go")
    return
  end
  if not M.next_n then
    local top = 0
    world.StreamingLevels:ForEach(function(_, e)
      local n = tonumber(safe(function() return e:get():GetLoadedLevel():GetOuter():GetOuter():GetFName():ToString() end, ""):match("_LevelInstance_(%d+)$") or "")
      if n and n > top then top = n end
    end)
    M.next_n = top + 1
  end
  for _, line in ipairs(M.adds) do
    local name, x, y, z, p, yw, r, inst = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)$")
    if name then
      local want = tonumber(inst:match("_LevelInstance_(%d+)$") or "")
      if want and want < M.next_n then
        log("levels: guest counter (" .. M.next_n .. ") is past the host's " .. want .. ": " .. name .. " would get another name, not loaded")
        name = nil
      elseif want then
        M.burn(pc, want - M.next_n) -- use up numbers the host spent elsewhere
        M.next_n = want
      end
    end
    if name then
      M.next_n = M.next_n + 1
      local res = safe(function() return cdo:LoadLevelInstance(pc, name, { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) },
        { Pitch = tonumber(p), Yaw = tonumber(yw), Roll = tonumber(r) }, {}) end)
      log("levels: loading new ship piece " .. name .. " as number " .. (M.next_n - 1) .. " (host " .. inst .. ")")
      GT_delay(3000, function() -- the instance name can only be read once the level is loaded
        local got = safe(function() return res:GetLoadedLevel():GetOuter():GetOuter():GetFName():ToString() end, "?")
        log("levels: new ship piece loaded on the guest as " .. tostring(got) .. " (host " .. inst .. ")")
        return true
      end)
    end
  end
  M.adds = {}
  for _, key in ipairs(M.dels) do
    world.StreamingLevels:ForEach(function(_, e)
      local sl = e:get()
      local t = sl.LevelTransform.Translation
      if string.format("%.0f,%.0f,%.0f", t.X, t.Y, t.Z) == key then drop(sl); log("levels: dropped ship piece at " .. key) end
    end)
  end
  M.dels = {}
end

function M.import(log)
  local pc, world = world_of_local_pc()
  if not world then log("import: no world"); return end
  -- 4.23 has no OptionalLevelNameOverride (checked in the exe): load with engine-chosen names and log them
  local lines = {}
  if M.received_all() then
    for i = 1, M.recv_n do lines[i] = M.recv[i] end
    log("import: using the layout received from the host")
  else
    local f = io.open(FILE, "r"); if not f then log("import: nothing received from the host and no " .. FILE); return end
    for line in f:lines() do if line ~= "" then lines[#lines + 1] = line end end
    f:close()
    log("import: nothing received from the host, using " .. FILE .. " (same PC only)")
  end
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  local first = lines[1]
  local fpkg, finst = first and first:match("^([^|]+)|.*|([^|]*)$")
  local want = finst and tonumber(finst:match("_LevelInstance_(%d+)$") or "")
  if want and fpkg then
    if not align_counter(log, pc, cdo, fpkg, want) then M.failed = true; return end
  end
  local n, okn, same = 0, 0, 0
  for _, line in ipairs(lines) do
    local name, x, y, z, p, yw, r, inst = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)$")
    if name then
      n = n + 1
      local ok, res = pcall(function()
        return cdo:LoadLevelInstance(pc, name,
          { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) },
          { Pitch = tonumber(p), Yaw = tonumber(yw), Roll = tonumber(r) }, {})
      end)
      local good = ok and res and safe(function() return res:IsValid() end, false)
      if good then okn = okn + 1 end
      local mine = good and select(2, instance_number(res)) or ""
      if inst ~= "" and mine:find(inst, 1, true) then same = same + 1 end
      log(string.format("  load %s host=%s guest=%s -> %s", name, inst, mine:match("[^/.]+$") or mine, ok and (good and "ok" or "nil") or ("error: " .. tostring(res))))
    end
  end
  GT_loop(2000, function() local ok, err = pcall(M.guest_apply, log); if not ok then log("levels: apply error " .. tostring(err)) end; return false end)
  M.imported_at = os.time()
  log(string.format("import: %d/%d level instances requested, %d with the host's name; listing every 1 s for 6 s", okn, n, same))
  local ticks = 0
  GT_loop(1000, function()
    ticks = ticks + 1
    ExecuteInGameThread(function() log("list t+" .. ticks .. "s"); M.export(log, true) end)
    return ticks >= 6
  end)
end
return M
