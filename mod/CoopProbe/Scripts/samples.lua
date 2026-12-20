-- samples.lua (v95): alien samples (biomass, clone, weapon, ammo, ability) with two players.
-- A dead alien's samples are made by the game mode (AlienCharacterCLASS.SpawnSamples -> GameModeBase.AddSampleToSpawn),
-- which exists on the host only, and BP_SampleCLASS actors do not replicate: the guest saw none.
-- Host: every second, sends "smp|key|class path|x|y|z" for each new or moved sample and "smp-|key" when one is gone.
-- Guest: spawns a display copy of the class at that spot, without physics or collision (its own collector must not
-- take it: collecting is the host's work, on its copy of the guest's collector), and removes it on "smp-".
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local CLS = "BP_SampleCLASS_C"

-- host --------------------------------------------------------------------------------------------------------
local told = {} -- per guest controller name: key -> "x|y|z" last sent

local function host_tick(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local now = {}
  for _, s in ipairs(FindAllOf(CLS) or {}) do
    -- collected samples hide their mesh and fly to the collector: treat them as gone
    if valid(s) and safe(function() return s.BiomassMesh.bHiddenInGame end, false) == false
      and safe(function() return s.BiomassMesh:GetCollisionEnabled() end, 1) ~= 0 then
      local l = s:K2_GetActorLocation()
      now[string.format("%x", s:GetAddress())] = { s, string.format("%.0f|%.0f|%.0f", l.X, l.Y, l.Z), l }
    end
  end
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      local who = pc:GetFName():ToString()
      told[who] = told[who] or {}
      local t = told[who]
      for k, v in pairs(now) do
        local last = t[k]
        local moved = true
        if last then
          local x, y, z = last:match("^(%-?%d+)|(%-?%d+)|(%-?%d+)$")
          moved = math.abs(v[3].X - tonumber(x)) + math.abs(v[3].Y - tonumber(y)) + math.abs(v[3].Z - tonumber(z)) > 30
        end
        if moved then
          -- GetPathName fails on a class here; the full name is "BlueprintGeneratedClass <path>"
          local path = safe(function() return v[1]:GetClass():GetFullName():match("^%S+%s+(.+)$") end)
          if path and ch.to_guest_quiet(pc, "smp|" .. k .. "|" .. path .. "|" .. v[2]) then
            if not last then log("samples: -> " .. who .. " new " .. path:match("[%w_]+$") .. " at " .. v[2]) end
            t[k] = v[2]
          end
        end
      end
      for k in pairs(t) do
        if not now[k] and ch.to_guest_quiet(pc, "smp-|" .. k) then
          t[k] = nil
          log("samples: -> " .. who .. " gone " .. k)
        end
      end
    end
  end
end

-- guest -------------------------------------------------------------------------------------------------------
local copies = {} -- key -> actor

local function display_only(a)
  pcall(function() a.BiomassMesh:SetSimulatePhysics(false) end)
  pcall(function() a.BiomassMesh:SetCollisionEnabled(0) end)
  pcall(function() a:SetActorEnableCollision(false) end)
end

function M.on_msg(log, body)
  local gone = body:match("^smp%-|(%x+)$")
  if gone then
    local a = copies[gone]
    copies[gone] = nil
    if valid(a) then pcall(function() a:K2_DestroyActor() end) end
    log("samples: host sample " .. gone .. " gone")
    return
  end
  local k, path, x, y, z = body:match("^smp|(%x+)|([^|]+)|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
  if not k then return end
  local at = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
  local a = copies[k]
  if valid(a) then pcall(function() a:K2_SetActorLocation(at, false, {}, true) end); return end
  local cls = StaticFindObject(path)
  if not valid(cls) and LoadAsset then pcall(LoadAsset, path:match("^(.-)%.[^.]+$") or path); cls = StaticFindObject(path) end
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  local me
  for _, c in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do if valid(c) and c:IsLocallyControlled() then me = c end end
  if not (valid(cls) and valid(GS) and me) then log("samples: cannot show " .. path); return end
  local t = { Translation = at, Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
  a = safe(function() return GS:FinishSpawningActor(GS:BeginDeferredActorSpawnFromClass(me, cls, t, 1, nil), t) end)
  if not valid(a) then log("samples: spawn failed " .. path); return end
  display_only(a)
  copies[k] = a
  log("samples: showing " .. path:match("[%w_]+$") .. " at " .. x .. "," .. y .. "," .. z)
end

function M.install(log)
  GT_loop(1000, function()
    if _G.COOP_ROLE == "host" then
      local ok, err = pcall(host_tick, log)
      if not ok then log("samples: host error " .. tostring(err)) end
    end
    return false
  end)
  log("samples: installed")
end

return M
