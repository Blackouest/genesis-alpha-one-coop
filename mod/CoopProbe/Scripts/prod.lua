-- v114: orders from the guest's production terminals (clone lab, alien research, medical research, greenhouse).
-- Each terminal calls Add...ToProduction on its module's builder with one production item; on the guest that only
-- changes the guest's copy. The guest sends "prod|<kind>|<builder location>|cat|id|tier|amount", the host makes the
-- same call on its own builder at that spot (costs paid there), and v75's poi| copies the state back.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function key_of(v) return string.format("%d,%d,%d", math.floor(v.X + 0.5), math.floor(v.Y + 0.5), math.floor(v.Z + 0.5)) end

local B = "/Game/EdenAlpha1/Blueprints/Builder/"
-- kind -> class, function, has a Success out value, argument ("item", "int" or none), terminal widget that must
-- be in use (for functions the game also calls by itself)
-- v115: workshop, refinery's preferred element, security gate (toggle, auto close)
local TW = "/Game/EdenAlpha1/Blueprints/HUD/TerminalWidgets/"
local SG = "/Game/EdenAlpha1/Blueprints/Structure/RelatedActors/SecurityGate/BP_SecurityGateRelatedActor.BP_SecurityGateRelatedActor_C:"
M.KINDS = {
  clone = { "BP_clonelabBuilder_C", B .. "BP_clonelabBuilder.BP_clonelabBuilder_C:AddCloningItemToProduction", true, "item" },
  alien = { "BP_AlienResearchBuilder_C", B .. "BP_AlienResearchBuilder.BP_AlienResearchBuilder_C:AddAlienResearchToProduction", true, "item" },
  med = { "BP_MedicalResearchBuilder_C", B .. "BP_MedicalResearchBuilder.BP_MedicalResearchBuilder_C:AddDiseaseResearchItemToProduction", false, "item" },
  plant = { "BP_greenhouseBuilder_C", B .. "BP_greenhouseBuilder.BP_greenhouseBuilder_C:AddPlantToProduction", false, "item" },
  work = { "BP_workshopBuilder_C", B .. "BP_workshopBuilder.BP_workshopBuilder_C:AddNewProduction", true, "item" },
  refine = { "BP_refineryBuilder_C", B .. "BP_refineryBuilder.BP_refineryBuilder_C:SetPreferedAutoRefineryElement", false, "int", "RefineryTerminal_C" },
  gate = { "BP_SecurityGateRelatedActor_C", SG .. "ToggleSecurityGate", false, nil, "SecurityGateTerminal_C" },
  gateauto = { "BP_SecurityGateRelatedActor_C", SG .. "ChangeAutoCloseState", false, nil, "SecurityGateTerminal_C" },
  -- v117: a rescued clone released from a tank at the ship assault terminal (hold the release button).
  -- v119: the guest empties its own tank of that number at once (see the hook), so its opening spawns no copy.
  rescue = { "BP_RescueTankClass_C", "/Game/EdenAlpha1/Blueprints/Structure/RelatedActors/RescueTank/BP_RescueTankClass.BP_RescueTankClass_C:ReleaseRescuedClone", false, nil, "ShipAssaultTerminal_C" },
  -- v116: items dumped at the storage and deposit terminals. Hooked on the terminal widgets (only the guest's
  -- screen calls them); the item is the widget's SelectedCategoryItemID, the place its BuilderModule
  dump = { nil, TW .. "StorageTerminal.StorageTerminal_C:RemoveStorageItem", false, "int", nil, "widget" },
  dumpd = { "BP_depositBuilder_C", TW .. "DepositTerminal.DepositTerminal_C:RemoveDepositItem", false, "int", nil, "widget" },
}

-- "prod|kind|x,y,z|<argument>": item "cat|id|tier|amount", int "n", none ""; decode gives nil when malformed
-- (the host reads what a client sent)
function M.encode(kind, key, arg)
  local a = M.KINDS[kind][4]
  local tail = a == "item" and string.format("%d|%d|%d|%d", arg.Category, arg.ItemId, arg.Tier, arg.Amount)
    or a == "int" and string.format("%d", arg) or ""
  return "prod|" .. kind .. "|" .. key .. "|" .. tail
