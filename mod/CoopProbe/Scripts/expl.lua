-- expl.lua (v98): explosions (grenades, MiniRak, alien and robot explosions) seen and heard on the guest.
-- BP_Explosion_CLASS actors are spawned on the host and do not replicate: their damage (ApplyRadialDamageWithFalloff,
-- host only) already reaches the guest, but the guest saw and heard nothing (a grenade killed it silently).
-- Host: every 250 ms, sends "expl|class path|x|y|z|yaw" once for each new explosion.
-- Guest: spawns the same class there with its damage set to 0 (a copy spawned on the guest has authority there
-- and would run its own damage on the guest's pawn): particles, sound, decal and camera shake only.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local CLS = "BP_Explosion_CLASS_C"

-- host --------------------------------------------------------------------------------------------------------
local sent = {} -- explosion address -> true while it exists (addresses are reused after it is gone)

local function host_tick(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local now, fresh = {}, {}
  for _, e in ipairs(FindAllOf(CLS) or {}) do
    if valid(e) then
      local k = e:GetAddress()
      now[k] = true
      if not sent[k] then fresh[#fresh + 1] = e end
    end
  end
  sent = now
  if #fresh == 0 then return end
  for _, e in ipairs(fresh) do
    local path = safe(function() return e:GetClass():GetFullName():match("^%S+%s+(.+)$") end)
    local l = safe(function() return e:K2_GetActorLocation() end)
    local yaw = safe(function() return e:K2_GetActorRotation().Yaw end, 0)
    if path and l then
      local msg = string.format("expl|%s|%.0f|%.0f|%.0f|%.0f", path, l.X, l.Y, l.Z, yaw)
      for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
        if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then ch.to_guest_quiet(pc, msg) end
      end
      log("expl: sent " .. path:match("[%w_]+$") .. string.format(" at %.0f,%.0f,%.0f", l.X, l.Y, l.Z))
    end
  end
end

-- guest -------------------------------------------------------------------------------------------------------
function M.on_msg(log, body)
  local path, x, y, z, yaw = body:match("^expl|([^|]+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
  if not path then return end
  local cls = StaticFindObject(path)
  if not valid(cls) and LoadAsset then pcall(LoadAsset, path:match("^(.-)%.[^.]+$") or path); cls = StaticFindObject(path) end
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  local me
  for _, c in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do if valid(c) and c:IsLocallyControlled() then me = c end end
  if not (valid(cls) and valid(GS) and me) then log("expl: cannot show " .. path); return end
  local h = math.rad(tonumber(yaw)) / 2
  local t = { Translation = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) },
    Rotation = { X = 0, Y = 0, Z = math.sin(h), W = math.cos(h) }, Scale3D = { X = 1, Y = 1, Z = 1 } }
  local e = safe(function() return GS:BeginDeferredActorSpawnFromClass(me, cls, t, 1, nil) end)
  if not valid(e) then log("expl: spawn failed " .. path); return end
  -- before BeginPlay: no damage from the guest's copy (the host's explosion did it)
  for _, f in ipairs({ "BaseDamage", "MinimumDamage", "DamageInnerRadius", "DamageOuterRadius" }) do pcall(function() e[f] = 0 end) end
  pcall(function() e.IsDamageOverTime = false end)
  pcall(function() GS:FinishSpawningActor(e, t) end)
  log("expl: showing " .. path:match("[%w_]+$") .. " at " .. x .. "," .. y .. "," .. z)
end

function M.install(log)
  GT_loop(250, function()
    if _G.COOP_ROLE == "host" then
      local ok, err = pcall(host_tick, log)
      if not ok then log("expl: host error " .. tostring(err)) end
    end
    return false
  end)
  log("expl: installed")
end

return M
