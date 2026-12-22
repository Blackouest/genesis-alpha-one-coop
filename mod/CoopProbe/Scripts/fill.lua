-- fill.lua (v103, host; guest shows copies): the planet's harvestable resources and its aliens in "away" mode.
-- In a real expedition the C++ part of the expedition game mode (GameModeExpedition) places one resource per unit of
-- the galaxy planet's ElementsToHarvest around the landed shuttle once the expedition starts, picking the Blueprint by
-- the element's type (1 metal, 2 chemical, 3 radiation, 4 plant: BP_MetalResource ... BP_PlantResource), and its
-- ground spawners send the planet's aliens (Taikonu: element 1 x2 + element 7 x8 -> 2 metal + 8 chemical seen,
-- crawlers id 19). In the ship map that game mode does not exist, so this module does the same by hand:
--   resources: 10 s after landing, one per unit, 900-2500 from the landed shuttle, on the ground (line trace).
--     They are not replicated: the guest gets `res+|class|x|y|z|element` and shows its own copy; when the host's
--     one is gone (harvested) the guest drops its copy (`res-|x|y|z`).
--   aliens: from 20 s, every 75 s, two of the planet's aliens (or the game mode's fallback list for its danger level)
--     3000 away, at most 6 alive at once (aliens are replicated actors).
-- Everything left is removed on the way back (resources destroyed, aliens killed the game's way and hidden).
-- v104, harvesting: a player empties a resource with the sample collector's beam (BP_Weapon_BioSucker ->
-- PlanetResource.HarvestResource, C++; the guest's beam runs on the host through `alt|`). At 0 health the game's own
-- OnResourceHarvested wants the expedition game mode and does nothing here, so the host does what it would:
-- AddCargo on the ship's shuttle (the crates its hangar unloads into the ship after the trip), crystal and light hidden
-- on both sides (`res-|x|y|z`).
-- v107, stowaway: the game's rule (BP_PlanetResourceCLASS.OnResourceHarvested -> BP_Harvester.CheckIfAlienGetsIntoCargo):
-- the planet's AlienIDs shuffled, each one with chance = difficulty setting 15 (14 is the shuttle's own unmanned
-- harvest, AddElementToCargo), and only an alien of type 3 or reproduction type 3
-- hides in the crate (AddCargo's AlienID). The hangar's DepositComponent.AddDepositCrate (host) spawns it in the ship
-- when the crate is unloaded. M.stow_prob overrides the chance (tests).
-- v108, HUD line: the game's PlayerLibrary.AddSampleCollectorLog(7, element) on harvest, on both sides (the guest's on
-- `res-|`): the cargo is shared.
-- v104, sites: each of the planet's ItemsToHarvest (Item: Category, ItemId, Tier) is a site the game places on the
-- planet (PlanetSiteSet BP_DefaultPlanetSiteSet: lost supplies, shipwreck, satellite...) holding that item: a player
-- standing next to it scans it for 30 s (BP_SiteCLASS, "20%"... on the HUD), then the item's scheme pickup appears;
-- using it (E) unlocks the scheme in the game instance (UpdateScheme), no expedition game mode needed. The host
-- spawns the site and calls SpawnSchemePickup(item); p0.lua gives the site the nearest player as player 0, so the
-- guest can scan it. The guest gets a copy with the same item (`site+|...`), which scans and shows its pickup on its
-- own; using that copy sends `pick|x|y` and the host uses its own pickup; a pickup taken on the host hides the
-- guest's copy (`pkp-|x|y`).
-- shortcut: the site type is picked at random from three of the set's sites (the set's weights are in a C++
-- distribution asset not read here).
-- shortcut: the planet keeps its ElementsToHarvest (GalaxyBlueprintFunctionLibrary.HarvestElement returned false for
-- it); check on a real trip whether the game lowers them, then do the same.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local RES = "/Game/EdenAlpha1/PlantExpeditions/Ressources/"
local SITES_DIR = "/Game/EdenAlpha1/PlantExpeditions/Sites/"
local SITES = { "BP_LostSuppliesSite", "BP_ShipwreckSite", "BP_SatelliteSite_3" }
local PICKUP = "/Game/EdenAlpha1/Blueprints/Pickups/SchemePickups/BP_SchemePickupCLASS.BP_SchemePickupCLASS_C"
local RES_CLASS = { "BP_MetalResource", "BP_ChemicalResource", "BP_RadiationResource", "BP_PlantResource" }
local GM_CDO = "/Game/EdenAlpha1/PlantExpeditions/PlantExpeditionGameMode.Default__PlantExpeditionGameMode_C"
local FALLBACK = { "FallBackAlienIDsEasy", "FallBackAlienIDsHigh", "FallBackAlienIDsCrit" }
local MAX_ALIVE, WAVE_MS, WAVE = 6, 75000, 2

