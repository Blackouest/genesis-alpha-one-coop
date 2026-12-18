-- v29 (guest): find where the local fire stops, and force the local shot if the game's gate blocks it.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
M.installed, M.count, M.last_force = false, {}, 0
M.shot_seen = false

local function me()
  for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(ch) and safe(function() return ch:IsLocallyControlled() end, false) then return ch end
  end
end

local function classpath(obj)
  local cls = obj and safe(function() return obj:GetClass() end)
  return cls and safe(function() return cls:GetFullName():match("^%S+%s+(.+)$") end)
end

local function hook(log, path, fname, tag)
  local ok, err = pcall(function()
    RegisterHook(path .. ":" .. fname, function(ctx)
      local o = safe(function() return ctx:get() end)
      local mine = true
      if tag == "pawn" then mine = o and safe(function() return o:IsLocallyControlled() end, false) end
      if not mine then return end
      M.count[fname] = (M.count[fname] or 0) + 1
      if fname == "PlayerShootsWeapon" or fname == "ShootWeapon" then M.shot_seen = true end
      if M.count[fname] <= 2 then log("firediag: " .. fname .. " #" .. M.count[fname]) end
    end)
  end)
  log("firediag: hook " .. fname .. " -> " .. (ok and "ok" or tostring(err)))
end

local function snapshot(p)
  local names = { "BlockActionFPSPlayerInput", "IsMenuModeActive", "PrimaryActionIsPressed", "SecondaryActionIsPressed",
    "IsWeaponEquiped", "IsDead", "IsChangingWeapon", "IsObjectAheadOfPlayer", "IsLostInSpace", "IsAutoFireing" }
  local t = {}
  for _, n in ipairs(names) do table.insert(t, n .. "=" .. tostring(safe(function() return p[n] end))) end
  local w = safe(function() return p.CurrentWeaponInUse end)
  local wid = valid(w) and safe(function() return w.WeaponID end)
  table.insert(t, "weapon=" .. (valid(w) and w:GetFName():ToString() or "none") .. " id=" .. tostring(wid))
  if wid then
    local a = safe(function() return p.PlayerState.Ammunition[wid + 1] end)
    table.insert(t, "ammo[id]=" .. tostring(a))
    table.insert(t, "owner=" .. tostring(safe(function() return w.WeaponOwner:GetFName():ToString() end)))
  end
  return table.concat(t, " ")
end

function M.install(log)
  if M.installed then return end
  -- v40: no hooks any more (the game never shoots locally on the guest, v29); suspected in the
  -- 2026-11-08 guest crashes right after the guest flow. Forced local shot only.
  if not M.with_hooks then M.installed = true; log("firediag: forced local shot only (no hooks)"); return end
  local p = me(); if not p then return end
  local pp = classpath(p)
  local w = safe(function() return p.CurrentWeaponInUse end)
  if not pp then return end
  for _, f in ipairs({ "AttemptToUpdatePrimaryAction", "PlayerHoldsWeaponTrigger", "PlayerShootsWeapon" }) do hook(log, pp, f, "pawn") end
  local wp = "/Game/EdenAlpha1/Blueprints/Weapons/BP_Weapon_CLASS.BP_Weapon_CLASS_C"
  if not valid(StaticFindObject(wp)) then wp = (pp:match("^(/Game/[^/]+/)") or "/Game/") .. "Blueprints/Weapons/BP_Weapon_CLASS.BP_Weapon_CLASS_C" end
  log("firediag: weapon base class " .. wp .. " found=" .. tostring(valid(StaticFindObject(wp))))
  for _, f in ipairs({ "ShootWeapon", "ReduceAmmo", "ShootProjectile", "WeaponShotEffects" }) do hook(log, wp, f, "weapon") end
  M.installed = true
end

-- called by actions.lua for every local Fire action on the guest
-- v59: both PC_Fire input events (_24, _25) reach the hooks together on press AND on release, so the
-- host got press+release at once (one shot per press, no auto-fire). The trigger state now comes from the
-- guest's real mouse button: "fire|1" on press, "fire|0" on release; the host drives its copy of the guest
-- pawn with the game's own AttemptToUpdatePrimaryAction (its auto-fire loop runs there).
-- shortcut: only the left mouse button is watched (no gamepad trigger); add RightTrigger if pads are used.
local LMB = nil
local function trigger_down(p)
  LMB = LMB or { KeyName = FName("LeftMouseButton") }
  local pc = safe(function() return p:GetController() end)
  return valid(pc) and safe(function() return pc:IsInputKeyDown(LMB) end, false) or false
end

local function local_shot(log, p)
  local ok, err = pcall(function() p:PlayerShootsWeapon() end)
  M.forced = (M.forced or 0) + 1
  if M.forced <= 3 or not ok then log("firediag: local shot #" .. M.forced .. ": " .. (ok and "ok" or tostring(err))) end
  return ok
end

function M.on_fire(log, name)
  local p = me(); if not p then return end
  if M.held or not trigger_down(p) then return end -- a release, or a second event of the same press
  M.held = true
  -- v72: in menu mode (PDA screen) the game presses its WidgetInteraction pointer instead of shooting;
  -- that input path never runs on the guest, so do it here (clicks on the PDA's buttons)
  if safe(function() return p.IsMenuModeActive end) == true then
    pcall(function() p.WidgetInteraction:PressPointerKey(LMB) end)
    GT_loop(50, function()
      if trigger_down(p) then return false end
      pcall(function() p.WidgetInteraction:ReleasePointerKey(LMB) end)
      M.held = false
      return true
    end)
    return
  end
  M.presses = (M.presses or 0) + 1
  if M.presses <= 2 then log("firediag: press | " .. snapshot(p)) end
  local ch = package.loaded["channel"]
  if ch then ch.to_host(log, "fire|1") end
  -- the game's auto-fire loop (PlayerShootsWeapon every RateOfFire while pressed, weapons with HasAutofire)
  -- never runs on the guest's own pawn: shoot locally once, then again at the weapon's rate while held
  local w0 = safe(function() return p.CurrentWeaponInUse end)
  local auto = valid(w0) and safe(function() return w0.HasAutofire end, false)
  local ms = math.max(50, math.floor((safe(function() return w0.RateOfFire end, 0.1) or 0.1) * 1000))
  local wid0 = valid(w0) and safe(function() return w0.WeaponID end) or nil
  local n, waited = 0, 0
  if valid(w0) then if local_shot(log, p) then n = 1 end else log("firediag: no local weapon in hand") end
  GT_loop(50, function()
    if not trigger_down(p) then
      M.held = false
      if ch then ch.to_host(log, "fire|0") end
      if auto then log("firediag: auto-fire " .. n .. " shots (" .. ms .. " ms)") end
      return true
    end
    waited = waited + 50
    if auto and waited >= ms and safe(function() return p.CurrentWeaponInUse.WeaponID end) == wid0
      and (safe(function() return p.PlayerState.Ammunition[wid0 + 1] end, 1) or 1) > 0 then
      waited = 0
      if local_shot(log, p) then n = n + 1 end
    end
    return false
  end)
end

return M
