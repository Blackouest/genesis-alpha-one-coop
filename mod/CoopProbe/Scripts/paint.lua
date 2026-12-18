-- v62: ship colours on the guest.
-- The module actors (ModuleStructure, native, not replicated) exist only on the host. Their SetColorScheme
-- puts MaterialInstanceDynamics on the meshes of the module's level, one per parent material, with a
-- vector parameter "Color". The guest has the same levels (v54) at the same positions but no module
-- actors, so nothing paints them. The host sends, per module, "col|x,y,z|r,g,b=actor.comp:slot,...;..."
-- (read from its own MIDs) when the module's ColorSchema changes; the guest colours the same slots.
-- Painting the whole ship from the guest's PDA works as is: the pawn's AttemptToColorizeAModule runs on the
-- server, and col| brings the result back. shortcut: "paint the module" stays disabled on the guest (the PDA
-- needs the module the player stands in, an actor the guest lacks); only the whole ship can be painted.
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

local function guest_tick(log)
  if next(pending) == nil then return end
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
  if done > 0 then log("paint: coloured " .. done .. " modules (" .. mids .. " new materials, " .. missing .. " slots not found)") end
end

function M.install(log)
  GT_loop(2000, function()
    local role = _G.COOP_ROLE
    if role == "host" then pcall(host_tick, log, package.loaded["channel"])
    elseif role == "client" then
      local ok, err = pcall(guest_tick, log)
      if not ok then log("paint: error " .. tostring(err)) end
    end
    return false
  end)
  log("paint: installed")
end
return M
