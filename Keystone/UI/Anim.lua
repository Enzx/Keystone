-- Keystone: one shared tween driver. Its OnUpdate runs only while something animates.
local _, ns = ...
local Anim = { list = {} }
ns.Anim = Anim

local driver = CreateFrame("Frame")
driver:Hide()

local function easeOut(k) return 1 - (1 - k) ^ 3 end

-- A failing setter or onDone ends its tween; the first failure per tween key is logged.
local warned = setmetatable({}, { __mode = "k" })
local function warn(key, err)
  if warned[key] then return end
  warned[key] = true
  if ns.Telemetry then ns.Telemetry:Log("WARN", "core", "tween failed: " .. tostring(err)) end
end

-- Tween a number from -> to over `duration` seconds, calling setter(value) each frame.
-- A new tween with the same key replaces the running one.
function Anim:Tween(key, from, to, duration, setter, onDone)
  if not duration or duration <= 0 or (ns.Theme and ns.Theme:ReducedMotion()) then
    setter(to)
    if onDone then onDone() end
    self.list[key] = nil
    return
  end
  self.list[key] = { from = from, to = to, d = duration, t = 0, set = setter, done = onDone }
  driver:Show()
end

function Anim:Stop(key) self.list[key] = nil end

local finished, finishedKeys = {}, {}
driver:SetScript("OnUpdate", function(_, elapsed)
  for key, tw in pairs(Anim.list) do
    tw.t = tw.t + elapsed
    local k = tw.t / tw.d
    local value = k >= 1 and tw.to or (tw.from + (tw.to - tw.from) * easeOut(k))
    local ok, err = pcall(tw.set, value)
    if not ok then warn(key, err) end
    if k >= 1 or not ok then
      Anim.list[key] = nil
      if ok and tw.done then
        finished[#finished + 1] = tw.done
        finishedKeys[#finished] = key
      end
    end
  end
  for i = 1, #finished do
    local ok, err = pcall(finished[i])
    if not ok then warn(finishedKeys[i], err) end
    finished[i], finishedKeys[i] = nil, nil
  end
  if next(Anim.list) == nil then driver:Hide() end
end)