M.resources = {}  -- host: our resource actors; guest: its copies
M.aliens = {}
M.sites = {}      -- { actor, x, y }
M.run = 0         -- bumped on stop: loops of an old trip end

local function me()
  for _, x in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(x) and safe(function() return x:IsLocallyControlled() end, false) then return x end
  end
end
local function class_of(name, dir)
  dir = dir or RES
  local path = dir .. name .. "." .. name .. "_C"
  local cls = StaticFindObject(path)
  if not valid(cls) and LoadAsset then pcall(LoadAsset, dir .. name); cls = StaticFindObject(path) end
  return valid(cls) and cls or nil
end
local function transform(p, yaw)
  local h = math.rad(yaw or 0) / 2
  return { Translation = p, Rotation = { X = 0, Y = 0, Z = math.sin(h), W = math.cos(h) }, Scale3D = { X = 1, Y = 1, Z = 1 } }
end
-- the ground under (x, y), from well above the landing spot
local function ground(ctx, x, y, z)
  local KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
  local hit = {}
  local ok, r = pcall(function()
    return KSL:LineTraceSingle(ctx, { X = x, Y = y, Z = z + 4000 }, { X = x, Y = y, Z = z - 4000 }, 0, false, {}, 0, hit, true,
      { R = 1, G = 0, B = 0, A = 1 }, { R = 0, G = 1, B = 0, A = 1 }, 0)
  end)
  local gz = ok and r and safe(function() return hit.ImpactPoint.Z end)
  return gz
end
local function around(c, dmin, dmax)
  local a, d = math.random() * 2 * math.pi, dmin + math.random() * (dmax - dmin)
  return c.X + math.cos(a) * d, c.Y + math.sin(a) * d
end
local function spawn(ctx, cls, p, yaw, setup)
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  local t = transform(p, yaw)
  local e = safe(function() return GS:BeginDeferredActorSpawnFromClass(ctx, cls, t, 1, nil) end)
  if not valid(e) then return nil end
  if setup then pcall(setup, e) end
  pcall(function() GS:FinishSpawningActor(e, t) end)
  return e
end

