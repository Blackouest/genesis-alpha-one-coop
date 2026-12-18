-- clones.lua (v80, host): the owner's death rule for two players.
-- On the ship a dead player is replaced by a crew member: 2.5 s after the death the pawn runs
-- PromotionNewCaptain -> GameState.FindNewCrewCaptain (GameState.CrewAlive); with nobody left it calls GameOver
-- (game over screen, then MissionGenesisFailed: the end, the save is deleted). The DoOnce/Gate in front of that
-- end are ubergraph temporaries that Lua cannot reach, so the death is stopped earlier: PromotionNewCaptain
-- starts with PlayerLibrary.GetCurrentGameMode(self, IsOnShip) and returns at once when it is not on the ship
-- and not on a planet. While the other player lives and no crew is left, a hook answers IsOnShip = false for the
-- dead player's pawn only: it stays dead (no game over, no promotion). As soon as a crew member is alive again
-- (a new clone) the game's own PromotionNewCaptain runs for that player. Both players dead and no crew: the
-- game's own game over.
local M = {}

local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

M.waiting = {} -- pawn address -> pawn, while that player waits for a clone
local any_waiting = false

local function addr(o) return safe(function() return o:GetAddress() end) end

local function pawns()
  local t = {}
  for _, p in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(p) and valid(safe(function() return p:GetController() end)) then t[#t + 1] = p end
  end
  return t
end

local function crew_alive()
  local gs = FindFirstOf("Genesis_GameState_C")
  return valid(gs) and safe(function() return gs.CrewAlive:GetArrayNum() end, 0) or 0
end

function M.is_waiting(p) local a = valid(p) and addr(p); return a and M.waiting[a] ~= nil or false end
local function who(p) return safe(function() return p:IsLocallyControlled() end, false) and "host" or "guest" end

local function install_hook(log)
  if M.hooked then return true end
  local ok, err = pcall(RegisterHook, "/Game/EdenAlpha1/Blueprints/Library/PlayerLibrary.PlayerLibrary_C:GetCurrentGameMode",
    function(ctx, wc, onship)
      if not any_waiting then return end
      local a = addr(wc:get())
      if a and M.waiting[a] then onship:set(false) end
    end)
  M.hooked = ok
  log("clones: hook GetCurrentGameMode -> " .. (ok and "ok" or tostring(err)))
  return ok
end

local function tick(log)
  if M.over then return end
  local ps = pawns()
  if #ps < 2 then return end
  if not install_hook(log) then return end
  local crew = crew_alive()
  local alive, dead = {}, {}
  for _, p in ipairs(ps) do
    if safe(function() return p.IsDead end, false) and not safe(function() return p.IsInPromotion end, false) then dead[#dead + 1] = p
    else alive[#alive + 1] = p end
  end
  -- a player just died: wait for a clone when nobody is left to take over and the other player lives
  for _, p in ipairs(dead) do
    if not M.is_waiting(p) and crew == 0 and #alive > 0 then
      M.waiting[addr(p)] = p; any_waiting = true
      log("clones: " .. who(p) .. " died with no crew left while the other player lives -> waits for a clone")
    end
  end
  -- forget players revived by something else
  for a, p in pairs(M.waiting) do
    if not valid(p) or not safe(function() return p.IsDead end, false) then M.waiting[a] = nil end
  end
  any_waiting = next(M.waiting) ~= nil
  if not any_waiting then return end
  local first
  for _, p in pairs(M.waiting) do if not first or who(p) == "host" then first = p end end
  if crew > 0 then
    -- one clone, one player (the host first): the other one waits for the next clone
    M.waiting[addr(first)] = nil; any_waiting = next(M.waiting) ~= nil
    local sy = package.loaded["sync"]
    if who(first) == "guest" and sy then
      sy.dead_ticks = 2 -- its fallback revive would otherwise fire before the promotion camera
      sy.watch_promotion(log, first)
    end
    local ok, err = pcall(function() first:PromotionNewCaptain(true) end)
    log("clones: a crew member is alive again -> promotion for the " .. who(first) .. ": " .. (ok and "ok" or tostring(err)))
  elseif #alive == 0 then
    M.waiting = {}; any_waiting = false; M.over = true
    local ok, err = pcall(function() first:PromotionNewCaptain(true) end)
    log("clones: both players dead and no crew left -> the game's game over: " .. (ok and "ok" or tostring(err)))
  end
end

function M.install(log)
  GT_loop(250, function()
    if _G.COOP_ROLE == "host" then
      local ok, err = pcall(tick, log)
      if not ok and not M.err_logged then M.err_logged = true; log("clones: error " .. tostring(err)) end
    end
    return false
  end)
  log("clones: installed")
end

return M
