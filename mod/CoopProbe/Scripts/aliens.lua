-- aliens.lua (v85, host): aliens go for the nearest player, not always the host.
-- AlienMainControllerCLASS.FindEnemy picks among the perceived enemies, but keeps player 0 (GetPlayerCharacter(0)
-- = the host on the host) whenever it perceives it within 1800: an alien next to the guest kept targeting the
-- host. After FindEnemy (UE4SS hooks on Blueprint functions run after them), when the host is perceived within
-- 1800 and a living perceived player is nearer, the mod puts that player into its NewEnemy / EnemyChanged out
-- values (the out values can be set there but not read: NewEnemy reads as an invalid object).
-- Inside the hook only properties are read (UFunction calls return nothing there): positions come from
-- RootComponent.RelativeLocation (world position for an unattached pawn).
-- v86: an alien's death is not replicated (the guest's copy kept standing with full health, then stayed as a ghost
-- at 0,0,0 once the host removed it). The host sends "adie|x|y|z" when an alien dies; the guest plays the game's
-- death visuals on its nearest copy and hides it once the host's removal leaves it at the origin.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local FN = "/Game/EdenAlpha1/Blueprints/Ai/Alien/AlienMainControllerCLASS.AlienMainControllerCLASS_C:FindEnemy"

local function is_player(o)
  return valid(o) and safe(function() return o:GetFName():ToString():find("^Eden_PlayerCharacter_C") ~= nil end, false)
end
local function pos(o) return safe(function() return o.RootComponent.RelativeLocation end) end
local function d2(a, b) return (a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2 end

-- the nearest living player among the perceived actors, and the distance to it (squared), or nil
function M.nearest_player(me, list)
  local best, bd
  for _, o in ipairs(list) do
    if is_player(o) and not safe(function() return o.IsDead end, false) then
      local p = pos(o)
      if p then
        local d = d2(p, me)
        if not bd or d < bd then best, bd = o, d end
      end
    end
  end
  return best, bd
end

local function hook(log)
  local n = 0
  local ok, err = pcall(function()
    RegisterHook(FN, function(self, perceived, changed, newenemy)
      if _G.COOP_ROLE ~= "host" then return end
      local list, host = {}, nil
      safe(function() local a = perceived:get(); for i = 1, #a do list[#list + 1] = a[i] end end)
      for _, o in ipairs(list) do
        if M.host_addr and is_player(o) and o:GetAddress() == M.host_addr then host = o end
      end
      if not host then return end -- no host perceived: the game's own nearest-enemy choice is fair
      local c = safe(function() return self:get() end)
      local me = c and pos(safe(function() return c.Pawn end))
      local hp = pos(host)
      if not (me and hp) or d2(hp, me) > 1800 * 1800 then return end
      local best = M.nearest_player(me, list)
      if best and best:GetAddress() ~= host:GetAddress() then
        newenemy:set(best)
        changed:set(true)
        n = n + 1
        if n <= 3 or n % 50 == 0 then log("aliens: target set to the nearest player " .. best:GetFName():ToString() .. " (" .. n .. ")") end
      end
    end)
  end)
  log("aliens: hook FindEnemy -> " .. (ok and "ok" or tostring(err)))
end

local CLS = "AlienCharacterCLASS_C"
local dead_sent = {}
local function host_deaths(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local msgs = {}
  for _, a in ipairs(FindAllOf(CLS) or {}) do
    if valid(a) and safe(function() return a.IsDead end, false) then
      local k = a:GetAddress()
      if not dead_sent[k] then
        dead_sent[k] = true
        local l = a:K2_GetActorLocation()
        msgs[#msgs + 1] = string.format("adie|%.0f|%.0f|%.0f", l.X, l.Y, l.Z)
      end
    end
  end
  if #msgs == 0 then return end
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      for _, m in ipairs(msgs) do ch.to_guest_quiet(pc, m) end
    end
  end
  log("aliens: -> " .. table.concat(msgs, " "))
end

local dying = {}
function M.on_adie(log, body)
  local x, y, z = body:match("^adie|([%-%d]+)|([%-%d]+)|([%-%d]+)$")
  if not x then return end
  local p = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
  local best, bd
  for _, a in ipairs(FindAllOf(CLS) or {}) do
    if valid(a) and not safe(function() return a.IsDead end, false) then
      local d = d2(a:K2_GetActorLocation(), p)
      if not bd or d < bd then best, bd = a, d end
    end
  end
  if not best or bd > 400 * 400 then log("aliens: death at " .. x .. "," .. y .. " but no alien there"); return end
  safe(function() best.IsDead = true; best.Health = 0 end)
  local ok = pcall(function() best:AttemptToLetCharacterDieVisuals() end)
  dying[#dying + 1] = best
  log("aliens: " .. best:GetFName():ToString() .. " dies (visuals " .. tostring(ok) .. ")")
end

-- the host's removal of a dead alien leaves the guest's copy at the origin: hide it there
local function guest_ghosts()
  for i = #dying, 1, -1 do
    local a = dying[i]
    if not valid(a) then table.remove(dying, i)
    else
      local l = a:K2_GetActorLocation()
      if math.abs(l.X) + math.abs(l.Y) + math.abs(l.Z) < 1 then
        pcall(function() a:SetActorHiddenInGame(true) end)
        table.remove(dying, i)
      end
    end
  end
end

-- the alien controller Blueprint is loaded with the first alien: hook it once it exists
function M.install(log)
  -- the host's own pawn, found outside the hook (function calls inside it return nothing); a new pawn after a
  -- promotion is picked up within 2 s
  GT_loop(2000, function()
    if _G.COOP_ROLE ~= "host" then return false end
    for _, p in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
      if valid(p) and safe(function() return p:IsLocallyControlled() end, false) then M.host_addr = p:GetAddress() end
    end
    return false
  end)
  GT_loop(500, function()
    if _G.COOP_ROLE == "host" then host_deaths(log) elseif #dying > 0 then guest_ghosts() end
    return false
  end)
  GT_loop(5000, function()
    if _G.COOP_ROLE ~= "host" or not valid(StaticFindObject(FN)) then return false end
    hook(log)
    return true
  end)
end

return M
