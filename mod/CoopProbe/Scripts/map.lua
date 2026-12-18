-- v57: the map (builder mode) on the guest, run on the guest's machine only.
-- The game's ActivateBuildMode needs IsPlayerPromoted and ends with Controller.Possess(BuilderCharacter),
-- which a client may not do. The guest's controller calls ClientRestart on itself instead (a client RPC,
-- so it runs locally): it takes the local builder as its pawn and sets up its input. Exiting the map
-- ends with Possess(UserCharacterOwner), also refused on a client: ClientRestart back to the pawn.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function nm(o) return valid(o) and safe(function() return o:GetFName():ToString() end, "?") or "none" end

local function my_pawn()
  for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(ch) and safe(function() return ch:IsLocallyControlled() end, false) then return ch end
  end
end

-- v61: the PDA (slot 6) lists the ship, paint, name and captain stats pages only when GetCurrentGameMode
-- says "on the ship": same stand-in game mode as the map, on while the guest holds the PDA.
function M.pda(log, on)
  local me = my_pawn(); if not me then return end
  local world = safe(function() return me:GetOuter():GetOuter() end)
  local cdo = StaticFindObject("/Game/EdenAlpha1/Blueprints/FirstPersonGameMode.Default__FirstPersonGameMode_C")
  if not (valid(world) and valid(cdo)) or M.busy then return end
  local cur = safe(function() return world.AuthorityGameMode end)
  if on and not valid(cur) then
    M.pda_none = cur -- the empty value, put back on clear
    world.AuthorityGameMode = cdo; log("pda: stand-in game mode on")
  elseif not on and valid(cur) and nm(cur) == nm(cdo) and M.pda_none ~= nil then
    world.AuthorityGameMode = M.pda_none; log("pda: stand-in game mode cleared=" .. tostring(not valid(world.AuthorityGameMode)))
  end
end

function M.open(log)
  if M.busy then return end
  local me = my_pawn(); if not me then log("map: no local pawn"); return end
  local pc = safe(function() return me:GetController() end)
  if not valid(pc) then log("map: no controller"); return end
  if safe(function() return me.IsBuildModeActive end, false) then return end
  local b = safe(function() return me.BuilderCharacterOwner end)
  if not valid(b) then
    local ok, err = pcall(function() me:SpawnBuilderCharacter() end)
    b = safe(function() return me.BuilderCharacterOwner end)
    log("map: spawned a local builder -> " .. (ok and nm(b) or tostring(err)))
    if not valid(b) then return end
  end
  -- leaving the map calls Genesis_GameState.SaveGameBP, and the guest's CanSaveGame is true: it writes a
  -- save. Only open the map when this instance has its own save folder (-saveddirsuffix, see Jouer_coop.bat).
  local cmd = safe(function() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):GetCommandLine():ToString() end, "")
  if not cmd:lower():find("saveddirsuffix=", 1, true) then
    log("map: not opened: this window writes the real saves (start it with Jouer_coop.bat / -saveddirsuffix)")
    return
  end
  safe(function() me.IsPlayerPromoted = true end) -- gate in ActivateBuildMode; the guest's local copy only
  -- PlayerLibrary.GetCurrentGameMode = "GetGameMode is a FirstPersonGameMode". A client has no game mode, so
  -- on the guest the game believes it is not on the ship and ActivateBuildMode stops at once. Point the
  -- world's AuthorityGameMode at the game mode's class default object while the map is open (the builder asks
  -- the game mode too, after delays), and clear it again as soon as the map is closed.
  local world = safe(function() return me:GetOuter():GetOuter() end)
  local cdo = StaticFindObject("/Game/EdenAlpha1/Blueprints/FirstPersonGameMode.Default__FirstPersonGameMode_C")
  if not (valid(world) and valid(cdo)) then log("map: no world (" .. tostring(valid(world)) .. ") or game mode default (" .. tostring(valid(cdo)) .. ")"); return end
  local none = world.AuthorityGameMode
  if valid(none) and nm(none) ~= nm(cdo) then log("map: this world has a game mode, not a guest?"); return end
  -- if it is the PDA's stand-in (M.pda), restore() puts it back and M.pda clears it when the PDA is put away
  world.AuthorityGameMode = cdo
  local function restore() world.AuthorityGameMode = none; log("map: game mode cleared=" .. tostring(not valid(world.AuthorityGameMode))) end
  local ok, err = pcall(function() me:ActivateBuildMode(false, false) end)
  log("map: ActivateBuildMode -> " .. (ok and "ok" or tostring(err)) .. ", buildMode=" .. tostring(safe(function() return me.IsBuildModeActive end, "?")))
  if not safe(function() return me.IsBuildModeActive end, false) then restore(); return end
  ok, err = pcall(function() pc:ClientRestart(b) end)
  log("map: ClientRestart(builder) -> " .. (ok and "ok" or tostring(err)) .. ", pawn=" .. nm(safe(function() return pc.Pawn end)))
  -- Possess (server only) would set these; without the player state the builder's exit (TAB) does nothing
  safe(function() b.PlayerState = pc.PlayerState end)
  ok, err = pcall(function() b:ReceivePossessed(pc) end)
  log("map: builder ReceivePossessed -> " .. (ok and "ok" or tostring(err)) .. ", pc.IsBuilderModeActive=" .. tostring(safe(function() return pc.IsBuilderModeActive end, "?")))
  -- the controller's PossessFinished turns on the map screen (pc.IsBuilderModeActive, widgets)
  ok, err = pcall(function() b:PossessFinished() end)
  log("map: PossessFinished -> " .. (ok and "ok" or tostring(err)) .. ", pc.IsBuilderModeActive=" .. tostring(safe(function() return pc.IsBuilderModeActive end, "?")))
  M.busy = true
  local seen, t = false, 0
  GT_loop(250, function()
    t = t + 1
    local active = safe(function() return pc.IsBuilderModeActive end, false)
    if active then seen = true end
    -- exit: the builder cleared the controller flag (or it never came up within 10 s)
    if (seen and not active) or (not seen and t > 40) then
      restore()
      if valid(me) and valid(pc) then
        local ok2, err2 = pcall(function() pc:ClientRestart(me) end)
        log("map: closed, ClientRestart(pawn) -> " .. (ok2 and "ok" or tostring(err2)) .. ", pawn=" .. nm(safe(function() return pc.Pawn end)))
        -- the game's exit resets this through InitializePlayerAfterBuildingMenu; the timeout path does not
        if safe(function() return me.IsBuildModeActive end, false) then safe(function() me.IsBuildModeActive = false end); log("map: IsBuildModeActive reset") end
      end
      M.busy = false
      return true
    end
    return false
  end)
end
return M