end
function M.decode(body)
  local kind, key, tail = body:match("^prod|(%a+)|(%-?%d+,%-?%d+,%-?%d+)|(.*)$")
  local spec = kind and M.KINDS[kind]
  if not spec then return nil end
  if spec[4] == "item" then
    local c, i, t, a = tail:match("^(%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
    if not c or tonumber(c) > 255 then return nil end
    return kind, key, { Category = tonumber(c), ItemId = tonumber(i), Tier = tonumber(t), Amount = tonumber(a) }
  elseif spec[4] == "int" then
    local n = tail:match("^(%-?%d+)$")
    if not n then return nil end
    return kind, key, tonumber(n)
  end
  if tail ~= "" then return nil end
  return kind, key, true
end

local function terminal_in_use(cls)
  for _, w in ipairs(FindAllOf(cls) or {}) do
    if valid(w) and safe(function() return w.IsScreenWidgetFocused end) == true then return true end
  end
  return false
end

-- the item parameter: a struct object (fields by name) or a flat table
local function read_item(p)
  local s = safe(function() return p:get() end) or p
  local it = {}
  for _, f in ipairs({ "Category", "ItemId", "Tier", "Amount" }) do
    it[f] = tonumber(safe(function() return s[f] end))
    if not it[f] then return nil end
  end
  return it
end

-- hook each kind once its builder class is loaded (a ship may lack some modules: those stay unhooked)
M.hooked = {}
local function hook_guest(log)
  for kind, spec in pairs(M.KINDS) do
    if not M.hooked[kind] and StaticFindObject(spec[2]:match("^(.-):")) then
      M.hooked[kind] = true
      local ok = pcall(function()
        RegisterHook(spec[2], function(ctx, item)
          if _G.COOP_ROLE ~= "client" then return end
          if kind == "rescue" then
            -- v119: the tank's opening ends in SpawnRescuedClone, which reads the guest's own game instance: a clone
            -- in its own save's tank of that number would come out as a ghost copy. The real one comes from the host.
            local idx = tonumber(safe(function() return ctx:get().RescueTankIndex end))
            if idx then GT_delay(1, function()
              local gi = FindFirstOf("Genesis_GameInstance_C")
              local ok = valid(gi) and pcall(function() gi:SetRescueTankEmpty(idx) end)
              log("prod: guest's own rescue tank " .. idx .. " emptied -> " .. tostring(ok))
              return true
            end) end
          end
          if spec[5] and not terminal_in_use(spec[5]) then return end
          local b, it = ctx:get(), nil
          if spec[6] == "widget" then
            -- RemovedItem false: nothing was there to dump
            if safe(function() return item:get() end) ~= true then return end
            it = tonumber(safe(function() return b.SelectedCategoryItemID end))
            b = spec[1] and safe(function() return b.BuilderModule end)
            if not spec[1] then b = "0,0,0" end
          else
            it = spec[4] == "item" and read_item(item) or spec[4] == "int" and tonumber(safe(function() return item:get() end)) or true
          end
          local key = b == "0,0,0" and b or (valid(b) and key_of(b:K2_GetActorLocation()))
          if not (it and key) then return end
          GT_delay(1, function()
            local msg = M.encode(kind, key, it)
            log("prod: guest order " .. msg)
            package.loaded["channel"].to_host(log, msg)
            return true
          end)
        end)
      end)
      log("prod: guest hook " .. kind .. " -> " .. tostring(ok))
    end
  end
end

function M.order_for_guest(log, sender, body)
  ExecuteInGameThread(function()
    local kind, key, it = M.decode(body)
    if not kind then log("prod: bad request " .. body); return end
    local spec = M.KINDS[kind]
    if kind == "dump" then
      local gs = FindFirstOf("Genesis_GameState_C")
      local out = {}
      local ok, err = pcall(function() gs:RemoveOneItemFromStorage(it, out) end)
      log("prod: dumped storage item " .. it .. " for the guest -> " .. tostring(ok and out.RemoveSuccessed or err))
      return
    end
    for _, b in ipairs(FindAllOf(spec[1]) or {}) do
      if valid(b) and key_of(b:K2_GetActorLocation()) == key then
        local fn = spec[2]:match(":(.+)$")
        local out = {}
        local ok, err = pcall(function()
          if kind == "dumpd" then
            -- as the terminal does: reserve one crate of that element, then take it out
            local dc, okr, slot = b.DepositComponent, {}, {}
            dc:ReserveDepositItem(it, okr, slot)
            out.Success = okr.IsSuccess == true
            if out.Success then dc:RemoveDepositItem(it, slot.ReservedSlotID, {}) end
          elseif spec[4] == "item" then
            it.Position = { X = 0, Y = 0, Z = 0 }
            if spec[3] then b[fn](b, it, out) else b[fn](b, it) end
          elseif spec[4] == "int" then b[fn](b, it)
          else b[fn](b) end
        end)
        log("prod: " .. kind .. " order for the guest (" .. body .. ") -> " .. tostring(ok and "ok" or err) .. ((spec[3] or kind == "dumpd") and (" success " .. tostring(out.Success)) or ""))
        return
      end
    end
    log("prod: no " .. kind .. " builder at " .. key .. " for the guest")
  end)
end

function M.install(log)
  local ch = package.loaded["channel"]
  if ch and ch.handlers then ch.handlers["prod"] = M.order_for_guest end
  -- the builders' classes load with the ship's levels
  GT_loop(2000, function()
    if _G.COOP_ROLE == "client" then hook_guest(log) end
    return false
  end)
  log("prod: installed")
end

return M
