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
  for _, c in ipairs(FindAllOf("CrewMainCharacterCLASS_C") or {}) do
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

-- v109: speed and direction of a pawn from its moves every 100 ms (its replicated velocity does not reach the animation)
local function step(p, inst)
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
  pcall(function() inst.Speed = speed; inst.Direction = dir; inst.IsMoving = speed > 10 end)
end

local function tick(log)
  -- v109: the crew pilot on a planet (host's AI) walks animated on the guest too
  if _G.COOP_ROLE == "client" then
    for _, p in ipairs(FindAllOf("CrewPilotCharacter_C") or {}) do
      local inst = valid(p) and safe(function() return p.Mesh:GetAnimInstance() end)
      if valid(inst) then step(p, inst) end
    end
  end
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
          step(p, inst)
          local dead = safe(function() return p.IsDead end, false)
          pcall(function() inst.IsOnShip = true; inst.IsDead = dead end)
        end
      end
    end
  end
end

------------------------------------------------------------------ crew looks (v83)
-- The crew's looks (body male/female, suit, head, helmet) are set on the host only: on the guest every crew
-- member keeps the class defaults (sk_BodyMale, M_CrewSuitMain, a mask). The host sends, for each crew member,
-- "crw|x|y|slot=mesh:mat,mat;slot=..." every 3 s when it changed (and every 30 s anyway); the guest dresses the
-- crew member nearest that spot. Materials are the host's dynamic instances' parents (they carry no parameters).
local SLOTS = { "CharacterMesh0", "Head", "Helmet" }

local function path(o)
  if not valid(o) then return "-" end
  local mi = safe(function() return o.Parent end)
  if valid(mi) and safe(function() return o:GetClass():GetFName():ToString() end) == "MaterialInstanceDynamic" then o = mi end
  return safe(function() return o:GetFullName():match("^%S+%s+(.+)$") end, "-")
end

local function comps(c)
  local t = {}
  for _, cn in ipairs({ "SkeletalMeshComponent", "StaticMeshComponent" }) do
    local cls = StaticFindObject("/Script/Engine." .. cn)
    for _, e in ipairs(safe(function() return c:GetComponentsByClass(cls) end, {}) or {}) do
      local m = e.get and e:get() or e
      if valid(m) then t[safe(function() return m:GetFName():ToString() end, "?")] = m end
    end
  end
  return t
end

local function look(c)
  local cs, parts = comps(c), {}
  for _, k in ipairs(SLOTS) do
    local m = cs[k]
    if m then
      local mesh = safe(function() if k == "CharacterMesh0" then return m.SkeletalMesh end return m.StaticMesh end)
      local mats = {}
      for i = 0, safe(function() return m:GetNumMaterials() end, 0) - 1 do mats[#mats + 1] = path(m:GetMaterial(i)) end
      parts[#parts + 1] = k .. "=" .. path(mesh) .. ":" .. table.concat(mats, ",")
    end
  end
  return table.concat(parts, ";")
end

local sent, ticks = {}, 0
local function host_looks(log)
  ticks = ticks + 1
  local ch = package.loaded["channel"]
  if not ch then return end
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      local key = safe(function() return pc:GetFName():ToString() end, "?")
      local msgs, sig = {}, {}
      for _, c in ipairs(FindAllOf("CrewMainCharacterCLASS_C") or {}) do
        if valid(c) then
          local l = c:K2_GetActorLocation()
          local lk = look(c)
          sig[#sig + 1] = lk
          msgs[#msgs + 1] = string.format("crw|%.0f|%.0f|%s", l.X, l.Y, lk)
        end
      end
      local s = table.concat(sig, "#")
      if s ~= sent[key] or ticks % 10 == 0 then
        for _, m in ipairs(msgs) do ch.to_guest_quiet(pc, m) end
        if s ~= sent[key] then log("body: sent " .. #msgs .. " crew looks to the guest") end
        sent[key] = s
      end
    end
  end
end

local loaded = {}
local function load(p)
  if p == "-" then return nil end
  if loaded[p] == nil then loaded[p] = StaticFindObject(p) or safe(function() return LoadAsset(p) end) or false end
  return loaded[p] or nil
end

function M.on_crw(log, body)
  local x, y, rest = body:match("^crw|([%-%d]+)|([%-%d]+)|(.*)$")
  x, y = tonumber(x), tonumber(y)
  if not x then return end
  local best, bd
  for _, c in ipairs(FindAllOf("CrewMainCharacterCLASS_C") or {}) do
    if valid(c) then
      local l = c:K2_GetActorLocation()
      local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2
      if not bd or d < bd then best, bd = c, d end
    end
  end
  if not best or bd > 300 * 300 then return end
  local cs, changed = comps(best), false
  for slot, mesh, mats in rest:gmatch("([^=;]+)=([^:;]*):([^;]*)") do
    local m = cs[slot]
    if m then
      -- the body is skeletal, head and helmet static (reading the other field gives a non-nil empty object)
      local isk = slot == "CharacterMesh0"
      local cur = path(safe(function() if isk then return m.SkeletalMesh end return m.StaticMesh end))
      if cur ~= mesh then
        local o = load(mesh)
        pcall(function() if isk then m:SetSkeletalMesh(o, true) else m:SetStaticMesh(o) end end)
        changed = true
      end
      local i = 0
      for mp in (mats .. ","):gmatch("([^,]*),") do
        if mp ~= "" and mp ~= "-" and path(safe(function() return m:GetMaterial(i) end)) ~= mp then
          local o = load(mp)
          if o then pcall(function() m:SetMaterial(i, o) end); changed = true end
        end
        i = i + 1
      end
    end
  end
  if changed then log(string.format("body: crew member at %.0f,%.0f dressed as on the host", x, y)) end
end

function M.install(log)
  GT_loop(3000, function()
    if _G.COOP_ROLE == "host" then
      local ok, err = pcall(host_looks, log)
      if not ok and not M.err2 then M.err2 = true; log("body: crew looks error " .. tostring(err)) end
    end
    return false
  end)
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
