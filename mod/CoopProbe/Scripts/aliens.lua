-- aliens.lua (v85, host): aliens go for the nearest player, not always the host.
-- AlienMainControllerCLASS.FindEnemy picks among the perceived enemies, but keeps player 0 (GetPlayerCharacter(0)
-- = the host on the host) whenever it perceives it within 1800: an alien next to the guest kept targeting the
-- host. After FindEnemy (UE4SS hooks on Blueprint functions run after them), when the host is perceived within
-- 1800 and a living perceived player is nearer, the mod puts that player into its NewEnemy / EnemyChanged out
-- values (the out values can be set there but not read: NewEnemy reads as an invalid object).
-- Inside the hook only properties are read (UFunction calls return nothing there): positions come from
-- RootComponent.RelativeLocation (world position for an unattached pawn).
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
  GT_loop(5000, function()
    if _G.COOP_ROLE ~= "host" or not valid(StaticFindObject(FN)) then return false end
    hook(log)
    return true
  end)
end

return M
