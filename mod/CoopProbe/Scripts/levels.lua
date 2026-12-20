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

local function drop(sl)
  pcall(function() sl:SetShouldBeLoaded(false) end)
  pcall(function() sl:SetShouldBeVisible(false) end)
  pcall(function() sl:SetIsRequestingUnloadAndRemoval(true) end)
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
      -- v93: the key holds the instance name too: the planet ground and its sky sit at the same spot
      string.format("%.0f,%.0f,%.0f|%s", loc.X, loc.Y, loc.Z, inst), pkg, asset, lvlpkg, loc, p, y, r, inst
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
M.throwaway = {}  -- v100: full names of the import's throwaway levels, never to be shown (reveal.lua)
function M.on_line(log, body)
  local add = body:match("^lvl%+|(.*)$")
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
  local del = body:match("^lvl%-|([^|]*)")  -- the spot; v93 hosts add "|instance name"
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
    local x, y, z, inst = line:match("^[^|]+|([^|]+)|([^|]+)|([^|]+)|[^|]+|[^|]+|[^|]+|([^|]*)$")
    if x then known[string.format("%.0f,%.0f,%.0f|%s", tonumber(x), tonumber(y), tonumber(z), inst)] = true end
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

-- v93: load a level under a chosen instance name. LoadLevelInstance picks the name from a per-process counter;
-- ULevelStreaming.CreateInstance(name) copies a streaming level (package, transform) under the given short name, in
-- the same folder. The source is dropped before it loads.
function M.load_named(pc, pkg, loc, rot, inst)
  local function short(sl) return (safe(function() return sl:GetWorldAssetPackageFName():ToString() end, "") or ""):match("[^/]+$") end
  local function show(sl)
    pcall(function() sl:SetIsRequestingUnloadAndRemoval(false) end)
    pcall(function() sl:SetShouldBeLoaded(true) end)
    pcall(function() sl:SetShouldBeVisible(true) end)
    return sl
  end
  local world = safe(function() return pc:GetWorld() end)
  -- already there (sent twice, or an earlier throwaway copy holds that name): use it
  local found
  if world and inst and inst ~= "" then
    world.StreamingLevels:ForEach(function(_, e) local sl = e:get(); if not found and short(sl) == inst then found = sl end end)
  end
  if found then return show(found) end
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  local src = safe(function() return cdo:LoadLevelInstance(pc, pkg, loc, rot, {}) end)
  if not src then return nil end
  -- the guest's own counter can hand out the very name wanted (both counters run in the same range)
  if inst == nil or inst == "" or short(src) == inst then return src end
  drop(src)
  local sl = safe(function() return src:CreateInstance(inst) end)
  if not (sl and safe(function() return sl:IsValid() end, false)) then return nil end
  return show(sl)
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
  if wname ~= M.apply_world then M.apply_world = wname; return end
  -- v93: each piece is loaded under the host's exact instance name (load_named); no counter to line up any more
  for _, line in ipairs(M.adds) do
    local name, x, y, z, p, yw, r, inst = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)$")
    if name then
      local res = M.load_named(pc, name, { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) },
        { Pitch = tonumber(p), Yaw = tonumber(yw), Roll = tonumber(r) }, inst)
      log("levels: loading " .. name .. " as " .. tostring(res and safe(function() return res:GetWorldAssetPackageFName():ToString() end, "?")) .. " (host " .. inst .. ")")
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
  -- v100: the guest's level counter must reach the host's first instance number before the pieces load: the
  -- server drops a client whose level names differ from the host's. The old alignment never ran ("a and f()" kept
  -- one capture); it only worked while host and guest loaded the same save. Throwaway copies of a small piece, far
  -- below the ship and never shown, push the counter; they are dropped once the ship is in (a load and drop in one
  -- frame crashed the guest).
  local first = lines[1] or ""
  local want = tonumber(first:match("_LevelInstance_(%d+)$") or "")
  local cdo = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  local THROW = "/Game/Maps/Structure/hm_Divider_Glass"
  local function number_of(sl)
    local nm = safe(function() return sl:GetWorldAssetPackageFName():ToString() end, "") or ""
    return tonumber(nm:match("_LevelInstance_(%d+)$") or "")
  end
  local throw, aligned = {}, (want == nil)
  M.imported_at = nil
  local n, okn, same, i = 0, 0, 0, 0
  GT_loop(100, function()
    if not aligned then
      local t = safe(function() return cdo:LoadLevelInstance(pc, THROW, { X = 0, Y = 0, Z = -500000 }, { Pitch = 0, Yaw = 0, Roll = 0 }, {}) end)
      local k = t and number_of(t)
      -- never shown: a client that shows a level the host does not have is dropped by the server (visibility report)
      if t then
        pcall(function() t:SetShouldBeVisible(false) end); throw[#throw + 1] = t
        M.throwaway[safe(function() return t:GetFullName() end, "?")] = true
      end
      if not k then log("import: guest level counter unreadable, loading as is"); aligned = true
      -- shortcut: a guest counter already past the host's cannot go back (names will differ), when seen: load_named per piece
      elseif k + 1 >= want then
        aligned = true
        log("import: guest level counter at " .. (k + 1) .. " for the host's " .. want .. " (" .. #throw .. " throwaway levels)")
      end
      if #throw > 300 then log("import: guest level counter would not reach the host's"); aligned = true end
      return false
    end
    i = i + 1
    local line = lines[i]
    if not line then
      for _, t in ipairs(throw) do drop(t) end
      GT_loop(2000, function() local ok, err = pcall(M.guest_apply, log); if not ok then log("levels: apply error " .. tostring(err)) end; return false end)
      M.imported_at = os.time()
      -- v100: no listing any more: it always listed 0 on the guest, and with renamed copies it hung the guest
      log(string.format("import: %d/%d level instances requested, %d with the host's name", okn, n, same))
      return true
    end
    local name, x, y, z, p, yw, r, inst = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]*)$")
    if name then
      n = n + 1
      local ok, res = pcall(function() return cdo:LoadLevelInstance(pc, name, { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) },
        { Pitch = tonumber(p), Yaw = tonumber(yw), Roll = tonumber(r) }, {}) end)
      local good = ok and res and safe(function() return res:IsValid() end, false)
      if good then okn = okn + 1 end
      local mine = good and safe(function() return res:GetWorldAssetPackageFName():ToString() end, "") or ""
      mine = mine:match("[^/]+$") or ""
      if inst ~= "" and mine:lower() == inst:lower() then same = same + 1 end
      log(string.format("  load %s host=%s guest=%s -> %s", name, inst, mine, ok and (good and "ok" or "nil") or ("error: " .. tostring(res))))
    end
    return false
  end)
end
return M
