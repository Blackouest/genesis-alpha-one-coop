-- v112: several games to host. The game has one run slot (SaveGames/Savegame2.sav, name fixed in C++); "Continue"
-- always loads it. The mod keeps one copy per game next to it (CoopSave_<n>.sav) and an index (CoopSaves.txt):
--   - each time the main menu shows, the run slot is copied into the current game's copy (it holds the last save);
--   - the game's own "new game" gives the next run a new number (the old one keeps its copy);
--   - a run slot gone at the menu (game over deletes it) drops that game from the list;
--   - hosting another game puts its copy back into the run slot before Continue;
--   - in game, the pause menu has a name box and "SAUVEGARDER (CO-OP)" (host or solo): the game's own native save
--     (GenesisGameState.SaveGame), then the copy, kept under that name (shown in the list under HÉBERGER).
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

function M.dir()
  if M.base then return M.base end
  local d = safe(function() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):GetProjectSavedDirectory():ToString() end)
  if d then M.base = d:gsub("\\", "/"):gsub("/?$", "/") .. "SaveGames/" end
  return M.base
end

local function path(name) return M.dir() .. name end
local function run_slot() return path("Savegame2.sav") end
local function copy_of(n) return path("CoopSave_" .. n .. ".sav") end

local function copy(from, to)
  local f = io.open(from, "rb"); if not f then return false end
  local data = f:read("*a"); f:close()
  local w = io.open(to, "wb"); if not w then return false end
  w:write(data); w:close()
  return true
end
M.copy = copy

