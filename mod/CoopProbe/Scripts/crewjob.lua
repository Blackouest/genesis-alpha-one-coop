-- v116: which crew member works at which station, copied to the guest. The guest's crew assignment terminal reads
-- the station's WorkstationComponent.AssignedCrew and each crew member's WorkModule; neither is replicated (both
-- empty on the guest). Crew members have no shared id on the guest (no name, CloneID 0), so the host sends their
-- positions: "cjob|x,y,station key;x,y,-;..." (station key: the builder's location, as prod.lua), and the guest
-- takes its nearest crew member to each position.
-- shortcut: matching by position can swap two crew members standing together; harmless for the terminal's lists.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function key_of(v) return string.format("%d,%d,%d", math.floor(v.X + 0.5), math.floor(v.Y + 0.5), math.floor(v.Z + 0.5)) end

local function crew()
  local t = {}
  for _, c in ipairs(FindAllOf("CrewMainCharacterCLASS_C") or {}) do
    if valid(c) and not safe(function() return c.IsDead end, false) then t[#t + 1] = c end
  end
  return t
end

------------------------------------------------------------------ host
function M.snapshot()
  local parts = {}
  for _, c in ipairs(crew()) do
    local l = c:K2_GetActorLocation()
    local m = safe(function() return c.WorkModule end)
    parts[#parts + 1] = string.format("%.0f,%.0f,%s", l.X, l.Y, valid(m) and key_of(m:K2_GetActorLocation()) or "-")
  end
  return table.concat(parts, ";")
end

-- the jobs alone, to send only when they change (positions move all the time)
local function jobs_of(snap)
  local t = {}
  for e in snap:gmatch("[^;]+") do t[#t + 1] = e:match("^%-?%d+,%-?%d+,(.*)$") or e end
  return table.concat(t, ";")
end
M.jobs_of = jobs_of

local last, sent_at = {}, {}
local function host_tick(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local snap
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      snap = snap or M.snapshot()
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      -- again every 20 s anyway: the guest may not have every crew member yet when it changes
      local due = os.time() - (sent_at[k] or 0) >= 20
      if (last[k] ~= jobs_of(snap) or due) and ch.to_guest_quiet(pc, "cjob|" .. snap) then
        if last[k] ~= jobs_of(snap) then log("crewjob: sent " .. snap) end
        last[k], sent_at[k] = jobs_of(snap), os.time()
      end
    end
  end
end

------------------------------------------------------------------ guest
-- "cjob|..." -> list of { x, y, key or nil }; nil when malformed
function M.parse(body)
  local rest = body:match("^cjob|(.*)$")
  if not rest then return nil end
  local t = {}
  for e in rest:gmatch("[^;]+") do
    local x, y, k = e:match("^(%-?%d+),(%-?%d+),(.+)$")
    if not x then return nil end
    if k ~= "-" and not k:match("^%-?%d+,%-?%d+,%-?%d+$") then return nil end
    t[#t + 1] = { x = tonumber(x), y = tonumber(y), key = k ~= "-" and k or nil }
  end
  return t
end

-- each entry gets the nearest crew member not taken yet; returns { [entry index] = crew index }
function M.match(entries, spots)
  local used, out = {}, {}
  for i, e in ipairs(entries) do
    local best, bd
    for j, s in ipairs(spots) do
      if not used[j] then
        local d = (s.x - e.x) ^ 2 + (s.y - e.y) ^ 2
        if not bd or d < bd then best, bd = j, d end
      end
    end
    if best then used[best] = true; out[i] = best end
  end
  return out
end

function M.on_msg(log, body)
  local entries = M.parse(body)
  if not entries then log("crewjob: bad message"); return end
  ExecuteInGameThread(function()
    local cs = crew()
    local spots = {}
    for j, c in ipairs(cs) do local l = c:K2_GetActorLocation(); spots[j] = { x = l.X, y = l.Y } end
    -- FindAllOf takes exact class names: reach the builders (many classes) through their station component
    local builders = {}
    for _, wc in ipairs(FindAllOf("WorkstationComponent_C") or {}) do
      local b = valid(wc) and safe(function() return wc:GetOwner() end)
      if valid(b) then builders[key_of(b:K2_GetActorLocation())] = b end
    end
    local per = {} -- builder key -> crew list
    for i, j in pairs(M.match(entries, spots)) do
      local b = entries[i].key and builders[entries[i].key]
      pcall(function() cs[j].WorkModule = b end)
      if b then per[entries[i].key] = per[entries[i].key] or {}; table.insert(per[entries[i].key], cs[j]) end
    end
    local n = 0
    for k, b in pairs(builders) do
      local list = safe(function() return b.WorkstationComponent.AssignedCrew end)
      if list then
        pcall(function() list:Empty() end)
        for i, c in ipairs(per[k] or {}) do if pcall(function() list[i] = c end) then n = n + 1 end end
      end
    end
    log("crewjob: " .. #entries .. " crew from the host, " .. n .. " assigned on " .. #cs .. " local crew")
  end)
end

function M.install(log)
  GT_loop(3000, function()
    if _G.COOP_ROLE == "host" then pcall(host_tick, log) end
    return false
  end)
  log("crewjob: installed")
end

return M