local function guests_send(msg)
  local ch = package.loaded["channel"]
  if not ch then return end
  for _, pc in ipairs(FindAllOf("PlayerController") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then ch.to_guest_quiet(pc, msg) end
  end
end
M.guests_send = guests_send  -- pilot.lua

-- planet: { elements = {{id, amount}}, aliens = {ids}, danger = n }, read by away.planet_maps
local function element_type(ctx, id)
  local lib = StaticFindObject("/Game/EdenAlpha1/Blueprints/Library/EnergyLibrary.Default__EnergyLibrary_C")
  local el = {}
  pcall(function() lib:ReturnElementFromID(id, ctx, el) end)
  return safe(function() return (el.Element or el).ElementType end, 0)
end

local function place_resources(log, c, planet)
  local ctx = me()
  if not ctx then return end
  local n = 0
  for _, e in ipairs(planet.elements or {}) do
    local name = RES_CLASS[element_type(ctx, e.id)]
    local cls = name and class_of(name)
    for _ = 1, cls and e.amount or 0 do
      local x, y = around(c, 900, 2500)
      local z = ground(ctx, x, y, c.Z)
      if z then
        local yaw = math.random(0, 359)
        local a = spawn(ctx, cls, { X = x, Y = y, Z = z }, yaw, function(a) a.ElementID = e.id end)
        if a then
          n = n + 1
          M.resources[#M.resources + 1] = { actor = a, x = x, y = y, z = z, id = e.id, type = e.type }
          guests_send(string.format("res+|%s|%.0f|%.0f|%.0f|%d|%d", name, x, y, z, e.id, yaw))
        end
      end
    end
  end
  log("fill: " .. n .. " resources around the landed shuttle")
end

local function item_of(it) return { Category = it.cat, ItemId = it.id, Tier = it.tier, Amount = 0, Position = { X = 0, Y = 0, Z = 0 } } end

local function make_site(ctx, name, p, yaw, it)
  local cls = class_of(name, SITES_DIR)
  local a = cls and spawn(ctx, cls, p, yaw)
  if not a then return nil end
  pcall(function() a:SpawnSchemePickup(item_of(it)) end)
  pcall(function() a:OnExpeditionStarted() end)
  M.sites[#M.sites + 1] = { actor = a, x = p.X, y = p.Y, item = it }
  return a
end

local function place_sites(log, c, planet)
  local ctx = me()
  if not ctx then return end
  for _, it in ipairs(planet.items or {}) do
    local x, y = around(c, 3000, 5000)
    local z = ground(ctx, x, y, c.Z)
    local name = SITES[math.random(1, #SITES)]
    local yaw = math.random(0, 359)
    if z and make_site(ctx, name, { X = x, Y = y, Z = z }, yaw, it) then
      log(string.format("fill: site %s at %.0f,%.0f holds item cat %s id %s tier %s", name, x, y, tostring(it.cat), tostring(it.id), tostring(it.tier)))
      guests_send(string.format("site+|%s|%.0f|%.0f|%.0f|%d|%d|%d|%d", name, x, y, z, yaw, it.cat, it.id, it.tier))
    end
  end
end

-- the pickup of the site nearest to (x, y), spawned now if the site has not finished its scan
local function pickup_near(x, y)
  local best, bd
  for _, pk in ipairs(FindAllOf("BP_SchemePickupCLASS_C") or {}) do
    local l = valid(pk) and safe(function() return pk:K2_GetActorLocation() end)
    if l then
      local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2
      if not bd or d < bd then best, bd = pk, d end
    end
  end
  if best and bd < 1500 ^ 2 then return best end
  for _, st in ipairs(M.sites) do
    if valid(st.actor) and (st.x - x) ^ 2 + (st.y - y) ^ 2 < 1500 ^ 2 then
      pcall(function() st.actor:SpawnPickup() end)
      return pickup_near(x, y)
    end
  end
end

-- host: the guest used its copy of a pickup
function M.on_pick(log, body)
  local x, y = body:match("^pick|(%-?%d+)|(%-?%d+)$")
  if not x then return end
  local pk = pickup_near(tonumber(x), tonumber(y))
  if not pk then log("fill: guest picked an item at " .. x .. "," .. y .. ", none here"); return end
  if not safe(function() return pk.IsPickupCollected end, false) then pcall(function() pk:OnUseByPlayer() end) end
  log("fill: guest took the item at " .. x .. "," .. y)
end

-- guest: tell the host when a pickup copy is used here (one hook, set when the first site copy comes)
local pick_hooked = false
local function hook_pick(log)
  if pick_hooked then return end
  pick_hooked = true
  pcall(LoadAsset, PICKUP:match("^(.-)%.[^.]+$"))
  local ok, err = pcall(RegisterHook, PICKUP .. ":OnUseByPlayer", function(ctx)
    local pk = ctx:get()
    local l = safe(function() return pk.RootComponent.RelativeLocation end)
    if not l then return end
    local x, y = l.X, l.Y
    GT_delay(1, function()
      local ch = package.loaded["channel"]
      if ch then ch.to_host(log, string.format("pick|%.0f|%.0f", x, y)) end
      return true
    end)
  end)
  log("fill: guest hook on scheme pickups -> " .. (ok and "ok" or tostring(err)))
end

local function alien_ids(planet)
  if planet.aliens and #planet.aliens > 0 then return planet.aliens end
  local list = {}
  local cdo = StaticFindObject(GM_CDO)
  local key = FALLBACK[(planet.danger or 0) >= 7 and 3 or (planet.danger or 0) >= 4 and 2 or 1]
  pcall(function() cdo[key]:ForEach(function(_, v) list[#list + 1] = v:get() end) end)
  return list
end

local function alien_wave(log, c, ids)
  local alive = {}
  for _, a in ipairs(M.aliens) do if valid(a) and not safe(function() return a.IsDead end, false) then alive[#alive + 1] = a end end
  M.aliens = alive
  local ctx = me()
  if not ctx or #ids == 0 then return end
  local lib = StaticFindObject("/Game/EdenAlpha1/Blueprints/Library/AlienLibrary.Default__AlienLibrary_C")
  local made = 0
  for _ = 1, math.min(WAVE, MAX_ALIVE - #alive) do
    local x, y = around(c, 2800, 3400)
    local z = ground(ctx, x, y, c.Z)
    if z then
      local id = ids[math.random(1, #ids)]
      local out = {}
      pcall(function() lib:SpawnAlien(id, transform({ X = x, Y = y, Z = z + 100 }, math.random(0, 359)), 0, false, false, false, ctx, out) end)
      local a = safe(function() return out.AlienCharacter end)
      if not valid(a) then
        -- out value not handed back: take the alien standing at that spot
        for _, b in ipairs(FindAllOf("AlienCharacterCLASS_C") or {}) do
          local l = valid(b) and safe(function() return b:K2_GetActorLocation() end)
          if l and (l.X - x) ^ 2 + (l.Y - y) ^ 2 < 300 ^ 2 then a = b end
        end
      end
      if valid(a) then M.aliens[#M.aliens + 1] = a; made = made + 1 end
    end
  end
  if made > 0 then log("fill: " .. made .. " aliens (" .. #M.aliens .. " alive)") end
end

local function empty_look(a)
  pcall(function() a.Element:SetHiddenInGame(true, false) end)
  pcall(function() a.PointLight:SetVisibility(false, false) end)
end

local function stowaway(log, ctx, planet)
  local ids = {}
  for _, v in ipairs(planet.aliens or {}) do ids[#ids + 1] = v end  -- the game uses the planet's list only
  local gfl = StaticFindObject("/Script/Genesis.Default__GenesisFunctionLibrary")
  local prob = M.stow_prob or safe(function() return gfl:GetDifficultySetting(ctx, 15) end, 0) or 0
  local lib = StaticFindObject("/Game/EdenAlpha1/Blueprints/Library/AlienLibrary.Default__AlienLibrary_C")
  for i = #ids, 2, -1 do local j = math.random(1, i); ids[i], ids[j] = ids[j], ids[i] end
  for _, id in ipairs(ids) do
    if math.random() <= prob then
      local found, data = {}, {}
      pcall(function() lib:GetAlienDataFromID(id, ctx, found, data) end)
      local t, rt
      for k, v in pairs(data.AlienData or data) do  -- struct fields carry a GUID suffix
        if type(k) == "string" and k:find("^AlienType") then t = v end
        if type(k) == "string" and k:find("^ReproductionType") then rt = v end
      end
      log(string.format("fill: stowaway roll id %s (chance %.2f): type %s, repro %s", tostring(id), prob, tostring(t), tostring(rt)))
      if t == 3 or rt == 3 then return id end
    end
  end
  return -1
end
M.stowaway = stowaway  -- hot test scripts

local function hud_line(log, id)
  local lib = StaticFindObject("/Game/EdenAlpha1/Blueprints/Library/PlayerLibrary.Default__PlayerLibrary_C")
  local ok, err = pcall(function() lib:AddSampleCollectorLog(7, id, me()) end)
  if not ok then log("fill: HUD line -> " .. tostring(err)) end
end

local function collect(log, r, planet)
  empty_look(r.actor)
  local el = { ElementType = r.type or 0, ElementId = r.id, Amount = 1, IsHidden = false }
  local sh
  for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do
    if valid(h) and safe(function() return h.RootComponent.RelativeLocation.X < 300000 end, false) then sh = h end
  end
  local before = safe(function() return sh.DepositComponent.RemainingDepositCapacity end)
  local stow = stowaway(log, me() or sh, planet or {})
  pcall(function() sh:AddCargo(el, stow) end)
  local after = safe(function() return sh.DepositComponent.RemainingDepositCapacity end)
  if after and after <= 0 then M.full = true end  -- the crew stops harvesting (pilot.lua)
  log(string.format("fill: element %d harvested -> ship shuttle space %s -> %s, stowaway %d", r.id, tostring(before), tostring(after), stow))
  hud_line(log, r.id)
end

-- host: start filling around the landed shuttle at c
function M.start(log, c, planet)
  if not planet then log("fill: planet unknown, nothing placed"); return end
  M.run = M.run + 1
  M.full = false
  local run = M.run
  GT_delay(10000, function()
    if run == M.run then place_resources(log, c, planet); place_sites(log, c, planet) end
    return true
  end)
  local ids = alien_ids(planet)
  log("fill: aliens of this planet: " .. table.concat(ids, ","))
  local first = true
  GT_delay(20000, function()
    if run ~= M.run then return true end
    alien_wave(log, c, ids)
    GT_loop(WAVE_MS, function()
      if run ~= M.run then return true end
      alien_wave(log, c, ids)
      return false
    end)
    return true
  end)
  -- harvested resources: into the ship shuttle's cargo, and the guest's copy emptied
  GT_loop(1000, function()
    if run ~= M.run then return true end
    for _, r in ipairs(M.resources) do
      if not r.done and valid(r.actor) and safe(function() return r.actor.Health <= 0 end, false) then
        r.done = true
        collect(log, r, planet)
        guests_send(string.format("res-|%.0f|%.0f|%.0f", r.x, r.y, r.z))
      end
    end
    -- items taken on the host: hide the guest's copy
    for _, st in ipairs(M.sites) do
      if not st.taken then
        for _, pk in ipairs(FindAllOf("BP_SchemePickupCLASS_C") or {}) do
          local l = valid(pk) and safe(function() return pk:K2_GetActorLocation() end)
          if l and (l.X - st.x) ^ 2 + (l.Y - st.y) ^ 2 < 1500 ^ 2 and safe(function() return pk.IsPickupCollected end, false) then
            st.taken = true
            guests_send(string.format("pkp-|%.0f|%.0f", st.x, st.y))
            log(string.format("fill: item of the site at %.0f,%.0f taken", st.x, st.y))
          end
        end
      end
    end
    return false
  end)
end

-- host: the trip is over
function M.stop(log)
  M.run = M.run + 1
  local n, k = 0, 0
  for _, r in ipairs(M.resources) do if valid(r.actor) then pcall(function() r.actor:K2_DestroyActor() end); n = n + 1 end end
  M.resources = {}
  local ns = 0
  for _, st in ipairs(M.sites) do if valid(st.actor) then pcall(function() st.actor:K2_DestroyActor() end); ns = ns + 1 end end
  M.sites = {}
  for _, pk in ipairs(FindAllOf("BP_SchemePickupCLASS_C") or {}) do
    if valid(pk) and safe(function() return pk.RootComponent.RelativeLocation.X > 300000 end, false) then pcall(function() pk:K2_DestroyActor() end) end
  end
  if ns > 0 then log("fill: " .. ns .. " sites removed") end
  guests_send("res-|all")
  for _, a in ipairs(M.aliens) do
    if valid(a) and not safe(function() return a.IsDead end, false) then
      -- the game's way (K2_DestroyActor on aliens was followed by a host crash): dead, then removed by the game
      pcall(function() a.IsDead = true; a.Health = 0 end)
      pcall(function() a:AttemptToLetCharacterDieVisuals() end)
      pcall(function() a:SetActorHiddenInGame(true) end)
      k = k + 1
    end
  end
  M.aliens = {}
  log("fill: trip over, " .. n .. " resources removed, " .. k .. " aliens left behind")
end

-- guest: copies of the host's resources
function M.on_msg(log, body)
  if body == "res-|all" then
    for _, r in ipairs(M.resources) do if valid(r.actor) then pcall(function() r.actor:K2_DestroyActor() end) end end
    M.resources = {}
    for _, st in ipairs(M.sites) do if valid(st.actor) then pcall(function() st.actor:K2_DestroyActor() end) end end
    M.sites = {}
    for _, pk in ipairs(FindAllOf("BP_SchemePickupCLASS_C") or {}) do
      if valid(pk) and safe(function() return pk.RootComponent.RelativeLocation.X > 300000 end, false) then pcall(function() pk:K2_DestroyActor() end) end
    end
    return
  end
  local sname, sx, sy, sz, syaw, cat, iid, tier = body:match("^site%+|([%w_]+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%d+)|(%d+)|(%d+)|(%d+)$")
  if sname then
    hook_pick(log)
    local ctx = me()
    local a = ctx and make_site(ctx, sname, { X = tonumber(sx), Y = tonumber(sy), Z = tonumber(sz) }, tonumber(syaw),
      { cat = tonumber(cat), id = tonumber(iid), tier = tonumber(tier) })
    log("fill: site copy " .. sname .. " at " .. sx .. "," .. sy .. " -> " .. tostring(a ~= nil))
    return
  end
  local px, py = body:match("^pkp%-|(%-?%d+)|(%-?%d+)$")
  if px then
    px, py = tonumber(px), tonumber(py)
    local item
    for _, st in ipairs(M.sites) do
      if (st.x - px) ^ 2 + (st.y - py) ^ 2 < 25 then item = st.item; pcall(function() st.actor.IsPickupSpawned = true end) end
    end
    for _, pk in ipairs(FindAllOf("BP_SchemePickupCLASS_C") or {}) do
      local l = valid(pk) and safe(function() return pk:K2_GetActorLocation() end)
      if l and (l.X - px) ^ 2 + (l.Y - py) ^ 2 < 1500 ^ 2 then
        -- this player used its own copy: already unlocked here
        if safe(function() return pk.IsPickupCollected end, false) then item = nil end
        pcall(function() pk:OnPickupCollected() end)
      end
    end
    -- v105: the scheme taken by the host is unlocked here too, with the game's card
    -- (22 and 36 are transmissions: the pickup does not go through UpdateScheme for them)
    if item and item.cat ~= 22 and item.cat ~= 36 then
      local ok, err = pcall(function() FindFirstOf("Genesis_GameInstance_C"):UpdateScheme(item.id, item.cat, item.tier, true) end)
      log("fill: scheme cat " .. item.cat .. " id " .. item.id .. " unlocked here -> " .. (ok and "ok" or tostring(err)))
    end
    log("fill: item of the site at " .. px .. "," .. py .. " taken on the host")
    return
  end
  local name, x, y, z, id, yaw = body:match("^res%+|([%w_]+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%d+)|(%d+)$")
  if name then
    local cls, ctx = class_of(name), me()
    local p = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
    local a = cls and ctx and spawn(ctx, cls, p, tonumber(yaw), function(a) a.ElementID = tonumber(id) end)
    if a then M.resources[#M.resources + 1] = { actor = a, x = p.X, y = p.Y, z = p.Z, id = tonumber(id) } end
    return
  end
  x, y, z = body:match("^res%-|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
  if x then
    for i, r in ipairs(M.resources) do
      if math.abs(r.x - tonumber(x)) < 5 and math.abs(r.y - tonumber(y)) < 5 then
        if valid(r.actor) then empty_look(r.actor) end
        if r.id and not r.done then r.done = true; hud_line(log, r.id) end
        log("fill: resource at " .. x .. "," .. y .. " harvested on the host")
        return
      end
    end
  end
end

return M
