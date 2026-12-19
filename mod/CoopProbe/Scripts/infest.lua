-- infest.lua (v87): infestations on the guest.
-- An infestation lives in a module's shelter (BP_Shelter_CLASS, a level actor present on both sides):
-- Shelter.InitializeEggNest(AlienID) spawns the egg nest or lichen, sets up its slime and turns on the tick that
-- grows the slime. Only the host's game does it, so the guest's shelters stayed clean.
-- Host: every 2 s, sends "shl|x|y|id" for each shelter whose infestation changed (id 0 = cleared).
-- Guest: runs InitializeEggNest(id) on the shelter at that spot, then keeps its nest for display only (no tick,
-- no collision: eggs hatch on the host, whose aliens replicate); on 0 it rots the slime and hides the nest,
-- as the shelter's own OnEggNestDestroyed does.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local CLS = "BP_Shelter_CLASS_C"

local function key(s)
  local l = s:K2_GetActorLocation()
  return string.format("%.0f|%.0f", l.X, l.Y), l
end

local function state(s)
  if not safe(function() return s.IsOccupied end, false) then return 0 end
  return safe(function() return s.AlienIDToSpawn end, 0) or 0
end

local sent = {}
local function host_tick(log)
  local ch = package.loaded["channel"]
  if not ch then return end
  local msgs = {}
  for _, s in ipairs(FindAllOf(CLS) or {}) do
    if valid(s) then
      local k = key(s)
      local st = state(s)
      if (sent[k] or 0) ~= st then msgs[#msgs + 1] = { k, st } end
    end
  end
  if #msgs == 0 then return end
  local pcs = {}
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then pcs[#pcs + 1] = pc end
  end
  if #pcs == 0 then return end -- nobody to tell yet: try again once a guest is there
  for _, m in ipairs(msgs) do
    for _, pc in ipairs(pcs) do ch.to_guest_quiet(pc, "shl|" .. m[1] .. "|" .. m[2]) end
    sent[m[1]] = m[2]
    log("infest: -> shl|" .. m[1] .. "|" .. m[2])
  end
end

-- shelters line up by position on both sides (same ship layout)
local function find_shelter(x, y)
  local best, bd
  for _, s in ipairs(FindAllOf(CLS) or {}) do
    if valid(s) then
      local _, l = key(s)
      local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2
      if not bd or d < bd then best, bd = s, d end
    end
  end
  if bd and bd < 50 * 50 then return best end
end

local function display_only(egg)
  if not valid(egg) then return end
  pcall(function() egg:SetActorTickEnabled(false) end)
  pcall(function() egg:SetActorEnableCollision(false) end)
end

function M.on_shl(log, body)
  local x, y, id = body:match("^shl|([%-%d]+)|([%-%d]+)|(%d+)$")
  if not x then return end
  local s = find_shelter(tonumber(x), tonumber(y))
  if not s then log("infest: no shelter at " .. x .. "," .. y); return end
  id = tonumber(id)
  if id > 0 then
    if state(s) == id then return end
    local ok, err = pcall(function() s:InitializeEggNest(id) end)
    display_only(safe(function() return s.AlienEgg end))
    log("infest: shelter " .. x .. "," .. y .. " infested by alien " .. id .. " -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
  else
    if state(s) == 0 then return end
    local egg = safe(function() return s.AlienEgg end)
    pcall(function() s:RotAllSlimeActors() end)
    pcall(function() s:HideSlimeDrippingParticle() end)
    if valid(egg) then pcall(function() egg:SetActorHiddenInGame(true) end) end
    safe(function() s.IsOccupied = false; s.IsOccupiedByLichen = false; s.AlienEgg = nil end)
    log("infest: shelter " .. x .. "," .. y .. " cleared")
  end
end

function M.install(log)
  GT_loop(2000, function()
    if _G.COOP_ROLE == "host" then host_tick(log) end
    return false
  end)
end

return M
