-- v89: map changes with two players (planet expeditions and the way back).
-- The game sends the host to another map with a seamless travel (ship LoadGame -> Expeditions/ExpeditionMain -> ship)
-- without telling the clients: the guest's controller follows on the server but the guest stays on the old map.
-- Host: when its map changes, it calls ClientTravel(map, relative, seamless) on each guest's controller, as a server
-- travel would. That also counts the travel on the server side: without it the server ignores the guest's
-- ServerNotifyLoadedWorld and replicates nothing to it. A guest still without a character on an expedition map after
-- 20 s gets one with RestartPlayer.
-- Guest: no level loading while its own map is changing (a level loaded then crashed it; levels.lua reads busy_until).
local M = {}

local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o and safe(function() return o:IsValid() end, false) end

local function local_pc()
  for _, p in ipairs(FindAllOf("PlayerController") or {}) do
    if valid(p) and safe(function() return p:IsLocalController() end, false) then return p end
  end
end

local function world_path(pc)
  return safe(function() return pc:GetWorld():GetFullName():match("(/Game/[^%.%s]+)") end, nil)
end

local last, sent, nopawn, changed_at = nil, {}, {}, 0
local function tick(log)
  local pc = local_pc()
  if not pc then return end
  local w = world_path(pc)
  if not w then return end
  if w ~= last then
    if last then
      log("travel: " .. tostring(_G.COOP_ROLE) .. " moved from " .. last .. " to " .. w)
      M.busy_until = os.time() + 20
      local lv = package.loaded["levels"]
      -- v93: the guests' new world has none of the old levels: the host sends them every level of its new map
      -- (the planet sits at 0,0,0 like a ship module and was never sent while the old spot was remembered)
      if lv and _G.COOP_ROLE == "host" then
        for _, g in pairs(lv.known or {}) do g.keys = {} end
      end
    end
    last, sent, nopawn, changed_at = w, {}, {}, (last and os.time() or 0)
  end
  if _G.COOP_ROLE == "client" then
    -- the character the guest gets on the new map is not initialised by the game either (no movement): same fix
    -- as at the join, repeated for 40 s (it only touches a character not initialised yet)
    local dt = os.time() - changed_at
    if changed_at > 0 and dt >= 3 and dt <= 40 then
      local init = package.loaded["initfix"]
      if init then pcall(init.apply, log, "client") end
    end
    return
  end
  if _G.COOP_ROLE ~= "host" then return end
  for _, g in ipairs(FindAllOf("PlayerController") or {}) do
    if valid(g) and not safe(function() return g:IsLocalController() end, true) then
      local key = safe(function() return g:GetFName():ToString() end, "?")
      -- only guests that were there when the map changed (a guest joining later is already on the right map)
      if not sent[key] and os.time() - changed_at <= 10 then
        sent[key] = true
        local ok, err = pcall(function() g:ClientTravel(w, 2, true, { A = 0, B = 0, C = 0, D = 0 }) end)
        log("travel: guest " .. key .. " sent to " .. w .. " -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
      end
      if w:find("/Expeditions/", 1, true) and not valid(g.Pawn) then
        nopawn[key] = (nopawn[key] or 0) + 1
        if nopawn[key] == 20 then
          local gm = FindFirstOf("GameModeBase")
          local ok, err = pcall(function() gm:RestartPlayer(g) end)
          log("travel: guest " .. key .. " still without a character on " .. w .. ", RestartPlayer -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
        end
      else
        nopawn[key] = 0
      end
    end
  end
end

function M.install(log)
  GT_loop(1000, function()
    pcall(tick, log)
    return false
  end)
end

return M
