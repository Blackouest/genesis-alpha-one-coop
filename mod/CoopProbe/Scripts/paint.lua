-- v62: ship colours on the guest.
-- The module actors (ModuleStructure, native, not replicated) exist only on the host. Their SetColorScheme
-- puts MaterialInstanceDynamics on the meshes of the module's level, one per parent material, with a
-- vector parameter "Color". The guest has the same levels (v54) at the same positions but no module
-- actors, so nothing paints them. The host sends, per module, "col|x,y,z|r,g,b=actor.comp:slot,...;..."
-- (read from its own MIDs) when the module's ColorSchema changes; the guest colours the same slots.
-- Painting the whole ship from the guest's PDA works as is: the pawn's AttemptToColorizeAModule runs on the
-- server, and col| brings the result back.
-- v72: "paint the module". The PDA enables it (IsColoringModulePossible, set in its Tick) only when
-- CurrentPlayer.CurrentStructure is valid; on the guest it never is, and Tick then leaves the flag alone. The
-- guest sets the flag and the button; when ColorModuleWithPreset(false) runs it sends "paintm|w,f,g,h" (the
-- PDA's ModuleColorPreset) and the host paints the module its copy of the guest's pawn stands in. A colour
-- swatch (SetSelectedColor, which paints one part at once) sends "paintp|part|colour" the same way.
-- shortcut: the guest's button is always enabled, even when the module already has those colours.
-- v65: open passages. Between modules, the connection actors' wall plugs (BP_Connection*, BP_su_Con*) are
-- hidden with no collision on the host where two modules join (done by the host-only module actors). The
-- guest kept them shown: a closed wall where the host has a passage. The host sends, per module,
-- "vis|x,y,z|actor.comp,..." (hidden components of those actors); the guest hides them too.
-- v65: doors. BP_DoorSide2Steps is replicated, but its InitializeDoorway (called by the host-only module
-- actors) never runs on the guest, so the leaves stay at their open position. The guest does the same
-- steps (remember open position, move to closed, IsInitialized); after that the replicated IsOpening
-- opens and closes them as on the host.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function nm(o) return valid(o) and safe(function() return o:GetFName():ToString() end, "?") or "?" end

local function key_of(v) return string.format("%d,%d,%d", math.floor(v.X + 0.5), math.floor(v.Y + 0.5), math.floor(v.Z + 0.5)) end

local function is_mid(m) return safe(function() return m:GetClass():GetFName():ToString() end) == "MaterialInstanceDynamic" end
local function base_name(m) if is_mid(m) then return nm(safe(function() return m.Parent end)) end; return nm(m) end

-- level full name -> list of StaticMeshComponents (one pass over all of them)
local function meshes_by_level()
  local t = {}
  for _, c in ipairs(FindAllOf("StaticMeshComponent") or {}) do
    if valid(c) then
      local o = safe(function() return c:GetOwner() end)
      local lv = valid(o) and safe(function() return o:GetOuter():GetFullName() end)
      if lv then t[lv] = t[lv] or {}; table.insert(t[lv], c) end
    end
  end
  return t
end

------------------------------------------------------------------ host
local sent = {} -- pc name -> module key -> scheme signature

local function scheme_sig(s)
  local c = safe(function() return s.ColorSchema end)
  if not c then return nil end
  return safe(function() return c.WallColorId .. "," .. c.FloorColorId .. "," .. c.GuidanceColorId .. "," .. c.HullColorId end)
end

-- "r,g,b=actor.comp:i,actor.comp:i;r,g,b=..." for every mesh slot that has a coloured MID on the host.
-- The same parent material can carry different colours in one module (wall, floor, guidance, hull), and
-- some meshes keep their plain material, so the guest copies slot by slot.
local function module_colours(s, by_level)
  local lv = safe(function() return s.Level:GetFullName() end)
  local groups, order = {}, {}
  for _, c in ipairs(lv and by_level[lv] or {}) do
    local id = nm(safe(function() return c:GetOwner() end)) .. "." .. nm(c)
    for i = 0, safe(function() return c:GetNumMaterials() end, 0) - 1 do
      local m = safe(function() return c:GetMaterial(i) end)
      if valid(m) and is_mid(m) then
        local col
        safe(function() m.VectorParameterValues:ForEach(function(_, e)
          local v = e:get()
          if v.ParameterInfo.Name:ToString() == "Color" then col = v.ParameterValue end
        end) end)
        if col then
          local ck = string.format("%.4f,%.4f,%.4f", col.R, col.G, col.B)
          if not groups[ck] then groups[ck] = {}; order[#order + 1] = ck end
          table.insert(groups[ck], id .. ":" .. i)
        end
      end
    end
  end
  local parts = {}
  for _, ck in ipairs(order) do parts[#parts + 1] = ck .. "=" .. table.concat(groups[ck], ",") end
  return table.concat(parts, ";")
end

-- shortcut: only actors whose name has "Con" (connections); widen if other module pieces differ.
local function hidden_connections(s, by_level)
  local lv = safe(function() return s.Level:GetFullName() end)
  local t = {}
  for _, c in ipairs(lv and by_level[lv] or {}) do
    local o = nm(safe(function() return c:GetOwner() end))
    if o:find("Con") and not safe(function() return c:IsVisible() end, true) then t[#t + 1] = o .. "." .. nm(c) end
  end
  table.sort(t)
  return table.concat(t, ",")
end

local sent_vis = {} -- pc name -> module key -> hidden list sent

-- v73: the sign above each door (a TextRenderComponent of BP_DoorSide2Steps, "ABCDEFGHIJKL" by default) gets
-- the room's name on the host from code that does not run on the guest. door location key -> text.
local sent_txt = {} -- pc name -> door sign key -> text sent
local function door_texts()
  local t = {}
  for _, c in ipairs(FindAllOf("TextRenderComponent") or {}) do
    local o = valid(c) and safe(function() return c:GetOwner() end)
    if valid(o) and safe(function() return o:GetClass():GetFName():ToString() end) == "BP_DoorSide2Steps_C" then
      local txt = safe(function() return c.Text:ToString() end)
      if txt then t[key_of(o:K2_GetActorLocation()) .. "/" .. nm(c)] = txt:gsub("[|\r\n]", " ") end
    end
  end
  return t
end

-- v74: workstations (AI_PoiWork_Player, level actors). Their screen and state text come from
-- UpdateCurrentProduction, which reads BuilderModule (the module's builder actor, set by host-only code) and
-- its WorkstationComponent. Builders are replicated, so the guest only lacks the link: the host sends
-- "poi|workstation location|builder location" and the guest sets BuilderModule to its builder there.
-- v77: terminals (tractor beam, refinery...) and module related actors have the same host-only link
local LINKED = { "AI_PoiWork_Player_C", "BP_TerminalCLASS_C", "BP_RelatedActors_CLASS_C" }
local function linked_actors()
  local all = {}
  for _, cls in ipairs(LINKED) do for _, a in ipairs(FindAllOf(cls) or {}) do all[#all + 1] = a end end
  return all
end

local sent_poi = {}
local function poi_builders()
  local t = {}
  for _, p in ipairs(linked_actors()) do
    local b = valid(p) and safe(function() return p.BuilderModule end)
    if valid(b) then
      -- v75: and the production state, which the guest's replicated copy does not always match (item 7 vs 5)
      local w = safe(function() return b.WorkstationComponent end)
      local st = valid(w) and safe(function() local i = w.CurrentProductionItem; return w.WorkstationState .. "," .. i.Category .. "," .. i.ItemId end) or ""
      t[key_of(p:K2_GetActorLocation())] = key_of(b:K2_GetActorLocation()) .. "|" .. st
    end
  end
  return t
end

-- v75: greenhouse plants (BP_GreehousePlant_CLASS children) are spawned by host-only code: decoration only
-- (their BeginPlay sets a cull distance). The host sends "plt|key|class path|pitch,yaw,roll|scale" per plant
-- and "plt-|key" when one goes; the guest spawns its own local copy.
-- shortcut: the decaying look (SetPlantMaterialsDecaying) is not copied; add it if dying greenhouses matter.
local sent_plt, sent_tb = {}, {}
local function host_plants()
  local t = {}
  for _, a in ipairs(FindAllOf("BP_GreehousePlant_CLASS_C") or {}) do
    if valid(a) then
      local ok, v = pcall(function()
        local r, sc = a:K2_GetActorRotation(), a:GetActorScale3D()
        local path = a:GetClass():GetFullName():match("^%S+%s+(.+)$")
        return path .. string.format("|%.2f,%.2f,%.2f|%.3f,%.3f,%.3f", r.Pitch, r.Yaw, r.Roll, sc.X, sc.Y, sc.Z)
      end)
      if ok and v then t[key_of(a:K2_GetActorLocation())] = v end
    end
  end
  return t
end

local function host_tick(log, ch)
  local guests = {}
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then guests[#guests + 1] = pc end
  end
  if #guests == 0 then return end
  local mods = {}
  for _, s in ipairs(FindAllOf("ModuleStructure") or {}) do
    local sig = valid(s) and scheme_sig(s)
    if sig then mods[#mods + 1] = { s = s, k = key_of(s:K2_GetActorLocation()), sig = sig } end
  end
  local by_level
  for _, pc in ipairs(guests) do
    local pk = nm(pc)
    sent[pk] = sent[pk] or {}
    local n = 0
    for _, m in ipairs(mods) do
      if sent[pk][m.k] ~= m.sig then
        by_level = by_level or meshes_by_level()
        local cols = module_colours(m.s, by_level)
        -- the MIDs appear a moment after the level loads: retry on the next tick if none yet
        if cols ~= "" and ch.to_guest_quiet(pc, "col|" .. m.k .. "|" .. cols) then sent[pk][m.k] = m.sig; n = n + 1 end
      end
    end
    if n > 0 then log("paint: -> " .. pk .. " colours of " .. n .. " modules") end
    sent_vis[pk] = sent_vis[pk] or {}
    by_level = by_level or meshes_by_level()
    local nv = 0
    for _, m in ipairs(mods) do
      local h = hidden_connections(m.s, by_level)
      if sent_vis[pk][m.k] ~= h and ch.to_guest_quiet(pc, "vis|" .. m.k .. "|" .. h) then sent_vis[pk][m.k] = h; nv = nv + 1 end
    end
    if nv > 0 then log("paint: -> " .. pk .. " open passages of " .. nv .. " modules") end
    -- v73: door signs
    sent_txt[pk] = sent_txt[pk] or {}
    local nt = 0
    for k, txt in pairs(door_texts()) do
      if sent_txt[pk][k] ~= txt and ch.to_guest_quiet(pc, "dtx|" .. k .. "|" .. txt) then sent_txt[pk][k] = txt; nt = nt + 1 end
    end
    if nt > 0 then log("paint: -> " .. pk .. " texts of " .. nt .. " doors") end
    -- v74: workstations
    sent_poi[pk] = sent_poi[pk] or {}
    local np = 0
    for k, bk in pairs(poi_builders()) do
      if sent_poi[pk][k] ~= bk and ch.to_guest_quiet(pc, "poi|" .. k .. "|" .. bk) then sent_poi[pk][k] = bk; np = np + 1 end
    end
    if np > 0 then log("paint: -> " .. pk .. " modules of " .. np .. " workstations") end
    -- v77: tractor beam on/off (IsBeamActivated is not replicated; the guest's terminal and beam read it)
    local tb = FindFirstOf("BP_TractorBeamBuilder_C")
    local on = valid(tb) and tostring(safe(function() return tb.IsBeamActivated end) == true)
    if on and sent_tb[pk] ~= on and ch.to_guest_quiet(pc, "tbs|" .. on) then sent_tb[pk] = on; log("paint: -> " .. pk .. " tractor beam active=" .. on) end
    sent_plt[pk] = sent_plt[pk] or {}
    local plants, nl = host_plants(), 0
    for k, v in pairs(plants) do
      if sent_plt[pk][k] ~= v and ch.to_guest_quiet(pc, "plt|" .. k .. "|" .. v) then sent_plt[pk][k] = v; nl = nl + 1 end
    end
    for k in pairs(sent_plt[pk]) do
      if not plants[k] and ch.to_guest_quiet(pc, "plt-|" .. k) then sent_plt[pk][k] = nil; nl = nl + 1 end
    end
    if nl > 0 then log("paint: -> " .. pk .. " " .. nl .. " plant changes") end
  end
end

------------------------------------------------------------------ guest
local pending = {} -- module key -> list of { col = {R,G,B,A}, slots = {"actor.comp:i", ...} }

function M.on_col(log, body)
  local k, list = body:match("^col|([^|]+)|(.*)$")
  if not k then return end
  local t = {}
  for r, g, b, slots in list:gmatch("([-%d.]+),([-%d.]+),([-%d.]+)=([^;]*)") do
    local l = {}
    for sl in slots:gmatch("[^,]+") do l[#l + 1] = sl end
    t[#t + 1] = { col = { R = tonumber(r), G = tonumber(g), B = tonumber(b), A = 1 }, slots = l }
  end
  pending[k] = t
end

-- shortcut: only BP_DoorSide2Steps (the only door class seen in a ship so far); add others if they appear.
local LEAVES = { { "DoorMeshesLeft", "LeftDoorOpen", "LeftDoorClosed" }, { "DoorMeshesLeft2ndPhase", "LeftDoor2ndOpen", "LeftDoor2ndClosed" },
  { "DoorMeshesRight", "RightDoorOpen", "RightDoorClosed" }, { "DoorMeshesRight2ndPhase", "RightDoor2ndOpen", "RightDoor2ndClosed" } }
local function vec(v) return { X = v.X, Y = v.Y, Z = v.Z } end

local function init_doors(log)
  local n = 0
  for _, d in ipairs(FindAllOf("BP_DoorSide2Steps_C") or {}) do
    if valid(d) and safe(function() return d.IsInitialized end, true) == false then
      local ok = pcall(function()
        for _, l in ipairs(LEAVES) do
          local c = d[l[1]]
          d[l[2]] = vec(c.RelativeLocation)
          c:K2_SetRelativeLocation(vec(d[l[3]]), false, {}, false)
          c:SetHiddenInGame(false, true)
        end
        d.IsInitialized = true
        if d.IsOpening then d:OnRep_IsOpening() end
      end)
      if ok then n = n + 1 end
    end
  end
  if n > 0 then log("paint: initialised " .. n .. " doors") end
end

local pending_vis, hidden_now = {}, {} -- module key -> set of "actor.comp"

local pending_txt = {}
function M.on_dtx(log, body)
  local k, txt = body:match("^dtx|([^|]+)|(.*)$")
  if k then pending_txt[k] = txt end
end

local function guest_texts(log)
  if next(pending_txt) == nil then return end
  local n = 0
  for _, c in ipairs(FindAllOf("TextRenderComponent") or {}) do
    local o = valid(c) and safe(function() return c:GetOwner() end)
    if valid(o) and safe(function() return o:GetClass():GetFName():ToString() end) == "BP_DoorSide2Steps_C" then
      local k = key_of(o:K2_GetActorLocation()) .. "/" .. nm(c)
      local txt = pending_txt[k]
      if txt and pcall(function() c:K2_SetText(FText(txt)) end) then pending_txt[k] = nil; n = n + 1 end
    end
  end
  if n > 0 then log("paint: wrote " .. n .. " door signs") end
end

local pending_poi, pending_poi_state = {}, {}
function M.on_poi(log, body)
  local k, bk = body:match("^poi|([^|]+)|(.+)$")
  if k then pending_poi_state[k] = bk:match("|(.*)$") ; bk = bk:match("^([^|]+)") end
  if k then pending_poi[k] = bk end
end

local function guest_pois(log)
  if next(pending_poi) == nil then return end
  local builders = {}
  for _, b in ipairs(FindAllOf("BP_BUILDER_CLASS_C") or {}) do
    if valid(b) then builders[key_of(b:K2_GetActorLocation())] = b end
  end
  local n = 0
  for _, p in ipairs(linked_actors()) do
    local k = valid(p) and key_of(p:K2_GetActorLocation())
    local b = k and pending_poi[k] and builders[pending_poi[k]]
    if b then
      pcall(function() p.BuilderModule = b end)
      local st, cat, item = (pending_poi_state[k] or ""):match("^(%d+),(%d+),(%d+)$")
      if st then pcall(function()
        local w = b.WorkstationComponent
        w.WorkstationState = tonumber(st)
        w.CurrentProductionItem.Category = tonumber(cat)
        w.CurrentProductionItem.ItemId = tonumber(item)
      end) end
      if safe(function() return p:IsA(StaticFindObject("/Game/EdenAlpha1/Blueprints/Ai/POI/AI_PoiWork_Player.AI_PoiWork_Player_C")) end) then
        pcall(function() p:UpdateCurrentProduction() end)
      end
      pending_poi[k] = nil; n = n + 1
    end
  end
  if n > 0 then log("paint: linked " .. n .. " workstations, terminals and module actors to their module") end
end

local plants, pending_plt = {}, {} -- key -> local actor; key -> spec (false = remove)
function M.on_plt(log, body)
  local k, spec = body:match("^plt|([^|]+)|(.+)$")
  if k then pending_plt[k] = spec; return end
  k = body:match("^plt%-|(.+)$")
  if k then pending_plt[k] = false end
end

local function guest_plants(log)
  if next(pending_plt) == nil then return end
  local GS = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  local gs = FindFirstOf("Genesis_GameState_C")
  if not (valid(GS) and valid(gs)) then return end
  local n = 0
  for k, spec in pairs(pending_plt) do
    if valid(plants[k]) then pcall(function() plants[k]:K2_DestroyActor() end); plants[k] = nil end
    if spec then
      local path, p, y, r, sx, sy, sz = spec:match("^([^|]+)|([-%d.]+),([-%d.]+),([-%d.]+)|([-%d.]+),([-%d.]+),([-%d.]+)$")
      local cls = path and (StaticFindObject(path) or safe(function() return LoadAsset(path) end))
      local x, yy, z = k:match("^(-?%d+),(-?%d+),(-?%d+)$")
      if valid(cls) and x then
        local q = safe(function() return StaticFindObject("/Script/Engine.Default__KismetMathLibrary"):Quat_MakeFromEuler({ X = tonumber(r), Y = tonumber(p), Z = tonumber(y) }) end)
        local t = { Translation = { X = tonumber(x), Y = tonumber(yy), Z = tonumber(z) },
          Rotation = q or { X = 0, Y = 0, Z = 0, W = 1 }, Scale3D = { X = tonumber(sx), Y = tonumber(sy), Z = tonumber(sz) } }
        local a = safe(function() return GS:FinishSpawningActor(GS:BeginDeferredActorSpawnFromClass(gs, cls, t, 1, nil), t) end)
        if valid(a) then
          pcall(function() a:K2_SetActorRotation({ Pitch = tonumber(p), Yaw = tonumber(y), Roll = tonumber(r) }, false) end)
          plants[k] = a; n = n + 1
        end
      end
    end
    pending_plt[k] = nil
  end
  if n > 0 then log("paint: placed " .. n .. " plants") end
end

function M.on_tbs(log, body)
  local on = body == "tbs|true"
  local b = FindFirstOf("BP_TractorBeamBuilder_C")
  if not valid(b) then return end
  local was = safe(function() return b.IsBeamActivated end) == true
  pcall(function() b.IsBeamActivated = on end)
  if was ~= on then
    for _, r in ipairs(FindAllOf("BP_TractorBeamRelatedActor_C") or {}) do
      if valid(r) then pcall(function() if on then r:ActivateBeam() else r:DeactivateBeam() end end) end
    end
  end
  log("paint: tractor beam active=" .. tostring(on) .. " (was " .. tostring(was) .. ")")
end

function M.on_vis(log, body)
  local k, list = body:match("^vis|([^|]+)|(.*)$")
  if not k then return end
  local t = {}
  for id in list:gmatch("[^,]+") do t[id] = true end
  pending_vis[k] = t
end

local function guest_tick(log)
  if next(pending) == nil and next(pending_vis) == nil then return end
  local me
  for _, c in ipairs(FindAllOf("Eden_PlayerCharacter_C") or {}) do
    if valid(c) and safe(function() return c:IsLocallyControlled() end, false) then me = c end
  end
  local w = me and safe(function() return me:GetWorld() end)
  if not valid(w) then return end
  local levels = {} -- module key -> loaded level
  safe(function() w.StreamingLevels:ForEach(function(_, e)
    local sl = e:get()
    local L = safe(function() return sl.LoadedLevel end)
    if valid(L) then levels[key_of(sl.LevelTransform.Translation)] = L end
  end) end)
  local by_level, done, mids, missing = nil, 0, 0, 0
  for k, groups in pairs(pending) do
    local L = levels[k]
    if L then
      by_level = by_level or meshes_by_level()
      local comps = {}
      for _, c in ipairs(by_level[L:GetFullName()] or {}) do
        comps[nm(safe(function() return c:GetOwner() end)) .. "." .. nm(c)] = c
      end
      for _, g in ipairs(groups) do
        local shared = {} -- base material -> MID shared by this module's slots of this colour, as the game does
        for _, sl in ipairs(g.slots) do
          local id, i = sl:match("^(.*):(%d+)$")
          local c = comps[id]
          i = tonumber(i)
          local m = c and safe(function() return c:GetMaterial(i) end)
          if not valid(m) then missing = missing + 1
          elseif is_mid(m) then pcall(function() m:SetVectorParameterValue(FName("Color"), g.col) end)
          else
            local b = nm(m)
            if shared[b] then pcall(function() c:SetMaterial(i, shared[b]) end)
            else
              local mid = safe(function() return c:CreateDynamicMaterialInstance(i, m) end)
                or safe(function() return c:CreateDynamicMaterialInstance(i, m, FName("None")) end)
              if valid(mid) then shared[b] = mid; mids = mids + 1; pcall(function() mid:SetVectorParameterValue(FName("Color"), g.col) end) end
            end
          end
        end
      end
      pending[k] = nil
      done = done + 1
    end
  end
  local opened = 0
  for k, set in pairs(pending_vis) do
    local L = levels[k]
    if L then
      by_level = by_level or meshes_by_level()
      local old = hidden_now[k] or {}
      for _, c in ipairs(by_level[L:GetFullName()] or {}) do
        local id = nm(safe(function() return c:GetOwner() end)) .. "." .. nm(c)
        if set[id] then
          pcall(function() c:SetHiddenInGame(true, false) end); pcall(function() c:SetCollisionEnabled(0) end); opened = opened + 1
        elseif old[id] then -- closed again on the host (module removed)
          pcall(function() c:SetHiddenInGame(false, false) end); pcall(function() c:SetCollisionEnabled(3) end)
        end
      end
      hidden_now[k] = set
      pending_vis[k] = nil
    end
  end
  if opened > 0 then log("paint: hid " .. opened .. " connection pieces (open passages)") end
  if done > 0 then log("paint: coloured " .. done .. " modules (" .. mids .. " new materials, " .. missing .. " slots not found)") end
end

local function guest_pad(log)
  for _, w in ipairs(FindAllOf("MissionPadWidget_C") or {}) do
    if valid(w) and safe(function() return w.IsColoringModulePossible end) == false then
      pcall(function() w.IsColoringModulePossible = true end)
      pcall(function() w.BTN_PDAColorModule:SetTerminalButtonEnabled(true) end)
    end
  end
end

local function preset_str(p)
  return safe(function() return p.WallColorId .. "," .. p.FloorColorId .. "," .. p.GuidanceColorId .. "," .. p.HullColorId end)
end

local PAD = "/Game/EdenAlpha1/Blueprints/HUD/MultiTool/MissionPadWidget.MissionPadWidget_C:"
local function hook_pad(log)
  local ok = pcall(function()
    -- "paint the module" button: the whole preset
    RegisterHook(PAD .. "ColorModuleWithPreset", function(ctx, whole)
      if _G.COOP_ROLE ~= "client" or safe(function() return whole:get() end) ~= false then return end
      GT_delay(1, function()
        local gi = FindFirstOf("Genesis_GameInstance_C")
        local ps = valid(gi) and preset_str(safe(function() return gi.ModuleColorPreset end))
        if ps then package.loaded["channel"].to_host(log, "paintm|" .. ps) end
        return true
      end)
    end)
    -- a colour swatch: the game paints one part of the module at once (0 guidance, 1 wall, 2 floor)
    -- parameters in this order (test: red swatch of the first row gave 8, 0)
    RegisterHook(PAD .. "SetSelectedColor", function(ctx, cid, idx)
      if _G.COOP_ROLE ~= "client" then return end
      local i, c = safe(function() return idx:get() end), safe(function() return cid:get() end)
      if i and c then GT_delay(1, function() package.loaded["channel"].to_host(log, "paintp|" .. i .. "|" .. c); return true end) end
    end)
  end)
  -- v76: the guest working at a workstation (hold E) runs locally; the host does it again on its own copy,
  -- where production is real
  local POI = "/Game/EdenAlpha1/Blueprints/Ai/POI/AI_PoiWork_Player.AI_PoiWork_Player_C:"
  local okw = pcall(function()
    for fn, on in pairs({ PlayerWorksOnWorkstation = "1", PlayerStopsWorking = "0" }) do
      RegisterHook(POI .. fn, function(ctx)
        if _G.COOP_ROLE ~= "client" then return end
        local p = ctx:get()
        local k = valid(p) and key_of(p:K2_GetActorLocation())
        if k then GT_delay(1, function() package.loaded["channel"].to_host(log, "wsw|" .. k .. "|" .. on); return true end) end
      end)
    end
  end)
  -- v77: tractor beam target / stop chosen at the guest's terminal, done by the host's builder. Only while the
  -- guest's tractor beam terminal is in use (the builder also calls these itself on hyperjump and state changes).
  local TB = "/Game/EdenAlpha1/Blueprints/Builder/BP_TractorBeamBuilder.BP_TractorBeamBuilder_C:"
  local function at_terminal()
    for _, w in ipairs(FindAllOf("TractorBeamTerminal_C") or {}) do
      if valid(w) and safe(function() return w.IsScreenWidgetFocused end) == true then return true end
    end
    return false
  end
  local okt = pcall(function()
    RegisterHook(TB .. "SetTractorBeamTargetPlanet", function(ctx, idx)
      if _G.COOP_ROLE ~= "client" then return end
      local i = safe(function() return idx:get() end)
      if not (i and at_terminal()) then return end
      GT_delay(1, function()
        -- the guest's galaxy is its own (not synced yet): send where its ship is and whether its pick is debris,
        -- and the host refuses when that does not match its own galaxy
        local gs = FindFirstOf("Genesis_GameState_C")
        local pos = safe(function() return gs.GalaxyShipPosition.X .. "," .. gs.GalaxyShipPosition.Y end) or "?"
        local s, id, info = {}, {}, {}
        pcall(function() FindFirstOf("BP_TractorBeamBuilder_C"):CheckIfBeamingIsPossible(i, s, id, info) end)
        package.loaded["channel"].to_host(log, "tb|" .. i .. "|" .. pos .. "|" .. tostring(info.IsDebris == true))
        return true
      end)
    end)
    RegisterHook(TB .. "DeactivateTractorBeam", function(ctx)
      if _G.COOP_ROLE ~= "client" or not at_terminal() then return end
      GT_delay(1, function() package.loaded["channel"].to_host(log, "tb|off"); return true end)
    end)
  end)
  -- v111: hyperjump (HYPERVOYAGE) and its abort chosen at the guest's galaxy terminal, done by the host's bridge
  -- builder. The guest's own call still runs locally; the host's replicated EngineStatus and storage win.
  local BR = "/Game/EdenAlpha1/Blueprints/Builder/BP_bridgeBuilder.BP_bridgeBuilder_C:"
  local function at_galaxy()
    for _, w in ipairs(FindAllOf("GalaxyTerminal_C") or {}) do
      if valid(w) and safe(function() return w.IsScreenWidgetFocused end) == true then return true end
    end
    return false
  end
  local okh = pcall(function()
    RegisterHook(BR .. "CheckAndInitiateSpaceTravel", function(ctx, mode, pos)
      if _G.COOP_ROLE ~= "client" then return end
      local x = safe(function() return pos:get().X end)
      local y = safe(function() return pos:get().Y end)
      if not (x and y and at_galaxy()) then return end
      GT_delay(1, function() package.loaded["channel"].to_host(log, "hj|" .. x .. "|" .. y); return true end)
    end)
    RegisterHook(BR .. "AbortSpaceTravelCountdown", function(ctx)
      if _G.COOP_ROLE ~= "client" or not at_galaxy() then return end
      GT_delay(1, function() package.loaded["channel"].to_host(log, "hj|abort"); return true end)
    end)
  end)
  log("paint: guest hooks ColorModuleWithPreset, SetSelectedColor -> " .. tostring(ok) .. ", workstation use -> " .. tostring(okw) .. ", tractor beam -> " .. tostring(okt) .. ", hyperjump -> " .. tostring(okh))
  return ok
end

local PART = { [0] = "GuidanceColorId", [1] = "WallColorId", [2] = "FloorColorId" }
function M.paint_module_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local n = {}
    for v in body:gmatch("%-?%d+") do n[#n + 1] = tonumber(v) end
    local pawn = valid(sender) and safe(function() return sender.Pawn end)
    local st = valid(pawn) and safe(function() return pawn.CurrentStructure end)
    -- CurrentStructure is set by the module's reverb overlap for player 0 only; for the guest's pawn look
    -- for the module whose ModuleReverbCollision overlaps it
    if valid(pawn) and not valid(st) then
      for _, m in ipairs(FindAllOf("BP_STRUCTURE_CLASS_C") or {}) do
        if valid(m) and safe(function() return m.ModuleReverbCollision:IsOverlappingActor(pawn) end) == true then st = m; break end
      end
    end
    if not valid(st) then log("paint: guest asked to paint its module, but its pawn is in no module on the host"); return end
    local cs = safe(function() return st.ColorSchema end)
    local sc
    if body:sub(1, 7) == "paintm|" and #n >= 4 then
      sc = { WallColorId = n[1], FloorColorId = n[2], GuidanceColorId = n[3], HullColorId = n[4] }
    elseif body:sub(1, 7) == "paintp|" and #n >= 2 and PART[n[1]] and cs then
      sc = { WallColorId = cs.WallColorId, FloorColorId = cs.FloorColorId, GuidanceColorId = cs.GuidanceColorId, HullColorId = cs.HullColorId }
      sc[PART[n[1]]] = n[2]
    end
    if not sc then log("paint: bad request " .. body); return end
    local ok, err = pcall(function() pawn:AttemptToColorizeAModule(st, sc, false) end)
    log("paint: painted " .. nm(st) .. " for the guest (" .. body .. ") -> " .. tostring(ok and "ok" or err))
  end)
end

function M.work_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local k, on = body:match("^wsw|([^|]+)|([01])$")
    if not k then log("paint: bad request " .. body); return end
    for _, p in ipairs(FindAllOf("AI_PoiWork_Player_C") or {}) do
      if valid(p) and key_of(p:K2_GetActorLocation()) == k then
        local ok, err = pcall(function()
          if on == "1" then
            if p.IsOccupyed then p:ForceCrewToUnoccupyPOI() end
            p:PlayerWorksOnWorkstation()
          else
            p:PlayerStopsWorking()
          end
        end)
        log("paint: guest " .. (on == "1" and "works on " or "stops working on ") .. nm(p) .. " -> " .. tostring(ok and "ok" or err))
        return
      end
    end
    log("paint: no workstation at " .. k .. " for the guest")
  end)
end

function M.beam_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local arg, pos, debris = body:match("^tb|([^|]+)|?([^|]*)|?(.*)$")
    local b = FindFirstOf("BP_TractorBeamBuilder_C")
    if not (arg and valid(b)) then log("paint: no tractor beam for the guest (" .. body .. ")"); return end
    if arg ~= "off" then
      local gs = FindFirstOf("Genesis_GameState_C")
      local mine = safe(function() return gs.GalaxyShipPosition.X .. "," .. gs.GalaxyShipPosition.Y end)
      local s, id, info = {}, {}, {}
      pcall(function() b:CheckIfBeamingIsPossible(tonumber(arg), s, id, info) end)
      if pos ~= mine or debris ~= tostring(info.IsDebris == true) then
        log("paint: tractor beam target " .. arg .. " refused: the guest's galaxy differs (its ship at " .. pos .. ", here " .. tostring(mine) .. ")")
        return
      end
    end
    local ok, err = pcall(function()
      if arg == "off" then b:DeactivateTractorBeam() else b:SetTractorBeamTargetPlanet(tonumber(arg), {}) end
    end)
    log("paint: tractor beam " .. arg .. " for the guest -> " .. tostring(ok and "ok" or err) .. ", active=" .. tostring(safe(function() return b.IsBeamActivated end)))
  end)
end

-- v111 (host): the guest's HYPERVOYAGE / abort, done with the host's bridge builder
function M.jump_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local b = FindFirstOf("BP_bridgeBuilder_C")
    if not valid(b) then log("paint: no bridge for the guest's hyperjump"); return end
    local x, y = body:match("^hj|(%-?%d+)|(%-?%d+)$")
    local ok, err = pcall(function()
      if body == "hj|abort" then b:AbortSpaceTravelCountdown() else b:CheckAndInitiateSpaceTravel(1, { X = tonumber(x), Y = tonumber(y) }) end
    end)
    log("paint: hyperjump " .. body:sub(4) .. " for the guest -> " .. tostring(ok and "ok" or err) .. ", engine status " .. tostring(safe(function() return b.EngineStatus end)))
  end)
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then ch.handlers["paintm"] = M.paint_module_for_guest; ch.handlers["paintp"] = M.paint_module_for_guest; ch.handlers["wsw"] = M.work_for_guest; ch.handlers["tb"] = M.beam_for_guest; ch.handlers["hj"] = M.jump_for_guest end
  local hooked = false
  GT_loop(300, function()
    if _G.COOP_ROLE ~= "client" then return _G.COOP_ROLE == "host" end
    if not hooked then hooked = hook_pad(log) end
    pcall(guest_pad, log)
    return false
  end)
  GT_loop(2000, function()
    local role = _G.COOP_ROLE
    if role == "host" then pcall(host_tick, log, package.loaded["channel"])
    elseif role == "client" then
      pcall(init_doors, log)
      local okl, errl = pcall(guest_plants, log)
      if not okl then log("paint: plants error " .. tostring(errl)) end
      local okp, errp = pcall(guest_pois, log)
      if not okp then log("paint: workstations error " .. tostring(errp)) end
      local okt, errt = pcall(guest_texts, log)
      if not okt then log("paint: door signs error " .. tostring(errt)) end
      local ok, err = pcall(guest_tick, log)
      if not ok then log("paint: error " .. tostring(err)) end
    end
    return false
  end)
  log("paint: installed")
end
return M
