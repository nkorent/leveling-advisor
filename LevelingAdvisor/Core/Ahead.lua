local _, ns = ...

-- The way ahead for the book's Leveling Guide page (1.8.0): the next zones the guide is expected
-- to lead through (Engine/Forecast.lua), worked out a round at a time so the game never stops for
-- it. Nothing is computed until a page asks (Ahead.zones); a forecast is kept until the character's
-- state moves on (level, the quests done and in the log, the top recommended zone) and is then made
-- again on the next ask. Rounds wait while the player fights.
local Ahead = {}
ns.Ahead = Ahead

local ZONES = 5       -- zones shown
local ROUNDS = 14     -- rounds at most: a zone takes several (its route is played, then ranked again)
local ROUND_S = 0.1   -- between two rounds

local listeners = {}
local key, zones, done      -- the state the forecast is for, its zones so far, whether it is finished
local state, rec, rounds    -- the next round's state and recommendation, the rounds played
local running = false       -- a round is on its way (a timer, or waiting for the fight's end)
local waiting = false       -- the round waits for the end of the fight

-- fn(): the forecast has changed (a zone more, or finished).
function Ahead.onChange(fn)
  listeners[#listeners + 1] = fn
end

local function count(t)
  local n = 0
  for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
  return n
end

local function keyOf(last)
  local s, top = last.state, last.rec and last.rec.zones and last.rec.zones[1]
  return table.concat({ tostring(s.level), count(s.completed), count(s.log), tostring(top and top.mapID),
    tostring(s.travelTo) }, "|")
end

local function after(seconds, fn)
  local A = ns.Advisor
  local timer = A and A.scheduler and A.scheduler.deps and A.scheduler.deps.after
  if type(timer) == "function" then return timer(seconds, fn) end
  if type(C_Timer) == "table" then return C_Timer.After(seconds, fn) end
end

local function round()
  running = false
  if done or not state then return end
  if ns.Util.inCombat() then
    running, waiting = true, true
    return
  end
  local forKey = key
  local ok, zone, nextState = pcall(ns.Forecast.round, ns.Advisor.db, state, rec)
  if forKey ~= key then return end -- asked again for another state meanwhile
  if not ok then ns.Util.report(zone) end
  rounds = rounds + 1
  if ok and zone then
    local last = zones[#zones]
    if last and last.mapID == zone.mapID then
      zone.turnins, zone.pickups = zone.turnins + last.turnins, zone.pickups + last.pickups
      zones[#zones] = zone
    else
      zones[#zones + 1] = zone
    end
    state, rec = nextState, nil
  end
  -- the zone after the last one shown ends it: that one's level is then its whole stay's
  if not (ok and zone) or rounds >= ROUNDS or #zones > ZONES then
    zones[ZONES + 1] = nil
    done, state, rec = true, nil, nil
  else
    running = true
    after(ROUND_S, round)
  end
  for i = 1, #listeners do ns.Util.safe(listeners[i]) end
end

-- The zones ahead for the last advisor result: the list so far (Forecast.round's entries, in
-- order; the last one may still grow) and whether it is finished. Asking starts the work; nil
-- without a result or the forecast.
function Ahead.zones()
  local A = ns.Advisor
  local last = A and A.last
  if not (last and A.db and ns.Forecast and type(last.state) == "table") then return nil end
  local k = keyOf(last)
  if k ~= key then
    key, zones, done, rounds = k, {}, false, 0
    state, rec = last.state, last.rec
    if not running then
      running = true
      after(0, round)
    end
  end
  return zones, done
end

ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if not waiting then return end
  waiting = false
  after(0, round)
end)
