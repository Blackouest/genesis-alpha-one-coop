-- v58: locker (weapon rack) takes go through the host.
-- The rack runs in each window's own world: the guest's take (weapon pickup, turret or barrier case, ammo
-- pack) only changes the guest's own Genesis_GameInstance and pawn. So:
--   guest: watches its own stock (GameInstance TurretCases / BarrierCases / AmmunitionPacks) and weapon
--          slots; a drop or a new weapon is sent as "take|..." and the host does the same take on its copy
--          of the guest's pawn (the game's own TakeDefensesCase / TakeAmmunitionPack / AddEquipmentToInventory).
--   host:  sends its stock as "stock|t|b|a1,a2,..." when it changes; the guest copies it, so both racks match.
-- shortcut: stock while boarding another ship lives elsewhere (boarded storage) and is not synced; sync it if
-- the co-op ever boards ships.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local SLOT = { [1] = "WeaponSlot1", [2] = "WeaponSlot2" }

local function gi() local g = FindFirstOf("Genesis_GameInstance_C"); if valid(g) then return g end end
local function arr(a)
  local t = {}
  safe(function() for i = 1, #a do t[i] = a[i] end end)
  return t
end
-- the game's stock as numbers: turret cases, barrier cases, ammo packs per ammo id (index 1 = ammo id 0)
local function stock(g)
  return safe(function() return g.TurretCases end), safe(function() return g.BarrierCases end), arr(g.AmmunitionPacks)
end
local function local_pawn()
  for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(ch) and safe(function() return ch:IsLocallyControlled() end, false) then return ch end
  end
end
local function weapon_id(ch, slot)
  local w = safe(function() return ch[SLOT[slot]] end)
  return valid(w) and safe(function() return w.WeaponID end) or nil
end

-- host: one take reported by the guest, done again on the host's copy of the guest's pawn
local function do_take(log, sender, body)
  local kind, a, b = body:match("^take|(%a)|(%-?%d+)|(%-?%d+)$")
  a, b = tonumber(a), tonumber(b)
  local p = safe(function() return sender.Pawn end)
  if not (kind and a and b and valid(p)) then log("locker: bad take '" .. body .. "'"); return end
  if kind == "w" then -- weapon slot a now holds weapon id b
    if not SLOT[a] or weapon_id(p, a) == b then return end
    local ok, err = pcall(function() p:AddEquipmentToInventory(b, a) end)
    pcall(function() p:ChangeCurrentEquipment(a, true, false, false) end)
    log("locker: guest weapon slot " .. a .. " = " .. b .. " -> " .. (ok and "ok" or tostring(err)))
  elseif kind == "d" then -- b defense cases of type a (1 turret, 2 barrier)
    for _ = 1, b do
      local out = {}
      local ok, err = pcall(function() p:TakeDefensesCase(a, out) end)
      log("locker: guest took defense case " .. a .. " -> " .. (ok and tostring(out.Success) or tostring(err)))
    end
  elseif kind == "a" then -- b ammo packs of ammo id a, for the guest's weapon that uses it
    local g = gi()
    for _ = 1, b do
      local id
      for s = 1, 2 do
        local w = safe(function() return p[SLOT[s]] end)
        if valid(w) and safe(function() return w.AmmoID end) == a then id = safe(function() return w.WeaponID end) end
      end
      if not (id and g) then log("locker: no guest weapon for ammo " .. a); return end
      local ok, err = pcall(function() p:TakeAmmunitionPack(id, {}); g:ReduceAmmunitionPack(a, {}) end)
      log("locker: guest took ammo pack " .. a .. " -> " .. (ok and "ok" or tostring(err)))
    end
  end
end

-- guest: copy the host's stock, and make it the new baseline so it is not taken for a take of ours
local base = nil
function M.on_stock(log, body)
  local t, b, list = body:match("^stock|(%-?%d+)|(%-?%d+)|(.*)$")
  local g = gi()
  if not (t and g) then return end
  local packs = {}
  for v in list:gmatch("[^,]+") do table.insert(packs, tonumber(v)) end
  safe(function() g.TurretCases = tonumber(t) end)
  safe(function() g.BarrierCases = tonumber(b) end)
  safe(function() g.AmmunitionPacks = packs end)
  local nt, nb, na = stock(g)
  base = { t = nt, b = nb, a = na, w = base and base.w or {} }
  log("locker: stock from host t=" .. tostring(nt) .. " b=" .. tostring(nb) .. " ammo=" .. table.concat(na, ","))
end

-- v84: the weapons a locker offers are the player's own PlayerState.WeaponRack (4 weapon ids, 0 = empty),
-- read from player 0 when the locker opens; taking one swaps it with the weapon in hand and leaves the list
-- as it is. The guest's list is empty (its PlayerState is not the host's), so the host sends its own list as
-- "rack|id,id,id,id" and the guest copies it into its own PlayerState: both share the ship's locker.
-- kept and written again by guest_tick whenever the guest's list differs (its pawn may not exist yet, or a
-- respawn gives it a new PlayerState)
local rack = nil
function M.on_rack(log, body) rack = body:sub(6) end

