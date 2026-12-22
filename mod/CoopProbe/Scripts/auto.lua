-- v17: automatic co-op join flow (prototype)
--  host  : 6 s after F9, export the ship levels (same-PC file hand-off)
--  guest : once connected, import the ship levels, then remove the loading screen
--  both  : if the HUD's FadeOutBorder stays fully black for 6 s, hide it (single-player fade left on by the join)
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

local function local_pc()
  for _, x in ipairs(FindAllOf("PlayerController") or {}) do
    if x:IsValid() and safe(function() return x:IsLocalController() end, false) then return x end
  end
end

local function connected_client()
  local pc = local_pc(); if not pc then return false end
  local nd = safe(function() return pc:GetWorld().NetDriver end)
  if not (nd and safe(function() return nd:IsValid() end, false)) then return false end
  local sc = safe(function() return nd.ServerConnection end)
  return sc and safe(function() return sc:IsValid() end, false) and safe(function() return pc.Pawn:IsValid() end, false)
end

-- health of every player character, logged when it changes (to see who really takes damage)
local last_health = {}
local function health_watch(log)
  for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if ch:IsValid() then
      local n = safe(function() return ch:GetFName():ToString() end, "?")
      local h = safe(function() return ch.Health end)
      if type(h) == "number" and last_health[n] ~= h then
        local mine = safe(function() return ch:IsLocallyControlled() end, false)
        log(string.format("health %s%s = %.1f (was %s)", n, mine and " (mine)" or "", h, tostring(last_health[n])))
        last_health[n] = h
      end
    end
  end
end

local black_ticks = 0
-- Several PlayerHudWidget copies can exist (old ones from earlier map loads), so look at all of them:
-- if ANY FadeOutBorder stays fully black for 3 checks in a row, hide every black one.
local function fade_watch(log)
  local black = {}
  for _, b in ipairs(FindAllOf("Border") or {}) do
    if b:IsValid() and safe(function() return b:GetFName():ToString() end, "") == "FadeOutBorder" then
      local vis = safe(function() return b:GetVisibility() end, 1)
      local a = safe(function() return b.BrushColor.A end, 0)
      local op = safe(function() return b:GetRenderOpacity() end, 0)
      if (vis == 0 or vis == 3 or vis == 4) and type(a) == "number" and a > 0.99 and type(op) == "number" and op > 0.99 then
        table.insert(black, b)
      end
    end
  end
  local total = 0
  for _, b in ipairs(FindAllOf("Border") or {}) do
    if b:IsValid() and safe(function() return b:GetFName():ToString() end, "") == "FadeOutBorder" then total = total + 1 end
  end
  local sig = total .. "/" .. #black
  if sig ~= M.last_sig then log("auto: FadeOutBorder copies=" .. total .. " fully black=" .. #black); M.last_sig = sig end
  if #black == 0 then black_ticks = 0; return end
  black_ticks = black_ticks + 1
  if black_ticks >= 3 then
    for _, b in ipairs(black) do safe(function() b:SetVisibility(2) end) end
    log("auto: " .. #black .. " FadeOutBorder fully black for 6 s -> hidden")
    black_ticks = 0
  end
end

function M.start_host(log, levels)
  local t = 0
  GT_loop(2000, function()
    t = t + 2
    ExecuteInGameThread(function()
      if t == 6 then levels.export(log) end
      fade_watch(log)
      health_watch(log)
      local sy = package.loaded["sync"]
      if sy and M.gave then sy.host_tick(log) end
      local init = package.loaded["initfix"]
      if init and t > 6 then init.apply(log, "host") end
      local acts = package.loaded["actions"]
      if acts and t > 6 and not acts.installed then acts.install(log) end
      local imp = package.loaded["impersonate"]
      if imp and t > 6 and not imp.installed then imp.install(log) end
      -- once a guest pawn exists and has been initialized, give it weapons and detach it from the host HUD
      local w = package.loaded["weapons"]
      if w and not M.gave and t > 8 then
        for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
          local c = ch:IsValid() and safe(function() return ch:GetController() end)
          if c and safe(function() return c:IsValid() and not c:IsLocalController() end, false)
             and safe(function() return ch.Role end, 0) == 3 and safe(function() return ch.IsPlayerInitialized end, false) then
            M.gave = true
            log("auto: guest pawn ready, giving weapons")
            w.give(log)
            break
          end
        end
      end
    end)
    return false
  end)
  log("auto: host flow started (export levels at +6 s, fade watch every 2 s)")
end

function M.start_client(log, levels, reveal)
  local phase, wait = "connect", 0
  GT_loop(2000, function()
    ExecuteInGameThread(function()
      if phase == "connect" then
        if connected_client() then phase = "settle"; wait = 0; log("auto: connected, possessing a pawn") end
      elseif phase == "settle" then
        wait = wait + 2
        -- v54: wait up to 20 s for the host's ship layout over the network, then fall back to the file
        if wait >= 4 and not levels.received_all() and wait < 20 then
          if wait == 4 then log("auto: waiting for the host's ship layout") end
        elseif wait >= 4 then
          levels.import(log); wait = 0
          if levels.failed then phase = "stopped"; log("auto: guest flow stopped (ship levels would not match the host)")
          else phase = "reveal" end
        end
      elseif phase == "reveal" then
        wait = wait + 2
        -- v100: the import runs one piece per 100 ms; reveal only once it is over
        if wait >= 6 and levels.imported_at then
          log("trace: reveal"); reveal.run(log)
          local init = package.loaded["initfix"]
          log("trace: initfix"); if init then init.apply(log, "client") end
          local acts = package.loaded["actions"]
          log("trace: actions"); if acts and not acts.installed then acts.install(log) end
          log("trace: actions done")
          phase = "done"; log("auto: guest flow done")
          local gs = package.loaded["guests"]; if gs then pcall(gs.hello, log) end
        end
      end
      fade_watch(log)
      if phase == "done" then
        M.trace = (M.trace or 0) + 1
        local tr = M.trace <= 5
        if tr then log("trace: guest tick " .. M.trace .. " health_watch") end
        health_watch(log)
        local fd = package.loaded["firediag"]
        if tr then log("trace: guest tick " .. M.trace .. " firediag") end
        if fd and not fd.installed then pcall(fd.install, log) end
        if tr then log("trace: guest tick " .. M.trace .. " end") end
      end
    end)
    return false
  end)
  log("auto: guest flow started")
end
return M
