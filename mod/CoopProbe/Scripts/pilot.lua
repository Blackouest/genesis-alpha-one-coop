-- pilot.lua (v106, host): the shuttle's crew comes along in "away" mode and harvests by itself.
-- In a real expedition the game mode's SpawnCrew makes one CrewPilotCharacter per crew member of the shuttle at its
-- guard points, and 17 s after the start calls SetToHarvestAfterLoad; the pilot's own behaviour tree does the rest.
-- Here the same is done by hand. One piece needs the expedition game mode: the tree's FindBestResource reads its
-- AllResources list, so a hook answers with the nearest of fill.lua's resources (the preferred element first).
-- The crew member itself stays in the ship's shuttle, hidden, and gets the pilot's health and XP on the way back
-- (or dies there if the pilot died).
-- v109, guest view: the host sends each pilot's harvesting state when it changes (`pil|x|y|1|rx|ry`, the rock's
-- spot, or `pil|x|y|0`); the guest's copy aims its own beam at its copy of that rock (UpdateCollectorBeam) and plays
-- the game's drilling montage. Its walk is animated by body.lua (speed and direction fed every 100 ms).
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local DIR = "/Game/EdenAlpha1/Blueprints/Ai/Civilian/CrewPilot/"
local DRILL = "/Game/Characters/Crew/CrewPilots/mon_ressourceDrilling02"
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
        M.pilots[#M.pilots + 1] = { actor = p, crew = c, x = l.X, y = l.Y }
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
  -- v109: harvesting state to the guest
  GT_loop(300, function()
    if run ~= M.run then return true end
    local fill = package.loaded["fill"]
    for _, e in ipairs(M.pilots) do
      local h = valid(e.actor) and safe(function() return e.actor.IsHarvesting end, false) or false
      if h ~= (e.sent or false) then
        e.sent = h
        local l = safe(function() return e.actor:K2_GetActorLocation() end)
        local msg
        if h then
          local t = safe(function() return e.actor.ResourceTarget:GetAddress() end)
          for _, rr in ipairs(fill and fill.resources or {}) do
            if t and valid(rr.actor) and rr.actor:GetAddress() == t then msg = string.format("pil|%.0f|%.0f|1|%.0f|%.0f", l.X, l.Y, rr.x, rr.y) end
          end
        elseif l then
          msg = string.format("pil|%.0f|%.0f|0", l.X, l.Y)
        end
        if msg and fill then fill.guests_send(msg) end
      end
    end
    return false
  end)
  -- v118: the game's BTT_FindRessource calls SetIsHarvesterFull when FindBestResource finds nothing: the pilot then
  -- goes stand-by at the shuttle for good (the v108 "stuck in the landed shuttle"). In away mode "nothing" can be
  -- an early search, or rocks put on the ignore list while the far planet's navmesh was not built yet. While the
  -- shuttle's cargo is not full and rocks are left, undo it: empty the ignore list if it covers them all, clear the
  -- flag and leave stand-by (SetIsOnStandBy -> UpdateCurrentPilotState, state 0); the tree then searches again.
  GT_loop(5000, function()
    if run ~= M.run then return true end
    local fill = package.loaded["fill"]
    if not fill or fill.full then return false end
    for _, e in ipairs(M.pilots) do
      local p = e.actor
      if valid(p) and not safe(function() return p.IsDead end, true) and safe(function() return p.IsHarvesterFull end, false) then
        local ok, err = pcall(function()
          local ig = p.ResourceTargetsToIgnore
          local skip = {}
          for i = 1, ig:GetArrayNum() do skip[ig[i]:GetAddress()] = true end
          local left, free = 0, 0
          for _, r in ipairs(fill.resources) do
            if not r.done and valid(r.actor) and r.actor.Health > 0 then
              left = left + 1
              if not skip[r.actor:GetAddress()] then free = free + 1 end
            end
          end
          if left == 0 then return end
          if free == 0 then ig:Empty() end
          p.IsHarvesterFull = false
          p:SetIsOnStandBy(false)
          log(string.format("pilot: marked full with %d rocks left (%d ignored) -> harvesting again", left, left - free))
        end)
        if not ok then log("pilot: unstick error " .. tostring(err)) end
      end
    end
    return false
  end)
end

-- guest: the host's pilot started or stopped harvesting
function M.on_msg(log, body)
  local x, y, on, rx, ry = body:match("^pil|(%-?%d+)|(%-?%d+)|([01])|?(%-?%d*)|?(%-?%d*)$")
  if not x then return end
  x, y = tonumber(x), tonumber(y)
  local p, pd
  for _, c in ipairs(FindAllOf("CrewPilotCharacter_C") or {}) do
    local l = valid(c) and safe(function() return c:K2_GetActorLocation() end)
    if l then local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2; if not pd or d < pd then p, pd = c, d end end
  end
  if not p or pd > 1000 ^ 2 then log("pilot: no pilot copy near " .. x .. "," .. y); return end
  local inst = safe(function() return p.Mesh:GetAnimInstance() end)
  if on == "1" then
    local res
    for _, rr in ipairs((package.loaded["fill"] or {}).resources or {}) do
      if math.abs(rr.x - tonumber(rx)) < 5 and math.abs(rr.y - tonumber(ry)) < 5 then res = rr.actor end
    end
    if valid(res) then pcall(function() p.ResourceTarget = res end) end
    local okb = valid(res) and pcall(function() p:UpdateCollectorBeam(true) end)
    local mon = StaticFindObject(DRILL .. ".mon_ressourceDrilling02") or safe(function() return LoadAsset(DRILL) end)
    -- the game's PlayCustomNPCAnimMontage ran but played nothing on the copy: the engine's own call
    local okm = valid(inst) and valid(mon) and pcall(function() inst:Montage_Play(mon, 1.0, 0, 0.0, true) end)
    log("pilot: copy harvesting, beam " .. tostring(okb) .. ", drilling " .. tostring(okm) .. " playing "
      .. tostring(safe(function() return inst:IsAnyMontagePlaying() end)))
  else
    pcall(function() p:UpdateCollectorBeam(false) end)
    if valid(inst) then pcall(function() inst:StopCrewCustomAnimMonate() end) end
  end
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