local function apply_rack(log, me)
  local ps = safe(function() return me.PlayerState end)
  if not (rack and valid(ps)) or table.concat(arr(ps.WeaponRack), ",") == rack then return end
  local ids = {}
  for v in rack:gmatch("[^,]+") do ids[#ids + 1] = tonumber(v) end
  local ok, err = pcall(function() ps.WeaponRack = ids end)
  log("locker: weapon rack from host " .. rack .. " -> " .. (ok and table.concat(arr(ps.WeaponRack), ",") or tostring(err)))
  if not ok then rack = nil end
end

local function guest_tick(log, ch)
  local g, me = gi(), local_pawn()
  if not (g and me) then return end
  apply_rack(log, me)
  local t, b, a = stock(g)
  local w = { weapon_id(me, 1), weapon_id(me, 2) }
  if not base then base = { t = t, b = b, a = a, w = w }; return end
  -- shortcut: a take made just before a host stock message arrives is lost (the copy resets it); rare, the
  -- next take or the host's own stock fixes the rack, but the guest keeps the item
  if t and base.t and t < base.t then ch.to_host(log, "take|d|1|" .. (base.t - t)) end
  if b and base.b and b < base.b then ch.to_host(log, "take|d|2|" .. (base.b - b)) end
  for i, n in ipairs(a) do
    local was = base.a[i]
    if was and n < was then ch.to_host(log, "take|a|" .. (i - 1) .. "|" .. (was - n)) end
  end
  for s = 1, 2 do
    if w[s] and w[s] ~= base.w[s] then ch.to_host(log, "take|w|" .. s .. "|" .. w[s]) end
  end
  base = { t = t, b = b, a = a, w = w }
end

local sent = {}
local function host_tick(log, ch)
  local g = gi()
  if not g then return end
  local t, b, a = stock(g)
  local msg = "stock|" .. tostring(t) .. "|" .. tostring(b) .. "|" .. table.concat(a, ",")
  local me = local_pawn()
  local rack = "rack|" .. table.concat(arr(safe(function() return me.PlayerState.WeaponRack end)), ",")
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      if sent[k] ~= msg and ch.to_guest_quiet(pc, msg) then sent[k] = msg; log("locker: -> " .. k .. " " .. msg) end
      if rack ~= "rack|" and sent[k .. "r"] ~= rack and ch.to_guest_quiet(pc, rack) then sent[k .. "r"] = rack; log("locker: -> " .. k .. " " .. rack) end
    end
  end
end

function M.install(log)
  local ch = package.loaded["channel"]
  ch.handlers["take"] = function(lg, sender, body) ExecuteInGameThread(function() do_take(lg, sender, body) end) end
  GT_loop(500, function()
    local role = _G.COOP_ROLE
    if role == "host" then pcall(host_tick, log, ch)
    elseif role == "client" and package.loaded["weapons"] then pcall(guest_tick, log, ch) end
    return false
  end)
  log("locker: installed")
end
return M
