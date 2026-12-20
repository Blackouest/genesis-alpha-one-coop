-- p0.lua (v92, host; v97 airlocks on the guest too): game Blueprints that ask for "player 0" get the right player.
-- Many Blueprints that run on the host call GameplayStatics.GetPlayerCharacter(self, 0) (or PlayerLibrary
-- GetEdenCharacter, which calls it with the caller as world context): on the server that is always the host, so an
-- alien attacking the guest never switches to attack mode, explosions only hurt the host, samples go to the host...
-- (list in docs/SINGLE_PLAYER.md). One post hook on GetPlayerCharacter looks at the world context object (the
-- Blueprint asking) and, for the classes below, returns another player:
--   enemy   : behaviour tree tasks of humanoid aliens -> the alien's Enemy when it is a player, else nearest player
--   owner   : weapons -> the player who holds it
--   oxygen  : airlocks -> a player in a no-oxygen area, else nearest
--   nearest : explosions, lichens, eggs, samples, pickups -> nearest player to the object
-- The game calls GetPlayerCharacter ~2000 times a second: the hook only reads properties (a UFunction call inside a
-- hook returns nothing), caches one rule per class, and does nothing with fewer than two players.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

local RULES = {
  BTT_DecideNextAction_C = "enemy", BTT_RogueTrooperDecideNextAction_C = "enemy",
  BP_Weapon_CLASS_C = "owner",
  BP_AirlockCLASS_C = "oxygen",
  BP_Explosion_CLASS_C = "nearest", BP_MagmanonGrenadeExplosion_C = "nearest", BP_MiniRakExplosion_C = "nearest",
  BP_AiWeaponClass_C = "nearest", BP_Projectile_Minion_C = "nearest",
  BP_PortareLichen_C = "nearest", BP_GustonLichen_C = "nearest", BP_EggNestAlienEgg_C = "nearest",
  BP_SampleCLASS_C = "nearest",
  BP_DefensesCaseClass_C = "nearest", BP_SchemePickupCLASS_C = "nearest", BP_SiteCLASS_C = "nearest", BP_ModuleUpgradeSlot_C = "nearest",
  BP_EnergyBarrierClass_C = "nearest", BP_AmmoInteraction_C = "nearest", BP_WeaponRackAmmunition_C = "nearest",
}
-- Left out on purpose: crew, guard bots, robots, Ida, ghost aliens: they ask for player 0 ~900 times a second only
-- to turn their health bar or head to the local screen (replacing it broke nothing in play but turned them away
-- from the host's camera).

local players = {}          -- live player pawns, refreshed every second outside the hook
-- v93: the hook crashed the host on the way back from a planet (it read player pawns the map change was destroying):
-- it stays quiet from the start of a trip until the new map has its players
local quiet_until = 0
local function quiet(s) quiet_until = os.time() + s; players = {} end
local class_rule = {}       -- class address -> rule or false
M.cname = {}
M.counts = {}

local function rule_of(obj)
  local cls = obj:GetClass()
  local key = cls:GetAddress()
  local r = class_rule[key]
  if r ~= nil then return r end
  r = false
  local c = cls
  for _ = 1, 12 do
    if not c or not c:IsValid() then break end
    local n = c:GetFName():ToString()
    if RULES[n] then r = RULES[n]; M.cname[key] = n; break end
    c = c:GetSuperStruct()
  end
  class_rule[key] = r
  return r
end

local function loc(actor)
  local l = actor.RootComponent.RelativeLocation
  return l.X, l.Y, l.Z
end

local function nearest(actor)
  local ok, x, y, z = pcall(loc, actor)
  if not ok then return nil end
  local best, bd
  for _, p in ipairs(players) do
    local okp, px, py, pz = pcall(loc, p)
    if okp then
      local d = (px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2
      if not bd or d < bd then best, bd = p, d end
    end
  end
  return best
end

local function is_player(o)
  if not o or not safe(function() return o:IsValid() end, false) then return false end
  for _, p in ipairs(players) do if p:GetAddress() == o:GetAddress() then return true end end
  return false
end

local function pick(obj, r)
  if r == "enemy" then
    local ai = obj.AIOwner
    if not (ai and ai:IsValid()) then return nil end
    local e = safe(function() return ai.Enemy end)
    if is_player(e) then return e end
    local pawn = safe(function() return ai.Pawn end)
    return pawn and pawn:IsValid() and nearest(pawn) or nil
  elseif r == "owner" then
    local o = safe(function() return obj.Owner end)
    if is_player(o) then return o end
    return nil
  elseif r == "oxygen" then
    for _, p in ipairs(players) do if safe(function() return p.IsInNoOxygenArea end, false) == true then return p end end
    return nearest(obj)
  else
    return nearest(obj)
  end
end

function M.install(log)
  local ok, err = pcall(RegisterHook, "/Script/Engine.GameplayStatics:GetPlayerCharacter", function(_, wc)
    -- v101 (away.lua): a shuttle leaving in "one on the planet" mode gets no player 0, so its own
    -- StartExpedition / StopExpedition (whole-server travel) is called on None and skipped
    local blk = _G.AWAY_BLOCK
    if blk and next(blk) then
      local okb, o = pcall(function() local o = wc:get(); local u = blk[o:GetAddress()]; if u and os.time() < u then return o end end)
      if okb and o then return o end
    end
    if #players < 2 or _G.P0_OFF or os.time() < quiet_until then return nil end
    local ok2, res = pcall(function()
      local obj = wc:get()
      if not obj or not obj:IsValid() then return nil end
      local r = rule_of(obj)
      if not r then return nil end
      -- v97: on the guest only the airlocks: they run on both machines, and there player 0 is the guest even when
      -- the host is the one going out (the guest got the oxygen mask in the middle of the ship)
      if _G.COOP_ROLE ~= "host" and r ~= "oxygen" then return nil end
      local p = pick(obj, r)
      if p then local k = M.cname[obj:GetClass():GetAddress()] or r; M.counts[k] = (M.counts[k] or 0) + 1 end
      return p
    end)
    if ok2 then return res end
    return nil
  end)
  log("p0: hook GetPlayerCharacter -> " .. (ok and "ok" or tostring(err)))
  for _, f in ipairs({ "StartExpedition", "StopExpedition" }) do
    local okh, e = pcall(RegisterHook, "/Script/Genesis.GenesisPlayerCharacter:" .. f, function() quiet(30) end)
    log("p0: quiet on " .. f .. " -> " .. (okh and "ok" or tostring(e)))
  end
  local n, last_world = 0, nil
  GT_loop(1000, function()
    local t = {}
    if not (_G.COOP_ROLE == "host" or _G.COOP_ROLE == "client") or os.time() < quiet_until then players = t; return false end
    local pc = FindFirstOf("PlayerController")
    local w = pc and safe(function() return pc:GetWorld():GetFullName() end)
    if w ~= last_world then last_world = w; quiet(10); return false end
    for _, p in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
      -- on the guest the host's pawn has no controller there
      local has_pc = _G.COOP_ROLE == "client" or safe(function() return p:GetController() end)
      if p:IsValid() and has_pc and not safe(function() return p.IsDead end, false) then t[#t + 1] = p end
    end
    players = t
    n = n + 1
    if n % 60 == 0 and next(M.counts) then
      local s = {}
      for k, v in pairs(M.counts) do s[#s + 1] = k .. "=" .. v end
      log("p0: player 0 replaced in the last minute: " .. table.concat(s, " "))
      M.counts = {}
    end
    return false
  end)
end

return M
