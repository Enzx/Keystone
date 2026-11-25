-- Keystone: time-sliced jobs, the host's way to run long work without freezing the game. A job is a coroutine
-- resumed a little every frame; all running jobs share one budget per frame (Jobs.budget, in ms) and take turns.
-- A plugin reaches for ctx:Job when a piece of work could take more than a frame's budget at once: scanning the
-- bags or the quest log, building a long list, parsing an import string.
-- Inside the job, call job:Check() regularly (between the items of a loop): it yields when the frame's budget is
-- used up, and the job carries on next frame. Never call it inside pcall: a coroutine cannot yield across pcall in
-- Lua 5.1. An error ends the job and counts against the plugin like any other error.
-- Jobs belong to the plugin's ctx: disabling the plugin cancels them, and a cancelled job is never resumed.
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
  -- Removed first, then appended: in one assignment the index #list + 1 is taken before the remove, which leaves
  -- a hole and loses a job.
  if #self.list > 1 then
    local first = table.remove(self.list, 1)
    self.list[#self.list + 1] = first
  end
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

-- Jobs of ctx still to run (cancelled ones wait in the list until the next Step drops them).
function Jobs:Count(ctx)
  local n = 0
  for _, job in ipairs(self.list) do
    if job.ctx == ctx and not job.cancelled then n = n + 1 end
  end
  return n
end

driver:SetScript("OnUpdate", function() Jobs:Step() end)
