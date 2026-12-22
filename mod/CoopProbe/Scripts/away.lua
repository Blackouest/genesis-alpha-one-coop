-- away.lua (v101 host, v102 guest too): one player goes down to the planet while the other stays aboard.
-- A server has one world, so the game's own trip (StartExpedition: the whole server travels to ExpeditionMain)
-- cannot leave anyone aboard. With a guest connected, the shuttle's two trip calls are skipped instead:
-- BP_Harvester calls TakeDefensesAndKillAliensInsideHarvester just before it asks for player 0 to call
-- StartExpedition / StopExpedition; from that moment p0.lua hands that shuttle no player 0 for 8 s
-- (_G.AWAY_BLOCK), so both calls land on None and are skipped. Then:
--   way down: ExpeditionMain, the planet ground and its sky are loaded far away in the ship map (the planet the game
--     chose: GameInstance.ExpeditionPlanet -> galaxy planet -> PlanetMapId / ZoneId / SunMapId -> the expedition game
--     mode's Planets table, ground and sky placed at minus the landing zone, as the real trip does), the host is put
--     in the landed shuttle; levels.lua sends the new levels to the guest by itself.
--   way back: the landed shuttle's own launch terminal; the host is put back in the ship's shuttle, which is reset,
--     and the planet levels are dropped.
-- v102: whoever stands in the ship's shuttle at takeoff goes down (host, guest or both; the shuttle counts any
-- player as aboard). A guest moves itself on an order from the host (`away|go|x|y|z`, `away|back|x|y|z`) once its
-- copy of the planet is there, then tells the host (`away|at|x|y|z`), which moves the server's copy to the same spot
-- (as a Portare lichen does: both sides; a move made on one side only is undone or leaves the pawn stuck). The guest
-- can launch the landed shuttle from its own terminal (`away|launch`).
-- Not done here (the expedition game mode does not run in the ship map): crew on the planet, resources, aliens
-- spawned by the game mode, cargo.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end

local HOOK = "/Game/EdenAlpha1/Blueprints/Player/BP_Harvester.BP_Harvester_C:TakeDefensesAndKillAliensInsideHarvester"
local GM_CDO = "/Game/EdenAlpha1/PlantExpeditions/PlantExpeditionGameMode.Default__PlantExpeditionGameMode_C"
local BASE = { X = 600000, Y = 0, Z = 0 }           -- prototype spot: nothing of the ship is out there
local PLAYER_START = { X = 21, Y = -90, Z = 245 }    -- the landed shuttle's NetworkPlayerStart, from BASE
local SHIP_SHUTTLE = { X = -13150, Y = -1150, Z = 160 } -- inside the ship's shuttle (hangar save)
M.state = nil       -- nil, "loading", "down"
M.levels = {}

local GUEST_SHIFT = 70  -- a guest lands that far beside the host's spot (Y), so the two capsules do not overlap
M.guest_down = false   -- guest side: this player is on the planet

local function add(a, b) return { X = a.X + b.X, Y = a.Y + b.Y, Z = a.Z + b.Z } end
local function spot_str(v) return string.format("%.0f|%.0f|%.0f", v.X, v.Y, v.Z) end
local function parse_spot(s) local x, y, z = s:match("^(-?[%d.]+)|(-?[%d.]+)|(-?[%d.]+)"); if x then return { X = tonumber(x), Y = tonumber(y), Z = tonumber(z) } end end

local function me()
  for _, x in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(x) and safe(function() return x:IsLocallyControlled() end, false) then return x end
  end
end
local function guest_here()
  local n = 0
  for _, pc in ipairs(FindAllOf("PlayerController") or {}) do if valid(pc) then n = n + 1 end end
  return n >= 2
end
-- a property read, not K2_GetActorLocation: UFunction calls inside a hook return nothing
local function far(actor) return safe(function() return actor.RootComponent.RelativeLocation.X > BASE.X / 2 end, false) end
local function ship_shuttle()
  for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do if valid(h) and not far(h) then return h end end
end

local function landed_shuttle()
  for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do if valid(h) and far(h) then return h end end
