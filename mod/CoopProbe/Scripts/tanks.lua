-- v120: what the host's rescue tanks hold, copied to the guest. The tanks (BP_RescueTankClass, ship assault module)
-- and the ship assault terminal read Genesis_GameInstance.RescueTanksData, the game instance's own: on the guest
-- that is its own save's. The host sends "rtk|clone,female,tier,xp,ability,name;..." (one entry per tank, clone -1 =
-- empty) when it changes and every 30 s; the guest writes the fields (the name with FText, checked on the guest)
-- and redraws its tanks with the game's InitializeRescueTank. A tank being released is left alone: its opening ends
-- in SpawnRescuedClone, which must find it empty (v119).
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local FIELDS = { "CloneID", "IsFemale", "CloneTier", "Experience", "AlienAbilityId" }

------------------------------------------------------------------ host
function M.snapshot()
  local gi = FindFirstOf("Genesis_GameInstance_C")
  local arr = valid(gi) and safe(function() return gi.RescueTanksData end)
  local n = arr and safe(function() return arr:GetArrayNum() end, 0) or 0
  local parts = {}
  for i = 1, n do
    local e = arr[i] -- one element at a time: never read text fields of game structs in bulk
    local id = tonumber(safe(function() return e.CloneID end)) or -1
    local name = id >= 0 and safe(function() return e.Name:ToString() end, "") or ""
    parts[i] = string.format("%d,%d,%d,%d,%d,%s", id, safe(function() return e.IsFemale end, false) and 1 or 0,
      tonumber(safe(function() return e.CloneTier end)) or 0, tonumber(safe(function() return e.Experience end)) or 0,
      tonumber(safe(function() return e.AlienAbilityId end)) or 0, M.clean(name))
  end
  return table.concat(parts, ";")
end

-- a name that cannot break the message
function M.clean(s) return (tostring(s):gsub("[|;,%c]", " ")):sub(1, 40) end

local last, sent_at = {}, {}
local function host_tick(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local snap
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      snap = snap or M.snapshot()
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      if snap ~= "" and (last[k] ~= snap or os.time() - (sent_at[k] or 0) >= 30) and ch.to_guest_quiet(pc, "rtk|" .. snap) then
        if last[k] ~= snap then log("tanks: sent " .. snap) end
        last[k], sent_at[k] = snap, os.time()
      end
    end
  end
end

------------------------------------------------------------------ guest
-- "rtk|..." -> list of { CloneID, IsFemale, CloneTier, Experience, AlienAbilityId, Name }; nil when malformed
function M.parse(body)
  local rest = body:match("^rtk|(.+)$")
  if not rest then return nil end
  local t = {}
  for e in (rest .. ";"):gmatch("([^;]*);") do
    local id, f, tier, xp, ab, name = e:match("^(%-?%d+),([01]),(%-?%d+),(%-?%d+),(%-?%d+),([^,]*)$")
    if not id or #t >= 16 then return nil end
    t[#t + 1] = { CloneID = tonumber(id), IsFemale = f == "1", CloneTier = tonumber(tier), Experience = tonumber(xp),
      AlienAbilityId = tonumber(ab), Name = name }
  end
  return t
end

function M.on_msg(log, body)
  local list = M.parse(body)
  if not list then log("tanks: bad message"); return end
  ExecuteInGameThread(function()
    local gi = FindFirstOf("Genesis_GameInstance_C")
    local arr = valid(gi) and safe(function() return gi.RescueTanksData end)
    if not arr then return end
    local tanks, busy = {}, {}
    for _, tk in ipairs(FindAllOf("BP_RescueTankClass_C") or {}) do
      local idx = valid(tk) and tonumber(safe(function() return tk.RescueTankIndex end))
      if idx then
        tanks[#tanks + 1] = tk
        if safe(function() return tk.IsReleasing end, false) then busy[idx] = true end
      end
    end
    local changed = {}
    for i = 1, math.min(#list, safe(function() return arr:GetArrayNum() end, 0)) do
      local want, e = list[i], arr[i]
      if not busy[i - 1] then
        local diff = false
        for _, f in ipairs(FIELDS) do
          if safe(function() return e[f] end) ~= want[f] then diff = true; pcall(function() e[f] = want[f] end) end
        end
        if want.CloneID >= 0 and safe(function() return e.Name:ToString() end, "") ~= want.Name then
          diff = true
          pcall(function() e.Name = FText(want.Name) end)
        end
        if diff then changed[i - 1] = true end
      end
    end
    local n = 0
    for _, tk in ipairs(tanks) do
      local idx = tonumber(safe(function() return tk.RescueTankIndex end))
      if changed[idx] then n = n + 1; pcall(function() tk:InitializeRescueTank(idx) end) end
    end
    if next(changed) then log("tanks: rescue tanks from the host written, " .. n .. " redrawn") end
  end)
end

function M.install(log)
  GT_loop(3000, function()
    if _G.COOP_ROLE == "host" then pcall(host_tick, log) end
    return false
  end)
  log("tanks: installed")
end

return M
