-- galaxy.lua (v78-v79): the host's galaxy copied to the guest.
-- Each window builds its own galaxy (BP_Galaxy in its LoadGame map, random seed) and the ship's position in
-- it (GameState.GalaxyShipPosition) is not replicated, so the guest's tractor beam terminal, sector map and
-- galaxy map showed another place. Regenerating from the host's seed hangs the game; the host instead sends
-- the galaxy's arrays and the guest rewrites its own.
-- v79: generic copy driven by the game's own property definitions (same binary on both sides), so every
-- array below goes the same way: "gxa|field|version|first|total|e1;e2;..." (elements encoded in property
-- order: {..} struct, [..] array, "..." string, numbers, 1/0 bools) and "gxp|x|y" for the ship position.
-- Write nested arrays one element at a time: a Lua table with nested arrays written in one go corrupts memory
-- (crash in UE4SS). Text, object, class, name, map and set properties are skipped (left at their default).
local M = {}

local FIELDS = { "SunSystems", "Hazards", "Merchants", "Rogues", "Transmissions", "SunsystemTransmissions",
  "RegionLevels", "IsExploredField" }
local MAXMSG = 1800

local function safe(f, d) local ok, v = pcall(f); if ok then return v end; return d end
local function valid(o) return o ~= nil and safe(function() return o:IsValid() end, false) end
local function galaxy() local gi = FindFirstOf("Genesis_GameInstance_C"); return valid(gi) and safe(function() return gi.Galaxy end) end

------------------------------------------------------------------ property definitions
local function kind(p) return (p:GetClass():GetFName():ToString():gsub("Property$", "")) end
local SCALAR = { Int = true, Byte = true, Enum = true, Float = true, Bool = true, Str = true, Int64 = true, UInt32 = true, Int16 = true }

