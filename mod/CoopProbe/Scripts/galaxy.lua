-- galaxy.lua (v78): the host's galaxy copied to the guest.
-- Each window builds its own galaxy (BP_Galaxy in its LoadGame map, random seed) and the ship's position in
-- it (GameState.GalaxyShipPosition) is not replicated, so the guest's tractor beam terminal, sector map and
-- galaxy map showed another place. Regenerating from the host's seed hangs the game; the host instead sends
-- its suns and planets ("gxy|i|n|sun line", only lines that changed) and its ship position ("gxp|x|y"), and
-- the guest rewrites its own Galaxy.SunSystems. Write nested arrays one element at a time: a Lua table with
-- nested arrays written in one go corrupts memory (crash in UE4SS).
-- shortcut: hazards, rogues, merchants, transmissions and the explored field are not copied; add them for
-- the galaxy map once the sun systems are confirmed in play.
local M = {}

local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function galaxy() local gi = FindFirstOf("Genesis_GameInstance_C"); return valid(gi) and safe(function() return gi.Galaxy end) end
local function b(v) return v and "1" or "0" end
local function clean(s) return ((s or ""):gsub("[|/;,:\r\n]", "_")) end

------------------------------------------------------------------ host
local function list(arr, f)
  local t = {}
  pcall(function() arr:ForEach(function(_, e) t[#t + 1] = f(e:get()) end) end)
  return table.concat(t, " ")
end

-- one sun: "x,y,danger,skybox,candidate,wormhole" then "/planet" per planet:
-- "scanned,pos,danger,icon,atmo,crew,trans,seed,map,zone,sunmap,debris,name;elements;items;aliens;encountered"
local function sun_line(s)
  local parts = { table.concat({ s.PosX, s.PosY, s.DangerLevel, s.SkyboxId, s.GenesisCandidate, b(s.HasWormhole) }, ",") }
  s.Planets:ForEach(function(_, pe)
    local p = pe:get()
    local head = table.concat({ b(p.IsScanned), p.Position, p.DangerLevel, p.IconId, p.Atmosphere, p.GenesisCrewNeeded,
      p.TransmissionId, p.PlanetSeed, p.PlanetMapId, p.ZoneId, p.SunMapId, b(p.IsDebris), clean(p.PlanetName:ToString()) }, ",")
    local el = list(p.ElementsToHarvest, function(e) return table.concat({ e.ElementType, e.ElementID, e.Amount, b(e.IsHidden) }, ":") end)
    local it = list(p.ItemsToHarvest, function(i) local q = i.Position
      return table.concat({ i.Category, i.ItemId, i.Tier, i.Amount, string.format("%.1f:%.1f:%.1f", q.X, q.Y, q.Z) }, ":") end)
    local al = list(p.AlienIDs, function(v) return v end)
    local en = list(p.AliensEncountered, function(v) return v end)
    parts[#parts + 1] = table.concat({ head, el, it, al, en }, ";")
  end)
  return table.concat(parts, "/")
end

local sent = {} -- controller name -> { n = count, [i] = line, pos = "x|y" }
local function host_tick(log)
  local ch = package.loaded["channel"]
  local g = galaxy()
  local gs = FindFirstOf("Genesis_GameState_C")
  if not (ch and valid(g) and valid(gs)) then return end
  local lines
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      if not lines then
        lines = {}
        local ok, err = pcall(function() g.SunSystems:ForEach(function(_, e) lines[#lines + 1] = sun_line(e:get()) end) end)
        if not ok then log("galaxy: read error " .. tostring(err)); return end
      end
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      local st = sent[k] or {}
      sent[k] = st
      local n, bytes = 0, 0
      for i, l in ipairs(lines) do
        if st[i] ~= l or st.n ~= #lines then
          if not ch.to_guest_quiet(pc, "gxy|" .. i .. "|" .. #lines .. "|" .. l) then return end
          st[i] = l; n = n + 1; bytes = bytes + #l
        end
      end
      st.n = #lines
      local pos = safe(function() return gs.GalaxyShipPosition.X .. "|" .. gs.GalaxyShipPosition.Y end)
      if pos and st.pos ~= pos and ch.to_guest_quiet(pc, "gxp|" .. pos) then st.pos = pos; log("galaxy: -> " .. k .. " ship at " .. pos) end
      if n > 0 then log("galaxy: -> " .. k .. " " .. n .. "/" .. #lines .. " suns (" .. bytes .. " bytes)") end
    end
  end
end

------------------------------------------------------------------ guest
local got, total, dirty, ship = {}, 0, {}, nil

function M.on_msg(log, body)
  local i, n, l = body:match("^gxy|(%d+)|(%d+)|(.*)$")
  if i then got[tonumber(i)] = l; total = tonumber(n); dirty[tonumber(i)] = true; return end
  local x, y = body:match("^gxp|(%-?%d+)|(%-?%d+)$")
  if x then ship = { tonumber(x), tonumber(y) } end
end

local function nums(s, sep)
  local t = {}
  for v in (s or ""):gmatch("[^" .. sep .. "]+") do t[#t + 1] = v end
  return t
end

-- write sun i (1-based) of the guest's SunSystems from a host line, one element at a time
local function write_sun(suns, i, line)
  local chunks = nums(line, "/")
  local h = nums(chunks[1], ",")
  if i > suns:GetArrayNum() then
    suns[i] = { PosX = tonumber(h[1]), PosY = tonumber(h[2]) }
  end
  local s = suns[i]
  s.PosX, s.PosY, s.DangerLevel, s.SkyboxId = tonumber(h[1]), tonumber(h[2]), tonumber(h[3]), tonumber(h[4])
  s.GenesisCandidate, s.HasWormhole = tonumber(h[5]), h[6] == "1"
  s.Planets:Empty()
  for j = 2, #chunks do
    local sec = {}
    for part in (chunks[j] .. ";"):gmatch("([^;]*);") do sec[#sec + 1] = part end
    local f = nums(sec[1], ",")
    s.Planets[j - 1] = { IsScanned = f[1] == "1", Position = tonumber(f[2]), DangerLevel = tonumber(f[3]), IconId = tonumber(f[4]),
      Atmosphere = tonumber(f[5]), GenesisCrewNeeded = tonumber(f[6]), TransmissionId = tonumber(f[7]), PlanetSeed = tonumber(f[8]),
      PlanetMapId = tonumber(f[9]), ZoneId = tonumber(f[10]), SunMapId = tonumber(f[11]), IsDebris = f[12] == "1" }
    local p = s.Planets[j - 1]
    -- an empty name written from Lua reads back as "0": leave the new planet's empty default
    if f[13] and f[13] ~= "" then p.PlanetName = f[13] end
    for k, e in ipairs(nums(sec[2], " ")) do
      local v = nums(e, ":")
      p.ElementsToHarvest[k] = { ElementType = tonumber(v[1]), ElementID = tonumber(v[2]), Amount = tonumber(v[3]), IsHidden = v[4] == "1" }
    end
    for k, e in ipairs(nums(sec[3], " ")) do
      local v = nums(e, ":")
      p.ItemsToHarvest[k] = { Category = tonumber(v[1]), ItemId = tonumber(v[2]), Tier = tonumber(v[3]), Amount = tonumber(v[4]),
        Position = { X = tonumber(v[5]), Y = tonumber(v[6]), Z = tonumber(v[7]) } }
    end
    for k, v in ipairs(nums(sec[4], " ")) do p.AlienIDs[k] = tonumber(v) end
    for k, v in ipairs(nums(sec[5], " ")) do p.AliensEncountered[k] = tonumber(v) end
  end
end

local rebuilt = false
local function guest_tick(log)
  if ship then
    local gs = FindFirstOf("Genesis_GameState_C")
    if valid(gs) and pcall(function() gs.GalaxyShipPosition.X = ship[1]; gs.GalaxyShipPosition.Y = ship[2] end) then
      log("galaxy: ship at " .. ship[1] .. "," .. ship[2] .. " as on the host"); ship = nil
    end
  end
  if total == 0 or next(dirty) == nil then return end
  for i = 1, total do if not got[i] then return end end -- wait for the whole galaxy
  local g = galaxy()
  if not valid(g) then return end
  local suns = g.SunSystems
  if not rebuilt then
    -- the guest's own galaxy may have more suns: start from an empty list once
    suns:Empty(); rebuilt = true
    for i = 1, total do dirty[i] = true end
  end
  local n, bad = 0, 0
  for i = 1, total do
    if dirty[i] then
      local ok, err = pcall(write_sun, suns, i, got[i])
      if ok then n = n + 1 else bad = bad + 1; if bad == 1 then log("galaxy: sun " .. i .. " error " .. tostring(err)) end end
      dirty[i] = nil
    end
  end
  log("galaxy: wrote " .. n .. " suns from the host (" .. suns:GetArrayNum() .. " in the guest's galaxy, " .. bad .. " errors)")
end

function M.install(log)
  local t = 0
  GT_loop(1000, function()
    t = t + 1
    if _G.COOP_ROLE == "host" then
      if t % 5 == 0 then local ok, err = pcall(host_tick, log); if not ok then log("galaxy: host error " .. tostring(err)) end end
    elseif _G.COOP_ROLE == "client" then
      local ok, err = pcall(guest_tick, log); if not ok then log("galaxy: guest error " .. tostring(err)) end
    end
    return false
  end)
  log("galaxy: installed")
end

return M
