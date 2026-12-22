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
  if ch then ch.to_host(log, "gid|" .. id) end
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then ch.handlers["gid"] = function(lg, sender, body) ExecuteInGameThread(function() on_gid(lg, sender, body) end) end end
  GT_loop(30000, function()
    if _G.COOP_ROLE == "host" and next(M.ids) then pcall(M.save, log) end
    return false
  end)
end
return M
