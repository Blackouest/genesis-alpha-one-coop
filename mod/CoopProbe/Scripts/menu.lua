-- v55: "Host" and "Join" buttons in the game's main menu (MainMenu_C, list ButtonList_Main).
-- A click picks the role in that window only (F8/F9 reach every window), loads the save the way the
-- game's own Continue does (MainMenuGameMode_C:ContinueGame), then runs the F9/F8 flow once in game.
-- Clicks are polled (Button:IsPressed): a Lua function cannot be bound to the button's OnClicked here.
local M = { pending = nil }
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

local LABELS = { host = "HÉBERGER (CO-OP)", client = "REJOINDRE (CO-OP)" }

-- Each game entry is an Overlay (VerticalBox gap 0,0,0,25) stacking: a dark Image (background, fill),
-- the Button (fill) with its TextBlock (padding 4,8,4,8, centred vertically), and a 340x75 Spacer
-- (minimum size). Ours copy that stack from the first entry; our gap goes above (the last entry has none).
local function make_entry(log, menu, list, role, label)
  local first = list:GetChildAt(0)
  local bg_model, btn_model, sp_model = first:GetChildAt(0), first:GetChildAt(1), first:GetChildAt(2)
  local txt_model = btn_model:GetChildAt(0)
  local tree = menu.WidgetTree
  local function new(class, name) return StaticConstructObject(StaticFindObject("/Script/UMG." .. class), tree, FName("Coop_" .. role .. name)) end
  local entry, bg, btn, txt, sp = new("Overlay", ""), new("Image", "_Bg"), new("Button", "_Btn"), new("TextBlock", "_Text"), new("Spacer", "_Size")
  for _, w in ipairs({ entry, bg, btn, txt, sp }) do
    if not (w and w:IsValid()) then log("menu: could not create the " .. role .. " entry"); return nil end
  end
  bg:SetBrush(bg_model.Brush); bg:SetColorAndOpacity(bg_model.ColorAndOpacity); bg:SetVisibility(bg_model.Visibility)
  btn:SetStyle(btn_model.WidgetStyle)
  txt:SetFont(txt_model.Font); txt:SetColorAndOpacity(txt_model.ColorAndOpacity)
  safe(function() txt:SetJustification(txt_model.Justification) end)
  txt:SetText(FText(label or LABELS[role]))
  sp:SetSize(sp_model.Size)

  local ts = btn:AddChild(txt)
  ts:SetPadding(txt_model.Slot.Padding); ts:SetHorizontalAlignment(txt_model.Slot.HorizontalAlignment); ts:SetVerticalAlignment(txt_model.Slot.VerticalAlignment)
  for _, pair in ipairs({ { bg, bg_model }, { btn, btn_model }, { sp, sp_model } }) do
    local slot = entry:AddChild(pair[1])
    slot:SetHorizontalAlignment(pair[2].Slot.HorizontalAlignment); slot:SetVerticalAlignment(pair[2].Slot.VerticalAlignment)
  end
  local slot = list:AddChild(entry)
  local p = first.Slot.Padding
  slot:SetPadding({ Left = p.Left, Top = p.Bottom, Right = p.Right, Bottom = 0 })
  slot:SetHorizontalAlignment(first.Slot.HorizontalAlignment)
  return btn
end
M.make_entry = make_entry
M.widgets_by_name = nil