-- index: "current|n" then one "n|date|name" line per game
function M.read()
  local idx = { slots = {} }
  local f = io.open(path("CoopSaves.txt"), "r")
  if not f then return idx end
  for line in f:lines() do
    local c = line:match("^current|(%d+)$")
    if c then idx.current = tonumber(c) end
    local n, date, name = line:match("^(%d+)|([^|]*)|?(.*)$")
    if n then idx.slots[#idx.slots + 1] = { n = tonumber(n), date = date, name = name } end
  end
  f:close()
  table.sort(idx.slots, function(a, b) return a.n < b.n end)
  return idx
end

local function write(idx)
  local out = { idx.current and ("current|" .. idx.current) or "current|0" }
  for _, s in ipairs(idx.slots) do out[#out + 1] = s.n .. "|" .. (s.date or "") .. "|" .. ((s.name or ""):gsub("[|\r\n]", "")) end
  local f = io.open(path("CoopSaves.txt"), "w"); if not f then return false end
  f:write(table.concat(out, "\n")); f:close()
  return true
end

local function find(idx, n) for i, s in ipairs(idx.slots) do if s.n == n then return s, i end end end
local function next_free(idx) local m = 0; for _, s in ipairs(idx.slots) do if s.n > m then m = s.n end end; return m + 1 end

-- main menu shown: the run slot is the current game's latest save
function M.sync(log)
  if not M.dir() then log("saves: no save folder"); return end
  local idx = M.read()
  if idx.current == 0 then idx.current = nil end
  local f = io.open(run_slot(), "rb")
  if f then
    f:close()
    if not idx.current then idx.current = next_free(idx) end
    local s = find(idx, idx.current)
    if not s then s = { n = idx.current }; idx.slots[#idx.slots + 1] = s end
    s.date = os.date("%d/%m %H:%M")
    local ok = copy(run_slot(), copy_of(idx.current))
    log("saves: game " .. idx.current .. " kept (" .. tostring(ok) .. "), " .. #idx.slots .. " games")
  elseif idx.current then
    local _, i = find(idx, idx.current)
    if i then table.remove(idx.slots, i) end
    log("saves: game " .. idx.current .. " is over (run slot gone), dropped from the list")
    idx.current = nil
  end
  write(idx)
end

-- the game's own new game: the next save is another game (the old one was copied when the menu showed)
function M.new_game(log)
  local idx = M.read()
  idx.current = next_free(idx)
  write(idx)
  log("saves: new game, it will be game " .. idx.current)
end

-- host picked game n: put its copy in the run slot
function M.use(log, n)
  local idx = M.read()
  if idx.current == n then log("saves: game " .. n .. " is already in the run slot"); return true end
  if not find(idx, n) then log("saves: no game " .. n); return false end
  local ok = copy(copy_of(n), run_slot())
  if ok then idx.current = n; write(idx) end
  log("saves: game " .. n .. " put in the run slot -> " .. tostring(ok))
  return ok
end

-- in game: the game's own save now, then keep it under a name
function M.save_now(log, name)
  local gs = FindFirstOf("Genesis_GameState_C")
  if not (gs and gs:IsValid()) then log("saves: no game state"); return false end
  if not safe(function() return gs:CanSaveGame() end, false) then log("saves: the game cannot save now"); return false end
  local ok = pcall(function() gs:SaveGame() end)
  if not ok then log("saves: SaveGame failed"); return false end
  local idx = M.read()
  if not idx.current or idx.current == 0 then idx.current = next_free(idx) end
  local s = find(idx, idx.current)
  if not s then s = { n = idx.current }; idx.slots[#idx.slots + 1] = s end
  s.date = os.date("%d/%m %H:%M")
  if name and name:match("%S") then s.name = name:gsub("[|\r\n]", ""):sub(1, 40) end
  local okc = copy(run_slot(), copy_of(idx.current))
  write(idx)
  log("saves: game " .. idx.current .. " saved as '" .. tostring(s.name) .. "' (copy " .. tostring(okc) .. ")")
  return okc
end

-- pause menu: a name box and a save button under the game's entries
local function pause_entries(log, pm)
  local mn = package.loaded["menu"]
  local w = mn.widgets_by_name(pm)
  local list = w.ButtonList_Main
  if not (list and list:IsValid()) then return nil end
  local btn = mn.make_entry(log, pm, list, "pausesave", "SAUVEGARDER (CO-OP)")
  -- v113: the pause menu's last entry has no gap under it: put one above ours
  safe(function() local sl = btn:GetParent().Slot; local p = sl.Padding; sl:SetPadding({ Left = p.Left, Top = 25, Right = p.Right, Bottom = 0 }) end)
  local box = StaticConstructObject(StaticFindObject("/Script/UMG.EditableTextBox"), pm.WidgetTree, FName("Coop_SaveName"))
  if not (btn and box and box:IsValid()) then return nil end
  local idx = M.read()
  local cur = find(idx, idx.current or 0)
  box:SetText(FText((cur and cur.name and cur.name ~= "") and cur.name or ""))
  safe(function() box:SetHintText(FText("Nom de la sauvegarde")) end)
  local slot = list:AddChild(box)
  safe(function() slot:SetPadding({ Left = 0, Top = 10, Right = 0, Bottom = 0 }) end)
  log("saves: pause menu save entry added")
  return { btn = btn, box = box }
end

function M.install(log)
  local pm, ui, was = nil, nil, false
  GT_loop(50, function()
    if _G.COOP_ROLE == "client" then return true end
    if not (pm and pm:IsValid() and safe(function() return pm:IsInViewport() end, false)) then
      pm, ui = nil, nil
      for _, m in ipairs(FindAllOf("GamePause_C") or {}) do
        if m:IsValid() and safe(function() return m:IsInViewport() end, false) then pm = m end
      end
      if not pm then return false end
      -- the pause widget is kept and shown again: add our entries once per widget
      if M.ui_for ~= pm:GetAddress() then
        local ok, res = pcall(pause_entries, log, pm)
        if not (ok and res) then log("saves: pause entry failed: " .. tostring(res)) end
        M.ui_for, M.ui = pm:GetAddress(), (ok and res) or false
      end
      ui = M.ui
    end
    if not ui then return false end
    local pressed = safe(function() return ui.btn:IsPressed() end, false)
    if was and not pressed and safe(function() return ui.btn:IsHovered() end, false) then
      local name = safe(function() return ui.box:GetText():ToString() end, "")
      M.save_now(log, name)
    end
    was = pressed
    return false
  end)
end

return M
