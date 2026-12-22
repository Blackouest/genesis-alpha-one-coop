-- v70: the ship's numbers on the guest (map statistics, energy, storage, costs).
-- The map and the PDA read them through Blueprint functions (EnergyLibrary, Genesis_GameState) that end in
-- native GenesisGameState data filled by the host's module actors: on the guest they all answer 0.
-- The host reads the same functions every 2 s and sends "stat|key=v,v;key=v..." when something changed; the
-- guest hooks those functions and writes the host's numbers into their out values (UE4SS hooks on Blueprint
-- functions run after the function, so the out values can still be replaced).
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local ELIB = "/Game/EdenAlpha1/Blueprints/Library/EnergyLibrary"
local GSTATE = "/Game/EdenAlpha1/Blueprints/Genesis_GameState"
local MAX_ID = 100 -- element ids 1..500 are items, 501 biomass, 502 energy; the start ship uses small ids

-- name -> { function path, out value names, number of inputs before the world context }
local PAIRS = {
  e = { ELIB .. ".EnergyLibrary_C:ReturnCurrentShipEnergy", { "RemainingEnergyAmount", "TotalShipEnergy" } },
  sto = { ELIB .. ".EnergyLibrary_C:ReturnTotalAndRemainingShipStorage", { "TotalMaximumStorage", "TotalRemainingStorage" } },
  dep = { ELIB .. ".EnergyLibrary_C:ReturnTotalAndRemainingShipDeposit", { "TotalMaximumDeposit", "TotalRemainingDeposit" } },
  bio = { ELIB .. ".EnergyLibrary_C:GetBiomassAmount", { "BiomassCurrent", "BiomassTotal" } },
  cab = { ELIB .. ".EnergyLibrary_C:ReturnAmountOfCrewCabins", { "CrewCabinsUsed", "CrewCabinsTotal" } },
  shi = { ELIB .. ".EnergyLibrary_C:ReturnCurrentShieldLevel", { "CurrentShieldLevel" } },
  hyp = { ELIB .. ".EnergyLibrary_C:ReturnCurrentHyperdriveLevel", { "HyperdriveLevel" } },
}

