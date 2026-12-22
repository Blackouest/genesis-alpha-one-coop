-- CoopProbe: read-only checks for co-op feasibility (Genesis Alpha One, UE 4.23)
local ROLE = nil  -- "host" or "client", fixed on first F9/F8 in this instance
-- UE4SS 3.0.1 keeps mods in <Win64>/Mods, newer builds in <Win64>/ue4ss/Mods
local function exists(f) local h = io.open(f, "r"); if h then h:close(); return true end; return false end
COOP_BASE = exists("ue4ss/Mods/CoopProbe/Scripts/main.lua") and "ue4ss/Mods/CoopProbe/" or "Mods/CoopProbe/"
local LOGFILE = COOP_BASE .. "probe_" .. os.date("%H%M%S") .. ".log"  -- one file per game instance
local function log(s)
  local line = "[CoopProbe] " .. tostring(s)
  print(line .. "\n")
  local f = io.open(LOGFILE, "a"); if f then f:write(os.date("%H:%M:%S "), line, "\n"); f:close() end
end

local function probe()
  local classes = {
    "/Script/OnlineSubsystemUtils.IpNetDriver",
    "/Script/OnlineSubsystemUtils.IpConnection",
    "/Script/Engine.NetDriver",
    "/Script/Engine.DemoNetDriver",
    "/Script/OnlineSubsystemUtils.OnlineBeaconHost",
    "/Script/OnlineSubsystemSteam.SteamNetDriver",
    "/Script/OnlineSubsystemSteam.SteamNetConnection",
  }
  for _, path in ipairs(classes) do
    local c = StaticFindObject(path)
    log(path .. " -> " .. ((c and c:IsValid()) and "FOUND" or "missing"))
  end
  local engine = FindFirstOf("GameEngine")
  if engine and engine:IsValid() then
    local ok, defs = pcall(function() return engine.NetDriverDefinitions end)
    if ok and defs then
      log("NetDriverDefinitions count: " .. defs:GetArrayNum())
      defs:ForEach(function(i, e)
        local d = e:get()
        log(string.format("  def %d: %s -> %s", i, d.DefName:ToString(), d.DriverClassName:ToString()))
      end)
    else
      log("NetDriverDefinitions not readable")
    end
  end
  local pc = FindFirstOf("PlayerController")
  if pc and pc:IsValid() then
    local world = pc:GetWorld()
    log("Role lock: " .. tostring(ROLE)); log("World: " .. world:GetFullName())
    local ok, nd = pcall(function() return world.NetDriver end)
    log("World.NetDriver: " .. ((ok and nd and nd:IsValid()) and nd:GetFullName() or "none"))
    if ok and nd and nd:IsValid() then
      local sc = nd.ServerConnection
      log("  role: " .. ((sc and sc:IsValid()) and "CLIENT (connected to a server)" or "SERVER/listen"))
      local okc, n = pcall(function() return nd.ClientConnections:GetArrayNum() end)
      log("  client connections: " .. (okc and tostring(n) or "?"))
    end
    local pcs = FindAllOf("PlayerController") or {}
    log("PlayerControllers in world: " .. #pcs)
    local pawns = FindAllOf("Eden_PlayerCharacter_C") or {}
    log("Player characters in world: " .. #pawns)
    local gm = FindFirstOf("GameModeBase")
    log("GameMode: " .. ((gm and gm:IsValid()) and gm:GetFullName() or "none"))
    local pawn = pc.Pawn
    log("Pawn: " .. ((pawn and pawn:IsValid()) and pawn:GetFullName() or "none"))
  else
    log("No PlayerController yet (press F7 again in-game)")
  end
end

RegisterKeyBind(Key.F7, function() ExecuteInGameThread(probe) end)
local function console(cmd)
  local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
  local pc = FindFirstOf("PlayerController")
  if not (ksl and ksl:IsValid() and pc and pc:IsValid()) then log("console: missing KSL or PC"); return end
  log("exec: " .. cmd)
  ksl:ExecuteConsoleCommand(pc, cmd, pc)
end

-- In-memory only: point GameNetDriver at IpNetDriver (SteamNetDriver is not shipped in the Epic build)
local function use_ip_driver()
  local engine = FindFirstOf("GameEngine")
  if not (engine and engine:IsValid()) then log("no GameEngine"); return end
  local defs = engine.NetDriverDefinitions
  defs:ForEach(function(i, e)
    local d = e:get()
    if d.DefName:ToString() == "GameNetDriver" then
      d.DriverClassName = FName("/Script/OnlineSubsystemUtils.IpNetDriver")
      d.DriverClassNameFallback = FName("/Script/OnlineSubsystemUtils.IpNetDriver")
      log("GameNetDriver now -> " .. d.DriverClassName:ToString())
    end
  end)
end

-- F9: switch to IpNetDriver, then reopen the current map as a listen server
local function become_host()
  if ROLE == "client" then log("F9 ignored: this window is the client"); return end
  ROLE = "host"
  _G.COOP_ROLE = "host"
  if not AUTO_STARTED and package.loaded["auto"] then AUTO_STARTED = true; package.loaded["auto"].start_host(log, package.loaded["levels"]) end
  if package.loaded["hooks"] then package.loaded["hooks"].armed = true end
  ExecuteInGameThread(function()
    local pc = FindFirstOf("PlayerController")
    if not (pc and pc:IsValid()) then log("no PC"); return end
    local path = pc:GetWorld():GetFullName():match("(/Game/[^%.%s]+)")
    use_ip_driver()
    log("Reopening as listen server: " .. tostring(path))
    if path then console("open " .. path .. "?listen") end
  end)
end
RegisterKeyBind(Key.F9, become_host)
-- F8: join a host. Address in Mods/CoopProbe/host.txt (default 127.0.0.1)
local function become_client()
  if ROLE == "host" then log("F8 ignored: this window is the host"); return end
  ROLE = "client"
  _G.COOP_ROLE = "client"
  if not AUTO_STARTED and package.loaded["auto"] then AUTO_STARTED = true; package.loaded["auto"].start_client(log, package.loaded["levels"], package.loaded["reveal"]) end
  if package.loaded["hooks"] then package.loaded["hooks"].armed = true end
  ExecuteInGameThread(function()
    local addr = "127.0.0.1"
    local f = io.open(COOP_BASE .. "host.txt", "r")
    if f then local l = f:read("*l"); f:close(); if l and #l > 0 then addr = l:gsub("%s+", "") end end
    use_ip_driver()
    console("open " .. addr)
  end)
end
RegisterKeyBind(Key.F8, become_client)
local deep = require("deep")
RegisterKeyBind(Key.F7, function() ExecuteInGameThread(function() deep.dump(log) end) end)
-- (old F6 camera recover removed in v20)
local levels = require("levels")
RegisterKeyBind(Key.F5, function()
  if ROLE ~= "host" then return end
  ExecuteInGameThread(function() levels.export(log) end)
end)
RegisterKeyBind(Key.F4, function()
  if ROLE ~= "client" then return end
  ExecuteInGameThread(function() levels.import(log) end)
end)
-- v53: all timers on the game thread. LoopAsync / ExecuteWithDelay run their callbacks on UE4SS's async
-- thread while hooks and ExecuteInGameThread callbacks run on the game thread, both in this one Lua state;
-- the host and guest crashes in the Lua VM fit that race. ExecuteInGameThreadWithDelay /
-- LoopInGameThreadWithDelay (EngineTick) keep every callback on the game thread.
function GT_delay(ms, fn)
  if ExecuteInGameThreadWithDelay then return ExecuteInGameThreadWithDelay(ms, fn) end
  return ExecuteWithDelay(ms, fn)
end
function GT_loop(ms, fn)  -- fn returns true to stop
  if LoopInGameThreadWithDelay then
    local h, done = nil, false
    h = LoopInGameThreadWithDelay(ms, function()
      if done then return true end
      local ok, stop = pcall(fn)
      if not ok or stop then
        done = true
        if h and CancelDelayedAction then pcall(CancelDelayedAction, h) end
        return true
      end
      return false
    end)
    return h
  end
  return LoopAsync(ms, fn)
end
local hooks = require("hooks")
-- v51: diagnostic hooks (RPC logs, BeginPlay/new widget/console watchers) run Lua on every spawn and
-- RPC; they are only for investigation now. Create debughooks.txt in the mod folder to turn them on.
local dbg = io.open(COOP_BASE .. "debughooks.txt", "r")
if dbg then dbg:close(); hooks.install(log); hooks.install_watchers(log)
else log("diagnostic hooks off (create debughooks.txt to enable)") end
local reveal = require("reveal")
RegisterKeyBind(Key.F3, function()
  if ROLE ~= "client" then return end
  ExecuteInGameThread(function() reveal.run(log) end)
end)
local render = require("render")
local initfix = require("initfix")
RegisterKeyBind(Key.F2, function() ExecuteInGameThread(function() initfix.press(log) end) end)
local dupes = require("dupes")
local shot = require("shot")
local overlay = require("overlay")
RegisterKeyBind(Key.F1, function()
  ExecuteInGameThread(function() overlay.press(log) end)
end)
local auto = require("auto")
local channel = require("channel")
channel.install(log)
local actions = require("actions")
actions.install_slot(log)
require("map")
require("locker").install(log)
require("guests").install(log)
require("saves").install(log)
require("prod").install(log)
require("crewjob").install(log)
require("tanks").install(log)
require("paint").install(log)
require("build").install(log)
require("shipstats").install(log)
require("galaxy").install(log)
require("clones").install(log)
require("body").install(log)
require("aliens").install(log)
require("infest").install(log)
require("travel").install(log)
require("p0").install(log)
require("samples").install(log)
require("expl").install(log)
require("away").install(log)
require("fill")
RegisterKeyBind(Key.F6, function()
  ExecuteInGameThread(function()
    actions.install(log)
    if ROLE == "client" then channel.to_host(log, "ping " .. os.date("%H:%M:%S")) end
  end)
end)
local weapons = require("weapons")
local impersonate = require("impersonate")
local sync = require("sync")
local firediag = require("firediag")
log("loaded v120: rescue tanks' contents copied from the host to the guest (tanks.lua, rtk|)")
log("loaded v119: guest empties its own rescue tank on release, no ghost clone (prod.lua)")
log("loaded v118: crew pilot wrongly marked full on the planet put back to harvesting (pilot.lua)")
log("loaded v117: rescued clone released at the guest's ship assault terminal done by the host (prod.lua, not checked in game)")
log("loaded v116: crew jobs copied to the guest (crewjob.lua, cjob|); items dumped at the guest's storage and deposit terminals done by the host (prod.lua)")
log("loaded v115: guest orders at the workshop, refinery preference and security gates relayed too (prod.lua)")
log("loaded v114: orders from the guest's production terminals (clone lab, research, greenhouse) made by the host (prod.lua, prod|)")
log("loaded v113: hyperdrive charge copied to the guest (stat| hc), back entry in the game list, gap in the pause menu, DLC compared at the join (dlc|, dlcw|)")
log("loaded v112: host picks which kept game to host (saves.lua, copies CoopSave_<n>.sav next to the run slot, list under HÉBERGER); pause menu: name box and SAUVEGARDER (CO-OP) (native GenesisGameState.SaveGame)")
log("loaded v111: hyperjump (HYPERVOYAGE) and abort from the guest's galaxy terminal done by the host's bridge (hj|)")
log("loaded v110: a guest keeps its clone (name, sex, tier, ability) and health between sessions (guests.lua, gid|, guests_save.txt on the host)")
log("loaded v109: the guest sees the crew pilot walk animated, drill and beam (pilot.lua, body.lua, pil|); pilot stuck at its spawn logged")
log("loaded v108: HUD line on harvest for both players; stowaway chance from difficulty setting 15 like the game (fill.lua)")
log("loaded v107: stowaway alien in the shuttle's cargo, the game's rule; spawned in the ship at unloading (fill.lua)")
log("loaded v106: the shuttle's crew goes down to the planet in away mode and harvests by itself (pilot.lua)")
log("loaded v105: planet sites tested; a scheme taken by the host is unlocked on the guest too (fill.lua)")
log("loaded v104: planet resources harvested into the ship shuttle's cargo, unloaded after the trip; planet sites")
log("loaded v103: the planet filled in away mode (fill.lua): harvestable resources from the planet's elements, alien waves, removed on the way back")
log("loaded v102: whoever stands in the shuttle at takeoff goes down, the guest too (away.lua: the guest moves itself on away|go / away|back)")
log("loaded v101: one player on the planet, the other aboard (away.lua): with a guest connected the shuttle's trip loads the planet far away in the ship map")
log("loaded v100: guest imports the host's ship under the host's exact level names (load_named): a host ship unlike the guest's save no longer drops the guest")
log("loaded v99: guest input and movement turned back on for a minute after the reveal (it stayed frozen in the air at the join)")
log("loaded v98: explosions seen and heard on the guest (expl.lua, expl|), damage still from the host only")
log("loaded v97: airlocks on the guest give the oxygen state to the player in the airlock, not to the guest (p0.lua)")
log("loaded v96: guest walking and module check started only once the host's ship is shown (the guest was flagged lost in space at the join)")
log("loaded v95: alien samples shown on the guest (samples.lua, smp|), guest right mouse (sample collector) sent as alt|1/alt|0")
log("loaded v94: guest loading screen hidden with the game's own DisplayLoadingScreen(false) (it waits for a planet start that never comes)")
log("loaded v93: guest loads new levels under the host's exact names (CreateInstance): planet ground and sky on the guest")
log("loaded v92: game Blueprints asking the host for player 0 get the right player (p0.lua: aliens, explosions, airlocks, pickups, weapons, lichens)")
log("loaded v91: game over with two players: the guest sees why before going back to the menu (over|)")
log("loaded v90: way back from an expedition: host level numbers kept ahead of the guest's, guest reads its real counter")
log("loaded v89: the guest follows the host's map changes (planet expeditions): the host sends ClientTravel to the guest's controller")
log("loaded v88: infestations sent to each guest (late join, saved nests), kept until the guest's ship is imported")
log("loaded v87: infestations: the host's infested shelters (egg nests, lichens, slime) started on the guest too (infest.lua, shl|)")
log("loaded v86: alien deaths sent to the guest (adie|), which plays the death visuals and hides the ghost (aliens.lua)")
log("loaded v85: aliens go for the nearest player, not always the host (aliens.lua)")
log("loaded v84: the host's locker weapons offered on the guest too (rack|)")
log("loaded v83: the crew look as on the host on the guest (body, suit, head, helmet; crw|)")
log("loaded v82: the other player has a third-person body (crew body and animation, body.lua)")
log("loaded v81: the player waiting for a clone sees a message (wait|)")
log("loaded v80: death rule for two players: with no crew left a dead player waits for a clone while the other lives (clones.lua)")
log("loaded v79: whole galaxy copied to the guest by its own property definitions: suns, hazards, merchants, rogues, transmissions, explored field (gxa|)")
log("loaded v78: the host's galaxy (suns, planets) and ship position copied to the guest (gxy|, gxp|)")
log("loaded v77: terminals and module actors linked on the guest; tractor beam from the guest's terminal (tb|)")
log("loaded v76: guest working at a workstation done again on the host (wsw|)")
log("loaded v75: workstation production state and greenhouse plants copied to the guest (poi|, plt|)")
log("loaded v74: workstations linked to their module on the guest (screens, state text) (poi|)")
log("loaded v73: door signs (room names) copied from the host (dtx|)")
log("loaded v72: guest PDA clicks (pointer press in menu mode); \"paint the module\" and colour swatches painted by the host (paintm|, paintp|)")
log("loaded v71: the guest's brush green or red from the host's placement check (chk|)")
log("loaded v70: the host's ship numbers (energy, storage, cabins) shown on the guest (stat|, shipstats.lua)")
log("loaded v69: demolition from the guest's map done by the host (del|)")
log("loaded v68: guest map may pick modules (resource check passed on the guest, paid on the host)")
log("loaded v67: building from the guest's map done by the host (build|, build.lua)")
log("loaded v66: modules built or removed during play sent to the guest (lvl+|, lvl-|)")
log("loaded v65: open passages between modules copied host to guest (vis|), guest doors initialised (paint.lua)")
log("loaded v64: guest PDA (slot 6) not mirrored on the host (its widget wrote hints into the host HUD)")
log("loaded v62: ship colours: host sends each module's material colours (col|), guest paints its meshes (paint.lua)")
log("loaded v61: guest PDA: stand-in game mode while the PDA is in hand (map.pda), for the ship, paint, name and stats pages")
log("loaded v60: guest equipment keys no longer forwarded, guest inventory slot sent as slot|n (actions.lua)")
log("loaded v59: guest trigger sent as fire|1 / fire|0 (real mouse button), host uses AttemptToUpdatePrimaryAction; guest auto-fire repeated locally at RateOfFire")
log("loaded v58: locker takes by the guest done again on the host, host stock copied to the guest (locker.lua)")
log("loaded v57: map (builder) on the guest run locally (ClientRestart); pause and terminal input stay local")
log("loaded v56: guest pawn runs the game's interaction timers (focus for lockers / screens)")
log("loaded v55b: menu buttons built like the game's entries (background, size)")
log("loaded v55: Host / Join buttons in the main menu (role picked per window, save loaded, then the F9/F8 flow)")
log("loaded v54: ship layout sent over the network (no shared file needed)")
log("loaded v53: every timer runs on the game thread (no async-thread Lua)")
log("loaded v52: host detects guest hits by polling (no damage/health hooks), no slow motion for the host")
log("loaded v51: guest input hooks also defer their work to the next frame")
log("loaded v50: host hook callbacks do their work on the next frame; one damage hook")
log("loaded v49: guest death started by the mod when the game skips it")
log("loaded v48: input hooks only on the guest pawn, movement/look skipped (fewer hooks)")
log("loaded v47: no FlickerHud hook; flicker cut in the damage hook while the guest is alive")
log("loaded v46: host flicker cut from a FlickerHud hook")
log("loaded v45: host flicker cut only on a guest hit while it runs")
log("loaded v44: host HUD flicker ended through its own Tick (v43 crashed)")
log("loaded v43: HUD flicker moved from the host to the guest; promotion watch guard 4 s")
log("loaded v42: host health bar keeps the host's value, guest-hit shakes stopped for 1.5 s")
log("loaded v41: one promotion watch per death, host HUD repainted after a guest promotion")
log("loaded v40: guest without fire hooks + step trace (crash hunt)")
log("loaded v39: guest level instance numbers aligned with the host; current-world controller")
log("loaded v38: guest placed on a free spot after its promotion")
log("loaded v37: promotion handled once per death (v36 looped and crashed the host); death gate reopened after the game revives the guest")
log("loaded v36: guest promotion finished on the guest pawn (not the host), panel closes on the guest")
log("loaded v35: original death rule (guest comes back as the promoted crew member), promotion panel on the guest")
log("loaded v34: guest hints moved to the guest, guest promotion panel hidden on the host")
log("loaded v33: host undoes the guest's hit/death/promotion feedback on its own screen")
log("loaded v32: guest death handled (no death screen on the host, revive next to the host)")
log("loaded v31: hit feedback via camera manager + manual red flash")
log("loaded v30: guest hit feedback (camera shake + red flash) when its health drops")
log("loaded v29: guest fire diagnostics + forced local shot; guest HUD shown")
log("loaded v28: host sends ammo pool and guest health to the guest")
log("loaded v27: guest creates its weapons locally too; health log")
log("loaded v26: guest weapons via the game's AddEquipmentToInventory; impersonation hooks off by default")
log("loaded v24 (UE4SS " .. COOP_BASE .. "): same probe on the newer UE4SS")
log("loaded v23e: spawn and init variants. weapons given automatically on the host. F2 x2 on the host gives the guest its own weapons and detaches it from the host HUD")
log("loaded v22: F2 = player + gear dump; F2 again on the host = InitWeaponsFromSave for the guest")
log("loaded v21: guest actions forwarded to the host (act|<InpActEvt>), action hooks auto-installed")
log("loaded v20: auto init, F6 = hook input actions + guest pings host")
log("loaded v19: F2 = player init dump, F2 again = initialize uninitialized player characters")
log("loaded v18: F2 = guest input/movement dump, F2 again = input fixes")
log("loaded v17b: automatic flow (fade watch fixed for several HUD copies). Host: F9 only. Guest: F8 only.")
log("loaded v16: F1 = list dark HUD overlays, F1 again = hide them")
log("loaded v15b: F1 = engine screenshots, host now, client +4 s")
log("loaded v14: F1 (host) destroys the next duplicate per-player helper actor")
log("loaded v13: safe watchers (BeginPlay, new widgets, console exec) armed on F9/F8; v12 native hooks removed (crash)")
log("loaded v9: F2 = render dump (MPC, camera, post-process)")
log("loaded v8: F3 (client) = force ship levels visible + hide loading screen")
log("loaded v7b: names logged, RPC hooks")
log("loaded v6: F5 (host) exports ship levels, F4 (client) loads them")
log("loaded v5 (deep dump on F7, F6 = recover camera)")
log("loaded v4 (role lock). F7 = probe, F8 = join, F9 = host. Keys reach every game window; first F9 makes a window host, first F8 makes it client.")
-- v55: Host / Join buttons in the main menu (after GT_loop is defined)
require("menu").install(log, become_host, become_client, function() return ROLE end)
-- v57: dev hot-run. A file hot_host.lua / hot_client.lua next to Scripts runs once in the window with that
-- role (as a function of log), then is renamed .done. Saves restarting both windows to ask one question.
GT_loop(1000, function()
  if not ROLE then return false end
  local f = COOP_BASE .. "hot_" .. ROLE .. ".lua"
  if exists(f) then
    os.remove(f .. ".done") -- rename fails on Windows when the target exists
    os.rename(f, f .. ".done")
    local chunk, err = loadfile(f .. ".done")
    if not chunk then log("hot: " .. tostring(err)) else
      local ok, e = pcall(chunk, log); log("hot: ran " .. f .. " -> " .. (ok and "ok" or tostring(e)))
    end
  end
  return false
end)
