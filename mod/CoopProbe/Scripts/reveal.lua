-- client: report level visibility, force levels visible, hide the loading screen (the game's own way, v94)
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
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
    safe(function() sl:SetShouldBeLoaded(true) end)
    safe(function() sl:SetShouldBeVisible(true) end)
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
end
return M
