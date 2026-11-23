-- Keystone: dependency/capability resolver. Pure Lua (no WoW API) -> unit-testable.
--
-- Input:
--   nodes = { {
--     id, kind = "plugin"|"adapter", title, version, api,
--     provides = { {name, spec=version} }, requires = { {name, spec=range} }, optional = {...},
--     conflicts = { {kind="addon"|"plugin", target} }, priority, flavors = {flavor=true}|nil,
--     essential, enabled (policy; false = user disabled), available (false = cannot run),
--     unavailableReason, unavailableState ("inactive" default | "blocked" | "failed" | "errored"),
--     manifestErrors = {...}, target = { addon, installed, loaded } (adapters)
--   } }
--   pins = { [cap] = nodeId }, contracts = { [cap] = { exclusive = bool } },
--   coreVersion = "1.0.0", flavor = "classic", safeMode = bool,
--   loadedAddons = { [name] = true }, enabledAddons = { [name] = true },
--   knownConflicts = { { kind = "exclusive"|"overlap", addons = {...}, capability, note } }
--
-- Output (plan):
--   order = { ids to run, dependencies first }
--   nodes = { [id] = { state, reason, fix } }  -- state: active|disabled|inactive|blocked|suppressed|failed|errored|reload
--   providers = { [cap] = { primary = id, all = { ids } } }
--   deps = { [id] = { provider ids } }
--   reloadActions = { { op = "enable"|"disable", addon, reason } }
--   issues = { { kind, text, addons, capability, keep, fix } }
local _, ns = ...
local Util, Semver = ns.Util, ns.Semver
local Resolver = {}
ns.Resolver = Resolver

local ipairs, pairs, sort, insert, concat = ipairs, pairs, table.sort, table.insert, table.concat

local function label(n) return n.title or n.id end

local function capLabel(name, spec) return spec and (name .. "@" .. spec) or name end

