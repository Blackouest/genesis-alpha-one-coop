-- v110: what a guest keeps between sessions. The game saves one player only (the host, GetSaveDataBP: name, clone,
-- weapons, health...); the ship, crew, research and ammo pool are the host's and already in its save. A guest keeps
-- its clone identity (name, clone id, sex, tier, alien ability) and its health, kept by the host in guests_save.txt (mod
-- folder), keyed by an id the guest makes once (guest_id.txt in its own mod folder) and sends at the join (gid|id).
-- shortcut: records are not tied to one host save (a new game gives the guest its old clone name back); weapons are
-- not kept (the guest gets the host's at each join); key them by save if friends play several games.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function str(v) if type(v) == "userdata" then return safe(function() return v:ToString() end, "") end; return tostring(v) end

local SAVE = (COOP_BASE or "") .. "guests_save.txt"
local ID = (COOP_BASE or "") .. "guest_id.txt"
M.ids = {}     -- host: guest controller address -> { id, pc }

local function load()
  local t = {}
  local f = io.open(SAVE, "r")
  if not f then return t end
  for line in f:lines() do
    local id, name, clone, female, tier, ability, hp = line:match("^([%w]+)|([^|]*)|(%-?%d+)|([01])|(%-?%d+)|(%-?%d+)|([%d%.]+)$")
    if id then t[id] = { name = name, clone = tonumber(clone), female = female == "1", tier = tonumber(tier), ability = tonumber(ability), hp = tonumber(hp) } end
  end
  f:close()
  return t
end
M.load = load

local function pawn_of(pc) return valid(pc) and safe(function() return pc.Pawn end) or nil end

-- host: write every known guest's pawn into the file (other records kept)
function M.save(log)
  local t, n = load(), 0
  for _, g in pairs(M.ids) do
    local p = pawn_of(g.pc)
    if valid(p) and not safe(function() return p.IsDead end, true) then
      t[g.id] = { name = str(safe(function() return p.CurrentName end, "")), clone = safe(function() return p.PlayerCloneID end, 0), female = safe(function() return p.PlayerIsFemale end, false),
        tier = safe(function() return p.PlayerCloneTier end, 1), ability = safe(function() return p.AlienAbilityID end, -1),
        hp = safe(function() return p.Health end, 100) }
      n = n + 1
    end
  end
  if n == 0 then return end
  local out = {}
  for id, r in pairs(t) do
    out[#out + 1] = string.format("%s|%s|%d|%d|%d|%d|%.1f", id, ((r.name or ""):gsub("|", "")), r.clone or 0, r.female and 1 or 0, r.tier or 1, r.ability or -1, r.hp or 100)
  end
  local f = io.open(SAVE, "w"); if not f then return end
  f:write(table.concat(out, "\n")); f:close()
end

-- host: a guest told its id; give its pawn back what it had
local function on_gid(log, sender, body)
  local id = body:match("^gid|(%w+)$")
  if not id or not valid(sender) then return end
  M.ids[sender:GetAddress()] = { id = id, pc = sender }
  local r = load()[id]
  local p = pawn_of(sender)
  if not r then log("guests: new guest " .. id .. ", nothing kept yet"); return end
  if not valid(p) then log("guests: guest " .. id .. " has no pawn yet"); return end
  -- the game's own setter, as at a crew promotion; writing CurrentName (a Text) from Lua froze the host
  local ok = r.name == "" or pcall(function() p:SetPlayerInitValues(r.clone, r.tier, r.ability, r.female, FText(r.name)) end)
  if r.hp and r.hp > 0 then pcall(function() p.Health = r.hp end) end
  log(string.format("guests: guest %s back as %s (female %s, tier %d, ability %d, hp %.0f) -> %s", id, r.name, tostring(r.female),
    r.tier, r.ability, r.hp, tostring(ok)))
end

------------------------------------------------------------------ v113: DLC on both sides
-- GenesisGameInstance.HasDLC(id) (ids from the corporations' DLCID: -1 none, 0, 1...). A DLC the host has and the
-- guest lacks can put content in the host's ship the guest's game cannot load: both are told on screen.
local DLC_IDS = { 0, 1, 2, 3, 4, 5 }
local function my_dlcs()
  local gi = FindFirstOf("Genesis_GameInstance_C")
  local t = {}
  for _, id in ipairs(DLC_IDS) do
    if gi and safe(function() return gi:HasDLC(id) end, false) == true then t[#t + 1] = id end
  end
  return t
end
M.my_dlcs = my_dlcs

-- a note on screen for 20 s: our own TextBlock added to the HUD's root panel (the HUD's log line is rewritten by
-- the game at once, and its box can be hidden)
function M.note(log, text)
  log("guests: note on screen: " .. text)
  local hud
  for _, p in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(p) and safe(function() return p:IsLocallyControlled() end, false) then hud = safe(function() return p.PlayerHud end) end
  end
  local root = valid(hud) and safe(function() return hud.WidgetTree.RootWidget end)
  if not valid(root) then log("guests: no HUD for the note"); return end
  M.notes = (M.notes or 0) + 1
  local tb = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), hud.WidgetTree, FName("Coop_Note" .. M.notes))
  local ok = valid(tb) and pcall(function()
    tb:SetText(FText(text))
    tb:SetColorAndOpacity({ SpecifiedColor = { R = 1, G = 0.6, B = 0.1, A = 1 }, ColorUseRule = 0 })
    local slot = root:AddChild(tb)
    pcall(function() slot:SetHorizontalAlignment(1); slot:SetVerticalAlignment(0); slot:SetPadding({ Left = 0, Top = 120, Right = 0, Bottom = 0 }) end)
    pcall(function() slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.15 }, Maximum = { X = 0.5, Y = 0.15 } }); slot:SetAlignment({ X = 0.5, Y = 0 }); slot:SetAutoSize(true) end)
  end)
  log("guests: note shown -> " .. tostring(ok) .. " in " .. safe(function() return root:GetClass():GetFName():ToString() end, "?"))
  GT_delay(20000, function() pcall(function() tb:RemoveFromParent() end); return true end)
