-- pilot.lua (v106, host): the shuttle's crew comes along in "away" mode and harvests by itself.
-- In a real expedition the game mode's SpawnCrew makes one CrewPilotCharacter per crew member of the shuttle at its
-- guard points, and 17 s after the start calls SetToHarvestAfterLoad; the pilot's own behaviour tree does the rest.
-- Here the same is done by hand. One piece needs the expedition game mode: the tree's FindBestResource reads its
-- AllResources list, so a hook answers with the nearest of fill.lua's resources (the preferred element first).
-- The crew member itself stays in the ship's shuttle, hidden, and gets the pilot's health and XP on the way back
-- (or dies there if the pilot died).
-- shortcut: the guest sees the pilots walk, not the harvesting animation and beam; send the state if missed.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local DIR = "/Game/EdenAlpha1/Blueprints/Ai/Civilian/CrewPilot/"
local FIND = DIR .. "BTT_FindRessource.BTT_FindRessource_C:FindBestResource"

M.pilots = {} -- { actor = pilot, crew = crew member aboard }
M.run = 0

-- hook: properties only, UFunction calls return nothing in here
local function find_best(ctx, found, res)
  local fill = package.loaded["fill"]
  if not fill or fill.full or #M.pilots == 0 then return end
  local p = ctx:get().CrewPilotCharacter
  local l = p.RootComponent.RelativeLocation
  local skip = {}
  local ig = p.ResourceTargetsToIgnore
  for i = 1, ig:GetArrayNum() do skip[ig[i]:GetAddress()] = true end
  local want = safe(function() return FindFirstOf("Genesis_GameInstance_C").SelectedPreferredElementID end, 0)
  local best, bd
  for _, r in ipairs(fill.resources) do
    if not r.done and valid(r.actor) and r.actor.Health > 0 and not skip[r.actor:GetAddress()] then
      local d = (r.x - l.X) ^ 2 + (r.y - l.Y) ^ 2 + (r.id == want and 0 or 1e12)
      if not bd or d < bd then best, bd = r.actor, d end
    end
  end
  if best then res:set(best); found:set(true) end
end

local hooked = false
local function hook(log)
  if hooked then return end
  pcall(LoadAsset, DIR .. "BTT_FindRessource")
  local ok, err = pcall(RegisterHook, FIND, function(...)
    local okf, e = pcall(find_best, ...)
    if not okf and not M.err then M.err = true; log("pilot: find error " .. tostring(e)) end
  end)
  hooked = ok
  log("pilot: hook FindBestResource -> " .. (ok and "ok" or tostring(err)))
end

-- shuttle: the landed one
function M.start(log, ctx, shuttle)
  M.run = M.run + 1
  local run = M.run
  local hb = FindFirstOf("BP_hangarBuilder_C")
  local list = valid(hb) and safe(function() return hb.WorkstationComponent.AssignedCrew end)
  local n = list and list:GetArrayNum() or 0
  if n == 0 then log("pilot: no crew assigned to the shuttle"); return end
  local path = DIR .. "CrewPilotCharacter"
  pcall(LoadAsset, path)
  local cls = StaticFindObject(path .. ".CrewPilotCharacter_C")
  if not valid(cls) then log("pilot: no pilot class"); return end
  hook(log)
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  for i = 1, math.min(n, 4) do
    local c = list[i]
    if valid(c) and c.CurrentWhereAbout == 1 and not c.IsDead then
      local ok, err = pcall(function()
        local l = shuttle["AI_PoiHarvesterGuard" .. i]:K2_GetComponentLocation()
        local t = { Translation = { X = l.X, Y = l.Y, Z = l.Z + 90 }, Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
        local p = GS:BeginDeferredActorSpawnFromClass(ctx, cls, t, 1, nil)
        GS:FinishSpawningActor(p, t)
        M.pilots[#M.pilots + 1] = { actor = p, crew = c }
        p:SetXP(c:GetXP())
        -- crew id 0: the member aboard keeps its own
        p:InitializeCrewCharacter(c.CloneID, c.CloneTier, c.IsFemale, c.Name, c.AlienAbilityID, 0, c.WeaponID)
        p.Job = 3
        p:UpdateCrewSuit()
        p.Health = c.Health
        c:SetActorHiddenInGame(true)
        c.bCanBeDamaged = false  -- not really aboard: the ship's aliens could kill it meanwhile
        c.CharacterMovement:DisableMovement()
      end)
      log("pilot: crew member " .. i .. " on the planet -> " .. (ok and "ok" or tostring(err)))
    end
  end
  GT_delay(17000, function()
    if run ~= M.run then return true end
    for _, e in ipairs(M.pilots) do if valid(e.actor) then pcall(function() e.actor:SetToHarvestAfterLoad() end) end end
    return true
  end)
end

function M.stop(log)
  M.run = M.run + 1
  for _, e in ipairs(M.pilots) do
    local p, c = e.actor, e.crew
    local alive = valid(p) and not p.IsDead
    if valid(c) then
      pcall(function() c:SetActorHiddenInGame(false); c.bCanBeDamaged = true; c.CharacterMovement:SetMovementMode(1, 0) end)
      if alive then
        pcall(function() c.Health = p.Health; c:SetXP(p:GetXP()) end)
      else
        -- the game's own death, as ReceiveDamage does it
        pcall(function() c.Health = 0; c:SetCharacterDead(); c:StartDestroyDelay(30); c:OnDeath() end)
      end
    end
    if valid(p) then
      pcall(function() if valid(p.CrewWeaponActor) then p.CrewWeaponActor:K2_DestroyActor() end end)
      pcall(function() p:K2_DestroyActor() end)
    end
    log("pilot: crew member back in the ship -> " .. (alive and "alive" or "dead"))
  end
  M.pilots = {}
end

return M
