-- v114: orders from the guest's production terminals (clone lab, alien research, medical research, greenhouse).
-- Each terminal calls Add...ToProduction on its module's builder with one production item; on the guest that only
-- changes the guest's copy. The guest sends "prod|<kind>|<builder location>|cat|id|tier|amount", the host makes the
-- same call on its own builder at that spot (costs paid there), and v75's poi| copies the state back.
local M = {}
local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function key_of(v) return string.format("%d,%d,%d", math.floor(v.X + 0.5), math.floor(v.Y + 0.5), math.floor(v.Z + 0.5)) end

local B = "/Game/EdenAlpha1/Blueprints/Builder/"
-- kind -> class, function, has a Success out value
M.KINDS = {
  clone = { "BP_clonelabBuilder_C", B .. "BP_clonelabBuilder.BP_clonelabBuilder_C:AddCloningItemToProduction", true },
  alien = { "BP_AlienResearchBuilder_C", B .. "BP_AlienResearchBuilder.BP_AlienResearchBuilder_C:AddAlienResearchToProduction", true },
  med = { "BP_MedicalResearchBuilder_C", B .. "BP_MedicalResearchBuilder.BP_MedicalResearchBuilder_C:AddDiseaseResearchItemToProduction", false },
  plant = { "BP_greenhouseBuilder_C", B .. "BP_greenhouseBuilder.BP_greenhouseBuilder_C:AddPlantToProduction", false },
}

-- "prod|kind|x,y,z|cat|id|tier|amount" <-> fields; nil when malformed (the host reads what a client sent)
function M.encode(kind, key, it)
  return string.format("prod|%s|%s|%d|%d|%d|%d", kind, key, it.Category, it.ItemId, it.Tier, it.Amount)
end
function M.decode(body)
  local kind, key, c, i, t, a = body:match("^prod|(%a+)|(%-?%d+,%-?%d+,%-?%d+)|(%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
  if not (kind and M.KINDS[kind]) then return nil end
  c = tonumber(c)
  if c > 255 then return nil end
  return kind, key, { Category = c, ItemId = tonumber(i), Tier = tonumber(t), Amount = tonumber(a) }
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
          local b = ctx:get()
          local it = read_item(item)
          local key = valid(b) and key_of(b:K2_GetActorLocation())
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
    for _, b in ipairs(FindAllOf(spec[1]) or {}) do
      if valid(b) and key_of(b:K2_GetActorLocation()) == key then
        it.Position = { X = 0, Y = 0, Z = 0 }
        local fn = spec[2]:match(":(.+)$")
        local out = {}
        local ok, err = pcall(function() if spec[3] then b[fn](b, it, out) else b[fn](b, it) end end)
        log("prod: " .. kind .. " order for the guest (" .. body .. ") -> " .. tostring(ok and "ok" or err) .. (spec[3] and (" success " .. tostring(out.Success)) or ""))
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
