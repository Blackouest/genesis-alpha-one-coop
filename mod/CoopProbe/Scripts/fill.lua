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
-- shortcut: what a player harvests is not added to any cargo yet (the expedition game mode's cargo does not exist in
-- the ship map), and the guest's own copies cannot be harvested; next step.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local RES = "/Game/EdenAlpha1/PlantExpeditions/Ressources/"
local RES_CLASS = { "BP_MetalResource", "BP_ChemicalResource", "BP_RadiationResource", "BP_PlantResource" }
local GM_CDO = "/Game/EdenAlpha1/PlantExpeditions/PlantExpeditionGameMode.Default__PlantExpeditionGameMode_C"
local FALLBACK = { "FallBackAlienIDsEasy", "FallBackAlienIDsHigh", "FallBackAlienIDsCrit" }
local MAX_ALIVE, WAVE_MS, WAVE = 6, 75000, 2

M.resources = {}  -- host: our resource actors; guest: its copies
M.aliens = {}
M.run = 0         -- bumped on stop: loops of an old trip end

local function me()
  for _, x in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(x) and safe(function() return x:IsLocallyControlled() end, false) then return x end
  end
end
local function class_of(name)
  local path = RES .. name .. "." .. name .. "_C"
  local cls = StaticFindObject(path)
  if not valid(cls) and LoadAsset then pcall(LoadAsset, RES .. name); cls = StaticFindObject(path) end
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
          M.resources[#M.resources + 1] = { actor = a, x = x, y = y, z = z }
          guests_send(string.format("res+|%s|%.0f|%.0f|%.0f|%d|%d", name, x, y, z, e.id, yaw))
        end
      end
    end
  end
  log("fill: " .. n .. " resources around the landed shuttle")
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

-- host: start filling around the landed shuttle at c
function M.start(log, c, planet)
  if not planet then log("fill: planet unknown, nothing placed"); return end
  M.run = M.run + 1
  local run = M.run
  GT_delay(10000, function() if run == M.run then place_resources(log, c, planet) end; return true end)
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
  -- harvested resources: tell the guest to drop its copy
  GT_loop(2000, function()
    if run ~= M.run then return true end
    for i = #M.resources, 1, -1 do
      local r = M.resources[i]
      if not valid(r.actor) or safe(function() return r.actor.Health <= 0 end, false) then
        guests_send(string.format("res-|%.0f|%.0f|%.0f", r.x, r.y, r.z))
        table.remove(M.resources, i)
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
    return
  end
  local name, x, y, z, id, yaw = body:match("^res%+|([%w_]+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%d+)|(%d+)$")
  if name then
    local cls, ctx = class_of(name), me()
    local p = { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) }
    local a = cls and ctx and spawn(ctx, cls, p, tonumber(yaw), function(a) a.ElementID = tonumber(id) end)
    if a then M.resources[#M.resources + 1] = { actor = a, x = p.X, y = p.Y, z = p.Z } end
    return
  end
  x, y, z = body:match("^res%-|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
  if x then
    for i, r in ipairs(M.resources) do
      if math.abs(r.x - tonumber(x)) < 5 and math.abs(r.y - tonumber(y)) < 5 then
        if valid(r.actor) then pcall(function() r.actor:K2_DestroyActor() end) end
        table.remove(M.resources, i)
        log("fill: resource at " .. x .. "," .. y .. " harvested on the host")
        return
      end
    end
  end
end

return M
