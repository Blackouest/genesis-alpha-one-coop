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

function M.export(log, nowrite)
  local pc, world = world_of_local_pc()
  if not world then log("export: no world"); return end
  local out, n = {}, 0
  world.StreamingLevels:ForEach(function(i, e)
    local sl = e:get()
    local pkg = safe(function() return sl.PackageNameToLoad:ToString() end, "")
    local asset = safe(function() return sl.WorldAsset:ToString() end, "")
    local lvl = safe(function() return sl:GetLoadedLevel() end)
    local lvlpkg = safe(function() return lvl:GetOuter():GetOuter():GetFName():ToString() end, "?")
    local inst = lvlpkg:match("([^/]+)$") or ""
    local t = sl.LevelTransform
    local loc, rot = t.Translation, t.Rotation
    local p, y, r = quat_to_rot(rot)
    local name = (pkg ~= "" and pkg ~= "None") and pkg or asset
    log(string.format("  [%d] pkg=%s asset=%s loadedPkg=%s loc=%.1f,%.1f,%.1f rot=%.1f,%.1f,%.1f",
      i, pkg, asset, lvlpkg, loc.X, loc.Y, loc.Z, p, y, r))
    table.insert(out, string.format("%s|%f|%f|%f|%f|%f|%f|%s", name, loc.X, loc.Y, loc.Z, p, y, r, inst))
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
function M.on_line(log, body)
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
  return true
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
  log(string.format("import: %d/%d level instances requested, %d with the host's name; listing every 1 s for 6 s", okn, n, same))
  local ticks = 0
  GT_loop(1000, function()
    ticks = ticks + 1
    ExecuteInGameThread(function() log("list t+" .. ticks .. "s"); M.export(log, true) end)
    return ticks >= 6
  end)
end
return M
