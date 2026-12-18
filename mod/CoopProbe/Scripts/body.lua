-- body.lua (v82, host and guest): a third-person body for the other player.
-- The player pawn has a third-person mesh (CharacterMesh0 = sk_BodyMale: body only, no head, no animation,
-- hidden, owner-no-see); only the first-person arms (Mesh2P, only-owner-see) are drawn, so the other player was
-- a floating weapon. Here, on each window and for the other player's pawn only, that mesh gets a crew member's
-- whole body (SK_CyberWarrior_Body, same UE4 mannequin skeleton, its materials) and the crew's animation
-- (HumanoidsAnimBP), made visible. That animation takes its speed from a crew member, so the mod feeds it the
-- pawn's speed, direction and death every 100 ms.
-- shortcut: everyone gets the same male crew body, not the captain's own clone (species, tier, sex); the weapon
-- still floats at the first-person hand (re-attaching it would replicate to its owner).
local M = {}

local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local BODY = "SK_CyberWarrior_Body"
local BODY_PATH = "/Game/Characters/AlienHumanoids/CyberWarrior/Meshes/Parts/SK_CyberWarrior_Body.SK_CyberWarrior_Body"
local ABP = "/Game/Animations/Humanoids/HumanoidsAnimBP.HumanoidsAnimBP_C"
local last = {} -- pawn address -> {x, y}

-- a crew member wearing that body, for its materials (on the host only: the guest's crew all show the
-- default sk_BodyMale, their looks are not replicated)
local function crew_body()
  for _, c in ipairs(FindAllOf("CrewCharacterClass_C") or {}) do
    local m = valid(c) and safe(function() return c.Mesh end)
    if valid(m) and safe(function() return m.SkeletalMesh:GetFName():ToString() end) == BODY then return m end
  end
end

local function dress(log, p, m)
  local body = StaticFindObject(BODY_PATH) or safe(function() return LoadAsset(BODY_PATH) end)
  local abp = StaticFindObject(ABP) or safe(function() return LoadAsset(ABP) end)
  if not (valid(body) and valid(abp)) then log("body: no body (" .. tostring(valid(body)) .. ") or animation (" .. tostring(valid(abp)) .. ") yet"); return false end
  local src = crew_body()
  local ok, err = pcall(function()
    m:SetSkeletalMesh(body, true)
    if valid(src) then for k = 0, src:GetNumMaterials() - 1 do m:SetMaterial(k, src:GetMaterial(k)) end end
    m:SetAnimClass(abp)
    m:SetHiddenInGame(false, true)
    m:SetVisibility(true, true)
  end)
  log("body: other player's pawn dressed as " .. safe(function() return m.SkeletalMesh:GetFName():ToString() end, "?") .. (valid(src) and " with a crew member's materials" or "") .. " -> " .. (ok and "ok" or tostring(err)))
  return ok
end

local function tick(log)
  for _, p in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(p) and not safe(function() return p:IsLocallyControlled() end, true) and valid(safe(function() return p.PlayerState end)) then
      local m = safe(function() return p.Mesh end)
      if valid(m) then
        local sk = safe(function() return m.SkeletalMesh:GetFName():ToString() end)
        local inst = safe(function() return m:GetAnimInstance() end)
        if sk ~= BODY or not valid(inst) or inst:GetClass():GetFName():ToString() ~= "HumanoidsAnimBP_C" then
          M.tries = (M.tries or 0) + 1
          if M.tries % 50 == 1 then dress(log, p, m) end -- every 5 s until a crew member is there to copy
        else
          local a = p:GetAddress()
          local l, r = p:K2_GetActorLocation(), p:K2_GetActorRotation()
          local o = last[a]
          local dx, dy = o and l.X - o[1] or 0, o and l.Y - o[2] or 0
          last[a] = { l.X, l.Y }
          local speed = math.sqrt(dx * dx + dy * dy) / 0.1
          if speed > 2000 then speed = 0 end -- a teleport, not a step
          local dir = 0
          if speed > 10 then
            dir = math.deg(math.atan(dy, dx)) - r.Yaw
            dir = (dir + 180) % 360 - 180
          end
          local dead = safe(function() return p.IsDead end, false)
          pcall(function()
            inst.Speed = speed; inst.Direction = dir; inst.IsMoving = speed > 10
            inst.IsOnShip = true; inst.IsDead = dead
          end)
        end
      end
    end
  end
end

function M.install(log)
  GT_loop(100, function()
    if _G.COOP_ROLE == "host" or _G.COOP_ROLE == "client" then
      local ok, err = pcall(tick, log)
      if not ok and not M.err_logged then M.err_logged = true; log("body: error " .. tostring(err)) end
    end
    return false
  end)
  log("body: installed")
end

return M
