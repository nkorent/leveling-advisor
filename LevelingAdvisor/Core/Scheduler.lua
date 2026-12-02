local _, ns = ...

-- Decides when to recompute. Pure: all WoW access is injected through deps
-- (after, inCombat, isShown, run).
local Scheduler = {}
ns.Scheduler = Scheduler
Scheduler.DEBOUNCE_S = 0.4

local Sched = {}
Sched.__index = Sched

function Scheduler.new(deps)
  return setmetatable({
    deps = deps,
    armed = false,
    pending = false,
    pendingForce = false,
    dirty = false,
    attempted = false,
    runs = 0,
    jobs = {},
    jobArmed = false,
    jobsWaiting = false,
  }, Sched)
end

function Sched:_fire()
  self.armed = false
  if self.deps.inCombat() then
    -- A timer is only armed for an allowed request, so keep that permission.
    self.pending = true
    self.pendingForce = true
    return
  end
  -- Cleared even if run fails below, so a broken run is never retried in a loop.
  self.dirty = false
  self.attempted = true
  local ok, err = pcall(self.deps.run)
  if ok then
    self.runs = self.runs + 1
  else
    ns.Util.report(err)
  end
end

function Sched:request(reason)
  if self.deps.inCombat() then
    self.pending = true
    if reason == "zone" or reason == "open" then
      self.pendingForce = true
    else
      self.dirty = true
    end
    return
  end
  if not self.deps.isShown() and reason ~= "zone" and reason ~= "open" then
    self.dirty = true
    return
  end
  if self.armed then return end
  -- Armed before the call (a synchronous after must not leave it stuck),
  -- but only stays armed if after() succeeds.
  self.armed = true
  local ok, err = pcall(self.deps.after, Scheduler.DEBOUNCE_S, function() self:_fire() end)
  if not ok then
    self.armed = false
    error(err, 0)
  end
end

-- Background work in slices (0.9.0 Task 2b: the zone route's optimizer, Advisor.plan). A job is
-- a function that does one slice of its work and returns true once the work is done. The jobs
-- run one slice per frame (after(0, ...)), one job after the other in the order given; in combat
-- they wait for the fight's end. A job that throws is reported and dropped.
function Sched:addJob(job)
  local jobs = self.jobs
  jobs[#jobs + 1] = job
  local ok, err = pcall(self._armJobs, self)
  if not ok then
    -- no timer: the job would never run
    if jobs[#jobs] == job then jobs[#jobs] = nil end
    error(err, 0)
  end
end

function Sched:_armJobs()
  if self.jobArmed or #self.jobs == 0 then return end
  if self.deps.inCombat() then
    self.jobsWaiting = true
    return
  end
  self.jobArmed = true
  local ok, err = pcall(self.deps.after, 0, function() self:_jobSlice() end)
  if not ok then
    self.jobArmed = false
    error(err, 0)
  end
end

function Sched:_jobSlice()
  self.jobArmed = false
  local job = self.jobs[1]
  if not job then return end
  if self.deps.inCombat() then
    self.jobsWaiting = true
    return
  end
  local ok, done = pcall(job)
  if not ok then ns.Util.report(done) end
  if (not ok or done) and self.jobs[1] == job then table.remove(self.jobs, 1) end
  self:_armJobs()
end

function Sched:onCombatEnd()
  if self.jobsWaiting then
    self.jobsWaiting = false
    self:_armJobs()
  end
  if not self.pending then return end
  self.pending = false
  local force = self.pendingForce
  self.pendingForce = false
  if force or self.deps.isShown() then
    self:request("open")
  end -- otherwise dirty stays set and the next onShow runs
end

function Sched:onShow()
  if self.dirty or not self.attempted then
    self:request("open")
  end
end
