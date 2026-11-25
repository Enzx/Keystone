-- Keystone: time-sliced coroutine jobs (shared per-frame budget), so heavy work never freezes the game.
-- Inside a job call job:Check() regularly; it yields when the frame's budget is used up.
-- Do not call job:Check() inside pcall (a coroutine cannot yield across pcall in Lua 5.1).
local _, ns = ...
local Guard = ns.Guard
local Jobs = { list = {}, budget = 3, sliceStart = 0 }
ns.Jobs = Jobs

local debugprofilestop, coroutine = debugprofilestop, coroutine

local driver = CreateFrame("Frame")
driver:Hide()

local JobMethods = {}
JobMethods.__index = JobMethods
function JobMethods:Check()
  if debugprofilestop() - Jobs.sliceStart > Jobs.budget then coroutine.yield() end
end
function JobMethods:SetProgress(p, text)
  self.progress = p
  self.text = text
  if self.onProgress then Guard:Call(self.ctx, "job progress", self.onProgress, self, p, text) end
end
function JobMethods:Cancel() self.cancelled = true end

function Jobs:Start(ctx, fn, opts)
  opts = opts or {}
  local job = setmetatable({
    ctx = ctx, co = coroutine.create(fn), progress = 0, label = opts.label or "job",
    onDone = opts.onDone, onProgress = opts.onProgress, started = debugprofilestop(),
  }, JobMethods)
  self.list[#self.list + 1] = job
  driver:Show()
  return job
end

function Jobs:Step()
  self.sliceStart = debugprofilestop()
  -- Round robin: the job resumed first gets the most of the budget, so a different job goes first each frame.
  if #self.list > 1 then self.list[#self.list + 1] = table.remove(self.list, 1) end
  local i = 1
  while i <= #self.list and debugprofilestop() - self.sliceStart < self.budget do
    local job = self.list[i]
    if job.cancelled or (job.ctx and job.ctx.active == false) then
      table.remove(self.list, i)
    else
      local ok, err = coroutine.resume(job.co, job)
      if not ok then
        table.remove(self.list, i)
        Guard:Fail(job.ctx, job.label, { msg = tostring(err), stack = debugstack and debugstack(job.co) or "" })
      elseif coroutine.status(job.co) == "dead" then
        table.remove(self.list, i)
        job.elapsed = debugprofilestop() - job.started
        if job.onDone then Guard:Call(job.ctx, job.label .. " done", job.onDone, job) end
      else
        i = i + 1
      end
    end
  end
  if #self.list == 0 then driver:Hide() end
end

function Jobs:CancelAll(ctx)
  for _, job in ipairs(self.list) do
    if job.ctx == ctx then job.cancelled = true end
  end
end

driver:SetScript("OnUpdate", function() Jobs:Step() end)
