-- v20: log which input-action Blueprint events fire, to find what the guest's actions call.
-- Script hooks on Blueprint functions named InpActEvt_* of the player character, controller and builder.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local CLASSES = {
  "/Game/Blueprints/Player/Eden_PlayerCharacter.Eden_PlayerCharacter_C",
}
M.installed = false

-- Actions the engine already replicates (movement, look, crouch/jump through CharacterMovement) or that are UI noise
local SKIP = { "ChangeInputType", "KeyboardAnyKeyConfirm", "PC_Move", "PC_Look", "PC_Turn", "PC_Jump", "PC_Crouch", "Sprint", "Gamepad",
  -- v56c: local UI only (pause menu, terminal / locker / PDA navigation, cheats): forwarding PauseGame opened the host's pause menu
  "PauseGame", "Terminal", "Cheat",
  -- v60: equipment keys fire both their input events at once (equip then holster on the host): the
  -- guest sends its resulting inventory slot instead (slot|n, below)
  "SelectWeapon", "Holster", "Multitool", "EquipSentryGun", "EquipEnergyBarrier" }
M.forwarded = 0

local function skip(name)
  for _, k in ipairs(SKIP) do if name:find(k, 1, true) then return true end end
  return false
end

function M.on_action(log, short, name, selfp)
  if skip(name) then return end
  local me = safe(function() return selfp:get() end)
  local mine = me and safe(function() return me:IsLocallyControlled() end, false)
  log("ACTION " .. short .. "." .. name .. (mine and "" or " (not local)"))
  -- guest: forward its own pawn's actions to the host
  if _G.COOP_ROLE == "client" and mine and short == "Eden_PlayerCharacter_C" then
    -- v57: the map runs on the guest's machine (map.lua), nothing to do on the host
    if name:find("ActivateBuilderMode", 1, true) then
      local map = package.loaded["map"]
      if map then local ok, err = pcall(map.open, log); if not ok then log("map: error " .. tostring(err)) end end
      return
    end
    -- v59: the trigger goes as fire|1 / fire|0 (firediag), not as the ambiguous input events
    local fd = package.loaded["firediag"]
    if fd and name:find("PC_Fire", 1, true) then pcall(fd.on_fire, log, name); return end
    -- v95: right mouse (sample collector) goes as alt|1 / alt|0 from the real button, like the trigger
    if name:find("SecondaryAction", 1, true) then pcall(M.on_alt, log, me); return end
    local ch = package.loaded["channel"]
    if ch then ch.to_host(log, "act|" .. name); M.forwarded = M.forwarded + 1 end
  end
end

-- host: the guest's trigger (fire|1 / fire|0) through the game's own primary action, on the sender's pawn
function M.fire_for_guest(log, sender_pc, down)
  local pawn = safe(function() return sender_pc.Pawn end)
  if not (pawn and safe(function() return pawn:IsValid() end, false)) then log("fire: guest has no pawn"); return end
  local imp = package.loaded["impersonate"]
  local ok, err
  if imp and imp.installed then
    local who = { pc = sender_pc, pawn = pawn, cam = safe(function() return sender_pc.PlayerCameraManager end) }
    ok, err = imp.run(log, who, function() pawn:AttemptToUpdatePrimaryAction(down) end)
  else
    ok, err = pcall(function() pawn:AttemptToUpdatePrimaryAction(down) end)
  end
  log("fire: guest trigger " .. (down and "down" or "up") .. " -> " .. (ok and "ok" or tostring(err)))
end

-- host: run a forwarded action on the sender's pawn
function M.run_for_guest(log, sender_pc, name)
  local pawn = safe(function() return sender_pc.Pawn end)
  if not (pawn and safe(function() return pawn:IsValid() end, false)) then log("act: guest has no pawn"); return end
  local fn = safe(function() return pawn[name] end)
  if not fn then log("act: no function " .. name .. " on " .. pawn:GetFName():ToString()); return end
  local imp = package.loaded["impersonate"]
  local ok, err, hits
  if imp and imp.installed then
    local who = { pc = sender_pc, pawn = pawn, cam = safe(function() return sender_pc.PlayerCameraManager end) }
    ok, err, hits = imp.run(log, who, function() fn(pawn, { KeyName = FName("None") }) end)
  else
    ok, err = pcall(function() fn(pawn, { KeyName = FName("None") }) end)
  end
  log("act: ran " .. name .. " on guest pawn " .. pawn:GetFName():ToString() .. " -> " .. (ok and "ok" or tostring(err))
    .. (hits and (" | player0 redirected: " .. (hits ~= "" and hits or "none")) or ""))
end

-- v95: the sample collector (slot 5) is held with the right mouse button: the pressed event equips it and sets
-- SecondaryActionIsPressed; the character's tick puts the last slot back once that flag is false. Both input
-- events reach our hooks together, so the guest sends its real button state instead.
local RMB, alt_held = nil, false
local function rmb_down(p)
  RMB = RMB or { KeyName = FName("RightMouseButton") }
  local pc = safe(function() return p:GetController() end)
  return pc and safe(function() return pc:IsInputKeyDown(RMB) end, false) or false
end