end
-- v106: the real trip lowers the landed shuttle's hatch by itself; here it stayed shut and nobody could walk out
local function open_landed(log)
  log("away: landed shuttle's hatch opened -> " .. tostring((pcall(function() landed_shuttle():OpenHarvesterHatchInstant() end))))
end

-- the planet the game set up for this trip -> ground map, landing zone, sky map.
-- The galaxy's PlanetMapId / ZoneId / SunMapId are big random numbers: the game takes them modulo the table sizes
-- (checked against a real trip: Taikonu 4022 % 6 -> PLANET_Dessert, 26657 % 3 -> its third zone, as loaded).
-- UE struct arrays are read with ForEach: indexing the game mode's Planets array returned garbage.
local sets
local function planet_sets()
  if sets then return sets end
  local t = {}
  StaticFindObject(GM_CDO).Planets:ForEach(function(_, e)
    local z = e:get()
    local it = { map = z.PlanetMapName:ToString(), zones = {}, suns = {} }
    z.LandingZones:ForEach(function(_, x) local l = x:get().Location; it.zones[#it.zones + 1] = { X = l.X, Y = l.Y, Z = l.Z } end)
    z.SunMaps:ForEach(function(_, x) it.suns[#it.suns + 1] = x:get():ToString() end)
    t[#t + 1] = it
  end)
  sets = t
  return t
end

function M.planet_maps(log)
  local gi = FindFirstOf("Genesis_GameInstance_C")
  local ep = gi.ExpeditionPlanet
  local sx, sy, pi = ep.SunX, ep.SunY, ep.Planet
  local name, mid, zid, sid
  gi.Galaxy.SunSystems:ForEach(function(_, e)
    local s = e:get()
    if not name and s.PosX == sx and s.PosY == sy then
      -- by index: a ForEach nested in the SunSystems ForEach crashed the host inside UE4SS
      local p = s.Planets[pi + 1]
      name, mid, zid, sid = p.PlanetName:ToString(), p.PlanetMapId, p.ZoneId, p.SunMapId
      -- v103 (fill.lua): what to harvest and which aliens, read by index (no ForEach inside this ForEach)
      local pl = { elements = {}, aliens = {}, danger = p.DangerLevel }
      local el, al = p.ElementsToHarvest, p.AlienIDs
      for i = 1, el:GetArrayNum() do
        local e = el[i]
        pl.elements[#pl.elements + 1] = { id = e.ElementId, amount = e.Amount, type = safe(function() return e.ElementType end, 0) }
      end
      for i = 1, al:GetArrayNum() do pl.aliens[#pl.aliens + 1] = al[i] end
      -- v104: the planet's objects (site loot: weapon, module, upgrade schemes...), struct Item
      pl.items = {}
      local it = p.ItemsToHarvest
      for i = 1, it:GetArrayNum() do local x = it[i]; pl.items[#pl.items + 1] = { cat = x.Category, id = x.ItemId, tier = x.Tier } end
      M.planet = pl
    end
  end)
  local all = planet_sets()
  if not name or mid < 0 or #all == 0 then log("away: planet " .. sx .. "," .. sy .. "," .. pi .. " not found"); return nil end
  local set = all[mid % #all + 1]
  local zi, si = zid % #set.zones + 1, sid % #set.suns + 1
  local z, ground, sky = set.zones[zi], set.map, set.suns[si]
  log(string.format("away: planet %s (%d,%d,%d): %s zone %d (%.0f,%.0f,%.0f), sky %s", name, sx, sy, pi, ground, zi, z.X, z.Y, z.Z, sky))
  return ground, { X = BASE.X - z.X, Y = BASE.Y - z.Y, Z = BASE.Z - z.Z }, sky
end

local function drop_all(log)
  for _, sl in ipairs(M.levels) do
    pcall(function() sl:SetShouldBeLoaded(false) end)
    pcall(function() sl:SetShouldBeVisible(false) end)
    pcall(function() sl:SetIsRequestingUnloadAndRemoval(true) end)
  end
  if #M.levels > 0 then log("away: " .. #M.levels .. " planet levels dropped") end
  M.levels = {}
end

local function reset_ship_shuttle(log)
  local h = ship_shuttle()
  if not h then return end
  pcall(function() h.ExpeditionState = 0 end)
  -- docked and idle (0): with 4 (unloading) the hangar waited for storage space it never got, and while not 0/1/5
  -- the shuttle does not mark players stepping in as aboard, so it could not leave again
  -- (after ResetHarvester, which puts it back to 4). v104: with cargo from the planet (fill.lua) it stays 4, unloading:
  -- the hangar then sends the crates to the ship's storage as after a real trip, and sets 0 once it is empty
  pcall(function() h:ResetHarvester() end)
  pcall(function() h:OpenHarvesterHatchInstant() end)
  pcall(function() h:UnblockDoor() end)
  local dc = safe(function() return h.DepositComponent end)
  local empty = safe(function() return dc.RemainingDepositCapacity >= dc.MaximumDepositCapacity end, true)
  if empty then pcall(function() h.CurrentHarvesterStatus = 0 end) else pcall(function() h.CurrentHarvesterStatus = 4 end) end
  log("away: ship shuttle reset -> status " .. tostring(safe(function() return h.CurrentHarvesterStatus end)))
end

function M.down(log)
  if M.state then return end
  local p = me()
  if not p then return end
  -- who rides: every player pawn standing in the ship's shuttle now (the host if nobody is found)
  local riders = {}
  for _, x in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    local l = valid(x) and safe(function() return x:K2_GetActorLocation() end)
    if l and (l.X - SHIP_SHUTTLE.X) ^ 2 + (l.Y - SHIP_SHUTTLE.Y) ^ 2 < 900 ^ 2 and math.abs(l.Z - SHIP_SHUTTLE.Z) < 400 then riders[#riders + 1] = x end
  end
  if #riders == 0 then riders = { p } end
  local okp, ground, at, sky = pcall(M.planet_maps, log)
  if not okp then log("away: planet not read: " .. tostring(ground)); return end
  if not ground then return end
  M.state = "loading"
  local pc = p:GetController()
  local lsd = StaticFindObject("/Script/Engine.Default__LevelStreamingDynamic")
  local rot = { Pitch = 0, Yaw = 0, Roll = 0 }
  for _, it in ipairs({ { "/Game/Maps/Expeditions/ExpeditionMain", BASE }, { ground, at }, { sky, at } }) do
    local sl = safe(function() return lsd:LoadLevelInstance(pc, it[1], it[2], rot, {}) end)
    if sl then M.levels[#M.levels + 1] = sl end
    log("away: loading " .. it[1] .. " -> " .. tostring(sl ~= nil))
  end
  local t = 0
  GT_loop(1000, function()
    t = t + 1
    local loaded = 0
    for _, sl in ipairs(M.levels) do if safe(function() return sl:GetLoadedLevel():IsValid() end, false) then loaded = loaded + 1 end end
    local landed
    for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do if valid(h) and far(h) then landed = h end end
    if loaded == #M.levels and landed then
      -- one more second for the ground's collision
      GT_delay(1500, function()
        local start, names, k = add(BASE, PLAYER_START), {}, 0
        for _, x in ipairs(riders) do
          if valid(x) then
            if safe(function() return x:IsLocallyControlled() end, false) then
              x:K2_SetActorLocation(start, false, {}, true); names[#names + 1] = "host"
            else
              k = k + 1
              local pc = safe(function() return x:GetController() end)
              local ch = package.loaded["channel"]
              if pc and ch then ch.to_guest(log, pc, "away|go|" .. spot_str(add(start, { X = 0, Y = GUEST_SHIFT * k, Z = 0 }))) end
              names[#names + 1] = "guest"
            end
          end
        end
        M.state = "down"
        open_landed(log)
        local okf = pcall(function()
          local h = FindAllOf("BP_Harvester_C") or {}
          for _, x in ipairs(h) do if valid(x) and far(x) then
            require("fill").start(log, x:K2_GetActorLocation(), M.planet)
            local ok, err = pcall(require("pilot").start, log, p, x)
            if not ok then log("away: crew not brought along: " .. tostring(err)) end
          end end
        end)
        if not okf then log("away: planet fill not started") end
        log("away: planet ready after " .. t .. " s; going down: " .. table.concat(names, ", "))
        return true
      end)
      return true
    end
    if t >= 90 then
      log("away: planet not loaded after 90 s (" .. loaded .. "/" .. #M.levels .. ") -> trip cancelled")
      drop_all(log); reset_ship_shuttle(log); M.state = nil
      return true
    end
    return false
  end)
end

function M.up(log)
  if M.state ~= "down" then return end
  M.state = "loading"
  local k = 0
  for _, x in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    local l = valid(x) and safe(function() return x:K2_GetActorLocation() end)
    if l and l.X > BASE.X / 2 then
      if safe(function() return x:IsLocallyControlled() end, false) then
        -- out of the landed shuttle's terminal first (the game's own exit): the view stayed on that terminal's
        -- camera once its level was dropped
        pcall(function() x:MoveAwayFromCurrentInteraction(true, false) end)
        GT_delay(1500, function()
          x:K2_SetActorLocation(SHIP_SHUTTLE, false, {}, true)
          pcall(function() x:GetController():SetViewTargetWithBlend(x, 0, 0, 0, false) end)
          log("away: host back in the ship's shuttle")
          return true
        end)
      else
        k = k + 1
        local pc = safe(function() return x:GetController() end)
        local ch = package.loaded["channel"]
        if pc and ch then ch.to_guest(log, pc, "away|back|" .. spot_str(add(SHIP_SHUTTLE, { X = 0, Y = GUEST_SHIFT * k, Z = 0 }))) end
      end
    end
  end
  GT_delay(1500, function() reset_ship_shuttle(log); return true end)
  -- the guest needs a few seconds to come back before its planet copy goes
  pcall(function() require("pilot").stop(log) end)
  pcall(function() require("fill").stop(log) end)
  GT_delay(8000, function() drop_all(log); M.state = nil; return true end)
end

-- guest side: move this player once its copy of the planet (the landed shuttle) is there, then tell the host
local function guest_move(log, spot, down)
  local n = 0
  GT_loop(500, function()
    n = n + 1
    local ready = not down
    if down then for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do if valid(h) and far(h) then ready = n >= 6 end end end
    if not ready and n < 120 then return false end
    local p = me()
    if not p then return true end
    if not down then pcall(function() p:MoveAwayFromCurrentInteraction(true, false) end) end
    GT_delay(down and 1 or 1500, function()
      p:K2_SetActorLocation(spot, false, {}, true)
      pcall(function() p:GetController():SetViewTargetWithBlend(p, 0, 0, 0, false) end)
      M.guest_down = down
      if down then open_landed(log) end
      local rv = package.loaded["reveal"]
      if rv then pcall(rv.watch, log) end
      local ch = package.loaded["channel"]
      if ch then ch.to_host(log, "away|at|" .. spot_str(spot)) end
      log("away: guest " .. (down and "on the planet" or "back in the ship's shuttle") .. (ready and "" or " (planet not seen after 60 s)"))
      return true
    end)
    return true
  end)
end

function M.on_msg(log, body)
  local cmd, rest = body:match("^away|(%a+)|?(.*)$")
  local spot = rest and parse_spot(rest)
  if (cmd == "go" or cmd == "back") and spot then guest_move(log, spot, cmd == "go") end
end

local PLANET_LAUNCH = "/Game/EdenAlpha1/Blueprints/Player/BP_Harvester.BP_Harvester_C:HarvesterLaunchActivatedOnPlanet"
local GAME_MODE = "/Game/EdenAlpha1/Blueprints/Library/PlayerLibrary.PlayerLibrary_C:GetCurrentGameMode"

local function block_all(s)
  for _, h in ipairs(FindAllOf("BP_Harvester_C") or {}) do
    pcall(function() _G.AWAY_BLOCK[h:GetAddress()] = os.time() + s end)
  end
end

local terminal_class = {}  -- class address -> is the shuttle's terminal widget

-- far actors and the shuttle terminal widget hear "not on the ship" (see install)
local function game_mode_hook(_, wc, onship)
  if not (M.state or M.guest_down) then return end
  pcall(function()
    local obj = wc:get()
    local cls = obj:GetClass()
    local key = cls:GetAddress()
    local t = terminal_class[key]
    if t == nil then t = cls:GetFName():ToString() == "HarvesterTerminal_C"; terminal_class[key] = t end
    if t or far(obj) then onship:set(false) end
  end)
end

function M.install(log)
  _G.AWAY_BLOCK = _G.AWAY_BLOCK or {}
  local ch = package.loaded["channel"]
  if ch then
    -- host side: a guest's move done (move the server's copy there too) or its launch from the landed terminal
    -- v104: the guest used its copy of a site's item
    ch.handlers["pick"] = function(_, _, body) GT_delay(1, function() require("fill").on_pick(log, body); return true end) end
    ch.handlers["away"] = function(_, sender, body)
      local cmd, rest = body:match("^away|(%a+)|?(.*)$")
      GT_delay(1, function()
        if cmd == "at" then
          local spot = parse_spot(rest or "")
          local pawn = spot and safe(function() return sender.Pawn end)
          if valid(pawn) then pawn:K2_SetActorLocation(spot, false, {}, true); log("away: guest's copy moved to " .. rest) end
        elseif cmd == "launch" and M.state == "down" then
          local h = landed_shuttle()
          log("away: guest launched the landed shuttle -> " .. tostring(h and pcall(function() h:HarvesterLaunchActivatedOnPlanet() end)))
        end
        return true
      end)
    end
  end
  -- the shuttle's class is loaded with the ship map only; the role is known once in game
  GT_loop(3000, function()
    if not (_G.COOP_ROLE == "host" or _G.COOP_ROLE == "client") or not StaticFindObject(HOOK) then return false end
    if _G.COOP_ROLE == "client" then
      -- the guest's copies of the shuttles never call the trip themselves (their player 0 is the guest)
      pcall(RegisterHook, HOOK, function(ctx) pcall(function() _G.AWAY_BLOCK[ctx:get():GetAddress()] = os.time() + 8 end) end)
      local ok, err = pcall(RegisterHook, PLANET_LAUNCH, function()
        if not M.guest_down then return end
        block_all(25)
        GT_delay(1, function() if ch then ch.to_host(log, "away|launch") end; return true end)
      end)
      log("away: guest hook on the planet launch -> " .. (ok and "ok" or tostring(err)))
      ok, err = pcall(RegisterHook, GAME_MODE, game_mode_hook)
      log("away: guest hook on GetCurrentGameMode -> " .. (ok and "ok" or tostring(err)))
      return true
    end
    -- way down: TakeDefensesAndKillAliensInsideHarvester runs just before the shuttle asks for player 0
    local ok, err = pcall(RegisterHook, HOOK, function(ctx)
      if M.state or not guest_here() then return end
      local h = ctx:get()
      if far(h) then return end
      _G.AWAY_BLOCK[h:GetAddress()] = os.time() + 8
      log("away: shuttle leaving the ship -> the game's trip skipped")
      GT_delay(1500, function() M.down(log); return true end)
    end)
    log("away: hook on the shuttle launch -> " .. (ok and "ok" or tostring(err)))
    -- way back: the landed shuttle's terminal calls HarvesterLaunchActivatedOnPlanet on the first BP_Harvester
    -- found (in the ship map that can be the ship's own); 14 s later that shuttle asks for player 0, then calls
    -- StopExpedition 2 s after. Every shuttle gets no player 0 for 25 s and the players are brought back by hand.
    ok, err = pcall(RegisterHook, PLANET_LAUNCH, function()
      if M.state ~= "down" then return end
      block_all(25)
      log("away: landed shuttle launched -> the game's way back skipped")
      GT_delay(13000, function() M.up(log); return true end)
    end)
    log("away: hook on the planet launch -> " .. (ok and "ok" or tostring(err)))
    -- the planet's actors ask GetCurrentGameMode at BeginPlay and take the ship branch in the ship map (the
    -- landed shuttle's terminal registered as a ship terminal with no module: no power, no screen). While a trip is
    -- on, anything far away, and the shuttle terminal widget (it sets up its screen and launch button only off the
    -- ship), hears "not on the ship"
    ok, err = pcall(RegisterHook, GAME_MODE, game_mode_hook)
    log("away: hook on GetCurrentGameMode -> " .. (ok and "ok" or tostring(err)))
    return true
  end)
end

return M