end

local function missing_text(ids) return "DLC de l'hote absent chez l'invite (" .. table.concat(ids, ", ") .. ") : du contenu peut manquer chez l'invite." end

-- host: the guest's DLC list
local function on_dlc(log, sender, body)
  local theirs = {}
  for id in (body:match("^dlc|(.*)$") or ""):gmatch("%-?%d+") do theirs[tonumber(id)] = true end
  local missing = {}
  for _, id in ipairs(M.my_dlcs()) do if not theirs[id] then missing[#missing + 1] = id end end
  log("guests: guest DLC '" .. body:sub(5) .. "', host DLC '" .. table.concat(M.my_dlcs(), ",") .. "', missing on the guest: " .. #missing)
  if #missing == 0 then return end
  M.note(log, missing_text(missing))
  local ch = package.loaded["channel"]
  if ch then ch.to_guest(log, sender, "dlcw|" .. table.concat(missing, ",")) end
end
-- guest: the host says which of its DLC we lack
function M.on_msg(log, body)
  local ids = {}
  for id in (body:match("^dlcw|(.*)$") or ""):gmatch("%-?%d+") do ids[#ids + 1] = id end
  ExecuteInGameThread(function() M.note(log, missing_text(ids)) end)
end

-- guest: send our id once the join is over (made once, kept in our own mod folder)
function M.hello(log)
  local f = io.open(ID, "r")
  local id = f and f:read("*l"); if f then f:close() end
  if not id or not id:match("^%w+$") then
    math.randomseed(os.time())
    id = string.format("g%08x%04x", os.time(), math.random(0, 0xffff))
    local w = io.open(ID, "w"); if w then w:write(id); w:close() end
  end
  local ch = package.loaded["channel"]
  if ch then ch.to_host(log, "gid|" .. id); ch.to_host(log, "dlc|" .. table.concat(my_dlcs(), ",")) end
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then
    ch.handlers["gid"] = function(lg, sender, body) ExecuteInGameThread(function() on_gid(lg, sender, body) end) end
    ch.handlers["dlc"] = function(lg, sender, body) ExecuteInGameThread(function() on_dlc(lg, sender, body) end) end
  end
  GT_loop(30000, function()
    if _G.COOP_ROLE == "host" and next(M.ids) then pcall(M.save, log) end
    return false
  end)
end
return M