function M.on_alt(log, p)
  if alt_held or not rmb_down(p) then return end
  if safe(function() return p.IsMenuModeActive end) == true then return end -- terminal / PDA clicks stay local
  local ch = package.loaded["channel"]
  alt_held = true
  ch.to_host(log, "alt|1")
  GT_loop(50, function()
    if rmb_down(p) then return false end
    alt_held = false
    ch.to_host(log, "alt|0")
    return true
  end)
end

local alt_on = {} -- host: guest controllers holding the collector
local function alt_for_guest(log, sender_pc, body)
  local pawn = safe(function() return sender_pc.Pawn end)
  if not (pawn and safe(function() return pawn:IsValid() end, false)) then return end
  local who = sender_pc:GetFName():ToString()
  local down = body == "alt|1"
  alt_on[who] = down or nil
  local ok, err = pcall(function()
    if down then pawn:ChangeCurrentEquipment(5, false, false, false) end
    pawn.SecondaryActionIsPressed = down
  end)
  log("alt: guest collector " .. (down and "held" or "released") .. " -> " .. (ok and "ok" or tostring(err)))
  -- the collector sweeps along its own rotation, and on the host the guest's first-person camera (which carries the
  -- arms and the collector) never follows the guest's head pitch: turn it to the guest's view while held
  if down then
    GT_loop(50, function()
      if not alt_on[who] then return true end
      local ok2 = pcall(function()
        local cr = sender_pc:GetControlRotation()
        pawn.FirstPersonCamera:K2_SetWorldRotation({ Pitch = cr.Pitch, Yaw = cr.Yaw, Roll = 0 }, false, {}, true)
      end)
      return not ok2
    end)
  end
end

-- v60: guest -> host inventory slot (0 none, 1-2 weapons, 3 turret, 4 barrier, 5-6 tools)
local last_slot
local function slot_tick(log, ch)
  local p
  for _, c in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if c:IsValid() and safe(function() return c:IsLocallyControlled() end, false) then p = c end
  end
  if not p then return end
  local n = safe(function() return p.CurrentInventorySlot end)
  if n == nil or n == last_slot then return end
  last_slot = n
  ch.to_host(log, "slot|" .. n)
  local map = package.loaded["map"]
  if map then pcall(map.pda, log, n == 6) end
end

local function slot_for_guest(log, sender_pc, body)
  local n = tonumber(body:match("^slot|(%d+)$") or "")
  local pawn = safe(function() return sender_pc.Pawn end)
  if not n or not (pawn and safe(function() return pawn:IsValid() end, false)) then return end
  -- v95: slot 5 is the collector, driven by alt|; the guest's own slot swaps while holding it are ignored
  if n == 5 or alt_on[sender_pc:GetFName():ToString()] then return end
  -- v64: the PDA (slot 6) is the guest's own UI; on the host its widget is built for player 0 and writes
  -- its hints into the host's HUD. Its world effects (paint) are server calls of the pawn already.
  if n == 6 then n = 0 end
  if safe(function() return pawn.CurrentInventorySlot end) == n then return end
  local ok, err = pcall(function() pawn:ChangeCurrentEquipment(n, true, false, false) end)
  log("slot: guest slot " .. n .. " -> " .. (ok and "ok" or tostring(err)))
end

function M.install_slot(log)
  local ch = package.loaded["channel"]
  ch.handlers["slot"] = function(lg, sender, body) ExecuteInGameThread(function() slot_for_guest(lg, sender, body) end) end
  ch.handlers["alt"] = function(lg, sender, body) ExecuteInGameThread(function() alt_for_guest(lg, sender, body) end) end
  GT_loop(100, function() if _G.COOP_ROLE == "client" then pcall(slot_tick, log, ch) end; return false end)
end

function M.install(log)
  if M.installed then return end
  -- v48: registering ~140 script hooks (pawn, controller, builder) crashed the guest mid-registration
  -- several times. Only the host-forwarded actions are needed, and only on the guest.
  if _G.COOP_ROLE ~= "client" then M.installed = true; log("actions: host needs no input hooks"); return end
  local n, total = 0, 0
  for _, short in ipairs({ "Eden_PlayerCharacter_C" }) do
    local obj = FindFirstOf(short)
    local cls = obj and safe(function() return obj:GetClass() end)
    if cls then
      local path = safe(function() return cls:GetFullName():match("^%S+%s+(.+)$") end)
      safe(function()
        cls:ForEachFunction(function(fn)
          local name = fn:GetFName():ToString()
          total = total + 1
          if name:find("^InpActEvt_") and path and not skip(name) then
            local full = path .. ":" .. name
            local ok = pcall(function()
              RegisterHook(full, function(self)
                -- v51: nothing but reading the context inside the hook; the rest on the next frame
                local o = safe(function() return self:get() end)
                GT_delay(1, function() ExecuteInGameThread(function()
                  M.on_action(log, short, name, { get = function() return o end })
                end) end)
              end)
            end)
            if ok then n = n + 1 end
          end
        end)
      end)
      log("actions: " .. short .. " (" .. tostring(path) .. ")")
    else
      log("actions: no " .. short .. " yet")
    end
  end
  log("actions: hooked " .. n .. " input action events (of " .. total .. " functions)")
  M.installed = n > 0
end
return M