------------------------------------------------------------------ host
local function snapshot(gs)
  local lib = StaticFindObject(ELIB .. ".Default__EnergyLibrary_C")
  if not valid(lib) then return end
  local parts = {}
  for _, k in ipairs({ "e", "sto", "dep", "bio", "cab", "shi", "hyp" }) do
    local fn = PAIRS[k][1]:match(":(.+)$")
    -- one table per out value; UE4SS puts the value in it under the parameter's name
    local o1, o2 = {}, {}
    local names = PAIRS[k][2]
    if pcall(function() if #names == 2 then lib[fn](lib, gs, o1, o2) else lib[fn](lib, gs, o1) end end) then
      local v = {}
      for i, n in ipairs(names) do v[i] = tostring(math.floor(tonumber((i == 1 and o1 or o2)[n]) or 0)) end
      parts[#parts + 1] = k .. "=" .. table.concat(v, ",")
    end
  end
  -- element amounts (GameState.ReturnStorageItemStatistic) and deposit amounts by index
  local el, dp = {}, {}
  for id = 0, MAX_ID do
    local o = {}
    pcall(function() gs:ReturnStorageItemStatistic(id, o) end)
    local n = tonumber(o.Amount) or 0
    if n ~= 0 then el[#el + 1] = id .. ":" .. math.floor(n) end
    local o2 = {}
    pcall(function() lib:ReturnTotalAmountInDeposit(id, gs, o2) end)
    local n2 = tonumber(o2.TotalAmountOfElement) or 0
    if n2 ~= 0 then dp[#dp + 1] = id .. ":" .. math.floor(n2) end
  end
  parts[#parts + 1] = "el=" .. table.concat(el, ",")
  parts[#parts + 1] = "dpi=" .. table.concat(dp, ",")
  -- v113: the bridge's hyperdrive charge (not replicated: the guest's charge bar kept its own), in thousandths
  local br = FindFirstOf("BP_bridgeBuilder_C")
  if valid(br) then
    parts[#parts + 1] = "hc=" .. math.floor((safe(function() return br.HyperdriveCharge end, 0) or 0) * 1000 + 0.5) .. ","
      .. (safe(function() return br.IsHyperdriveCharged end, false) and 1 or 0)
  end
  return table.concat(parts, ";")
end

local last = {}
local function host_tick(log)
  local ch = package.loaded["channel"]
  local gs = FindFirstOf("Genesis_GameState_C")
  if not (ch and valid(gs)) then return end
  local snap
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      snap = snap or snapshot(gs)
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      if snap and last[k] ~= snap and ch.to_guest_quiet(pc, "stat|" .. snap) then
        if not last[k] then log("shipstats: sent the ship's numbers to the guest: " .. snap:sub(1, 160)) end
        last[k] = snap
      end
    end
  end
end

------------------------------------------------------------------ guest
M.stats = nil -- latest numbers from the host

function M.on_stat(log, body)
  local t = { el = {}, dpi = {} }
  for k, v in body:sub(6):gmatch("([%w]+)=([^;]*)") do
    if k == "el" or k == "dpi" then
      for id, n in v:gmatch("(%d+):(%-?%d+)") do t[k][tonumber(id)] = tonumber(n) end
    else
      local a = {}
      for n in v:gmatch("%-?%d+") do a[#a + 1] = tonumber(n) end
      t[k] = a
    end
  end
  if not M.stats then log("shipstats: received the host's ship numbers") end
  M.stats = t
  if t.hc and t.hc[1] then
    -- called from the message hook: write the bridge on the game thread
    ExecuteInGameThread(function()
      local br = FindFirstOf("BP_bridgeBuilder_C")
      if valid(br) then
        pcall(function() br.HyperdriveCharge = t.hc[1] / 1000 end)
        pcall(function() br.IsHyperdriveCharged = t.hc[2] == 1 end)
      end
    end)
  end
end

local function set(p, v) pcall(function() p:set(v) end) end

local function hook_guest(log)
  local n = 0
  for k, spec in pairs(PAIRS) do
    local ok = pcall(function()
      RegisterHook(spec[1], function(ctx, wc, a, b)
        local v = M.stats and M.stats[k]
        if not v then return end
        if a and v[1] then set(a, v[1]) end
        if b and v[2] then set(b, v[2]) end
      end)
    end)
    if ok then n = n + 1 end
  end
  local function by_id(tbl)
    return function(ctx, id, a, b)
      local s = M.stats
      if not s then return end
      local i = safe(function() return id:get() end)
      local out = b or a -- library functions have the world context between the id and the out value
      if type(i) ~= "number" then return end
      local v = s[tbl][i]
      if tbl == "el" and i == 502 then v = s.e and s.e[1] end
      if tbl == "el" and i == 501 then v = s.bio and s.bio[1] end
      set(out, v or 0)
    end
  end
  local hooks = {
    { GSTATE .. ".Genesis_GameState_C:ReturnStorageItemStatistic", by_id("el") },
    { ELIB .. ".EnergyLibrary_C:ReturnTotalAmountInStorage", by_id("el") },
    { ELIB .. ".EnergyLibrary_C:ReturnTotalAmountInDeposit", by_id("dpi") },
  }
  for _, h in ipairs(hooks) do
    if pcall(function() RegisterHook(h[1], h[2]) end) then n = n + 1 end
  end
  log("shipstats: guest hooks " .. n .. "/10")
end

function M.install(log)
  GT_loop(2000, function()
    if _G.COOP_ROLE == "host" then pcall(host_tick, log); return false end
    if _G.COOP_ROLE ~= "client" then return false end
    -- the Blueprint classes load with the guest's world
    if StaticFindObject(ELIB .. ".EnergyLibrary_C") and StaticFindObject(GSTATE .. ".Genesis_GameState_C") then
      hook_guest(log)
      return true
    end
    return false
  end)
  log("shipstats: installed")
end

return M
