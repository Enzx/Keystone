-- Offline-only: every Keystone* TOC in the AddOns folder read the way the game hands its fields to the host
-- (GetAddOnMetadata), through the real Manifest.Build, so a field the resolver can't read fails here and not only in
-- tools/validate_toc.py. Also X-Keystone-Slash, the /ks word a plugin's page opens with.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""

-- The AddOns folder's Keystone* folders, sorted.
local function keystoneFolders()
  local dir = root == "" and "." or root:gsub("[/\\]$", "")
  local cmd
  if package.config:sub(1, 1) == "\\" then cmd = 'dir /b /ad "' .. dir:gsub("/", "\\") .. '"'
  else cmd = 'ls -1 "' .. dir .. '"' end
  local out = {}
  local p = io.popen(cmd)
  if not p then return out end
  for line in p:lines() do
    line = line:gsub("\r$", "")
    if line:match("^Keystone") then out[#out + 1] = line end
  end
  p:close()
  table.sort(out)
  return out
end

-- A TOC's ## fields, as GetAddOnMetadata gives them (nil for a field that isn't there).
local function tocFields(folder)
  local fh = io.open(root .. folder .. "/" .. folder .. ".toc", "r")
  if not fh then return nil end
  local meta = {}
  for line in fh:lines() do
    local key, value = line:gsub("\r$", ""):match("^##%s*([%w%-_]+)%s*:%s*(.-)%s*$")
    if key then meta[key] = value end
  end
  fh:close()
  return meta
end

local function build(ns, name, meta)
  return ns.Manifest.Build(name, function(field)
    local v = meta[ns.Manifest.PREFIX .. field]
    if v == "" then return nil end
    return v
  end, meta.Version)
end

KeystoneSpec("TOCs: every Keystone TOC reads as a manifest", function(T, ns)
  local folders = keystoneFolders()
  T.ok(#folders >= 10, "found the Keystone folders (" .. #folders .. ")")
  local ids, slashes = {}, {}
  for _, folder in ipairs(folders) do
    local meta = tocFields(folder)
    if meta then
      local m = build(ns, folder, meta)
      T.ok(m ~= nil, folder .. ": has X-Keystone-Id or X-Keystone-Role")
      if m then
        T.eq(m.errors, {}, folder .. ": no manifest errors")
        T.ok(ns.Manifest.ROLES[m.role], folder .. ": a known role")
        if m.role == "plugin" then
          T.ok(meta["X-Keystone-Id"] ~= nil, folder .. ": a plugin names its id")
          T.eq(ids[m.id], nil, folder .. ": its id " .. m.id .. " is its own")
          ids[m.id] = folder
          T.ok(meta.LoadOnDemand == "1", folder .. ": plugins load on demand")
        end
        if m.slash then
          T.eq(slashes[m.slash], nil, folder .. ": /ks " .. m.slash .. " is its own")
          slashes[m.slash] = folder
        end
      end
    end
  end
end)

KeystoneSpec("TOCs: X-Keystone-Slash", function(T, ns)
  local function m(slash)
    return ns.Manifest.Build("Keystone_Demo", function(field)
      if field == "Id" then return "demo.plugin" end
      if field == "Slash" then return slash end
    end, "1.0.0")
  end
  T.eq(m(nil).slash, nil, "no field: no word")
  T.eq(m(" Bars ").slash, "bars", "one word, lower case")
  T.eq(m("xp-bar").slash, "xp-bar")
  T.eq(m(nil).errors, {})
  local bad = m("two words")
  T.eq(bad.slash, nil)
  T.ok(bad.errors[1] and bad.errors[1]:find("X-Keystone-Slash", 1, true), "a bad word is a manifest error")
end)