-- The menu's buttons are not Blueprint variables and GetWidgetFromName is not callable in 4.23:
-- walk the widget tree (panels and content widgets) and index widgets by name.
local function widgets_by_name(menu)
  local found, todo, n = {}, {}, 0
  local root = safe(function() return menu.WidgetTree.RootWidget end)
  if root and safe(function() return root:IsValid() end, false) then todo[1] = root end
  while #todo > 0 and n < 2000 do
    local w = table.remove(todo); n = n + 1
    found[safe(function() return w:GetFName():ToString() end, "?")] = w
    local count = safe(function() return w:GetChildrenCount() end, 0) or 0
    for i = 0, count - 1 do
      local c = safe(function() return w:GetChildAt(i) end)
      if c and safe(function() return c:IsValid() end, false) then todo[#todo + 1] = c end
    end
  end
  return found, n
end

M.widgets_by_name = widgets_by_name

local function inject(log, menu)
  if M.build_failed then return nil end
  local w, n = widgets_by_name(menu)
  local list, model, model_text = w.ButtonList_Main, w.Btn_Continue, w.TextBlock_Continue
  M.btn_continue = model
  local function ok(o) return o and safe(function() return o:IsValid() end, false) end
  if not (ok(list) and ok(model) and ok(model_text)) then
    local why = "menu: not ready (list " .. tostring(ok(list)) .. ", Btn_Continue " .. tostring(ok(model)) ..
                ", TextBlock_Continue " .. tostring(ok(model_text)) .. ", " .. n .. " widgets in tree)"
    if why ~= M.last_why then M.last_why = why; log(why) end
    return nil
  end
  local first = safe(function() return list:GetChildAt(0) end)
  log("menu: list " .. list:GetClass():GetFName():ToString() .. ", " .. list:GetChildrenCount() .. " children, first " ..
      safe(function() return first:GetClass():GetFName():ToString() .. " " .. first:GetFName():ToString() end, "?") .. ", padding " ..
      safe(function() local p = first.Slot.Padding; return p.Left .. "," .. p.Top .. "," .. p.Right .. "," .. p.Bottom end, "?"))
  local okb, b = pcall(function() return { host = make_entry(log, menu, list, "host"), client = make_entry(log, menu, list, "client") } end)
  -- no retry after a failure: it would add a half-built entry again every second
  if not okb then M.build_failed = true; log("menu: building the entries failed: " .. tostring(b)); return nil end
  if b.host and b.client then log("menu: host and join buttons added") end
  -- v112: the menu shows: the run slot holds the current game's latest save
  local sv = package.loaded["saves"]
  if sv then pcall(sv.sync, log) end
  return b
end

local function continue_game(log)
  local gm = FindFirstOf("MainMenuGameMode_C")
  if not (gm and gm:IsValid()) then log("menu: MainMenuGameMode_C not found"); return false end
  gm:ContinueGame()
  return true
end

-- become_host / become_client: the F9 / F8 handlers from main.lua
function M.install(log, become_host, become_client, get_role)
  -- v112: the game's own new game starts another game (the old one keeps its copy)
  pcall(function()
    RegisterHook("/Game/EdenAlpha1/Blueprints/MainMenuGameMode.MainMenuGameMode_C:StartNewGame", function()
      GT_delay(1, function() local sv = package.loaded["saves"]; if sv then pcall(sv.new_game, log) end; return true end)
    end)
  end)
  local menu, menu_name, buttons, was, ticks = nil, nil, nil, {}, 0
  GT_loop(20, function()  -- a click lasts ~100 ms: poll every 20 ms
    if get_role() then return true end  -- role already chosen (button or key): nothing left to do here
    if M.pending then return false end
    ticks = ticks + 1
    if not (menu and menu:IsValid()) then
      if ticks % 50 ~= 0 then return false end  -- look for the menu once a second
      -- "MainMenu_C" is also an actor placed in the menu map: match the widget class by its path,
      -- and take the one on screen (not the widget archetype)
      menu = nil
      for _, m in ipairs(FindAllOf("UserWidget") or {}) do
        if m:IsValid() and safe(function() return m:GetClass():GetFullName():find("HUD/MainMenu/MainMenu.MainMenu_C", 1, true) end)
           and safe(function() return m:IsInViewport() end, false) then menu = m; break end
      end
      if not menu then return false end
    end
    local name = menu:GetFullName()
    if name ~= menu_name or (not buttons and ticks % 50 == 0) then menu_name = name; buttons = inject(log, menu); was = {} end
    if not buttons then return false end
    local add, drop = nil, false
    for role, btn in pairs(buttons) do
      local pressed = btn and btn:IsValid() and safe(function() return btn:IsPressed() end, false)
      local clicked = was[role] and not pressed and safe(function() return btn:IsHovered() end, false)
      local n = tonumber(role:match("^save(%d+)$") or "")
      local sv = package.loaded["saves"]
      if not clicked then
      elseif n then
        -- v112: a game picked in the list: its copy goes into the run slot, then Continue as before
        log("menu: game " .. n .. " picked")
        if sv.use(log, n) and continue_game(log) then M.pending = "host" end
      elseif role == "saveback" then
        drop = true  -- v113: back: the list goes away
      elseif role == "host" and M.choosing then
        -- the list is already shown: nothing more
      else
        local games = (role == "host" and sv) and safe(function() return sv.read().slots end, {}) or {}
        if #games >= 2 then
          -- v112: several games kept: list them under the buttons, the host picks one (v113: and a back entry)
          M.choosing, M.seq = true, (M.seq or 0) + 1
          local list = btn:GetParent():GetParent()
          add = {}
          for _, g in ipairs(games) do
            add["save" .. g.n] = make_entry(log, menu, list, "save" .. g.n .. "x" .. M.seq, ((g.name and g.name ~= "") and g.name or ("PARTIE " .. g.n)) .. " - " .. (g.date or ""))
          end
          add.saveback = make_entry(log, menu, list, "saveback" .. M.seq, "RETOUR")
          log("menu: host clicked, " .. #games .. " games listed")
        else
          local can = safe(function() return M.btn_continue:GetIsEnabled() end, true)
          if not can then log("menu: " .. role .. " clicked but there is no save to continue")
          else
            log("menu: " .. role .. " clicked, loading the save")
            if continue_game(log) then M.pending = role end
          end
        end
      end
      was[role] = pressed
    end
    -- the table is not changed while it is walked
    if add then for k, b in pairs(add) do if b then buttons[k] = b end end end
    if drop then
      for k, b in pairs(buttons) do
        if k:match("^save") then pcall(function() b:GetParent():RemoveFromParent() end); buttons[k] = nil; was[k] = nil end
      end
      M.choosing = false
      log("menu: game list closed")
    end
    return false
  end)

  -- once in game, run the F9/F8 flow: 5 s after the local player is initialized, or 20 s after its
  -- pawn shows up if the init flag never reads true
  local inited_for, pawn_for = 0, 0
  GT_loop(1000, function()
    if not M.pending then return get_role() ~= nil end
    local pawn, inited = false, false
    for _, ch in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
      if ch:IsValid() and safe(function() return ch:IsLocallyControlled() end, false) then
        pawn = true
        if safe(function() return ch.IsPlayerInitialized end, false) then inited = true end
      end
    end
    pawn_for = pawn and pawn_for + 1 or 0
    inited_for = inited and inited_for + 1 or 0
    if inited_for < 5 and pawn_for < 20 then return false end
    log("menu: in game, starting the " .. M.pending .. " flow")
    if M.pending == "host" then become_host() else become_client() end
    M.pending = nil
    return true
  end)
end

return M
