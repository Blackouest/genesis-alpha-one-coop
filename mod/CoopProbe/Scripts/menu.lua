-- v55: "Host" and "Join" buttons in the game's main menu (MainMenu_C, list ButtonList_Main).
-- A click picks the role in that window only (F8/F9 reach every window), loads the save the way the
-- game's own Continue does (MainMenuGameMode_C:ContinueGame), then runs the F9/F8 flow once in game.
-- Clicks are polled (Button:IsPressed): a Lua function cannot be bound to the button's OnClicked here.
local M = { pending = nil }
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end

local LABELS = { host = "HÉBERGER (CO-OP)", client = "REJOINDRE (CO-OP)" }

local function make_button(log, menu, list, model, model_text, role)
  local tree = menu.WidgetTree
  local btn = StaticConstructObject(StaticFindObject("/Script/UMG.Button"), tree, FName("Coop_" .. role))
  local txt = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), tree, FName("Coop_" .. role .. "_Text"))
  if not (btn and btn:IsValid() and txt and txt:IsValid()) then log("menu: could not create the " .. role .. " button"); return nil end
  safe(function() btn:SetStyle(model.WidgetStyle) end)
  safe(function() txt:SetFont(model_text.Font) end)
  safe(function() txt:SetColorAndOpacity(model_text.ColorAndOpacity) end)
  txt:SetText(FText(LABELS[role]))
  btn:AddChild(txt)
  local slot = list:AddChild(btn)
  local first = safe(function() return list:GetChildAt(0) end)
  -- the game's entries have their gap below (0,0,0,25) and the last one none: put the gap above ours
  safe(function() local p = first.Slot.Padding; slot:SetPadding({ Left = p.Left, Top = p.Bottom, Right = p.Right, Bottom = 0 }) end)
  safe(function() slot:SetHorizontalAlignment(first.Slot.HorizontalAlignment) end)
  return btn
end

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

local function inject(log, menu)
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
  local b = { host = make_button(log, menu, list, model, model_text, "host"),
              client = make_button(log, menu, list, model, model_text, "client") }
  if b.host and b.client then log("menu: host and join buttons added") end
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
    for role, btn in pairs(buttons) do
      local pressed = btn and btn:IsValid() and safe(function() return btn:IsPressed() end, false)
      if was[role] and not pressed and safe(function() return btn:IsHovered() end, false) then
        local can = safe(function() return M.btn_continue:GetIsEnabled() end, true)
        if not can then log("menu: " .. role .. " clicked but there is no save to continue")
        else
          log("menu: " .. role .. " clicked, loading the save")
          if continue_game(log) then M.pending = role end
        end
      end
      was[role] = pressed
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