-- a struct's fields as { name, kind, sub } (sub = struct fields for Struct, inner field for Array)
local defs = {}
local field_of
local function struct_fields(st)
  local key = st:GetFullName()
  if defs[key] then return defs[key] end
  local t = {}
  defs[key] = t
  st:ForEachProperty(function(p) t[#t + 1] = field_of(p) end)
  return t
end
field_of = function(p)
  local f = { name = p:GetFName():ToString(), kind = kind(p) }
  if f.kind == "Struct" then f.sub = struct_fields(p:GetStruct())
  elseif f.kind == "Array" then f.sub = field_of(p:GetInner()) end
  return f
end

function M.copied(f)
  if f.kind == "Struct" then return true end
  if f.kind == "Array" then return M.copied(f.sub) end
  return SCALAR[f.kind] == true
end

local galaxy_fields
local function top_fields()
  if galaxy_fields then return galaxy_fields end
  local c = StaticFindObject("/Script/Genesis.Galaxy")
  local t = {}
  c:ForEachProperty(function(p) t[p:GetFName():ToString()] = field_of(p) end)
  galaxy_fields = t
  return t
end

------------------------------------------------------------------ encode (host)
local function esc(s) return '"' .. s:gsub('[\\"]', "\\%0"):gsub("\n", "\\n") .. '"' end
local encode
local function encode_struct(v, fields)
  local o = {}
  -- never read a skipped kind: reading text/object fields here crashed the host inside UE4SS
  for _, f in ipairs(fields) do o[#o + 1] = M.copied(f) and encode(v[f.name], f) or "_" end
  return "{" .. table.concat(o, ",") .. "}"
end
encode = function(v, f)
  local k = f.kind
  if k == "Struct" then return encode_struct(v, f.sub) end
  if k == "Array" then
    local o = {}
    -- index access, not ForEach: nested ForEach once mixed up a sun and its planet (PosX read on a Planet)
    for i = 1, v:GetArrayNum() do o[#o + 1] = encode(v[i], f.sub) end
    return "[" .. table.concat(o, ",") .. "]"
  end
  if k == "Bool" then return v and "1" or "0" end
  if k == "Str" then return esc(v:ToString()) end
  if k == "Float" then return string.format("%.9g", v) end
  if SCALAR[k] then return tostring(math.floor(v)) end
  return "_" -- skipped kinds
end
M.encode = encode

------------------------------------------------------------------ decode (guest)
-- parse one encoded value at position i of s; returns value, next position
local function parse(s, i)
  local c = s:sub(i, i)
  if c == "{" or c == "[" then
    local close, t = c == "{" and "}" or "]", {}
    i = i + 1
    if s:sub(i, i) == close then return t, i + 1 end
    while true do
      local v
      v, i = parse(s, i)
      t[#t + 1] = v
      local d = s:sub(i, i)
      i = i + 1
      if d == close then return t, i end
      assert(d == ",", "bad separator at " .. i)
    end
  elseif c == '"' then
    local o, j = {}, i + 1
    while true do
      local ch = s:sub(j, j)
      if ch == "\\" then local n = s:sub(j + 1, j + 1); o[#o + 1] = n == "n" and "\n" or n; j = j + 2
      elseif ch == '"' then return table.concat(o), j + 1
      elseif ch == "" then error("unterminated string")
      else o[#o + 1] = ch; j = j + 1 end
    end
  else
    local tok, j = s:match("^([^,;%]}]*)()", i)
    if tok == "_" then return M.SKIP, j end
    return tonumber(tok), j
  end
end
M.SKIP = {}
M.parse = parse

-- write decoded value v into target[name] (a struct field), element by element
local write_struct, write_array
local function write_field(target, f, v)
  if v == M.SKIP or v == nil then return end
  local k = f.kind
  if k == "Struct" then write_struct(target[f.name], f.sub, v)
  elseif k == "Array" then write_array(target[f.name], f.sub, v)
  elseif k == "Bool" then target[f.name] = v == 1
  elseif k == "Str" then if v ~= "" then target[f.name] = v end -- an empty FString written from Lua reads back wrong
  elseif SCALAR[k] then target[f.name] = v end
end
write_array = function(arr, inner, list)
  arr:Empty()
  for i, v in ipairs(list) do
    if inner.kind == "Struct" then arr[i] = {}; write_struct(arr[i], inner.sub, v)
    elseif inner.kind == "Bool" then arr[i] = v == 1
    elseif SCALAR[inner.kind] and v ~= M.SKIP then arr[i] = v end
  end
end
write_struct = function(target, fields, vals)
  for n, f in ipairs(fields) do write_field(target, f, vals[n]) end
end

------------------------------------------------------------------ host
local sent = {} -- controller name -> field -> encoded elements joined
local version, logged_fields = 0, false
local function host_tick(log)
  local ch = package.loaded["channel"]
  local g = galaxy()
  local gs = FindFirstOf("Genesis_GameState_C")
  if not (ch and valid(g) and valid(gs)) then return end
  local tf = top_fields()
  local enc = {}
  for _, name in ipairs(FIELDS) do
    local f = tf[name]
    local els = {}
    if f and M.copied(f) then
      if not logged_fields then log("galaxy: reading " .. name) end
      local arr = g[name]
      for i = 1, arr:GetArrayNum() do els[#els + 1] = encode(arr[i], f.sub) end
    end
    enc[name] = els
  end
  logged_fields = true
  for _, pc in ipairs(FindAllOf("BP_PlayerController_EdenAlpha_C") or {}) do
    if valid(pc) and not safe(function() return pc:IsLocalController() end, true) then
      local k = safe(function() return pc:GetFName():ToString() end, "?")
      sent[k] = sent[k] or {}
      for _, name in ipairs(FIELDS) do
        local els = enc[name]
        local sig = table.concat(els, ";")
        if sent[k][name] ~= sig then
          version = version + 1
          local first, chunk, size, bytes = 1, {}, 0, 0
          local function flush(upto)
            local ok = ch.to_guest_quiet(pc, "gxa|" .. name .. "|" .. version .. "|" .. first .. "|" .. #els .. "|" .. table.concat(chunk, ";"))
            bytes = bytes + size
            first, chunk, size = upto + 1, {}, 0
            return ok
          end
          local ok = true
          for i, e in ipairs(els) do
            if size > 0 and size + #e > MAXMSG then ok = flush(i - 1) and ok end
            chunk[#chunk + 1] = e; size = size + #e + 1
          end
          if #chunk > 0 or #els == 0 then ok = flush(#els) and ok end
          if ok then sent[k][name] = sig; log("galaxy: -> " .. k .. " " .. name .. " " .. #els .. " (" .. bytes .. " bytes)") end
        end
      end
      local pos = safe(function() return gs.GalaxyShipPosition.X .. "|" .. gs.GalaxyShipPosition.Y end)
      if pos and sent[k].pos ~= pos and ch.to_guest_quiet(pc, "gxp|" .. pos) then sent[k].pos = pos; log("galaxy: -> " .. k .. " ship at " .. pos) end
    end
  end
end

------------------------------------------------------------------ guest
local pending, ship = {}, nil -- field -> { ver, total, got, els }

function M.on_msg(log, body)
  local name, ver, first, total, data = body:match("^gxa|(%w+)|(%d+)|(%d+)|(%d+)|(.*)$")
  if name then
    local p = pending[name]
    if not p or p.ver ~= ver then p = { ver = ver, total = tonumber(total), got = 0, els = {} }; pending[name] = p end
    local i, pos = tonumber(first), 1
    while pos <= #data do
      local ok, v, nxt = pcall(parse, data, pos)
      if not ok then log("galaxy: bad " .. name .. " data: " .. tostring(v)); return end
      if not p.els[i] then p.got = p.got + 1 end
      p.els[i] = v; i = i + 1; pos = nxt + 1 -- skip ';'
    end
    return
  end
  local x, y = body:match("^gxp|(%-?%d+)|(%-?%d+)$")
  if x then ship = { tonumber(x), tonumber(y) } end
end

local function guest_tick(log)
  if ship then
    local gs = FindFirstOf("Genesis_GameState_C")
    if valid(gs) and pcall(function() gs.GalaxyShipPosition.X = ship[1]; gs.GalaxyShipPosition.Y = ship[2] end) then
      log("galaxy: ship at " .. ship[1] .. "," .. ship[2] .. " as on the host"); ship = nil
    end
  end
  local g
  for name, p in pairs(pending) do
    if p.got >= p.total then
      g = g or galaxy()
      if not valid(g) then return end
      local f = top_fields()[name]
      local ok, err = pcall(write_array, g[name], f.sub, p.els)
      log("galaxy: wrote " .. name .. " " .. p.total .. " from the host (" .. g[name]:GetArrayNum() .. " now) -> " .. tostring(ok and "ok" or err))
      pending[name] = nil
    end
  end
end

function M.install(log)
  local t = 0
  GT_loop(1000, function()
    t = t + 1
    if _G.COOP_ROLE == "host" then
      if t % 5 == 0 then local ok, err = pcall(host_tick, log); if not ok then log("galaxy: host error " .. tostring(err)) end end
    elseif _G.COOP_ROLE == "client" then
      local ok, err = pcall(guest_tick, log); if not ok then log("galaxy: guest error " .. tostring(err)) end
    end
    return false
  end)
  log("galaxy: installed")
end

return M