function Resolver.Resolve(input)
  local plan = { order = {}, nodes = {}, providers = {}, deps = {}, reloadActions = {}, issues = {} }
  local byId, active = {}, {}
  local pins = input.pins or {}
  local contracts = input.contracts or {}

  local function set(id, state, reason, fix)
    plan.nodes[id] = { state = state, reason = reason, fix = fix }
  end
  local function deactivate(id, state, reason, fix)
    active[id] = nil
    set(id, state, reason, fix)
  end
  local function addReload(op, addon, reason)
    for _, a in ipairs(plan.reloadActions) do
      if a.addon == addon then a.op, a.reason = op, reason return end
    end
    insert(plan.reloadActions, { op = op, addon = addon, reason = reason })
  end

  -- 1. Eligibility ---------------------------------------------------------
  for _, n in ipairs(input.nodes or {}) do
    if byId[n.id] then
      set(n.id, "failed", "Duplicate id: also declared by " .. (byId[n.id].addon or byId[n.id].id))
      active[n.id] = nil
    else
      byId[n.id] = n
      if n.manifestErrors and #n.manifestErrors > 0 then
        set(n.id, "failed", "Manifest error: " .. concat(n.manifestErrors, "; "))
      elseif input.safeMode and not n.essential then
        set(n.id, "disabled", "Safe mode: only essential plugins run", "/ks safe off")
      elseif n.enabled == false then
        set(n.id, "disabled", "Disabled by you", "/ks enable " .. n.id)
      elseif n.flavors and not n.flavors[input.flavor or "unknown"] then
        set(n.id, "blocked", "Not made for this client (" .. tostring(input.flavor) .. ")")
      elseif n.api and not Semver.Satisfies(input.coreVersion or "0", n.api) then
        set(n.id, "blocked", "Needs Keystone API " .. n.api .. ", this core is " .. tostring(input.coreVersion),
          "Update Keystone or install a matching version of " .. label(n))
      elseif n.available == false then
        set(n.id, n.unavailableState or "inactive", n.unavailableReason or "Not available")
      else
        active[n.id] = n
        set(n.id, "active")
      end
    end
  end

  -- 2. Declared conflicts ---------------------------------------------------
  for _, id in ipairs(Util.SortedKeys(active)) do
    local n = active[id]
    if n then
      for _, c in ipairs(n.conflicts or {}) do
        if c.kind == "addon" and input.loadedAddons and input.loadedAddons[c.target] then
          deactivate(id, "blocked", "Conflicts with addon " .. c.target, "Disable " .. c.target .. " or this plugin")
          break
        elseif c.kind == "plugin" and active[c.target] and c.target ~= id then
          local other = active[c.target]
          local np, op = n.priority or 50, other.priority or 50
          local loser, winner
          if np ~= op then
            if np > op then loser, winner = other, n else loser, winner = n, other end
          else
            if n.id < other.id then loser, winner = other, n else loser, winner = n, other end
          end
          deactivate(loser.id, "suppressed", "Conflicts with " .. label(winner) .. " (which has priority)",
            "/ks disable " .. winner.id)
          if loser == n then break end
        end
      end
    end
  end

  -- 3. Exclusive capability selection -----------------------------------------
  local candidates = {}
  for _, id in ipairs(Util.SortedKeys(active)) do
    for _, p in ipairs(active[id].provides or {}) do
      candidates[p.name] = candidates[p.name] or {}
      insert(candidates[p.name], active[id])
    end
  end
  for _, cap in ipairs(Util.SortedKeys(candidates)) do
    local contract = contracts[cap]
    if contract and contract.exclusive then
      local list = {}
      for _, n in ipairs(candidates[cap]) do if active[n.id] then list[#list + 1] = n end end
      if #list > 1 then
        local pin = pins[cap]
        sort(list, function(a, b)
          if a == b then return false end
          if a.id == pin then return true end
          if b.id == pin then return false end
          local ap, bp = a.priority or 50, b.priority or 50
          if ap ~= bp then return ap > bp end
          return a.id < b.id
        end)
        local winner = list[1]
        local why = (pin == winner.id) and "your pin" or "higher priority"
        for i = 2, #list do
          deactivate(list[i].id, "suppressed",
            cap .. " is provided by " .. label(winner) .. " (" .. why .. ")",
            "/ks pin " .. cap .. " " .. list[i].id)
        end
      end
    end
  end

  -- 3b. Pins that point at an adapter whose addon is installed but not loaded -> reload plan
  for _, cap in ipairs(Util.SortedKeys(pins)) do
    local pinId = pins[cap]
    local pn, st = byId[pinId], plan.nodes[pinId]
    if pn and st and st.state == "inactive" and pn.target and pn.target.installed and not pn.target.loaded then
      addReload("enable", pn.target.addon, "Pinned provider of " .. cap)
      set(pinId, "reload", "Will provide " .. cap .. " after reload")
      for _, other in ipairs(input.nodes or {}) do
        if other.id ~= pinId and other.target and other.target.loaded then
          for _, p in ipairs(other.provides or {}) do
            if p.name == cap then
              addReload("disable", other.target.addon, "Replaced by " .. pn.target.addon .. " for " .. cap)
              if plan.nodes[other.id] and plan.nodes[other.id].state == "active" then
                plan.nodes[other.id].reason = "Will be disabled for this character after reload"
              end
            end
          end
        end
      end
    end
  end

  -- 4. Requirements + cycles (fixpoint) ----------------------------------------
  local function providedMap()
    local provided = {}
    for id, n in pairs(active) do
      for _, p in ipairs(n.provides or {}) do
        provided[p.name] = provided[p.name] or {}
        insert(provided[p.name], { id = id, version = p.spec or "1" })
      end
    end
    for _, list in pairs(provided) do sort(list, function(a, b) return a.id < b.id end) end
    return provided
  end

  -- Hard edges (requires) always; optional edges only when includeOptional is set.
  local function depsOf(n, provided, includeOptional)
    local out, seen = {}, {}
    local groups = includeOptional and { n.requires or {}, n.optional or {} } or { n.requires or {} }
    for _, group in ipairs(groups) do
      for _, r in ipairs(group) do
        for _, pv in ipairs(provided[r.name] or {}) do
          if pv.id ~= n.id and not seen[pv.id] and Semver.Satisfies(pv.version, r.spec) then
            seen[pv.id] = true
            out[#out + 1] = pv.id
          end
        end
      end
    end
    sort(out)
    return out
  end

  -- Tarjan SCC over active nodes (hard requirements only); returns list of cycles (each a list of ids).
  local function findCycles(provided)
    local index, low, onStack, stack, cycles, counter = {}, {}, {}, {}, {}, 0
    local edges = {}
    for id, n in pairs(active) do edges[id] = depsOf(n, provided, false) end
    local function strong(v)
      counter = counter + 1
      index[v], low[v] = counter, counter
      stack[#stack + 1] = v
      onStack[v] = true
      for _, w in ipairs(edges[v] or {}) do
        if active[w] then
          if not index[w] then
            strong(w)
            if low[w] < low[v] then low[v] = low[w] end
          elseif onStack[w] and index[w] < low[v] then
            low[v] = index[w]
          end
        end
      end
      if low[v] == index[v] then
        local comp = {}
        repeat
          local w = stack[#stack]
          stack[#stack] = nil
          onStack[w] = nil
          comp[#comp + 1] = w
        until w == v
        if #comp > 1 then sort(comp) cycles[#cycles + 1] = comp end
      end
    end
    for _, id in ipairs(Util.SortedKeys(active)) do
      if not index[id] then strong(id) end
    end
    return cycles
  end

  local guard = 0
  local changed = true
  while changed and guard < 100 do
    guard = guard + 1
    changed = false
    local provided = providedMap()
    for _, id in ipairs(Util.SortedKeys(active)) do
      local n = active[id]
      if n then
        for _, r in ipairs(n.requires or {}) do
          local ok, found = false, {}
          for _, pv in ipairs(provided[r.name] or {}) do
            if pv.id ~= id then
              if Semver.Satisfies(pv.version, r.spec) then ok = true break end
              found[#found + 1] = pv.id .. " (@" .. pv.version .. ")"
            end
          end
          if not ok then
            local reason, fix
            if #found == 0 then
              reason = "Requires " .. capLabel(r.name, r.spec) .. ": nothing provides it"
              fix = "Enable or install a provider of " .. r.name
            else
              reason = "Requires " .. capLabel(r.name, r.spec) .. "; available: " .. concat(found, ", ")
              fix = "Update the provider, or install a version of " .. label(n) .. " that accepts it"
            end
            deactivate(id, "blocked", reason, fix)
            changed = true
            break
          end
        end
      end
    end
    if not changed then
      for _, cycle in ipairs(findCycles(providedMap())) do
        local path = concat(cycle, " -> ") .. " -> " .. cycle[1]
        for _, id in ipairs(cycle) do
          deactivate(id, "blocked", "Dependency cycle: " .. path, "Remove one of the requirements in the cycle")
        end
        changed = true
      end
    end
  end

  -- 5. Providers, dependencies, order --------------------------------------------
  local provided = providedMap()
  for cap, list in pairs(provided) do
    local all = {}
    for _, pv in ipairs(list) do all[#all + 1] = pv.id end
    local primary = all[1]
    if pins[cap] and active[pins[cap]] then
      primary = pins[cap]
    else
      local best
      for _, id in ipairs(all) do
        local n = active[id]
        if not best or (n.priority or 50) > (active[best].priority or 50) then best = id end
      end
      primary = best
    end
    plan.providers[cap] = { primary = primary, all = all }
  end

  -- Kahn's topological sort. Optional edges are honoured for ordering unless they would form
  -- a loop (hard cycles were already blocked above); then ordering falls back to hard edges only.
  local function topo(includeOptional)
    local order, deps, indegree, dependents = {}, {}, {}, {}
    for id, n in pairs(active) do
      local d = depsOf(n, provided, includeOptional)
      deps[id] = d
      indegree[id] = #d
      for _, dep in ipairs(d) do
        dependents[dep] = dependents[dep] or {}
        insert(dependents[dep], id)
      end
    end
    local ready = {}
    for id, deg in pairs(indegree) do if deg == 0 then ready[#ready + 1] = id end end
    sort(ready)
    while #ready > 0 do
      local id = table.remove(ready, 1)
      order[#order + 1] = id
      for _, dep in ipairs(dependents[id] or {}) do
        indegree[dep] = indegree[dep] - 1
        if indegree[dep] == 0 then ready[#ready + 1] = dep end
      end
      sort(ready)
    end
    return order, deps
  end
  local activeCount = Util.Count(active)
  plan.order, plan.deps = topo(true)
  if #plan.order < activeCount then plan.order, plan.deps = topo(false) end

  -- 6. Known conflicts between third-party addons -----------------------------------
  for _, kc in ipairs(input.knownConflicts or {}) do
    local pool = kc.kind == "exclusive" and input.loadedAddons or input.enabledAddons
    local present = {}
    for _, a in ipairs(kc.addons or {}) do
      if pool and pool[a] then present[#present + 1] = a end
    end
    if #present > 1 then
      local issue = { kind = kc.kind, addons = present, capability = kc.capability, text = kc.note }
      if kc.capability and plan.providers[kc.capability] then
        local winner = byId[plan.providers[kc.capability].primary]
        if winner and winner.target then issue.keep = winner.target.addon end
      end
      if issue.keep then
        issue.fix = {}
        for _, a in ipairs(present) do
          if a ~= issue.keep then insert(issue.fix, { op = "disable", addon = a, reason = "Keep " .. issue.keep .. " for " .. kc.capability }) end
        end
      end
      insert(plan.issues, issue)
    end
  end

  return plan
end
