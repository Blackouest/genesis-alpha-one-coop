-- client: report level visibility, force levels visible, hide the loading screen (the game's own way, v94)
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function short(o) return safe(function() return (o and o:IsValid()) and o:GetFName():ToString() or "none" end, "err") end

function M.run(log)
  local pc
  for _, x in ipairs(FindAllOf("PlayerController") or {}) do
    if x:IsValid() and safe(function() return x:IsLocalController() end, false) then pc = x end
  end
  if not pc then log("reveal: no local PC"); return end
  local world = pc:GetWorld()
  local vis, total = 0, 0
  world.StreamingLevels:ForEach(function(i, e)
    local sl = e:get()
    total = total + 1
    local loaded = safe(function() return sl:IsLevelLoaded() end, "?")
    local visible = safe(function() return sl:IsLevelVisible() end, "?")
    local should = safe(function() return sl:ShouldBeLoaded() end, "?")
    if visible == true then vis = vis + 1 end
    if i <= 3 or visible ~= true then
      log(string.format("  [%d] loaded=%s visible=%s shouldBeLoaded=%s", i, tostring(loaded), tostring(visible), tostring(should)))
    end
    -- v100: never show the import's throwaway levels:
    -- the server drops a client that shows a level the host does not have
    local lv = package.loaded["levels"]
    if lv and lv.throwaway[safe(function() return sl:GetFullName() end, "?")] then
      log("  [" .. i .. "] throwaway, left hidden")
    else
      safe(function() sl:SetShouldBeLoaded(true) end)
      safe(function() sl:SetShouldBeVisible(true) end)
    end
  end)
  log(string.format("reveal: %d/%d levels visible before forcing", vis, total))
  -- v94: why the loading screen stays up on the guest: the character's BeginPlay asks GetCurrentGameMode whether
  -- it is on the ship; a client has no game mode, so it takes the planet path: DisplayLoadingScreen(true), input
  -- ignored, until OnPlanetExpeditionBegin, which never comes on the ship. Hide it the game's way, as the ship path does.
  for _, hud in ipairs(FindAllOf("PlayerHudWidget_C") or {}) do
    if hud:IsValid() then log("reveal: DisplayLoadingScreen(false) on " .. short(hud) .. " -> " .. tostring(pcall(function() hud:DisplayLoadingScreen(false) end))) end
  end
  for _, w in ipairs(FindAllOf("LoadingScreen_Widget_C") or {}) do
    local v = w:IsValid() and safe(function() return w:GetVisibility() end, "?")
    if v == 0 or v == 3 or v == 4 then -- still shown: old fallback
      safe(function() w:SetVisibility(1) end)  -- 1 = Collapsed
      safe(function() w:RemoveFromParent() end)
      log("reveal: LoadingScreen " .. short(w) .. " still shown (" .. tostring(v) .. ") -> collapsed/removed")
    elseif w:IsValid() then
      log("reveal: LoadingScreen " .. short(w) .. " visibility " .. tostring(v))
    end
  end
  -- v96: every character's BeginPlay takes that planet path on a client (the host's character too, when it reaches
  -- the guest), so the loading screen can come back after this. Watch for a minute and hide it again.
  M.watch(log)
end

-- v109: also re-armed when the guest goes down to a planet (away.lua): the host's pawn and the crew pilot come back in
-- range there, their BeginPlay on the client takes the planet path again (loading screen up, input ignored)
function M.watch(log)
  M.left = 60
  if M.watching then return end
  M.watching = true
  local n = 0
  M.next_hide = 0
  GT_loop(1000, function()
    n = n + 1
    local shown = false
    for _, hud in ipairs(FindAllOf("PlayerHudWidget_C") or {}) do
      local w = hud:IsValid() and safe(function() return hud.LoadingScreen_Widget end)
      local v = w and safe(function() return w:GetVisibility() end)
      -- the game fades it out over ~2 s (still Visible meanwhile): one call per 5 s
      if (v == 0 or v == 3 or v == 4) and n >= (M.next_hide or 0) then
        M.next_hide = n + 5
        shown = true
        log("reveal: loading screen shown again on " .. short(hud) .. " (t+" .. n .. " s) -> DisplayLoadingScreen(false) "
          .. tostring(pcall(function() hud:DisplayLoadingScreen(false) end)))
      end
    end
    -- v99: the same planet path also ignores move and look input, and once the guest's movement component stopped
    -- ticking: the guest stayed frozen in the air at its join spot (its copy on the host stuck falling). The ship
    -- path never undoes it on a client; undo it here, for the first minute only (later: only with the loading screen).
    for _, ch in ipairs((M.left > 0 or shown) and FindAllOf("Eden_PlayerCharacter_C") or {}) do
      if valid(ch) and safe(function() return ch:IsLocallyControlled() end, false) and not safe(function() return ch.IsDead end, false) then
        local pc = safe(function() return ch:GetController() end)
        local cm = safe(function() return ch.CharacterMovement end)
        local ignored = pc and (safe(function() return pc:IsMoveInputIgnored() end, false) or safe(function() return pc:IsLookInputIgnored() end, false))
        local frozen = cm and safe(function() return cm:IsComponentTickEnabled() end, true) == false
        if ignored or frozen then
          if ignored then pcall(function() pc:ResetIgnoreInputFlags() end) end
          if frozen then pcall(function() cm:SetComponentTickEnabled(true) end) end
          log("reveal: guest input ignored=" .. tostring(ignored) .. " movement frozen=" .. tostring(frozen) .. " (t+" .. n .. " s) -> undone")
        end
      end
    end
    M.left = M.left - 1
    -- v109: the loading screen is watched as long as the guest is on a planet
    local aw = package.loaded["away"]
    if M.left <= 0 and not (aw and aw.guest_down) then M.watching = false; return true end
    return false
  end)
end
return M
