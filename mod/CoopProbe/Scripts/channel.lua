-- v20: guest <-> host message channel over existing engine RPCs (no new RPCs needed)
--   guest -> host : PlayerController.ServerChangeName("COOP|<msg>")  (reliable server RPC with a string)
--   host -> guest : PlayerController.ClientMessage("COOP|<msg>")      (reliable client RPC with a string)
-- F6 on the guest sends a ping; the host answers pong.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function sget(p) return safe(function() local x = p:get(); if type(x) == "userdata" and x.ToString then return x:ToString() end; return tostring(x) end, "?") end
M.handlers = {}

local function local_pc()
  for _, x in ipairs(FindAllOf("PlayerController") or {}) do
    if x:IsValid() and safe(function() return x:IsLocalController() end, false) then return x end
  end
end

function M.to_host(log, msg, quiet)
  local pc = local_pc(); if not pc then log("channel: no local PC"); return end
  local ok, err = pcall(function() pc:ServerChangeName("COOP|" .. msg) end)
  if quiet and ok then return end
  log("channel -> host '" .. msg .. "' " .. (ok and "sent" or tostring(err)))
end

function M.to_guest(log, guest_pc, msg)
  local ok, err = pcall(function() guest_pc:ClientMessage("COOP|" .. msg, FName("None"), 0.0) end)
  log("channel -> guest '" .. msg .. "' " .. (ok and "sent" or tostring(err)))
end

function M.to_guest_quiet(guest_pc, msg)
  return pcall(function() guest_pc:ClientMessage("COOP|" .. msg, FName("None"), 0.0) end)
end

function M.install(log)
  local ok1, e1 = pcall(function()
    RegisterHook("/Script/Engine.PlayerController:ServerChangeName", function(self, s)
      local msg = sget(s)
      if msg:sub(1, 5) ~= "COOP|" then return end
      local body = msg:sub(6)
      local sender = safe(function() return self:get() end)
      -- placement checks come several times a second (build.lua): not logged
      if body:sub(1, 4) ~= "chk|" then log("channel <- guest '" .. body .. "' from " .. safe(function() return sender:GetFName():ToString() end, "?")) end
      local cmd = body:match("^(%w+)")
      if cmd == "act" then
        local name = body:match("^act|(.+)$")
        local a = package.loaded["actions"]
        if name and a then ExecuteInGameThread(function() a.run_for_guest(log, sender, name) end) end
        return
      end
      if cmd == "fire" then
        local a = package.loaded["actions"]
        local down = body == "fire|1"
        if a then ExecuteInGameThread(function() a.fire_for_guest(log, sender, down) end) end
        return
      end
      if cmd == "ping" then M.to_guest(log, sender, "pong " .. body:sub(6)) end
      local h = M.handlers[cmd]
      if h then pcall(h, log, sender, body) end
    end)
  end)
  log("channel hook ServerChangeName -> " .. (ok1 and "ok" or tostring(e1)))
  local ok2, e2 = pcall(function()
    RegisterHook("/Script/Engine.PlayerController:ClientMessage", function(self, s)
      local msg = sget(s)
      if msg:sub(1, 5) == "COOP|" then
        local body = msg:sub(6)
        if body:sub(1, 4) == "lvl|" or body:sub(1, 5) == "lvl+|" or body:sub(1, 5) == "lvl-|" then
          local lv = package.loaded["levels"]
          if lv then lv.on_line(log, body) end
          return
        end
        if body:sub(1, 4) == "chk|" then
          local bu = package.loaded["build"]
          if bu then bu.on_chk(log, body) end
          return
        end
        if body:sub(1, 4) == "gxa|" or body:sub(1, 4) == "gxp|" then
          local gx = package.loaded["galaxy"]
          if gx then gx.on_msg(log, body) end
          return
        end
        if body:sub(1, 4) == "crw|" then
          local bd = package.loaded["body"]
          if bd then bd.on_crw(log, body) end
          return
        end
        if body:sub(1, 4) == "shl|" then
          local inf = package.loaded["infest"]
          if inf then ExecuteInGameThread(function() inf.on_shl(log, body) end) end
          return
        end
        if body:sub(1, 4) == "smp|" or body:sub(1, 5) == "smp-|" then
          local sm = package.loaded["samples"]
          if sm then ExecuteInGameThread(function() sm.on_msg(log, body) end) end
          return
        end
        if body:sub(1, 5) == "expl|" then
          local ex = package.loaded["expl"]
          if ex then ExecuteInGameThread(function() ex.on_msg(log, body) end) end
          return
        end
        if body:sub(1, 4) == "res+" or body:sub(1, 4) == "res-" or body:sub(1, 5) == "site+" or body:sub(1, 5) == "pkp-|" then
          local fi = package.loaded["fill"]
          if fi then ExecuteInGameThread(function() fi.on_msg(log, body) end) end
          return
        end
        if body:sub(1, 4) == "pil|" then
          local pl = package.loaded["pilot"] or require("pilot")
          ExecuteInGameThread(function() pl.on_msg(log, body) end)
          return
        end
        if body:sub(1, 5) == "away|" then
          local aw = package.loaded["away"]
          if aw then ExecuteInGameThread(function() aw.on_msg(log, body) end) end
          return
        end
        if body:sub(1, 5) == "adie|" then
          local al = package.loaded["aliens"]
          if al then ExecuteInGameThread(function() al.on_adie(log, body) end) end
          return
        end
        if body:sub(1, 4) == "rtk|" then
          local tk = package.loaded["tanks"]
          if tk then tk.on_msg(log, body) end
          return
        end
        if body:sub(1, 5) == "cjob|" then
          local cj = package.loaded["crewjob"]
          if cj then cj.on_msg(log, body) end
          return
        end
        if body:sub(1, 5) == "dlcw|" then
          local gs = package.loaded["guests"]
          if gs then gs.on_msg(log, body) end
          return
        end
        if body:sub(1, 5) == "stat|" then
          local st = package.loaded["shipstats"]
          if st then st.on_stat(log, body) end
          return
        end
        log("channel <- host '" .. body .. "'")
        local sy = package.loaded["sync"]
        if sy then
          local handled = false
          ExecuteInGameThread(function() handled = sy.on_host_message(log, body) end)
        end
        local lk = package.loaded["locker"]
        if lk and body:sub(1, 6) == "stock|" then ExecuteInGameThread(function() lk.on_stock(log, body) end); return end
        if lk and body:sub(1, 5) == "rack|" then ExecuteInGameThread(function() lk.on_rack(log, body) end); return end
        local pt = package.loaded["paint"]
        if pt and body:sub(1, 4) == "col|" then pt.on_col(log, body); return end
        if pt and body:sub(1, 4) == "vis|" then pt.on_vis(log, body); return end
        if pt and body:sub(1, 4) == "dtx|" then pt.on_dtx(log, body); return end
        if pt and body:sub(1, 4) == "poi|" then pt.on_poi(log, body); return end
        if pt and body:sub(1, 4) == "tbs|" then pt.on_tbs(log, body); return end
        if pt and (body:sub(1, 4) == "plt|" or body:sub(1, 5) == "plt-|") then pt.on_plt(log, body); return end
        local list = body:match("^weap|(.*)$")
        local w = package.loaded["weapons"]
        if list and w then ExecuteInGameThread(function() w.give_local(log, list) end) end
      end
    end)
  end)
  log("channel hook ClientMessage -> " .. (ok2 and "ok" or tostring(e2)))
end
return M
