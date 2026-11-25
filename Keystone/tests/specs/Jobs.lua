-- Time-sliced jobs (Core/Jobs.lua), driven frame by frame offline: tests/run.lua gives the scheduler a stub driver
-- frame and a clock (ns.TestGame.now, in ms) that only the jobs below move.

-- A job that does `steps` items, each costing `cost` ms, and counts them in ran[name].
local function worker(ns, ran, name, steps, cost)
  return function(job)
    for _ = 1, steps do
      ran[name] = ran[name] + 1
      ns.TestGame.now = ns.TestGame.now + cost
      job:Check()
    end
  end
end

local function driver(ns)
  for _, f in ipairs(ns.TestGame.frames) do
    if f.scripts.OnUpdate then return f end
  end
end

-- One frame: what the game does when it draws one with the driver shown.
local function frame(ns)
  local d = driver(ns)
  if d.shown then d.scripts.OnUpdate(d, 0.016) end
end

KeystoneSpec("Jobs: two jobs share the frame's budget and take turns", function(T, ns)
  local Jobs = ns.Jobs
  Jobs.list = {}
  local ctx = { id = "spec.jobs", active = true }
  local ran, done = { a = 0, b = 0 }, {}
  -- Each item costs 4 ms, more than the 3 ms budget: after one item the frame's budget is gone.
  Jobs:Start(ctx, worker(ns, ran, "a", 2, 4), { label = "a", onDone = function() done[#done + 1] = "a" end })
  Jobs:Start(ctx, worker(ns, ran, "b", 2, 4), { label = "b", onDone = function() done[#done + 1] = "b" end })
  T.ok(driver(ns).shown, "the driver runs while there is work")
  T.eq(Jobs:Count(ctx), 2)
  local seen = {}
  for i = 1, 4 do
    frame(ns)
    seen[i] = ran.a .. "/" .. ran.b
  end
  T.eq(seen, { "0/1", "1/1", "1/2", "2/2" }, "one item per frame: the job that used the budget leaves the rest for the next frame, and the other goes first")
  T.eq(done, {}, "neither has finished its last item's frame yet")
  frame(ns)
  T.eq(done, { "b", "a" }, "both finish; onDone runs once each")
  T.eq(#Jobs.list, 0)
  T.ok(not driver(ns).shown, "the driver stops when no job is left")
end)

KeystoneSpec("Jobs: cheap work shares one frame; a cancelled job is never resumed", function(T, ns)
  local Jobs = ns.Jobs
  Jobs.list = {}
  local ctx, other = { id = "spec.jobs", active = true }, { id = "spec.other", active = true }
  local ran = { a = 0, b = 0, c = 0 }
  -- 1 ms items: job:Check() yields once more than the 3 ms budget is used, so a frame holds four of them.
  local a = Jobs:Start(ctx, worker(ns, ran, "a", 100, 1))
  Jobs:Start(ctx, worker(ns, ran, "b", 100, 1))
  Jobs:Start(other, worker(ns, ran, "c", 100, 1))
  frame(ns)
  T.eq(ran.a + ran.b + ran.c, 4, "one frame does about the budget's worth of work, whoever does it")
  frame(ns)
  frame(ns)
  T.ok(ran.a > 0 and ran.b > 0 and ran.c > 0, "every job got a turn within three frames")
  a:Cancel()
  Jobs:CancelAll(other) -- what disabling a plugin does (Context:Teardown)
  T.eq(Jobs:Count(ctx), 1, "cancelled jobs are not counted")
  T.eq(Jobs:Count(other), 0)
  local before = { a = ran.a, c = ran.c }
  for _ = 1, 5 do frame(ns) end
  T.eq({ a = ran.a, c = ran.c }, before, "the cancelled jobs did nothing more")
  T.ok(ran.b > 4, "the job left running carried on")
  T.eq(#Jobs.list, 1, "cancelled jobs were dropped from the list")
  -- A job whose plugin went inactive is dropped the same way, even if nothing cancelled it.
  ctx.active = false
  local b = ran.b
  frame(ns)
  T.eq(ran.b, b, "a disabled plugin's job is not resumed")
  T.eq(#Jobs.list, 0)
  T.ok(not driver(ns).shown)
end)
